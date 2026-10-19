/**
 * Watchful Screens — Home + Mode Selector drawing (C1/C2).
 */

#include "screens.h"

#include "edit.h"   // EditRegion (EDIT_TIME/DATE/DAY) for the edit highlight

const char *const DAY_NAMES[7] = { "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN" };

// --- C1 Home screen -------------------------------------------------------
// Content-box layout (0..49 x 0..49), 20px screen padding.
// y positions from C1 (physical px) -> content box = (px - 20) / 4:
//   Clock 20-60  -> rows 0-9
//   Date  68-88  -> rows 12-16
//   Day   96-116 -> rows 19-23
//   Blank 116-184 -> rows 24-40 (empty)
//   Battery text 184-204 -> rows 41-45
//   Battery rows 212-220 -> rows 48-49

// Clock: Clock Font, 24h "HH:MM", y box 0..9.
// Digit x boxes: 0-9, 12-21, colon 24-25, 28-37, 40-49 (2-box gaps).
static const int CLOCK_Y = 0;
static const int CLOCK_X1 = 0;    // first digit
static const int CLOCK_X2 = 12;   // second digit
static const int CLOCK_XC = 24;   // colon
static const int CLOCK_X3 = 28;   // third digit
static const int CLOCK_X4 = 40;   // fourth digit

// Date: UI Font "DD:MM:YY", y box 12..16, 1-box spacing.
static const int DATE_Y = 12;

// Day: UI Font "MON", y box 19..23.
static const int DAY_Y = 19;

// Blank: y boxes 24..40 (px 116..184) — empty.

// Battery % + charging + mode indicator: y box 41..45 (px 184..204).
static const int BATTERY_TEXT_Y = 41;
static const int MODE_INDICATOR_X = 45;  // right-aligned, box 45..49

// Battery rows: y boxes 48..49 (px 212..220), 2 rows x 50 boxes.
static const int BATTERY_ROWS_Y = 48;

void draw_home(Renderer &r, const HomeData &d)
{
    // --- Clock (HH:MM) ---
    char clockStr[6];
    clockStr[0] = '0' + (d.hour / 10);
    clockStr[1] = '0' + (d.hour % 10);
    clockStr[2] = ':';
    clockStr[3] = '0' + (d.minute / 10);
    clockStr[4] = '0' + (d.minute % 10);
    clockStr[5] = '\0';
    // Draw each glyph at its exact box position (2-box gaps).
    r.draw_clock_glyph(clock_glyph(clockStr[0]), CLOCK_X1, CLOCK_Y);
    r.draw_clock_glyph(clock_glyph(clockStr[1]), CLOCK_X2, CLOCK_Y);
    r.draw_clock_glyph(clock_glyph(clockStr[2]), CLOCK_XC, CLOCK_Y);
    r.draw_clock_glyph(clock_glyph(clockStr[3]), CLOCK_X3, CLOCK_Y);
    r.draw_clock_glyph(clock_glyph(clockStr[4]), CLOCK_X4, CLOCK_Y);

    // --- Date (DD:MM:YY) ---
    char dateStr[9];
    dateStr[0] = '0' + (d.day / 10);
    dateStr[1] = '0' + (d.day % 10);
    dateStr[2] = ':';
    dateStr[3] = '0' + (d.month / 10);
    dateStr[4] = '0' + (d.month % 10);
    dateStr[5] = ':';
    dateStr[6] = '0' + ((d.year % 100) / 10);
    dateStr[7] = '0' + ((d.year % 100) % 10);
    dateStr[8] = '\0';
    r.draw_text(dateStr, 0, DATE_Y);

    // --- Day of week (MON..SUN) ---
    if (d.weekday >= 0 && d.weekday <= 6) {
        r.draw_text(DAY_NAMES[d.weekday], 0, DAY_Y);
    }

    // --- Battery % text + charging '+' (left-aligned) ---
    char battStr[6];
    if (d.battery_pct >= 100) {
        battStr[0] = '1'; battStr[1] = '0'; battStr[2] = '0';
        battStr[3] = '%'; battStr[4] = '\0';
    } else {
        battStr[0] = '0' + (d.battery_pct / 10);
        battStr[1] = '0' + (d.battery_pct % 10);
        battStr[2] = '%'; battStr[3] = '\0';
    }
    // Battery % text + charging '+' (left-aligned).
    int battAdvance = r.draw_text(battStr, 0, BATTERY_TEXT_Y);
    if (d.charging) {
        // '+' one box (4px) after the '%' glyph. draw_text() returns the
        // position after the last glyph INCLUDING its trailing 1-box gap,
        // so the '+' lands exactly 1 box right of '%' (matches C1: the
        // width+1 sum; all digits + '%' are 5-wide).
        r.draw_glyph(&GLYPH_PLUS, battAdvance, BATTERY_TEXT_Y);
    }

    // --- Mode indicator (right-aligned, box 45..49) ---
    const Glyph *modeGlyph = d.mode_glyph;
    if (modeGlyph) {
        r.draw_glyph(modeGlyph, MODE_INDICATOR_X, BATTERY_TEXT_Y);
    }

    // --- Battery rows (2 rows x 50 boxes, y boxes 48..49) ---
    // Drain right-to-left; within each column, top row grays first.
    // 100 boxes: box index 0 = top-right (grayed first), index 99 =
    // bottom-left (grayed last). White = remaining (pct), gray = consumed.
    int pct = d.battery_pct;
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    for (int row = 0; row < 2; row++) {
        for (int col = 0; col < 50; col++) {
            int fromRight = 49 - col;            // 0 = rightmost column
            int idx = fromRight * 2 + row;       // 0..99 (top-right first)
            bool consumed = (idx < 100 - pct);   // gray if beyond remaining
            r.draw_box(col, BATTERY_ROWS_Y + row, true, consumed);
        }
    }
}

