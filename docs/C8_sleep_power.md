# C8 — Sleep / Power Behavior (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 minimal sleep/wake behavior.

> **Revision 2026-09-21 — synced to the implemented firmware.** Touch wake
> restores the locked **10% brightness (26/255)**, not 100%. The watch always
> sleeps and wakes on **Home**. Sleep entry also powers down the DRV2605 rail
> and the stored calibration is re-applied only after a real sleep.

## Decision: Light sleep (not deep sleep) for V1

- **Light sleep is the V1 sleep mode.** Rationale:
  - **Touch must stay awake.** The T-Watch S3 touch reset pin is NOT connected (confirmed in official example): if the touch chip sleeps, touch dies permanently until reboot. So we must not sleep the touch controller.
  - Light sleep keeps touch alive while saving power.
- **Deep sleep is NOT used in V1.** It saves more power but breaks touch, which conflicts with the two-screen swipe/tap navigation and the time-edit interaction. Revisit later only if power demands it.

## Wake behavior

- **Wake by touch:** tapping/swiping the touch panel wakes the display (touch stays enabled in light sleep) to the locked **10% brightness**. A touch while no vibration is happening just wakes the display. The watch always wakes on **Home** (see below).
- **Wake by timer for haptics (VERIFIED):** the watch sleeps in light sleep with an **ESP32 timer wake** (every 30s). On each wake, the CPU checks the RTC: if a cue is due, it fires the pattern on the active output channel — haptics **or** the bell — with the display staying off; otherwise it re-sleeps. This is the reliable, validated mechanism for cues-on-time while asleep. (The RTC alarm-interrupt wake was tested and did NOT reliably wake the CPU — wake cause 0/undefined — so timer wake is used instead.)
- **Always sleeps and wakes on Home:** before sleeping, the app switches to the Home screen if it isn't already there, and pushes the frame to the panel (pre-sleep LVGL flush). So the backlight comes back on a Home frame, never a stale Mode Selector frame.

## Auto-sleep (GLOBAL, replaces earlier auto-dim idea)

- **After 10 seconds with no touch, the watch enters light sleep** (display off, CPU halted). Any touch wakes it to the locked **10% brightness** and restarts the 10-second timer.
- **Suspended during edit mode** (C7) and **while a cue is running** (haptics or bell) — the CPU must stay awake to drive the DRV2605 over I2C / feed the I2S ring.
- Sleep entry uses the validated **release-delay pattern** (wait for finger release + delay before sleeping, to avoid instant-wake).
- While asleep, the **timer-wake loop** (above) keeps the interval engine alive: wake periodically, check RTC, fire the cue if due, re-sleep.
- This is the primary power-saving behavior in V1. A separate 20% auto-dim state is NOT used — the watch goes fully to sleep instead.

## Sleep entry / wake (implementation detail)

- **Entering sleep:** backlight rail off (`powerControl(POWER_DISPLAY_BACKLIGHT, false)`), **then the haptic driver rail off** (`POWER_HAPTIC_DRIVER`) — otherwise the DRV2605 can be left inconsistent across light sleep and silently ignore later I2C waveform/GO writes. Then the release-delay, then light sleep with **timer + touch (EXT1 on TP_INT/GPIO 16) wake sources**.
- **On wake:** the haptic rail is powered back up and the DRV2605 is re-armed (INTTRIG mode + library 1). Because sleeping power-cycles the chip, the boot calibration is **re-applied only after a real sleep** — never every loop, which would write `MODE=0x00` repeatedly and abort an in-progress drive.
- Ambient-light sensing, the power button, and RTC-alarm wake are **not** used (see the hardware findings below).
- This is the primary power-saving behavior in V1. A separate 20% auto-dim state is NOT used — the watch goes fully to sleep instead.

## DEVICE-VERIFIED findings (hardware validation round, 2026-08-05)

- **Light sleep works.** Timer-wake experiment: touch → dark → auto-wake after 3s (chip light-sleeps correctly).
- **Timer wake works PERFECTLY (verified 2026-08-06).** Light sleep + 30s timer wake loop: screen sleeps (dark), wakes by itself on the timer, clock advanced correctly, repeated cycles stable. **This is the validated wake mechanism for haptics-while-asleep.**
- **RTC alarm interrupt wake does NOT work reliably.** Test with `setAlarmByMinutes` + GPIO 17 (RTC_INT) as ext1 wake gave **wake cause 0 (undefined)** — the RTC alarm did not reliably drive the CPU awake from light sleep. Do NOT use RTC-alarm wake; use timer wake.
- **Touch wake works with a release-delay.** Touch → wait for finger release + ~2s → `lightSleep(WAKEUP_SRC_TOUCH_PANEL)` → screen stays dark until touched again → touch wakes it.
- **CRITICAL: touch wake needs a release-delay before sleeping.** If sleep is entered while the touch GPIO (TP_INT) is still asserted low (finger still down, or immediately after touch), the device instant-wakes (screen blinks: dark then immediately back). Always wait for finger release + delay before entering light sleep.
- **Power button does NOT generate events on this unit.** No `PMU_EVENT_KEY_CLICKED` was received via interrupt callback or PMU polling. Do not rely on the power button for V1 interaction — use touch instead (haptic-stop, sleep/wake).
- **`sleepDisplay()`/`wakeupDisplay()` are commented out in LilyGoLib 0.2.0** — the display panel is not put to sleep; only the backlight power rail is turned off (`powerControl(POWER_DISPLAY_BACKLIGHT, false)`). This is what darkens the screen, and it works.

## Power notes

- The RTC backup domain must remain enabled (do NOT disable RTC backup battery charge during sleep) — this preserves time across reboots (C7).
- **Auto-sleep (GLOBAL, defined in C1):** after 10s no touch → light sleep; touch wakes to the locked **10% brightness**. Suspended during edit mode (C7) and while a cue runs.
- Reference power figures (LilyGO docs, not measured): light sleep ~2.38 mA with touch+power+boot wake; deep sleep ~460–530 µA (touch dead). Watchful's actual consumption to be measured on-device.

## Dev-time verification (remaining)

- Actual light-sleep current draw (measure on-device).
- ~~The full **wake → check RTC → fire haptics → re-sleep** loop with real mode patterns.~~ **Implemented** — the timer-wake loop drives the interval engine and fires cues (haptics or bell) on the active mode's output channel.
