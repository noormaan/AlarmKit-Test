/**
 * Watchful Edit Mode — clock/date/day setting (C7).
 *
 * Interaction (C7):
 *   - Enter: triple-tap on the clock (time), date, or day area on Home.
 *   - Select a character: tap on it (time/date digits; the day is one value).
 *   - Change value: touch + drag DOWN -> rotate the selected value:
 *       clock/date digits 0-9; day MON->TUE->...->SUN.
 *   - Save & exit: tap OUTSIDE the edited area -> write back to RTC + exit.
 *
 * While editing: interval/haptic engine pauses, auto-sleep is suspended
 * (the caller wires these via edit_active()).
 *
 * The controller is fed taps (with positions) and drag-down gestures from
 * the Input layer; it manages region hit-testing, digit selection, value
 * rotation, and RTC write-back.
 */

#ifndef WATCHFUL_EDIT_H
#define WATCHFUL_EDIT_H

#include <stdint.h>
#include <time.h>

// Regions that can be edited (C7).
enum EditRegion {
    EDIT_NONE = 0,
    EDIT_TIME,
    EDIT_DATE,
    EDIT_DAY,
};

class EditController {
public:
    // Reset to idle (not editing).
    void reset();

    // True while in edit mode.
    bool editing() const { return active_; }

    // The region being edited (EDIT_TIME/DATE/DAY), or EDIT_NONE.
    EditRegion region() const { return region_; }

    // The currently selected char index (-1 = none). For EDIT_DAY the whole
    // day is one value (selected = 0).
    int selected() const { return selected_; }

    // Feed a Home-screen tap (panel px). Handles triple-tap entry and
    // char-select / save-exit. Returns true if a transition happened.
    bool on_home_tap(int tapX, int tapY);

    // Feed a drag-down (panel px delta, positive = downward). Rotates the
    // selected value. Returns true if the value changed.
    bool on_drag_down(int deltaY);

    // Write the edited values back to the RTC (call on save-exit).
    // timeinfo is the CURRENT RTC time; it's modified with the edited fields
    // and written back.
    void apply(struct tm &timeinfo);

    // The edited values (for rendering the edit highlight / current value).
    // For EDIT_TIME: hour/minute fields from the editing session.
    // For EDIT_DATE: day/month/year. For EDIT_DAY: weekday (0=Mon).
    int edit_hour, edit_min;
    int edit_day, edit_month, edit_year;
    int edit_weekday;

    // The weekday to write back on save (0=Mon..6=Sun), used when the day-of-
    // week was edited (the RTC stores a weekday register but setDateTime
    // recomputes it from the date, so we set it after writing the date).
    int save_weekday;

private:
    bool active_ = false;
    EditRegion region_ = EDIT_NONE;
    int selected_ = -1;

    // Triple-tap detection: taps within a window.
    int tapCount_ = 0;
    uint32_t firstTapMs_ = 0;
    int lastTapX_ = -1, lastTapY_ = -1;
    EditRegion lastTapRegion_ = EDIT_NONE;

    // Drag-down accumulator: each DRAG_STEP_PX of downward drag rotates once,
    // so a long drag doesn't multiply-rotate on every loop tick.
    int dragAccumY_ = 0;

    // Which region a tap is inside (hit-test on Home, panel px).
    EditRegion region_for_tap(int tapX, int tapY);

    // Which char index a tap selects within the active region (-1 = none).
    int char_for_tap(int tapX, int tapY);

    // Begin editing a region (called on triple-tap).
    void begin(EditRegion r, const struct tm &timeinfo);

    // Rotate a value up/down with wrap, clamping to [min, max].
    static int rotate_clamp(int value, int delta, int min, int max);
};

#endif // WATCHFUL_EDIT_H
