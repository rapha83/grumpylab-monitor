"""Functional tests with temporary keys, synthetic samples and loopback only."""
import asyncio
import base64
import json
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parents[2] / "scripts" / "pairing"
sys.path.insert(0, str(HERE))
try:
    import asyncssh
    import psutil
    import qrcode
except ImportError:
    raise unittest.SkipTest("Install scripts/pairing/requirements.txt to run the pairing tests")
import monitor
import provision


class PairTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.cfg = dict(platform=provision.PLATFORM, name="Demo", extras=True,
                        address="10.0.0.1", port=22940)
        provision.provision(self.root, self.cfg)
        self.access = monitor.Access(self.root)
        self.key = asyncssh.generate_private_key("ssh-ed25519")
        self.blob = base64.b64encode(self.key.public_data).decode()
        self.ticket = self.access.start()
        self.token = self.ticket["id"]

    def test_invitation(self):
        data = provision.invitation(self.root, self.ticket)
        self.assertTrue(data.startswith("GLPAIR:"))
        fields = json.loads(data[7:])
        self.assertEqual(set(fields), set(self.cfg) | {"v", "id", "host", "expires"})
        self.assertEqual(fields["id"], self.token)
        self.assertNotIn("PRIVATE", data)
        self.assertEqual(base64.b64decode(fields["host"]), asyncssh.read_private_key(self.root / "host").public_data)
        self.assertIn("<svg", provision.qr_page(data, "Title", "Info"))

    def test_expiry(self):
        with patch("monitor.time.time", return_value=self.ticket["expires"]):
            self.assertFalse(self.access.request(self.token, self.blob))

    def test_replacement_and_cancellation(self):
        self.assertTrue(self.access.request(self.token, self.blob))
        new = self.access.start()["id"]
        self.assertIsNone(self.access.pending(self.token))
        self.assertTrue(self.access.request(new, self.blob))
        self.access.close(self.token)
        self.assertEqual(self.access.pending(new), self.blob)
        self.access.close(new)
        self.assertIsNone(self.access.pending(new))
        self.assertFalse(self.access.registered(self.blob))

    def test_wrong_confirmation(self):
        self.assertTrue(self.access.request(self.token, self.blob))
        with self.assertRaises(ValueError):
            self.access.approve(self.token, self.blob, "wrong", "test")
        self.assertFalse(self.access.registered(self.blob))

    def test_repair_and_revocation(self):
        for label in ["tablet", "phone"]:
            key = base64.b64encode(asyncssh.generate_private_key("ssh-ed25519").public_data).decode()
            token = self.access.start()["id"]
            self.assertTrue(self.access.request(token, key))
            self.access.approve(token, key, monitor.code(key), label)
            self.assertFalse(self.access.request(token, key))
        previous = (self.root / "host").read_bytes()
        provision.provision(self.root, self.cfg)
        self.assertEqual(previous, (self.root / "host").read_bytes())
        self.access.revoke(key)
        self.assertEqual(list(monitor.read(self.root / "devices.json").values()), ["tablet"])

    def test_platforms(self):
        for platform in ["macOS", "windows", "linux"]:
            body = provision.probe(platform)
            self.assertIn({"macOS": "macmon", "linux": "/proc/stat", "windows": "Get-CimInstance"}[platform], body)
            (self.root / "probe.txt").write_text(body)
            reader = monitor.Reader(self.root, dict(self.cfg, platform=platform))
            self.assertEqual(reader.kind(body), "hardware")
            self.assertEqual(reader.kind(monitor.WINDOWS if platform == "windows" else monitor.POSIX), "extra")
            self.assertIsNone(reader.kind(None))
            reader.config["extras"] = False
            self.assertIsNone(reader.kind(monitor.POSIX))
            self.assertIsNone(reader.kind(monitor.WINDOWS))

    async def test_large_sample_keeps_core_readings(self):
        reader = monitor.Reader(self.root, self.cfg)
        sample = "é" * (524288 - 4)
        with patch.object(reader, "run", return_value=sample), patch.object(reader, "inventory", return_value="extra info"):
            self.assertEqual(await reader.sample("hardware"), sample)

    def test_private_interfaces_only(self):
        import socket
        from types import SimpleNamespace as Record
        allowed = ["10.0.0.4", "fd35::5"]
        denied = ["100.65.0.2", "100.63.0.1", "100.128.0.1", "0.0.0.0", "203.0.113.2", "2001:db8::5",
                  "fd35::1%en0", "::", "::1", "fe80::2", "node.test", "::ffff:127.0.0.1"]
        for ip in denied:
            self.assertFalse(monitor.local(ip), ip)
        data = [Record(family=socket.AF_INET6 if ":" in ip else socket.AF_INET, address=ip)
                for ip in allowed + denied]
        with patch.object(psutil, "net_if_stats", return_value={"test": Record(isup=True)}), \
             patch.object(psutil, "net_if_addrs", return_value={"test": data, "offline": data}):
            self.assertEqual(provision.interfaces(), allowed)

    def test_repair_with_new_family_keeps_registration(self):
        self.assertTrue(self.access.request(self.token, self.blob))
        self.access.approve(self.token, self.blob, monitor.code(self.blob), "test")
        original = (self.root / "host").read_bytes()
        cfg = dict(self.cfg, address="fd35::5")
        provision.provision(self.root, cfg)
        self.assertEqual(original, (self.root / "host").read_bytes())
        self.assertTrue(self.access.registered(self.blob))
        self.assertEqual(json.loads(provision.invitation(self.root, self.access.start())[7:])["address"], cfg["address"])
        with self.assertRaises(ValueError):
            provision.provision(self.root, dict(cfg, address="2001:db8::2"))

    async def test_registration_and_snapshot(self):
        await self.registration_flow("127.0.0.1")

    async def test_registration_and_snapshot_ipv6(self):
        await self.registration_flow("::1")

    async def registration_flow(self, ip):
        host = asyncssh.read_private_key(self.root / "host").convert_to_public()
        async with await monitor.listen(self.root, dict(self.cfg, address=ip, port=0)) as server:
            def connect(user):
                return asyncssh.connect(ip, server.get_port(), username=user,
                                        agent_path=None, client_keys=[self.key], config=None,
                                        known_hosts=([host], [], []))
            probe = provision.probe(provision.PLATFORM)
            async with connect("pair-" + self.token) as c:
                self.assertNotEqual((await c.run(probe)).exit_status, 0)
                self.assertEqual((await c.run("grumpylab-pair-v1", check=True)).stdout, "pending")
                self.assertEqual(self.access.pending(self.token), self.blob)
                self.access.approve(self.token, self.blob, monitor.code(self.blob), "test")
                self.assertEqual((await c.run("grumpylab-status-v1", check=True)).stdout, "approved")
            with patch.object(monitor.Reader, "run", return_value="demo"), patch.object(monitor.Reader, "inventory", return_value=""):
                async with connect("monitor") as c:
                    self.assertEqual((await c.run(probe, check=True)).stdout, "demo")
                    self.access.revoke(self.blob)
                    self.assertNotEqual((await c.run(probe)).exit_status, 0)

