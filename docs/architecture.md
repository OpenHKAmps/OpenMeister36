# OpenMeister 36 Beta architecture

The [Flutter entry point](../lib/main.dart) opens the local catalog before mounting the remote. Startup works without an amplifier, a network connection or another application. The package is `openmeister36`. Native runners use `org.openhkamp.openmeister36` where applicable.

| Boundary | Responsibility |
| --- | --- |
| [Remote](../lib/ui/gm36_remote.dart) | Routes editor actions, read requests, command reviews, transfers and library navigation. The [editor](../lib/ui/gm36_editor.dart) renders controls and the [guide](../lib/ui/gm36_guide.dart) supplies searchable help. |
| [Workstation](../lib/session/gm36_workstation.dart) | Coordinates the APP library, AMP preview, selection, comparison and backup. |
| [Amp profile](../lib/amp/gm36.dart) | Controller labels, selector values and conversion between MIDI and native settings. |
| [Session](../lib/session/gm36_session.dart) | Filters incoming channel events, serializes requests and retains the last valid bank. The [simulator](../lib/session/gm36_simulator.dart) owns a synthetic bank. |
| [Transport](../lib/midi/transport.dart) | Owns endpoints and connection lifetime. Separates read requests from guarded [beta commands](commands.md). |
| [Codec](../lib/protocol/gm36.dart) | Validates direction, lengths, addresses, payload and checksums independently of the transport. |
| [Libraries](../lib/library/gm36.dart) | Translates library metadata, archive fields and text records. [Comparison](../lib/library/gm36_comparison.dart) retains native resolution. |
| [Catalog](../lib/storage/gm36_catalog.dart) | Persists versioned records under `gm36-memories` in application support or IndexedDB. [Incoming files](../lib/storage/gm36_incoming.dart) are validated before addition. |

## State and safety

Connection checks can request panel and settings reports. An explicit bank read builds a local snapshot. A protected backup requires two matching responses on the same route. Preserve raw reports because controller maps omit reserved bits. Holding Compare requests a fresh bank when connected. Comparing the stored snapshot in Settings sends no requests. [The backup guide](backup-fidelity.md) explains how the latest explicit backup for the route provides the comparison tone on reconnect. See [session behavior](gm36-session.md).

An offline edit belongs to the APP draft until stored. A preview stays local. Simulator operations target synthetic records. Physical writes require separate safeguards and remain unverified on GM36 hardware. See [command limits](commands.md).

## Storage adapters

The adapted storage code retains its [original MIT notice](../lib/storage/LICENSE). Its implementation is included in this repository.
