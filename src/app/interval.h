/**
 * Watchful Interval Engine — time-based cue scheduling (C3).
 *
 * Polled each loop with the current RTC time. It detects minute boundaries
 * and decides, per the active mode, whether a haptic cue is due NOW and what
 * pattern it needs. The haptics driver (Phase 10) consumes the cue.
 *
 * Schedule (C3):
 *   GNRL: 5-min ticks at :05,:10,:20,:25,:35,:40,:50,:55 -> 1s/1s x1min.
 *         15-min emphasis at :00,:15,:30,:45 -> 2s/2s x1min (never overlaps).
 *   DHYN: every minute boundary -> 1s/1s x3 (5s total).
 *   STOP: no cues; auto-returns to GNRL after exactly 60:00 from activation.
 *
 * STOP auto-return is driven from here: it tracks when STOP was activated
 * and, after 60:00, tells the app to switch back to GNRL.
 */

#ifndef WATCHFUL_INTERVAL_H
#define WATCHFUL_INTERVAL_H

#include <time.h>

// The haptic cue a mode needs right now.
enum CueType {
    CUE_NONE = 0,
    CUE_GNRL_5MIN,    // 1s ON / 1s OFF, for 1 minute
    CUE_GNRL_15MIN,   // 2s ON / 2s OFF, for 1 minute
    CUE_DHYN,         // 1s ON / 1s OFF x3 (5s)
};

// GNRL/STOP timing constants (C3).
#define STOP_DURATION_S 3600   // STOP auto-returns after 60:00

class IntervalEngine {
public:
    // Call once with the current RTC time to arm the engine (records the
    // current minute so the first boundary after boot triggers correctly).
    void begin(const struct tm &t);

    // Set the active mode (called on mode switch / STOP auto-return).
    void set_mode(int mode);

    // Call each loop with the current RTC time. Returns a cue if one is due
    // at this minute boundary (caller should fire it once). Also checks the
    // STOP countdown; if it elapsed, returns CUE_NONE and sets stopExpired.
    CueType update(const struct tm &t, bool *stopExpired);

private:
    // Total minutes in a day (for STOP's elapsed-time calculation).
    static int day_minutes(const struct tm &t)
    {
        return t.tm_hour * 60 + t.tm_min;
    }

    int mode_ = 0;            // active mode (WatchMode)
    int lastMinute_ = -1;     // last seen minute (for boundary detection)
    int stopStartMinutes_ = 0; // minute-of-day when STOP was activated
    bool stopTimerRunning_ = false;
};

#endif // WATCHFUL_INTERVAL_H
