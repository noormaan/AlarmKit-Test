# C3 — Mode Catalog (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 hard-coded modes.

> **Revision 2026-10 — catalog reworked.** GNRL was **removed**; the catalog is
> now **DHYN, ACTV, SLEP, STOP**. ACTV's limit is **60:00** (was 30:00) and it
> returns to **DHYN**. DHYN and ACTV gained **period steps (1–10)**; SLEP is new;
> quiet hours were removed; the bell is now the **first 3 s** of the asset.
> Earlier revisions (bell output, trigger-count model, STOP without timeout,
> quiet-hours removal, ACTV ignoring taps) remain in force as described below.

## Rendering / strength ground rules

- **Haptic strength: full motor strength for ALL patterns.** The vibration must be clearly noticeable. There is no reduced-strength distinction between modes — only the duration/timing pattern differs.
- Cues are scheduled against the watch's clock (time source = RTC / C7).
- **Trigger-count model (2026-08-11).** The firmware does not time an ON/OFF phase. It fires the DRV2605 effect and the chip owns the duration. One **trigger** = effect 16 (1000 ms Alert, self-terminating) followed by a gap. A cue is a **count** of triggers: **DHYN 1**, **ACTV unbounded**.
- **The period step drives the cadence.** DHYN fires a single trigger and the step sets the *minutes between cues*. For ACTV the step sets the gap **between pulses**, in seconds.
- **Sustained feel — overdrive burst (2026-08-12).** Within each trigger's 1 s window the effect is re-fired every `HAPTIC_BURST_PERIOD_MS = 200 ms` — 5 boosted pulses per trigger. Each re-fire re-applies the DRV2605 overdrive boost. **Without overdrive this ERM spins but does not vibrate** (static friction).
- **Drive configuration (2026-10).** Closed-loop: the chip regulates to `RATED_VOLTAGE` (≈3.0 V) using the motor's back-EMF, capped by `OD_CLAMP` (≈3.26 V), with a ~60 ms overdrive kick. This keeps strength constant as the battery sags or the motor warms. If boot auto-calibration fails it falls back to open-loop. All of it lives in the `HAPTIC_*` constants and is re-applied after every sleep power-cycle (see `PROJECT_STATE.md`).
- **Post-cue linger.** After a bounded cue's last trigger the watch stays awake `HAPTIC_END_LINGER_MS = 2000` so the tail finishes before auto-sleep.
- **Either/or output.** Every cue is delivered on the mode's chosen channel — **vibration OR bell**, never both.

## The modes

| | DHYN | ACTV | SLEP | STOP |
|---|---|---|---|---|
| **Full name** | Dhyaan | Active | Sleep | Stop |
| **Selector name** | `DHYN` | `ACTV` | `SLEP` | `STOP` |
| **Icon** | SVG artwork (`GLYPH_DHYN`) | `@` | star (`GLYPH_STAR`) | `X` |
| **Purpose** | Sitting meditation — bring focus back when it drifts | Haptics as the object of meditation | Wind down: keep the current mode while falling asleep, go silent during sleep, resume on waking | Pause all output |
| **Pattern** | 1 trigger per cue | Continuous 1 s pulses | inherits the previous mode, then silence | none |
| **Period** | cue every **N minutes** (step 1–10, default **1**) | pulse every 1 s + **N-second gap** (step 1–10, default **10**) | 1 h inherit → 8 h silent → resume | no timeout |
| **Auto-return** | — | **DHYN** after **60:00** | restores the previous mode after 9 h | — |
| **Output** | vibration or bell | vibration or bell | inherits the previous mode's | none |

Order on the selector: **DHYN, ACTV, SLEP, STOP** (STOP last).

## DHYN — behavior

- **Purpose:** active sitting meditation — the every-cue feedback pulls drifting focus back.
- **Every N minutes** (the period step; N = 1–10, default 1): fire **1 trigger** of the effect (a single ~1 s buzz with its 5-pulse overdrive burst), self-ending. Cues fire on minute marks divisible by N (step 1 → every minute).
- **Sound output:** **one bell** per cue — the first **3 s** of the bell asset, with a 20 ms fade-out.
- **Period bar:** the Mode Selector's bottom bar shows the step (1–10, filled N × 10%). Tapping left/right steps it; a change applies at the next period.
- The step and output are in-memory only — a reboot returns to 1 min / vibration.

## ACTV — behavior

- **Purpose:** use haptics as the object of meditation — the user watches the pulses come and go instead of the breath.
- **Pattern:** continuous from the moment ACTV is selected (not gated on a minute boundary): 1 s effect (with its 5-pulse burst), then a gap of **N seconds** (the period step), repeat.
- **Sound output:** the bell (**3 s**) then N seconds of silence, repeating (`Sound::set_loop_gap_ms()`); the step counts from the end of the bell, never cutting it.
- **Period bar:** 1–10 (default **10**), filled N × 10%. A change applies after the trigger/ring currently running.
- **Automatic time limit: exactly 60 minutes.** ACTV returns to **DHYN** at 60:00 from activation. The countdown is elapsed-time based (survives light sleep and midnight).
- **Touch does NOT stop ACTV.** A Home tap is ignored — it runs to its window and is only ended by that expiry or a manual mode change.
- **Screen:** the backlight is switched **off** for the session (the CPU must stay awake to drive the output); it re-lights for ~10 s after a touch and when the mode ends.
- **Mode indicator:** `@`. **Reboot:** returns to DHYN (mode is not persisted).

