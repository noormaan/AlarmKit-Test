/**
 * Watchful — V1 entry point.
 *
 * Boot flow: "WATCHFUL" boot logo (UI Font, centered, 3s) -> Home screen
 * with live clock/date/day from the RTC and live battery % + charging from
 * the PMU. Swipe right opens the Mode Selector (GNRL/DHYN/ACTV/STOP).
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

// The mode the user actually chose, vs. the effective mode (which quiet hours
// force to STOP). Quiet hours restore this when they end, so a deliberate STOP
// stays stopped until the user picks another mode. Reset to GNRL on boot (the
// mode is never persisted).
static int userMode = MODE_GNRL;
static int quietPrevMode = MODE_GNRL;

// Quiet hours: no haptics from 00:00 to 08:00 (all modes suppressed).
// tm_hour < 8 covers 00:00-07:59; the block lifts at 08:00:00.
#define QUIET_HOURS_END 8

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

    // Mode starts at GNRL on every boot (mode is not persisted).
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
    // Boot during quiet hours (00:00-08:00): force STOP so no haptics fire.
    // (Charging no longer blocks modes — see the quiet-hours block in loop().)
    if (bootTime.tm_hour < QUIET_HOURS_END) {
        modeState.set(MODE_STOP);
        intervalEngine.set_mode(MODE_STOP);
    }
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
    // Quiet hours (00:00-08:00): no haptics, all modes suppressed.
    bool quiet = (now.tm_hour < QUIET_HOURS_END);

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
            // Mode Selector: the volume bar (bottom two rows) is present only
            // while the active mode alerts by sound. Tapping its left end steps
            // the volume down 10%, the right end steps it up 10%.
            if (modeState.output() == OUTPUT_SND) {
                int step = volume_step_for_tap(tapX, tapY);
                if (step != 0) {
                    modeState.step_volume(step);
                    sound.set_volume(modeState.volume());
                    screenChanged = true;   // redraw the bar
                    Serial.printf("Volume: %d%%\n", modeState.volume());
                    break;
                }
            }

            // Tap a row to select it; tap the ALREADY-SELECTED row to toggle
            // that mode's output between vibration (filled box) and sound
            // (filled circle).
            int m = mode_row_for_tap(tapY);
            if (m >= 0 && m < WATCHFUL_NUM_MODES) {
                userMode = m;   // remember the user's choice (quiet hours restore it)
                if (m == modeState.active()) {
                    // STOP has nothing to output, so only alerting modes toggle.
                    if (m != MODE_STOP) {
                        modeState.toggle_output();
                    }
                } else {
                    modeState.set(m);             // selecting resets to vibration
                    intervalEngine.set_mode(m);   // STOP/ACTV start their countdown
                }
                // The mode switch / output change cuts any running pattern (C3).
                haptics.stop();
                sound.stop();
                if (modeState.active() == MODE_ACTV) {
                    // ACTV runs CONTINUOUSLY from the moment it's selected
                    // (not gated on a minute boundary), on the chosen output.
                    if (modeState.output() == OUTPUT_SND) {
                        sound.start(CUE_ACTV);
                    } else {
                        haptics.start(CUE_ACTV);
                    }
                }
                screenChanged = true;          // redraw indicators
                // During quiet hours the chosen mode is overridden to STOP;
                // it takes effect when quiet hours end.
                if (quiet) {
                    modeState.set(MODE_STOP);
                    intervalEngine.set_mode(MODE_STOP);
                    haptics.stop();
                    sound.stop();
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
                // Not editing: tap stops any running alert pattern (C3).
                haptics.stop();
                sound.stop();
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

    // --- Quiet hours enforcement (edge-triggered) ---
    // During quiet hours the effective mode is forced to STOP and the
    // interval engine is NOT run (see below), so no cues can fire regardless
    // of countdown state. Charging does NOT block modes.
    static bool quietActive = false;
    if (quiet && !quietActive) {
        quietActive = true;
        // Remember the user's chosen mode, so it can be restored when quiet
        // hours end (a deliberate STOP must stay stopped).
        quietPrevMode = userMode;
        modeState.set(MODE_STOP);
        intervalEngine.set_mode(MODE_STOP);
        haptics.stop();
        sound.stop();
        screenChanged = true;
        Serial.println("Quiet hours: forced STOP");
    } else if (!quiet && quietActive) {
        quietActive = false;
        // Restore the user's chosen mode rather than always resetting to GNRL.
        modeState.set(quietPrevMode);
        intervalEngine.set_mode(quietPrevMode);
        haptics.stop();
        sound.stop();
        if (quietPrevMode == MODE_ACTV) {
            // ACTV runs continuously from activation, on the chosen output.
            if (modeState.output() == OUTPUT_SND) {
                sound.start(CUE_ACTV);
            } else {
                haptics.start(CUE_ACTV);
            }
        }
        screenChanged = true;
        Serial.printf("Quiet hours over: mode %d\n", quietPrevMode);
    }

    // --- Interval engine: check for haptic cues at minute boundaries ---
    // Modes keep firing while edit mode is active.
    // Skipped entirely during quiet hours so no cue can fire.
    if (rtcFresh && !quiet) {
        bool timedModeExpired = false;
        CueType cue = intervalEngine.update(now, &timedModeExpired);
        if (timedModeExpired) {
            // ACTV (30:00) elapsed -> auto-return to GNRL. (STOP has no timer:
            // it stays selected until the user switches mode.)
            userMode = MODE_GNRL;
            modeState.set(MODE_GNRL);
            intervalEngine.set_mode(MODE_GNRL);
            haptics.stop();
            sound.stop();
            screenChanged = true;   // update Home mode indicator
            Serial.println("ACTV expired -> GNRL");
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
        home.mode_glyph = MODES[modeState.active()].icon;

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
            draw_mode_selector(renderer, modeState.active(),
                               modeState.output() == OUTPUT_SND,
                               modeState.volume());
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
    sleepCtrl.update_screen_off(modeState.active() == MODE_ACTV);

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