// --- Edit-mode selection highlight (C7 interaction v2) ---
void draw_home_char_highlight(Renderer &r, const HomeData &d, int region,
                              int idx, bool selected)
{
    if (region == EDIT_TIME) {
        // Clock digits: 4 digits at CLOCK_X1..CLOCK_X4 (10x10, 2-box gaps).
        static const int clockX[4] = { CLOCK_X1, CLOCK_X2, CLOCK_X3, CLOCK_X4 };
        if (idx < 0 || idx > 3) return;
        char digit = (idx < 2) ? ('0' + (d.hour / (idx == 0 ? 10 : 1)) % 10)
                               : ('0' + (d.minute / (idx == 2 ? 10 : 1)) % 10);
        const ClockGlyph *g = clock_glyph(digit);
        if (!g) return;
        if (selected) {
            r.draw_clock_glyph_highlight(g, clockX[idx], CLOCK_Y);
        } else {
            r.draw_clock_glyph(g, clockX[idx], CLOCK_Y);
        }
    } else if (region == EDIT_DATE) {
        // Date digits: DD:MM:YY — 6 digits, 1-box spacing, colons 1-wide.
        // draw_text advances width+1 per glyph: digits(5)+1, colon(1)+1.
        //   D0@0  D1@6  ':'@12  M0@14  M1@20  ':'@26  Y0@28  Y1@34
        static const int dateX[6] = { 0, 6, 14, 20, 28, 34 };
        if (idx < 0 || idx > 5) return;
        char c;
        if (idx < 2)      c = '0' + (d.day / (idx == 0 ? 10 : 1)) % 10;
        else if (idx < 4) c = '0' + (d.month / (idx == 2 ? 10 : 1)) % 10;
        else              c = '0' + ((d.year % 100) / (idx == 4 ? 10 : 1)) % 10;
        const Glyph *g = ui_glyph(c);
        if (!g) return;
        if (selected) {
            r.draw_glyph_highlight(g, dateX[idx], DATE_Y);
        } else {
            r.draw_glyph(g, dateX[idx], DATE_Y);
        }
    }
}

