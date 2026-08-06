You are a senior embedded firmware engineer performing a COMPREHENSIVE, INDEPENDENT REVIEW of the "Watchful" project — a V1 firmware application for the LILYGO T-Watch S3 (ESP32-S3) smartwatch. Your job is to find EVERYTHING wrong with the current state of the project: bugs, design flaws, spec violations, hardware/API misuse, logic errors, performance issues, memory problems, and anything that would prevent the watch from working correctly on real hardware. Do NOT be narrow or assume the project is mostly correct — audit it thoroughly and critically from scratch. Report ALL issues you find, ranked by severity, with file/line references and concrete fixes.

The project is at: /Users/smitjadav/Projects/Watchful

## The 5 source documents you MUST read first (the authoritative requirements)

1. `/Users/smitjadav/Projects/Watchful/WATCHFUL_PROJECT_CONTEXT_V1_MINIMAL_CLEAN.html` — the engineering handoff / project context. Read ALL of it: the evidence labels (DEVICE VERIFIED / SOURCE VERIFIED / PROJECT DECISION), the two-screen V1 scope, the hardware table, the development stack and known-good environment (Arduino, ESP32 core 3.3.11, LilyGoLib 0.2.0, LVGL 9.4.0, board FQBN esp32:esp32:twatchs3), the architecture philosophy ("no premature architecture"), the milestone strategy, the debugging/test discipline, and the "things the next model must NOT do" list (e.g., do not reimplement board drivers, do not edit library files, do not use the power button for in-app interaction because it does not generate events on this unit).

2. `/Users/smitjadav/Projects/Watchful/Watchful_Design_System_v1.0.html` — the canonical visual/rendering spec. Read ALL of it: the 60×60 Box grid (each Box = 4×4 physical px with a centered 2×2 Lit Cell), binary ON/OFF rendering (no anti-aliasing, uppercase only), the COMPLETE UI Font glyph matrices (A–Z, 0–9, punctuation, symbols, directional glyphs, UI state/action glyphs EMPTY/FILLED/ADD/REMOVE), the COMPLETE Clock Font glyph matrices (10×10 digits, 2×10 colon), typography rules (UI Font 5 cells high, 1-Box spacing; Clock Font 2-Box spacing), iconography, UI principles (event-driven rendering, hard cell-to-cell state transfer, "LVGL provides graphics/input infrastructure; Watchful owns the visual language"), and the source-of-truth/change rule.

3. `/Users/smitjadav/Projects/Watchful/docs/C1_home_layout.md` — Home screen layout: global canvas rules (240×240, 20px padding, 200×200 content = 50×50 Boxes), boot logo (WATCHFUL centered, 3s), exact positions of every region (clock y=20–60, date y=68–88 DD:MM:YY, day y=96–116 MON–SUN, blank y=116–184, battery% + charging + mode indicator y=184–204, battery rows y=212–220 two rows × 50 boxes with right-to-left top-first gray drain), auto-sleep global rule (10s idle → light sleep, touch wake, suspended during edit), charging '+' glyph, power-saving principle (black = unlit pixels).

4. `/Users/smitjadav/Projects/Watchful/docs/C2_mode_selector_layout.md` — Mode Selector layout: title WATCHFUL (y=0–20), gray divider (y=28–32), mode rows (start y=40, pitch 28px, icon 20×20, 8px gap, name max 5 chars, EMPTY/FILLED indicator right-aligned x=180–200), 3-mode capacity.

