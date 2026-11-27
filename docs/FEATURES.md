# Lax Pen - features and roadmap

Research basis (2026-11-27): screen-annotation apps (Presentify, ScreenBrush, Epic Pen, ZoomIt), teaching whiteboards (Zoom Whiteboard, Explain Everything, Collaboard) and tablet drivers (Wacom Center, XP-Pen PenTablet, Huion, OpenTabletDriver).
Sources are listed at the end.

## Done

### Driver
- Light touch: strokes start at 0.5% of full pressure (adjustable), with hysteresis so lines never flicker.
- Pressure curve presets (Very soft, Soft, Linear, Firm), custom curve, full-pressure point, live meters and a test area.
- Adaptive smoothing (1-Euro filter): calm when slow, no lag when fast. Optional pressure smoothing.
- Real tablet events: pressure and tilt reach native apps and Chrome. Hover moves the pointer. Double-tap double-clicks.
- Screen choice, proportion lock, left-handed mode, follows display changes.
- Side buttons: right and middle click on press, accidental grip presses ignored while drawing, released when the pen leaves.
- Recovers after sleep or a USB reset. Returns the tablet to standard mode on quit.

### Express keys
- 8 keys, any action: keyboard shortcut (layout-aware, optional repeat), held keys or modifiers, clicks, scroll up and down, pan, precision, switch screen, pause, key map, notebook, settings, every Draw Anywhere action.
- Default layout: undo, redo, pan, Draw Anywhere, scroll up, scroll down, switch screen, notebook.
- Per-app profiles that switch automatically (Krita and Photoshop built in), a separate layout while Draw Anywhere is on.
- Keys 1 + 2 together pause and resume. On-screen hints and a key-map card.

### Draw Anywhere
- Floating pen button that starts and stops it, remembers its place, shows the current ink.
- Pointer, pen, highlighter, shapes (line, arrow, rectangle, ellipse), laser, spotlight, eraser.
- 12 colours, recent colours, any colour, 6 gradient presets, custom gradients.
- Three widths, undo, redo, clear, white, dark and grid boards.
- Save screenshot with ink (also copied). Works over full-screen apps, and the mouse keeps working underneath.

### Notebook
- Notebooks and pages with thumbnails, pen, highlighter, shapes, text, eraser, undo.
- Blank, ruled, grid, dotted and dark pages, zoom, PDF export of a page or a whole notebook.
- Saved automatically to a local SQLite database, with daily backups (last 7 kept).

### Teaching tools added in 1.0
- Text boxes on screen and in the notebook, solid or gradient colour, three sizes.
- Zoom lens that follows the pen (1.5×, 2×, 3×), using ScreenCaptureKit.

### App
- Menu-bar app, settings window, first-run welcome, Tablet Check, launch at login, settings export and import, warns when XP-Pen's driver is also running.
- One universal app for Intel and Apple Silicon, macOS 13 or newer. 70 automated tests, including replays of real recordings.

## Next, in order of value

1. **Keep Draw Anywhere ink after quitting**, or send it to the notebook in one click.
2. **Search handwriting** in the notebook (Apple's on-device text recognition).
3. **Other XP-Pen models**: make the device layer a table of models. Each needs testing on real hardware.
4. **Notarized builds and automatic updates**, once there is an Apple Developer account.
5. **First GitHub release**: publish `LaxPen.dmg` on the Releases page.

## Sources

- Presentify: https://apps.apple.com/app/presentify-screen-annotation/id1507246666
- Screen annotation comparison: https://alternativeto.net/software/epic-pen/?platform=mac
- macOS zoom and annotation tools compared: https://dev.to/dave_lee_f99c54a1688d407b/ive-been-recording-coding-tutorials-for-10-years-heres-my-comparison-of-every-macos-screen-zoom-3opf
- OpenTabletDriver: https://www.github.com/OpenTabletDriver/OpenTabletDriver/releases
- Wacom vs XP-Pen: https://www.creativebloq.com/features/wacom-vs-xp-pen
- Zoom whiteboard features for teaching: https://teachingkb.mcgill.ca/tlk/interact-with-whiteboards
- Explain Everything with Wacom: https://community.wacom.com/en-us/eu/europe/explain-everything-meets-wacom-for-the-best-digital-whiteboard-experience