// --- Incremental Home updater (D4 event-driven) ---
void init_home(HomeState &s)
{
    s.initialized = false;
    s.last_hh = -1;
    s.last_mm = -1;
    s.last_day = -1;
    s.last_month = -1;
    s.last_year2 = -1;
    s.last_weekday = -1;
    s.last_battery = -1;
    s.last_charging = false;
    s.last_mode = nullptr;
}

// Redraw a single clock digit at (bx, CLOCK_Y): clear 10x10 region + draw.
static void redraw_clock_digit(Renderer &r, int bx, char digit)
{
    r.clear_region(bx, CLOCK_Y, 10, 10);
    r.draw_clock_glyph(clock_glyph(digit), bx, CLOCK_Y);
}

// Redraw a UI-font text region: clear (w x 5) then draw.
static void redraw_text_region(Renderer &r, const char *text, int bx, int by, int w)
{
    r.clear_region(bx, by, w, 5);
    r.draw_text(text, bx, by);
}

bool update_home(Renderer &r, const HomeData &d, HomeState &s)
{
    bool changed = false;

    int hh_t = d.hour / 10;
    int hh_u = d.hour % 10;
    int mm_t = d.minute / 10;
    int mm_u = d.minute % 10;
    int y2 = d.year % 100;

    if (!s.initialized) {
        draw_home(r, d);
        s.last_hh = hh_t * 10 + hh_u;
        s.last_mm = mm_t * 10 + mm_u;
        s.last_day = d.day;
        s.last_month = d.month;
        s.last_year2 = y2;
        s.last_weekday = d.weekday;
        s.last_battery = d.battery_pct;
        s.last_charging = d.charging;
        s.last_mode = d.mode_glyph;
        s.initialized = true;
        return true;
    }

    // Clock: redraw changed digits individually.
    int hh = hh_t * 10 + hh_u;
    int mm = mm_t * 10 + mm_u;
    if (hh != s.last_hh) {
        if (hh_t != s.last_hh / 10) redraw_clock_digit(r, CLOCK_X1, '0' + hh_t);
        if (hh_u != s.last_hh % 10) redraw_clock_digit(r, CLOCK_X2, '0' + hh_u);
        s.last_hh = hh;
        changed = true;
    }
    if (mm != s.last_mm) {
        if (mm_t != s.last_mm / 10) redraw_clock_digit(r, CLOCK_X3, '0' + mm_t);
        if (mm_u != s.last_mm % 10) redraw_clock_digit(r, CLOCK_X4, '0' + mm_u);
        s.last_mm = mm;
        changed = true;
    }

    // Date (DD:MM:YY): redraw the row when any field changes.
    if (d.day != s.last_day || d.month != s.last_month || y2 != s.last_year2) {
        char dateStr[9];
        dateStr[0] = '0' + (d.day / 10);
        dateStr[1] = '0' + (d.day % 10);
        dateStr[2] = ':';
        dateStr[3] = '0' + (d.month / 10);
        dateStr[4] = '0' + (d.month % 10);
        dateStr[5] = ':';
        dateStr[6] = '0' + (y2 / 10);
        dateStr[7] = '0' + (y2 % 10);
        dateStr[8] = '\0';
        redraw_text_region(r, dateStr, 0, DATE_Y, 39);
        s.last_day = d.day;
        s.last_month = d.month;
        s.last_year2 = y2;
        changed = true;
    }

    // Day of week: redraw when it changes.
    if (d.weekday != s.last_weekday) {
        if (d.weekday >= 0 && d.weekday <= 6) {
            redraw_text_region(r, DAY_NAMES[d.weekday], 0, DAY_Y, 17);
        }
        s.last_weekday = d.weekday;
        changed = true;
    }

    // Battery % text + charging: redraw when either changes.
    bool batt_changed = (d.battery_pct != s.last_battery || d.charging != s.last_charging);
    int oldBattery = s.last_battery;   // save BEFORE updating below (rows delta needs it)
    if (batt_changed) {
        char battStr[6];
        if (d.battery_pct >= 100) {
            battStr[0] = '1'; battStr[1] = '0'; battStr[2] = '0';
            battStr[3] = '%'; battStr[4] = '\0';
        } else {
            battStr[0] = '0' + (d.battery_pct / 10);
            battStr[1] = '0' + (d.battery_pct % 10);
            battStr[2] = '%'; battStr[3] = '\0';
        }
        // Clear width for 100%+ (5 glyphs = 29 boxes) to erase old '+'.
        redraw_text_region(r, battStr, 0, BATTERY_TEXT_Y, 29);
        // Place '+' one box (4px) after the '%' glyph. draw_text() returns
        // the position after the last glyph INCLUDING its trailing 1-box gap,
        // so the '+' lands exactly 1 box right of '%' (matches draw_home and
        // C1: all digits + '%' are 5-wide).
        int adv = r.draw_text(battStr, 0, BATTERY_TEXT_Y);
        if (d.charging) {
            r.draw_glyph(&GLYPH_PLUS, adv, BATTERY_TEXT_Y);
        }
        s.last_battery = d.battery_pct;
        s.last_charging = d.charging;
        changed = true;
    }

    // Mode indicator: redraw when it changes.
    if (d.mode_glyph != s.last_mode) {
        r.clear_region(MODE_INDICATOR_X, BATTERY_TEXT_Y, 5, 5);
        const Glyph *g = d.mode_glyph;
        if (g) {
            r.draw_glyph(g, MODE_INDICATOR_X, BATTERY_TEXT_Y);
        }
        s.last_mode = d.mode_glyph;
        changed = true;
    }

    // Battery rows: redraw only the boundary cells that changed (the drain
    // moves right-to-left, top-row-first; only the cells at the boundary
    // between white (remaining) and gray (consumed) change when pct does).
    if (batt_changed) {
        int pct = d.battery_pct;
        if (pct < 0) pct = 0;
        if (pct > 100) pct = 100;
        int lastPct = oldBattery;
        if (lastPct < 0) lastPct = 0;
        if (lastPct > 100) lastPct = 100;
        int lo = pct < lastPct ? pct : lastPct;
        int hi = pct > lastPct ? pct : lastPct;
        // Cells with index in [lo, hi) changed; cell idx = (49-col)*2 + row.
        for (int idx = lo; idx < hi; idx++) {
            int col = 49 - (idx / 2);
            int row = idx % 2;
            bool consumed = (idx < 100 - pct);
            r.draw_box(col, BATTERY_ROWS_Y + row, true, consumed);
        }
    }

    return changed;
}

