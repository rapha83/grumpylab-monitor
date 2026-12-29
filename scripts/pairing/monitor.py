"""Isolated GrumpyLab monitor. No OS logins, shell, PTY, forwarding or SFTP."""
import asyncio
import base64
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import tempfile
import time

import asyncssh

ROOT = Path.home() / ".grumpylab" / "pair-v1"
PRIVATE = tuple(ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7"))
WINDOWS = 'powershell.exe -NoProfile -NonInteractive -Command "py -3 -I (Join-Path $HOME \'.grumpylab\\collector.py\')"'
POSIX = 'python3 -I "$HOME/.grumpylab/collector.py"'


def local(address):
    if not isinstance(address, str) or "%" in address:
        return False
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    return any(ip in subnet for subnet in PRIVATE)


def write(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
    try:
        os.replace(f.name, path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def save(path, data):
    write(path, json.dumps(data, separators=(",", ":")).encode())


def read(path, fallback=None):
    try:
        return json.loads(path.read_bytes())
    except FileNotFoundError:
        return fallback


def code(key):
    return hashlib.sha256(base64.b64decode(key, validate=True)).hexdigest()[:8].upper()


class Access:
    def __init__(self, root):
        self.root = root

    def registered(self, key):
        return key in read(self.root / "devices.json", {})

    def start(self):
        ticket = {"id": secrets.token_hex(16), "expires": int(time.time()) + 180}
        save(self.root / "offer.json", ticket)
        return ticket

    def valid(self, token):
        ticket = read(self.root / "offer.json")
        return bool(ticket and ticket["expires"] > time.time() and
                    secrets.compare_digest(ticket["id"], token))

    def request(self, token, key):
        if not self.valid(token):
            return False
        path = self.root / "pending.json"
        previous = read(path)
        if previous and previous["id"] == token:
            return previous["key"] == key
        save(path, {"id": token, "key": key})
        return True

    def pending(self, token):
        item = read(self.root / "pending.json")
        if item and self.valid(token) and item["id"] == token:
            return item["key"]
        return None

    def close(self, token):
        for name in ("offer.json", "pending.json"):
            path = self.root / name
            if read(path, {}).get("id") == token:
                path.unlink(missing_ok=True)

    def approve(self, token, key, confirmation, label):
        if not key or self.pending(token) != key or code(key) != confirmation:
            raise ValueError("Expired or mismatched request")
        keys = read(self.root / "devices.json", {})
        keys.setdefault(key, label)
        save(self.root / "devices.json", keys)
        save(self.root / "receipt.json", {"tokenHash": hashlib.sha256(token.encode()).hexdigest(),
                                         "key": key, "expires": int(time.time()) + 30})
        self.close(token)

    def approved(self, token, key):
        receipt = read(self.root / "receipt.json", {})
        return (receipt.get("expires", 0) > time.time() and receipt["key"] == key
                and receipt["tokenHash"] == hashlib.sha256(token.encode()).hexdigest()
                and self.registered(key))

    def revoke(self, key):
        keys = read(self.root / "devices.json", {})
        del keys[key]
        if read(self.root / "receipt.json", {}).get("key") == key:
            (self.root / "receipt.json").unlink(missing_ok=True)
        save(self.root / "devices.json", keys)


class MonitorSSH(asyncssh.SSHServer):
    def __init__(self, access):
        self.access = access
        self.key = self.user = None

    def connection_made(self, conn):
        peer = conn.get_extra_info("peername")[0]
        if not local(peer) and not ipaddress.ip_address(peer).is_loopback:
            conn.close()

    def public_key_auth_supported(self):
        return True

    def validate_public_key(self, username, key):
        if key.get_algorithm() != "ssh-ed25519":
            return False
        blob = base64.b64encode(key.public_data).decode()
        if username == "monitor":
            allowed = self.access.registered(blob)
        else:
            allowed = (username.startswith("pair-") and username.isascii()
                       and self.access.valid(username[5:]))
        if allowed:
            self.user, self.key = username, blob
        return allowed


class Reader:
    def __init__(self, root, config):
        self.root = root
        self.config = config
        self.hardware = (root / "probe.txt").read_text(encoding="utf8")
        self.cache = {}
        self.locks = {k: asyncio.Lock() for k in ("hardware", "extra", "basic")}

    def kind(self, command):
        if command == self.hardware:
            return "hardware"
        if self.config["extras"]:
            if self.config["platform"] == "windows":
                return "extra" if command == WINDOWS else None
            if command == POSIX:
                return "extra"
            if command == POSIX + " --docker-only":
                return "basic"
        return None

    def run(self, kind):
        # Execute only the bundled probe or the fixed collector. Never interpolate SSH input.
        if kind == "hardware":
            if sys.platform == "win32":
                exe = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
                script = self.hardware.split('-Command "', 1)[1].removesuffix('"')
                args = [str(exe), "-NoProfile", "-NonInteractive", "-Command", script]
            else:
                args = ["/bin/sh", str(self.root / "probe.txt")]
        elif kind in ("basic", "extra"):
            args = [sys.executable, "-I", str(self.root / "collector.py")]
            args.append("--no-inventory")
            if kind == "basic":
                args.append("--docker-only")
        else:
            raise ValueError("Invalid reading")
        result = subprocess.run(args, cwd=self.root, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                check=True, timeout=7)
        if not 0 < len(result.stdout) <= 1048576:
            raise ValueError("Invalid sample")
        return result.stdout.decode("utf8", "replace")

    def inventory(self):
        try:
            data = subprocess.run([sys.executable, "-I", str(self.root / "collector.py"), "--inventory"],
                                  cwd=self.root, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, timeout=5.5, check=True).stdout
            if len(data) <= 65536:
                return "\nGL-HW/1 " + data.decode("ascii").strip() + "\n"
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        return ""

    async def sample(self, kind):
        async with self.locks[kind]:
            previous, text = self.cache.get(kind, (-1, None))
            if time.monotonic() - previous >= 0.5:
                if kind == "hardware":
                    text, more = await asyncio.gather(asyncio.to_thread(self.run, kind),
                                                      asyncio.to_thread(self.inventory))
                    # Keep the base sample if the optional inventory would exceed the app limit.
                    if len(text.encode("utf8")) + len(more.encode("utf8")) <= 1_048_576:
                        text += more
                else:
                    text = await asyncio.to_thread(self.run, kind)
                self.cache[kind] = time.monotonic(), text
            return text


async def listen(root, config):
    access = Access(root)
    reader = Reader(root, config)

    async def process(p):
        # This runs after AsyncSSH has verified the signed public-key authentication.
        owner = p.get_extra_info("connection").get_owner()
        user, key = owner.user, owner.key
        try:
            if user.startswith("pair-"):
                if p.command == "grumpylab-pair-v1" and access.request(user[5:], key):
                    p.stdout.write("pending")
                elif p.command == "grumpylab-status-v1" and access.approved(user[5:], key):
                    p.stdout.write("approved")
                elif p.command == "grumpylab-status-v1" and access.pending(user[5:]) == key:
                    p.stdout.write("pending")
                else:
                    return p.exit(1)
            elif user == "monitor" and access.registered(key):
                kind = reader.kind(p.command)
                if kind is None:
                    return p.exit(1)
                sample = await reader.sample(kind)
                if not access.registered(key):
                    return p.exit(1)
                p.stdout.write(sample)
            else:
                return p.exit(1)
            p.exit(0)
        except (ValueError, OSError, subprocess.SubprocessError):
            p.exit(1)

    return await asyncssh.listen(
        config["address"], config["port"], server_factory=lambda: MonitorSSH(access),
        server_host_keys=[str(root / "host")], config=None, process_factory=process,
        allow_pty=False, agent_forwarding=False, x11_forwarding=False, allow_scp=False,
        password_auth=False, kbdint_auth=False, host_based_auth=False, login_timeout=10)


async def serve():
    cfg = read(ROOT / "config.json")
    if not local(cfg["address"]) or not 1024 <= cfg["port"] <= 65535:
        raise ValueError("Choose a private IPv4 or IPv6 address and an unprivileged port.")
    async with await listen(ROOT, cfg) as server:
        save(ROOT / "running.json", {"pid": os.getpid(), "address": cfg["address"], "port": cfg["port"]})
        await server.wait_closed()


if __name__ == "__main__":
    os.umask(0o077)
    asyncio.run(serve())
