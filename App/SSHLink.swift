import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOSSH

// All mutations of these handlers run on the channel's event loop.
final class Access: @unchecked Sendable, NIOSSHClientServerAuthenticationDelegate,
  NIOSSHClientUserAuthenticationDelegate
{
  let server: NIOSSHPublicKey
  let user: String
  private var key: NIOSSHPrivateKey?
  var failure: AccessIssue?

  init(_ destination: Destination, key: NIOSSHPrivateKey) throws {
    server = try NIOSSHPublicKey(openSSHPublicKey: destination.hostKey)
    user = destination.user
    self.key = key
  }

  func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>)
  {
    guard hostKey == server else {
      failure = .wrongHost
      validationCompletePromise.fail(AccessIssue.wrongHost)
      return
    }
    validationCompletePromise.succeed(())
  }

  func nextAuthenticationType(
    availableMethods: NIOSSHAvailableUserAuthenticationMethods,
    nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
  ) {
    guard let key, availableMethods.contains(.publicKey) else {
      failure = .unauthorized
      nextChallengePromise.succeed(nil)
      return
    }
    self.key = nil
    nextChallengePromise.succeed(
      .init(
        username: user, serviceName: "ssh-connection",
        offer: .privateKey(.init(privateKey: key))))
  }
}

private final class CloseOnError: ChannelInboundHandler {
  typealias InboundIn = Any
  func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

private final class Reply {
  let promise: EventLoopPromise<Data>
  private(set) var done = false
  var channel: Channel?
  var timeout: Scheduled<Void>?
  var data = Data()
  init(on loop: EventLoop) { promise = loop.makePromise(of: Data.self) }

  func append(_ bytes: ByteBuffer) {
    guard !done else { return }
    guard data.count + bytes.readableBytes <= 1_048_576 else {
      finish(.failure(AccessIssue.tooLarge))
      return
    }
    data.append(contentsOf: bytes.readableBytesView)
  }

  func finish(_ result: Result<Data, Error>) {
    guard !done else { return }
    done = true
    timeout?.cancel()
    timeout = nil
    promise.completeWith(result)
    let stream = channel
    channel = nil
    stream?.close(promise: nil)
  }
}

private final class CommandRead: ChannelInboundHandler {
  typealias InboundIn = SSHChannelData
  let command: String
  let reply: Reply
  var exit: Int?

  init(_ command: String, _ reply: Reply) {
    self.command = command
    self.reply = reply
  }
  func channelActive(context: ChannelHandlerContext) {
    let request = SSHChannelRequestEvent.ExecRequest(command: command, wantReply: false)
    context.triggerUserOutboundEvent(request).whenFailure { [reply] in reply.finish(.failure($0)) }
  }
  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let packet = unwrapInboundIn(data)
    if packet.type == .channel, case .byteBuffer(let bytes) = packet.data { reply.append(bytes) }
  }
  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    if let status = event as? SSHChannelRequestEvent.ExitStatus {
      exit = status.exitStatus
    } else {
      context.fireUserInboundEventTriggered(event)
    }
  }
  func channelInactive(context: ChannelHandlerContext) {
    reply.finish(exit == 0 ? .success(reply.data) : .failure(AccessIssue.unavailable))
  }
  func errorCaught(context: ChannelHandlerContext, error: Error) { reply.finish(.failure(error)) }
}

private final class TunnelBytes: ChannelDuplexHandler {
  typealias InboundIn = SSHChannelData
  typealias InboundOut = ByteBuffer
  typealias OutboundIn = IOData
  typealias OutboundOut = SSHChannelData
  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let packet = unwrapInboundIn(data)
    if packet.type == .channel, case .byteBuffer(let bytes) = packet.data {
      context.fireChannelRead(wrapInboundOut(bytes))
    }
  }
  func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
    context.write(
      wrapOutboundOut(.init(type: .channel, data: unwrapOutboundIn(data))), promise: promise)
  }
}

private final class APIRead: ChannelInboundHandler {
  typealias InboundIn = HTTPClientResponsePart
  typealias OutboundOut = HTTPClientRequestPart
  let request: HTTPRequestHead
  let reply: Reply
  var ok = false
  init(_ request: HTTPRequestHead, _ reply: Reply) {
    self.request = request
    self.reply = reply
  }

