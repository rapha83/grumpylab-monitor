"""Interactive setup for a private, read-only GrumpyLab endpoint."""
import argparse
import locale
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import webbrowser

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from monitor import ROOT, Access, Reader, code, read, write
from provision import PLATFORM, interfaces, invitation, provision, qr_page
import startup
import qrcode

PT = (locale.getlocale()[0] or os.environ.get("LANG", "en")).lower().startswith(("pt", "portuguese"))


def t(pt, en):
    return pt if PT else en


def yes(pt, en):
    return input(t(pt + " [s/N] ", en + " [y/N] ")).strip().lower() in ("s", "y")


def choose(values, title):
    print(title)
    for i, value in enumerate(values, 1):
        print(f"  {i}  {value}")
    answer = input("> ").strip()
    if not answer.isdecimal() or not 1 <= int(answer) <= len(values):
        raise ValueError("Selection")
    return int(answer) - 1


def valid_name(name):
    import unicodedata
    return (name == name.strip() and 1 <= len(name) <= 32 and name.isprintable()
            and all(not unicodedata.category(ch).startswith("C") for ch in name))


def pair():
    if not startup.active():
        raise RuntimeError("Offline")
    a = Access(ROOT)
    if read(ROOT / "offer.json", {}).get("expires", 0) > time.time():
        raise RuntimeError(t("Já existe um QR ativo. Aguarde até três minutos.", "QR already active. Wait up to three minutes."))
    offer = a.start()
    path = ROOT / "qr-current.html"
    try:
        text = invitation(ROOT, offer)
        title = t("Leia o código no GrumpyLab", "Scan with GrumpyLab")
        hint = t("Uso único · 3 minutos · Volte ao terminal para confirmar",
                 "Single use · 3 minutes · Return to the terminal to confirm")
        write(path, qr_page(text, title, hint).encode())
        print(title, "·", hint)
        if (sys.platform == "linux" and not os.getenv("DISPLAY") and not os.getenv("WAYLAND_DISPLAY")) or not webbrowser.open(path.as_uri()):
            qr = qrcode.QRCode(border=4)
            qr.add_data(text)
            qr.make()
            qr.print_ascii(invert=True)
        print(t("Ajustes → Conexões → Gerenciar máquinas → + → Escanear QR Code",
                "Settings → Connections → Manage machines → + → Scan QR Code"))
        while a.valid(offer["id"]):
            key = a.pending(offer["id"])
            if key:
                break
            time.sleep(0.25)
        else:
            raise ValueError("Expired")
        path.unlink(missing_ok=True)
        print(t("Feche a aba do QR. Compare este código com o do aparelho.",
                "Close the QR tab. Compare this code with the device."))
        value = code(key)
        print(value[:4], value[4:])
        if not yes("Os códigos coincidem e você autoriza a leitura?", "Do the codes match and do you authorize monitoring?"):
            return
        label = input(t("Nome do aparelho [opcional] ", "Device name [optional] ")).strip() or value
        if not valid_name(label):
            raise ValueError("Label")
        a.approve(offer["id"], key, value, label)
        print(t("Leitura autorizada. Confira a primeira amostra no app.",
                "Monitoring authorized. Check the first reading in the app."))
    finally:
        if read(ROOT / "offer.json", {}).get("id") == offer["id"]:
            path.unlink(missing_ok=True)
        a.close(offer["id"])


def apply_install(cfg):
    # Preserve only the managed service files in memory. The host identity
    # and device registry stay in place throughout repair and rollback.
    if ROOT.is_symlink() or ROOT.parent.is_symlink():
        raise ValueError("Directory")
    files = [ROOT / name for name in ("probe.txt", "monitor.py", "collector.py", "config.json")]
    if any(path.is_symlink() for path in files):
        raise ValueError("Service files")
    previous = {path: path.read_bytes() if path.exists() else None for path in files}
    restart = previous[ROOT / "config.json"] is not None and startup.registered()
    startup.stop()
    attempted_start = False
    try:
        provision(ROOT, cfg)
        Reader(ROOT, cfg).run("hardware")
        attempted_start = True
        startup.start()
    except (Exception, KeyboardInterrupt):
        if attempted_start:
            startup.stop()
        for path, content in previous.items():
            if content is None:
                path.unlink(missing_ok=True)
            else:
                write(path, content)
        if restart:
            startup.start()
        raise


