/**
 * Watchful Interval Engine — time-based cue scheduling (C3).
 *
 * Polled each loop with the current RTC time. It detects minute boundaries
 * and decides, per the active mode, whether a haptic cue is due NOW and what
 * pattern it needs. The haptics driver (Phase 10) consumes the cue.
 *
 * Schedule (C3; trigger-count model 2026-08-11):
 *   GNRL: cue at every 5-min mark (:00,:05,...,:55) — 12 per hour, uniform
 *         (15-min emphasis removed). Cue = 10 haptic triggers.
 *   DHYN: every minute boundary -> cue = 3 haptic triggers.
 *   ACTV: continuous trigger loop (haptics started on selection); auto-
 *         returns to GNRL after 30:00.
 *   STOP: no cues; has NO timeout — it stays selected until the user switches
 *         mode (a reboot still starts in GNRL; the mode is not persisted).
 *
 * Timed-mode auto-return (ACTV) is driven from here: it tracks when the mode
 * was activated and, after its duration, tells the app to switch to GNRL.
 */

#ifndef WATCHFUL_INTERVAL_H
#define WATCHFUL_INTERVAL_H

#include <time.h>

// The haptic cue a mode needs right now.
enum CueType {
    CUE_NONE = 0,
    CUE_GNRL_5MIN,    // 10 triggers of effect 16 per 5-min mark
    CUE_DHYN,         // 3 triggers per minute
    CUE_ACTV,         // continuous trigger loop
};

// Mode timing constants (C3 + user spec 2026-08-07).
// STOP has NO duration constant — it stays selected until the user switches
// mode (user spec 2026-09-21).
#define ACTV_DURATION_S 1800   // ACTV auto-returns to GNRL after 30:00

class IntervalEngine {
public:
    // Call once with the current RTC time to arm the engine (records the
    // current minute so the first boundary after boot triggers correctly).
    void begin(const struct tm &t);

    // Set the active mode (called on mode switch / timed-mode auto-return).
    void set_mode(int mode);

    // Call each loop with the current RTC time. Returns a cue if one is due
    // at this minute boundary (caller should fire it once). Also checks the
    // ACTV countdown; if it elapsed, returns CUE_NONE and sets
    // timedModeExpired (the caller returns to GNRL).
    CueType update(const struct tm &t, bool *timedModeExpired);

private:
    // Total minutes in a day (for the timed-mode elapsed-time calculation).
    static int day_minutes(const struct tm &t)
    {
        return t.tm_hour * 60 + t.tm_min;
    }

    int mode_ = 0;            // active mode (WatchMode)
    int lastMinute_ = -1;     // last seen minute (for boundary detection)
    int timedModeStartMinutes_ = 0;  // minute-of-day when the timed mode started
    bool timedModeRunning_ = false;  // ACTV's 30:00 countdown is running
    int timedDurationMinutes_ = 0;   // ACTV's duration (minutes)
};

#endif // WATCHFUL_INTERVAL_H
