import Foundation

extension Probe {
  // One fixed, read-only sample. Count host memory, not the SSH process's cgroup.
  static let linux = #"""
    export LC_ALL=C
    sample() { awk '/^cpu / {printf "%.0f %.0f\n",$2+$3+$4+$5+$6+$7+$8+$9,$5+$6;exit}' /proc/stat; }
    before=$(sample)
    sleep 0.25
    echo "$before $(sample)" | awk 'NF==4 && $3>$1 {print "CPU",100*(1-($4-$2)/($3-$1))}'
    awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2;ok=1} END{if(t>0 && ok)printf "MEM %.0f %.0f\n",t,a}' /proc/meminfo
    df -Pk / | awk 'NR==2 {print "DISK",$5+0}'
    dev=$(awk '$2=="00000000" {print $1;exit}' /proc/net/route)
    if [ -n "$dev" ]; then
      awk -v d="$dev:" '$1==d {print "NET",d,$2,$10}' /proc/net/dev
    fi
    for h in /sys/class/hwmon/hwmon*; do
      case "$(cat "$h/name" 2>/dev/null)" in
        coretemp|k10temp|zenpower|cpu_thermal)
          [ -r "$h/temp1_input" ] && echo "TEMP $(cat "$h/temp1_input")";;
      esac
    done
    if command -v nvidia-smi >/dev/null && gpu=$(timeout 2 nvidia-smi -i 0 --query-gpu=utilization.gpu,temperature.gpu,power.draw,fan.speed,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null); then
      echo "NVIDIA $gpu"
    else
      for d in /sys/class/drm/card*/device; do
        [ "$(cat "$d/vendor" 2>/dev/null)" = 0x1002 ] || continue
        for field in gpu_busy_percent mem_info_vram_used mem_info_vram_total; do
          [ -r "$d/$field" ] && echo "AMD $field $(cat "$d/$field")"
        done
        for h in "$d"/hwmon/hwmon*; do
          for field in temp1_input power1_average power1_input fan1_input; do
            [ -r "$h/$field" ] && echo "AMD $field $(cat "$h/$field")"
          done
        done
        break
      done
    fi
    exit 0
    """#
}

extension Decode {
  static func linux(_ text: String) throws -> Reading {
    var r = Reading()
    for line in text.split(whereSeparator: \.isNewline) {
      let fields = line.split(separator: " ").map(String.init)
      guard fields.count >= 2 else { continue }
      switch fields[0] {
      case "CPU": r.cpu = number(fields[1], 0...100)
      case "DISK": r.disk = number(fields[1], 0...100)
      case "MEM" where fields.count == 3:
        if let total = number(fields[1]), total > 0, let free = number(fields[2], 0...total) {
          r.capacity = total / 1_048_576
          r.ram = (total - free) / 1_048_576
        }
      case "NET" where fields.count == 4:
        r.interface = fields[1]
        r.received = number(fields[2])
        r.sent = number(fields[3])
      case "TEMP":
        if let t = number(fields[1], 1...150_000) { r.cpuC = max(r.cpuC ?? 0, t / 1000) }
      case "NVIDIA":
        if let gpu = try? windows(String(line.dropFirst(7))), gpu.sensor != nil {
          r.gpu = gpu.gpu
          r.gpuC = gpu.gpuC
          r.gpuW = gpu.gpuW
          r.fanPercent = gpu.fanPercent
          r.vram = gpu.vram
          r.vramMax = gpu.vramMax
          r.sensor = gpu.sensor
        }
      case "AMD" where fields.count == 3:
        let v = fields[2]
        switch fields[1] {
        case "gpu_busy_percent": r.gpu = number(v, 0...100)
        case "mem_info_vram_used": r.vram = number(v).map { $0 / 1_073_741_824 }
        case "mem_info_vram_total": r.vramMax = number(v).map { $0 / 1_073_741_824 }
        case "temp1_input": r.gpuC = number(v, 1...150_000).map { $0 / 1000 }
        case "power1_average", "power1_input":
          r.gpuW = r.gpuW ?? number(v, 0...2e9).map { $0 / 1e6 }
        case "fan1_input": if let rpm = number(v, 0...50_000) { r.fans = [rpm] }
        default: continue
        }
        r.sensor = "amdgpu"
      default: continue
      }
    }
    guard r.hasValues else { throw DecodeError.unavailable }
    return r
  }
}
