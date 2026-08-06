/**
 * Watchful Interval Engine — implementation.
 */

#include "interval.h"

#include "modes.h"

void IntervalEngine::begin(const struct tm &t)
{
    lastMinute_ = t.tm_min;
    stopTimerRunning_ = false;
    stopMinutes_ = 0;
}

void IntervalEngine::set_mode(int mode)
{
    mode_ = mode;
    if (mode == MODE_STOP) {
        stopMinutes_ = 0;
        stopTimerRunning_ = true;
    } else {
        stopTimerRunning_ = false;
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

    // STOP: count the countdown, no cues.
    if (mode_ == MODE_STOP) {
        if (stopTimerRunning_ && t.tm_min != lastMinute_) {
            // A minute boundary crossed while STOP is active.
            stopMinutes_++;
            if (stopMinutes_ >= STOP_DURATION_S / 60) {
                // 60:00 elapsed -> return to GNRL.
                if (stopExpired) *stopExpired = true;
                stopTimerRunning_ = false;
                lastMinute_ = t.tm_min;
                return CUE_NONE;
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
            return CUE_GNRL_15MIN;   // :00/:15/:30/:45 -> 2s/2s
        }
        if (is_tick(t.tm_min)) {
            return CUE_GNRL_5MIN;    // :05/:10/:20/:25/:35/:40/:50/:55 -> 1s/1s
        }
    }

    return CUE_NONE;
}
