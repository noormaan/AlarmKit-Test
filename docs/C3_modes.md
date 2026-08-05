# C3 — Mode Catalog (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 hard-coded modes.

## Rendering / strength ground rules

- **Haptic strength: full motor strength for ALL patterns.** The vibration must be clearly noticeable to the user. There is no reduced-strength or "stronger/weaker" distinction between modes or patterns — only the duration/timing pattern differs.
- Vibration ON/OFF timing is in seconds, tied to the watch's clock (time source = RTC / C7).

## The modes

| | Mode 1 — GNRL | Mode 2 — DHYN |
|---|---|---|
| **Full name** | General | Dhyaan |
| **Selector name** | `GNRL` (4 chars) | `DHYN` (4 chars) |
| **Icon** | `#` (UI Font Additional Symbol) | `*` (UI Font Additional Symbol) |
| **Purpose** | Daily-life anchor — non-intrusive awareness cue while busy | Active meditation — bring focus back when it drifts |
| **Haptic pattern** | Long, stoppable | Short, self-ending |
| **Interval** | 5-min ticks + 15-min emphasis | Every 1 minute |

## GNRL — behavior

- **Purpose:** simple anchor during daily activities; shouldn't distract or intrude. Once aware, user taps power button once and continues.
- **Every 5 minutes:** vibrate **1 s ON / 1 s OFF**, repeating for **1 minute total** (30 on/off cycles), **unless** the user presses the power button once → stops immediately.
- **Every 15 minutes** (at **:00, :15, :30, :45**): vibrate **2 s ON / 2 s OFF**, repeating for **1 minute total** (15 cycles), unless stopped by power button.
- **The two patterns never overlap.** At the quarter-hour marks (:00/:15/:30/:45), the **2 s/2 s pattern fires instead of** the 1 s/1 s pattern — it is an *upgrade*, not an additional vibration.
- **Snapping:** the 5-min ticks fire only at **:05, :10, :20, :25, :35, :40, :50, :55**. Per hour: **8** normal 1 s/1 s ticks + **4** quarter-hour 2 s/2 s ticks.
- Timing is tied to the watch's clock (requires RTC / time source, C7).

## DHYN — behavior

- **Purpose:** for active sitting meditation — user stays still; every-minute feedback pulls drifting focus back to the present.
- **Every 1 minute** (at each minute boundary): vibrate **1 s ON / 1 s OFF, three times**, then **ends immediately on the 3rd vibration** (total **5 s**, no trailing pause). Self-ending — no power-button stop needed.

## Mode switching / interruption rule

- **Switching modes immediately stops any in-progress haptic pattern.** Changing the active mode cuts off the current pattern at once.

## Product rationale (recorded intent)

- **GNRL** — user busy in daily life; 5-min cadence anchors awareness without intruding; the power-button stop gives the user control once they've acknowledged the cue.
- **DHYN** — user sitting still in meditation; every-minute feedback is short and automatic, requiring no interaction.

## Design-system references

- `#` and `*`: UI Font "Additional Symbols" set (5×5, 20×20 px).