class WizardTests(unittest.TestCase):
    def setUp(self):
        import wizard
        self.wizard = wizard
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.root = Path(home.name) / "pair-v1"
        for mock in [patch.object(wizard, "ROOT", self.root),
                     patch.object(wizard, "interfaces", return_value=["10.0.0.4"]),
                     patch.object(wizard.startup, "stop"), patch.object(wizard.startup, "start"),
                     patch.object(monitor.Reader, "run", return_value="demo")]:
            self.addCleanup(mock.stop)
            mock.start()

    def test_repair_rolls_back_without_replacing_authorizations(self):
        cfg = dict(platform=provision.PLATFORM, name="Before", address="10.0.0.4", port=22940, extras=True)
        provision.provision(self.root, cfg)
        (self.root / "collector.py").write_bytes(b"previous")
        monitor.save(self.root / "devices.json", {"fixture": "tablet"})
        before = {p.name: p.read_bytes() for p in self.root.iterdir()}
        with patch.object(self.wizard.startup, "registered", return_value=True):
            self.wizard.startup.start.side_effect = [RuntimeError("startup"), None]
            with self.assertRaisesRegex(RuntimeError, "startup"):
                self.wizard.apply_install(dict(cfg, name="After", port=22941))
        self.assertEqual(self.wizard.startup.start.call_count, 2)
        self.assertEqual(before, {p.name: p.read_bytes() for p in self.root.iterdir()})

    def test_interrupted_repair_restores_files_before_restart(self):
        cfg = dict(platform=provision.PLATFORM, name="Before", address="10.0.0.4", port=22940, extras=True)
        provision.provision(self.root, cfg)
        with patch.object(self.wizard.startup, "registered", return_value=True), \
             patch.object(monitor.Reader, "run", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                self.wizard.apply_install(dict(cfg, name="After"))
        self.assertEqual(monitor.read(self.root / "config.json"), cfg)
        self.wizard.startup.start.assert_called_once()

    def test_first_install_failure_leaves_no_service(self):
        cfg = dict(platform=provision.PLATFORM, name="Before", address="10.0.0.4", port=22940, extras=True)
        with patch.object(monitor.Reader, "run", side_effect=ValueError("probe")):
            with self.assertRaises(ValueError):
                self.wizard.apply_install(cfg)
        self.assertFalse((self.root / "config.json").exists())
        self.wizard.startup.start.assert_not_called()

    def test_cancel_changes_nothing(self):
        with patch("builtins.input", side_effect=["Render", "1", "", "n", "n"]):
            self.wizard.install()
        self.assertFalse(self.root.exists())
        self.wizard.startup.start.assert_not_called()
        self.wizard.startup.stop.assert_not_called()

    def test_setup_pair_revoke_remove(self):
        with patch("builtins.input", side_effect=["Render", "1", "", "s", "s", "n"]):
            self.wizard.install()
        self.wizard.startup.start.assert_called_once()
        cfg = monitor.read(self.root / "config.json")
        self.assertTrue(cfg["extras"])
        self.assertEqual(cfg["name"], "Render")
        key = asyncssh.generate_private_key("ssh-ed25519")
        blob = base64.b64encode(key.public_data).decode()
        access = monitor.Access(self.root)
        def scan(_):
            offer = monitor.read(self.root / "offer.json")
            self.assertTrue(access.request(offer["id"], blob))
            return True
        with patch.object(self.wizard.startup, "active", return_value=True), \
             patch.object(self.wizard.webbrowser, "open", side_effect=scan), \
             patch.dict("os.environ", {"DISPLAY": "fixture"}), \
             patch("builtins.input", side_effect=["s", "phone"]):
            self.wizard.pair()
        self.assertTrue(access.registered(blob))
        self.assertFalse(list(self.root.glob("qr-*.html")))
        self.assertFalse((self.root / "offer.json").exists())
        with patch("builtins.input", side_effect=["1", "s"]):
            self.wizard.revoke()
        self.assertFalse(access.registered(blob))
        unrelated = self.root / "other"
        unrelated.touch()
        with patch("builtins.input", return_value="s"):
            self.wizard.remove()
        self.assertEqual(list(self.root.iterdir()), [unrelated])
