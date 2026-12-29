"""Local resources used by the setup wizard. No application data in the source tree."""
import base64
from html import escape
import json
from pathlib import Path
import re
import sys
import textwrap

import asyncssh
import psutil
import qrcode

from monitor import local, read, save, write

HERE = Path(__file__).resolve().parent
PLATFORM = {"darwin": "macOS", "win32": "windows", "linux": "linux"}.get(sys.platform)


def interfaces():
    links = psutil.net_if_stats()
    return sorted({a.address for name, items in psutil.net_if_addrs().items()
                   if name in links and links[name].isup for a in items
                   if a.family.name in ("AF_INET", "AF_INET6") and local(a.address)})


def probe(platform):
    # Keep a single source of truth for both sides of the fixed SSH command.
    filename = "Linux.swift" if platform == "linux" else "Probes.swift"
    src = HERE.parents[1] / "Sources/MonitorCore" / filename
    name = "mac" if platform == "macOS" else platform
    found = re.search('static let ' + name + ' = #"""\n(.*?)\n    """#', src.read_text(encoding="utf8"), re.S)
    if not found:
        raise ValueError("Missing probe")
    return textwrap.dedent(found[1])


def provision(root, cfg):
    if cfg["platform"] != PLATFORM or not local(cfg["address"]) or not 1024 <= cfg["port"] <= 65535:
        raise ValueError("Configuration")
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if root.is_symlink() or root.parent.is_symlink():
        raise ValueError("Directory")
    key = root / "host"
    if not key.exists():
        if (root / "devices.json").exists():
            raise ValueError("Missing host identity")
        write(key, asyncssh.generate_private_key("ssh-ed25519").export_private_key())
    asyncssh.read_private_key(key)
    write(root / "probe.txt", probe(PLATFORM).encode())
    write(root / "monitor.py", (HERE / "monitor.py").read_bytes())
    write(root / "collector.py", (HERE.parent / "collector.py").read_bytes())
    save(root / "config.json", cfg)


def invitation(root, offer):
    cfg = read(root / "config.json")
    key = asyncssh.read_private_key(root / "host")
    payload = dict(v=1, **cfg, **offer, host=base64.b64encode(key.public_data).decode())
    return "GLPAIR:" + json.dumps(payload, ensure_ascii=True, separators=(",", ":"))


def qr_page(text, heading, hint):
    qr = qrcode.QRCode(border=4)
    qr.add_data(text)
    qr.make()
    matrix = qr.get_matrix()
    size = len(matrix)
    svg = ''.join(f'M{x} {y}h1v1h-1z' for y, row in enumerate(matrix) for x, cell in enumerate(row) if cell)
    return f"""<!doctype html><meta charset="utf-8">
<meta name="referrer" content="no-referrer">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<title>GrumpyLab</title><style>
body{{background:#0b0d10;color:white;text-align:center;font:17px system-ui;margin:6vh auto}}
main{{border-radius:18px;background:#14171c;border:1px solid #292f38;padding:22px;max-width:540px;margin:auto}}
b{{color:#69e8b0}} h2{{font-size:20px}} p{{color:#aebaca}}
svg{{background:white;border-radius:12px;width:min(72vh,90%,480px);shape-rendering:crispEdges}}</style>
<main><b>GrumpyLab</b><h2>{escape(heading)}</h2>
<svg viewBox="0 0 {size} {size}"><path d="{svg}"/></svg><p>{escape(hint)}</p></main>"""
