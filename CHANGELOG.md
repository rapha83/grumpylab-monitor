# GrumpyLab 1.0.0 · build 23

## Upgrading

Keep the existing app installed. Use the same bundle ID, signing team and Keychain access. Each iPad and iPhone stores its own profiles. Existing connections require no new keys, pairing or collector update.

## Changes since 0.11.0

- Saving unrelated preferences preserves each original connection record. Catalog format and access identifiers remain stable.
- The installer checks provisioning profile expiration and package version before USB transfer.
- If the first reading or service startup fails during repair, the wizard tries to restore the previous files and restart the registered service. Repair preserves identity and authorizations.
- Large inventories no longer block basic readings. After a long pause, vLLM waits for a fresh sample before calculating rates. It keeps up to 96 historical series per machine.
- The cache reader drops inconsistent counters before aggregation. In-memory history removes expired blocks in one pass on resume.
- The release provides separate app project, setup and source archives with SHA-256 checksums.

## Limitations

The dashboard and navigation retain the 0.11.0 layout. Collection runs in the foreground. QR pairing and remote desktop require private destinations. Manually configured SSH supports public destinations. Sensor and GPU identification depend on drivers. Signing renewal is unchanged.

[Installation](docs/installation.md) · [Upgrades and checks](docs/distribution.md) · [Privacy](docs/privacy.md)
