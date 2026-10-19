You are a senior embedded firmware engineer performing a COMPREHENSIVE, INDEPENDENT REVIEW of the "Watchful" project — the V1 firmware for the LILYGO T-Watch S3 (ESP32-S3) smartwatch. Your job is to find EVERYTHING wrong with the current state of the project: bugs, design flaws, spec violations, hardware/API misuse, logic errors, performance issues, memory problems, and anything that would prevent the watch from working correctly on real hardware. Do NOT be narrow or assume the project is mostly correct — audit it thoroughly and critically from scratch. Report ALL issues you find, ranked by severity, with file/line references and concrete fixes.

The project is at: /Users/smitjadav/Projects/Watchful

**Read `PROJECT_STATE.md` (repo root) FIRST.** It is the current session-handoff: the on-disk state, the authoritative behavior, the hard-won hardware lessons, and the open items. The code is the primary source of truth; where a doc and the code disagree, report the code's behavior and flag the doc. `CHANGELOG.md` is the change history (newest first).

## Source documents (requirements + design)

1. `/Users/smitjadav/Projects/Watchful/PROJECT_STATE.md` — current state, behavior, constants table, gotchas, rules, open items. **Read this first.**
2. `/Users/smitjadav/Projects/Watchful/WATCHFUL_PROJECT_CONTEXT_V1_MINIMAL_CLEAN.html` — the engineering handoff / project context: evidence labels (DEVICE VERIFIED / SOURCE VERIFIED / PROJECT DECISION), the two-screen V1 scope, the hardware table, the known-good environment (Arduino, ESP32 core 3.3.11, LilyGoLib 0.2.0, LVGL 9.4.0, FQBN `esp32:esp32:twatchs3`), the architecture philosophy ("no premature architecture"), and the "things the next model must NOT do" list (do not reimplement board drivers, do not edit installed library files, do not use the power button for in-app interaction — it generates no events on this unit).
3. `/Users/smitjadav/Projects/Watchful/Watchful_Design_System_v1.0.html` — the canonical visual spec: the Box grid (each Box = 4×4 px with a centered 2×2 Lit Cell), binary ON/OFF rendering (no anti-aliasing, uppercase only), the UI Font (5×5) and Clock Font (10×10 digit, 2×10 colon) glyph matrices, spacing rules (UI Font 1-Box, Clock Font 2-Box), event-driven rendering, hard cell-to-cell state transfer.
4. `/Users/smitjadav/Projects/Watchful/docs/C1_home_layout.md` — Home layout: 240×240, 20px padding, 200×200 content = 50×50 Boxes; boot logo; exact region positions (clock y=20–60, date y=68–88 `DD:MM:YY`, day y=96–116 `MON`–`SUN`, blank y=116–184, battery% + `+` + mode indicator y=184–204, battery rows y=212–220 two rows × 50 boxes, right-to-left top-first gray drain); auto-sleep (10s idle → light sleep, suspended during edit); brightness locked at 10%.
5. `/Users/smitjadav/Projects/Watchful/docs/C2_mode_selector_layout.md` — Mode Selector layout: title `WATCHFUL`, gray divider, mode rows (icon + name + right-aligned indicator), **4 modes (DHYN, ACTV, SLEP, STOP)**, indicator = EMPTY / FILLED (vibration) / FILLED CIRCLE (sound), plus the **bottom bar** every mode shows: volume (sound), period step (DHYN/ACTV vibration, 1–10), or a functionless all-gray bar (SLEP/STOP).
6. `/Users/smitjadav/Projects/Watchful/docs/C3_modes.md` — the **4** modes and their cue models: DHYN 3 triggers every N minutes (period step 1–10, default 1); ACTV continuous 1 s pulses with an N-second gap (step 1–10, default 10), auto-returning to **DHYN** after **60:00** and ignoring the Home tap-stop; **SLEP** (1 h of the inherited mode → 8 h silent → resume it); STOP none and **no timeout**. Trigger-count model, closed-loop drive config + overdrive burst, per-mode vibration-or-bell output, 3 s bell. NOTE: quiet hours were removed (2026-10); boot is DHYN. GNRL no longer exists.
7. `/Users/smitjadav/Projects/Watchful/docs/C7_clock_time_setting.md` — edit-mode interaction: triple-tap anywhere to enter; tap a digit to select; tap the same digit again to increment (RTC written live); triple-tap a non-digit area to exit; **time + date only** (weekday not editable); modes keep firing; auto-sleep suspended.
8. `/Users/smitjadav/Projects/Watchful/docs/C8_sleep_power.md` — sleep/power: light sleep (not deep sleep), auto-sleep after 10s idle, release-delay before sleeping, timer wake every 30s as the cue mechanism, touch wake, always wakes on Home, DRV2605 rail powered down and calibration re-applied after sleep, RTC-alarm wake does NOT work, power button does NOT generate in-app events, `sleepDisplay`/`wakeupDisplay` are no-ops (use `powerControl(POWER_DISPLAY_BACKLIGHT)`).
9. `/Users/smitjadav/Projects/Watchful/docs/D_data_format.md` — glyph data format (`Glyph` / `ClockGlyph` bitmask structs, ASCII `#`/`.` source encoding, MSB = leftmost column), rendering colors (black bg, white Lit Cell, gray = the only non-binary exception), no-premature-architecture rule, event-driven refresh.
10. `/Users/smitjadav/Projects/Watchful/docs/validation_results.md` — hardware validation round + later additions: touch via `instance.getPoint()` polling (NEVER `getTouched()`), haptics via `drv.setWaveform(0,effect)` + `setWaveform(1,0)` + `run()`, RTC read/set, battery via `pmu.getBatteryPercent()`/`isCharging()`, light sleep + 30s timer wake verified, RTC alarm wake broken, power button no events, release-delay required.

