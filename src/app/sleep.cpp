/**
 * Watchful Sleep — implementation.
 */

#include "sleep.h"

#include <LilyGoLib.h>
#include <esp_sleep.h>

// Touch interrupt pin (TP_INT = GPIO 16) for touch wake — verified in
// pins_arduino.h (lilygo_twatch_s3).
#define TP_INT_PIN 16

void SleepController::note_touch()
{
    lastTouchMs_ = millis();
    lastRealTouchMs_ = millis();
    // A touch while the display is off (e.g., timer-wake period) should
    // bring the display back to 100%.
    if (!sleeping_ && !displayOn_) {
        instance.powerControl(POWER_DISPLAY_BACKLIGHT, true);
        displayOn_ = true;
    }
}

void SleepController::update_screen_off(bool active)
{
    if (sleeping_) return;   // a real sleep owns the backlight

    // A cue refreshes the idle timer every loop, so use the last REAL touch
    // for the grace window.
    bool touchedRecently = (millis() - lastRealTouchMs_ < SCREEN_OFF_GRACE_MS);

    if (active && !touchedRecently) {
        // ACTV: the CPU must stay awake to drive the motor, but the display
        // isn't needed. Darken it (the backlight rail is what draws power).
        if (displayOn_) {
            instance.powerControl(POWER_DISPLAY_BACKLIGHT, false);
            displayOn_ = false;
        }
        contScreenOff_ = true;
    } else if (contScreenOff_ && (!active || touchedRecently)) {
        // The mode ended, or the user interacted: undo OUR darkening. (A
        // timer-wake sleep leaves contScreenOff_ false, so its dark screen is
        // left alone.)
        if (!displayOn_) {
            instance.powerControl(POWER_DISPLAY_BACKLIGHT, true);
            displayOn_ = true;
        }
        contScreenOff_ = false;
    }
}

bool SleepController::update(bool hapticRunning)
{
    woke_ = false;
    if (sleeping_) return false;

    // Don't sleep while editing, while a haptic runs, or before idle elapses.
    if (editActive_ || hapticRunning) {
        lastTouchMs_ = millis();   // keep idle timer fresh during activity
        return false;
    }
    if (millis() - lastTouchMs_ < SLEEP_IDLE_MS) {
        return false;
    }

    // --- Enter light sleep (validated pattern: timer + touch wake) ---
    sleeping_ = true;
    wokeByTouch_ = false;

    // Darken the display.
    instance.powerControl(POWER_DISPLAY_BACKLIGHT, false);
    displayOn_ = false;

    // Power down the haptic driver rail (BLDO2) before sleep, matching
    // LilyGoLib::lightSleep(). Without this, the DRV2605 can be left in an
    // inconsistent state across light sleep and silently ignore later I2C
    // waveform/GO writes — the motor stops responding after the first sleep.
    instance.powerControl(POWER_HAPTIC_DRIVER, false);

    // Release-delay (C8/validation): wait until the finger is actually up and
    // the touch line is high before sleeping, else TP_INT being low causes
    // instant-wake (screen blink). The validated pattern is release + ~2s.
    int16_t x = -1, y = -1;
    uint32_t releaseWaitStart = millis();
    while (millis() - releaseWaitStart < RELEASE_DELAY_MS) {
        if (instance.getPoint(&x, &y, 1) == 0) {
            // Finger up: delay a little more so the line settles, then sleep.
            delay(RELEASE_SETTLE_MS);
            break;
        }
        delay(20);
    }

    // Wake sources: timer (periodic cue check) + touch (user wake).
    esp_sleep_enable_timer_wakeup(SLEEP_TIMER_US);
    esp_sleep_enable_ext1_wakeup_io((1ULL << TP_INT_PIN), ESP_EXT1_WAKEUP_ANY_LOW);
    esp_light_sleep_start();

    // --- Woke up ---
    esp_sleep_wakeup_cause_t cause = esp_sleep_get_wakeup_cause();
    sleeping_ = false;
    woke_ = true;   // signal the caller that the DRV2605 was power-cycled

    // Re-enable the haptic driver rail and restore its mode. Power-cycling
    // the DRV2605 resets its registers (mode, library, waveform), so re-assert
    // INTTRIG mode + library 1 so subsequent fire() calls work.
    instance.powerControl(POWER_HAPTIC_DRIVER, true);
    instance.drv.setMode(SensorDRV2605::MODE_INTTRIG);
    instance.drv.selectLibrary(1);

    if (cause == ESP_SLEEP_WAKEUP_EXT1) {
        // Touch woke us: display ON, stay awake.
        wokeByTouch_ = true;
        instance.powerControl(POWER_DISPLAY_BACKLIGHT, true);
        displayOn_ = true;
        lastTouchMs_ = millis();
        return true;
    }

    // Timer woke us: keep the display OFF. The caller checks RTC cues and
    // will re-sleep (update() called again). Don't reset lastTouchMs_ — we
    // want to re-sleep quickly; the caller may note_touch() if a cue fired.
    return false;
}
