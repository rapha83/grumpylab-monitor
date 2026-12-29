"""Interactive, local Apple development build. Signing always stays with Xcode."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROFILE = Path.home() / "Library/Application Support/GrumpyLab/signing.json"
ENGLISH = not os.environ.get("LANG", "pt").lower().startswith("pt")


def tr(pt, en):
    return en if ENGLISH else pt


def require(ok, pt, en):
    if not ok:
        raise ValueError(tr(pt, en))


def capture(*args):
    return subprocess.check_output(args, cwd=ROOT, stderr=subprocess.DEVNULL)


def devices(rows):
    result = []
    for row in rows:
        if (row.get("simulator") is not False or row.get("platform") != "com.apple.platform.iphoneos"
                or row.get("interface") != "usb" or row.get("available") is not True):
            continue
        if not re.fullmatch(r"[A-Za-z0-9-]+", row.get("identifier", "")):
            continue
        if not re.match(r"^\d+", row.get("operatingSystemVersion", "")):
            continue
        result.append(row)
    return result


def select_device():
    rows = devices(json.loads(capture("xcrun", "xcdevice", "list", "--timeout=5")))
    if os.environ.get("DEVICE_UDID"):
        rows = [r for r in rows if r["identifier"] == os.environ["DEVICE_UDID"]]
    require(rows, "Conecte por USB, desbloqueie e confira o aparelho em Xcode → Devices and Simulators.",
            "Connect over USB, unlock and check the device in Xcode → Devices and Simulators.")
    for i, row in enumerate(rows, 1):
        name = "".join(c for c in row.get("name", "") if c.isprintable())
        print(f"{i}. {name} · {row['operatingSystemVersion'].split()[0]}")
    if len(rows) == 1:
        return rows[0]
    selected = input(tr("Número do aparelho > ", "Device number > ")).strip()
    require(selected.isdecimal() and 1 <= int(selected) <= len(rows), "Seleção inválida.", "Invalid selection.")
    return rows[int(selected) - 1]


def signing():
    saved = json.loads(PROFILE.read_text()) if PROFILE.exists() else {}
    print(tr("Para atualizar, mantenha a equipe e o identificador da instalação atual.",
             "For updates, keep the same team and bundle identifier as the current installation."))
    def ask(label, key):
        if os.environ.get(key):
            return os.environ[key]
        previous = saved.get(key, "")
        return input(label + (" [" + previous + "]" if previous else "") + " > ").strip() or previous
    team = ask("Apple Team ID", "DEVELOPMENT_TEAM")
    bundle = ask("Bundle ID", "BUNDLE_ID")
    require(re.fullmatch(r"[A-Z0-9]{10}", team), "Confira o Team ID no Xcode.", "Check the Team ID in Xcode.")
    require(re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle),
            "Confira o Bundle ID.", "Check the Bundle ID.")
    if saved and (saved.get("BUNDLE_ID") != bundle or saved.get("DEVELOPMENT_TEAM") != team):
        raise ValueError(tr("Assinatura diferente da salva. Revise o arquivo local antes de prosseguir.",
                            "Signing details differ. Review the local settings file before proceeding.") + " " + str(PROFILE))
    return team, bundle


def save_profile(team, bundle):
    PROFILE.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(mode="w", dir=PROFILE.parent, delete=False) as tmp:
        json.dump({"DEVELOPMENT_TEAM": team, "BUNDLE_ID": bundle}, tmp)
    os.replace(tmp.name, PROFILE)


def verify(app, team, bundle, udid):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    profile = plistlib.loads(capture("security", "cms", "-D", "-i", app / "embedded.mobileprovision"))
    expected = plistlib.loads((ROOT / "App/Info.plist").read_bytes())
    expires = profile.get("ExpirationDate")
    expiry_ok = isinstance(expires, datetime) and expires.replace(tzinfo=expires.tzinfo or timezone.utc) > datetime.now(timezone.utc)
    require(expiry_ok and all(info.get(k) == expected[k] for k in ("CFBundleShortVersionString", "CFBundleVersion"))
            and info["CFBundleIdentifier"] == bundle and team in profile["TeamIdentifier"]
            and profile["Entitlements"]["application-identifier"] == team + "." + bundle
            and udid in profile["ProvisionedDevices"],
            "O perfil não corresponde ao aparelho, equipe e app.", "Device, team or app does not match profile.")


def install():
    device = select_device()
    major = int(device["operatingSystemVersion"].split(".")[0])
    require(major >= 15, "Requer iOS 15 ou superior.", "Requires iOS 15 or later.")
    legacy = major < 17
    usb = os.environ.get("GRUMPYLAB_USB") or shutil.which("pymobiledevice3")
    if legacy:
        require(usb and os.access(usb, os.X_OK),
                "Para iOS 15/16, use o Xcode compatível e indique o pymobiledevice3 local em GRUMPYLAB_USB.",
                "For iOS 15/16, select a compatible Xcode and set GRUMPYLAB_USB to the local pymobiledevice3 executable.")
    team, bundle = signing()
    udid = device["identifier"]
    print(tr("A assinatura será feita pelo Xcode. A equipe e o Bundle ID serão salvos apenas neste Mac.",
             "Xcode will sign the app. Team and bundle ID will be saved only on this Mac."))
    print(tr("Transferência USB por ", "USB transfer with ") + ("pymobiledevice3" if legacy else "devicectl"))
    if not (ROOT / "Vendor/GrumpyRDP.xcframework").is_dir():
        print(tr("A compilação baixará as dependências nativas verificadas.", "The build will download verified native dependencies."))
    if input(tr("Compilar e instalar no aparelho selecionado? [s/N] ", "Build and install on this device? [y/N] ")).lower() not in ("s", "y"):
        return
    if not (ROOT / "Vendor/GrumpyRDP.xcframework").is_dir():
        subprocess.run(["bash", "scripts/build-desktop.sh"], cwd=ROOT, check=True)
    build = Path.home() / "Library/Caches/GrumpyLab/Build"
    cmd = ["xcodebuild", "-project", "GrumpyLab.xcodeproj", "-scheme", "GrumpyLab",
           "-configuration", "Release", "-destination", "id=" + udid, "-derivedDataPath", str(build),
           "-onlyUsePackageVersionsFromResolvedFile", "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration",
           "CODE_SIGN_STYLE=Automatic", "DEVELOPMENT_TEAM=" + team, "GRUMPYLAB_APP_ID=" + bundle, "build"]
    subprocess.run(cmd, cwd=ROOT, check=True)
    app = build / "Build/Products/Release-iphoneos/GrumpyLab.app"
    verify(app, team, bundle, udid)
    transfer = ([usb, "apps", "install", "--udid", udid, "--developer", app] if legacy else
                ["xcrun", "devicectl", "device", "install", "app", "--device", udid, app])
    subprocess.run(transfer, check=True)
    save_profile(team, bundle)
    print(tr("Instalação concluída.", "Installation complete."))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="Verify build tools only")
    args = parser.parse_args()
    require(sys.version_info >= (3, 9), "Requer Python 3.9+.", "Requires Python 3.9+.")
    require(sys.platform == "darwin" and shutil.which("xcodebuild"), "Requer Mac com Xcode.", "Requires a Mac with Xcode.")
    print(capture("xcodebuild", "-version").decode().strip())
    require((ROOT / "GrumpyLab.xcodeproj/project.pbxproj").is_file(), "Projeto ausente.", "Project missing.")
    if not (ROOT / "Vendor/GrumpyRDP.xcframework").is_dir():
        for tool in ("cmake", "ninja", "perl", "make", "curl", "shasum"):
            require(shutil.which(tool), "Instale " + tool, "Please install " + tool)
    if args.check:
        print(tr("Ferramentas disponíveis. Nenhum aparelho consultado.", "Build tools available. No device queried."))
        return
    install()


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError, EOFError, KeyboardInterrupt) as error:
        print(tr("Operação interrompida.", "Operation stopped."), str(error) if isinstance(error, ValueError) else
              tr("Confira o Xcode, a conta e o cabo USB.", "Check Xcode, the account and the USB cable."), file=sys.stderr)
        sys.exit(1)