## The codebase to review (read EVERY file)

- `/Users/smitjadav/Projects/Watchful/Watchful.ino` — entry point / integration: `setup()` (boot logo, DRV2605 calibration, sound init, mode init, interval begin, initial Home) and `loop()` (device events, throttled RTC read, input, interval engine, cue dispatch to haptics/sound, render, sleep, LVGL pump). No quiet hours.
- `/Users/smitjadav/Projects/Watchful/src/app/app.h` — `Screen` enum.
- `/Users/smitjadav/Projects/Watchful/src/app/input.{h,cpp}` — tap/swipe via `getPoint()` polling.
- `/Users/smitjadav/Projects/Watchful/src/app/modes.{h,cpp}` — `ModeState`: active mode + output channel (VIB/SND), toggle, no persistence.
- `/Users/smitjadav/Projects/Watchful/src/app/interval.{h,cpp}` — cue scheduling + STOP/ACTV elapsed-time countdowns.
- `/Users/smitjadav/Projects/Watchful/src/app/haptics.{h,cpp}` — DRV2605: effect 16, raw-I2C auto-calibration + `apply_calibration()`, overdrive, chained-overdrive burst, trigger-count patterns.
- `/Users/smitjadav/Projects/Watchful/src/app/sound.{h,cpp}` + `bell_pcm.h` — MAX98357A I2S bell player (non-blocking, loop-driven) and the embedded PCM.
- `/Users/smitjadav/Projects/Watchful/src/app/sleep.{h,cpp}` — auto-sleep, release-delay, timer + touch wake, `will_sleep()`/`woke()`.
- `/Users/smitjadav/Projects/Watchful/src/ui/glyphs.{h,cpp}` — UI Font + Clock Font data (ASCII `#`/`.` encoding) and lookups.
- `/Users/smitjadav/Projects/Watchful/src/ui/renderer.{h,cpp}` — B1 Box renderer on an LVGL 9.4 canvas (static DRAM draw buffer).
- `/Users/smitjadav/Projects/Watchful/src/ui/screens.{h,cpp}` — Home (`draw_home`/`update_home` incremental), Mode Selector, mode catalog `MODES[4]`.
- `/Users/smitjadav/Projects/Watchful/src/ui/edit.{h,cpp}` — edit-mode controller.