def install():
    if not PLATFORM:
        raise ValueError("Platform")
    addresses = interfaces()
    if not addresses:
        raise RuntimeError("Network")
    print("✓", PLATFORM, "· Python", sys.version.split()[0])
    for tool in ("macmon", "nvidia-smi", "docker", "ollama"):
        if shutil.which(tool):
            print("✓", tool)
    if Path("/sys/module/amdgpu").exists():
        print("✓ AMD")
    if sys.platform == "linux" and not shutil.which("systemctl"):
        raise RuntimeError("systemd")
    old = read(ROOT / "config.json", {})
    name = input(t("Nome da máquina", "Machine name") + " [" + old.get("name", "Render") + "] ").strip()
    name = name or old.get("name", "Render")
    if not valid_name(name):
        raise ValueError("Name")
    address = addresses[choose(addresses, t("Endereço privado ou VPN", "Private or VPN address"))]
    default = old.get("port", 22940)
    port = int(input(t("Porta dedicada", "Dedicated port") + f" [{default}] ") or default)
    if not 1024 <= port <= 65535:
        raise ValueError("Port")
    extras = yes("Incluir modelos, processos e contêineres disponíveis?",
                 "Include available models, processes and containers?")
    cfg = dict(name=name, platform=PLATFORM, address=address, port=port, extras=extras)
    print(f"\n{name}  ·  {address}  ·  TCP {port}")
    print(t("Hardware, somente leitura. Inicia no login. Sem terminal ou tela remota.",
            "Read-only hardware monitoring. Starts at login. No terminal or remote desktop."))
    print(t("O SSH do sistema e o firewall serão mantidos. Use somente uma rede privada confiável.",
            "System SSH and firewall stay unchanged. Use a trusted private network only."))
    if old:
        print(t("As autorizações existentes serão mantidas. Alterar IP ou porta exige atualizar o app.",
                "Device authorizations are preserved. Update the app if the address or port changes."))
    if not yes("Instalar e iniciar o serviço deste usuário?", "Install and start this user's service?"):
        return
    apply_install(cfg)
    if yes("Gerar QR Code agora?", "Generate QR code now?"):
        pair()


def revoke():
    devices = read(ROOT / "devices.json", {})
    if not devices:
        print(t("Nenhum aparelho.", "No devices."))
        return
    labels = [name + "  ·  " + code(k) for k, name in devices.items()]
    index = choose(labels, t("Escolha o aparelho", "Choose device"))
    if yes("Revogar a leitura deste aparelho?", "Revoke monitoring for this device?"):
        Access(ROOT).revoke(list(devices)[index])
        print(t("Acesso revogado.", "Access revoked."))


def remove():
    if not yes("Desativar o serviço e apagar as autorizações e a identidade deste monitor?",
               "Disable the service and delete this monitor's authorizations and identity?"):
        return
    startup.stop()
    for name in ("config.json", "devices.json", "host", "monitor.py", "probe.txt", "collector.py",
                 "offer.json", "pending.json", "running.json", "receipt.json"):
        (ROOT / name).unlink(missing_ok=True)
    for path in ROOT.glob("qr-*.html"):
        path.unlink(missing_ok=True)
    print(t("Serviço removido. Ambiente Python preservado em", "Service removed. Python environment kept in"), ROOT / "env")


def main():
    global PT
    parser = argparse.ArgumentParser()
    parser.add_argument("--lang", choices=("pt", "en"))
    opts = parser.parse_args()
    if opts.lang:
        PT = opts.lang == "pt"
    os.umask(0o077)
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        sys.exit(t("Execute sem sudo.", "Run without sudo."))
    print("GrumpyLab 1.0.0 ·", t("Monitoramento", "Monitoring"))
    actions = [(t("Instalar ou reparar", "Install or repair"), install)]
    if (ROOT / "config.json").exists():
        actions += [(t("Parear aparelho", "Pair device"), pair),
                    (t("Revogar aparelho", "Revoke device"), revoke),
                    (t("Remover serviço", "Remove service"), remove)]
    actions.append((t("Sair", "Exit"), lambda: None))
    actions[choose([a[0] for a in actions], t("Escolha uma opção", "Choose an option"))][1]()


if __name__ == "__main__":
    try:
        main()
    except (EOFError, KeyboardInterrupt):
        sys.exit(t("Cancelado.", "Canceled."))
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        print(t("Confira a rede, a porta, o login e a validade do QR.", "Check network, port, login and QR validity."))
        sys.exit(str(exc))