## SLEP — behavior

- **Purpose:** wind down. Selecting SLEP from mode **X** keeps X running while you fall asleep, silences the watch during sleep, and resumes X when you wake.
- **Inherits X's state:** the output channel (vibration/sound) **and** the period step are kept — no reset on entry. The bar is a **full-gray, functionless** bar.
- **Timeline (elapsed-time; survives light sleep):**
  1. **First 1 h** — X continues unchanged; the **Home indicator shows X's icon**. For X = ACTV this is a fresh 60-minute hour.
  2. **Next 8 h** — **no cues**; the Home indicator shows the SLEP **star**.
  3. **After 9 h total** — the mode **reverts to X**, with its output and step restored.
- **Re-tapping SLEP** while it is running does nothing (it must not disturb the inherited cue).
- Selecting any other mode ends SLEP immediately.
- **Reboot:** returns to DHYN (mode is not persisted).

## STOP — behavior

- **Purpose:** pause all output for uninterrupted attention.
- **Output:** none (no vibration, no bell). The bar is **full gray and functionless**.
- **No time limit.** STOP stays selected until the user switches mode (the old 60:00 auto-return was removed).
- **Mode indicator:** `X`. **Reboot:** returns to DHYN.

## Cues while asleep (timer wake loop — VERIFIED)

- The watch sleeps in light sleep with an **ESP32 timer wake** (every 30 s). On each wake it checks the RTC and fires a due cue on the active channel with the display off, then re-sleeps. (RTC-alarm wake does **not** work — wake cause 0.)
- **DHYN:** CPU wakes for the ~3 s cue (1 trigger) plus linger, then re-sleeps.
- **ACTV:** cannot sleep — the CPU must drive the output for the whole 60-min session (hence the screen-off saving above).
- **SLEP's silent 8 h:** behaves like STOP — the watch sleeps normally and only the timer wake runs, so the 9 h timeline still advances.
- Touch during sleep with no cue running just wakes the display.

## Output channel (vibration or bell)

- Each alerting mode uses **one** channel: **vibration** (filled square) **or** the **bell** (filled circle). Never both.
- **Toggle:** tap the already-selected **DHYN** or **ACTV** row. Selecting a different mode resets the output to vibration, **except entering SLEP**, which inherits it. **SLEP and STOP never toggle.**
- In-memory only — **not persisted**. Boot is **DHYN / vibration**.
- **Bell:** the first **3 s** of the 6.21 s asset (16-bit mono 48 kHz), with a 20 ms fade-out so the cut does not click. DHYN plays it once per cue; ACTV loops it with the step's silence between rings.
- **Volume (sound output only):** 0–100% in 10% steps, adjusted by the volume bar (C2 §4). Default **50%**, not persisted. Scaled in software (`Sound::set_volume()`), attenuate-only. A change applies from the **next** play (and ACTV's next repetition), never mid-ring.

## Charging

- **Modes work while charging** — charging does not block cues.
- **There are no quiet hours.** The old 00:00–08:00 window was removed (2026-10); use STOP or SLEP to silence cues.

## Mode switching / interruption rule

- **Switching modes immediately stops any in-progress cue.**
- **Tapping Home stops a running cue** without changing the mode — **except in ACTV** (and during SLEP's inherited ACTV hour), which ignore taps.
- **ACTV auto-returns to DHYN** after 60:00. **STOP and SLEP have no user-facing timeout**, though SLEP's own 9 h timeline ends it and restores the inherited mode.
- Elapsed-time calculations use minute-of-day, so they stay correct across light sleep and midnight.

## Product rationale (recorded intent)

- **DHYN** — sitting meditation; short automatic feedback, no interaction required. The period step lets the user stretch the cadence (1–10 min).
- **ACTV** — haptics as the meditation object; a 60-min cap bounds the session and returns to DHYN.
- **SLEP** — keep the practice going while falling asleep, go silent through the night, and resume automatically in the morning without touching the watch.
- **STOP** — indefinite muting; the user re-enables cues by picking another mode. Reboots always return to DHYN, so a forgotten STOP cannot outlive a power cycle.

## Design-system references

- `@`: UI Font "Additional Symbols" (5×5, 20×20 px).
- `X`: UI Font letter (5×5, 20×20 px).
- **DHYN icon:** `GLYPH_DHYN`, derived from `DHYN.svg` (5×5 grid; white cells lit).
- **SLEP icon:** `GLYPH_STAR` — the previous DHYN artwork.
- Sound-output indicator (filled circle): `GLYPH_CIRCLE` — a code addition, not part of the locked design system.
