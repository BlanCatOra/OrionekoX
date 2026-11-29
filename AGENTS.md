# OrionekoX development

- The app is built from `flutter/`. Android platform services live in `flutter/android/`, and the native terminal lives in `TMessagesProj_Terminal/`.
- Use the existing `material_ui` and `cupertino_ui` dependencies. Read UI tokens from `OxThemeScope` and `OxMotionScope`, and reuse `OxDialog` and `OxSheet` for overlays.
- Update Android views on the main thread. Preserve Harness event IDs and conversation ownership. Keep Markdown memory sources and their SQLite indexes consistent.
- Keep credentials, signing files, and machine-specific configuration out of version control.

See [Development](docs/DEVELOPMENT.md) for builds and tests, [Flutter architecture](flutter/docs/FRONTEND.md) for UI changes, and [Releasing](docs/RELEASING.md) for APK distribution. Respect [LICENSE](LICENSE) and [NOTICE](NOTICE).
