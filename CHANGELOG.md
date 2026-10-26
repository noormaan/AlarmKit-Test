# Watchful — Changelog

Watchful is a mindfulness haptic-companion firmware for the **LILYGO T-Watch S3**
(ESP32-S3). It shows a Home screen (clock/date/day/battery) and a Mode Selector,
and fires per-mode haptic (or audible bell) cues on a schedule.

This file records what changed, newest first. Specs live in `docs/`; the current
project state and hard-won hardware lessons are in `PROJECT_STATE.md`.

Format: `## <date> — <title>` with the commit hash where applicable. Dates are
the commit dates (`git log --date=short`).

---

## 2026-10-19 — DHYN: one trigger per cue (was three)

- `src/app/haptics.cpp`: `DHYN_TRIGGERS` 3 → **1**. Each DHYN cue is now a single
  ~1 s effect (with its 5-pulse overdrive burst) instead of three in a row; the
  cue cadence (every N minutes) is unchanged. The sound output was already a
  single 3 s bell, so both outputs now match.
- Compiled clean: 44% flash / 44% DRAM.

---

## 2026-10-19 — Bell trimmed to its first 3 seconds

- `src/app/sound.cpp`: playback stops at **3.0 s** (144,000 samples) instead of
  the full 6.21 s, with a **20 ms linear fade-out** so the cut doesn't click.
- Applies to every sound cue (DHYN and ACTV). The full PCM stays in flash, so
  this is reversible by changing one constant.
- Side effect: ACTV's sound cycle is now 3.0 s + step seconds.

---

## 2026-10-19 — ACTV sound honours the period step

- The step was stored and survived output toggles, but **ACTV's sound output
  ignored it** — the bell looped back-to-back continuously.
- `sound.set_loop_gap_ms()`: the step is the **silence after the bell** (the bell
  is 3 s, not 1 s), matching the vibration path where the gap counts after the
  1 s trigger. A change applies from the next ring, never mid-ring; the DMA stays
  fed with silence during the gap.
- `Watchful.ino`: sets the gap when ACTV starts on sound, and the ACTV period-bar
  handler updates **both** the haptics gap and the sound gap.
- DHYN already honoured the step (cue every N minutes on either output).

---

## 2026-10-19 — SLEP icon; mode icons are glyph pointers

- SLEP now uses the **previous DHYN star**; DHYN keeps the new `DHYN.svg`
  artwork (`GLYPH_DHYN`).
- `ModeInfo.icon`, `HomeData.mode_glyph` and `HomeState.last_mode` are now
  `const Glyph *` rather than chars, so a glyph can be used by a mode without
  overloading an ASCII char (`%` remains the battery percent glyph).

---

## 2026-10-19 — Modes rework: GNRL removed, SLEP added, period bars

- **Catalog is now DHYN, ACTV, SLEP, STOP** (GNRL removed). Boot is **DHYN**.
- **SLEP** (3rd row, above STOP): inherits the current mode's output and period
  step, keeps it running for **1 h**, silences the watch for **8 h**, then
  restores it. Home shows the inherited icon during hour 1 and the SLEP star
  while silent; its selector bar is **full gray**. Re-tapping SLEP is a no-op.
  Elapsed-time based, so it survives light sleep.
- **DHYN period bar:** cue every **N minutes** (step 1–10, default **1**).
- **ACTV:** period bar = **N-second gap** between 1 s pulses (1–10, default
  **10**); timer **30:00 → 60:00**; returns to **DHYN**; still ignores the Home
  tap-stop; screen off for the session.
- Selector bottom bar is mode-dependent: volume (sound), period (DHYN/ACTV
  vibration), or full gray (SLEP/STOP), with the taller touch target.
- Review fixes: re-tapping SLEP no longer kills the inherited cue; ACTV's expiry
  no longer ends a SLEP session early; entering SLEP from ACTV now actually
  restarts the ACTV cue for the inherited hour.

---

## 2026-10-19 — Remove quiet hours; ACTV ignores the touch-stop

- **Quiet hours removed.** The 00:00–08:00 suppression window (and its
  edge-triggered forced-STOP / restore logic, `QUIET_HOURS_END`, and the
  `userMode` / `quietPrevMode` bookkeeping that existed only to serve it) is
  gone. Modes now run at any time of day; STOP is how you silence cues.
