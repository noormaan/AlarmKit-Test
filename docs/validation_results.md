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
