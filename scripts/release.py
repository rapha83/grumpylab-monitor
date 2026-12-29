"""Build local archives from the reviewed paths. Does not commit, publish or sign."""
import argparse
from hashlib import sha256
from pathlib import Path
import os
import plistlib
import re
import tempfile
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = "scripts/release-files.txt"
DOCS = {"architecture", "collector", "connections", "development", "distribution", "hardware",
        "installation", "pairing", "privacy", "remote-access", "usage"}
SETUP = {"LICENSE", "scripts/Install-Collector.cmd", "scripts/Install-Collector.command", "scripts/collector.py",
         "scripts/Setup-GrumpyLab.cmd", "scripts/Setup-GrumpyLab.command",
         "Sources/MonitorCore/Linux.swift", "Sources/MonitorCore/Probes.swift"} | {
             "docs/" + item + ".md" for item in DOCS}


def files(root, source_only=False):
    names = (root / MANIFEST).read_text(encoding="utf8").splitlines()
    if names != sorted(set(names)) or not SETUP.issubset(names):
        raise ValueError("Invalid release manifest")
    selected = {}
    for name in names:
        if source_only and name.startswith("Vendor/"):
            continue
        path = root / name
        if (not name or name != Path(name).as_posix() or Path(name).is_absolute()
                or (name != ".gitignore" and any(part.startswith(".") for part in Path(name).parts))
                or path.suffix.lower() in {".p12", ".key", ".mobileprovision", ".pem", ".cer", ".p8",
                                           ".pub", ".log", ".ipa", ".pfx", ".xcconfig", ".zip"}
                or path.name.lower() in {"signing.json", "profiles.json", "devices.json", "ports.json", "offer.json",
                                        "receipt.json", "running.json", "pending.json", "config.local.plist",
                                        "desktop-reference.json", "authorized_keys", "known_hosts"}
                or ".." in Path(name).parts or "\\" in name
                or not path.is_file() or path.resolve() != path):
            raise ValueError("Invalid or missing release file: " + name)
        data = path.read_bytes()
        if re.search(rb"/[U]sers/|-----BEGIN [A-Z ]*PRIVATE KEY-----|ssh-ed25519\s+AAAA|DEVELOPMENT_TEAM\s*=\s*[A-Z0-9]{10}\b", data):
            raise ValueError("Review local data in " + name)
        selected[name] = data
    return selected


def version_for(contents):
    app = plistlib.loads(contents["App/Info.plist"])
    for key in ["CFBundleShortVersionString", "CFBundleVersion"]:
        if f'{key}: "{app[key]}"' not in contents["project.yml"].decode("utf8"):
            raise ValueError("Project version mismatch")
    version = app["CFBundleShortVersionString"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or ("GrumpyLab " + version).encode() not in contents["scripts/pairing/wizard.py"]:
        raise ValueError("Wizard version mismatch")
    return version


def write_package(path, contents):
    with ZipFile(path, "w") as archive:
        for name in sorted(contents):
            entry = ZipInfo(path.stem + "/" + name)
            entry.create_system = 3
            entry.external_attr = (0o100755 if name.endswith((".command", ".sh")) else 0o100644) << 16
            archive.writestr(entry, contents[name], compress_type=ZIP_DEFLATED)
    with ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError("Archive could not be verified")
        for name, data in contents.items():
            if archive.read(path.stem + "/" + name) != data:
                raise ValueError("Archive differs from release files")


def build(root, out, source_only=False):
    selected = files(root, source_only)
    version = version_for(selected)
    bundles = {"GrumpyLab-Source-" + version: {k: v for k, v in selected.items() if not k.startswith("Vendor/")},
               "GrumpyLab-Setup-" + version: {k: v for k, v in selected.items() if k in SETUP or k.startswith("scripts/pairing/")}}
    if not source_only:
        bundles["GrumpyLab-" + version] = selected
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        checksums = []
        for name, contents in bundles.items():
            path = Path(tmp) / (name + ".zip")
            write_package(path, contents)
            checksums.append(sha256(path.read_bytes()).hexdigest() + "  " + path.name)
        marker = "GrumpyLab-" + version + ("-source" if source_only else "") + "-SHA256.txt"
        (Path(tmp) / marker).write_text("\n".join(checksums) + "\n", encoding="ascii")
        for name in list(key + ".zip" for key in bundles) + [marker]:
            os.replace(Path(tmp) / name, out / name)
    return checksums


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-only", action="store_true", help="Omit the native binary bundle")
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    for checksum in build(ROOT, args.out, args.source_only):
        print(checksum)
