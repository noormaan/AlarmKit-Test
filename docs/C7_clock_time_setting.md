# C7 — Clock / Time Setting (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 time source and time-setting interaction.

> **Revision 2026-09-21 — synced to the implemented firmware.** Only **time and
> date** are editable; the weekday region was dropped (`EDIT_DAY` removed) —
> the RTC derives the weekday. The interaction below matches
> `src/ui/edit.{h,cpp}`.

## Time source

- **PCF8563 RTC** is the time source; kept alive by the RTC backup battery (PMU VBACKUP domain, `enableButtonBatteryCharge()`).
- On boot, LilyGoLib loads RTC time into the system clock (`rtc.hwClockRead()` in `initRTC`).
- **Reboot / power-off does NOT reset the time** as long as the RTC backup battery holds.
- Time resets only if: RTC backup battery dies, first-time/factory state (never set), or we explicitly disable the RTC backup domain during sleep (we will NOT — keep it enabled).

## Time-setting interaction (no settings screen)

- **Enter edit mode:** triple-tap **anywhere** on Home → edit mode. The clock
  keeps running the whole time — there is no frozen snapshot.
- **Select a character:** tap a clock or date digit to select it. The selected
  glyph gets a highlight (its unlit cells turn gray, lit cells stay white).
- **Change value:** tap the **same** character again → it advances one step
  (clock digits, date digits DD:MM:YY — 0–9 per digit). The RTC is written
  **immediately**, so the running clock reflects the edit at once. Tapping a
  different character moves the selection.
- **Exit:** triple-tap anywhere that is **not** an editable digit — the blank area or the weekday row. (Any non-digit tap counts toward the exit triple-tap; a digit tap resets the counter.) There is no save step: each digit tap already wrote the RTC.
- **Day of week is NOT editable:** the PCF8563 derives the weekday from the
  date, so it always follows whatever date is set.

## Behavior during edit mode

- Modes **keep firing** during edit mode (the interval/haptic engine is not
  paused) — editing does not interrupt cues.
- **Auto-sleep is suspended during edit mode.** The watch stays awake while
  editing so a 10s pause doesn't interrupt it. Auto-sleep resumes on exit.
- Digit edits are written straight to the RTC as they happen, so they persist
  across reboot (no separate save step).

## API reference (verified from official examples)

- `instance.rtc.getDateTime(&tm)` — read current time.
- `instance.rtc.setDateTime(y, m, d, h, min, s)` — set time.
- `instance.rtc.hwClockWrite()` / `hwClockRead()` — sync with system clock.
- RTC alarm (`setAlarmByMinutes(0)` + `enableAlarm()`) — noted but NOT used for wake (verified unreliable in light sleep); the interval engine uses ESP32 timer wake instead (see C3/C8).
