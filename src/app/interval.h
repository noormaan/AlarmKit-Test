/**
 * Watchful Interval Engine — time-based cue scheduling (C3).
 *
 * Polled each loop with the current RTC time. It detects minute boundaries
 * and decides, per the active mode, whether a haptic cue is due NOW and what
 * pattern it needs. The haptics driver (Phase 10) consumes the cue.
 *
 * Schedule (C3; pattern timings updated 2026-08-07):
 *   GNRL: 5-min ticks at :05,:10,:20,:25,:35,:40,:50,:55 -> 2s/1s x1min.
 *         15-min emphasis at :00,:15,:30,:45 -> 3s/1s x1min (never overlaps).
 *   DHYN: every minute boundary -> 2s/1s x3 (8s total).
 *   ACTV: continuous 2s/1s loop; auto-returns to GNRL after 30:00.
 *   STOP: no cues; auto-returns to GNRL after exactly 60:00 from activation.
 *
 * Timed-mode auto-return (STOP/ACTV) is driven from here: it tracks when the
 * mode was activated and, after its duration, tells the app to switch to GNRL.
 */

#ifndef WATCHFUL_INTERVAL_H
#define WATCHFUL_INTERVAL_H

#include <time.h>

// The haptic cue a mode needs right now.
enum CueType {
    CUE_NONE = 0,
    CUE_GNRL_5MIN,    // 2s ON / 1s OFF, for 1 minute
    CUE_GNRL_15MIN,   // 3s ON / 1s OFF, for 1 minute
    CUE_DHYN,         // 2s ON / 1s OFF x3 (8s)
    CUE_ACTV,         // 2s ON / 1s OFF, continuous
};

// Mode timing constants (C3 + user spec 2026-08-07).
#define STOP_DURATION_S 3600   // STOP auto-returns after 60:00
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
    // timed-mode countdown (STOP/ACTV); if it elapsed, returns CUE_NONE and
    // sets stopExpired.
    CueType update(const struct tm &t, bool *stopExpired);

private:
    // Total minutes in a day (for the timed-mode elapsed-time calculation).
    static int day_minutes(const struct tm &t)
    {
        return t.tm_hour * 60 + t.tm_min;
    }

    int mode_ = 0;            // active mode (WatchMode)
    int lastMinute_ = -1;     // last seen minute (for boundary detection)
    int stopStartMinutes_ = 0; // minute-of-day when the timed mode started
    bool stopTimerRunning_ = false;
    int timedDurationMinutes_ = 0;   // current timed mode's duration (STOP/ACTV)
};

#endif // WATCHFUL_INTERVAL_H
