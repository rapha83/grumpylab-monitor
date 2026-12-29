# Install GrumpyLab on an iPhone or iPad

[Downloads](distribution.md) · [Pair a computer](pairing.md) · [Use an existing SSH server](connections.md) · [Privacy](privacy.md)

**Upgrading?** Keep the current app installed and use the original signing team, bundle ID and Keychain access. [Read the upgrade checklist](distribution.md#upgrade-an-existing-installation) before changing Macs or renewing a profile.

## Requirements

- A Mac with Python 3.9 or later, a compatible Xcode installation and an Apple account signed in to Xcode.
- An iPhone or iPad running iOS or iPadOS 15 or later and a USB cable. Check [Apple’s Xcode compatibility table](https://developer.apple.com/xcode/system-requirements/) for physical device support. A deployment target alone does not guarantee that Xcode can install on a particular device.
- The [complete app ZIP](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-1.0.0.zip). It includes the native RDP library. A clone or source ZIP needs [additional build tools](development.md#native-desktop-library).

For iOS or iPadOS 15 and 16, the installer uses a local `pymobiledevice3` executable for USB transfer. Put it on `PATH` or set `GRUMPYLAB_USB` to its executable path. The installer does not download it or give it your Apple credentials. For version 17 and later it uses `devicectl`. Xcode handles signing in both cases.

## Build and install

1. Extract the ZIP on the Mac. Keep the directory structure intact. In the extracted folder, run `./Install-GrumpyLab.command --check` to check the tools without querying devices, signing an app or checking your account.
2. Connect and unlock the device. Confirm trust if prompted. Open `Install-GrumpyLab.command` and select your device if several are available.
3. Review the team ID and bundle ID against Xcode. For a new install, choose a unique identifier. For an upgrade, reuse the exact identifiers of the installed app.
4. Confirm the build. If Xcode prompts you about `SwiftTermBuildInfoPlugin`, review the pinned dependency before approving the plugin in Xcode.
5. The installer checks the signature, provisioning profile expiry, app version, build and target device before transfer. On success it stores the team ID and bundle ID in `~/Library/Application Support/GrumpyLab/signing.json`. A mismatch stops the installer.

The installer also accepts `DEVELOPER_DIR`, `DEVICE_UDID`, `DEVELOPMENT_TEAM` and `BUNDLE_ID` as local environment variables. Keep those values out of the project.

## First launch

Open **Demo** to explore simulated data. To connect a computer, follow [QR pairing](pairing.md) or [manual SSH setup](connections.md). Each iPhone and iPad keeps its own keys. Grant Local Network permission when prompted for local connections.

If you use manual SSH, the [optional collector](collector.md) adds processes, uptime, Docker and local AI service data. The pairing wizard offers these options during setup.

## Signing and renewal

Development profiles expire. If the app stops opening, check the profile in Xcode and rebuild with the same team and identifier. Each device needs a valid profile. The installer leaves existing renewal schedules unchanged and does not create one. See [Apple membership options](https://developer.apple.com/support/compare-memberships/).

## Local history

In **Settings → Local history**, choose **Off**, **1 h**, **6 h** or **24 h**, then save. Charts open on the last five minutes. The default retention is 24 hours of five-minute summaries, with a 4 MB file limit. Older summaries drop first. The app removes expired records during use and on the next launch. The system may discard the cache sooner. **Off** removes the file and keeps up to an hour of live charts in memory.

**Machines** shows the proportion of successful hardware readings. Three consecutive transport failures record an outage in **Events**. The next valid reading records recovery. TCP measures connection setup time. Sort processes by CPU, GPU or RAM to see the five highest values. An average of at least 90% for CPU, GPU, memory or disk appears in orange.

**Models** shows average and peak generation rates. Token totals use recognized Ollama completion records, vLLM counter increments or an oMLX estimate based on observed time and rate. The ≈ symbol marks estimates. Generation and idle times require consecutive known states. GPU energy in Wh appears only when power readings can be attributed to one generating model. A dash means unavailable.

## Alerts

Edit a machine under **Settings → Connections → Manage machines**, enable **Local alerts**, set thresholds and save. Tap the overview alert strip to open **Events**. Alerts start disabled, run silently in the foreground and do not trigger system notifications or remote actions.

| Condition | Alert opens | Alert clears |
| --- | --- | --- |
| Unreachable | Three consecutive connection failures | Next valid hardware reading |
| CPU or GPU temperature | Two readings at or above the limit | Two readings at least 3 °C below the limit |
| Memory or disk usage | Two readings at or above the limit | Two readings at least two percentage points below the limit |

Defaults are 90 °C for CPU, 85 °C for GPU and 90% for memory and disk. Missing sensors interrupt the count. An open alert keeps its last reading until new data arrives. Pausing or leaving the app breaks consecutive sequences. The session shows the latest 80 events.
