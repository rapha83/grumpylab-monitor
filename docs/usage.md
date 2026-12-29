# Using the dashboard

[Install](installation.md) · [Connections](connections.md) · [Terminal and remote desktop](remote-access.md)

## Organize machines

Open **Settings → Connections → Manage machines**. Tap a machine to edit its name, icon, group or favorite status. Drag the handle to reorder cards. The operating system stays fixed after registration. Linux defaults to the Tux icon.

The selector becomes a menu at four machines. At seven or more, group and favorite filters limit the cards, model list and combined token rate to visible machines. Hidden machines still report data and trigger events.

**Remove from dashboard** stops polling and keeps credentials. Restore the same identity under **Removed**. Keep at least one machine on the dashboard. To block future connections, [revoke access on the computer](privacy.md#revoke-access).

## Read the charts

- **Overview** compares machines over the selected period. A dash indicates missing data.
- **Machines** shows availability and [hardware readings](hardware.md). With the [collector](collector.md), tap CPU, GPU or RAM to sort processes.
- **Models** identifies series by model, service and machine. Only simultaneous live rates contribute to the total. Completed Ollama averages stay out of that sum. The ≈ symbol marks estimates.
- **Events** shows outages, [local alerts](installation.md#alerts) and recoveries. Set limits in each machine's editor. Backgrounding the app stops monitoring.

Ollama's inventory shows loaded models. Its generation rates require a [compatible log integration](architecture.md#generation-rates) beyond the generic collector.

## Use a stationary dashboard

Enable **Keep screen awake** in Settings. The system resumes control of auto-lock when the app loses focus. In iPhone Duo tabletop mode, the generation chart sits above the fold. Use the lower panel to select a machine, change the time window or open a remote session.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Only examples appear | Select **Connections**, save and check Local Network permission. |
| Every machine went offline | Check Wi-Fi, VPN routing and source address rules. A Wi-Fi DHCP reservation does not determine a VPN address. |
| Host key changed | Stop and verify the key directly on the server before editing the profile. |
| QR expired | Check both clocks and generate another invitation. |
| Model loaded without a rate | Check for active generation and confirm that the service exposes the required counters. |
| App stops opening after several days | Check signing validity in Xcode and [upgrade in place](distribution.md#upgrade-an-existing-installation) with the same identity. |
