/**
 * Watchful Interval Engine — implementation.
 */

#include "interval.h"

#include "modes.h"

void IntervalEngine::begin(const struct tm &t)
{
    // Arm the engine. lastMinute_ = previous minute so a cue at the exact
    // boot minute (e.g. boot at :05 with DHYN active) fires immediately.
    lastMinute_ = (t.tm_min + 59) % 60;
    timedModeRunning_ = false;
    timedDurationMinutes_ = 0;
}

void IntervalEngine::set_mode(int mode)
{
    mode_ = mode;
    if (mode == MODE_ACTV) {
        // ACTV's 60:00 countdown starts the moment ACTV is activated.
        timedModeStartMinutes_ = -1;   // set on first update() with current time
        timedModeRunning_ = true;
        timedDurationMinutes_ = ACTV_DURATION_S / 60;
    } else {
        // STOP (and the untimed modes) have no countdown: STOP stays selected
        // until the user switches mode — only a reboot resets it (to STOP).
        timedModeRunning_ = false;
        timedDurationMinutes_ = 0;
    }
}

CueType IntervalEngine::update(const struct tm &t, int dhyStepMin, bool *timedModeExpired)
{
    if (timedModeExpired) *timedModeExpired = false;

    // ACTV's countdown: count by ELAPSED time (minute-of-day), so gaps across
    // light sleep / timer wakes don't under-count. On expiry, tell the app to
    // switch to STOP. (STOP has no countdown — it stays selected.)
    if (timedModeRunning_) {
        int nowMinutes = day_minutes(t);
        if (timedModeStartMinutes_ < 0) {
            timedModeStartMinutes_ = nowMinutes;
        } else {
            int elapsed = nowMinutes - timedModeStartMinutes_;
            if (elapsed < 0) elapsed += 24 * 60;   // crossed midnight
            if (elapsed >= timedDurationMinutes_) {
                if (timedModeExpired) *timedModeExpired = true;
                timedModeRunning_ = false;
            }
        }
        lastMinute_ = t.tm_min;
        return CUE_NONE;
    }

    // Minute boundary detection: fire a cue only when the minute changes.
    if (t.tm_min != lastMinute_) {
        lastMinute_ = t.tm_min;

        if (mode_ == MODE_DHYN) {
            // DHYN fires on minute marks that are multiples of its period step
            // (step 1 -> every minute, the original behaviour).
            int step = dhyStepMin < PERIOD_STEP_MIN ? PERIOD_STEP_MIN : dhyStepMin;
            if ((t.tm_min % step) == 0) {
                return CUE_DHYN;
            }
        }
        // STOP, SLEP (silent phase) and ACTV never cue from here.
    }

    return CUE_NONE;
}
