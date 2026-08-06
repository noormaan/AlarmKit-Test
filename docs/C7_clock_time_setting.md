# C7 — Clock / Time Setting (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 time source and time-setting interaction.

## Time source

- **PCF8563 RTC** is the time source; kept alive by the RTC backup battery (PMU VBACKUP domain, `enableButtonBatteryCharge()`).
- On boot, LilyGoLib loads RTC time into the system clock (`rtc.hwClockRead()` in `initRTC`).
- **Reboot / power-off does NOT reset the time** as long as the RTC backup battery holds.
- Time resets only if: RTC backup battery dies, first-time/factory state (never set), or we explicitly disable the RTC backup domain during sleep (we will NOT — keep it enabled).

## Time-setting interaction (no settings screen)

- **Enter edit mode:** triple-tap on any of the **clock (time)**, **date**, or **day of week** areas on Home → edit mode for that area.
  - Triple-tap on the clock → edit the time.
  - Triple-tap on the date → edit the date.
  - Triple-tap on the day → edit the day.
- **Select a character:** tap on a character (digit) to select it.
- **Change value:** touch and drag down → the selected value rotates through its range:
  - Clock digits: 0–9.
  - Date digits (DD:MM:YY): 0–9 per digit.
  - Day of week: **rotate through the day abbreviations (MON → TUE → WED → THU → FRI → SAT → SUN)** — not individual letters.
- **Save & exit:** tap outside the clock/date/day area → editing is saved and edit mode exits.

## Behavior during edit mode

- While editing the clock/date/day, the **interval/haptic engine pauses** (no cues fire during edit mode) so editing is not interrupted.
- **Auto-sleep is suspended during edit mode.** The watch stays awake while editing (triple-tap → edit → tap out to save) so a 10s pause doesn't interrupt or discard the edit. Auto-sleep resumes after edit mode exits.
- Edited time is written back to the RTC so it persists across reboot.

## API reference (verified from official examples)

- `instance.rtc.getDateTime(&tm)` — read current time.
- `instance.rtc.setDateTime(y, m, d, h, min, s)` — set time.
- `instance.rtc.hwClockWrite()` / `hwClockRead()` — sync with system clock.
- RTC alarm (`setAlarmByMinutes(0)` + `enableAlarm()`) — noted but NOT used for wake (verified unreliable in light sleep); the interval engine uses ESP32 timer wake instead (see C3/C8).