## The libraries (verify the code against these installed versions)

The installed libraries are at `/Users/smitjadav/Documents/Arduino/libraries/`; a vendored copy is under `/Users/smitjadav/Projects/Watchful/Libraries/` (capital L):
- `LilyGoLib/` (0.2.0) — the hardware abstraction. KEY files: `src/LilyGoWatchS3.h`, `src/LilyGoWatchS3.cpp` (check `getPoint`, `getTouched`, `lightSleep`, `powerControl` incl. `POWER_HAPTIC_DRIVER`/`POWER_SPEAK`, `sleepDisplay`/`wakeupDisplay` which are commented out, `setBrightness` range, `player`/`configureTX`), `src/LV_Helper_v9.cpp` (LVGL 9.4 display+touch setup, RGB565, flush callback), `src/LilyGoTypedef.h` (wake-source enum).
- `lvgl/` (9.4.0) — check the canvas API used (`lv_canvas_create`, `lv_canvas_set_draw_buf`, `LV_DRAW_BUF_DEFINE_STATIC`/`LV_DRAW_BUF_INIT_STATIC`, `lv_canvas_init_layer`/`finish_layer`, `lv_draw_rect`, `lv_canvas_fill_bg`, `lv_obj_invalidate`) in `src/widgets/canvas/` and `examples/widgets/canvas/`.
- `SensorLib/` (0.3.3) — `src/TouchDrvFT6X36.hpp` (touch), `src/SensorDRV2605.hpp` (haptics: `setWaveform`/`run`/`stop`/`setMode`/`selectLibrary`), `src/SensorPCF8563.hpp` + `src/SensorRTC.h` (RTC: `getDateTime`/`setDateTime`, alarm API).
- `XPowersLib/` (0.3.1) — `src/XPowersAXP2101.tpp` (`getBatteryPercent`, `isCharging`, `getBattVoltage`, `isVbusIn`).

Also check the board pin definitions at `/Users/smitjadav/Library/Arduino15/packages/esp32/hardware/esp32/3.3.11/variants/lilygo_twatch_s3/pins_arduino.h` (TP_INT=16, RTC_INT=17, PMU_INT=21).

## What to review — be exhaustive