- **ACTV does not stop on touch, ever.** A Home tap still stops a running cue in
  the other modes, but ACTV now ignores it — the cue runs to its 30:00 window and
  is only ended by that expiry or a mode change.
- `Watchful.ino` only (no changes to `interval`/`haptics`/`sound` logic).
- Docs synced: `C3` (quiet-hours section replaced by "Charging", ACTV tap note),
  `PROJECT_STATE`, `REVIEW_PROMPT`, `validation_results`, `sound.h` comment,
  this changelog.
- Compiles clean: 44% flash / 44% DRAM. **Compiled; not yet flashed.**

---

## 2026-10-19 — Sound volume changes apply on the next round

- `src/app/sound.{h,cpp}`: `set_volume()` is now **pending** — it does not touch
  the audio already streaming. The value is picked up at the start of the next
  play, and, for ACTV's continuous loop, at the next repetition. A bell already
  sounding finishes at the volume it started with, instead of stepping mid-decay.
- Implemented with `pendingVolume_` applied in `start()` and at the repetition
  boundary in `update()`.
- Docs synced: `C3`, `PROJECT_STATE`, this changelog.
- Compiles clean: 44% flash / 44% DRAM. **Compiled; not yet flashed.**

---

## 2026-10-19 — ACTV: switch the backlight off for the session

ACTV keeps the CPU awake for the whole session (it must drive the DRV2605 over
I2C), so it can never light-sleep — and until now that meant the **screen stayed
lit for the full 30 minutes** even though ACTV doesn't need it.

- `src/app/sleep.{h,cpp}`: new `update_screen_off(active)`. While a continuous
  screen-unneeded mode (ACTV) runs, the **backlight rail is switched off**; it
  is re-lit for `SCREEN_OFF_GRACE_MS` (10 s, same as the idle delay) after each
  real touch — so the user can still navigate to the selector — and when the
  mode ends (expiry, mode switch, quiet hours).
- Tracks `lastRealTouchMs_` separately, because a running cue refreshes the
  normal idle timer every loop and would otherwise keep the screen lit forever.
- Only undoes darkening it did itself (`contScreenOff_`), so a genuine
  timer-wake sleep still keeps the screen dark.
- `Watchful.ino`: calls it each loop with `modeState.active() == MODE_ACTV`
  (applies to ACTV on either output).
- Rationale: with ACTV unable to sleep, the backlight is the only power saving
  left for the session — the motor keeps the CPU awake regardless.
- Docs synced: `C3`, `C8`, `PROJECT_STATE`, this changelog.
- Compiles clean: 44% flash / 44% DRAM. **Compiled; not yet flashed.**

---

## 2026-10-19 — Haptics drive rework (closed-loop, explicit voltage, sleep fix)

