"""Optional GrumpyLab snapshot. Standard library only, no listener or persistent process."""
import argparse
import csv
import hashlib
import concurrent.futures
import http.client
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

HOME = Path.home() / ".grumpylab"
DEFAULT_PORTS = {"ollama": 11434, "omlx": 8000, "lmStudio": 1234, "vllm": 8000}
LIMIT = 2 * 1024 * 1024


def get(port, path):
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=1.5)
    try:
        connection.request("GET", path, headers={"Connection": "close"})
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError("unavailable")
        body = response.read(LIMIT + 1)
        if len(body) > LIMIT:
            raise ValueError("too large")
        return body.decode("utf-8") if path == "/metrics" else json.loads(body)
    finally:
        connection.close()


def valid_name(value):
    return isinstance(value, str) and 0 < len(value.encode()) <= 256 and value.isprintable()


def numeric(value):
    return type(value) in (int, float) and 0 <= value <= 1e17 and math.isfinite(value)


def numbers(row, fields):
    return {key: row[key] for key in fields.split() if numeric(row.get(key))}


def ollama(port):
    models = []
    for item in get(port, "/api/ps")["models"][:64]:
        if valid_name(item.get("name")):
            model = dict(name=item["name"], **numbers(item, "size context_length"))
            expiry = item.get("expires_at")
            if isinstance(expiry, str) and re.fullmatch(r"[0-9T:.Z+-]{10,48}", expiry):
                model["expires_at"] = expiry
            models.append(model)
    return {"models": models}


def omlx(port):
    models = []
    for item in get(port, "/admin/api/activity")["active_models"]["models"][:64]:
        if not valid_name(item.get("id")):
            continue
        row = dict(id=item["id"], is_loading=item.get("is_loading") is True,
                   **numbers(item, "actual_size active_requests waiting_requests"))
        for key in ("generating", "prefilling", "activities"):
            row[key] = [numbers(req, "tokens_per_second generated_tokens elapsed_seconds prompt_tokens speed")
                        for req in (item.get(key) or [])[:32] if isinstance(req, dict)]
        models.append(row)
    return {"active_models": {"models": models}}


def lm_studio(port):
    models = []
    for model in get(port, "/api/v1/models")["models"]:
        for instance in model.get("loaded_instances", []):
            name = instance.get("id") or model.get("key")
            if valid_name(name):
                context = (instance.get("config") or {}).get("context_length")
                models.append({"name": name, "context": context if numeric(context) else None})
                if len(models) == 64:
                    return models
    return models


def vllm(port):
    # /v1/models alone can be an unrelated OpenAI-compatible endpoint.
    metrics = get(port, "/metrics")
    if not re.search(r"^(?:# (?:HELP|TYPE) )?vllm:", metrics, re.M):
        raise ValueError("not vLLM")
    totals = {}
    for labels, raw in re.findall(r"^vllm:generation_tokens_total\{(.*)\}\s+([0-9.eE+-]+)", metrics, re.M):
        match = re.search(r'(?:^|,)\s*model_name=("(?:[^"\\]|\\.)*")', labels)
        if match:
            name = json.loads(match.group(1))
            value = float(raw)
            if numeric(value):
                totals[name] = totals.get(name, 0) + value
    ids = [entry.get("id") for entry in get(port, "/v1/models")["data"][:64]]
    return [{"name": name, "total": totals.get(name)} for name in dict.fromkeys(ids) if valid_name(name)]


