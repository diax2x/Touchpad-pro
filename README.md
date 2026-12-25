<div align="center">

<img src="Resources/Icon.png" width="112" alt="Touchpad Pro">

# Touchpad Pro

**English** · [Русский](README.ru.md)

Switch apps, dim the display and adjust volume without moving your hand off the trackpad.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-24292f?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple-Silicon-087cff)
![1.0.0-beta.2](https://img.shields.io/badge/main-1.0.0--beta.2-805ad5)
[![MIT](https://img.shields.io/badge/License-MIT-168563)](LICENSE)

**[Download for Mac · DMG](https://github.com/diax2x/Touchpad-pro/releases/download/v1.0.0-beta.2/Touchpad-Pro-1.0.0-beta.2-arm64.dmg)** · [Website](https://diax2x.github.io/Touchpad-pro/?lang=en) · [Release notes](https://github.com/diax2x/Touchpad-pro/releases/tag/v1.0.0-beta.2) · [Report a bug](https://github.com/diax2x/Touchpad-pro/issues/new?template=bug.md)

<img src="docs/gestures.gif" width="800" alt="Right Command and trackpad gestures for favorites, volume and brightness">

</div>

[Install](#install) · [First gesture](#first-gesture) · [Features](#features) · [Recipes](#recipes) · [Troubleshooting](#troubleshooting) · [Build](#build)

## Install

Requires an **Apple silicon Mac** and **macOS 15 or later**. The built-in trackpad is the best place to start. External Magic Trackpad support is experimental.

1. [Download the DMG](https://github.com/diax2x/Touchpad-pro/releases/download/v1.0.0-beta.2/Touchpad-Pro-1.0.0-beta.2-arm64.dmg), open it and drag Touchpad Pro into Applications.
2. Eject the image and launch the installed copy. Select EN in the guide or use **Система → Language → English**.
3. Enable Touchpad Pro in **System Settings → Privacy & Security → Accessibility** for pointer lock and window control.
4. In Zones, choose a key, trackpad area and action. Skip closes the guide. Turn off Test when ready to run commands.

> [!IMPORTANT]
> **Mac can’t verify the developer?** This beta is locally signed and has not been notarized by Apple. Only if you trust the download, after attempting to launch, go to System Settings → Privacy & Security → Open Anyway and confirm. Stop if macOS reports malware or file damage. [Apple’s guide](https://support.apple.com/en-us/102445) · [Build from source](#build)

Click **?** for contextual help. Restart the guide in **System → Tutorial** or check permissions and try right ⌘ under **System → Practice**. Closing the window keeps the app in the menu bar.

> Upgrading from 0.9.10? Export your settings in **System**, disable the old login item and quit the app first. The beta has a new bundle ID. Import your JSON, review mappings in Test mode and grant permissions to the installed copy again.

## First gesture

Hold **right ⌘**, next to the space bar. Start at the bottom edge and slide left or right. Release ⌘ to open the highlighted favorite. Changed your mind? Move inward toward the center or press **Esc** before releasing ⌘.

| Start here | Move | Default action |
| --- | --- | --- |
| Top | Left / right | Browse running apps |
| Bottom | Left / right | Browse favorites |
| Left | Up / down | Adjust display brightness |
| Right | Up / down | Adjust output volume |

You can lift your finger and continue browsing while holding ⌘. Without a modifier, lifting confirms the selection. Esc restores the starting level during an adjustment. It cannot undo shortcuts already sent or apps already launched.

## Features

<img src="Resources/Light.png" width="940" alt="Zones editor showing four trackpad edges and the Favorites list">

| What you want to do | Where to start |
| --- | --- |
| Reach frequent commands | **Zones** maps edges, corners and the center to taps, double taps, holds, slides, two-finger contacts, circles and Force Touch on supported devices. Record your own keyboard shortcuts. |
| Divide an edge into several controls | **Studio** lets you drag rectangles, draw ellipses or trace a freehand outline. The top assigned area wins. Simulate a path with the mouse before trying it on the trackpad. |
| Launch an action by drawing a letter | **Studio → Symbols** records a single stroke. Hold a modifier, start in unassigned space and draw in the same direction. Lift your finger to match it. |
| Change behavior by app | **Profiles** selects mappings by foreground app, device and modifier. Use either Command key, Option, Control, Shift, Fn when available, or no key. Exclude apps, games or full-screen windows. |
| Navigate tabs and windows | Switch, reopen and close tabs. Tile, minimize or move windows between displays. Navigate Spaces, Mission Control and App Exposé. The app switcher supports pinning, exclusions, current Space filtering and optional window previews. |
| Control media and hardware | Play, pause, skip, seek, mute, choose audio output and adjust compatible displays or keyboard backlighting. Track details and individual player volume support Music and Spotify. Microphone mute requires a writable device control. |
| Open a workspace | **Panels** combines apps, folders, files, websites, Settings links and Apple Shortcuts. Build nested radial menus or run a sequence of actions with one gesture. |
| Avoid accidental input | **Controls** adjusts typing delay, minimum travel, angle, large-contact rejection, double-tap timing and haptics. Modifier-free mode has its own thresholds. Pause for 5, 15 or 30 minutes from the menu bar. |
| Customize the interface | **Appearance** controls light, dark or system mode, glass density, tint, background color, corners, icon size and indicator placement. Native Liquid Glass requires macOS 26+. Older systems use a frosted material. |

## Recipes

### Watch a video

In **Profiles → Library**, preview **YouTube** and add it as a separate profile. Select your browser and check the activation key. The bottom edge seeks, the top changes speed, the left adjusts brightness and the right controls volume. Double-tap the bottom edge for play/pause. The player needs focus. The profile matches the browser, not a particular URL.

### Build a radial launcher

1. In **Panels**, create a list and add apps, folders or links. Add a second panel as a submenu if needed.
2. Choose **Zones → Center → Slide → Radial** and select the parent panel.
3. Hold the modifier and touch the center. Move toward an icon or continue toward a folder to enter its submenu. Release to open, or return to the current center to cancel.

### Use two axes

Choose the right edge, set **Volume** as the slide action and **Seek** as the cross-axis action under **Dynamics and second axis**. Slide vertically for volume and horizontally to seek. Use **Esc** to cancel a level change when the second axis is occupied. Start with zero acceleration and smoothing for linear response.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| The pointer moves | Turn off Test. Check Accessibility for the exact copy you opened. After replacing a local build, remove the old entry and add the current app again. The fallback can still show motion. Filtering may also affect an external mouse. |
| Nothing happens | Check Enabled, pause state, selected device, profile conflicts and exclusions. Use the reconnect button, then try Test. An active corner can take priority over an edge. |
| A gesture triggers too easily | In Studio, slide along the bottom edge three times for calibration. Review the proposed settings. Angle and travel thresholds affect all profiles using that activation mode. |
| Window previews are blank | Enable previews in Appearance, grant Screen Recording separately and relaunch. Minimized windows may have no image. |
| A command is unavailable | Check the focused app’s shortcuts, Automation permission for the player, and hardware support. Private macOS interfaces may change after system updates. |

## Privacy and settings

The default build sends no telemetry. The input filter checks modifiers, movement and key or button events without saving typed text. Shortcut recording runs in the settings window. Window previews stay in memory.

Use **System** to export or import JSON. Exports can contain personal paths, URLs, device IDs and executable actions. Review trusted files before turning off Test. Optional iCloud Drive sync saves local changes and asks before applying remote changes. It does not merge conflicting edits. Links, Shortcuts and optional update builds can use the network.

In the 1.0 beta, importing a profile keeps **Test** on across restarts. Review commands before turning it off. Automatic iCloud saves pause during this review. A changed cloud file requires fresh confirmation. Import regular JSON files up to 4 MB for settings or under 128 KB for the template library. With the pointer filter active, Esc also stops pending sequence steps.

## Build

Install Xcode 26 or Command Line Tools with the macOS 26 SDK or newer. Quit any running copy before rebuilding.

```bash
git clone https://github.com/diax2x/Touchpad-pro.git
cd Touchpad-pro
./build.sh
```

Move `Touchpad Pro.app` to Applications and open it there. The standard build needs no third-party libraries. For diagnostics, run `"Touchpad Pro.app/Contents/MacOS/TouchpadPro" --check` from the build directory before moving it. Terminal permissions can differ from the installed app’s permissions.

<details>
<summary>DMG packaging and updates</summary>

- `./build.sh --dmg` creates a disk image. The Finder layout uses `ds_store` and `mac_alias`, installed via Python 3 and pip under `.build`.
- `UPDATES=1 ./build.sh --dmg` includes Sparkle. Scheduled GitHub checks are opt-in under System. Installation requires confirmation. The feed includes beta versions.
- For distribution, increment both version fields in Info.plist. Set `DEVELOPER_ID` to your Developer ID Application identity, `NOTARY_PROFILE` to a saved notarytool profile and `SPARKLE_ACCOUNT` to the Sparkle key’s Keychain account. Run `UPDATES=1 APPCAST=1 ./build.sh --dmg`. Upload the DMG to release `v<version>`, then copy `.build/appcast.xml` to `docs/appcast.xml` on main. Forks should replace `APPCAST_URL`, `SPARKLE_PUBLIC_KEY` and the download prefix in build.sh.

</details>

### Share a profile

Copy an entry from the [library](Resources/Profiles.json) into a JSON array. List edges in top, right, bottom, left order. An empty bundle ID applies to any app. Import the file under **Profiles → Library** and review the actions before enabling them.

[Русский](README.ru.md) · [MIT license](LICENSE)
