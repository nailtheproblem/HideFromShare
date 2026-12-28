<h1 align="center">
  <picture>
    <source media="(max-width: 600px)" srcset="media/cover-en-compact.webp">
    <img src="media/cover-en.webp" width="100%" alt="HideFromShare — Selective screen sharing for macOS">
  </picture>
</h1>

<p align="center">
  <strong>English</strong> · <a href="README.ko.md">한국어</a>
</p>
<p align="center">
  <a href="https://github.com/nailtheproblem/HideFromShare/releases/latest">Download</a> ·
  <a href="#install">Install</a> ·
  <a href="#screen-sharing">Screen sharing</a> ·
  <a href="#sharing-options">Sharing options</a> ·
  <a href="#hdmi-and-projectors">HDMI</a> ·
  <a href="#privacy-and-limits">Privacy</a> ·
  <a href="#development">Development</a>
</p>

**HideFromShare** keeps your apps visible on your Mac. Choose which ones to hide in a meeting, on a projector or on both at once.

| On your Mac | In the shared window |
| :---: | :---: |
| ![A sample presentation with a Messages window in front](docs/images/en/local.webp) | ![The same presentation with a black rectangle covering Messages](docs/images/en/shared.webp) |

<p align="center"><sub>Sample windows rendered with the app’s masking code.</sub></p>

**In your meeting app, share only “HideFromShare — Share Window”.** Sharing your original display, an app directly or a mirrored HDMI screen bypasses the filter.

## Install

Requires **macOS 14.2 or later**. HideFromShare uses Swift, AppKit, SwiftUI and ScreenCaptureKit, with no external packages.

### Build from source

With Xcode 16.3 or compatible Swift 6 developer tools, run these commands in Terminal. Quit any running copy before installing. Skip the first two lines if you already have the source folder open.

```sh
git clone https://github.com/nailtheproblem/HideFromShare.git
cd HideFromShare
make install
open "$HOME/Applications/HideFromShare.app"
```

### Use the universal ZIP

[Download the universal ZIP](https://github.com/nailtheproblem/HideFromShare/releases/download/v1.0.0/HideFromShare-1.0.0-macOS-universal.zip) for Apple silicon and Intel Macs. Unzip the archive and move HideFromShare to Applications. The build is ad hoc signed and has no Apple notarization. If macOS blocks it, use the source build above.

To verify the download, save the [SHA-256 checksum](https://github.com/nailtheproblem/HideFromShare/releases/download/v1.0.0/HideFromShare-1.0.0-macOS-universal.zip.sha256) alongside the ZIP. In that folder, run `shasum -a 256 -c HideFromShare-1.0.0-macOS-universal.zip.sha256`.

## Screen sharing

1. Select the apps to hide under **Running**. Use **All** or **⌘F** to find an installed app before opening it. The selection applies when the app launches.
2. Click **Open Share Window**. Grant Screen Recording access if prompted. If macOS asks for a restart, reopen HideFromShare and repeat this step.
3. In the meeting app’s window picker, select **HideFromShare — Share Window**. Check the preview before presenting. Keep the window open while sharing.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/dark.png">
    <img src="docs/images/en/selected.png" width="322" alt="Running apps with Messages and Mail selected">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/all-dark.png">
    <img src="docs/images/en/all.png" width="322" alt="All apps with a search field and running indicators. Mail is selected before launch.">
  </picture>
</p>

Search by name, filename or bundle ID. **All** combines standard application folders with the local Spotlight index. Use **… → Add App…** for an app outside those locations.

The interface follows the system language. Choose **… → Language** to switch between English, 한국어, 日本語, 简体中文 and 繁體中文. The share window title and instructions change together.

## Sharing options

Click the blue **Both** menu next to a selected app to change where it stays hidden. **… → Sharing** applies one setting to all selected apps and sets the default for new selections.

| Hide on | Share window for Discord or a meeting | Extended display |
| --- | --- | --- |
| **Both** (default) | Hidden | Hidden |
| **Screen sharing only** | Hidden | Visible |
| **HDMI only** | Visible | Hidden |

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en/sharing-dark.png">
    <img src="docs/images/en/sharing.png" width="322" alt="Messages hidden in the share window and Mail hidden on the projector. Both outputs are selected.">
  </picture>
</p>

**Output** controls which screens start. To use both, select **Share Window +** the display name and click **Start Both Outputs**. Each output needs at least one app to hide. An app assigned to just one output can appear on the other.

Changing where an app is hidden or unchecking an app hidden on an active output turns all outputs black. Check the settings before clicking **Resume**. If an output no longer has any apps to hide, add a rule for it or stop and select the remaining output.

## HDMI and projectors

In System Settings → Displays, use an extended desktop. Select the external display under **Output**, then click **Show on External Display**. With multiple displays, **… → Source Display** selects the screen to capture.

A projector can show the original desktop as soon as it connects. Keep the projector blank until the filtered output is ready. **Stop Output** and quitting the app reveal the normal extended desktop again.

## Controls

| Action | Result |
| --- | --- |
| **… → Black Out Windows** | Covers each selected window with a black rectangle. |
| **… → Blur Background** | Darkens and blurs the area behind each excluded window. |
| **… → Hide Windows** | Reveals the windows underneath. |
| **Hide Everything** or right-click the menu bar icon during output | Turns the entire output black until **Resume**. **⌃⌥⌘B** is available when shown on the button. |
| **⌘W** | Closing the controls keeps output running. Closing the share window stops capture and leaves a simultaneous HDMI output black until resumed or stopped. |
| **⌘0** or click the Dock or menu bar icon | Reopens the controls. **Show Share Window** restores a minimized share window. |
| **⌘M** · **⌃⌘F** · **⌘Q** | Minimize, toggle full screen or quit the app. |

## Privacy and limits

- Each output uses ScreenCaptureKit to capture eligible apps on the source display. It excludes the apps hidden on that output, HideFromShare, the Dock and the menu bar. Some helper windows may also be missing.
- Masks follow rectangular window bounds. Fast movement, transparency and changes in window order can affect the edges. Check what is visible underneath before using **Hide Windows**.
- The filter works by app. It cannot redact a single browser tab or content copied into another visible app. Audio shared through a meeting app is separate.
- App selections, sharing options, language, mask style and pointer settings stay on this Mac. HideFromShare does not save a recording, capture audio or send frames over the network.

## Development

```sh
make build       # Build the app for this Mac in dist/
make check       # Run unit tests and offline sharing checks
make examples    # Render sample windows and frames in .build/shots/
make package     # Create the universal ZIP and SHA-256 checksum
```

See [Contributing](CONTRIBUTING.md) for the source layout and the separate window and live capture tests.

## License

[MIT](LICENSE). The documentation layout follows [Austin’s Docs Architecture](https://github.com/nailtheproblem/austin-docs-architecture). See [documentation credits](THIRD_PARTY_NOTICES.md).
