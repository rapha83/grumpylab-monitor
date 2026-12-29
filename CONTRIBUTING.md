# Contributing to GrumpyLab

Read the [license](LICENSE) and [architecture](docs/architecture.md) first. For a large change, open an issue describing the problem and proposed solution. Follow the [security policy](SECURITY.md) for confidential reports.

## Prepare a change

1. Branch from `main` and focus on one problem.
2. Use Demo or synthetic fixtures. Choose documentation addresses and names such as `node.example.org`. Keep raw logs, pairing codes, signing files, real screenshots and infrastructure details private.
3. Add a regression test. Preserve Keychain identifiers and compatibility with existing profiles. Update both English and Brazilian Portuguese when changing interface strings. Write project documentation in English.
4. Run the [relevant tests](docs/development.md#tests). If you add or remove distributed files, update `scripts/release-files.txt` and check the generated archives.
5. Review `git status --short`, `git diff --cached --check` and the staged content before pushing.

## Open a pull request

Explain the problem, the change, what you tested and any limits to verification. Include migration steps for changes affecting stored data. Use Demo screenshots for interface changes. Exclude signing team changes, local profiles and compiled libraries.

Confirm that you have the right to contribute under the project's license. Preserve third-party notices and attribution.
