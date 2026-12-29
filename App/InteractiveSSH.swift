import Foundation
import NIOCore
import NIOSSH

enum TerminalFailure: Error {
  case ptyRefused, shellRefused, overloaded, closed
  var message: String {
    switch self {
    case .ptyRefused: return L("O servidor recusou o terminal interativo. Confira as permissões da chave.")
    case .shellRefused: return L("O servidor recusou o ambiente selecionado.")
    case .overloaded: return L("O fluxo do terminal excedeu o limite. A sessão foi encerrada.")
    case .closed: return L("A conexão foi interrompida.")
    }
  }
}

private enum TerminalEvent {
  case ready(Channel)
  case bytes([UInt8])
}

private typealias TerminalStream = AsyncThrowingStream<TerminalEvent, Error>

/// All protocol state belongs to the NIO event loop. Neither keystrokes nor output
/// pass through the dashboard event store.
private final class PTYHandler: ChannelInboundHandler {
  typealias InboundIn = SSHChannelData
  enum Phase { case pty, shell, ready }
  private var phase = Phase.pty
  private let plan: TerminalPlan
  private let size: TerminalSize
  private let output: TerminalStream.Continuation
  private let timeout: Scheduled<Void>

  init(plan: TerminalPlan, size: TerminalSize, output: TerminalStream.Continuation, timeout: Scheduled<Void>) {
    self.plan = plan
    self.size = size
    self.output = output
    self.timeout = timeout
  }

  func channelActive(context: ChannelHandlerContext) {
    let request = SSHChannelRequestEvent.PseudoTerminalRequest(
      wantReply: true, term: "xterm-256color", terminalCharacterWidth: size.columns,
      terminalRowHeight: size.rows, terminalPixelWidth: 0, terminalPixelHeight: 0,
      terminalModes: SSHTerminalModes([:]))
    context.triggerUserOutboundEvent(request, promise: nil)
  }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    switch event {
    case is ChannelSuccessEvent where phase == .pty:
      phase = .shell
      if let command = plan.command {
        context.triggerUserOutboundEvent(
          SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
      } else {
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
      }
    case is ChannelSuccessEvent where phase == .shell:
      phase = .ready
      timeout.cancel()
      output.yield(.ready(context.channel))
    case is ChannelFailureEvent:
      fail(phase == .pty ? .ptyRefused : .shellRefused, context: context)
    default:
      context.fireUserInboundEventTriggered(event)
    }
  }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let packet = unwrapInboundIn(data)
    guard case .byteBuffer(let bytes) = packet.data else { return }
    switch output.yield(.bytes(Array(bytes.readableBytesView))) {
    case .enqueued: break
    default: fail(.overloaded, context: context)
    }
  }

  private func fail(_ reason: TerminalFailure, context: ChannelHandlerContext) {
    timeout.cancel()
    output.finish(throwing: reason)
    context.close(promise: nil)
  }

  func channelInactive(context: ChannelHandlerContext) {
    timeout.cancel()
    if phase == .ready { output.finish() } else { output.finish(throwing: TerminalFailure.closed) }
  }
  func errorCaught(context: ChannelHandlerContext, error: Error) { fail(.closed, context: context) }
}

@MainActor
final class InteractiveSSH {
  private let session: SSHSession
  private var channel: Channel?
  private var closed = false
  private var latestSize: TerminalSize?

  init(destination: Destination) { session = SSHSession(destination) }

  func run(identity: NIOSSHPrivateKey, plan: TerminalPlan, size: TerminalSize,
           connected: () -> Void, receive: ([UInt8]) -> Void) async throws {
    defer { close() }
    let (parent, access) = try await session.connection(using: identity)
    try Task.checkCancellation()
    let loop = parent.eventLoop
    let stream = TerminalStream(bufferingPolicy: .bufferingOldest(64)) { sink in
      loop.execute {
        let timeout = loop.scheduleTask(in: .seconds(15)) {
          sink.finish(throwing: access.failure ?? .timeout)
          parent.close(promise: nil)
        }
        do {
          let ssh = try parent.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
          let opened = loop.makePromise(of: Channel.self)
          opened.futureResult.whenFailure { _ in
            timeout.cancel()
            sink.finish(throwing: access.failure ?? .unavailable)
          }
          ssh.createChannel(opened, channelType: .session) { child, _ in
            child.eventLoop.makeCompletedFuture {
              try child.pipeline.syncOperations.addHandler(
                PTYHandler(plan: plan, size: size, output: sink, timeout: timeout))
            }
          }
        } catch {
          timeout.cancel()
          sink.finish(throwing: access.failure ?? .unavailable)
        }
      }
    }
    do {
      for try await event in stream {
        try Task.checkCancellation()
        guard !closed else { return }
        switch event {
        case .ready(let opened):
          channel = opened
          if let latestSize, latestSize != size { sendResize(latestSize) }
          connected()
        case .bytes(let data): receive(data)
        }
      }
    } catch where closed || Task.isCancelled { return }
  }

  func send(_ bytes: ArraySlice<UInt8>) {
    guard let channel, !closed, !bytes.isEmpty else { return }
    guard channel.isWritable, bytes.count <= 1_048_576 else { close(); return }
    let packet = SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: bytes)))
    channel.writeAndFlush(packet).whenFailure { _ in channel.close(promise: nil) }
  }

  func resize(_ size: TerminalSize) {
    guard !closed, size != latestSize else { return }
    latestSize = size
    sendResize(size)
  }

  private func sendResize(_ size: TerminalSize) {
    channel?.triggerUserOutboundEvent(SSHChannelRequestEvent.WindowChangeRequest(
      terminalCharacterWidth: size.columns, terminalRowHeight: size.rows,
      terminalPixelWidth: 0, terminalPixelHeight: 0), promise: nil)
  }

  func close() {
    guard !closed else { return }
    closed = true
    channel?.close(promise: nil)
    channel = nil
    session.close()
  }
}
