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
    char mode_glyph;   // mode indicator char (e.g. 'X', '#', '*')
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
    char last_mode;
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
    const char *name;    // selector name (<=5 chars)
    char icon;           // UI-Font glyph char for the mode icon/indicator
} ModeInfo;

// The 4 locked modes: GNRL(#), DHYN(*), ACTV(@), STOP(X).
extern const ModeInfo MODES[WATCHFUL_NUM_MODES];

// ---------------------------------------------------------------------------
// Mode Selector screen (C2)
// ---------------------------------------------------------------------------

// Draw the Mode Selector screen. active is the currently-selected mode index
// (0..WATCHFUL_NUM_MODES-1); its indicator shows FILLED (vibration) or CIRCLE
// (sound) when sound is true, others EMPTY.
// When sound is true, a volume bar (volume = 0..100) is drawn at the bottom in
// the same two rows the Home screen uses for its battery bar.
// Caller wraps in renderer.begin_frame()/end_frame() + flush().
void draw_mode_selector(Renderer &r, int active, bool sound, int volume);

// Returns the mode index whose row contains the given tap Y (panel px),
// or -1 if the tap is outside any mode row.
int mode_row_for_tap(int tapY);

// Volume-bar hit test (panel px). Returns -1 (quieter) when the tap is in the
// left tap zone, +1 (louder) in the right zone, and 0 when the tap is not on
// the bar's tap zones. Each zone is VOL_TAP_ZONE_BOXES wide and the middle is
// inert.
//
// The DRAWN bar is 2 boxes tall (the bottom two content rows), but the touch
// target is taller — it extends VOL_TAP_PAD_BOXES above and below the drawn
// bar — so the thin bar is actually easy to hit with a finger. The padding
// above sits in empty space (mode rows end well above it) and the padding
// below falls in the screen's bottom margin.
#define VOL_TAP_ZONE_BOXES 20
#define VOL_TAP_PAD_BOXES  2
int volume_step_for_tap(int tapX, int tapY);

#endif // WATCHFUL_SCREENS_H