// ---------------------------------------------------------------------------
// Mode catalog (C3)
// ---------------------------------------------------------------------------
const ModeInfo MODES[WATCHFUL_NUM_MODES] = {
    { "DHYN", &GLYPH_DHYN },   // new artwork, from DHYN.svg
    { "ACTV", &GLYPH_AT },
    { "SLEP", &GLYPH_STAR },   // the previous DHYN star
    { "STOP", &GLYPH_X },
};

// ---------------------------------------------------------------------------
// Mode Selector screen (C2)
// ---------------------------------------------------------------------------
// Vertical layout (content boxes, 0..49; screen px = 20 + box*4):
//   Title "WATCHFUL" : boxes 0-4  (screen y 20-40)  — 5 boxes tall
//   Divider          : box  7     (screen y 48-52)  — 2 boxes (8px) below title
//   Mode rows        : start box 10 (screen y 60), pitch 7 boxes (28px)
static const int SEL_TITLE_Y = 0;
static const int SEL_DIVIDER_Y = 7;
static const int SEL_ROW_FIRST = 10;
static const int SEL_ROW_PITCH = 7;
static const int SEL_ICON_X = 0;
static const int SEL_NAME_X = 7;
static const int SEL_INDICATOR_X = 45;

// Volume bar: bottom two content rows — the same rows the Home screen uses for
// its battery bar (px 212-220). Mode rows end at row 35, so there is no overlap.
static const int VOL_BAR_Y = 48;

