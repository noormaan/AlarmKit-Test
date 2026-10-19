/**
 * Watchful — V1 entry point.
 *
 * Boot flow: "WATCHFUL" boot logo (UI Font, centered, 3s) -> Home screen
 * with live clock/date/day from the RTC and live battery % + charging from
 * the PMU. Swipe right opens the Mode Selector (DHYN/ACTV/SLEP/STOP).
 *
 * Uses the Watchful Box renderer (B1) on the LVGL 9.4 canvas.
 */

#include <LilyGoLib.h>
#include <LV_Helper.h>
#include <time.h>

#include "src/ui/renderer.h"
#include "src/ui/screens.h"
#include "src/ui/edit.h"
#include "src/app/app.h"
#include "src/app/input.h"
#include "src/app/modes.h"
#include "src/app/interval.h"
#include "src/app/haptics.h"
#include "src/app/sound.h"
#include "src/app/sleep.h"

static Renderer renderer;
static HomeState homeState;
static ModeState modeState;
static IntervalEngine intervalEngine;
static Haptics haptics;
static Sound sound;
static SleepController sleepCtrl;
static EditController edit;

// SLEP: the mode that was running when SLEP was selected. Phase 1 (first hour)
// keeps that mode running; phase 2 (next 8 h) is silent; then it is restored.
// Elapsed-time based, so it survives light sleep.
#define SLEP_ACTIVE_MIN 60    // 1 h of the inherited mode
#define SLEP_SILENT_MIN 480   // then 8 h of silence
static int slepPrevMode = MODE_STOP;
static int slepStartMinutes = -1;   // minute-of-day, armed on the first update
static int slepPhase = 0;           // 0 = not in SLEP, 1 = inherit, 2 = silent

// The Mode Selector's bottom bar for the current state: the volume bar in sound
// mode, the period bar (DHYN/ACTV step) in vibration mode, and a full-gray
// (functionless) bar for SLEP and STOP. cueMode is the mode driving cues.
static void selector_bar(int cueMode, SelectorBar &bar, int &value)
{
    if (modeState.active() == MODE_SLEP || modeState.active() == MODE_STOP) {
        // SLEP and STOP have no level to show: a full-gray, functionless bar.
        bar = SEL_BAR_GRAY;
        value = 0;
    } else if (modeState.output() == OUTPUT_SND) {
        bar = SEL_BAR_VOLUME;
        value = modeState.volume();
    } else if (cueMode == MODE_ACTV) {
        bar = SEL_BAR_PERIOD;
        value = modeState.actv_step();
    } else {
        bar = SEL_BAR_PERIOD;
        value = modeState.dhy_step();
    }
}

// ACTV is a CONTINUOUS cue that must be started explicitly (DHYN and the silent
// modes need no such kick). Call whenever the cueing mode may have become ACTV:
// mode selection, SLEP entry, and SLEP restore. The engine's mode must already
// be set. Without this, SLEP entered from ACTV silenced it for the whole first
// hour.
static void ensure_actv_cue(int cueMode)
{
    if (cueMode != MODE_ACTV) {
        return;
    }
    if (modeState.output() == OUTPUT_SND) {
        // The step is the silence between rings, counted after the bell.
        sound.set_loop_gap_ms((uint32_t)modeState.actv_step() * 1000UL);
        sound.start(CUE_ACTV);
    } else {
        haptics.set_gap_ms((uint32_t)modeState.actv_step() * 1000UL);
        haptics.start(CUE_ACTV);
    }
}

// Battery read throttle: battery % changes slowly; reading the PMU every
// ~5s is plenty and avoids I2C churn each loop.
#define BATTERY_READ_MS 5000UL

// RTC read throttle: the interval engine only needs minute resolution.
#define RTC_READ_MS 250UL

// Fill HomeData time fields from an RTC time struct (already read).
static void fill_home_time(HomeData &home, const struct tm &timeinfo)
{
    home.hour = timeinfo.tm_hour;
    home.minute = timeinfo.tm_min;
    home.day = timeinfo.tm_mday;
    home.month = timeinfo.tm_mon + 1;
    home.year = 1900 + timeinfo.tm_year;
    // tm_wday: 0=Sun..6=Sat. Our weekday: 0=Mon..6=Sun.
    home.weekday = (timeinfo.tm_wday + 6) % 7;
}

