/**
 * Watchful — V1 entry point.
 *
 * Boot flow: black screen -> "WATCHFUL" boot logo (UI Font, centered, 3s)
 * -> Home screen with live clock/date/day from the RTC (Phase 4) and
 *    live battery % + charging from the PMU (Phase 5).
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
#include "src/app/sleep.h"

static Renderer renderer;
static HomeState homeState;
static ModeState modeState;
static IntervalEngine intervalEngine;
static Haptics haptics;
static SleepController sleepCtrl;
static EditController edit;

// Battery read throttle: battery % changes slowly; reading the PMU every
// ~5s is plenty and avoids I2C churn each loop.
#define BATTERY_READ_MS 5000UL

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

    // Initialize the watch (PMU, display, touch, RTC, haptics, ...).
    instance.begin();

    // Initialize LVGL and bind it to the display.
    beginLvglHelper(instance);

    // Full brightness.
    instance.setBrightness(DEVICE_MAX_BRIGHTNESS_LEVEL);

    // Watchful Box renderer on a 240x240 RGB565 canvas.
    renderer.init();
    renderer.clear();
    renderer.flush();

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

    // Load persisted active mode (STOP resets to GNRL on boot, per C3).
    modeState.init();

    // Arm the interval engine with the current RTC time.
    struct tm bootTime;
    instance.rtc.getDateTime(&bootTime);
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
}

void loop()
{
    static uint32_t lastBatteryRead = 0;
    static Screen screen = SCREEN_HOME;
    static Input input;
    static bool screenChanged = true;  // force initial draw of current screen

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
            // Mode Selector: tap a mode row to select it.
            int m = mode_row_for_tap(tapY);
            if (m >= 0 && m < WATCHFUL_NUM_MODES) {
                modeState.set(m);
                intervalEngine.set_mode(m);   // STOP starts its 60-min countdown
                haptics.stop();               // mode switch cuts any pattern (C3)
                screenChanged = true;          // redraw indicators
            }
        } else {
            // Home: edit-mode interactions or haptics stop.
            if (editing) {
                // Triple-tap entry / char-select / save-exit.
                if (edit.on_home_tap(tapX, tapY)) {
                    screenChanged = true;
                    input.reset();
                }
            } else {
                // Not editing: tap stops any running haptic pattern (C3).
                haptics.stop();
                // Track taps for triple-tap edit entry (edit controller).
                edit.on_home_tap(tapX, tapY);
            }
        }
        break;
    default:
        break;
    }

    // While touching in edit mode, feed the drag-down for value rotation.
    if (editing && input.touching()) {
        int dy = 0;
        input.drag_delta(nullptr, &dy);
        if (edit.on_drag_down(dy)) {
            screenChanged = true;   // edited value changed -> redraw
        }
    }
    // Refresh `editing` after tap handling (may have just entered/exited).
    editing = edit.editing();

    // --- Interval engine: check for haptic cues at minute boundaries ---
    // (C7: the interval/haptic engine pauses while editing.)
    struct tm now;
    instance.rtc.getDateTime(&now);
    if (!editing) {
        bool stopExpired = false;
        CueType cue = intervalEngine.update(now, &stopExpired);
        if (stopExpired) {
            // STOP's 60:00 elapsed -> auto-return to GNRL (C3).
            modeState.set(MODE_GNRL);
            intervalEngine.set_mode(MODE_GNRL);
            haptics.stop();
            screenChanged = true;   // update Home mode indicator
            Serial.println("STOP expired -> GNRL");
        }
        if (cue != CUE_NONE) {
            haptics.start(cue);
            Serial.printf("Cue: %d at %02d:%02d\n", (int)cue, now.tm_hour, now.tm_min);
        }
    }

    // Advance the running haptic pattern (non-blocking).
    haptics.update();

    // --- Render the current screen ---
    renderer.begin_frame();

    if (screen == SCREEN_HOME) {
        // While editing, show the edited values; otherwise the RTC time.
        HomeData home;
        if (editing) {
            home.hour = edit.edit_hour;
            home.minute = edit.edit_min;
            home.day = edit.edit_day;
            home.month = edit.edit_month;
            home.year = edit.edit_year;
            home.weekday = edit.edit_weekday;
        } else {
            fill_home_time(home, now);
        }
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

        bool changed = update_home(renderer, home, homeState);
        screenChanged = screenChanged || changed;
    } else {
        // Mode Selector (C2).
        if (screenChanged) {
            renderer.clear();
            draw_mode_selector(renderer, modeState.active());
        }
    }

    renderer.end_frame();
    if (screenChanged) {
        renderer.flush();
    }
    screenChanged = false;

    // Auto-sleep: 10s idle -> light sleep (timer + touch wake). Not while a
    // haptic pattern runs or during edit mode (C7).
    sleepCtrl.set_edit_active(editing);
    bool wokeByTouch = sleepCtrl.update(haptics.active());
    if (wokeByTouch) {
        // Touch wake: redraw the current screen (display was off).
        screenChanged = true;
        input.reset();
    }

    lv_timer_handler();
    delay(20);
}
