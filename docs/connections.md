# Connect a local or cloud server

GrumpyLab uses SSH directly. You need permission on the computer and a network route from the device. A cloud provider account is not part of the app configuration. Set up any required VPN separately.

| Feature | Accepted destination |
| --- | --- |
| Manual monitoring and terminal SSH | IPv4, global or private IPv6, or a fully qualified DNS name |
| [QR pairing](pairing.md) | Private numeric address of the chosen interface, including a reachable private VPN interface |
| [Remote desktop](remote-access.md) | Private IPv4, unique local IPv6, or a name resolving to one of these addresses |

## Add an SSH profile

1. Confirm that the SSH server accepts connections from the device. Connect your VPN first if required.
2. Open **Settings → Connections → Manage machines → +**. Choose manual setup, select the operating system and save the machine.
3. Enter an address such as `render.example.org` or `2001:db8::25`. These are documentation examples. IPv6 brackets are optional. Enter the port separately and omit schemes, usernames and paths from the address field.
4. Enter the monitoring username and the server's Ed25519 public host key in OpenSSH format. Verify it through an independent source such as the provider console. Separately authorize the public monitoring key generated on the device. The device private key stays in the Keychain. The app does not import SSH config files, aliases or cloud credentials.
5. Save, allow local network access if prompted and check the first reading. Add the [optional collector](collector.md) for processes, AI service data and hardware inventory. Use a [separate profile and key](remote-access.md) for interactive access.

An unrestricted shell account can grant permissions beyond monitoring. Limit access on the server to the intended operations. For fixed read-only queries over a private route, the QR service is an alternative to manual setup. Choose one method for each machine.

## Platform settings

- **macOS** uses the SSH account for monitoring. An existing compatible service can query oMLX and Ollama locally. For SSH tunnels, set each service port and supply an oMLX API key on the device only if required.
- **Windows** uses the Windows account that owns the WSL distribution. Enter the exact name of a running distribution for WSL memory readings, or leave the field blank to monitor the Windows host alone.
- **Linux** uses system utilities and [available sensors](hardware.md). The optional collector adds inventory and local service queries.

## Address selection

The app resolves names on each new connection and verifies the SSH host key even after a DNS change. Active connections stay on their current host. Use at least two ASCII labels for DNS, encoding internationalized names in ASCII. Loopback, link-local, multicast and interface-scoped addresses are not supported.

For remote desktop the client uses the first eligible private address in system order. The profile keeps the original name and port. If the first private route is unreachable, enter the correct private IP. The RDP certificate remains tied to the profile.

The QR service requires private addresses on both sides. Eligible ranges are RFC 1918 IPv4 and IPv6 ULA. Carrier-grade shared address space is excluded. See the IANA [IPv4](https://www.iana.org/assignments/iana-ipv4-special-registry/) and [IPv6](https://www.iana.org/assignments/iana-ipv6-special-registry/) registries. The app does not change firewall settings or server access rules.

## Troubleshooting

| Status | Check |
| --- | --- |
| DNS failure | Full name and VPN DNS availability |
| Connection refused | SSH service and configured port |
| Timeout | Route and inbound access rules on the server or provider |
| No route | Network connection and VPN routes |
| Host key mismatch | Stop and verify the server identity through a trusted console before making changes |

## Keep existing profiles

[Upgrade in place](distribution.md#upgrade-an-existing-installation). Existing addresses require no automatic conversion. An IPv4 QR service does not need a repair just to keep its original address. To switch interfaces, use **Install or repair** under the original account and edit the address on each device.