5. `/Users/smitjadav/Projects/Watchful/docs/C3_modes.md` — the 3 hard-coded modes: GNRL (#, 5-min ticks at :05/:10/:20/:25/:35/:40/:50/:55 = 1s ON/1s OFF for 1 min, 15-min emphasis at :00/:15/:30/:45 = 2s ON/2s OFF for 1 min, never overlapping, touch-stoppable), DHYN (*, every minute = 1s ON/1s OFF × 3 = 5s, self-ending, no trailing pause), STOP (X, no haptics, auto-returns to GNRL after exactly 60:00 from activation, reboot resets to GNRL), full motor strength for all patterns, haptics-while-asleep via timer-wake loop.

6. `/Users/smitjadav/Projects/Watchful/docs/C7_clock_time_setting.md` — time-setting interaction: triple-tap on clock/date/day to enter edit mode, tap a character to select, drag down to rotate (clock/date digits 0–9, day rotates MON→TUE→…→SUN), tap outside to save+exit, interval/haptic engine pauses during edit, auto-sleep suspended during edit, edited time written back to RTC.

7. `/Users/smitjadav/Projects/Watchful/docs/C8_sleep_power.md` — sleep/power: light sleep (not deep sleep, because the touch reset pin is unconnected), auto-sleep after 10s idle, release-delay before sleeping (else touch-GPIO instant-wake), ESP32 timer wake every 30s as the haptics-while-asleep mechanism, touch wake, RTC alarm wake does NOT work on this unit (wake cause 0), power button does NOT generate in-app events, sleepDisplay/wakeupDisplay are no-ops (use powerControl(POWER_DISPLAY_BACKLIGHT)).

8. `/Users/smitjadav/Projects/Watchful/docs/D_data_format.md` — glyph data format (bitmask arrays, one uint8_t per row, bit = cell), rendering colors (black bg, white Lit Cell, gray = the only non-binary exception used in battery rows + divider), no-premature-architecture rule, event-driven refresh.

9. `/Users/smitjadav/Projects/Watchful/docs/validation_results.md` — the hardware validation results: touch via instance.getPoint() polling (NEVER getTouched() — it's a latched IRQ edge flag), haptics via drv.setWaveform(0,effect)+setWaveform(1,0)+run(), RTC read/set verified, battery via pmu.getBatteryPercent()/isCharging(), light sleep + 30s timer-wake verified working perfectly, RTC alarm wake does NOT work (wake cause 0), power button does NOT generate events, sleepDisplay/wakeupDisplay commented out (use powerControl), release-delay required before sleep.

## The codebase to review (read EVERY file)

- `/Users/smitjadav/Projects/Watchful/Watchful.ino` — the entry point / integration. setup() (boot logo, mode init, interval begin, Home initial draw) and loop() (input, edit, interval engine, haptics, sleep, render).
- `/Users/smitjadav/Projects/Watchful/src/ui/glyphs.h` and `glyphs.cpp` — the UI Font + Clock Font glyph data (ASCII #/. encoding) and lookups.
- `/Users/smitjadav/Projects/Watchful/src/ui/renderer.h` and `renderer.cpp` — the B1 Box renderer on an LVGL 9.4 canvas.
- `/Users/smitjadav/Projects/Watchful/src/ui/screens.h` and `screens.cpp` — Home + Mode Selector drawing, the incremental Home updater, mode catalog.
- `/Users/smitjadav/Projects/Watchful/src/ui/edit.h` and `edit.cpp` — the edit-mode controller.
- `/Users/smitjadav/Projects/Watchful/src/app/app.h` — Screen enum.
- `/Users/smitjadav/Projects/Watchful/src/app/input.h` and `input.cpp` — tap/swipe input via getPoint().
- `/Users/smitjadav/Projects/Watchful/src/app/modes.h` and `modes.cpp` — mode state + NVS persistence.
- `/Users/smitjadav/Projects/Watchful/src/app/interval.h` and `interval.cpp` — the cue scheduling engine.
- `/Users/smitjadav/Projects/Watchful/src/app/haptics.h` and `haptics.cpp` — the DRV2605 pattern state machine.
- `/Users/smitjadav/Projects/Watchful/src/app/sleep.h` and `sleep.cpp` — the auto-sleep controller.

## The libraries (verify the code against these installed versions)

The installed libraries are at `/Users/smitjadav/Documents/Arduino/libraries/`:
- `LilyGoLib/` (0.2.0) — the hardware abstraction. KEY files: `src/LilyGoWatchS3.h`, `src/LilyGoWatchS3.cpp` (check `getPoint`, `getTouched`, `lightSleep`, `sleep`, `powerControl`, `sleepDisplay`/`wakeupDisplay` which are commented out, `setBrightness` range, `initPMU`), `src/LV_Helper_v9.cpp` (the LVGL 9.4 display+touch setup, RGB565, flush callback), `src/LilyGoTypedef.h` (wake source enum). Also a vendored copy exists at `/Users/smitjadav/Projects/Watchful/libraries/LilyGoLib/` with `examples/` (helloworld, RTC_TimeLib, RTC_AlarmByUnits, PowerManageMonitor, LightSleep, WakeUpFromTimer, Vibrate_Basic).
- `lvgl/` (9.4.0) — check the canvas API used (`lv_canvas_create`, `lv_canvas_set_draw_buf`, `lv_draw_buf_create`, `lv_canvas_init_layer`/`finish_layer`, `lv_draw_rect`, `lv_canvas_fill_bg`) in `src/widgets/canvas/` and `examples/widgets/canvas/`.
- `SensorLib/` (0.3.3) — `src/TouchDrvFT6X36.hpp` (touch), `src/SensorDRV2605.hpp` (haptics: setWaveform/run/stop), `src/SensorPCF8563.hpp` + `src/SensorRTC.h` (RTC: getDateTime/setDateTime, alarm API).
- `XPowersLib/` (0.3.1) — `src/XPowersAXP2101.tpp` (getBatteryPercent, isCharging, getBattVoltage, isVbusIn).

Also check the board pin definitions at `/Users/smitjadav/Library/Arduino15/packages/esp32/hardware/esp32/3.3.11/variants/lilygo_twatch_s3/pins_arduino.h` (TP_INT=16, RTC_INT=17, PMU_INT=21).

## What to review — be exhaustive

1. **Correctness bugs**: logic errors in the interval engine (GNRL tick minutes, quarter-hour precedence, DHYN every minute, STOP 60:00 countdown including across hour boundaries and across sleep), the haptics state machine (exact pattern timing: GNRL 1s/1s ×30 = 60s, 2s/2s ×15 = 60s, DHYN 1s/1s ×3 = 5s ending on the 3rd vibration), the edit controller (triple-tap, char selection hit-testing, drag rotation, save/write-back), the sleep controller (idle timer, release-delay, timer+touch wake, display power state, PMU IRQ handling, millis() across sleep), the renderer (Box/Lit-Cell geometry, glyph bit orientation, region clearing, batched drawing), and the input (tap vs swipe thresholds, direction detection).

2. **LVGL 9.4 canvas usage**: is `lv_draw_buf_create` the correct API? Is the buffer allocated in PSRAM (ps_malloc via lv_conf)? Is the canvas a full 240×240 object correctly positioned? Are `lv_canvas_init_layer`/`finish_layer` used correctly (single layer per frame)? Is `lv_timer_handler()` correct (LVGL 9, not lv_task_handler)? Does the flush path work — is the canvas actually composited to the display by LVGL, or is it an isolated buffer that never reaches the screen? Any issue with `_SWAP_COLORS` / RGB565 byte order on the T-Watch S3 (LV_Helper_v9.cpp does lv_draw_sw_rgb565_swap in the flush callback)?

3. **API misuse against LilyGoLib**: getPoint vs getTouched; the sleep pattern (raw esp_sleep_enable_timer_wakeup + esp_light_sleep_start + powerControl(POWER_DISPLAY_BACKLIGHT)); the haptics (setWaveform/setWaveform(1,0)/run, stop); RTC getDateTime/setDateTime signatures; PMU battery/charging APIs; setBrightness range; the touch GPIO for wake (TP_INT=16) and whether ext1 wake on it works with a release-delay.

4. **Memory / performance**: the 240×240 RGB565 canvas = 115,200 bytes — is it in PSRAM or DRAM? Any static buffer issues? The event-driven redraw (only changed cells) — is update_home truly incremental? Any full-screen redraws happening every loop? The loop's per-iteration work (RTC I2C read every loop, PMU read throttled to 5s) — is that reasonable?

5. **Spec violations**: any layout position off from C1/C2 (box coords vs pixel coords, the 20px padding conversion), glyph mismatches vs the design system, timing mismatches vs C3, interaction mismatches vs C7, sleep/power mismatches vs C8, color/gray exceptions vs D2, architecture violations vs the project context (premature architecture, reimplementing drivers, using the power button, RTC alarm wake).

6. **The boot black-screen problem**: the current firmware is reported to boot to a black screen (no logo, no Home). WITHOUT assuming a specific cause, find every possible reason the display could stay black: glyph encoding (the source used multi-byte UTF-8 '■'/'·' in macros compared against single chars — was it fully fixed with ASCII '#/.'?), canvas buffer allocation failure, canvas not reaching the display, LVGL init ordering, brightness/setBrightness before/after, the boot-logo loop blocking, an exception/crash in setup() (e.g., beginLvglHelper, renderer.init, draw_buf_create returning null, a NULL pointer), PSRAM not found (instance.begin() spins forever if no PSRAM), or a hardware/flash issue. Trace the exact boot path and identify what could halt it before the logo renders.

7. **Everything else**: any compiler warnings (beyond the benign _floatdidf linker warning), unused variables/functions, dead code, off-by-one errors, integer overflow (e.g., millis() wraparound), signed/unsigned issues, NVS usage correctness, and any file that contradicts the locked specs.

## Output format

Produce a detailed, prioritized review report:
- **CRITICAL** (prevents boot / core function failure / spec violation)
- **HIGH** (functional bug or significant risk)
- **MEDIUM** (correctness/perf concern)
- **LOW** (cleanliness / style)

For each issue: file + line, what's wrong, why it matters, and the concrete fix. End with a short overall assessment: is the project ready to flash and run on the real watch, and what is the single most likely reason it currently boots to a black screen? Be specific and technical. Do NOT modify any files — this is a read-only review.