  func channelActive(context: ChannelHandlerContext) {
    context.write(wrapOutboundOut(.head(request)), promise: nil)
    context.writeAndFlush(wrapOutboundOut(.end(nil))).whenFailure { [reply] in
      reply.finish(.failure($0))
    }
  }
  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    switch unwrapInboundIn(data) {
    case .head(let head):
      ok = head.status == .ok
      if !ok {
        let denied = head.status == .unauthorized || head.status == .forbidden
        reply.finish(.failure(denied ? AccessIssue.unauthorized : AccessIssue.service))
      }
    case .body(let bytes): reply.append(bytes)
    case .end: reply.finish(ok ? .success(reply.data) : .failure(AccessIssue.service))
    }
  }
  func channelInactive(context: ChannelHandlerContext) {
    reply.finish(.failure(AccessIssue.service))
  }
  func errorCaught(context: ChannelHandlerContext, error: Error) { reply.finish(.failure(error)) }
}

@MainActor
final class SSHSession {
  private(set) var connectTime: Double?
  private static let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
  private var parent: Channel?
  private var access: Access?
  private var stopped = false
  private let destination: Destination

  init(_ destination: Destination) {
    self.destination = destination
  }
  func close() {
    stopped = true
    parent?.close(promise: nil)
    parent = nil
  }

  func connection(using identity: NIOSSHPrivateKey? = nil) async throws -> (Channel, Access) {
    guard !stopped else { throw CancellationError() }
    if let parent, parent.isActive, let access { return (parent, access) }
    let routes = try await AddressLookup.resolve(destination.address, privateOnly: false)
    guard !stopped, !Task.isCancelled else { throw CancellationError() }
    let delegate = try Access(destination, key: identity ?? Vault.identity())
    let loop = Self.group.next()
    let endpoints = try routes.map { try SocketAddress(ipAddress: $0, port: destination.port) }
    let start = ProcessInfo.processInfo.systemUptime
    let stream: Channel
    do {
      stream = try await ClientBootstrap(group: loop)
        .resolver(ResolvedRoutes(loop: loop, addresses: endpoints))
        .connectTimeout(.seconds(6))
        .channelOption(ChannelOptions.autoRead, value: false)
        .connect(host: destination.address, port: destination.port).get()
    } catch { throw AccessIssue.connectionFailure(error) }
    do {
      guard !stopped, !Task.isCancelled else { throw CancellationError() }
      // Only the winning TCP channel may use this session's SSH identity.
      try await stream.eventLoop.submit {
        let ssh = NIOSSHHandler(
          role: .client(.init(userAuthDelegate: delegate, serverAuthDelegate: delegate)),
          allocator: stream.allocator, inboundChildChannelInitializer: nil)
        try stream.pipeline.syncOperations.addHandler(ssh)
        try stream.pipeline.syncOperations.addHandler(CloseOnError())
      }.get()
      try await stream.setOption(ChannelOptions.autoRead, value: true).get()
    } catch {
      stream.close(promise: nil)
      throw error
    }
    if stopped || Task.isCancelled {
      stream.close(promise: nil)
      throw CancellationError()
    }
    connectTime = (ProcessInfo.processInfo.systemUptime - start) * 1000
    parent = stream
    access = delegate
    return (stream, delegate)
  }

