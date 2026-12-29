import importlib.util
import json
import plistlib
from datetime import datetime
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("setup_app", ROOT / "scripts/setup_app.py")
app = importlib.util.module_from_spec(spec)
spec.loader.exec_module(app)


class SetupTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.device = {"name": "Tablet", "platform": "com.apple.platform.iphoneos", "identifier": "fixture",
                       "operatingSystemVersion": "16.0", "available": True, "interface": "usb", "simulator": False}

    def test_collector_install_check_cancel_and_update(self):
        command = ["sh", ROOT / "scripts/Install-Collector.command"]
        env = dict(os.environ, HOME=str(self.home))
        def invoke(args, answer=""):
            return subprocess.run(command + args, env=env, input=answer, text=True, capture_output=True)
        dest = self.home / ".grumpylab"
        self.assertEqual(invoke(["--check"]).returncode, 0)
        self.assertEqual(invoke([], "n\n").returncode, 0)
        self.assertFalse(dest.exists())
        self.assertEqual(invoke([], "s\n").returncode, 0)
        installed = dest / "collector.py"
        original = installed.read_bytes()
        self.assertEqual(original, (ROOT / "scripts/collector.py").read_bytes())
        (dest / "ports.json").write_text('{"ollama":0}')
        self.assertEqual(invoke([]).returncode, 0)
        installed.write_text("# old")
        self.assertEqual(invoke([], "y\n").returncode, 0)
        self.assertEqual(original, installed.read_bytes())
        self.assertEqual((dest / "ports.json").read_text(), '{"ollama":0}')
        (dest / "ports.json").write_text("invalid")
        self.assertNotEqual(invoke(["--check"]).returncode, 0)

    def test_device_filters(self):
        rows = [self.device] + [dict(self.device, **{k: v}) for k, v in (
            ("available", False), ("interface", "network"), ("simulator", True),
            ("platform", "com.apple.platform.macosx"), ("identifier", "bad,name"))]
        self.assertEqual(app.devices(rows), [self.device])
        with patch.dict(os.environ, {"DEVICE_UDID": "other"}), patch.object(app, "capture", return_value=json.dumps(rows)):
            with self.assertRaises(ValueError):
                app.select_device()

    def test_different_identity_cannot_replace_saved_signing(self):
        with patch.object(app, "PROFILE", self.home / "signing.json"), \
             patch.dict(os.environ, {"DEVELOPMENT_TEAM": "A"*10, "BUNDLE_ID": "example.fixture"}):
            app.save_profile(*app.signing())
            self.assertEqual(app.PROFILE.stat().st_mode & 0o777, 0o600)
            self.assertEqual(len(json.loads(app.PROFILE.read_text())), 2)
            with patch.dict(os.environ, {"BUNDLE_ID": "example.other"}):
                with self.assertRaises(ValueError):
                    app.signing()

    def test_rejects_expired_profile_or_stale_build_before_transfer(self):
        team = "A" * 10
        bundle = "example.fixture"
        metadata = plistlib.loads((ROOT / "App/Info.plist").read_bytes())
        metadata["CFBundleIdentifier"] = bundle
        info = self.home / "Info.plist"
        info.write_bytes(plistlib.dumps(metadata))
        profile = dict(TeamIdentifier=[team], ProvisionedDevices=["fixture"],
                       Entitlements={"application-identifier": team + "." + bundle},
                       ExpirationDate=datetime(2099, 1, 1))
        with patch.object(app.subprocess, "run"), patch.object(app, "capture") as capture:
            capture.return_value = plistlib.dumps(profile)
            app.verify(self.home, team, bundle, "fixture")
            for key in ["CFBundleShortVersionString", "CFBundleVersion"]:
                info.write_bytes(plistlib.dumps(dict(metadata, **{key: "obsolete"})))
                with self.assertRaises(ValueError):
                    app.verify(self.home, team, bundle, "fixture")
            info.write_bytes(plistlib.dumps(metadata))
            for expiry in [datetime(2000, 1, 1), "invalid"]:
                capture.return_value = plistlib.dumps(dict(profile, ExpirationDate=expiry))
                with self.assertRaises(ValueError):
                    app.verify(self.home, team, bundle, "fixture")

    def test_dry_run_and_both_transfer_paths(self):
        with patch.object(app, "select_device", return_value=self.device), \
             patch.object(app, "signing", return_value=("A"*10, "example.fixture")), \
             patch.object(app, "save_profile") as save, patch.object(app, "verify") as verify, \
             patch.object(app.subprocess, "run") as run, patch.object(app.os, "access", return_value=True), \
             patch.dict(os.environ, {"GRUMPYLAB_USB": "mock-usb"}), patch.object(Path, "is_dir", return_value=True):
            with patch("builtins.input", return_value="n"):
                app.install()
            run.assert_not_called()
            save.assert_not_called()
            with patch("builtins.input", return_value="s"):
                for major, tool in ((15, "mock-usb"), (27, "xcrun")):
                    self.device["operatingSystemVersion"] = f"{major}.0"
                    app.install()
                    self.assertEqual(run.call_args_list[-2].args[0][0], "xcodebuild")
                    self.assertEqual(run.call_args.args[0][0], tool)
                    self.assertIn("fixture", run.call_args.args[0])
                self.assertEqual(save.call_count, 2)
                verify.side_effect = ValueError("wrong identity")
                with self.assertRaises(ValueError):
                    app.install()
                self.assertEqual(run.call_args.args[0][0], "xcodebuild")
                self.assertEqual(save.call_count, 2)

    def test_language_keys_placeholders_and_privacy_descriptions(self):
        def entries(lang, table):
            lines = (ROOT / "App" / (lang + ".lproj") / (table + ".strings")).read_text().splitlines()
            pairs = dict(re.fullmatch(r'"(.*)" = "(.*)";', line).groups() for line in lines)
            self.assertEqual(len(lines), len(pairs))
            return pairs
        for table in ("Localizable", "InfoPlist"):
            en, pt = entries("en", table), entries("pt-BR", table)
            self.assertEqual(set(en), set(pt))
            for key in en:
                self.assertEqual(en[key].count("%@"), pt[key].count("%@"), key)
        keys = entries("pt-BR", "Localizable")
        for folder in ("App", "Sources/MonitorCore"):
            for source in (ROOT / folder).glob("*.swift"):
                for key in re.findall(r'\bL\("([^"]+)"', source.read_text()):
                    self.assertIn(key, keys, source.name)


if __name__ == "__main__":
    unittest.main()
