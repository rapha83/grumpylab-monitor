# Data and privacy

Demo uses synthetic readings and never polls saved machines. In Connections mode, GrumpyLab contacts configured computers while active. The project does not operate a central telemetry service.

## Where data lives

| Location | Data | How to manage it |
| --- | --- | --- |
| Device Keychain | Machine catalog, addresses, usernames, SSH keys, optional API key, terminal password verifier and RDP approvals | Upgrade in place with the original signing identity. Each device is independent. |
| App preferences | Data source, history period and screen-awake setting | Change these in Settings. |
| Device cache | Summary readings, internal IDs, model names and events | Choose Off to remove the history file. Live readings remain in memory. |
| Monitored computer | Service identity, authorized public keys, configuration and collector | Revoke a device or remove the service in the pairing wizard. |
| Build Mac | App and team identifiers used by the guided installer | Local signing file outside the project. |

The 4 MB limit applies to the history file. The app, libraries and live desktop frames use separate storage or memory. Retention is at most 24 hours of summaries. If the app is closed, it removes expired records on the next launch. The operating system may discard the cache.

## What crosses the network

- Monitoring uses SSH and may query local AI services, processes and containers. Process lists stay in memory. Inference clients continue to contact their server directly.
- DNS names use the system resolver. Verify host keys through an independent channel.
- A QR code includes the name, address, port, public host key and temporary authorization. Never share it. Pairing grants monitoring access only.
- Terminal and desktop sessions have separate permissions. Enter the desktop password on each connection. Use trusted private routes or a VPN and review the [protocol limits](remote-access.md#remote-desktop).
- Initial setup may download third-party libraries. Xcode uses your Apple account for signing. Monitoring does not require your Apple credentials.

## Revoke access

Removing a card archives the machine and preserves credentials for restoration. To block a device, revoke its authorization in the monitoring service, interactive SSH and desktop service as applicable. Forgetting a local profile does not remove server permissions.

Use synthetic data when [reporting problems](https://github.com/rapha83/grumpylab-monitor/blob/main/SECURITY.md). Exclude screenshots of real machines, QR codes, configurations, logs, keys, addresses, certificates, signing profiles and device IDs.
