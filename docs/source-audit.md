# Source and distribution notices

Multiple-library ZIP export uses [archive 4.8.3](https://pub.dev/packages/archive/versions/4.8.3/license) and its [posix 6.5.4](https://pub.dev/packages/posix/versions/6.5.4/license) dependency. Both have MIT licenses. Preserve their notices. The GM36 importer does not extract ZIP files.

Feedback uses Flutter’s [url_launcher](https://pub.dev/packages/url_launcher) 6.3.3 and its platform plugins under BSD three-clause terms. The lockfile records the versions and archive hashes. Keep their notices in packaged builds.

The [MIT license](../LICENSE) covers the project code and permits commercial use under its terms. Retain the project license and the [Mini Remote storage notice](../lib/storage/LICENSE). The [markovcd MIT notice](capture-notice.txt) accompanies the historical HughAndKettle reference material. These notices do not transfer rights to manufacturer names, third-party presets, manuals, proprietary application assets or recordings.

A source review of the earlier development tree at `aca034aed3663d572f009ca2486327ea96b4c364` found license files for 86 hosted packages including development dependencies. Primary notices included 79 BSD three-clause, one BSD two-clause, three MIT and three Apache 2.0 texts. The Android file selector also carried the Apache 2.0 notice for aFileChooser. Those counts describe that earlier lockfile only.

Before distributing a candidate, check [pubspec.lock](../pubspec.lock), native dependencies, fonts, icons and bundled notices for the actual target. Retain applicable complete license texts. Inspect **Global Settings → Open-source licenses** in a packaged build. Confirm the app identifier and document registrations, remove private test material and distinguish local builds from signed releases.

The [research ledger](research.md) links to third-party descriptions and observations. Commercial product references identify compatible equipment. OpenMeister 36 Beta is independent of the manufacturer. No official app resources or preset banks are distributed.
