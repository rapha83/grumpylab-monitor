"""Synthetic responses only. Do not contact Docker or a listening model server."""
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

source = Path(__file__).resolve().parents[2] / "scripts" / "collector.py"
spec = importlib.util.spec_from_file_location("collector", source)
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)


class CollectorTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        home = patch.object(c, "HOME", Path(directory.name) / ".grumpylab")
        home.start()
        self.addCleanup(home.stop)
        inventory = patch.object(c, "inventory", return_value={"version": 1, "cards": []})
        inventory.start()
        self.addCleanup(inventory.stop)
        tasks = patch.object(c, "diagnostics", return_value={})
        tasks.start()
        self.addCleanup(tasks.stop)

    def test_install_does_not_change_config(self):
        c.install()
        config = c.HOME / "ports.json"
        config.write_text("{}")
        c.install()
        self.assertEqual(config.read_text(), "{}")
        self.assertEqual(source.read_bytes(), (c.HOME / "collector.py").read_bytes())
        self.assertEqual(len(list(c.HOME.iterdir())), 2)

    def test_vllm_groups_workers_and_checks_service(self):
        metrics = ('vllm:generation_tokens_total{engine="0",model_name="test"} 1e2\n'
                   'vllm:generation_tokens_total{engine="1",model_name="test"} 50.0\n'
                   'vllm:prompt_tokens_total{model_name="test"} 300\n')
        with patch.object(c, "get", side_effect=[metrics, {"data": [{"id": "test"}]}]):
            self.assertEqual(c.vllm(1), [{"name": "test", "total": 150}])
        with patch.object(c, "get", return_value="unrelated_metric 0"):
            with self.assertRaises(ValueError):
                c.vllm(1)

    def test_only_loaded_models_and_selected_fields(self):
        responses = {
            "/admin/api/activity": {"active_models": {"models": [
                {"id": "unit", "generating": [{"prompt": "PRIVATE", "tokens_per_second": 8}]}]}},
            "/api/ps": {"models": [{"name": "unit", "context_length": 8192, "details": "PRIVATE"}]},
            "/api/v1/models": {"models": [
                {"key": "unused", "loaded_instances": []},
                {"key": "loaded", "loaded_instances": [
                    {"id": "sample", "config": {"context_length": 1024, "input": "PRIVATE"}}]}]},
        }
        with patch.object(c, "containers", side_effect=TimeoutError), \
                patch.object(c, "get", side_effect=lambda port, path: responses[path]):
            data = c.snapshot()
        self.assertNotIn("containers", data)
        self.assertNotIn("vllm", data)
        self.assertNotIn("PRIVATE", json.dumps(data))
        self.assertEqual(data["lmStudio"], [{"name": "sample", "context": 1024}])
        self.assertEqual(data["ollama"]["models"][0]["context_length"], 8192)
        self.assertEqual(data["omlx"]["active_models"]["models"][0]["generating"], [{"tokens_per_second": 8}])

    def test_disabled_models_make_no_requests(self):
        with patch.object(c, "containers", return_value=[]), patch.object(c, "get") as api:
            self.assertEqual(c.snapshot(True)["containers"], [])
            api.assert_not_called()

    def test_local_docker_only(self):
        data = b'{"name":"worker","cpu":"147.3%","memory":"350MiB / 8GiB"}\n'
        with patch.object(Path, "is_socket", return_value=True), \
                patch.dict(c.os.environ, {"DOCKER_HOST": "remote", "DOCKER_CONTEXT": "remote"}), \
                patch.object(c.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, data)) as run:
            self.assertEqual(c.containers(), [{"name": "worker", "cpu": 147.3, "memory": "350MiB"}])
            self.assertNotIn("DOCKER_HOST", run.call_args.kwargs["env"])
            self.assertNotIn("DOCKER_CONTEXT", run.call_args.kwargs["env"])
            self.assertIn("--no-stream", run.call_args.args[0])

    def test_http_never_follows_redirects(self):
        with patch.object(c.http.client, "HTTPConnection") as connect:
            connect.return_value.getresponse.return_value.status = 302
            with self.assertRaises(ValueError):
                c.get(1234, "/api/v1/models")
            connect.assert_called_once_with("127.0.0.1", 1234, timeout=1.5)
            connect.return_value.close.assert_called_once()


class ProcessTests(unittest.TestCase):
    def test_only_executable_basename_and_usage(self):
        rows = [(1, "/opt/tools/engine", 40, 512),
                (2, r"C:\Tools\worker.exe", 50, 256), (3, "bad\nname", 100, 1)]
        result = c.process_list(rows, {1: 42, 2: 130})
        self.assertEqual(result, [
            {"name": "worker.exe", "cpu": 50, "gpu": None, "memory": 256},
            {"name": "engine", "cpu": 40, "gpu": 42, "memory": 512}])

    def test_top_five_per_column_is_bounded(self):
        rows = [(i, str(i), i, 100-i) for i in range(50)]
        records = c.process_list(rows, {i: 99 for i in range(20, 25)})
        self.assertEqual(len(records), 15)
        self.assertEqual({r["name"] for r in records},
                         {str(i) for i in [*range(5), *range(20, 25), *range(45, 50)]})

    def test_nvidia_uses_sm_not_gpu_memory(self):
        output = """# gpu pid type sm mem enc dec command
        # Idx # C/G % % % % name
        0 22 C 27 8 0 0 worker
        0 23 C - 2 0 0 idle
        0 24 C 0 99 0 0 paused"""
        self.assertEqual(c.gpu_percent(output), {22: 27, 24: 0})

    def test_diagnostics_failure_does_not_mask_containers(self):
        with patch.object(c, "diagnostics", side_effect=OSError("private")), \
             patch.object(c, "containers", return_value=[]):
            response = c.snapshot(True)
            self.assertEqual(response["containers"], [])
            self.assertNotIn("processes", response)
            self.assertNotIn("private", str(response))


if __name__ == "__main__":
    unittest.main()