// Read battery % + charging from the PMU.
static void read_battery(HomeData &home)
{
    int pct = instance.pmu.getBatteryPercent();
    if (pct < 0) pct = 0;
    home.battery_pct = pct;
    home.charging = instance.pmu.isCharging();
}

void setup()
{
    Serial.begin(115200);
    delay(200);
    Serial.println("Watchful boot: starting");

    // Initialize the watch (PMU, display, touch, RTC, haptics, ...).
    // NOTE: instance.begin() spins forever if PSRAM is not found — serial
    // above lets us see that state ("ERROR:PSRAM NOT FOUND!").
    instance.begin();
    Serial.printf("PSRAM: %u bytes\n", ESP.getPsramSize());

    // Initialize LVGL and bind it to the display.
    beginLvglHelper(instance);

    // Brightness: locked at 10% (26/255) — device-verified on 2026-08-07.
    // Even at 10% the white text has good contrast, and backlight current
    // scales with duty cycle, so this is a real power win over 100%.
    instance.setBrightness(26);
    Serial.println("Brightness: 10% (locked)");

    // DRV2605 calibration (deep-analysis fix 2026-08-11): the driver ships in
    // open-loop with no calibration, which makes the motor weaken after a few
    // sustained triggers. Calibrate once at boot and switch to closed-loop for
    // constant vibration amplitude.
    haptics.calibrate();

    // Sound output: speaker rail off, I2S TX retuned to the bell format.
    sound.begin();

    // Watchful Box renderer on a 240x240 RGB565 canvas.
    renderer.init();
    if (!renderer.ok()) {
        Serial.println("ERROR: renderer failed to init (black screen likely)");
        while (1) { lv_timer_handler(); delay(10); }   // stay alive, diagnosable
    }
    Serial.println("Renderer OK");
    renderer.clear();
    renderer.flush();
    lv_timer_handler();   // flush() no longer pumps LVGL; push the cleared frame

    // --- Boot logo: "WATCHFUL" centered, UI Font, 3 seconds ---
    int logoX = (50 - 47) / 2;
    int logoY = (50 - 5) / 2;
    renderer.clear();
    renderer.begin_frame();
    renderer.draw_text("WATCHFUL", logoX, logoY);
    renderer.end_frame();
    renderer.flush();

    uint32_t start = millis();
    while (millis() - start < 3000) {
        lv_timer_handler();
        delay(2);
    }
    Serial.println("Boot logo done");

    // Mode starts at DHYN on every boot — the mode is not persisted.
    modeState.init();
    sound.set_volume(modeState.volume());   // in-memory default (50%)

    // Arm the interval engine with the current RTC time.
    struct tm bootTime;
    instance.rtc.getDateTime(&bootTime);
    Serial.printf("RTC at boot: %02d:%02d:%02d %02d-%02d\n",
                  bootTime.tm_hour, bootTime.tm_min, bootTime.tm_sec,
                  bootTime.tm_mday, bootTime.tm_mon + 1);
    intervalEngine.begin(bootTime);
    intervalEngine.set_mode(modeState.active());

    // Home screen: initial draw from RTC + PMU + active mode.
    init_home(homeState);

    HomeData home;
    fill_home_time(home, bootTime);
    read_battery(home);
    home.mode_glyph = MODES[modeState.active()].icon;

    renderer.clear();
    renderer.begin_frame();
    update_home(renderer, home, homeState);
    renderer.end_frame();
    renderer.flush();
    lv_timer_handler();   // push the first Home frame
    Serial.println("Home drawn");
}