void draw_mode_selector(Renderer &r, int active, bool sound,
                        SelectorBar bar, int barValue)
{
    // Title "WATCHFUL" (8 glyphs, 47 boxes), top-left.
    r.draw_text("WATCHFUL", 0, SEL_TITLE_Y);

    // Divider: one row of 50 gray boxes.
    for (int col = 0; col < 50; col++) {
        r.draw_box(col, SEL_DIVIDER_Y, true, true);
    }

    // Mode rows.
    for (int i = 0; i < WATCHFUL_NUM_MODES; i++) {
        int by = SEL_ROW_FIRST + i * SEL_ROW_PITCH;

        // Mode icon (5x5 UI glyph).
        const Glyph *icon = MODES[i].icon;
        if (icon) {
            r.draw_glyph(icon, SEL_ICON_X, by);
        }

        // Mode name (left-aligned at x=7, 1-box spacing).
        r.draw_text(MODES[i].name, SEL_NAME_X, by);

        // Selection indicator (right-aligned):
        //   unselected    -> empty box
        //   active, vib   -> filled box
        //   active, sound -> filled circle
        const Glyph *ind;
        if (i != active) {
            ind = &GLYPH_EMPTY;
        } else {
            ind = sound ? &GLYPH_CIRCLE : &GLYPH_FILLED;
        }
        r.draw_glyph(ind, SEL_INDICATOR_X, by);
    }

    // Bottom bar (volume, or the DHYN/ACTV period step): drawn exactly like the
    // Home battery bar — 2 rows x 50 boxes, lit cells never black. White marks
    // the level, gray the remainder, filling from the left/bottom end (the same
    // "remaining amount" visual language as the battery bar).
    {
        // Volume is 0..100; the period step is 1..10 (step N fills N x 10%);
        // SLEP/STOP draw a full-gray bar (pct 0 = no white cells).
        int pct = 0;
        if (bar == SEL_BAR_VOLUME)       pct = barValue;
        else if (bar == SEL_BAR_PERIOD)  pct = barValue * 10;
        if (pct < 0) pct = 0;
        if (pct > 100) pct = 100;
        for (int row = 0; row < 2; row++) {
            for (int col = 0; col < 50; col++) {
                int fromRight = 49 - col;        // 0 = rightmost column
                int idx = fromRight * 2 + row;   // 0..99 (top-right first)
                bool above = (idx < 100 - pct);  // gray beyond the level
                r.draw_box(col, VOL_BAR_Y + row, true, above);
            }
        }
    }
}

int bar_step_for_tap(int tapX, int tapY)
{
    // Convert panel coords to content boxes.
    int bx = (tapX - 20) / 4;
    int by = (tapY - 20) / 4;
    if (bx < 0 || bx >= 50) return 0;

    // Touch target: the drawn 2-box bar plus BAR_TAP_PAD_BOXES above and below.
    const int y0 = VOL_BAR_Y - BAR_TAP_PAD_BOXES;            // 46
    const int y1 = VOL_BAR_Y + 1 + BAR_TAP_PAD_BOXES;        // 51
    if (by < y0 || by > y1) return 0;

    if (bx < BAR_TAP_ZONE_BOXES) return -1;                        // left end
    if (bx >= 50 - BAR_TAP_ZONE_BOXES) return 1;                   // right end
    return 0;                                                      // inert middle
}

int mode_row_for_tap(int tapY)
{
    // Convert panel Y to content box.
    int by = (tapY - 20) / 4;
    for (int i = 0; i < WATCHFUL_NUM_MODES; i++) {
        int rowY = SEL_ROW_FIRST + i * SEL_ROW_PITCH;
        if (by >= rowY && by < rowY + 5) {  // 5-box-tall row
            return i;
        }
    }
    return -1;
}
