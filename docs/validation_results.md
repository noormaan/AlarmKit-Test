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
- **Haptic stop (GNRL mode):** touch, not power button.
- Everything else proceeds per the locked specs (C1–C3, C5–C8, D).

## Post-validation additions (decided after the hardware round)

These were added to the specs after the validation round; they do NOT change
any validated hardware behavior, but they extend the plan:

- **STOP mode** (C3): third mode, icon `X`, suppresses all haptics, auto-returns
  to GNRL after exactly 60:00 from activation, resets to GNRL on reboot.
- **Boot logo** (C1): `WATCHFUL` centered on black, UI Font, 3 seconds, then Home.
- **Auto-sleep** (C1/C8): replaced the earlier auto-dim idea — after 10s no touch
  the watch enters light sleep (not a 20% dim state); touch wakes to 100%.
  Suspended during edit mode (C7).
- **Timer-wake loop for haptics** (C3/C8, VERIFIED 2026-08-06): while asleep, the
  watch uses light sleep + ESP32 timer wake (every 30s); on each wake it checks the
  RTC and fires haptics if a cue is due, then re-sleeps. Verified working perfectly.
  (The RTC alarm-interrupt wake was tested and did NOT work — wake cause 0/undefined —
  so timer wake is the chosen mechanism.)
- **Black background = unlit pixels** (C1/C2, global): power-saving principle for
  all screens, not just the boot logo.

### Remaining hardware verification

- **Full wake → check RTC → fire haptics → re-sleep loop** with real mode patterns
  (GNRL/DHYN) — the timer-wake mechanism is verified; wiring it to actual haptics
  and mode schedules is done in the final implementation.
- Actual light-sleep current draw (no measurement yet).
