import Foundation

/// Lista fechada. Nenhuma parte do comando é composta a partir do formulário.
enum Probe {
  static let mac = #"""
    export LC_ALL=C
    printf 'CAP '; /usr/sbin/sysctl -n hw.memsize
    /bin/df -k /System/Volumes/Data | /usr/bin/awk 'NR==2 {print "DISK", $5+0}'
    dev=$(/sbin/route -n get default 2>/dev/null | /usr/bin/awk '/interface:/{print $2;exit}')
    /usr/sbin/netstat -ibn | /usr/bin/awk -v d="$dev" '$1==d && $3~/^<Link/ {print "NET",d,$(NF-4),$(NF-1);exit}'
    /usr/sbin/ioreg -r -c IOAccelerator -d 1 -w0 | /usr/bin/awk -F'"Device Utilization %"=' 'NF>1 {print "GPU", $2+0;exit}'
    if [ -x /opt/homebrew/bin/macmon ] && /opt/homebrew/bin/macmon pipe -s 1 -i 500 2>/dev/null; then :
    elif [ -x /usr/local/bin/macmon ] && /usr/local/bin/macmon pipe -s 1 -i 500 2>/dev/null; then :
    else /usr/bin/top -l 1 -n 0 -F | /usr/bin/awk '/^CPU usage:|^PhysMem:/'
    fi
    """#

  static let windows = #"""
    powershell.exe -NoLogo -NoProfile -NonInteractive -Command "$cpu = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter 'Name=''_Total''' | Select-Object PercentProcessorTime; if ($null -eq $cpu.PercentProcessorTime) { Get-CimInstance Win32_Processor | Select-Object -First 1 LoadPercentage | ConvertTo-Json -Compress } else { $cpu | ConvertTo-Json -Compress }; Get-CimInstance Win32_PerfRawData_Tcpip_NetworkInterface | Measure-Object -Property BytesReceivedPersec,BytesSentPersec -Sum | ForEach-Object { if ($_.Count -gt 0) { @{($_.Property)=$_.Sum} | ConvertTo-Json -Compress } }; Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize,FreePhysicalMemory | ConvertTo-Json -Compress; Get-CimInstance Win32_LogicalDisk | Where-Object DeviceID -eq 'C:' | Select-Object Size,FreeSpace | ConvertTo-Json -Compress; nvidia-smi.exe -i 0 --query-gpu=utilization.gpu,temperature.gpu,power.draw,fan.speed,memory.used,memory.total --format=csv,noheader,nounits; exit 0"
    """#
}

enum LAN {
  static func isPrivateIPv4(_ text: String) -> Bool {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    let bytes = parts.compactMap { UInt8($0) }
    guard bytes.count == 4, bytes.map(String.init).joined(separator: ".") == text else {
      return false
    }
    return bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168)
      || (bytes[0] == 172 && (16...31).contains(bytes[1]))
  }
}

struct Distro {
  let name: String
  init?(_ name: String) {
    guard name.count <= 64,
      name.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._-]*\z"#, options: .regularExpression) != nil
    else { return nil }
    self.name = name
  }
  static let running = "wsl.exe --list --running --quiet"
  var memory: String { "wsl.exe -d \(name) --exec free -b" }
  func isRunning(_ bytes: Data) -> Bool {
    let clean = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "\0", with: "")
      .replacingOccurrences(of: "\u{FFFD}", with: "")
    return clean.components(separatedBy: .newlines).contains {
      $0.trimmingCharacters(in: .whitespaces).lowercased() == name.lowercased()
    }
  }
  struct Memory {
    let used, total: Double
    var formatted: String { String(format: "%.1f / %.1f GiB", used, total) }
  }

  static func usage(_ bytes: Data) -> String? { readMemory(bytes)?.formatted }

  static func readMemory(_ bytes: Data) -> Memory? {
    for line in String(decoding: bytes, as: UTF8.self).components(separatedBy: .newlines) {
      let parts = line.split(whereSeparator: \.isWhitespace)
      guard parts.first == "Mem:", parts.count >= 3,
        let total = Double(parts[1]), let used = Double(parts[2]), total.isFinite,
        total > 0, used >= 0, used <= total
      else { continue }
      return Memory(used: used / 1_073_741_824, total: total / 1_073_741_824)
    }
    return nil
  }
}
