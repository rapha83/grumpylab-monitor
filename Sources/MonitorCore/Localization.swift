import Foundation

enum AppLanguage {
  static let decimalSeparator = Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true ? "." : ","
}

/// Keys are source-language UI literals. Identifiers and user content stay separate.
func L(_ key: String, _ arguments: Any...) -> String {
  let format = Bundle.main.localizedString(forKey: key, value: key, table: nil)
  guard !arguments.isEmpty else { return format }
  return String(format: format, arguments: arguments.map { String(describing: $0) })
}
