# GrumpyLab Monitor

[Português](../README.md) · [Installation](instalacao.md#english) · [Pairing](pareamento.md#english) · [Connections](conexoes.md#english) · [Privacy](privacidade.md#english)

GrumpyLab monitors macOS, Windows and Linux machines from an iPhone or iPad. It collects data over SSH while the app is in the foreground. Start in **Demo** to explore sample data without connecting to a machine.

1. On a Mac with a compatible Xcode and Python 3.9+, run `./Install-GrumpyLab.command --check`. A source checkout needs the native build tools listed in the [build guide](desenvolvimento.md#bibliotecas-de-tela-remota). Connect the unlocked device by USB, run the installer and review the signing identity. Keep the same team and bundle ID for upgrades.
2. On a computer in a trusted private network, run `scripts/Setup-GrumpyLab.command` on macOS, `sh scripts/Setup-GrumpyLab.command` on Linux or `scripts/Setup-GrumpyLab.cmd` on Windows. Use Python 3.10+ with pip and venv. Alternatively, configure an existing SSH server manually.
3. In **Settings → Connections**, add a machine, scan the QR code and compare both codes before accepting on the computer. Save the connection mode. Each device has its own credentials.

The QR flow grants read-only monitoring. Interactive terminals require separate authorization. Remote desktop requires a private destination, including over VPN. For [multiple GPUs](hardware.md#english), sensor availability depends on the driver. A missing value does not mean zero.

Local history defaults to a five-minute view, with up to 24 hours of summaries in a 4 MB cache. You can turn storage off. Alerts are local and silent.

The [license](../LICENSE) permits internal use, modifications and free redistribution with notices. The Commons Clause restricts selling the software and paid offerings whose value derives entirely or substantially from it. [Third-party terms](../THIRD_PARTY.md) apply separately. Use synthetic data in [contributions](../CONTRIBUTING.md) and follow the [security reporting guide](../SECURITY.md).