def containers():
    # Never inherit a remote daemon or a remote Docker context from the SSH session.
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith("DOCKER_")}
    if os.name == "nt":
        endpoint = "npipe:////./pipe/docker_engine"
    else:
        sockets = [Path("/var/run/docker.sock"), Path.home() / ".docker/run/docker.sock",
                   Path("/run/user") / str(os.getuid()) / "docker.sock"]
        endpoint = "unix://" + str(next(p for p in sockets if p.is_socket()))
    cmd = ["docker", "--host", endpoint, "stats", "--no-stream", "--format",
           '{"name":{{json .Name}},"cpu":{{json .CPUPerc}},"memory":{{json .MemUsage}}}']
    output = subprocess.run(cmd, env=env, timeout=4, check=True, stdin=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, stdout=subprocess.PIPE).stdout
    if len(output) > LIMIT:
        raise ValueError("too many containers")
    rows = []
    for line in output.splitlines()[:256]:
        row = json.loads(line)
        if not valid_name(row.get("name")):
            continue
        cpu = row["cpu"].rstrip("%")
        memory = row["memory"].split("/")[0].strip()
        rows.append({"name": row["name"], "cpu": float(cpu) if re.fullmatch(r"\d+(?:\.\d+)?", cpu) else None,
                     "memory": memory if re.fullmatch(r"\d+(?:\.\d+)?\s*[KMGTPE]?i?B", memory) else None})
    return sorted(rows, key=lambda item: item["name"])


def tool(argv, seconds=2):
    result = subprocess.run(argv, env=dict(os.environ, LC_ALL="C"), check=True, timeout=seconds,
                            stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            stdout=subprocess.PIPE).stdout
    if len(result) > LIMIT:
        raise ValueError("too many rows")
    return result.decode("utf-8", errors="replace")


# GPU identity is scoped to one machine. Never transport serial numbers, GPU
# UUIDs, PCI paths or Windows device instance paths.
def device_id(vendor, identity):
    return hashlib.sha256((vendor + ":" + identity).encode()).hexdigest()[:24]


def measurement(text, divisor=1, limit=1e9):
    try:
        n = float(text) / divisor
        if math.isfinite(n) and 0 <= n <= limit:
            return n
    except (TypeError, ValueError):
        pass
    return None


def nvidia_cards(output):
    cards = []
    for row in csv.reader(output.splitlines(), skipinitialspace=True):
        if len(row) != 10:
            continue
        idx, uuid, bus, name, load, temp, power, fan, used, total = (s.strip() for s in row)
        if not idx.isdecimal() or len(idx) > 4 or int(idx) > 1023:
            continue
        identity = uuid if uuid.startswith("GPU-") and len(uuid) > 4 else bus
        if not identity or identity.upper() in ("N/A", "[N/A]", "[NOT SUPPORTED]", "NOT SUPPORTED"):
            identity = "index-" + idx
        cards.append(dict(id=device_id("nvidia", identity), index=int(idx), vendor="NVIDIA",
                          name=name if valid_name(name) and name != "N/A" else "NVIDIA",
                          load=measurement(load, limit=100), temperature=measurement(temp, limit=150),
                          watts=measurement(power, limit=5000), fan=measurement(fan, limit=100),
                          used=measurement(used, 1024), total=measurement(total, 1024)))
    return cards


def field(path):
    try:
        return path.read_text().strip()
    except (OSError, UnicodeError):
        return ""


def drm_cards(root, nvidia_seen):
    for card in sorted(root.glob("card[0-9]*")):
        if not card.name[4:].isdecimal():
            continue
        d = card / "device"
        vendor = {"0x1002": "AMD", "0x8086": "Intel", "0x10de": "NVIDIA"}.get(field(d / "vendor"))
        if not vendor or (vendor == "NVIDIA" and nvidia_seen):
            continue
        model = field(d / "product_name")
        pci = field(d / "device")
        fallback = (vendor + " " + pci) if re.fullmatch("0x[0-9a-fA-F]{4}", pci) else vendor
        data = dict(id=device_id(vendor, str(d.resolve())), vendor=vendor,
                    name=model if valid_name(model) else fallback,
                    load=measurement(field(d / "gpu_busy_percent"), limit=100),
                    used=measurement(field(d / "mem_info_vram_used"), 2**30),
                    total=measurement(field(d / "mem_info_vram_total"), 2**30))
        for hw in sorted((d / "hwmon").glob("hwmon*")):
            for key, path, div in (("temperature", "temp1_input", 1000), ("watts", "power1_average", 1e6),
                                   ("watts", "power1_input", 1e6), ("rpm", "fan1_input", 1)):
                if data.get(key) is None:
                    data[key] = measurement(field(hw / path), div)
        yield data


