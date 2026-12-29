"""Isolated GPU/CPU fixtures. No queries to the host or the network."""
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

source = Path(__file__).resolve().parents[2] / "scripts" / "collector.py"
spec = importlib.util.spec_from_file_location("hwcollector", source)
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)

FIRST = '0, GPU-board-a, Pci-A, NVIDIA Demo, 75, 63, 180.5, 52, 12288, 24576'
SECOND = '1, GPU-board-b, Pci-B, NVIDIA Server, N/A, 43, [Not Supported], N/A, 4096, 81920'


class HardwareTests(unittest.TestCase):
    def test_nvidia_all_boards_and_unavailable_fields(self):
        a, b = c.nvidia_cards(FIRST + "\n" + SECOND)
        self.assertEqual((a["used"], a["total"], a["load"], a["watts"]), (12, 24, 75, 180.5))
        self.assertEqual((b["used"], b["total"], b["temperature"]), (4, 80, 43))
        self.assertIsNone(b["fan"])
        self.assertIsNone(b["watts"])
        self.assertIsNone(b["load"])
        self.assertNotEqual(a["id"], b["id"])
        self.assertNotIn("GPU-board", json.dumps([a, b]))
        self.assertNotIn("Pci-", json.dumps([a, b]))
        self.assertEqual(c.nvidia_cards(FIRST.replace("0,", "3,", 1))[0]["id"], a["id"])

    def test_partial_and_invalid_driver_rows(self):
        data = "no driver\n" + FIRST.replace("75,", "nan,") + "\n0,N/A\n"
        self.assertEqual(len(c.nvidia_cards(data)), 1)
        self.assertIsNone(c.nvidia_cards(data)[0]["load"])
        self.assertIsNone(c.measurement("inf"))
        self.assertIsNone(c.measurement("-1"))

    def test_mixed_amd_and_intel(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for i, vendor in enumerate(["0x1002", "0x1002", "0x8086", "0x10de"]):
                base = root / ("card" + str(i)) / "device"
                hw = base / "hwmon" / "hwmon1"
                hw.mkdir(parents=True)
                (base / "vendor").write_text(vendor)
                (base / "device").write_text("0xabcd")
                if i < 2:
                    (base / "gpu_busy_percent").write_text(str(22+i))
                    (base / "mem_info_vram_total").write_text(str(8 * 1024**3))
                    (hw / "temp1_input").write_text("65000")
                    (hw / "power1_average").write_text("185000000")
                    (hw / "fan1_input").write_text("1100")
            found = list(c.drm_cards(root, True))
            self.assertEqual([d["vendor"] for d in found], ["AMD", "AMD", "Intel"])
            self.assertEqual(len({d["id"] for d in found}), 3)
            self.assertEqual(found[0]["total"], 8)
            self.assertEqual(found[1]["temperature"], 65)
            self.assertEqual(found[1]["watts"], 185)
            self.assertEqual(found[1]["rpm"], 1100)
            self.assertIsNone(found[2]["load"])
            self.assertNotIn(folder, json.dumps(found))

    def test_linux_eight_devices_and_threads(self):
        synthetic = "\n".join(FIRST.replace("0,", str(k) + ",", 1).replace("board-a", "board-" + str(k)) for k in range(8))
        with patch.object(c.sys, "platform", "linux"), patch.object(c, "tool", return_value=synthetic) as call, \
             patch.object(c, "field", return_value="model name : Demo CPU"), \
             patch.object(c, "drm_cards", return_value=[]), patch.object(c.os, "cpu_count", return_value=96):
            data = c.inventory()
        self.assertEqual(data["cpu"], "Demo CPU")
        self.assertEqual(data["threads"], 96)
        self.assertEqual(len(data["cards"]), 8)
        self.assertNotIn("-i", call.call_args.args[0])
        self.assertNotIn("GPU-board", json.dumps(data))

    def test_hardware_failure_does_not_break_apple_or_linux(self):
        with patch.object(c.sys, "platform", "darwin"), patch.object(c, "tool", return_value="Apple Demo\n"):
            self.assertEqual(c.inventory()["cpu"], "Apple Demo")
        with patch.object(c.sys, "platform", "linux"), patch.object(c, "tool", side_effect=OSError), \
             patch.object(c, "field", return_value=""), patch.object(c, "drm_cards", return_value=[]):
            self.assertEqual(c.inventory()["cards"], [])

    def test_windows_ignores_duplicates_and_never_sends_pnp_paths(self):
        example = dict(cpu="Demo CPU", video=[dict(Name="Demo", PNPDeviceID="VEN_10DE_board"),
                                              dict(Name="Integrated", PNPDeviceID="VEN_8086_private")])
        with patch.object(c.sys, "platform", "win32"), patch.object(c.os, "name", "nt"), \
             patch.object(c, "tool", return_value=FIRST), patch.object(c, "windows_info", return_value=example):
            data = c.inventory()
        self.assertEqual([card["vendor"] for card in data["cards"]], ["NVIDIA", "Intel"])
        self.assertNotIn("private", json.dumps(data))

    def test_multiple_pmon_engines(self):
        data = """# gpu pid type sm mem enc dec command
        1 140 C 22 1 2 3 engine
        0 140 C 68 1 2 3 engine
        0 22 C - 5 10 4 unavailable"""
        rows = c.process_list([(140,"engine",44,2048)], c.gpu_processes(data))
        self.assertEqual(rows[0]["gpuIndices"], [0,1])
        self.assertEqual(rows[0]["gpu"], 68)
        self.assertNotIn("pid", rows[0])

    def test_bounded_multi_board_output(self):
        data = "\n".join(FIRST.replace("0,", str(i)+",", 1).replace("board-a", "board-"+str(i)) for i in range(33))
        with patch.object(c.sys, "platform", "linux"), patch.object(c, "tool", return_value=data), \
             patch.object(c, "field", return_value=""), patch.object(c, "drm_cards", return_value=[]):
            record = c.inventory()
        self.assertTrue(record["truncated"])
        self.assertEqual(len(record["cards"]), 32)

    def test_legacy_collector_is_optional(self):
        with patch.object(c, "diagnostics", return_value={}), patch.object(c, "containers", return_value=[]), \
             patch.object(c, "inventory", side_effect=subprocess.TimeoutExpired("test", 1)) as probe:
            self.assertNotIn("hardware", c.snapshot(True, with_inventory=False))
            probe.assert_not_called()
            self.assertEqual(c.snapshot(True)["containers"], [])
