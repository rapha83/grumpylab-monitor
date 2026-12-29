"""Manage only the per-user login entry owned by this installer."""
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import time

import psutil
from monitor import ROOT, read, write

LABEL = "app.grumpylab.monitor.pair-v1"
SERVICE = ROOT / "monitor.py"
MARK = "# GrumpyLab pair-v1"


def command():
    binary = Path(sys.executable)
    if sys.platform == "win32":
        binary = binary.with_name("pythonw.exe")
    return [str(binary), "-I", "-B", str(SERVICE)]


def active():
    state = read(ROOT / "running.json", {})
    try:
        proc = psutil.Process(state["pid"])
        cfg = read(ROOT / "config.json")
        return (proc.cmdline()[1:] == command()[1:] and state["port"] == cfg["port"]
                and state["address"] == cfg["address"])
    except (KeyError, psutil.Error):
        return False


def entry():
    if sys.platform == "darwin":
        return Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
    return Path.home() / ".config/systemd/user" / (LABEL + ".service")


def call(*args, check=True):
    return subprocess.run(args, stdin=subprocess.DEVNULL, check=check, stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, timeout=20).returncode


def registered():
    if sys.platform != "win32":
        path = entry()
        return path.is_file() and not path.is_symlink() and MARK.encode() in path.read_bytes()
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run") as key:
            return winreg.QueryValueEx(key, LABEL)[0] == subprocess.list2cmdline(command())
    except FileNotFoundError:
        return False


def windows(enable):
    import winreg
    value = subprocess.list2cmdline(command())
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run") as key:
        try:
            previous = winreg.QueryValueEx(key, LABEL)[0]
            if previous != value:
                raise ValueError("Login entry conflict")
            if not enable:
                winreg.DeleteValue(key, LABEL)
        except FileNotFoundError:
            pass
        if enable:
            winreg.SetValueEx(key, LABEL, 0, winreg.REG_SZ, value)
            subprocess.Popen(command(), cwd=ROOT, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW)


def stop():
    if sys.platform == "win32":
        windows(False)
        if active():
            psutil.Process(read(ROOT / "running.json")["pid"]).terminate()
    elif entry().exists():
        path = entry()
        if path.is_symlink() or MARK.encode() not in path.read_bytes():
            raise ValueError("Login entry conflict")
        if sys.platform == "darwin":
            call("/bin/launchctl", "bootout", "gui/" + str(os.getuid()), str(path), check=False)
        else:
            call("systemctl", "--user", "disable", "--now", path.name)
        path.unlink()
    for _ in range(30):
        if not active():
            (ROOT / "running.json").unlink(missing_ok=True)
            return
        time.sleep(0.1)
    raise RuntimeError("Stop the running monitor first")


def start():
    if sys.platform == "win32":
        windows(True)
    else:
        path = entry()
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        if path.exists():
            raise ValueError("Login entry conflict")
        if sys.platform == "darwin":
            spec = dict(Label=LABEL, ProgramArguments=command(), Comment=MARK,
                        RunAtLoad=True, KeepAlive=True, ThrottleInterval=30,
                        WorkingDirectory=str(ROOT),
                        EnvironmentVariables={"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"})
            write(path, plistlib.dumps(spec))
            call("/bin/launchctl", "bootstrap", "gui/" + str(os.getuid()), str(path))
        else:
            def quote(arg):
                if any(c in arg for c in '\r\n'):
                    raise ValueError("Path")
                return '"' + arg.replace('\\', '\\\\').replace('"', '\\"').replace('%', '%%').replace('$', '$$') + '"'
            line = " ".join(map(quote, command()))
            data = (MARK + "\n[Unit]\nDescription=GrumpyLab\n[Service]\nExecStart=" + line +
                    "\nRestart=on-failure\nRestartSec=15\n[Install]\nWantedBy=default.target\n")
            write(path, data.encode())
            call("systemctl", "--user", "daemon-reload")
            call("systemctl", "--user", "enable", "--now", path.name)
    for _ in range(80):
        if active():
            return
        time.sleep(0.15)
    raise RuntimeError("Monitor did not start")
