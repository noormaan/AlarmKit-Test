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

        // GNRL: 10 triggers at every 5-min mark (:00,:05,...,:55) — 12 per
        // hour, uniform. (15-min emphasis removed.)
        if ((t.tm_min % 5) == 0) {
            return CUE_GNRL_5MIN;
        }
    }

    return CUE_NONE;
}
