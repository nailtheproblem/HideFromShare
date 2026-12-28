# Contributing to HideFromShare

HideFromShare runs on macOS 14.2 or later. Build with Xcode 16.3 or compatible Swift 6 developer tools. The app has no third-party dependencies.

## Source layout

- [HideFromShare](Sources/HideFromShare) owns the AppKit windows, SwiftUI panel, capture lifecycle and output.
- [HideFromShareCore](Sources/HideFromShareCore) contains the app catalog, [sharing rules](Sources/HideFromShareCore/Sharing.swift), identity checks, masking geometry, compositor and translations.
- [Unit tests](Tests/HideFromShareCoreTests) exercise the core with generated data. [Offline checks](Tests/Fixtures/Offline) replace screen, app and window APIs with in-memory doubles.

The [project instructions](AGENTS.md), [architecture](docs/01-folder-architecture.md), [specification](docs/02-specs.md) and [product scope](docs/03-product-plan.md) are maintained in Korean.

## Checks

Run `make check` for changes to filtering, sharing or language selection. It uses synthetic frames and virtual windows. Test changes to the allow-list with an excluded app and a similarly named public app. Check what happens when an old frame arrives after a filter change.

For dual output, assign one test app to the share window and another to HDMI. Confirm each is visible only on the opposite output. Repeat with both apps set to **Both**. A scope change during capture must clear both outputs until the presenter resumes. Use synthetic content for any device checks.

The following checks are separate because they interact with a logged-in desktop.

| Command | Scope |
| --- | --- |
| `make examples` | Renders sample data in offscreen controls and produces local and filtered sample frames. No screen recording required. |
| `make check-ui` | Opens test windows and exercises native window controls and keyboard shortcuts. |
| `Scripts/check-windows.sh --full-screen` | Also enters and exits full screen. |
| `Scripts/check-live.sh --sharing-only` | Uses two synthetic color windows and Screen Recording permission. Checks two simultaneous filters in memory without opening a share window or sending output to an external display. |
| `make check-live` | Requires Screen Recording permission. Opens two temporary test apps and checks live filtering, app launches, moving masks, blackout and recovery. |

Keep screenshots and reports free of real window titles, messages, local account names and file paths. Use `Scripts/examples.sh --all-stages` for the full panel set. The example images illustrate the compositor. They cannot verify what a specific meeting service transmits.

## Localisation

Add strings to every [language folder](Sources/HideFromShareCore/Resources) and to the typed keys in [Localization.swift](Sources/HideFromShareCore/Localization.swift). Keep each `%@` placeholder intact. Verify that the meeting instructions use the current output window title. When adding a language, include its permission description and register it in [Info.plist](Resources/Info.plist).

## Packaging

Run `make package` for the Apple silicon and Intel build. It produces a versioned universal ZIP and its SHA-256 file in `dist/`. The script extracts that ZIP, compares the bundle contents and verifies the signature. To check the local copy, run `(cd dist && shasum -a 256 -c HideFromShare.zip.sha256)`. The scripts use an ad hoc signature by default. They do not notarize, upload or publish the app.
