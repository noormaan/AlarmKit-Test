/**
 * Watchful Interval Engine — implementation.
 */

#include "interval.h"

#include "modes.h"

void IntervalEngine::begin(const struct tm &t)
{
    // Arm the engine. lastMinute_ = previous minute so a cue at the exact
    // boot minute (e.g. boot at :05 with GNRL active) fires immediately.
    lastMinute_ = (t.tm_min + 59) % 60;
    stopTimerRunning_ = false;
    timedDurationMinutes_ = 0;
}

void IntervalEngine::set_mode(int mode)
{
    mode_ = mode;
    if (mode == MODE_STOP) {
        // STOP's 60:00 countdown starts at the moment STOP is activated.
        stopStartMinutes_ = -1;   // set on first update() with current time
        stopTimerRunning_ = true;
        timedDurationMinutes_ = STOP_DURATION_S / 60;
    } else if (mode == MODE_ACTV) {
        // ACTV's 30:00 countdown starts at the moment ACTV is activated.
        stopStartMinutes_ = -1;   // set on first update() with current time
        stopTimerRunning_ = true;
        timedDurationMinutes_ = ACTV_DURATION_S / 60;
    } else {
        stopTimerRunning_ = false;
        timedDurationMinutes_ = 0;
    }
}

// True if `minute` is a GNRL quarter-hour mark (:00/:15/:30/:45).
static bool is_quarter_hour(int minute)
{
    return (minute % 15) == 0;
}

// True if `minute` is a GNRL 5-min tick (:05/:10/:20/:25/:35/:40/:50/:55).
static bool is_tick(int minute)
{
    switch (minute) {
    case 5: case 10: case 20: case 25:
    case 35: case 40: case 50: case 55:
        return true;
    default:
        return false;
    }
}

CueType IntervalEngine::update(const struct tm &t, bool *stopExpired)
{
    if (stopExpired) *stopExpired = false;

    // Timed modes (STOP, ACTV): count the countdown by ELAPSED time
    // (minute-of-day), so gaps across light sleep / timer wakes don't
    // under-count. On expiry, tell the app to return to GNRL.
    if (stopTimerRunning_) {
        int nowMinutes = day_minutes(t);
        if (stopStartMinutes_ < 0) {
            stopStartMinutes_ = nowMinutes;
        } else {
            int elapsed = nowMinutes - stopStartMinutes_;
            if (elapsed < 0) elapsed += 24 * 60;   // crossed midnight
            if (elapsed >= timedDurationMinutes_) {
                if (stopExpired) *stopExpired = true;
                stopTimerRunning_ = false;
            }
        }
        lastMinute_ = t.tm_min;
        return CUE_NONE;
    }

    // Minute boundary detection: fire a cue only when the minute changes.
    if (t.tm_min != lastMinute_) {
        lastMinute_ = t.tm_min;

        if (mode_ == MODE_DHYN) {
            // Every minute boundary.
            return CUE_DHYN;
        }

        // GNRL.
        if (is_quarter_hour(t.tm_min)) {
            return CUE_GNRL_15MIN;   // :00/:15/:30/:45 -> 3s/1s
        }
        if (is_tick(t.tm_min)) {
            return CUE_GNRL_5MIN;    // :05/:10/:20/:25/:35/:40/:50/:55 -> 2s/1s
        }
    }

    return CUE_NONE;
}
