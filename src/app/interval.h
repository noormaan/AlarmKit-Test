/**
 * Watchful Interval Engine — time-based cue scheduling (C3).
 *
 * Polled each loop with the current RTC time. It detects minute boundaries and
 * decides, per the active mode, whether a cue is due NOW and what pattern it
 * needs. The haptics driver consumes the cue.
 *
 * Schedule (trigger-count model 2026-08-11; GNRL removed 2026-10):
 *   DHYN: every N minute marks (N = the DHYN period step, 1..10) -> 3 triggers.
 *   ACTV: continuous trigger loop (haptics started on selection); auto-returns
 *         to STOP after 60:00.
 *   SLEP: not run by this engine. The app keeps the PREVIOUS mode running for
 *         1 h, then sets this engine to STOP for 8 h, then restores the
 *         previous mode (see Watchful.ino).
 *   STOP: no cues; has NO timeout — it stays selected until the user switches
 *         mode (a reboot still starts in STOP; the mode is not persisted).
 *
 * ACTV's auto-return is driven from here: it tracks when the mode was
 * activated and, after its duration, tells the app to switch to STOP.
 */

#ifndef WATCHFUL_INTERVAL_H
#define WATCHFUL_INTERVAL_H

#include <time.h>

// The haptic cue a mode needs right now.
enum CueType {
    CUE_NONE = 0,
    CUE_DHYN,         // 3 triggers, once per DHYN period
    CUE_ACTV,         // continuous trigger loop
};

// ACTV runs for 60:00 from activation, then the app switches to STOP.
// (Was 30:00 until 2026-10.)
#define ACTV_DURATION_S 3600

class IntervalEngine {
public:
    // Call once with the current RTC time to arm the engine (records the
    // current minute so the first boundary after boot triggers correctly).
    void begin(const struct tm &t);

    // Set the active mode (called on mode switch / ACTV auto-return).
    void set_mode(int mode);

    // The mode the engine is currently driving cues for (used by the UI to
    // pick the mode indicator and the period bar).
    int mode() const { return mode_; }

    // Call each loop with the current RTC time. dhyStepMin is the DHYN period
    // step (minutes between cues, 1..10), read live so a step change applies
    // at the next period. Returns a cue if one is due at this minute boundary;
    // also runs the ACTV countdown and sets timedModeExpired when it elapses
    // (the caller switches to STOP).
    CueType update(const struct tm &t, int dhyStepMin, bool *timedModeExpired);

private:
    // Total minutes in a day (for the elapsed-time calculation).
    static int day_minutes(const struct tm &t)
    {
        return t.tm_hour * 60 + t.tm_min;
    }

    int mode_ = 0;            // mode being driven (WatchMode)
    int lastMinute_ = -1;     // last seen minute (for boundary detection)
    int timedModeStartMinutes_ = 0;  // minute-of-day when ACTV started
    bool timedModeRunning_ = false;  // ACTV's countdown is running
    int timedDurationMinutes_ = 0;   // ACTV's duration (minutes)
};

#endif // WATCHFUL_INTERVAL_H
