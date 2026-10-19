# C3 — Mode Catalog (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 hard-coded modes.

> **Revision 2026-09-21 — synced to the implemented firmware.** Adds the
> **audible bell output** (per-mode vibration *or* sound), the **trigger-count**
> cue model, the overdrive burst, and **quiet hours**. Removes the old
> firmware-timed "2s ON / 1s OFF" wording it previously carried.
>
> **Revision 2026-09-21 (b) — STOP has no timeout.** The 60:00 auto-return was
> removed: STOP stays selected until the user switches mode (only a reboot
> resets it to GNRL). Quiet hours now restore the mode you had selected instead
> of always resetting to GNRL.
>
> **Revision 2026-10 — quiet hours removed; ACTV ignores taps.** The
> 00:00–08:00 suppression window is gone (see "Charging"), and a Home tap no
> longer stops ACTV (it runs to its 30:00 window; only a mode change ends it).

## Rendering / strength ground rules

- **Haptic strength: full motor strength for ALL patterns.** The vibration must be clearly noticeable to the user. There is no reduced-strength or "stronger/weaker" distinction between modes or patterns — only the duration/timing pattern differs.
- Cues are scheduled against the watch's clock (time source = RTC / C7).
- **Trigger-count model (2026-08-11).** The firmware does not time an ON/OFF phase. It fires the DRV2605 effect and the chip owns the duration. One **trigger** = effect 16 (1000 ms Alert, self-terminating) followed by a fixed ~1 s gap (`HAPTIC_GAP_MS = 1000`). A cue is a **count** of triggers: GNRL 10, DHYN 3, ACTV unbounded.
- **Sustained feel — overdrive burst (2026-08-12).** Within each trigger's 1 s window the effect is re-fired every `HAPTIC_BURST_PERIOD_MS = 200 ms` — **5 boosted pulses per trigger**. Each re-fire re-applies the DRV2605 overdrive boost, chaining them into a near-sustained strong vibration. **Without overdrive this ERM spins but does not vibrate** (static friction); the driver is also auto-calibrated at boot (see `PROJECT_STATE.md`).
- **Drive configuration (2026-10).** The driver runs the motor **closed-loop**: the chip regulates to `RATED_VOLTAGE` (≈3.0 V) using the motor's back-EMF, capped by `OD_CLAMP` (≈3.26 V), with a ~60 ms overdrive kick at each waveform start. Closed-loop is what keeps the strength **constant** as the battery sags or the motor warms; if boot auto-calibration fails it falls back to open-loop (closed-loop needs the calibration data). All of this lives in the `HAPTIC_*` constants (`haptics.h`) and is re-applied after every sleep power-cycle (sleep switches the driver rail off, which clears its registers).
- **Post-cue linger.** After a bounded cue's last trigger the watch is kept awake `HAPTIC_END_LINGER_MS = 2000` so the final effect's tail finishes before auto-sleep.
- **Either/or output.** Every cue is delivered on the active mode's chosen channel — **vibration OR bell**, never both. See "Output channel" below.

## The modes

| | Mode 1 — GNRL | Mode 2 — DHYN | Mode 3 — ACTV | Mode 4 — STOP |
|---|---|---|---|---|
| **Full name** | General | Dhyaan | Active | Stop |
| **Selector name** | `GNRL` (4 chars) | `DHYN` (4 chars) | `ACTV` (4 chars) | `STOP` (4 chars) |
| **Icon** | `#` (UI Font Additional Symbol) | `*` (UI Font Additional Symbol) | `@` (UI Font Additional Symbol) | `X` (UI Font letter) |
| **Purpose** | Daily-life anchor — non-intrusive awareness cue while busy | Active meditation — bring focus back when it drifts | Haptics as the object of meditation | Pause all output for uninterrupted attention |
| **Haptic pattern** | 10 triggers, stoppable | 3 triggers, self-ending | Continuous triggers, self-limited | None (all output suppressed) |
| **Interval** | 5-min tick (every :00/:05/.../:55) | Every 1 minute | Continuous trigger loop (auto-returns to GNRL after 30 min) | N/A — **no timeout**; stays until you switch mode |
| **Output** | vibration or bell | vibration or bell | vibration or bell | none |

