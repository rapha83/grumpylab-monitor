import Foundation

/// The shell picker accepts only a fixed command or a validated WSL distribution.
/// Interactive input travels as bytes after the server has accepted a PTY.
enum TerminalPlan: Equatable {
  enum LinuxShell: String, CaseIterable {
    case login = "Padrão", bash = "Bash", zsh = "Zsh"
    var command: String? {
      switch self {
      case .login: return nil
      case .bash: return "exec bash -l"
      case .zsh: return "exec zsh -l"
      }
    }
  }
  case linux(LinuxShell)
  case macOS
  case powerShell
  case wsl(String)

  init?(machine: Machine, useWSL: Bool, distribution: String?, linuxShell: LinuxShell = .login) {
    if useWSL {
      guard machine.isWindows, let name = distribution, Distro(name) != nil,
        let first = name.utf8.first, (48...57).contains(first) || (65...90).contains(first)
          || (97...122).contains(first) else { return nil }
      self = .wsl(name)
    } else if machine.isLinux {
      self = .linux(linuxShell)
    } else {
      self = machine.isWindows ? .powerShell : .macOS
    }
  }

  var title: String {
    switch self {
    case .linux(let shell): return shell == .login ? "Linux" : shell.rawValue
    case .macOS: return "macOS"
    case .powerShell: return "PowerShell"
    case .wsl(let name): return "WSL · " + name
    }
  }

  var command: String? {
    switch self {
    case .linux(let shell): return shell.command
    case .macOS: return nil
    case .powerShell: return "powershell.exe -NoLogo -NoProfile"
    case .wsl(let name): return "wsl.exe -d " + name
    }
  }
}

struct TerminalSize: Equatable, Sendable {
  let columns, rows: Int
  init(_ columns: Int, _ rows: Int) {
    self.columns = min(1024, max(1, columns))
    self.rows = min(1024, max(1, rows))
  }
}

/// A biometric unlock covers one immediate connection to the saved profile.
struct TerminalApproval<Profile: Equatable> {
  private let machine: Machine
  private var profile: Profile?
  private let start: TimeInterval

  init(_ machine: Machine, saved: Profile, at time: TimeInterval) {
    self.machine = machine
    profile = saved
    start = time
  }

  mutating func consume(_ machine: Machine, connecting: Profile, at time: TimeInterval) -> Bool {
    defer { profile = nil }
    return self.machine == machine && profile == connecting && time >= start && time - start < 45
  }
}
