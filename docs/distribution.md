# GrumpyLab 1.0.0 packages

Download the [v1.0.0 release](https://github.com/rapha83/grumpylab-monitor/releases/tag/v1.0.0). For installation from a Mac, use the complete app project. GitHub's automatic source archives omit the compiled RDP library.

## Choose a download

| File | Contents and intended use |
| --- | --- |
| [GrumpyLab-1.0.0.zip](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-1.0.0.zip) | Xcode project, installer and native arm64 desktop library. Extract on a Mac and follow the [installation guide](installation.md). |
| [GrumpyLab-Setup-1.0.0.zip](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-Setup-1.0.0.zip) | [Pairing wizard](pairing.md) and optional collector for monitored computers. Preserve the directory structure. |
| [GrumpyLab-Source-1.0.0.zip](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-Source-1.0.0.zip) | Source and documentation. Follow the [build guide](development.md) to compile the native library. |
| [GrumpyLab-1.0.0-SHA256.txt](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-1.0.0-SHA256.txt) | SHA-256 checksums for the three ZIPs. |

The packages contain no signed iOS app. Xcode signs your build locally. To verify all downloads on macOS, save the three ZIPs and the checksum file in one directory and run `shasum -a 256 -c GrumpyLab-1.0.0-SHA256.txt` there.

## Upgrade an existing installation

1. Keep the current app installed. Confirm its bundle identifier, signing team and Keychain access. Deleting the app is not a signing fix.
2. Install in place. The update leaves network rules and computer services unchanged. A scheduled renewal that builds from another project directory will keep using that directory.
3. Check names, order, retention, live readings, models, chart periods and saved terminal and desktop profiles on each device.
4. If only sample data appears, check the source in Settings. If profiles are missing, confirm the app identity before saving, forgetting access or pairing again. The system may purge cached history.

## Build a distribution

Start with a clean checkout and pinned Swift revisions. Prepare a Python environment outside the source tree. Build the [native desktop library](development.md#native-desktop-library) before full validation.

```sh
python3 -m pip install -r scripts/pairing/requirements.txt
RELEASE_CHECK=1 ./scripts/validate.sh
python3 -I -B scripts/release.py
cd dist
shasum -a 256 -c GrumpyLab-1.0.0-SHA256.txt
```

Use `--source-only` to generate the source and setup ZIPs without Vendor. Packaging reads only the reviewed paths in `scripts/release-files.txt`. Update the manifest when files move. Local tests do not inspect remote history or repository visibility.

## Publication checklist

- Confirm the origin and license of each component. Include LICENSE in every package and preserve the app notices in `App/DesktopLicenses.txt`.
- Review each archive, repository history, branches, tags and attachments. Use synthetic samples and screenshots only.
- Check in-place upgrades, pause and resume, iPad rotation, Duo posture changes and remote sessions on authorized test systems.
- Validate installation on each supported operating system. Simulated services cannot verify real login startup, firewalls or hardware drivers.
- Publish only reviewed files. Packaging and validation do not change the repository's visibility.
