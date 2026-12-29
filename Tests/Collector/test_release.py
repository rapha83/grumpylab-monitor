import importlib.util
import os
from pathlib import Path
import re
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("distribution", ROOT / "scripts/release.py")
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseTests(unittest.TestCase):
    def test_version_and_manifest(self):
        files = release.files(ROOT, source_only=True)
        version = release.version_for(files)
        self.assertIn("## Version " + version, files["README.md"].decode())
        for folder in ("App", "Sources", "Tests", "Native", "scripts", "docs"):
            for source in (ROOT / folder).rglob("*"):
                if source.suffix in (".swift", ".c", ".h", ".py", ".md", ".strings", ".command", ".cmd"):
                    self.assertIn(source.relative_to(ROOT).as_posix(), files)
        for path in files:
            if not path.endswith(".md"):
                continue
            for link in re.findall(r"\]\(([^)]+)\)", files[path].decode()):
                if "://" not in link and not link.startswith("#"):
                    target = (ROOT / path).parent / link.split("#")[0]
                    self.assertIn(target.resolve().relative_to(ROOT).as_posix(), files)

    def test_archives_preserve_launcher_and_skip_extra_files(self):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp)
            release.build(ROOT, out, source_only=True)
            files = sorted(out.glob("*.zip"))
            self.assertEqual(len(files), 2)
            for path in files:
                with ZipFile(path) as z:
                    names = [item.split("/", 1)[1] for item in z.namelist()]
                    self.assertFalse(any(name.startswith(("Vendor/", ".git/", ".build/")) for name in names))
                    self.assertTrue(release.SETUP.issubset(names))
                    self.assertTrue(z.getinfo(path.stem + "/scripts/Setup-GrumpyLab.command").external_attr >> 16 & 0o111)
                    if "Setup" in path.stem:
                        self.assertNotIn("App/Vault.swift", names)
                        self.assertIn("scripts/pairing/monitor.py", names)

    def test_filtered_files_and_symlinks(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp).resolve()
            for name in release.SETUP:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("fixture")
            (root / release.MANIFEST).write_text("\n".join(sorted(release.SETUP)))
            extra = root / "outside.txt"
            extra.write_text("ignored")
            self.assertNotIn("outside.txt", release.files(root))
            path = root / "scripts/collector.py"
            path.unlink()
            os.symlink(extra, path)
            with self.assertRaises(ValueError):
                release.files(root)
            path.unlink()
            path.write_text("ssh-ed25519 " + "A" * 10)
            with self.assertRaises(ValueError):
                release.files(root)

    def test_private_files_cannot_be_added_to_manifest(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp).resolve()
            for name in release.SETUP:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("fixture")
            for name in ("signing.json", "nested/ports.json", "private.p12", "key.pub",
                         "nested/.env", ".git/config", "nested/../LICENSE", "notes.log"):
                with self.subTest(name=name):
                    path = root / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text("fixture")
                    (root / release.MANIFEST).write_text("\n".join(sorted(release.SETUP | {name})))
                    with self.assertRaises(ValueError):
                        release.files(root)

    def test_distribution_includes_license_and_local_documentation(self):
        with tempfile.TemporaryDirectory() as temp:
            release.build(ROOT, Path(temp), source_only=True)
            for path in Path(temp).glob("*.zip"):
                with ZipFile(path) as archive:
                    entries = set(archive.namelist())
                    self.assertEqual(archive.read(path.stem + "/LICENSE"), (ROOT / "LICENSE").read_bytes())
                    self.assertFalse(any("/mock/" in item for item in entries))
                    for name in entries:
                        if not name.endswith(".md"):
                            continue
                        for link in re.findall(r"\]\(([^)]+)\)", archive.read(name).decode()):
                            if "://" not in link and not link.startswith("#"):
                                target = os.path.normpath(str(Path(name).parent / link.split("#")[0]))
                                self.assertIn(Path(target).as_posix(), entries)
