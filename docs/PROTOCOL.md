# XP-Pen Deco 01 V2 - USB protocol (measured)

Captured on 2026-11-27 on a MacBook Pro (M3 Max, macOS 26.5.1) with a 20-step guided session.
Raw logs: `fixtures/capture-2026-11-27-guided.log` (the 20-step session) and `fixtures/capture-2026-11-27-confirm.log` (tilt checks, a key chord and a handwriting sample).
The tests replay both.
Log line format: `<seconds> <tag> <hex bytes>`, where tag `VND` is the vendor interface.

## Device

| Field | Value |
|---|---|
| USB vendor / product | `0x28BD` / `0x0905` |
| Product string | `UGTABLET` / `10 inch PenTablet` |
| Interfaces | Mouse+keyboard (page 0x01), digitizer (page 0x0D, report 7), vendor (page 0xFF0A, report 2) |
| Access | Digitizer and vendor interfaces can be opened and seized without any macOS permission. The mouse+keyboard interface needs Input Monitoring. |

## Switching to vendor mode

Send output report 2 on the vendor interface:

```
02 b0 04 00 00 00 00 00 00 00
```

The tablet answers once with `02 b1 04 00 ...`.
After that, all pen and key data arrives on the vendor interface and the digitizer interface goes quiet.

## Returning to standard mode

Send `02 b0 00 00 00 00 00 00 00 00` on the vendor interface (confirmed 2026-11-27).
The tablet answers `02 b1 00 ...` and pen data moves back to the digitizer interface, where macOS drives it as a basic pointer.
Unplugging the tablet also returns it to standard mode.
Every `02 b0 <mode>` command is acknowledged with `02 b1 <mode>`.
Modes 02, 03 and 05 also produced standard digitizer reports. Mode 01 produced almost none, meaning unknown.

## Vendor pen report (12 bytes)

```
byte  0     report id, always 02
byte  1     status
bytes 2-3   X, little-endian, 0..50800
bytes 4-5   Y, little-endian, 0..31750
bytes 6-7   pressure, little-endian, 0..8191
byte  8     tilt X, signed, -60..+60 degrees (positive = top of pen leans right, confirmed)
byte  9     tilt Y, signed, -60..+60 degrees (positive = top of pen leans toward the user, confirmed)
bytes 10-11 always 00
```

Status byte:

| Value / bit | Meaning |
|---|---|
| `0xA0` base | Pen in range |
| bit `0x01` | Tip down (set from pressure 4 upward, so effectively "pressure > 0") |
| bit `0x02` | Lower side button |
| bit `0x04` | Upper side button |
| `0xC0` | Pen left range (sent once) |

Resolution is 5080 lines per inch over 10 x 6.25 in.

## Vendor express-key report (12 bytes)

```
02 f0 <mask> 00 00 00 00 00 00 00 00 00
```

`<mask>` is one bit per key, sent on every change, `00` when all keys are released.
Keys combine: holding key 1 then adding key 2 gives `01` then `03` (confirmed).

| Key (from top) | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Bit | `01` | `02` | `04` | `08` | `10` | `20` | `40` | `80` |

## Standard digitizer report (report 7, 10 bytes)

Same field order as vendor mode, with report id `07`, X and Y scaled to 0..32767 and the same status bits.
Only used before vendor mode is enabled.

## Measured behaviour that shapes the driver

| Measurement | Value | Consequence |
|---|---|---|
| Report rate | 260 per second (4.0 ms), no drops seen | Dispatch every report immediately |
| Lightest first contact | Pressure 4 to 31 (0.05% to 0.4%) | Tip threshold can sit near 0.3% |
| Light taps peak | 8% to 13.5% | Default to a soft pressure curve |
| Relaxed writing pressure | 12% to 25% | Same |
| Hard press | Reaches 8191 in about 170 ms | Full range is usable |
| Position jitter holding still | Under 12 units (0.06 mm) | Light position smoothing is enough |
| Pressure wobble holding still | About ±7% | Apply light pressure smoothing |
| Side buttons during hard strokes | Pressed by grip by accident | Option to ignore side buttons while the tip is pressed hard |
| Button held when pen leaves range | Button bit lost with the pen | Driver must release held buttons on `0xC0` |
| Hover | Full position, tilt and buttons, pressure 0 | Cursor movement and brush preview without touching |
| Shortest pen lift between handwriting strokes | 46 ms | Never merge strokes across a lift. Any lift debounce must stay well under 46 ms. |
| Handwriting pressure ("hello notes 123") | Median 44%, 10th-90th percentile 24% to 58% | Writing pressure varies by task, so the curve must work across 10% to 60% |
| Handwriting speed | Median 31 mm/s, 90th percentile 61 mm/s | Smoothing tuned for this speed band |
| Handwriting size | 68 x 19 mm for three words | Letters about 6 to 8 mm tall on the tablet |

## Tilt accuracy (confirmed limits)

| Pen held | Reading (combined X/Y) |
|---|---|
| Vertical by hand | About 10, 18% of samples exactly 0,0 |
| User's normal grip | About 19 (X +11, Y +16), steady |
| Nearly flat toward the user | 37 to 53, max seen in the session about 60 |

Tilt is monotonic and steady, so it is usable for relative effects.
It is not accurate in degrees, and small angles sometimes read exactly 0,0.
During one set of slow lines, 59% of samples read exactly 0,0, cause unknown.
Design rule: handwriting never depends on tilt. Tilt only drives optional effects with a user sensitivity control.
