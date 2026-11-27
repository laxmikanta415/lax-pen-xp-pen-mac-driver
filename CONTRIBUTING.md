# Contributing to Lax Pen

Thanks for helping.
This guide covers building, testing, the code layout, and how to add support for another tablet.

## Getting started

```sh
git clone <your fork>
cd <repo>
swift test
swift build
```

Open the folder in Xcode (File › Open, pick `Package.swift`) if you prefer an IDE.

To run the app while developing:

```sh
scripts/build-app.sh
open "build/Lax Pen.app"
```

Quit any other copy first. Only one copy can own the tablet.

## Layout

| Path | What it is |
|---|---|
| `Sources/NibDriver` | Tablet protocol, input pipeline, express keys, event output |
| `Sources/NibInk` | Ink model, geometry and Core Graphics renderer, shared by Draw Anywhere and the notebook |
| `Sources/NibNotebook` | SQLite storage for notebooks and pages |
| `Sources/NibApp` | The menu-bar app: windows, Draw Anywhere, notebook, settings |
| `Sources/nibd` | A command-line runner for driver testing |
| `Tests/NibDriverTests` | Unit tests, including replays of the recordings in `fixtures/` |
| `docs/` | User guide, protocol, architecture, features |

The modules keep the `Nib` prefix from the project's working name.
The app ships as Lax Pen.

## Testing

- `swift test` must pass. New behaviour needs a test.
- Prefer tests that replay real recordings from `fixtures/` over invented numbers.
- `NIB_SNAPSHOTS=<folder> .build/debug/NibApp` draws the main views into PNG files off screen and quits.
  Use it to check how a change looks without touching the screen or the tablet.
- `NIB_REPLAY=<script>` feeds tablet reports from a script through the driver, for end-to-end tests.
  See `scripts/testing/`.
  These move the real pointer and click, so run them only on a Mac nobody is using.

## Code style

- Match the surrounding code. Swift 5 language mode, macOS 13 as the minimum.
- Never swallow an error. Show it to the user or let it throw. If you ignore one on purpose, say why in a comment.
- Any SF Symbol used at runtime must exist in macOS 13.
- Keep user-facing text plain and short.

## Adding another tablet

Each model needs its USB IDs, report layout, coordinate range, pressure range and key layout, measured on real hardware.
[docs/PROTOCOL.md](docs/PROTOCOL.md) shows what was measured for the Deco 01 V2 and how.

1. Open an issue with the "Tablet support" template, including the tablet's name and USB IDs.
   Find the IDs in System Information › USB.
2. Capture reports for hover, a light tap, a firm press, both side buttons, each key and the four corners.
   Add the logs to `fixtures/`.
3. Generalise `DecoV2` into a table of models, and add tests that replay your captures.

Please only claim support for models that someone has tested on real hardware.

## Pull requests

- Keep each pull request to one change, with a description of what changed and why.
- Include the `swift test` output.
- For visible changes, include a screenshot.
