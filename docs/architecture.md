# GrumpyLab architecture

The app connects directly to each computer over SSH. [QR pairing](pairing.md) sets up a dedicated service with a fixed set of read-only commands. [Manual setup](connections.md) uses an existing SSH server. Both paths work without a central server.

| Directory or file | Responsibility |
| --- | --- |
| `App/` | App lifecycle, UIKit, connections, Keychain and local history |
| `Sources/MonitorCore/` | Models, parsing, aggregation and alert rules |
| `Native/DesktopRDP/` | RDP client bridge |
| `scripts/pairing/` | Setup wizard and monitoring service |
| `scripts/collector.py` | Optional queries on the monitored computer |
| `Tests/` | Isolated tests for the core and Python tools |

## Machine identity

The local Keychain catalog holds each machine's name, platform, icon, group, favorite flag and display order. The three original identities retain their account suffixes from 0.4.2. If the catalog is absent, the app uses these identities without rewriting credentials. The first edit saves the catalog. New machines receive permanent UUIDs.

Each device has its own monitoring key. Each machine identity has separate entries for the monitoring profile, interactive profile and key, desktop destination and certificate. Archiving stops collection while preserving the ID for restoration. Invalid catalog data stops polling and blocks overwrites in Settings. List indices only control selection.

## Adaptive layout

UIKit keeps one monitor per session. Wide iPad windows show up to three computers per row. The iPhone Duo cover screen summarizes each machine. With no active split, the landscape overview can compare three machines at 740 × 440 points or larger. Portrait uses two columns from 620 × 490 points. The machine list and details scroll independently. Narrow windows use one column. Resizing retains the selected machine, page and time window.