def windows_info():
    script = r"""
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    $video = @(Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID)
    @{cpu=$cpu;video=$video} | ConvertTo-Json -Depth 3 -Compress
    """
    return json.loads(tool(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", script], 3))


def inventory():
    result = {"version": 1, "threads": os.cpu_count()}
    cpu = ""
    cards = []
    if sys.platform != "darwin":
        try:
            fields = "index,uuid,pci.bus_id,name,utilization.gpu,temperature.gpu,power.draw,fan.speed,memory.used,memory.total"
            cards = nvidia_cards(tool(["nvidia-smi", "--query-gpu=" + fields, "--format=csv,noheader,nounits"]))
        except (OSError, ValueError, subprocess.SubprocessError, csv.Error):
            pass
    try:
        if sys.platform.startswith("linux"):
            for line in field(Path("/proc/cpuinfo")).splitlines():
                if line.split(":")[0].strip() in ("model name", "Hardware"):
                    cpu = line.partition(":")[2].strip()
                    if cpu:
                        break
            cards.extend(drm_cards(Path("/sys/class/drm"), bool(cards)))
        elif sys.platform == "darwin":
            cpu = tool(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"]).strip()
        elif os.name == "nt":
            info = windows_info()
            cpu = info.get("cpu") or ""
            have_nvidia = bool(cards)
            for item in info.get("video", []):
                identity = item.get("PNPDeviceID") or ""
                vendor = next((v for token, v in (("VEN_10DE", "NVIDIA"), ("VEN_1002", "AMD"),
                                                  ("VEN_8086", "Intel")) if token in identity.upper()), None)
                if not vendor or (have_nvidia and vendor == "NVIDIA"):
                    continue
                model = item.get("Name")
                cards.append(dict(id=device_id(vendor, identity), vendor=vendor,
                                  name=model if valid_name(model) else vendor))
    except (OSError, ValueError, subprocess.SubprocessError, TypeError, AttributeError):
        pass
    if valid_name(cpu):
        result["cpu"] = " ".join(cpu.split())
    unique = {}
    for card in cards:
        unique.setdefault(card["id"], card)
    devices = sorted(unique.values(), key=lambda d: (d.get("index", 1024), d["id"]))
    taken = {c["index"] for c in devices if "index" in c}
    for c in devices[:32]:
        if "index" not in c:
            c["index"] = next(i for i in range(1024) if i not in taken)
            taken.add(c["index"])
    result["cards"] = devices[:32]
    if len(devices) > 32:
        result["truncated"] = True
    return result


def gpu_processes(output):
    # SM is per GPU. A process on two boards never exceeds 100% in the list.
    readings = {}
    columns = None
    for line in output.splitlines():
        fields = line.lstrip("# ").split()
        if line.lstrip().startswith("#"):
            if all(key in fields for key in ("gpu", "pid", "sm")):
                columns = [fields.index(key) for key in ("gpu", "pid", "sm")]
            continue
        if not columns:
            continue
        try:
            index, pid, sm = (int(fields[i]) for i in columns)
            if pid > 0 and 0 <= index <= 1023 and 0 <= sm <= 100:
                readings.setdefault(pid, {})[index] = sm
        except (IndexError, ValueError):
            continue
    return readings


def gpu_percent(output):
    return {pid: max(items.values()) for pid, items in gpu_processes(output).items()}


def process_list(rows, gpu):
    selected = []
    for pid, name, cpu, ram in rows:
        name = name.replace("\\", "/").split("/")[-1]
        if not valid_name(name) or not numeric(ram):
            continue
        devices = gpu.get(pid)
        value = max(devices.values()) if isinstance(devices, dict) and devices else devices
        selected.append({"name": name[:64], "cpu": cpu if numeric(cpu) else None,
                         "memory": ram, "gpu": value if numeric(value) and value <= 100 else None})
        if isinstance(devices, dict) and devices:
            selected[-1]["gpuIndices"] = sorted(devices)[:32]
    chosen = {}
    for field in ("cpu", "memory", "gpu"):
        top = sorted((x for x in selected if x[field] is not None), key=lambda x: -x[field])[:5]
        for item in top:
            chosen[id(item)] = item
    return list(chosen.values())


def linux_tasks():
    for directory in Path("/proc").glob("[0-9]*"):
        try:
            # Only the short task name, CPU ticks, start time and RSS. Never read cmdline.
            data = (directory / "stat").read_text()
            end = data.rindex(")")
            name = data[data.index("(")+1:end]
            fields = data[end+1:].split()
            yield (int(directory.name), fields[19]), (name, int(fields[11])+int(fields[12]), int(fields[21]))
        except (OSError, UnicodeError, ValueError, IndexError):
            continue


def diagnostics():
    gpu = {}
    rows = []
    if sys.platform.startswith("linux"):
        uptime = float(Path("/proc/uptime").read_text().split()[0])
        ticks, page = os.sysconf("SC_CLK_TCK"), os.sysconf("SC_PAGE_SIZE")
        start = time.monotonic()
        old = dict(linux_tasks())
        time.sleep(0.25)
        scale = 100 / (ticks * (time.monotonic() - start))
        for key, (name, current, rss) in linux_tasks():
            cpu = (current - old[key][1]) * scale if key in old else None
            rows.append((key[0], name, cpu, rss * page))
        if Path("/dev/nvidiactl").exists() or Path("/dev/nvidia0").exists():
            try:
                gpu = gpu_processes(tool(["nvidia-smi", "pmon", "-c", "1", "-s", "u"]))
            except (OSError, ValueError, subprocess.SubprocessError):
                pass
    elif sys.platform == "darwin":
        boot = tool(["/usr/sbin/sysctl", "-n", "kern.boottime"])
        uptime = time.time() - int(re.search(r"\bsec\s*=\s*(\d+)", boot).group(1))
        for line in tool(["/bin/ps", "-axo", "pid=,pcpu=,rss=,comm="]).splitlines():
            try:
                pid, cpu, rss, name = line.strip().split(None, 3)
                rows.append((int(pid), name, float(cpu), int(rss)*1024))
            except ValueError:
                continue
    elif os.name == "nt":
        command = r"""
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $os = Get-CimInstance Win32_OperatingSystem
        $procs = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process |
          Where-Object IDProcess -gt 0 | Select-Object IDProcess,Name,PercentProcessorTime,WorkingSet)
        $engines = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction SilentlyContinue |
          Where-Object UtilizationPercentage -gt 0 | Select-Object Name,UtilizationPercentage)
        @{up=((Get-Date)-$os.LastBootUpTime).TotalSeconds; rows=$procs; gpu=$engines} | ConvertTo-Json -Depth 4 -Compress
        """
        data = json.loads(tool(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command], 5))
        uptime = data["up"]
        for item in data["gpu"]:
            match = re.match(r"pid_(\d+)_", item["Name"])
            if match:
                pid = int(match.group(1))
                gpu[pid] = max(gpu.get(pid, 0), float(item["UtilizationPercentage"]))
        for item in data["rows"]:
            rows.append((int(item["IDProcess"]), item["Name"], float(item["PercentProcessorTime"]),
                         int(item["WorkingSet"])))
    else:
        raise ValueError("unsupported system")
    return {"bootSeconds": uptime, "processes": process_list(rows, gpu)}


def snapshot(docker_only=False, with_inventory=True):
    result = {"version": 1}
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        jobs = {"containers": pool.submit(containers), "diagnostics": pool.submit(diagnostics)}
        if with_inventory:
            jobs["hardware"] = pool.submit(inventory)
        if not docker_only:
            config = HOME / "ports.json"
            ports = json.loads(config.read_text()) if config.is_file() else {}
            for name, reader in (("ollama", ollama), ("omlx", omlx), ("lmStudio", lm_studio), ("vllm", vllm)):
                port = ports.get(name, DEFAULT_PORTS[name])
                if type(port) is int and 0 < port <= 65535:
                    jobs[name] = pool.submit(reader, port)
        for job in concurrent.futures.as_completed(jobs.values()):
            key = next(name for name, future in jobs.items() if job is future)
            try:
                if key == "diagnostics":
                    result.update(job.result())
                    continue
                result[key] = job.result()
                if key == "vllm":
                    result["uptime"] = time.monotonic()
            except Exception:
                # Fail independently. Do not forward exception text or service responses.
                continue
    result.setdefault("uptime", time.monotonic())
    return result


def install():
    HOME.mkdir(mode=0o700, exist_ok=True)
    target = HOME / "collector.py"
    content = Path(__file__).read_bytes()
    if target.is_file() and target.read_bytes() == content:
        return
    with tempfile.NamedTemporaryFile(dir=HOME, delete=False) as tmp:
        tmp.write(content)
    try:
        os.replace(tmp.name, target)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def setup(check=False):
    import locale
    lang = (locale.getlocale()[0] or os.environ.get("LANG", "en")).lower()
    def tr(pt, en):
        return pt if lang.startswith(("pt", "portuguese")) else en

    if sys.version_info < (3, 9):
        sys.exit(tr("Requer Python 3.9+.", "Requires Python 3.9+."))
    source = Path(__file__).read_bytes()
    compile(source, "collector.py", "exec")
    config = HOME / "ports.json"
    if config.exists():
        ports = json.loads(config.read_text())
        if not isinstance(ports, dict) or any(k not in DEFAULT_PORTS or type(v) is not int
                                              or not 0 <= v <= 65535 for k, v in ports.items()):
            sys.exit(tr("Confira o arquivo ports.json.", "Check ports.json."))
    if check:
        print(tr("Python e coletor verificados. Nenhuma alteração.", "Python and collector verified. No changes."))
        return
    target = HOME / "collector.py"
    if not target.is_file() or target.read_bytes() != source:
        print(tr("GrumpyLab · Instalar ou atualizar ~/.grumpylab/collector.py neste usuário?",
                 "GrumpyLab · Install or update ~/.grumpylab/collector.py for this user?"))
        if input("[s/y/N] ").strip().lower() not in ("y", "s"):
            print(tr("Cancelado.", "Canceled."))
            return
        install()
    if target.read_bytes() != source:
        sys.exit(tr("Falha na verificação da cópia.", "Copy verification failed."))
    print(tr("Coletor pronto. Ative Coletor local na máquina no GrumpyLab.",
             "Collector ready. Enable Local collector on this machine in GrumpyLab."))
    print(tr("As permissões SSH e Docker foram mantidas.", "SSH and Docker permissions are unchanged."))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    options = parser.add_mutually_exclusive_group()
    options.add_argument("--check", action="store_true")
    options.add_argument("--setup", action="store_true")
    options.add_argument("--install", action="store_true")
    options.add_argument("--docker-only", action="store_true")
    options.add_argument("--inventory", action="store_true")
    parser.add_argument("--no-inventory", action="store_true")
    args = parser.parse_args()
    if args.setup or args.check:
        try:
            setup(args.check)
        except (ValueError, OSError, EOFError, KeyboardInterrupt):
            sys.exit("Check permissions and ports.json / Confira permissões e ports.json")
    elif args.inventory:
        print(json.dumps(inventory(), separators=(",", ":"), allow_nan=False))
    elif args.install:
        install()
    else:
        print(json.dumps(snapshot(args.docker_only, not args.no_inventory), separators=(",", ":"), allow_nan=False))
