# Pair a computer by QR code

Pairing grants **read-only monitoring** to one device at a time. The wizard installs a dedicated service with a fixed set of queries. It leaves system SSH, interactive terminals, remote desktop, the router and firewall settings unchanged.

For an existing profile, [update the service in place](hardware.md#update-the-inventory). For a public cloud address, use [manual SSH](connections.md).

## On the computer

Use a standard user account on a trusted private network. Install Python 3.10 or later with pip and venv. Extract the [setup ZIP](https://github.com/rapha83/grumpylab-monitor/releases/download/v1.0.0/GrumpyLab-Setup-1.0.0.zip) and keep its subfolders together. The wizard needs the probes in `Sources/MonitorCore`.

| System | Launch the wizard |
| --- | --- |
| macOS | Open `scripts/Setup-GrumpyLab.command` in a graphical login session. |
| Windows | Open `scripts/Setup-GrumpyLab.cmd` with the Python launcher available. |
| Linux | Run `sh scripts/Setup-GrumpyLab.command` from the extracted folder with user systemd available. |

1. Run the launcher with `--check` for a local preflight or `--lang en` to select English. You can also select Brazilian Portuguese with `--lang pt`.
2. Confirm installation of dependencies in an isolated environment for your account. This step may download packages.
3. Choose **Install or repair**. Enter a unique display name, a stable private IPv4 or IPv6 address that the phone or tablet can reach, and a free TCP port. The suggested port is 22940.
4. Choose whether to include models, processes and containers available to the account. The [collector](collector.md) uses installed services, drivers and utilities. The wizard does not install GPU drivers, change Docker groups or import API tokens.
5. Review the settings and confirm. The service starts at login through a macOS LaunchAgent, a Linux user unit or Windows user startup. Keep the account signed in. If the system asks about incoming connections, allow only the private sources and port you intend to use. Do not forward this port to the internet.
6. Generate the single-use QR code. It expires in three minutes. Keep the terminal open. A temporary local page shows the code, or the terminal displays it on headless Linux. Close the page afterward.

## On the iPhone or iPad

1. Open **Settings → Connections → Manage machines → + → Scan QR Code**.
2. Allow camera and local network access when prompted. Scan directly from the trusted computer. Check the machine name, system, address and requested access.
3. Tap **Request pairing**. Compare the eight characters shown on both screens. If they match, approve the device on the computer and give it a label. Reject any mismatch.
4. The app checks the host key and tests hardware and optional collector readings before saving the machine. If you started in Demo, select **Connections** in Settings and save.
5. To add another device, choose **Pair device** on the computer and generate a fresh code.

Each device keeps its private key in its own Keychain. The QR carries the service public key and a temporary invitation. Keep QR images and state files private.

## Recovery and maintenance

| Symptom or action | Next step |
| --- | --- |
| Expired or rejected code | Check both clocks, reopen the scanner and generate a new code. |
| Duplicate machine or name | Check removed machines and restore the existing record if appropriate. The app will not silently replace credentials. |
| First reading failed after approval | The computer may have recorded the approval even though the app did not save a profile. Revoke it if you abandon setup. |
| No response | Check the login session, service status, route and chosen interface. If the address changed, repair the service and update the profile on each device. |
| Install or repair | Reuse the same account. Repair preserves service identity and authorized devices. If validation or startup fails, the wizard tries to restore the previous files and service. Check that the previous interface is available before retrying. |
| Revoke device | Blocks additional queries from the selected key, including on an existing connection. Removing the card from the app does not revoke it. |
| Remove service | Stops the monitor and removes its startup entry and pairing data for this user. The Python environment, conventional SSH profiles and existing collector port file remain. |
