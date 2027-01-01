# OpenMeister36

Read [parity](docs/parity.md) and [verification](docs/verification.md) before changing behavior. Use [architecture](docs/architecture.md) for code ownership and [protocol](docs/protocol.md) for model-specific rules.

- Build from [lib/main.dart](lib/main.dart). Keep package `openmeister36`, app ID `org.openhkamp.openmeister36` and catalog `gm36-memories` independent. No sibling checkout or cross-project path dependency.
- GM36 beta write paths are in scope. Develop with injected drivers, synthetic banks and the simulator. Never connect to real hardware, send MIDI, change power or configure a network without current explicit authorization. Begin any authorized device check read-only. A read or backup never authorizes a write.
- Check [command limits](docs/commands.md) before changing output. Keep the controller chart, transport checks and tests in sync. Use [command replay](docs/command-replay.md) for recorded writes and [probe replay](docs/probe.md#replay-a-capture) for read-only captures. Both replay tools work offline.
- Preserve existing backups, original record bytes and notices. Keep private captures, user libraries, identifying logs, signing material and build outputs out of Git. Never create recovery copies, push or publish unless requested.
- Keep the [GM36 chart](docs/gm36-parameters.md) separate from the Deluxe 40. Use independent artwork. Preserve research privately with origin, version, SHA-256 and evidence limits.
- Before inferring official behavior, check the [installed GM36Remote build and static evidence](docs/research.md#installed-app-inspection). Keep the two amp models separate.
- Follow [contributor checks](CONTRIBUTING.md) and [versioning](docs/versioning.md). Update regression tests and affected acceptance rows together. Report what was analyzed, simulated, built, physically observed or exchanged with the official app separately. Keep the beta label until GM36 hardware verification.
