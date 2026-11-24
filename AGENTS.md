# Development

OrionekoX is a local-first Android AI agent client with a Flutter front end, native C++ PTY terminal components, and Java backend modules.

Modules: `flutter` (including `packages/ox_motion`, `packages/ox_glass`, `packages/ox_chat`), `TMessagesProj_Terminal`, `TMessagesProj`, `TMessagesProj_AppStandalone`.

Build, test, and release instructions are documented in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/RELEASING.md](docs/RELEASING.md).
Flutter front end details: [flutter/README.md](flutter/README.md) and [flutter/docs/FRONTEND.md](flutter/docs/FRONTEND.md).

## Technical conventions

- Flutter 3.50.0 / Dart 3.14.0: use `material_ui` and `cupertino_ui` instead of `package:flutter/material.dart` / `package:flutter/cupertino.dart`.
- Read colors, typography, spacing, radii, and motion parameters from `OxThemeScope` and `OxMotionScope`.
- Update Android views on the main thread; use shared `OxDialog` / `OxSheet` for overlays.
- Keep Markdown memory sources (`L0–L3`) and rebuildable SQLite FTS5 indexes consistent.
- Preserve native Harness event IDs and conversation ownership.
- Store signing keystores, passwords, runtime credentials, and local SDK paths outside version control.

## Verification

```sh
cd flutter
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
flutter test
```

```sh
./gradlew :TMessagesProj:testDebugUnitTest
bash tools/sanitize-scan.sh
```

License and third-party attribution: [LICENSE](LICENSE), [NOTICE](NOTICE).
