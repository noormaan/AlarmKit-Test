/**
 * Watchful Edit Mode — clock/date/day setting (C7, interaction v2).
 *
 * Interaction (user-approved redesign):
 *   - Enter: triple-tap ANYWHERE on Home (no region/position constraint).
 *   - Select: tap one character — a clock/date digit, or the day-of-week.
 *             The selected glyph gets a highlight: its unlit cells light up
 *             gray (same gray as divider/battery rows); lit cells stay white.
 *   - Change: tap the SAME character again -> it advances one step
 *             (digit 0..9 with wrap/limits; day MON->TUE->...->SUN).
 *             Tapping a different character moves the selection.
 *   - Save & exit: triple-tap in the empty (non-editable) area of Home.
 *
 * While editing: interval/haptic engine pauses, auto-sleep is suspended
 * (the caller wires these via edit_active()).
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

    // The region of the currently selected char (EDIT_NONE if none).
    EditRegion region() const { return region_; }

    // The currently selected char index (-1 = none). For EDIT_DAY the whole
    // day is one value (selected = 0).
    int selected() const { return selected_; }

    // Feed a Home-screen tap (panel px). Handles triple-tap entry, char
    // select/increment, and triple-tap-outside save+exit. Returns true if
    // the display needs a redraw (entered/exited/selection/value changed).
    bool on_home_tap(int tapX, int tapY);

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

private:
    bool active_ = false;
    EditRegion region_ = EDIT_NONE;
    int selected_ = -1;

    // Triple-tap counter (used for BOTH entry and save+exit). Any tap that
    // is not a valid char tap counts toward the exit triple-tap.
    int tapCount_ = 0;
    uint32_t firstTapMs_ = 0;

    // Which region a tap is inside (hit-test on Home, panel px).
    EditRegion region_for_tap(int tapX, int tapY);

    // Which char index a tap selects within the given region (-1 = none).
    int char_for_tap(int tapX, int tapY, EditRegion r);

    // Begin editing (loads the current RTC values).
    void begin(const struct tm &timeinfo);

    // Advance the selected character one step.
    void increment();
};

#endif // WATCHFUL_EDIT_H
