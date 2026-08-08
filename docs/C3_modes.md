# C3 — Mode Catalog (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 hard-coded modes.

## Rendering / strength ground rules

- **Haptic strength: full motor strength for ALL patterns.** The vibration must be clearly noticeable to the user. There is no reduced-strength or "stronger/weaker" distinction between modes or patterns — only the duration/timing pattern differs.
- Vibration ON/OFF timing is in seconds, tied to the watch's clock (time source = RTC / C7).

## The modes

| | Mode 1 — GNRL | Mode 2 — DHYN | Mode 3 — ACTV | Mode 4 — STOP |
|---|---|---|---|---|
| **Full name** | General | Dhyaan | Active | Stop |
| **Selector name** | `GNRL` (4 chars) | `DHYN` (4 chars) | `ACTV` (4 chars) | `STOP` (4 chars) |
| **Icon** | `#` (UI Font Additional Symbol) | `*` (UI Font Additional Symbol) | `@` (UI Font Additional Symbol) | `X` (UI Font letter) |
| **Purpose** | Daily-life anchor — non-intrusive awareness cue while busy | Active meditation — bring focus back when it drifts | Haptics as the object of meditation | Pause all haptics for uninterrupted attention |
| **Haptic pattern** | Long, stoppable | Short, self-ending | Continuous, self-limited | None (all haptics suppressed) |
| **Interval** | 5-min ticks + 15-min emphasis | Every 1 minute | Continuous 2s/1s loop (auto-returns to GNRL after 30 min) | N/A (auto-returns to GNRL after 1 hour) |

*ACTV added 2026-08-07 (user spec); order on the Watchful screen: GNRL, DHYN, ACTV, STOP.*

## GNRL — behavior

- **Purpose:** simple anchor during daily activities; shouldn't distract or intrude. Once aware, user touches the screen once and continues.
- **Every 5 minutes:** vibrate **2 s ON / 1 s OFF**, repeating for **1 minute total** (20 on/off cycles), **unless** the user touches the screen once → stops immediately.
- **Every 15 minutes** (at **:00, :15, :30, :45**): vibrate **3 s ON / 1 s OFF**, repeating for **1 minute total** (15 cycles), unless stopped by a touch.
- **The two patterns never overlap.** At the quarter-hour marks (:00/:15/:30/:45), the **3 s/1 s pattern fires instead of** the 2 s/1 s pattern — it is an *upgrade*, not an additional vibration.
- **Snapping:** the 5-min ticks fire only at **:05, :10, :20, :25, :35, :40, :50, :55**. Per hour: **8** normal 2 s/1 s ticks + **4** quarter-hour 3 s/1 s ticks.
- Timing is tied to the watch's clock (requires RTC / time source, C7).
- *(Pattern timings updated 2026-08-07 by user spec; schedules unchanged.)*

## DHYN — behavior

- **Purpose:** for active sitting meditation — user stays still; every-minute feedback pulls drifting focus back to the present.
- **Every 1 minute** (at each minute boundary): vibrate **2 s ON / 1 s OFF, three times**, then **ends immediately on the 3rd vibration** (total **8 s**, no trailing pause). Self-ending — no power-button stop needed.
- *(Pattern timing updated 2026-08-07 by user spec; 3-pulse structure unchanged.)*

## ACTV — behavior

- **Purpose:** use haptics as the object of meditation. In DHYN the user watches the breath and haptics pull focus back when it drifts; in ACTV the user watches the haptics coming and going instead of watching the breath.
- **Pattern:** continuous loop of **2 s ON / 1 s OFF**, repeating from the moment ACTV is selected (not gated on a minute boundary).
- **Automatic time limit: exactly 30 minutes.** ACTV auto-returns to **GNRL** after **exactly 30:00 from the moment ACTV is activated** (strict countdown from activation). The active-mode timer starts when ACTV is selected.
- **Reboot behavior:** a reboot resets the active mode to GNRL (mode is never persisted — same as all modes).
- **Mode indicator:** while ACTV is active, the Home mode indicator shows the `@` glyph.
- **Interaction with haptics:** the 2s/1s loop runs continuously; switching modes or ACTV auto-returning to GNRL stops it immediately.
- *(Added 2026-08-07 by user spec.)*

## STOP — behavior

- **Purpose:** pause all haptics for a while, for times when uninterrupted attention is needed. No vibration fires while STOP is active.
- **Automatic time limit: exactly 60 minutes.** STOP auto-returns to **GNRL** after **exactly 60:00 from the moment STOP is activated** (strict countdown from activation, not aligned to an hour boundary). The active-mode timer starts when STOP is selected.
- **Reboot behavior:** a reboot **resets the active mode to GNRL immediately** — STOP does NOT survive a reboot (and its 1-hour countdown does not persist). This is the deliberate, simple persistence behavior for V1.
- **Mode indicator:** while STOP is active, the Home mode indicator shows the `X` glyph.
- **Interaction with haptics:** while STOP is active, no haptic pattern from any mode fires. Selecting GNRL or DHYN (or STOP auto-returning to GNRL) resumes normal haptics immediately.

## Haptics while asleep (timer wake loop — VERIFIED)

- **The watch can be asleep and still fire haptics on schedule.** The interval engine sleeps in light sleep with an **ESP32 timer wake** (e.g., every 30s). On each wake, the CPU checks the RTC: if a cue is due, it fires the pattern; otherwise it re-sleeps. (Verified 2026-08-06: light sleep + 30s timer-wake loop works perfectly. RTC alarm-interrupt wake was tested and did NOT work reliably — wake cause 0.)
- **Flow:** watch asleep → timer wakes CPU → CPU checks RTC → if cue due, runs the mode's haptic pattern → CPU re-sleeps with the timer again.
- **GNRL:** CPU stays awake for the **full pattern duration** (up to 1 minute of 2s/1s or 3s/1s) because the CPU must drive the DRV2605 over I2C the whole time — and a **touch can stop the pattern** while the CPU is awake.
- **DHYN:** CPU wakes only for the **~8s pattern** (3 pulses), then re-sleeps. Naturally more power-efficient (less awake time).
- **ACTV:** continuous 2s/1s loop — the CPU stays awake driving haptics for the whole 30-min session.
- **Touch during sleep with no vibration happening:** just wakes the display (does NOT stop a vibration — there is none). Touch only stops a vibration while the CPU is awake and a pattern is running.

## Mode switching / interruption rule

- **Switching modes immediately stops any in-progress haptic pattern.** Changing the active mode cuts off the current pattern at once.
- **Timed auto-return:** after its duration, ACTV (30:00) or STOP (1:00:00) returns to GNRL automatically (no user action needed). GNRL's next scheduled tick then applies from that point.

## Product rationale (recorded intent)

- **GNRL** — user busy in daily life; 5-min cadence anchors awareness without intruding; the touch stop gives the user control once they've acknowledged the cue.
- **DHYN** — user sitting still in meditation; every-minute feedback is short and automatic, requiring no interaction.
- **ACTV** — haptics as the object of meditation: the user watches the 2s/1s vibration come and go (instead of the breath); a 30-min cap bounds the session and returns to GNRL.
- **STOP** — user needs uninterrupted attention for a bounded period (e.g., a meeting, deep work, rest). A 1-hour cap ensures haptics aren't disabled indefinitely; reset-to-GNRL on reboot keeps persistence minimal.

## Design-system references

- `#`, `*`, `@`: UI Font "Additional Symbols" set (5×5, 20×20 px).
- `X`: UI Font letter (5×5, 20×20 px).
