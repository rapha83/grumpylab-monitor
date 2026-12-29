# Terminal and remote desktop

Monitoring, terminal and desktop access have separate permissions. QR pairing grants read-only monitoring. Demo lets you explore controls without loading profiles, generating SSH keys or opening real sessions.

## Local password

1. Open **Settings → Terminal password** or select a machine in **Terminal**. On iPhone Duo, Settings is in the more options menu.
2. Create and confirm a password of 8 to 128 characters. It protects terminal and desktop sessions on this device. There is no default password or recovery flow. Keep it somewhere safe.
3. Enter the password or use enabled biometrics to open a session. To change the password, supply the current one in Settings.
4. Five failed attempts start a 30-second delay. Further failures increase the delay up to 15 minutes. Connection forms expire after three minutes. Returning to the dashboard or backgrounding the app ends access.

Verification stays local. The device Keychain stores a PBKDF2-HMAC-SHA256 verifier with 600,000 iterations, a random 16-byte salt and attempt state. These items are device-bound and require an unlocked device. The app never sends its local password over SSH. The system asks for owner confirmation to manage keys and save profiles.

## Touch ID and Face ID

Select a machine in **Terminal**, enter the current password and enable Touch ID or Face ID. Confirm on the device. Any enrolled fingerprint can authorize a connection. Enable this only if you trust every enrolled fingerprint.

Biometric authorization applies to a single connection to a saved profile for up to 45 seconds. If the profile changes or time runs out, authenticate again. The local password remains available, with system confirmation at connection time.

To disable biometrics, enter the current password in **Settings → Terminal password** and use the disable option. Changing the local password also disables biometrics. After enrollment changes, use the password to re-enable access. See Apple's [current biometric set](https://developer.apple.com/documentation/security/secaccesscontrolcreateflags/biometrycurrentset).

## SSH terminal

1. Open **Terminal** or the machine detail screen. Enter an IP address or DNS name, port, username and the server's Ed25519 public host key in OpenSSH format. Verify the key through a trusted channel. A mismatch stops the connection.
2. Tap **Copy terminal public key**. On first use this creates a dedicated identity for this machine. Only the public key goes to the local clipboard for three minutes. Authorize it separately on an account allowed to open an interactive shell. Commands run with that account's permissions. Keep the monitoring key restricted.
3. Choose the environment. macOS uses the account shell. Linux offers the login shell, Bash or Zsh if installed. Windows supports PowerShell or WSL. For WSL, specify the distribution. The connection goes through Windows SSH and uses the distribution's default user.
4. **Save profile** stores the configuration without connecting. Tap **Connect** to open a pseudoterminal (PTY). **Disconnect** closes the channel. The app does not save terminal output to metrics history.

**Forget access** deletes the local terminal profile and private key for that machine. Also remove the corresponding public key on the server to revoke its authorization. Monitoring remains independent.

### Keyboard

The top-right keyboard button and the collapse button at the end of the shortcut row hide the software keyboard and shortcuts together. Scroll the row horizontally to reach Home, End and function keys. The terminal resizes the character grid and informs the SSH session. If you are reading older output, resizing preserves your position. At the bottom, the last line stays visible.

## Remote desktop

Use the monitor icon or **Machines → Screen**. Choose a machine and unlock access. Enable the appropriate desktop service separately on the computer. Use a trusted private network or VPN. The client only accepts [private destinations](connections.md#address-selection).

- **macOS** uses [Screen Sharing](https://support.apple.com/guide/mac-help/mh11848/mac) on port 5900 with VNC and Apple Remote Desktop authentication. Enter an authorized account's short name and password. The physical display remains visible. Images and keystrokes lack end-to-end encryption.
- **Windows** uses [Remote Desktop](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remotepc/remote-desktop-allow-access) on port 3389 with network-level authentication. Use the account password instead of the Windows PIN. RDP can lock the local console even in view-only mode.
- **Linux** supports VNC or RDP in the machine editor. Classic VNC uses a separate password of up to eight bytes and does not encrypt images or keystrokes. Changing protocols does not convert credentials.

For RDP, select **Verify certificate**. Compare the SHA-256 fingerprint with the active server certificate through an independent channel before approval. If a reference was transferred by USB, the app checks that too. A mismatch blocks the connection. Verify any legitimate replacement before removing the previous approval.

### Controls

| Action | Gesture |
| --- | --- |
| Navigate the image | Pinch to zoom and drag to pan. Use the circular arrow to reset zoom. |
| Send input | Select **View only → Enable control**. Tap **Controlling** to suspend control. |
| Use a virtual mouse | Tap **Mouse**, confirm control and slide one finger to move the pointer. Tap anywhere to click at the pointer. Tap Mouse again for direct touch. |
| Double-click, right-click or scroll | Double-tap, hold one finger or scroll with two fingers, respectively. |
| Drag or select text | Position the pointer, double-tap and hold the second tap until the pointer highlights. Move your finger and release to drop. |
| Full screen | Tap the diagonal arrows to hide controls. The upper-right floating button restores them. |
| Help or disconnect | Tap **?** for gestures and recent Mac session metrics. Tap **X** to disconnect. |

The client prefers a saved desktop profile. On first use it can suggest the monitoring username and address. After the first frame it saves the address, port and username in the local Keychain. Certificate approval is bound to the RDP endpoint. Desktop sessions do not reuse SSH keys, store desktop passwords or redirect files or the clipboard. Losing focus hides the image and suspends control. Entering the background ends the session.