  func run(command: String? = nil, request: HTTPRequestHead? = nil, port: Int? = nil) async throws -> Data {
    let (stream, delegate) = try await connection()
    let loop = stream.eventLoop
    let result = loop.makePromise(of: Data.self)
    loop.execute {
      do {
        let ssh = try stream.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
        let kind: SSHChannelType
        if let port, request != nil {
          kind = .directTCPIP(
            .init(
              targetHost: "127.0.0.1", targetPort: port,
              originatorAddress: try SocketAddress(ipAddress: "127.0.0.1", port: 0)))
        } else {
          kind = .session
        }
        let reply = Reply(on: loop)
        reply.promise.futureResult.flatMapErrorThrowing { error in
          throw delegate.failure ?? error
        }.cascade(to: result)
        reply.timeout = loop.scheduleTask(in: .seconds(8)) {
          reply.finish(.failure(AccessIssue.timeout))
          if command != nil { stream.close(promise: nil) }
        }
        let opened = loop.makePromise(of: Channel.self)
        opened.futureResult.whenFailure { error in reply.finish(.failure(error)) }
        ssh.createChannel(opened, channelType: kind) { child, _ in
          child.eventLoop.makeCompletedFuture {
            guard !reply.done else { throw AccessIssue.timeout }
            reply.channel = child
            let pipe = child.pipeline.syncOperations
            if let command {
              // OpenSSH may send EOF before the exit status.
              child.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).whenFailure {
                reply.finish(.failure($0))
              }
              try pipe.addHandler(CommandRead(command, reply))
            } else if let request {
              try pipe.addHandler(TunnelBytes())
              try pipe.addHandler(HTTPRequestEncoder())
              try pipe.addHandler(
                ByteToMessageHandler(HTTPResponseDecoder(leftOverBytesStrategy: .dropBytes)))
              try pipe.addHandler(APIRead(request, reply))
            } else {
              throw AccessIssue.service
            }
          }
        }
      } catch { result.fail(delegate.failure ?? error) }
    }
    return try await result.futureResult.get()
  }
}

@MainActor
final class SSHLink {
  let destination: Destination
  let machine: Machine
  private(set) var isClosed = false
  private let primary: SSHSession
  var tcpMillis: Double? { primary.connectTime }
  private(set) var batch: ModelBatch?
  private(set) var supportsActivity = false
  // With a forced command, Windows can repeat the first command across SSH channels.
  // Each session connects on first use and is reused only for its own query.
  private let extras: SSHSession
  private let wslList: SSHSession
  private let wslMemory: SSHSession

  init(machine: Machine, destination: Destination) {
    self.machine = machine
    self.destination = destination
    primary = SSHSession(destination)
    extras = SSHSession(destination)
    wslList = SSHSession(destination)
    wslMemory = SSHSession(destination)
  }

  func close() {
    isClosed = true
    primary.close()
    extras.close()
    wslList.close()
    wslMemory.close()
  }

  func collect() async -> CollectorSample? {
    guard machine.localCollector == true else { return nil }
    let command = CollectorSample.command(windows: machine.isWindows,
                                          models: machine.isWindows || destination.modelsEnabled)
    guard let data = try? await extras.run(command: command) else { return nil }
    return CollectorSample(data)
  }

  func snapshot() async throws -> Reading {
    let win = machine.isWindows
    let data = try await primary.run(command: win ? Probe.windows : machine.isLinux ? Probe.linux : Probe.mac)
    let output = String(decoding: data, as: UTF8.self)
    let marker = output.range(of: "\nGL-HW/1 ")
    let text = marker.map { String(output[..<$0.lowerBound]) } ?? output
    batch = ModelBatch(text, machine: machine)
    supportsActivity = !machine.isWindows && batch != nil && destination.modelsEnabled
      && text.split(whereSeparator: \.isNewline).contains("GL-ACTIVITY/1")
    var row = try machine.isLinux ? Decode.linux(text) : win ? Decode.windows(text) : Decode.mac(text)
    if marker != nil { row.applyHardware(HardwareInventory.extract(output)) }
    return row
  }

  func wsl() async throws -> (String, Distro.Memory?) {
    guard machine.isWindows, let name = destination.distro, let distro = Distro(name) else {
      return (L("Desativado"), nil)
    }
    let running = try await wslList.run(command: Distro.running)
    guard distro.isRunning(running) else { return (L("Distro parada ou ausente"), nil) }
    let bytes = try await wslMemory.run(command: distro.memory)
    guard let memory = Distro.readMemory(bytes) else { return (L("Ativo · RAM indisponível"), nil) }
    return ("RAM · \(memory.formatted)", memory)
  }

  func activity() async throws -> ModelBatch {
    guard supportsActivity else { throw AccessIssue.service }
    let reply = try await primary.run(command: "grumpylab-activity-v1")
    guard let batch = ModelBatch(String(decoding: reply, as: UTF8.self), machine: machine)
    else { throw AccessIssue.service }
    return batch
  }

