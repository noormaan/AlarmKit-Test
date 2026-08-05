# C8 — Sleep / Power Behavior (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 minimal sleep/wake behavior.

## Decision: Light sleep (not deep sleep) for V1

- **Light sleep is the V1 sleep mode.** Rationale:
  - **Touch must stay awake.** The T-Watch S3 touch reset pin is NOT connected (confirmed in official example): if the touch chip sleeps, touch dies permanently until reboot. So we must not sleep the touch controller.
  - Light sleep keeps touch alive while saving power.
- **Deep sleep is NOT used in V1.** It saves more power but breaks touch, which conflicts with the two-screen swipe/tap navigation and the time-edit interaction. Revisit later only if power demands it.

## Wake behavior

- **Wake by touch:** tapping/swiping the touch panel wakes the display (touch stays enabled in light sleep).
- **Wake by RTC timer for haptics:** the RTC alarm fires at the scheduled minute to wake the CPU so haptics can fire on time (interval engine / C3), even while the watch is otherwise resting.

## DEVICE-VERIFIED findings (hardware validation round, 2026-08-05)

- **Light sleep works.** Timer-wake experiment: touch → dark → auto-wake after 3s (chip light-sleeps correctly).
- **Touch wake works with a release-delay.** Touch → wait for finger release + ~2s → `lightSleep(WAKEUP_SRC_TOUCH_PANEL)` → screen stays dark until touched again → touch wakes it.
- **CRITICAL: touch wake needs a release-delay before sleeping.** If sleep is entered while the touch GPIO (TP_INT) is still asserted low (finger still down, or immediately after touch), the device instant-wakes (screen blinks: dark then immediately back). Always wait for finger release + delay before entering light sleep.
- **Power button does NOT generate events on this unit.** No `PMU_EVENT_KEY_CLICKED` was received via interrupt callback or PMU polling. Do not rely on the power button for V1 interaction — use touch instead (haptic-stop, sleep/wake).
- **`sleepDisplay()`/`wakeupDisplay()` are commented out in LilyGoLib 0.2.0** — the display panel is not put to sleep; only the backlight power rail is turned off (`powerControl(POWER_DISPLAY_BACKLIGHT, false)`). This is what darkens the screen, and it works.

## Power notes

- The RTC backup domain must remain enabled (do NOT disable RTC backup battery charge during sleep) — this preserves time across reboots (C7).
- Reference power figures (LilyGO docs, not measured): light sleep ~2.38 mA with touch+power+boot wake; deep sleep ~460–530 µA (touch dead). Watchful's actual consumption to be measured on-device.

## Dev-time verification (remaining)

- Actual light-sleep current draw.
- RTC-timer wake for haptics reliability (interval engine must wake for scheduled haptics).
- Display wake/redraw after sleep (already observed working in validation).