void loop()
{
    instance.loop();   // dispatch device events (PMU/sensor/RTC IRQs)

    static uint32_t lastBatteryRead = 0;
    static uint32_t lastRtcRead = 0;
    static Screen screen = SCREEN_HOME;
    static Screen lastScreen = SCREEN_HOME;
    static Input input;
    static bool screenChanged = true;  // force initial draw of current screen

    // --- Read the RTC (throttled) ---
    static struct tm now;
    bool rtcFresh = false;
    if (millis() - lastRtcRead >= RTC_READ_MS) {
        lastRtcRead = millis();
        instance.rtc.getDateTime(&now);
        rtcFresh = true;
    }

    // --- Input: poll touch, handle navigation/edit events ---
    int16_t tapX = -1, tapY = -1;
    InputEvent ev = input.poll(&tapX, &tapY);

    // Any touch (finger down) restarts the auto-sleep idle timer.
    if (input.touching()) {
        sleepCtrl.note_touch();
    }

    bool editing = edit.editing();

    switch (ev) {
    case INPUT_SWIPE_RIGHT:
        if (screen == SCREEN_HOME && !editing) {
            screen = SCREEN_MODE_SELECTOR;
            screenChanged = true;
            input.reset();
        }
        break;
    case INPUT_SWIPE_LEFT:
        if (screen == SCREEN_MODE_SELECTOR && !editing) {
            screen = SCREEN_HOME;
            screenChanged = true;
            input.reset();
        }
        break;
    case INPUT_TAP:
        if (screen == SCREEN_MODE_SELECTOR) {
            // Bottom bar: volume in sound mode, period step (DHYN/ACTV) in
            // vibration mode. Left zone steps down, right zone steps up.
            SelectorBar bar;
            int barValue;
            selector_bar(intervalEngine.mode(), bar, barValue);
            if (bar == SEL_BAR_VOLUME || bar == SEL_BAR_PERIOD) {
                int step = bar_step_for_tap(tapX, tapY);
                if (step != 0) {
                    if (bar == SEL_BAR_VOLUME) {
                        modeState.step_volume(step);
                        sound.set_volume(modeState.volume());
                        Serial.printf("Volume: %d%%\n", modeState.volume());
                    } else if (intervalEngine.mode() == MODE_ACTV) {
                        modeState.step_actv(step);
                        // Takes effect after the trigger/ring now running, on
                        // whichever output is active.
                        haptics.set_gap_ms((uint32_t)modeState.actv_step() * 1000UL);
                        sound.set_loop_gap_ms((uint32_t)modeState.actv_step() * 1000UL);
                        Serial.printf("ACTV step: %d s\n", modeState.actv_step());
                    } else {
                        modeState.step_dhy(step);
                        Serial.printf("DHYN step: %d min\n", modeState.dhy_step());
                    }
                    screenChanged = true;   // redraw the bar
                    break;
                }
            }

            // Tap a row to select it; tap the ALREADY-SELECTED row to toggle
            // that mode's output between vibration (filled box) and sound
            // (filled circle).
            int m = mode_row_for_tap(tapY);
            if (m >= 0 && m < WATCHFUL_NUM_MODES) {
                bool changed = false;
                if (m == modeState.active()) {
                    // STOP and SLEP have nothing of their own to output, so
                    // only the alerting modes toggle. Re-tapping SLEP while it
                    // runs is deliberately a no-op — it must not disturb the
                    // inherited cue.
                    if (m == MODE_DHYN || m == MODE_ACTV) {
                        modeState.toggle_output();
                        changed = true;
                    }
                } else if (m == MODE_SLEP) {
                    // SLEP inherits the current state (output + period step) and
                    // keeps the previous mode running through its first hour.
                    slepPrevMode = modeState.active();
                    modeState.set(MODE_SLEP, false);        // keep the output
                    intervalEngine.set_mode(slepPrevMode);  // fresh timer
                    slepStartMinutes = -1;                  // armed on first update
                    slepPhase = 1;
                    changed = true;
                } else {
                    modeState.set(m);             // selecting resets to vibration
                    intervalEngine.set_mode(m);   // ACTV starts its countdown
                    slepPhase = 0;                // leaving SLEP by hand
                    changed = true;
                }
                if (changed) {
                    // The mode switch / output change cuts any running pattern,
                    // then restarts ACTV if it is (now) the cueing mode — which
                    // also covers entering SLEP from ACTV.
                    haptics.stop();
                    sound.stop();
                    ensure_actv_cue(intervalEngine.mode());
                    screenChanged = true;      // redraw indicators
                }
            }
        } else {
            // Home: edit-mode interactions or haptics stop.
            if (editing) {
                // Char select/increment or triple-tap-outside save+exit.
                int prevRegion = edit.region();
                int prevSel = edit.selected();
                if (edit.on_home_tap(tapX, tapY)) {
                    screenChanged = true;
                    input.reset();
                    // If the selection MOVED, the old char's highlight must
                    // be cleared — force a full Home redraw next frame.
                    if (edit.editing() &&
                        (edit.region() != prevRegion || edit.selected() != prevSel)) {
                        screenChanged = true;
                        init_home(homeState);
                    }
                }
            } else {
                // Not editing: a tap stops a running alert pattern (C3) —
                // EXCEPT in ACTV, which runs to its 60:00 window and is only
                // ended by a mode change (or ACTV expiry).
                if (intervalEngine.mode() != MODE_ACTV) {
                    haptics.stop();
                    sound.stop();
                }
                // Track taps for triple-tap edit entry (edit controller).
                if (edit.on_home_tap(tapX, tapY)) {
                    screenChanged = true;
                    input.reset();
                }
            }
        }
        break;
    default:
        break;
    }

    // Refresh `editing` after tap handling (may have just entered/exited).
    editing = edit.editing();

    // --- SLEP timeline (elapsed-time, so it survives light sleep) ---
    // Phase 1: the inherited mode keeps running. Phase 2: silent. Then restore.
    if (modeState.active() == MODE_SLEP) {
        int nowMin = now.tm_hour * 60 + now.tm_min;
        if (slepStartMinutes < 0) {
            slepStartMinutes = nowMin;   // armed
        } else {
            int elapsed = nowMin - slepStartMinutes;
            if (elapsed < 0) elapsed += 24 * 60;   // crossed midnight
            if (elapsed >= SLEP_ACTIVE_MIN + SLEP_SILENT_MIN) {
                // Sleep is over: restore the mode that was running.
                slepPhase = 0;
                slepStartMinutes = -1;
                modeState.set(slepPrevMode, false);   // keep the inherited output
                intervalEngine.set_mode(slepPrevMode);
                haptics.stop();
                sound.stop();
                ensure_actv_cue(slepPrevMode);        // ACTV must be re-kicked
                screenChanged = true;
                Serial.printf("SLEP over -> mode %d\n", slepPrevMode);
            } else if (elapsed >= SLEP_ACTIVE_MIN && slepPhase != 2) {
                // Silent 8 h: stop the cues (the engine goes to STOP).
                slepPhase = 2;
                intervalEngine.set_mode(MODE_STOP);
                haptics.stop();
                sound.stop();
                screenChanged = true;
                Serial.println("SLEP: silent phase");
            }
        }
    }

    // --- Interval engine: check for haptic cues at minute boundaries ---
    // Modes keep firing while edit mode is active.
    if (rtcFresh) {
        bool timedModeExpired = false;
        CueType cue = intervalEngine.update(now, modeState.dhy_step(),
                                            &timedModeExpired);
        if (timedModeExpired && modeState.active() != MODE_SLEP) {
            // ACTV (60:00) elapsed -> return to DHYN.
            // When SLEP is running the inherited hour is ending anyway — SLEP's
            // own timeline takes over from here (its silent phase starts at the
            // same 60-minute mark), so leave the mode alone.
            modeState.set(MODE_DHYN);
            intervalEngine.set_mode(MODE_DHYN);
            haptics.stop();
            sound.stop();
            screenChanged = true;   // update Home mode indicator
            Serial.println("ACTV expired -> DHYN");
        }
        if (cue != CUE_NONE) {
            // Alert on the mode's chosen output channel.
            if (modeState.output() == OUTPUT_SND) {
                sound.start(cue);
            } else {
                haptics.start(cue);
            }
            Serial.printf("Cue: %d at %02d:%02d\n", (int)cue, now.tm_hour, now.tm_min);
        }
    }

    // Advance the running alert patterns (non-blocking).
    haptics.update();
    sound.update();

    // --- Render the current screen ---
    // A screen change forces a full redraw of the target screen so no stale
    // canvas from the previous screen is left on the display.
    //
    // Before the watch falls asleep, switch back to the Home screen so it
    // ALWAYS wakes on Home regardless of which screen it slept on (future
    // screens included). Done here, before drawing, so the last frame shown
    // before the display powers off is Home.
    if (sleepCtrl.will_sleep(haptics.active() || sound.active()) && screen != SCREEN_HOME) {
        screen = SCREEN_HOME;
        screenChanged = true;
    }
    if (screen != lastScreen) {
        screenChanged = true;
        lastScreen = screen;
    }

    renderer.begin_frame();

    if (screen == SCREEN_HOME) {
        // The clock always reflects the live RTC (edit mode included): there
        // is no frozen edit snapshot, so time never stalls.
        HomeData home;
        fill_home_time(home, now);
        // The indicator shows the mode actually running: during SLEP's first
        // hour that is the inherited previous mode; in its silent phase it is
        // SLEP ('%') itself.
        int iconMode = (modeState.active() == MODE_SLEP && slepPhase == 1)
                       ? slepPrevMode : modeState.active();
        home.mode_glyph = MODES[iconMode].icon;

        // Throttle PMU battery reads to avoid I2C churn every loop.
        if (millis() - lastBatteryRead >= BATTERY_READ_MS) {
            lastBatteryRead = millis();
            read_battery(home);
        } else {
            // Keep last known battery values.
            home.battery_pct = homeState.last_battery >= 0 ? homeState.last_battery : 0;
            home.charging = homeState.last_charging;
        }

        bool changed;
        if (screenChanged) {
            // Full redraw (returned from Mode Selector / woke from sleep):
            // reset the incremental state so the whole Home is drawn fresh.
            init_home(homeState);
            renderer.clear();
            changed = update_home(renderer, home, homeState);
            if (editing && edit.selected() >= 0) {
                // Redraw the selected char with the edit highlight on top.
                draw_home_char_highlight(renderer, home, edit.region(),
                                         edit.selected(), true);
                changed = true;
            }
        } else {
            changed = update_home(renderer, home, homeState);
            if (editing && edit.selected() >= 0) {
                // Keep the selected char highlighted (incremental draws may
                // have overwritten it when the value changed).
                draw_home_char_highlight(renderer, home, edit.region(),
                                         edit.selected(), true);
                changed = true;
            }
        }
        screenChanged = screenChanged || changed;
    } else {
        // Mode Selector (C2): always full redraw when it needs drawing.
        if (screenChanged) {
            renderer.clear();
            SelectorBar bar;
            int barValue;
            selector_bar(intervalEngine.mode(), bar, barValue);
            draw_mode_selector(renderer, modeState.active(),
                               modeState.output() == OUTPUT_SND, bar, barValue);
        }
    }

    renderer.end_frame();
    if (screenChanged) {
        renderer.flush();
    }
    screenChanged = false;

    // ACTV keeps the CPU awake to drive the motor for the whole session, but
    // the display isn't needed: darken the backlight while it runs (re-lit for
    // a grace period after each touch, and when the mode ends). This is the
    // only power saving available for ACTV — it can't sleep, or the vibration
    // would stop.
    sleepCtrl.update_screen_off(intervalEngine.mode() == MODE_ACTV);

    // Auto-sleep: 10s idle -> light sleep (timer + touch wake). Not while a
    // haptic pattern runs or during edit mode (C7).
    sleepCtrl.set_edit_active(editing);
    if (sleepCtrl.will_sleep(haptics.active() || sound.active())) {
        // The watch is about to sleep. Push the last frame (Home — see the
        // will_sleep switch above) to the display NOW, before light sleep
        // halts the CPU. Otherwise the GRAM still holds the previous screen
        // (e.g. Mode Selector) and flashes for a moment when the backlight
        // comes back on wake. lv_timer_handler() here flushes the canvas to
        // the panel so the sleeping screen is Home.
        lv_timer_handler();
    }
    bool wokeByTouch = sleepCtrl.update(haptics.active() || sound.active());
    // Only re-apply the DRV2605 config when we ACTUALLY woke from sleep (the
    // haptic rail was power-cycled, so its registers reset). Calling this
    // every loop iteration would write MODE=0x00 ~50x/sec and abort an
    // in-progress RTP drive.
    if (sleepCtrl.woke()) {
        haptics.apply_calibration();
    }
    if (wokeByTouch) {
        // Touch wake: the display was off. The watch sleeps on Home (see the
        // will_sleep switch above), so force a full redraw of Home.
        screen = SCREEN_HOME;
        lastScreen = SCREEN_HOME;
        screenChanged = true;
        input.reset();
    }

    lv_timer_handler();
    // Keep the loop tight while audio plays so the I2S DMA ring stays fed
    // (the streaming write is the pacing; a 20ms idle delay would underrun it).
    delay(sound.active() ? 1 : 20);
}