  func directModels(_ service: ModelService) async throws -> Data {
    guard !machine.isWindows, destination.modelsEnabled, batch == nil,
      let path = service.path, let port = destination.port(for: service) else { throw AccessIssue.service }
    var headers = HTTPHeaders([
      ("Host", "127.0.0.1:\(port)"), ("Connection", "close"), ("Accept", "application/json"),
    ])
    if service == .omlx, let token = destination.token {
      headers.add(name: "Authorization", value: "Bearer \(token)")
    }
    let request = HTTPRequestHead(version: .http1_1, method: .GET, uri: path, headers: headers)
    return try await primary.run(request: request, port: port)
  }
}

/// DNS uses the device resolver (including VPN split DNS), off the main thread.
/// Each lookup is consumed just once. Late answers cannot start a connection.
@MainActor
final class AddressLookup {
  private static let workers: OperationQueue = {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 4
    queue.qualityOfService = .userInitiated
    return queue
  }()
  private var pending: CheckedContinuation<[String], Error>?

  private func finish(_ result: Result<[String], Error>) {
    let reply = pending
    pending = nil
    reply?.resume(with: result)
  }

  nonisolated private static func lookup(_ host: String) -> [String] {
    var hints = addrinfo()
    hints.ai_family = AF_UNSPEC
    hints.ai_socktype = SOCK_STREAM
    hints.ai_protocol = IPPROTO_TCP
    var first: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, &hints, &first) == 0, let first else { return [] }
    defer { freeaddrinfo(first) }
    var answer: [String] = []
    var item: UnsafeMutablePointer<addrinfo>? = first
    while let entry = item?.pointee {
      item = entry.ai_next
      var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      if getnameinfo(entry.ai_addr, entry.ai_addrlen, &buf, socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST) == 0 {
        answer.append(String(cString: buf))
      }
    }
    return answer
  }

  static func resolve(_ address: String, privateOnly: Bool) async throws -> [String] {
    try Task.checkCancellation()
    guard let server = ServerAddress(address) else { throw AccessIssue.invalidHost }
    var answers: [String] = []
    if server.kind == .dns {
      let job = AddressLookup()
      answers = try await withCheckedThrowingContinuation { continuation in
        job.pending = continuation
        let work = BlockOperation {
          let result = lookup(server.host)
          DispatchQueue.main.async { job.finish(.success(result)) }
        }
        workers.addOperation(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
          work.cancel()
          job.finish(.failure(AccessIssue.connectTimeout))
        }
      }
      try Task.checkCancellation()
      if answers.isEmpty { throw AccessIssue.dns }
    }
    let routes = server.routes(answers, privateOnly: privateOnly)
    guard !routes.isEmpty else { throw privateOnly ? AccessIssue.privateOnly : AccessIssue.invalidHost }
    return routes
  }
}

/// Supply only the validated numeric candidates to NIO's dual-stack connector.
private struct ResolvedRoutes: Resolver, Sendable {
  let loop: EventLoop
  let addresses: [SocketAddress]
  func initiateAQuery(host: String, port: Int) -> EventLoopFuture<[SocketAddress]> {
    loop.makeSucceededFuture(addresses.filter { if case .v4 = $0 { return true }; return false })
  }
  func initiateAAAAQuery(host: String, port: Int) -> EventLoopFuture<[SocketAddress]> {
    loop.makeSucceededFuture(addresses.filter { if case .v6 = $0 { return true }; return false })
  }
  func cancelQueries() {}
}

extension AccessIssue {
  static func connectionFailure(_ error: Error) -> AccessIssue {
    if let issue = error as? AccessIssue { return issue }
    if case ChannelError.connectTimeout = error { return .connectTimeout }
    let problems = (error as? NIOConnectionError)?.connectionErrors.map(\.error) ?? [error]
    let codes = problems.compactMap { ($0 as? IOError)?.errnoCode }
    if codes.contains(ECONNREFUSED) { return .refused }
    if codes.contains(ETIMEDOUT) { return .connectTimeout }
    if codes.contains(where: { [ENETUNREACH, EHOSTUNREACH, ENETDOWN, EHOSTDOWN].contains($0) }) {
      return .noRoute
    }
    return .unavailable
  }
}
