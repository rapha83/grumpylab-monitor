# GrumpyLab Monitor

[Português](../README.md) · [Installation](instalacao.md#english) · [Pairing](pareamento.md#english) · [Connections](conexoes.md#english) · [Privacy](privacidade.md#english)

**Turn an iPad into a dashboard for your lab, or check your servers from an iPhone.** GrumpyLab connects directly to macOS, Windows and Linux machines over SSH. Compare system load, available GPU memory and AI generation rates across local and cloud machines without running a central monitoring server.

![GrumpyLab on iPad showing three simulated machines, GPU usage and per-model generation rates](images/ipad.png)

In this demo, models A and B generate 26 and 19 tokens per second. The graph shows a combined **45 tok/s**. Model C is loaded but idle, so it does not contribute to the total.

## What you can monitor

- **Overview** compares CPU, memory, disk, network traffic, GPU utilization, temperature and power. Sensor availability depends on the hardware and driver.
- **Machines** lets you compare up to [32 GPUs per machine](hardware.md#english). The optional collector adds sortable processes and CPU and memory usage for running Docker containers.
- **Models** groups generation rates by model, service and host. oMLX reports generation activity. vLLM rates use successive Prometheus counter samples. Ollama lists loaded models and requires a separate compatible log integration for tok/s. LM Studio reports loaded instances and context limits.
- **Events** records outages and recoveries. Set per-machine thresholds for CPU and GPU temperature, memory and disk usage.

For hands-on troubleshooting, open a separate SSH terminal, including PowerShell or WSL on Windows. Remote desktop supports macOS Screen Sharing, Windows RDP and Linux VNC or RDP. Sessions start in view-only mode. Enable control to use the virtual mouse.

Monitoring and alerts run only in the foreground. The optional keep-awake setting applies only while the app is active. On iPhone Duo, use the [cover screen](images/iphone-duo.png) for quick checks or the lower half of the screen for controls in tabletop mode.

## Getting started

Start in **Demo** to explore sample data before connecting a machine.

1. On a Mac with a compatible Xcode and Python 3.9+, run `./Install-GrumpyLab.command --check`. A source checkout needs the native build tools listed in the [build guide](desenvolvimento.md#bibliotecas-de-tela-remota). Connect the unlocked device by USB, run the installer and review the signing identity. Keep the same team and bundle ID for upgrades.
2. On a computer in a trusted private network, run `scripts/Setup-GrumpyLab.command` on macOS, `sh scripts/Setup-GrumpyLab.command` on Linux or `scripts/Setup-GrumpyLab.cmd` on Windows. Use Python 3.10+ with pip and venv. Alternatively, configure an existing SSH server manually.
3. In **Settings → Connections**, add a machine, scan the QR code and compare both codes before accepting on the computer. Save the connection mode. Each device has its own credentials.

The QR flow grants read-only monitoring. Interactive terminals require separate authorization. Remote desktop requires a private destination, including over VPN. For [multiple GPUs](hardware.md#english), sensor availability depends on the driver. A missing value does not mean zero.

Local history defaults to a five-minute view, with up to 24 hours of summaries in a 4 MB cache. You can turn storage off. Alerts are local and silent.

The [license](../LICENSE) permits internal use, modifications and free redistribution with notices. The Commons Clause restricts selling the software and paid offerings whose value derives entirely or substantially from it. [Third-party terms](../THIRD_PARTY.md) apply separately. Use synthetic data in [contributions](../CONTRIBUTING.md) and follow the [security reporting guide](../SECURITY.md).
