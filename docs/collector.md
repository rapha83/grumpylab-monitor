# Optional collector

For a new private monitoring service, follow [QR pairing](pairing.md). If you use [manual SSH](connections.md), you can add the standalone collector to an existing account.

## Linux basics

Select Linux when adding a machine. Confirm its SSH host key on the computer. The basic Ubuntu and Debian probe uses standard shell tools for CPU use over 250 ms, available memory, root filesystem usage and traffic on the default IPv4 route. Temperature depends on kernel sensors. Without the new inventory, the probe tries the first NVIDIA GPU through `nvidia-smi` and falls back to the first AMD GPU through [amdgpu](https://docs.kernel.org/gpu/amdgpu/thermal.html). See [GPU coverage](hardware.md) for other platforms.

Shell selection and VNC or RDP require their own [remote access setup](remote-access.md).

## Manual installation

The standalone collector runs on demand under the SSH account. It does not start a listener, change permissions or alter SSH rules or AI clients. Use Python 3.9 or later. Keep the launchers beside `collector.py` in the extracted `scripts` directory.

| System | Guided installation |
| --- | --- |
| macOS | Open `scripts/Install-Collector.command`. |
| Linux | Run `sh scripts/Install-Collector.command`. |
| Windows | Open `scripts/Install-Collector.cmd` with the Python launcher on PATH. |

Use `--check` to check the local environment without installing or querying services. Confirm installation with **y**. To install directly from the package root instead, use the command for your system.

**macOS or Linux**

```sh
python3 -I scripts/collector.py --install
```

**Windows**

```powershell
py -3 -I scripts/collector.py --install
```

The installer verifies `~/.grumpylab/collector.py` and preserves the port file. Enable **Local collector** in the machine editor. The app uses a separate SSH session for these queries. The interpreter must be available in noninteractive sessions. If the account permits only selected commands, its administrator must allow the fixed collector query in `CollectorSample.command`. Keep the terminal key separate. Disable the option to return to basic polling.

## What the collector reports

- **Docker** shows names, CPU and memory for up to 256 running containers in Machines. An empty result indicates a successful query with no containers. Unavailable means the query failed. [Docker stats](https://docs.docker.com/reference/cli/docker/container/stats/) requires existing access to the local daemon. CPU can exceed 100% across cores. The collector does not request process arguments, logs or container environment variables.
- **[LM Studio](https://lmstudio.ai/docs/developer/rest/list)** provides loaded instances and available context limits. There is no token rate estimate.
- **[vLLM](https://docs.vllm.ai/en/latest/examples/observability/dashboards/)** needs identifiable Prometheus counters and a model list. The app calculates generation speed from successive `vllm:generation_tokens_total` samples per model. It skips the first reading, restarts, missing counters, intervals over 30 seconds and mismatched labels.
- **Ollama and oMLX** provide model inventory and activity when available. Existing authenticated integrations remain supported. The generic collector takes no API keys and reads no prompt logs. Endpoints requiring credentials may return no data.

The script makes read-only requests to loopback services and does not follow redirects. Treat model and container names as private. Do not publish real output.

## Processes and uptime

Update collectors older than 0.8.0 to enable these fields. Each response lists up to 15 processes with short names, CPU, resident memory and GPU where available. The app displays the top five for the selected column. Highlighted inference processes are name-based suggestions. History excludes process lists.

Linux uses `/proc` and the SM column from [nvidia-smi pmon](https://docs.nvidia.com/deploy/nvidia-smi/index.html) when available. Windows uses CIM and the highest GPU engine percentage assigned to each process. macOS uses `ps` and `sysctl` and cannot report per-process GPU use here. A process can use more than one CPU core.

## Optional ports

Set port numbers outside the repository in `~/.grumpylab/ports.json`. The following defaults show the supported keys. A value of zero disables the corresponding query. If oMLX and vLLM share a computer, give them distinct ports matching their actual configuration.

```json
{"ollama":11434,"omlx":8000,"lmStudio":1234,"vllm":8000}
```

On macOS and Linux, turning off **Monitor models** leaves Docker, processes and uptime enabled for the additional query. On Windows, adjust ports to disable individual queries.
