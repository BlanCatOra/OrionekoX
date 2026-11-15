# Development

OrionekoX is an Android AI agent client built with Java and native terminal components,
with a shared Flutter front end.

Modules: `TMessagesProj`, `TMessagesProj_Terminal`, `TMessagesProj_AppStandalone`,
`flutter`.

Build and test commands are documented in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
Flutter front end: [flutter/README.md](flutter/README.md).

- Update Android views on the main thread.
- Use the shared OxUI components and `OxDialog` for application interfaces.
- Keep Markdown memory sources and reconstructible SQLite indexes consistent.
- Preserve native Harness event IDs and conversation ownership.
- Store signing material and runtime credentials outside version control.

## Flutter front end

Flutter 3.50.0 stable / Dart 3.14.0, pinned with fvm. Flutter 3.50 removed
`package:flutter/material.dart` and `package:flutter/cupertino.dart`; use
`material_ui` and `cupertino_ui` instead.

```sh
cd flutter
fvm flutter analyze lib
fvm flutter test
```

Both must pass with zero warnings before a change is complete.

License and third-party attribution: [LICENSE](LICENSE), [NOTICE](NOTICE).
