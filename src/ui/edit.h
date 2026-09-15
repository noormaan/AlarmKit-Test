/**
 * Watchful Edit Mode — clock/date setting (C7, interaction v3).
 *
 * Interaction (user-approved):
 *   - Enter: triple-tap ANYWHERE on Home (no region/position constraint).
 *   - Select: tap one character — a clock or date digit. The selected glyph
 *             gets a highlight: its unlit cells light up gray; lit cells stay
 *             white.
 *   - Change: tap the SAME character again -> it advances one step (digit
 *             0..9 with wrap/limits). The RTC is written IMMEDIATELY.
 *             Tapping a different character moves the selection.
 *   - Exit: triple-tap in the empty (non-editable) area of Home.
 *
 * The clock keeps RUNNING the whole time: there is no frozen snapshot and no
 * save step. Each digit tap reads the live RTC, advances the selected digit
 * and writes the result straight back — so time never stalls, and an
 * accidental triple-tap can't leave the watch stuck.
 *
 * The weekday is NOT editable: the RTC derives it from the date.
 *
 * While editing: modes keep firing (the interval/haptic engine is NOT paused);
 * auto-sleep is suspended (the caller wires this via editing()).
 */

#ifndef WATCHFUL_EDIT_H
#define WATCHFUL_EDIT_H

#include <stdint.h>

// Regions that can be edited (C7).
enum EditRegion {
    EDIT_NONE = 0,
    EDIT_TIME,
    EDIT_DATE,
};

class EditController {
public:
    // Reset to idle (not editing).
    void reset();

    // True while in edit mode.
    bool editing() const { return active_; }

    // The region of the currently selected char (EDIT_NONE if none).
    EditRegion region() const { return region_; }

    // The currently selected char index (-1 = none).
    int selected() const { return selected_; }

    // Feed a Home-screen tap (panel px). Handles triple-tap entry,
    // char select/increment (writing the RTC live), and triple-tap-outside
    // exit. Returns true if the display needs a redraw.
    bool on_home_tap(int tapX, int tapY);

private:
    bool active_ = false;
    EditRegion region_ = EDIT_NONE;
    int selected_ = -1;

    // Triple-tap counter (used for BOTH entry and exit). Any tap that is not
    // a valid char tap counts toward the exit triple-tap.
    int tapCount_ = 0;
    uint32_t firstTapMs_ = 0;

    // Which region a tap is inside (hit-test on Home, panel px).
    EditRegion region_for_tap(int tapX, int tapY);

    // Which char index a tap selects within the given region (-1 = none).
    int char_for_tap(int tapX, int tapY, EditRegion r);

    // Begin editing.
    void begin();

    // Advance the selected character one step and write it to the RTC.
    void increment();
};

#endif // WATCHFUL_EDIT_H
