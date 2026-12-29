# Build and test

The Xcode project builds the iPhone and iPad app. The root `Package.swift` tests the core independently of UIKit. The deployment target is iOS and iPadOS 15. Check [physical device support](https://developer.apple.com/xcode/system-requirements/) when choosing Xcode.

## Native desktop library

A clone or source ZIP needs Xcode selected on the Mac, CMake 3.31, Ninja, Perl, Make, curl and shasum. The guided installer builds RDP when missing. To open the project directly, first run these commands at the project root.

```sh
./Install-GrumpyLab.command --check
./scripts/build-desktop.sh
open GrumpyLab.xcodeproj
```

The script checks the FreeRDP and OpenSSL archive hashes and generates `Vendor/GrumpyRDP.xcframework` for arm64 devices and simulators. Set `DESKTOP_ARCHIVES` to an absolute directory of local source archives if available. Rebuild after changes to `Native/DesktopRDP`. The complete release ZIP already includes the library.

## Project and signing

Choose the **GrumpyLab** scheme. Swift Package Manager resolves the revisions in the workspace's `Package.resolved`. Review SwiftTerm's build plugin at its pinned revision before approving it in Xcode. Xcode embeds RoyalVNCKit as a dynamic framework.

Use Xcode's default simulator signing for Keychain testing. For physical devices, follow [installation](installation.md). Keep personal signing settings out of the project. The optional `scripts/install.sh` reads `DEVICE_UDID`, `DEVELOPMENT_TEAM` and `BUNDLE_ID` from the environment and installs a Debug build with devicectl. The guided installer uses Release and checks provisioning.

The generated project is included. When adding files, update `project.yml` as needed, use XcodeGen 2.49.1 to run `xcodegen generate` and inspect the diff.

## Tests

Use Python 3.10 or later for the pairing suite. From the project root, run the following commands.

```sh
python3 -m venv .venv
. .venv/bin/activate
python3 -m pip install -r scripts/pairing/requirements.txt
swift test
python3 -I -B -m unittest discover -s Tests/Collector
sh scripts/Setup-GrumpyLab.command --check
python3 -I -B scripts/release.py --source-only
```

With the native library present, run `RELEASE_CHECK=1 ./scripts/validate.sh`. It repeats tests, builds without signing and checks the deployment target, device families, architecture, translations and VNC framework. See [distribution](distribution.md) for archive checks.

## Manual verification

- Test Demo in English and Brazilian Portuguese with one and multiple machines. Switch tabs and periods while readings arrive.
- Test iPad rotation and resizing. On iPhone Duo, check continuity across screens and tabletop mode. Fold-specific features require SDK 27.1 or later and Swift 6.4 or later.
- Use only authorized test machines. Compare readings with local tools. Check pause, resume, missing sensors, service failures and recovery alerts.
- Verify [terminal and desktop sessions](remote-access.md) separately. Check keyboard changes, loss of focus and background disconnection. Loopback tests with temporary keys cannot validate every real shell or driver.