With SDK 27.1 or later, `DashboardSurface` uses UIKit reserved regions to place panels beside or above each other with margins around the fold. When a split is near the edge, the layout uses only the larger region. Older systems use the standard layout. See [iPhone Duo design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) and [UIKit reserved regions](https://developer.apple.com/documentation/uikit/uiview/reservedregion).

## Polling

One foreground task per machine serializes requests on the main SwiftNIO SSH connection. WSL discovery and memory queries open separate connections on demand because some restricted Windows SSH servers repeat the first command across channels. The app reuses connections between rounds and closes them on entering the background.

After a round, the app waits three seconds on Windows and five on macOS and Linux. Four light samples with no active models or alerts increase the wait to ten seconds. Activity shortens it again. Demo updates every two seconds. The [optional collector](collector.md) has its own SSH session and waits five seconds after each round, so a slow collector leaves the main sensors responsive.

- **Linux** reads kernel and filesystem data. GPU queries try NVIDIA first and then AMD.
- **macOS** reads capacity, disk, network counters, GPU utilization and available sensors. Throughput uses actual elapsed time. A counter reset or interface change invalidates the affected rate.
- **Windows** uses PowerShell to query total processor time, falling back to `LoadPercentage`. It also reads memory, disk and cumulative network totals. Rates require two valid readings. Virtual adapters can include internal traffic. NVIDIA drivers supply GPU, temperature, power, fan and VRAM readings. Optional WSL monitoring checks running distributions before reading memory, though the state can change between commands.

The command set and API paths are fixed. The optional distribution name has character and length limits. Device connection settings stay in Keychain.

## Model activity

On macOS, oMLX exposes `GET /admin/api/activity` and Ollama exposes `GET /api/ps`. On Windows, hardware readings can include Ollama independently of WSL. Services listen on the computer's loopback interface.

A monitoring service can return `GL-MODELS/2 omlx <base64>` and `GL-MODELS/2 ollama <base64>`. Each line carries a JSON response. A missing or malformed line affects only that service. The oMLX key stays on the Mac in this configuration. The legacy `GL-MODELS/1 <base64>` format supports oMLX on Mac A and Ollama on Mac B and Windows.

Without a collector, a Mac can use separately configured SSH tunnels. Only oMLX requests can receive an authentication header. Legacy profiles retain their original port. A collector response suppresses additional tunnels.

When a Mac advertises `GL-ACTIVITY/1`, the app sends `grumpylab-activity-v1` between sensor rounds. It waits 600 ms after each response. One service can keep reporting if the other fails. If both fail, the next sensor round retries.

oMLX supplies `tokens_per_second` or enough data to divide generated tokens by elapsed seconds. Generation takes priority over loading. Missing readings leave gaps. Ollama lists resident models. An advancing `expires_at` across two samples indicates possible recent use when the expiry is less than a day ahead. This signal alone cannot establish a generation rate.

## Generation rates

An optional Ollama log integration, separate from the generic collector, can filter the last 128 KiB of `server.log` locally. The app receives up to 48 measurements per reading. Log text, prompts and replies stay outside this protocol.

- `GL-LOG/1 <file> <size>` identifies the file generation and byte count.
- `GL-RATE/1 <end> <slot> <task> <type> <tokens> <rate>` records the byte offset after a complete line. Type `L` is the live `tg_3s` window, `F` the final `eval time` average and `P` input processing. Only recent live samples contribute to the sum. Log formats vary by engine and version.
- Capabilities from `/api/show` can accompany each model in `/api/ps`. Embedding-only models are excluded. If several generators remain eligible, the rate appears in an unattributed series. Legends distinguish machines and services.
- A cursor suppresses duplicates and skips older entries on startup, resume, rotation or truncation. A rate expires after seven seconds. Following a read failure the app can recover new averages for up to 90 seconds if the log segment remains available. Charts use collection time.
- oMLX can report `GL-STATS/1 <prompt> <cache> <prefill>` for input totals, reused tokens and session-average prefill speed. The chart prefers the current prefill rate when available.

## State and failures

`Monitor` combines detailed samples for up to one hour, summaries for up to 24 hours, service status and events. MonitorCore parsers represent missing fields as optional values. A service failure preserves machine readings. A failed machine command clears current metrics and creates a chart gap.

DNS and TCP each have a six-second deadline. Queries have an eight-second timeout and a 1 MiB response limit. Retries back off to one minute. Three transport failures mark the machine unreachable. A rejected key or identity mismatch stops further attempts for that session. Pausing closes connections. Changing mode or source clears readings.

## Short history

`RecentHistory` groups the last 15 minutes into five-second intervals, the rest of the last hour into minutes and older samples into five-minute intervals. Persisted blocks span five minutes. Averages use the sum and count of valid readings. A block starting outside the selected window is excluded even if it partially overlaps.

`HistoryFile` uses a serial queue, complete file protection and atomic replacement in Caches. Writes occur at five-minute boundaries, when polling stops or when retention changes. The file holds internal machine IDs, model names, services, counters, statistics and up to 256 transitions. Events shows up to 80 records. Destinations, keys, arguments, process names and event text stay out of the file. The oldest blocks go first if the file exceeds 4,000,000 bytes. Changing only retention leaves Keychain unchanged.

## Terminal

On Duo, `DashboardTabs` hosts a single dashboard in native containers. Both menu and detail routes go through `TerminalLock`. An actor serializes access to the password verifier in Keychain. The interactive profile uses a separate key per machine and requires owner authentication. It contains no model API tokens.

`InteractiveSSH` opens a new SwiftNIO SSH connection, checks host identity and waits for PTY and shell confirmation. SwiftTerm receives the session bytes. The app ignores remote link and clipboard requests, hides output when inactive and ends the session in the background. See [remote access](remote-access.md).

## Alerts and languages

Each catalog entry can hold optional rules. Consecutive sample counts live in session memory. Local history retains alert and connectivity transitions. After reopening, the app validates rules and treats the last reading as stale until a new sample arrives. Only primary machine readings advance alert counters. The banner and Events include machines hidden by filters.

The project ships `Localizable.strings` and `InfoPlist.strings` for English and Brazilian Portuguese. Model state logic is independent of translated labels. Tests compare localization keys and argument counts.

## Verification

Follow the [test guide](development.md#tests) for parser, sensor, model, history, network, layout and session tests. On iPad, check the transition from generation to idle, the last rate and simultaneous WSL and Ollama readings. Verify Duo posture changes on hardware as well.
