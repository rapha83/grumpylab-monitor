import Foundation

/// Disk work is serialized. Turning storage off also removes any queued older snapshot.
enum HistoryFile {
  private static let queue = DispatchQueue(label: "history.file", qos: .utility)
  private static let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("grumpylab-recent-v1.plist")
  static var hours: Int {
    get {
      let n = UserDefaults.standard.object(forKey: "historyHours") as? Int ?? 24
      return RecentHistory.periods.contains(n) ? n : 24
    }
    set { UserDefaults.standard.set(newValue, forKey: "historyHours") }
  }

  static func read(_ completion: @escaping @MainActor (RecentHistory) -> Void) {
    queue.async {
      let period = hours
      let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
      let data = period > 0 && (size ?? 0) <= RecentHistory.limit ? try? Data(contentsOf: url) : nil
      let history = RecentHistory.restored(data, at: Date(), hours: period)
      // An unreadable protected file is not an empty history. Leave it for the next unlock.
      if size != nil && (period == 0 || data != nil || (size ?? 0) > RecentHistory.limit) {
        write(history)
      }
      DispatchQueue.main.async { completion(history) }
    }
  }

  static func save(_ history: RecentHistory) {
    queue.async { write(history) }
  }

  private static func write(_ history: RecentHistory) {
    do {
      // A delayed enqueue must never restore a longer retention period.
      let period = hours
      guard period == 0 || period == history.hours else { return }
      if period > 0, let data = try history.encoded(at: Date()) {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
      } else if FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
    } catch {
      // A locked or full device must never stop monitoring or modify credentials.
      NSLog("GrumpyLab: history cache unavailable")
    }
  }
}