1. **Correctness bugs**: the interval engine (DHYN period cues every N minutes, ACTV's 60:00 elapsed-time countdown including across hour/midnight boundaries and across light sleep, the app-side SLEP timeline, STOP producing no cues with no timeout, `lastMinute_` boot arming), the haptics state machine (trigger-count + burst timing: `HAPTIC_EFFECT_MS`/`HAPTIC_GAP_MS`/`HAPTIC_BURST_PERIOD_MS`/`HAPTIC_END_LINGER_MS`, first-trigger-immediate, `millis()` wraparound in the signed-difference comparisons), the sound player (chunked streaming, repeat counting incl. `-1` continuous, drain/rail-off ordering, `pos_` bounds), the edit controller (triple-tap entry/exit counters and window, digit hit-testing vs C1 pixel coords, per-digit wrap/limits, live RTC write), the sleep controller (idle timer, release-delay loop, timer+touch wake, display power state, `millis()` across sleep, `woke()` semantics), the renderer (Box/Lit-Cell geometry, glyph bit orientation, region clearing, batched layer drawing), and input (tap vs swipe thresholds, direction detection, peak-dx tracking), plus the Mode Selector bottom bar (volume/period hit zones vs the drawn bar, gray-bar inertness, step clamping, the ACTV sound inter-ring gap, PCM scaling that cannot clip).

2. **LVGL 9.4 canvas usage**: is `LV_DRAW_BUF_DEFINE_STATIC` + `LV_DRAW_BUF_INIT_STATIC` + `lv_canvas_set_draw_buf` correct and defensible? (It is deliberate — `lv_draw_buf_create()`/`ps_malloc` HUNG this unit. See item 6.) Is the canvas a full 240×240 object correctly positioned? Are `lv_canvas_init_layer`/`finish_layer` used correctly (one layer per frame, `begin_frame`/`end_frame` balanced)? Is `lv_timer_handler()` (LVGL 9, not `lv_task_handler`) pumped correctly, and does the frame actually reach the panel through `lv_obj_invalidate`? Any RGB565 byte-order / `_SWAP_COLORS` issue in `LV_Helper_v9.cpp`'s flush?

3. **API misuse against LilyGoLib / SensorLib**: `getPoint` vs `getTouched`; the sleep path (raw `esp_sleep_enable_timer_wakeup` + `esp_sleep_enable_ext1_wakeup_io` + `esp_light_sleep_start` + `powerControl`); the DRV2605 raw-I2C calibration/`apply_calibration` register writes vs the datasheet and vs LilyGoLib's own init; `player.configureTX`/`player.write` for the MAX98357A; RTC `getDateTime`/`setDateTime` signatures; PMU battery/charging APIs; `setBrightness` range; whether EXT1 wake on TP_INT=16 is valid on the ESP32-S3.

4. **Memory / performance**: the 240×240 RGB565 canvas = 115,200 bytes as a **static DRAM** buffer (global DRAM ~44%); the `stereoBuf` in sound.cpp; per-loop work (RTC I2C read throttled to 250ms, PMU read throttled to 5s); is `update_home` truly incremental (no full-screen redraws every loop)? Any heap/PSRAM allocation that should not exist? Any stack/heap risks in the players?

5. **Spec violations**: layout positions vs C1/C2 (box coords vs pixel coords, the 20px padding conversion), glyph mismatches vs the design system, mode/timing mismatches vs C3, edit-interaction mismatches vs C7, sleep/power mismatches vs C8, color/gray exceptions vs D2, and architecture violations vs the project context (premature architecture, reimplementing drivers, using the power button, RTC-alarm wake, persisting the mode).

6. **The static-canvas invariant (do not "fix" it away)**: `lv_draw_buf_create()` → `lv_malloc_core` → `ps_malloc(PSRAM)` HUNG this unit (boot stopped after "LVGL + brightness OK"). The fix is the compile-time static DRAM draw buffer. Flag it only as a trade-off to examine (RAM cost), never as a bug to revert.

7. **Do NOT undo these hard-won fixes** (verify they are intact, but do not recommend reverting them):
   - Static DRAM canvas buffer (item 6).
   - Haptics = effect 16 + boot auto-calibration + overdrive boost + chained overdrive burst (5 pulses/trigger @200ms). Without overdrive the ERM spins but does not vibrate.
   - Light sleep + **timer** wake only; release-delay before sleeping; touch polled with `getPoint()`; power button emits no events; display off via `powerControl(POWER_DISPLAY_BACKLIGHT, false)`.
   - Brightness locked at 10% (26/255); mode never persisted (every boot is DHYN).

8. **Everything else**: compiler warnings (beyond the benign `_floatdidf` linker warning), unused variables/functions, dead code, off-by-one errors, integer overflow, signed/unsigned issues, stale comments, and any file that contradicts the specs.

## Output format

Produce a detailed, prioritized review report:
- **CRITICAL** (prevents boot / core function failure / spec violation)
- **HIGH** (functional bug or significant risk)
- **MEDIUM** (correctness/perf concern)
- **LOW** (cleanliness / style)

For each issue: file + line, what's wrong, why it matters, and the concrete fix. End with a short overall assessment: is the project ready for sustained on-device use, and what is the single highest-risk issue remaining? Be specific and technical. Do NOT modify any files — this is a read-only review.
