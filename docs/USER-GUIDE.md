# Lax Pen - user guide

Lax Pen makes the XP-Pen Deco 01 V2 light and smooth to write with on a Mac, and lets you write on top of anything on screen.
It runs on macOS 13 (Ventura) or newer, on Intel and Apple Silicon Macs.

## Install (on any Mac)

1. Copy `LaxPen.dmg` to the Mac (AirDrop, USB stick or a shared folder).
2. Open it and drag **Lax Pen** onto **Applications**.
3. The first time only: in Applications, right-click **Lax Pen** and choose **Open**, then **Open** again.
   macOS asks because the app is not notarized by Apple.
   On macOS 15 or newer, if there is no Open button, go to System Settings › Privacy & Security and click **Open Anyway**.
4. A welcome window asks for **Accessibility** permission.
   Click **Allow Access…**, then turn on Lax Pen in System Settings › Privacy & Security › Accessibility.
   The welcome window ticks itself green when it is done.
5. Click **Run the Tablet Check**.
   It walks through hover, light touch, firm press, both side buttons, all 8 keys and a test line, one step at a time, and ticks each green by itself.
   Run it again any time from the menu bar: Lax Pen › Tablet Check…
6. Optional: Settings › General › **Open Lax Pen at login**.

If the old XP-Pen driver is installed, leave it switched off.
Two drivers would fight over the tablet.

## Writing in any app

Just write.
A light touch is enough, and pressure and tilt reach apps that use them (Notes, Preview, Chrome, Krita, Photoshop).
Safari ignores pen pressure. That is Safari's own limitation.

- Lower side button: right click.
- Upper side button: middle click.
- Double-tap: double-click.

## Draw Anywhere (write on top of anything)

Start it with the **round pen button** that floats on the screen, express key 4, ⌃⌥D, or the Lax Pen menu in the menu bar.
The toolbar opens beside the pen button.

| Toolbar | What it does |
|---|---|
| Arrow | Pointer: ink stays visible, the pen works the app underneath |
| Pen | Pressure-sensitive ink |
| Highlighter | See-through marker |
| Line, arrow, rectangle, circle | Shapes: tap one, then drag on screen |
| Aa | Text: tap where the text goes, type, then press Esc or tap elsewhere. The width dots set the size |
| Wand | Laser pointer, fades away by itself |
| Torch | Spotlight: dims the screen except a circle around the pen, the pen keeps working the app |
| Magnifier | Zoom lens: magnifies around the pen. The width dots set 1.5×, 2× or 3×. Needs Screen Recording permission |
| Eraser | Removes whole strokes |
| Colour dots | Ink colour |
| Rainbow + | 12 colours, your recent colours, 6 gradients, any colour from the colour wheel, and your own two-colour gradient |
| Three dots | Thin, medium, thick |
| Arrows, bin | Undo, redo, clear |
| Dashed rectangle | Board: each tap moves to the next page style (blank, dark, grid, ruled, dotted, none) |
| Down arrow | Saves a screenshot with your ink to Pictures › Lax Pen and copies it |
| ✕ | Close. While the round pen button is showing, it is the close button (it shows ✕), so the toolbar has none |

Drag the round pen button anywhere.
It stays where you put it.
The mouse and trackpad keep working on the apps underneath while you draw.

## Notebook

Open it with express key 8, ⌃⌥N, or Notebook in the Lax Pen menu.

- Notebooks and their pages are in the sidebar, with a small picture of each page.
- Write with pen, highlighter, shapes and text, and erase with the eraser.
- Page styles: blank, ruled, grid, dotted or dark (the Page menu).
- Undo and redo work with express keys 1 and 2, and scrolling with 5 and 6.
  Zoom with ⌘+ and ⌘− on the keyboard, or pinch on a trackpad.
- Everything saves by itself to `~/Library/Application Support/Lax Pen/Notebook.sqlite`.
  A backup is made once a day into the Backups folder next to it, keeping the last 7.
- The share button exports the page or the whole notebook as a PDF.
- Right-click a notebook to rename or delete it.

## Express keys

Keys are counted from the top.
To see the current layout on screen, choose Show Key Map in the Lax Pen menu.

| Key | Normally | While Draw Anywhere is on |
|---|---|---|
| 1 | Undo (hold to repeat) | Undo ink |
| 2 | Redo (hold to repeat) | Redo ink |
| 3 | Hold, then drag the pen to scroll | Next tool (pen, highlighter, shapes, laser, spotlight, eraser, pointer) |
| 4 | Draw Anywhere on | Draw Anywhere off |
| 5 | Scroll up (hold to keep scrolling) | Next colour |
| 6 | Scroll down (hold to keep scrolling) | Hold to erase |
| 7 | Switch screen | Clear ink |
| 8 | Notebook | Board |

Keys 1 and 2 together pause the pen, and pressing them together again resumes it.
In Krita and Photoshop the keys switch to a drawing layout: brush, eraser, Space to pan, and [ ] for brush size.
Change any key in Settings › Express Keys, including your own layouts for other apps.

## Tuning the feel

Settings › Pen:
- **Tip sensitivity**: how light a touch starts a stroke.
- **Feel**: Soft makes a light touch give a fuller line.
- **Full pressure at**: how hard you press for the thickest line.
- **Try it**: a test area with live pressure meters.

Settings › Smoothing removes wobble without adding lag.

To copy your settings to another Mac, use Settings › General › Export Settings, then Import Settings on the other Mac.

## Troubleshooting

- **Pen does nothing:** check the menu bar icon. A slashed pen means the tablet is unplugged or the pen is paused.
- **Pen still heavy:** make sure Lax Pen is running (pen icon in the menu bar) and the old XP-Pen driver is off.
- **After quitting Lax Pen:** the tablet goes back to basic macOS mode by itself. No replug is needed.
- **Save does nothing:** allow Lax Pen in System Settings › Privacy & Security › Screen Recording.
