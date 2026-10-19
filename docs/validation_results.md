# Hardware Validation Round 1 — Results

Date: 2026-08-05
Device: LILYGO T-Watch S3 (SX1262 revision), ESP32-S3
Toolchain: arduino-cli 1.5.1, esp32 core 3.3.11, FQBN `esp32:esp32:twatchs3`

## Summary

All V1-critical hardware capabilities validated. Every capability PASSED.
One hardware quirk found (power button) with a touch-based workaround that
fits the product design.

## Results by capability

| Capability | Result | Notes |
|---|---|---|
| Display (B1 canvas + snap) | ✅ PASS | Binary lit cells + glyph rendered on LVGL canvas; hard snap (no smooth motion) |
| Touch (tap + swipe right) | ✅ PASS | Tap draws cell at point; swipe-right advances; coords correct. Detection via polling `getPoint()` (not `getTouched()` — IRQ edge flag) |
| Haptics (DRV2605) | ✅ PASS | Full-strength vibration on tap; `drv.setWaveform(0,effect)+run()` works |
| RTC / time | ✅ PASS | Time reads + ticks; `setDateTime` writes (persist across reboot verified later) |
| Battery / PMU | ✅ PASS | `getBatteryPercent()`, voltage read; charging `+` shows on plug-in, clears on unplug |
| Light sleep + touch wake | ✅ PASS | See C8 for the release-delay requirement |

## Key findings

1. **Touch reading:** use `instance.getPoint()` directly (>0 = down). Do NOT use
   `instance.getTouched()` as a poll signal — it reflects the touch IRQ edge flag
   which is consumed, causing missed touches.
2. **Power button:** does NOT generate events on this unit (no `PMU_EVENT_KEY_CLICKED`
   via interrupt callback or PMU polling). **V1 interaction must use touch** for
   haptic-stop and sleep/wake. The power button still powers the device on/off
   (hardware-level, via PMU), but is not usable as an in-app input.
3. **Light sleep + touch wake:** works, but requires a **release-delay** before
   entering sleep (wait for finger up + ~2s), else the touch GPIO (TP_INT) being
   low causes instant-wake (screen blink).
4. **`sleepDisplay()`/`wakeupDisplay()` are commented out** in LilyGoLib 0.2.0.
   Display sleep = backlight power off (`powerControl(POWER_DISPLAY_BACKLIGHT,false)`),
   which works.
5. **`lightSleep()` disables all PMU IRQs** and only re-enables PKEY if
   `WAKEUP_SRC_POWER_KEY` is set — so with touch-only wake, PMU IRQs stay off
   during sleep (fine for V1; the RTC/timer path is separate).

## Test builds

- `test_build/hw_validation/hw_validation.ino` — full 7-stage round (display,
  touch, haptics, RTC, battery, sleep, summary).
- `test_build/sleep_test/sleep_test.ino` — final validated sleep test
  (touch → release-delay → light sleep → touch wake → RTC check).

## Impact on V1 implementation

- **Touch is the primary interaction** (tap to select, swipe to navigate, touch
  to stop haptics, touch to sleep/wake). No power-button logic needed.
- **Sleep entry:** always use the release-delay pattern.
- **Haptic stop:** touch, not the power button (ACTV now ignores the tap-stop).
- Everything else proceeds per the locked specs (C1–C3, C7–C8, D — those are
  the only spec files that exist).

## Post-validation additions (decided after the hardware round)

These were added to the specs after the validation round; they do NOT change
any validated hardware behavior, but they extend the plan:

- **STOP mode** (C3): icon `X`, suppresses all output, resets to **DHYN** on
  reboot. *(Originally auto-returned to GNRL after 60:00; that timeout was
  removed 2026-09-21 — STOP now lasts until the user switches mode.)*
- **Boot logo** (C1): `WATCHFUL` centered on black, UI Font, 3 seconds, then Home.
- **Auto-sleep** (C1/C8): replaced the earlier auto-dim idea — after 10s no touch
  the watch enters light sleep (not a 20% dim state); touch wakes to the locked
  **10% brightness (26/255)**, and the watch always sleeps/wakes on Home.
  Suspended during edit mode (C7).
- **Timer-wake loop for haptics** (C3/C8, VERIFIED 2026-08-06): while asleep, the
  watch uses light sleep + ESP32 timer wake (every 30s); on each wake it checks the
  RTC and fires haptics if a cue is due, then re-sleeps. Verified working perfectly.
  (The RTC alarm-interrupt wake was tested and did NOT work — wake cause 0/undefined —
  so timer wake is the chosen mechanism.)
- **Black background, lit-white-cells rendering** (C1/C2, global): the visual
  principle for all screens, not just the boot logo. *(Hardware note: the IPS
  LCD backlight is uniformly on, so black is not per-pixel power-off — the real
  power win is the backlight rail off during sleep. See `.backup/REBUILD_NOTES.md`.)*

### Added later (2026-08 → 2026-10)

Features added to the firmware after the validation round. None change the
validated hardware mechanisms above; they extend the product behavior.

- **ACTV mode** (C3, 2026-08-08): icon `@`, continuous cue loop. *(Updated
  2026-10: period step 1–10 s, 60-minute limit, returns to DHYN, ignores taps,
  screen off during the session.)*
- **Haptics rework** (2026-08-11/12): effect 16 trigger-count model +
  boot auto-calibration + overdrive boost + chained overdrive burst — the fix
  for the "motor spins but doesn't vibrate" degradation. Device-verified
  over hours of use.
- **Quiet hours** (2026-08-09): 00:00–08:00 suppressed all modes (forced STOP).
  *(Removed 2026-10 — modes now run at any time of day; use STOP to silence.)*
  The old "charging → STOP" rule was removed; modes work while charging.
- **Sound alerts** (2026-09-15, `fd4883b`): MAX98357A I2S bell as a per-mode
  alternative to vibration (filled square vs filled circle indicator). Per-mode
  output toggle in the Mode Selector. **Not yet device-verified via a formal
  validation round** — it compiled and was flashed, but this round's checks
  were display/touch/haptics/RTC/battery/sleep, not audio.
- **Sound volume bar** (2026-09-21): the Mode Selector draws a 0–100% volume bar
  in the bottom two content rows while the mode alerts by sound — same design as
  the Home battery bar, 10% steps, left/right 20-box tap zones. The PCM is scaled
  in software (`Sound::set_volume()`); default 50%, not persisted.
- **Modes rework** (2026-10): GNRL removed; catalog is **DHYN, ACTV, SLEP,
  STOP**. DHYN gained a 1–10 minute period step, ACTV a 1–10 second step; both
  share the selector's bottom bar with the volume bar (and SLEP/STOP show a
  functionless all-gray bar). **SLEP** keeps the previous mode running for 1 h,
  silences it for 8 h, then restores it. Boot is DHYN. The bell plays only its
  first 3 s (20 ms fade). DHYN now uses the new `DHYN.svg` artwork and SLEP the
  previous star.

### Remaining hardware verification

- ~~**Full wake → check RTC → fire haptics → re-sleep loop** with real mode patterns~~
  **Implemented** — the timer-wake loop drives the interval engine and fires cues
  (haptics or bell) on the active output channel.
- Actual light-sleep current draw (no measurement yet).
- **Sound output**: on-device confirmation that the bell plays at the expected
  volume/pattern and that the speaker rail doesn't clip the decay (added 2026-09).
