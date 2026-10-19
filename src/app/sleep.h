/**
 * Watchful Sleep — auto-sleep + timer/touch-wake power loop (C8).
 *
 * Validated behavior (hardware, 2026-08-06):
 *   - Light sleep + ESP32 timer wake works perfectly (30s loop).
 *   - Touch wake works with a release-delay (TP_INT instant-wake otherwise).
 *   - RTC alarm wake does NOT work — timer wake only.
 *   - Darken/wake display via powerControl(POWER_DISPLAY_BACKLIGHT, false/true).
 *
 * Rules (C8):
 *   - After 10s with no touch, enter light sleep.
 *   - Do NOT sleep while a haptic pattern is running (CPU must drive DRV2605).
 *   - Suspended during edit mode (C7) — caller sets edit_active.
 *   - Timer wake every 30s: display stays OFF; the main loop checks RTC cues
 *     and re-sleeps (haptics-while-asleep).
 *   - Touch wake: display comes ON at 100%.
 */

#ifndef WATCHFUL_SLEEP_H
#define WATCHFUL_SLEEP_H

#include <Arduino.h>   // millis()

// Idle time before auto-sleep (C8).
#define SLEEP_IDLE_MS   10000UL
// Timer-wake period while asleep (validated; the interval engine checks cues
// on each wake).
#define SLEEP_TIMER_US  (30ULL * 1000000ULL)
// Release-delay before entering light sleep (C8/validation: wait for finger
// up + settle, else the low TP_INT line causes instant-wake).
#define RELEASE_DELAY_MS  2000UL
#define RELEASE_SETTLE_MS 50UL

// While a continuous mode (ACTV) runs, the CPU must stay awake to drive the
// motor, but the display isn't needed. The backlight is switched off, and lit
// again for this long after a real touch so the user can navigate.
#define SCREEN_OFF_GRACE_MS 10000UL

class SleepController {
public:
    // Called on every touch (restarts the idle timer).
    void note_touch();

    // Set/clear the edit-mode flag (C7: auto-sleep suspended during edit).
    void set_edit_active(bool active) { editActive_ = active; }

    // True while the watch is in light sleep.
    bool sleeping() const { return sleeping_; }

    // True if the last wake was by touch (display should come on).
    bool woke_by_touch() const { return wokeByTouch_; }

    // True if the most recent update() call actually slept and woke the board.
    // Use this to re-apply the DRV2605 config ONLY after a real power-cycle —
    // NOT every loop iteration (which would abort an in-progress RTP drive).
    bool woke() const { return woke_; }

    // True if update() would enter light sleep THIS call (idle elapsed, no
    // haptic running, not editing). Lets the caller switch to Home before
    // sleeping so the watch always wakes on Home.
    bool will_sleep(bool hapticRunning) const
    {
        if (sleeping_ || editActive_ || hapticRunning) return false;
        return (millis() - lastTouchMs_ >= SLEEP_IDLE_MS);
    }

    // Called each loop while AWAKE. If idle elapsed (and no haptic runs, and
    // not editing), enters light sleep (blocks until wake). Returns:
    //   true  = woke by TOUCH (display on, stay awake)
    //   false = woke by TIMER (display off; caller checks cues, re-sleeps)
    bool update(bool hapticRunning);

    // Screen management for a continuous mode (ACTV) that keeps the CPU awake
    // but doesn't need the display: darken the backlight, and light it again
    // for SCREEN_OFF_GRACE_MS after each real touch (so the user can navigate
    // to the selector) and after the mode ends. Only undoes darkening that IT
    // did, so a timer-wake sleep still keeps the screen dark.
    // `active` = a continuous screen-unneeded mode is running.
    void update_screen_off(bool active);

private:
    uint32_t lastTouchMs_ = 0;
    uint32_t lastRealTouchMs_ = 0;  // last real touch (idle timer is refreshed
                                    // every loop during a cue, so it can't be
                                    // used for the screen-off grace)
    bool editActive_ = false;
    bool sleeping_ = false;
    bool wokeByTouch_ = false;
    bool woke_ = false;       // update() slept + woke this call
    bool displayOn_ = true;   // display backlight state
    bool contScreenOff_ = false;  // WE darkened the screen for a continuous mode
};

#endif // WATCHFUL_SLEEP_H