Targets the weak / inconsistent vibration ("dies down over time, sometimes
strong, sometimes not, better after charging").

- **`src/app/haptics.{h,cpp}`** — the DRV2605 drive is configured explicitly
  instead of inheriting chip defaults:
  - **Closed-loop** (`HAPTIC_ERM_OPEN_LOOP 0`): the chip regulates to
    RATED_VOLTAGE using the motor's back-EMF, so strength stays constant as the
    battery sags or the motor warms. The code (and LilyGoLib's `useERM()`)
    previously **forced open-loop** and the docs wrongly claimed closed-loop —
    that is what let the buzz follow the supply.
  - **`RATED_VOLTAGE 0x8D`** (≈3.0 V) and **`OD_CLAMP 0x99`** (≈3.26 V) are now
    set; they had been left at factory defaults and never configured.
  - **`OVERDRIVE` 8 → 12** (~60 ms kick), kept deliberately conservative because
    ACTV re-fires every 200 ms (heat).
  - **`CONTROL3` written from an explicit baseline** (0x00 = ERM drive, supply
    compensation on) instead of read-modify-write: a failed I2C read could
    otherwise have written 0xDF (LRA drive mode on an ERM, supply compensation
    off).
  - New **`apply_config()`** is the single source of truth for the drive
    registers. `calibrate()` now sets the drive inputs *before* auto-cal, and
    **`apply_calibration()` always restores the config** — it used to return
    early when boot calibration had failed, silently dropping the overdrive kick
    after the first sleep (the motor then "spins but does not vibrate").
  - **Open-loop fallback:** closed-loop regulates from the auto-calibration
    data, so if boot calibration fails the code forces open-loop rather than
    regulating blind.
- Recorded: `POWER_HAPTIC_DRIVER` (BLDO2) is only the DRV2605 *enable* pin, so
  the PMU cannot "prioritize" the motor — the registers above are the only lever.
- Docs synced: `C3`, `PROJECT_STATE` (flash-check correction in §3, constants in
  §6, lessons in §8), this changelog.
- Compiles clean: 44% flash / 44% DRAM. **Flashed and hash-verified**
  (2026-10-19); not yet judged by feel.

---

## 2026-09-28 — Widen the volume bar's touch target

- `VOL_TAP_PAD_BOXES = 2` (`src/ui/screens.{h,cpp}`): the **drawn** volume bar is
  only 2 boxes tall (y 212–219, 8 px) — far too thin for a fingertip. The **touch
  target** now extends 2 boxes above and below it: content rows **46–51**
  (y 204–227, 24 px), applied to both the left (−10%) and right (+10%) zones.
- Drawing is unchanged; the horizontal zones (20 boxes each, inert middle 10)
  are unchanged.
- Docs synced: `C2` §4, `PROJECT_STATE` (§5 + constants).
- Flashed and hash-verified 2026-09-28 (compiles clean, 44% flash / 44% DRAM).
- Note: a first flash attempt shipped a **stale binary** because the build was
  compiled without `--export-binaries` — recorded in `PROJECT_STATE` §3.

---

## 2026-09-21 — Audio volume bar on the Mode Selector

A volume control for the bell (sound) output.

- **`src/app/modes.*`** — `ModeState` gains a volume: 0–100 in 10% steps
  (`VOLUME_STEP` / `VOLUME_DEFAULT` = 50). In-memory only, so it resets to 50% on
  every boot, like the mode and the output channel.
- **`src/ui/screens.*`** — `draw_mode_selector()` draws a volume bar in the
  bottom two content rows (48–49, the same rows the Home battery bar occupies)
  whenever the active mode alerts by sound. Same design as the battery bar:
  white = set volume, gray = remainder. `volume_step_for_tap()` maps the
  **left 20 boxes** to −10% and the **right 20 boxes** to +10%; the middle 10
  boxes are inert.
- **`src/app/sound.*`** — `Sound::set_volume()` scales the PCM in software as it
  streams (the MAX98357A has no gain register). Scaling only attenuates (≤100%),
  so it cannot clip.
- **`Watchful.ino`** — shows the bar only in audio mode and handles the ±10% taps
  (a bar tap is consumed and never treated as a mode-row tap).
- Rationale: give the bell a usable level without touching the amp's fixed gain.
- Docs synced: `C2` §4, `C3`, `D`, `validation_results`, `REVIEW_PROMPT`,
  `PROJECT_STATE`.
- Also recorded there: **Bluetooth earbud audio is not possible on this
  hardware** — the ESP32-S3 is BLE-only (no Classic Bluetooth/A2DP, no LE Audio),
  so the sound output stays the onboard speaker.
- Compiles clean: 44% flash / 44% DRAM; **not yet flashed**.

---

## 2026-09-21 — STOP has no timeout (stays until you switch mode)

- `src/app/interval.{h,cpp}`: **removed STOP's 60:00 auto-return.** Selecting
  STOP no longer starts a countdown, and the `STOP_DURATION_S` constant is gone
  (ACTV's 30:00 countdown is unchanged). The minute-boundary cue path now
  explicitly requires `MODE_GNRL`, so STOP can never fire a stray cue.
- `Watchful.ino`: tracks the user's chosen mode (`userMode`). Quiet hours
  (00:00–08:00) still force STOP, but when they end the **selected mode is
  restored** instead of always resetting to GNRL — so a deliberate STOP stays
  stopped. ACTV expiry still returns to GNRL. A reboot still starts in GNRL
  (the mode is not persisted).
- Docs updated: `C3` (STOP "no time limit", quiet-hours restore), `C1`-adjacent
  notes, `validation_results`, `REVIEW_PROMPT`, `PROJECT_STATE`.
- User spec (2026-09-21): "when I put it to stop, it stays stopped until I switch
  the mode again."
- Compiles clean: 44% flash / 44% DRAM; **not yet flashed**.

---

## 2026-09-21 — Project handoff docs: CHANGELOG + PROJECT_STATE

- Adds `CHANGELOG.md` (this file) and `PROJECT_STATE.md`. They are the
  history/current-state pair that `CHANGELOG.md`, `docs/`, and
  `REVIEW_PROMPT.md` all point at. `PROJECT_STATE.md` is the "read this first"
  session handoff (on-disk state, behavior, constants, gotchas, open items).
- No behavior change.

---

## 2026-09-21 — Specs synced to the implemented firmware — `61e704f`

The `docs/` specs predated ACTV, the bell output, the trigger-count haptics
rework, and the 10%-brightness lock. Brought them back in line with the code
(which is the source of truth): `C1`, `C2` (4 modes + sound indicator), `C3`
(bell output, per-mode either/or output, trigger-count + overdrive burst, quiet
hours), `C7`, `C8` (10% wake, wake-on-Home, DRV2605 rail), `D` (glyph structs),
`validation_results.md`, and a rewrite of the stale `REVIEW_PROMPT.md`.
- No behavior change.

---

## 2026-09-21 — GNRL bell reduced to one ring per 5-min cue — `a143a94`

- `src/app/sound.cpp`, `src/app/sound.h`: **GNRL now rings once** per 5-minute
  cue (was 3). DHYN (1 play/min), ACTV (continuous), STOP (none) unchanged.
- Rationale: the user wants one gentle bell every five minutes, not a triple
  ring. Vibration and sound remain **separate selectable outputs** (filled
  square = haptics, filled circle = sound) — this change only affects the GNRL
  pattern on the sound output.
- Status: compiled clean (44% flash / 44% DRAM); **committed but not yet
  flashed** — the watch still runs the 3-ring build (`fd4883b`).

---

## 2026-09-15 — Sound alerts (MAX98357A) with per-mode output toggle — `fd4883b`

The vibration alert is joined by an audible bell, selectable per mode.

- **`src/app/sound.{h,cpp}`** — non-blocking I2S bell player for the MAX98357A
  amp via `instance.player`. Streams `Bell.wav` (16-bit mono 48 kHz PCM,
  embedded as `src/app/bell_pcm.h`) from the main loop. The speaker rail
  (`POWER_SPEAK`) is powered only while playing and held until the DMA ring
  drains, so the bell's decay isn't clipped. Patterns at this commit: GNRL
  3 bells per 5-min cue, DHYN 1 play/min, ACTV continuous, STOP none.
  (GNRL later reduced to 1 ring — see the 2026-09-21 entry.)
- **Per-mode output toggle** — tapping the already-selected mode row in the
  Mode Selector flips that mode between *vibration* (filled square) and *sound*
  (filled circle). Selecting a different mode resets it to vibration; STOP has
  nothing to output so it never toggles (`ModeState::toggle_output()`).
- **Cue dispatch** on the mode's active output channel (`modeState.output()`).
- **DHYN back to 3 triggers per minute** (reverted the 1-trigger change below).
- **Sleep:** track `woke()` and re-apply the stored DRV2605 calibration only
  after a real sleep power-cycle (not every loop, which would abort a drive).
- **Pre-sleep frame flush** now also waits for sound playback, matching the
  Home-switch and `update()` guards.
- **Edit mode:** dropped the weekday region (`EDIT_DAY`) — only time and date
  are editable. Docs updated (`C3`, `C7`).
- Assets: `Bell.wav` (895 KB) added at repo root.

---

## 2026-08-13 — DHYN: 1 trigger per minute (was 3) — `09e163d`

- `src/app/haptics.cpp`: `DHYN_TRIGGERS` 3 → **1** (one sustained ~1s burst with
  its 5× overdrive pulses at each minute boundary, then quiet).
- GNRL (10 per 5-min) and ACTV (continuous) unchanged.
- **Reverted on 2026-09-15** (`fd4883b`) back to 3 triggers per minute.

---

## 2026-08-12 — Sustained haptics via chained overdrive burst — `38c316c`

- `src/app/haptics.cpp`: each 1s trigger now **re-fires the effect every 200 ms**
  (`HAPTIC_BURST_PERIOD_MS`) — 5 boosted pulses — so the vibration feels
  **sustained** instead of one short punch. Each re-fire re-applies the
  overdrive boost, chaining boosted pulses.
- This is the fix that made the motor feel continuously strong rather than
  fading after a moment. Device-verified: hours of use, no slow-down.

---

## 2026-08-12 — DRV2605 auto-calibration + overdrive boost — `7e1b93b`

Fixes the "motor slows down / doesn't really vibrate" degradation.

- **Auto-calibration at boot** (`haptics.calibrate()`): runs the TI auto-cal
  sequence, switches to closed-loop smart-loop (constant amplitude as the motor
  heats / battery sags), and stores RATED_VOLTAGE / OD_CLAMP / A_CAL_COMP /
  A_CAL_BEMF + control regs. Re-applied after sleep via `apply_calibration()`
  (sleep power-cycles the chip). Verified: RATED=3E CLAMP=8C COMP=02 BEMF=4F.
- **Overdrive boost** (`0x0D = 8`, ~40 ms): **required** for this motor to
  vibrate at all under load (without it the ERM spins but doesn't shake —
  static friction).
- Overdrive is official TI practice, bounded by `OD_CLAMP`; occasional
  full-strength bursts are normal ERM duty. Watch heat in long ACTV sessions.

---

## 2026-08-11 — Trigger-count haptics: effect 16, GNRL 10 / DHYN 3 / ACTV continuous — `7a4646f`

- Haptics reworked from a firmware-timed ON/OFF state machine to a
  **trigger-count model**: the DRV2605 effect owns its own duration (effect 16 =
  1000 ms Alert, self-terminating); the firmware only fires the trigger and
  waits a fixed gap (`HAPTIC_GAP_MS = 1000`).
- `GNRL_TRIGGERS = 10` per 5-min mark, `DHYN_TRIGGERS = 3` per minute, ACTV
  unbounded (continuous).
- Post-last-trigger linger (`HAPTIC_END_LINGER_MS = 2000`) keeps the watch awake
  so the final effect's tail finishes before auto-sleep.

---

## 2026-08-11 — Fix weak haptics: use effect 80 (boot-verified) — `ad3c126`

- `HAPTIC_EFFECT` switched to **80** after effect 88 stopped producing usable
  vibration. Effect 80 is the one that also works as the boot effect, so it was
  the safe, verified choice.
- Superseded the same day by effect 16 + calibration + overdrive (`7a4646f`,
  `7e1b93b`).

---

## 2026-08-09 — GNRL 12×/5-min, modes while charging, quiet hours 00:00–08:00 — `9babc4a`

- **GNRL:** uniform **12 ticks per hour** at `:00 :05 … :55`; the 15-minute
  emphasis was removed. Every 5-min mark fires the same pattern.
- **Modes work while charging.** The earlier "charging → forced STOP" rule was
  removed (the PMU already terminates charge at 100% and auto-recharges, and
  quiet hours cover the overnight window).
- **Quiet hours 00:00–08:00** (`QUIET_HOURS_END = 8`): all modes suppressed
  (effective mode forced to STOP). Edge-triggered, screen-independent, at loop
  top. Boot during quiet hours forces STOP; quiet hours ending resets to GNRL.

---

## 2026-08-09 — Wake to Home, pre-sleep flush, review fixes — `1b58d4b`

- **Sleep always wakes on Home:** `SleepController::will_sleep()` lets the loop
  switch to Home *before* sleeping (so the watch sleeps on Home and always wakes
  on Home, regardless of the screen it slept on). A **pre-sleep `lv_timer_handler()`
  flush** pushes the Home frame to the panel before light sleep halts the CPU,
  so no stale GRAM frame flashes on wake.
- **Review fixes:**
  - Battery rows incremental update — `update_home` now diffs old vs new `%`
    and redraws only the boundary cells (previously `last_battery` was set before
    the delta was read, so rows never updated).
  - `now` RTC `struct tm` made `static` (was uninitialized garbage on throttled
    reads).
  - Charging `+` glyph placement unified between the full (`draw_home`) and
    incremental (`update_home`) paths, using `draw_text()`'s return value — the
    position after the last glyph including its trailing 1-box gap, i.e. exactly
    1 Box right of `%`. All digits and `%` are 5 Boxes wide.

---

## 2026-08-08 — V1 running on device: ACTV, new timings, GNRL-on-boot — `a8b30aa`

- **ACTV mode added** (`@` glyph): continuous 2s/1s haptic loop, auto-returns to
  GNRL after exactly 30:00 from activation. Mode order: GNRL, DHYN, ACTV, STOP.
- **New pattern timings** (user spec): GNRL 5-min = 2s ON / 1s OFF;
  GNRL 15-min = 3s ON / 1s OFF; DHYN = 2s ON / 1s OFF ×3 (ends on 3rd pulse).
- **Boot always starts in GNRL** (mode is not persisted; no NVS).
- **DHYN 2-pulse bug fixed:** the pulse counter was incremented in both the
  ON-complete and OFF-complete branches, so the 3rd pulse never fired.
  Fixed to increment only in the ON-complete branch.
- **Edit mode redesigned:** triple-tap *anywhere* on Home to enter; tap a
  character to select (gray highlight on its unlit cells), tap the same
  character to increment (RTC written live), triple-tap the empty area to exit.
  No drag, no frozen snapshot. Weekday not editable (RTC derives it).
- **Layout fixes:** Mode Selector title = 5 Boxes, divider starts at Box 7, rows
  at Box 10; edit highlight = gray lit cells on the selected glyph.

---

## 2026-08-08 — Fix black-screen root cause: static canvas buffer — `512467a`

- **Root cause:** `Renderer::init()` allocated the 240×240 RGB565 canvas
  (115,200 bytes) with `lv_draw_buf_create()` → `lv_malloc_core` → `ps_malloc`
  (PSRAM). On this unit that allocation **hung** — boot stopped after
  `LVGL + brightness OK` and never reached `Renderer OK`.
- **Fix:** `LV_DRAW_BUF_DEFINE_STATIC` — a compile-time static DRAM buffer — +
  `LV_DRAW_BUF_INIT_STATIC` / `lv_canvas_set_draw_buf`. No heap/PSRAM
  allocation (matches the working `hw_validation.ino`). RAM cost: +115 KB static
  DRAM (global DRAM ~142 KB, 43% of 327 KB).
- **Do NOT revert to `lv_draw_buf_create`/`ps_malloc` for the canvas.**
- **Brightness locked at 10% (26/255)** — device-verified readable; backlight
  current scales with PWM duty, so it's a real power win. Deliberate deviation
  from C1's "touch wakes to 100%".
- `Renderer::ok()` guard added; removed the internal `lv_timer_handler()` from
  `flush()` (the loop pumps LVGL).

---

## 2026-08-06 — Independent-review prompt — `14b7b5e`

- Added `REVIEW_PROMPT.md` — a read-only prompt for a fresh model session to
  audit the whole project against the specs. *(Note: written before ACTV, sound,
  and the final timings; it is now stale on the mode catalog — see
  `PROJECT_STATE.md`.)*

---

## 2026-08-06 — V1 implementation: full 13-phase build — `2324dd3`

- Full V1 implementation across `Watchful.ino` and `src/{ui,app}`:
  boot logo, Home screen, Mode Selector, input, interval engine, haptics,
  sleep, edit mode, glyph fonts, and the B1 Box renderer.

---

## 2026-08-06 — Spec updates: verified timer-wake sleep, boot logo, STOP mode — `f2a4bb6`

- Specs updated for the device-verified timer-wake sleep loop, the boot logo,
  and the STOP mode. (`docs/`)

---

## 2026-08-05 — Locked V1 specs + hardware validation — `8dabe0a`

- Locked specs: `C1` (Home layout), `C2` (Mode Selector), `C3` (modes),
  `C7` (clock/time setting), `C8` (sleep/power), `D` (data format).
- `docs/validation_results.md`: all V1-critical hardware capabilities PASSED.
  Key findings: poll touch via `instance.getPoint()` (never `getTouched()` — a
  latched IRQ flag); the power button generates no in-app events; light sleep
  works but needs a release-delay before sleeping; `sleepDisplay()`/
  `wakeupDisplay()` are commented out in LilyGoLib 0.2.0 (use
  `powerControl(POWER_DISPLAY_BACKLIGHT, …)`); RTC-alarm wake does NOT work.

---

## 2026-08-05 — Baseline: known-good build, specs, reproducible CLI config — `629c26d`

- Baseline snapshot: known-good build, the spec documents, and a reproducible
  arduino-cli configuration (`sketch.yaml`, toolchain notes).

---

## 2026-07-30 — Initial Watchful project structure — `3428f3f`

- Project skeleton, `src/` layout, design-system and project-context references.

---

## 2026-07-29 — Initial PlatformIO project — `f821353`

- First commit: PlatformIO project scaffold.
