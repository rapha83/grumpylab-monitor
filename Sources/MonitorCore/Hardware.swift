import Foundation

struct GPUDevice: Equatable {
  let id: String
  let index: Int
  let vendor: String
  let name: String
  let load, temperature, watts, fan, rpm, used, total: Double?

  init?(_ fields: Decode.Object) {
    guard let key = fields["id"] as? String, key.utf8.count == 24,
          key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
          let n = Decode.number(fields["index"], 0...1023), n.rounded() == n,
          let maker = fields["vendor"] as? String, ["NVIDIA", "AMD", "Intel"].contains(maker),
          let title = HardwareInventory.title(fields["name"]) else { return nil }
    id = key
    index = Int(n)
    vendor = maker
    name = title
    load = Decode.number(fields["load"], 0...100)
    temperature = Decode.number(fields["temperature"], 1...150)
    watts = Decode.number(fields["watts"], 0...5000)
    fan = Decode.number(fields["fan"], 0...100)
    rpm = Decode.number(fields["rpm"], 0...50000)
    let capacity = Decode.number(fields["total"], 0.001...16384)
    total = capacity
    used = Decode.number(fields["used"], 0...(capacity ?? 16384))
  }
}

struct HardwareInventory: Equatable {
  let cpu: String?
  let threads: Int?
  let cards: [GPUDevice]
  let truncated: Bool

  static func title(_ raw: Any?) -> String? {
    guard let value = raw as? String, !value.isEmpty, value.utf8.count <= 256,
          value.trimmingCharacters(in: .whitespacesAndNewlines) == value,
          value.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl && !CharacterSet.controlCharacters.contains($0) })
    else { return nil }
    return value
  }

  init?(_ obj: Decode.Object) {
    guard Decode.number(obj["version"]) == 1, let rows = obj["cards"] as? [Decode.Object],
          rows.count <= 32 else { return nil }
    let devices = rows.compactMap(GPUDevice.init)
    guard devices.count == rows.count, Set(devices.map(\.id)).count == rows.count,
          Set(devices.map(\.index)).count == rows.count else { return nil }
    cards = devices.sorted { $0.index < $1.index }
    cpu = Self.title(obj["cpu"])
    threads = Decode.number(obj["threads"], 1...65536).flatMap { Int(exactly: $0) }
    truncated = (obj["truncated"] as? Bool) == true
  }

  static func extract(_ text: String) -> HardwareInventory? {
    guard let line = text.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("GL-HW/1 ") }),
          line.utf8.count <= 65544, let obj = Decode.object(Data(line.dropFirst(8).utf8)) else { return nil }
    return Self(obj)
  }
}

extension Reading {
  var devices: [GPUDevice] { hardware?.cards ?? [] }

  // Apply a single board only to a display copy. The host reading always
  // describes the whole machine, independent of the selection in the UI.
  mutating func selectGPU(_ card: GPUDevice) {
    gpu = card.load
    gpuC = card.temperature
    gpuW = card.watts
    vram = card.used
    vramMax = card.total
    fanPercent = card.fan
    fans = card.rpm.map { [$0] } ?? []
  }

  mutating func applyHardware(_ inventory: HardwareInventory?) {
    guard let inventory else { return }
    hardware = inventory
    let cards = inventory.cards
    guard !cards.isEmpty else { return }
    let vendors = Set(cards.map(\.vendor))
    sensor = vendors.count == 1 && vendors.contains("NVIDIA") && sensor == "nvidia-smi"
      ? "nvidia-smi" : vendors.sorted().joined(separator: " + ")
    if cards.count == 1 && !inventory.truncated { selectGPU(cards[0]); return }
    func total(_ key: KeyPath<GPUDevice, Double?>) -> Double? {
      let values = cards.compactMap { $0[keyPath: key] }
      guard !inventory.truncated, values.count == cards.count else { return nil }
      return values.reduce(0, +)
    }
    gpu = total(\.load).map { $0 / Double(cards.count) }
    gpuC = cards.compactMap(\.temperature).max()
    gpuW = total(\.watts)
    vram = total(\.used)
    vramMax = total(\.total)
    fanPercent = cards.compactMap(\.fan).max()
    fans = cards.compactMap(\.rpm)
  }
}