*ACTV added 2026-08-07 (user spec); order on the Watchful screen: GNRL, DHYN, ACTV, STOP.*

## GNRL — behavior

- **Purpose:** simple anchor during daily activities; shouldn't distract or intrude. Once aware, user touches the screen once and continues.
- **Every 5 minutes:** fire **10 triggers** of the haptic effect (effect 16, 1000ms Alert — the effect owns its own 1s duration; the firmware only triggers), spaced by a ~1s gap, **unless** the user touches the screen once → stops immediately.
- **Sound output:** **one bell ring** per 5-min cue (`Sound::start(CUE_GNRL_5MIN)` → 1 repeat). A Home tap stops it.
- **Snapping:** fires at **every 5-min mark — :00, :05, :10, :15, :20, :25, :30, :35, :40, :45, :50, :55** → **12 identical ticks per hour** (uniform; no 15-min emphasis).
- Timing is tied to the watch's clock (requires RTC / time source, C7).
- *(Updated 2026-08-11 by user spec: trigger-count based — 10 triggers per 5-min mark, effect owns its duration.)*

## DHYN — behavior

- **Purpose:** for active sitting meditation — user stays still; every-minute feedback pulls drifting focus back to the present.
- **Every 1 minute** (at each minute boundary): fire **3 triggers** of the haptic effect (effect 16, 1000ms Alert, with the sustained burst), spaced by a ~1s gap. Self-ending — no stop action needed.
- **Sound output:** **one bell play** per minute cue (`Sound::start(CUE_DHYN)` → 1 repeat).
- *(Updated by user spec: 3 triggers per minute.)*

## ACTV — behavior

- **Purpose:** use haptics as the object of meditation. In DHYN the user watches the breath and haptics pull focus back when it drifts; in ACTV the user watches the haptics coming and going instead of watching the breath.
- **Pattern:** continuous trigger loop — fire the haptic effect (effect 16, 1000ms Alert), wait ~1s, fire again — repeating from the moment ACTV is selected (not gated on a minute boundary).
- **Sound output:** the bell **loops continuously** while ACTV is selected (`Sound::start(CUE_ACTV)` → unbounded repeats).
- **Automatic time limit: exactly 30 minutes.** ACTV auto-returns to **GNRL** after **exactly 30:00 from the moment ACTV is activated** (strict countdown from activation). The active-mode timer starts when ACTV is selected.
- **Reboot behavior:** a reboot resets the active mode to GNRL (mode is never persisted — same as all modes).
- **Mode indicator:** while ACTV is active, the Home mode indicator shows the `@` glyph.
- **Interaction with haptics:** the continuous loop runs until the mode expires or is switched; switching modes or ACTV auto-returning to GNRL stops it immediately.
- **Touch does NOT stop ACTV.** Unlike the other modes, a Home tap does **not** end an ACTV cue — it runs to its 30:00 window and is only ended by that expiry or by a manual mode change (user spec 2026-10).
- *(Updated 2026-08-11 by user spec: trigger-count based, continuous.)*

## STOP — behavior

- **Purpose:** pause all output for a while, for times when uninterrupted attention is needed. No vibration and no bell fire while STOP is active.
- **Output:** none. STOP has nothing to output, so the Mode Selector never toggles it between vibration and sound.
- **No time limit.** STOP has **no countdown** — once selected it **stays stopped until the user switches mode** (user spec 2026-09-21; the earlier 60:00 auto-return was removed). Light sleep and screen use do not end it.
- **Reboot behavior:** a reboot **resets the active mode to GNRL** — STOP does not survive a reboot (the mode is not persisted). This is the only thing that ends a STOP session besides switching the mode.
- **Mode indicator:** while STOP is active, the Home mode indicator shows the `X` glyph.
- **Interaction with output:** while STOP is active, no cue fires on any output channel. Selecting another mode resumes normal cues immediately.

## Cues while asleep (timer wake loop — VERIFIED)

