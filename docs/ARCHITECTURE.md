# Architecture

## Data flow

```
USB tablet (vendor mode)
   |  HID reports, 260 per second
TabletDevice        seizes the pen and vendor interfaces, sends mode commands
   |  DecoV2.parse
Driver
   |-- PenPipeline     tip hysteresis, pressure curve, 1-Euro smoothing, mapping, precision
   |      |
   |      +-- ink router: a stroke that starts on Draw Anywhere goes to the ink layer
   |      +-- TabletEventPoster: macOS tablet and mouse events, pan scrolling
   |
   +-- KeyController   ExpressKeyEngine (tap, hold, repeat, chords) + shortcuts and clicks
          |
          +-- app actions: Draw Anywhere, notebook, key map, switch screen
```

## Modules

| Module | Responsibility | Depends on |
|---|---|---|
| `NibDriver` | Protocol parsing, input pipeline, express keys, event output, settings model, Tablet Check logic | AppKit, IOKit |
| `NibInk` | Strokes, paints, shapes, text, undo, geometry, Core Graphics renderer, lens maths | Core Graphics, Core Text |
| `NibNotebook` | Notebook and page storage in SQLite, daily backups | NibInk, SQLite |
| `NibApp` | Menu bar, settings, onboarding, Tablet Check, Draw Anywhere, zoom lens, notebook window | all of the above |

`NibDriver`, `NibInk` and `NibNotebook` contain the logic and are unit tested.
`NibApp` is the user interface on top.

## Rendering

On screen, each stroke is one Core Animation layer (a shape layer, or a gradient masked by one), so long sessions stay smooth.
Page backgrounds, text, PDF export and thumbnails use `InkRenderer` (Core Graphics), so the screen and the PDF match.

The zoom lens streams the display with ScreenCaptureKit, leaves its own window out of the capture, and crops the region around the pen (`LensGeometry`).

## Storage

| What | Where |
|---|---|
| Settings | `~/Library/Application Support/Lax Pen/settings.json` (forward-compatible JSON) |
| Notebook | `~/Library/Application Support/Lax Pen/Notebook.sqlite` (WAL mode, `user_version` schema versioning) |
| Backups | `~/Library/Application Support/Lax Pen/Backups/`, one per day, last 7 kept |
| Draw Anywhere colours | User defaults |
| Saved screenshots | `~/Pictures/Lax Pen/` |

Each page stores its strokes as one JSON array, so a page loads and saves in one statement.

## Permissions

| Permission | Why |
|---|---|
| Accessibility | Post pointer, click and keyboard events |
| Screen Recording | Only for the zoom lens and saving screenshots |
| None | Reading the tablet: the pen and vendor HID interfaces need no permission |

## Testing

- Unit tests cover parsing, the pipeline, keys, ink, storage, the Tablet Check and lens maths.
  Many replay real recordings from `fixtures/`.
- `NIB_SNAPSHOTS` renders the main views off screen for visual checks.
- `NIB_REPLAY` drives the real app with scripted tablet reports for end-to-end checks.
