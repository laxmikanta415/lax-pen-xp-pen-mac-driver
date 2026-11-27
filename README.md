# Lax Pen

[![CI](https://github.com/laxmikanta415/lax-pen-xp-pen-mac-driver/actions/workflows/ci.yml/badge.svg)](https://github.com/laxmikanta415/lax-pen-xp-pen-mac-driver/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/laxmikanta415/lax-pen-xp-pen-mac-driver)](https://github.com/laxmikanta415/lax-pen-xp-pen-mac-driver/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-lightgrey)

A free, open-source macOS driver and teaching toolkit for the **XP-Pen Deco 01 V2** drawing tablet.

Lax Pen makes the tablet light and smooth to write with in every app, gives its 8 express keys useful jobs, and adds tools for writing on top of anything on screen, plus a notebook that keeps your pages.

![Ink sample: pressure strokes, gradients, highlighter, shapes and text](docs/images/ink-sample.png)

## Features

**Writing in any app**
- A light touch is enough: strokes start at 0.5% of full pressure, adjustable.
- Pressure curve presets, a "full pressure at" point, and live meters with a test area.
- Adaptive smoothing that removes wobble without adding lag.
- Real tablet events, so pressure and tilt reach native apps and Chrome.
- Side buttons for right and middle click, with accidental grip presses ignored.
- Screen choice, proportion lock and a left-handed mode.

**Express keys**
- Ready to use: undo, redo, scroll up and down, Draw Anywhere and the notebook.
- Any action on any key: keyboard shortcuts that follow your keyboard layout, held keys, clicks, scrolling, pan, precision, switching screens, pause.
- Per-app layouts that switch automatically (Krita and Photoshop built in).
- On-screen hints and a key map.

**Draw Anywhere**
- A floating pen button turns on a see-through ink layer over any app, including full-screen apps.
- Tools: pen, highlighter, shapes (line, arrow, rectangle, ellipse), text, laser pointer, spotlight, zoom lens, eraser.
- 12 colours, any colour from a colour wheel, gradient presets and custom gradients.
- Blank, dark, grid, ruled and dotted boards.
- Undo, redo, and save a screenshot with your ink.

**Notebook**
- Notebooks and pages with thumbnails, all the writing tools, and page styles.
- PDF export of a page or a whole notebook.
- Stored locally in SQLite with daily backups. Nothing leaves your Mac.

**Tablet Check**
- A one-minute, step-by-step test of the pen, both side buttons and all 8 keys.

| Draw Anywhere toolbar | Tablet Check |
|---|---|
| ![Toolbar](docs/images/draw-anywhere-toolbar.png) | ![Tablet Check](docs/images/tablet-check.png) |

| Pen settings | Express keys |
|---|---|
| ![Pen settings](docs/images/settings-pen.png) | ![Express keys](docs/images/settings-keys.png) |

## Requirements

- macOS 13 Ventura or newer, on an Intel or Apple Silicon Mac.
- An XP-Pen Deco 01 V2 (USB ID `28BD:0905`).
  Other models are not supported yet. See [Contributing](CONTRIBUTING.md) to help add yours.

## Install

1. Download `LaxPen.dmg` from the [latest release](https://github.com/laxmikanta415/lax-pen-xp-pen-mac-driver/releases/latest), open it, and drag **Lax Pen** to **Applications**.
2. The first time, right-click Lax Pen and choose **Open**, because the app is not notarized by Apple.
   On macOS 15 or newer, use System Settings › Privacy & Security › **Open Anyway** instead.
3. Allow **Accessibility** when asked.
   Lax Pen needs it to move the pointer and send pen strokes and key shortcuts to apps.
4. Run the **Tablet Check** from the welcome window.

If XP-Pen's own driver is installed, quit it, so the two do not fight over the tablet.
Lax Pen warns you if it is running.

The [user guide](docs/USER-GUIDE.md) covers every tool, key and setting.

## Build from source

Requires Xcode 15.3 or newer.

```sh
swift test                 # 70 tests, including replays of recorded tablet data
scripts/build-app.sh       # universal "build/Lax Pen.app"
scripts/make-dmg.sh        # build/LaxPen.dmg
```

`build-app.sh` signs with the first "Apple Development" identity in your keychain, or one named in `NIB_SIGN_IDENTITY`.
A free Apple ID in Xcode gives you one.
Without one it signs ad-hoc, which works, but macOS then asks for permissions again after every rebuild.

## How it works

The tablet has a vendor mode in which it reports raw position, pressure, tilt, buttons and keys.
Lax Pen switches it into that mode, takes exclusive control of its pen interfaces, processes every report (tip threshold, pressure curve, smoothing, mapping) and posts real macOS tablet events.
On quit it switches the tablet back, so the pen keeps working as a basic pointer without Lax Pen.

- [docs/PROTOCOL.md](docs/PROTOCOL.md): the measured USB protocol of the Deco 01 V2.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): modules, data flow, storage and testing.
- [docs/FEATURES.md](docs/FEATURES.md): features and roadmap.

## Privacy

Lax Pen runs entirely on your Mac.
It makes no network connections.
Your settings and notebooks are stored in `~/Library/Application Support/Lax Pen/`.

## Contributing

Bug reports, tablet captures and pull requests are welcome.
Please read [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE).

XP-Pen and Deco are trademarks of their owner.
Lax Pen is an independent project, not affiliated with or endorsed by XP-Pen.
