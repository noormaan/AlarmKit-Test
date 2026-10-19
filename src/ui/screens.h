/**
 * Watchful Screens — Home + Mode Selector drawing (C1/C2).
 *
 * Drawing is done in content-box coordinates (0..49 x 0..49) via the
 * Renderer. All positions follow the locked C1/C2 layouts exactly.
 */

#ifndef WATCHFUL_SCREENS_H
#define WATCHFUL_SCREENS_H

#include "renderer.h"

// Home screen data snapshot (values drawn on the Home screen).
typedef struct {
    int hour;          // 0..23
    int minute;        // 0..59
    int day;           // 1..31
    int month;         // 1..12
    int year;          // e.g. 2026
    int weekday;       // 0..6 (Mon=0 .. Sun=6) -> 3-letter abbrev
    int battery_pct;   // 0..100
    bool charging;     // charging indicator shown
    const Glyph *mode_glyph;   // mode indicator glyph (MODES[..].icon)
} HomeData;

// Day-of-week abbreviations (weekday 0=Mon ... 6=Sun), UI Font.
extern const char *const DAY_NAMES[7];

// Draw the Home screen (C1) with the given data.
// Caller wraps in renderer.begin_frame()/end_frame() + flush().
void draw_home(Renderer &r, const HomeData &d);

// Incremental Home updater (D4 event-driven): keeps the last-rendered values
// and redraws ONLY the changed regions. Initialize with init_home(), then
// call update_home(r, d) whenever new data is available. Must be wrapped in
// begin_frame()/end_frame() by the caller.
typedef struct {
    bool initialized;
    int last_hh;     // last rendered hour tens/units
    int last_mm;     // last rendered minute tens/units
    int last_day;    // date fields (composite to detect change)
    int last_month;
    int last_year2;  // 2-digit year
    int last_weekday;
    int last_battery;
    bool last_charging;
    const Glyph *last_mode;
} HomeState;

void init_home(HomeState &s);
// Returns true if anything was drawn (caller should flush).
bool update_home(Renderer &r, const HomeData &d, HomeState &s);

// Redraw a single Home glyph with the edit-mode selection highlight.
//   region: EDIT_TIME/EDIT_DATE; idx: char index (see edit.h).
//   The selected glyph's unlit cells become gray; lit cells stay white.
//   Pass selected=false to clear a previous highlight (draw plain glyph).
void draw_home_char_highlight(Renderer &r, const HomeData &d, int region,
                              int idx, bool selected);

// ---------------------------------------------------------------------------
// Mode catalog (C3) — the hard-coded modes.
// ---------------------------------------------------------------------------
#define WATCHFUL_NUM_MODES 4

typedef struct {
    const char *name;        // selector name (<=5 chars)
    const Glyph *icon;       // UI-Font glyph for the mode icon/indicator
} ModeInfo;

// The 4 modes, in selector order: DHYN (SVG icon), ACTV (@), SLEP (star),
// STOP (X). (GNRL was removed 2026-10.)
extern const ModeInfo MODES[WATCHFUL_NUM_MODES];

// ---------------------------------------------------------------------------
// Mode Selector screen (C2)
// ---------------------------------------------------------------------------

// Which bottom bar the Mode Selector shows — the two rows the Home battery bar
// uses. Every mode shows a bar: the two functional ones are level bars, while
// SLEP and STOP show a full-gray bar that is purely visual.
enum SelectorBar {
    SEL_BAR_VOLUME = 0, // sound output: volume, 0..100 in 10% steps (tap = 10%)
    SEL_BAR_PERIOD,     // DHYN/ACTV vibration: period step, 1..10 (tap = 1 step)
    SEL_BAR_GRAY,       // SLEP/STOP: all gray, no white, no tap function
};

// Draw the Mode Selector screen. active is the currently-selected mode index
// (0..WATCHFUL_NUM_MODES-1); its indicator shows FILLED (vibration) or CIRCLE
// (sound) when sound is true, others EMPTY.
// `bar` picks the bottom bar and `barValue` is its level (volume 0..100, or
// the period step 1..10). Caller wraps in begin_frame()/end_frame() + flush().
void draw_mode_selector(Renderer &r, int active, bool sound,
                        SelectorBar bar, int barValue);

// Returns the mode index whose row contains the given tap Y (panel px),
// or -1 if the tap is outside any mode row.
int mode_row_for_tap(int tapY);

// Bottom-bar hit test (panel px), for both the volume and period bars.
// Returns -1 for the left tap zone, +1 for the right zone and 0 when the tap
// is not on a tap zone. Each zone is BAR_TAP_ZONE_BOXES wide and the middle is
// inert.
//
// The DRAWN bar is 2 boxes tall (the bottom two content rows), but the touch
// target is taller — it extends BAR_TAP_PAD_BOXES above and below the drawn
// bar — so the thin bar is easy to hit. The padding above sits in empty space
// (mode rows end well above it) and the padding below in the bottom margin.
#define BAR_TAP_ZONE_BOXES 20
#define BAR_TAP_PAD_BOXES  2
int bar_step_for_tap(int tapX, int tapY);

#endif // WATCHFUL_SCREENS_H
