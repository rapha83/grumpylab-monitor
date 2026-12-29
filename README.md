# GrumpyLab Monitor

[![Version 1.0.0](https://img.shields.io/badge/version-1.0.0-238636)](https://github.com/rapha83/grumpylab-monitor/releases/tag/v1.0.0)
[![MIT with Commons Clause](https://img.shields.io/badge/license-MIT_%2B_Commons_Clause-007ec6)](LICENSE)
[![iOS and iPadOS 15+](https://img.shields.io/badge/iOS_%7C_iPadOS-15%2B-8250df)](docs/installation.md)
[![Swift and UIKit](https://img.shields.io/badge/Swift-UIKit-f05138)](docs/development.md)
[![Python 3.10+ for pairing](https://img.shields.io/badge/pairing-Python_3.10%2B-007ec6)](docs/pairing.md)

**Turn an iPad into a dashboard for your lab, or check your servers from an iPhone.** GrumpyLab brings macOS, Windows and Linux machines into one view. See which machine is under load, how much video memory each GPU uses and how many tokens per second your AI models generate.

The app connects directly to each computer over SSH, on your local network or in the cloud. You don't need a central monitoring server. To investigate a problem, open a separately authorized terminal or remote desktop session in the app.

[![Download app project for iPhone and iPad](https://img.shields.io/badge/Download_app-iPhone_%26_iPad-16845b?style=for-the-badge)](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-1.0.0.zip)
[![Download collector and pairing wizard for macOS, Windows and Linux](https://img.shields.io/badge/Download_collector-macOS_%7C_Windows_%7C_Linux-0969da?style=for-the-badge)](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-Setup-1.0.0.zip)

**App** — Extract the ZIP on a Mac and open `Install-GrumpyLab.command`. Xcode builds and signs the app with your Apple account for installation over USB.

**Collector** — Extract the ZIP on the computer you want to monitor. Open `scripts/Setup-GrumpyLab.command` on macOS, run `sh scripts/Setup-GrumpyLab.command` on Linux or open `scripts/Setup-GrumpyLab.cmd` on Windows. If you already use SSH, see [manual collector setup](docs/collector.md).

[Release notes](https://github.com/rapha83/grumpylab-monitor/releases/tag/v1.0.0) · [Source ZIP](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-Source-1.0.0.zip) · [SHA-256 checksums](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-1.0.0-SHA256.txt) · [Installation guide](docs/installation.md) · [QR pairing](docs/pairing.md) · [Manual SSH](docs/connections.md)

![iPad overview showing three simulated machines, token generation, GPU usage and loaded models](docs/images/ipad.png)

In this demo, models A and B generate **49 and 13 tokens per second**. Together they produce **62 tok/s**. Model C is loaded but idle, so it does not contribute to the total.

<details>
<summary>View the iPhone Duo dashboard</summary>

<p align="center">
  <img src="docs/images/iphone-duo.png" width="380" alt="iPhone Duo cover screen with three simulated machine cards and a navigation strip on the right">
</p>

</details>

## Version 1.0.0

GrumpyLab starts in **Demo**. Explore the charts and switch between machines before granting access to any computer. The app supports English and Brazilian Portuguese.

| Tab | What you can do |
| --- | --- |
| **Overview** | Compare CPU, memory, disk and network traffic. Watch token generation alongside GPU utilization, temperature and power. |
| **Machines** | Inspect a GPU or compare up to [32 GPUs per computer](docs/hardware.md). The [optional collector](docs/collector.md) lets you sort processes by CPU, GPU or RAM and check CPU and memory use by running Docker containers. |
| **Models** | See which machine and service loaded each model. Compare average and peak generation rates over the selected period and check context usage when available. |
| **Events** | See when machines went offline and came back. Set [per-machine alerts](docs/installation.md#alerts) for CPU and GPU temperature, memory and disk usage. |

Charts open on the **last five minutes**. Select a window from one minute to 24 hours, depending on available samples. The optional local history file uses up to 4 MB per device. **Monitoring and alerts run only in the foreground.** For a fixed dashboard, enable **Keep screen awake**. System auto-lock resumes when the app loses focus.

### AI model monitoring

Each chart series identifies a model, service and machine. **Σ** combines available simultaneous generation rates. GrumpyLab queries services on the monitored computer without routing your AI clients' requests through a proxy.

| Service | What GrumpyLab can show |
| --- | --- |
| **oMLX** | Activity, generation speed, queue and context usage when reported |
| **Ollama** | Loaded models and signs of recent use. Token rates require a [compatible log integration](docs/architecture.md#generation-rates) separate from the standard collector. |
| **LM Studio** | Loaded instances and context limits. The app does not estimate generation speed for this service. |
| **vLLM** | Average generation speed per model between consecutive Prometheus counter samples |

### Remote access

- **SSH terminal** — Use your account shell on macOS, the default shell, Bash or Zsh on Linux, or PowerShell and WSL on Windows.
- **Remote desktop** — Connect to macOS Screen Sharing, Windows RDP or Linux VNC/RDP. Sessions start in view-only mode. Enable control to use the virtual mouse, right-click and drag windows.
- **iPhone Duo** — Use the cover screen for quick checks. In [tabletop mode](docs/usage.md#use-a-stationary-dashboard), watch the chart above the fold and select a machine or open a session below it.

Profiles and keys stay in each device's Keychain. A local app password protects [interactive sessions](docs/remote-access.md). You can also enable Touch ID or Face ID.

## Getting started

1. **On the Mac**, use a compatible Xcode, an Apple account and Python 3.9 or later. Run `./Install-GrumpyLab.command --check` from the extracted app folder. Connect and unlock your device. Check the team and bundle ID before confirming installation. A source checkout requires [additional build tools](docs/development.md#native-desktop-library).
2. **On the monitored computer**, choose [QR pairing](docs/pairing.md) with Python 3.10 or later on a private network, or configure an [existing SSH server](docs/connections.md). With manual SSH, permissions depend on the server account and its restrictions.
3. **In the app**, open **Settings → Connections → Manage machines → +**. Scan and verify the code on both devices or choose manual setup. Save **Connections** as the source and check **Machines** for the first reading.

QR pairing grants read-only monitoring. Remote desktop requires a private destination reachable directly or over a VPN. Keep desktop ports off the public internet.

**Upgrading?** Install over the existing app with the same bundle ID, signing team and Keychain access. Review the [upgrade checklist](docs/distribution.md#upgrade-an-existing-installation) before changing Macs or renewing a profile.

## Project documentation

- [Dashboard and troubleshooting](docs/usage.md) · [Data and privacy](docs/privacy.md) · [Security reports](SECURITY.md)
- [Architecture](docs/architecture.md) · [Build and test](docs/development.md) · [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md) · [Packages and verification](docs/distribution.md)

The roadmap covers Docker and service management in 1.1 and automation in 1.2. Continuous collection, widgets and notifications are under consideration without a target version.

## License

The project's own code and documentation use the [MIT License with Commons Clause v1.0](LICENSE). You can use the software internally, modify it and redistribute it free of charge while preserving the notices. The Commons Clause restricts selling the software and paid products or services whose value derives entirely or substantially from it.

This is a source-available license with a commercial restriction. [Third-party components](THIRD_PARTY.md) retain their own licenses.