- **The watch can be asleep and still fire cues on schedule.** The interval engine sleeps in light sleep with an **ESP32 timer wake** (every 30s). On each wake, the CPU checks the RTC: if a cue is due, it fires it on the active mode's output channel (vibration or bell) with the display staying off; otherwise it re-sleeps. (Verified 2026-08-06: light sleep + 30s timer-wake loop works perfectly. RTC alarm-interrupt wake was tested and did NOT work reliably — wake cause 0.)
- **Flow:** watch asleep → timer wakes CPU → CPU checks RTC → if cue due, runs the mode's cue → CPU re-sleeps with the timer again.
- **GNRL:** CPU stays awake for the **full cue** — 10 triggers × (1 s effect + 1 s gap) ≈ **19 s**, plus the 2 s post-cue linger — because the CPU must drive the DRV2605 over I2C the whole time. A **touch can stop the cue** while the CPU is awake.
- **DHYN:** CPU wakes only for the **~6 s cue** (3 triggers), plus linger, then re-sleeps. Naturally more power-efficient (less awake time).
- **ACTV:** continuous trigger loop — the CPU stays awake driving the output for the whole 30-min session, so it cannot sleep. The **backlight is switched off** for the session (the display isn't needed); it re-lights for ~10 s after a touch and when the mode ends.
- **Touch during sleep with no cue happening:** just wakes the display (it does not stop anything — nothing is running). Touch only stops a cue while the CPU is awake and one is running.

## Output channel (vibration or bell)

- Each mode alerts on **one** channel, chosen per-mode in the Mode Selector: **vibration** (filled square indicator) **or** the audible **bell** (filled circle indicator). Never both at once.
- **Toggle:** tap the **already-selected** mode row to flip that mode's output. Selecting a **different** mode resets the output back to vibration. **STOP never toggles** (nothing to output).
- The choice is in-memory only — **not persisted**. Every boot starts in GNRL with vibration.
- Implementation: `ModeState::output()` picks the channel; `Watchful.ino` dispatches the cue to `Haptics` or `Sound` accordingly.
- **Volume (sound output only):** 0–100% in **10% steps** (eleven increments),
  adjusted by the **volume bar on the Mode Selector** while the mode alerts by
  sound (C2 §4). Default **50%**, **not persisted**. The MAX98357A has no gain
  register, so the PCM is scaled in software as it is streamed
  (`Sound::set_volume()`); scaling only attenuates, so it cannot clip.
  A change applies from the **next** play — and, for ACTV's continuous loop, the
  **next repetition** — never mid-strike: a bell already sounding finishes at
  the volume it started with.

## Charging

- **Modes work while charging.** Charging does **not** block cues (the PMU terminates charge at 100% and auto-recharges).
- **There are no quiet hours.** The old 00:00–08:00 suppression window was **removed (2026-10)** — modes now run at any time of day. To silence cues, select **STOP**.

## Mode switching / interruption rule

- **Switching modes immediately stops any in-progress cue** (vibration or bell).
- **Tapping Home stops a running cue** without changing the mode (the GNRL touch-stop, generalized to both output channels) — **except in ACTV**, which ignores taps and runs to its window.
- **Timed auto-return:** only **ACTV** auto-returns — to GNRL after its 30:00. **STOP has no timeout** and stays until the user switches mode. GNRL's next scheduled tick then applies from that point.
- **ACTV's countdown is elapsed-time based** (minute-of-day), so it stays correct across light-sleep/timer-wake gaps and across midnight.

## Product rationale (recorded intent)

- **GNRL** — user busy in daily life; 5-min cadence anchors awareness without intruding; the touch stop gives the user control once they've acknowledged the cue.
- **DHYN** — user sitting still in meditation; every-minute feedback is short and automatic, requiring no interaction.
- **ACTV** — haptics as the object of meditation: the user watches the vibration come and go (instead of the breath); a 30-min cap bounds the session and returns to GNRL.
- **STOP** — user needs uninterrupted attention (e.g., a meeting, deep work, rest). It is **indefinite by design**: the user re-enables cues themselves by picking another mode. Reboot still starts in GNRL, so a forgotten STOP can't outlive a power cycle.

## Design-system references

- `#`, `*`, `@`: UI Font "Additional Symbols" set (5×5, 20×20 px).
- `X`: UI Font letter (5×5, 20×20 px).
- Sound-output indicator (filled circle): `GLYPH_CIRCLE` in `src/ui/glyphs.h` — a code addition, not part of the locked design system.
