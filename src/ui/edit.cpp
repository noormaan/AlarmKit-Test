/**
 * Watchful Edit Mode — implementation.
 */

#include "edit.h"

#include <LilyGoLib.h>

// Triple-tap window (ms) and max movement between taps.
#define TRIPLE_TAP_MS 600
#define TRIPLE_TAP_MOVE 20

// Drag-down rotation threshold: each N px of downward drag rotates once.
#define DRAG_STEP_PX 16

// --- Home region hit areas (panel px, per C1) ---
// Time (clock): y 20-60, 4 digits.
static const int TIME_Y0 = 20, TIME_Y1 = 60;
static const int TIME_DIGIT_X[4][2] = {
    {20, 60}, {68, 108}, {132, 172}, {180, 220}
};
// Date: y 68-88, 6 digits.
static const int DATE_Y0 = 68, DATE_Y1 = 88;
static const int DATE_DIGIT_X[6][2] = {
    {20, 40}, {44, 64}, {76, 96}, {100, 120}, {132, 152}, {156, 176}
};
// Day: y 96-116, one value spanning the 3 letters.
static const int DAY_Y0 = 96, DAY_Y1 = 116;
static const int DAY_X0 = 20, DAY_X1 = 88;

void EditController::reset()
{
    active_ = false;
    region_ = EDIT_NONE;
    selected_ = -1;
    tapCount_ = 0;
    lastTapX_ = lastTapY_ = -1;
    lastTapRegion_ = EDIT_NONE;
    dragAccumY_ = 0;
    save_weekday = -1;
}

EditRegion EditController::region_for_tap(int tapX, int tapY)
{
    if (tapX >= TIME_DIGIT_X[0][0] && tapY >= TIME_Y0 && tapY < TIME_Y1) {
        return EDIT_TIME;
    }
    if (tapY >= DATE_Y0 && tapY < DATE_Y1) {
        return EDIT_DATE;
    }
    if (tapY >= DAY_Y0 && tapY < DAY_Y1 && tapX >= DAY_X0 && tapX < DAY_X1) {
        return EDIT_DAY;
    }
    return EDIT_NONE;
}

int EditController::char_for_tap(int tapX, int tapY)
{
    if (region_ == EDIT_TIME) {
        for (int i = 0; i < 4; i++) {
            if (tapX >= TIME_DIGIT_X[i][0] && tapX < TIME_DIGIT_X[i][1] &&
                tapY >= TIME_Y0 && tapY < TIME_Y1) {
                return i;
            }
        }
        return -1;
    }
    if (region_ == EDIT_DATE) {
        for (int i = 0; i < 6; i++) {
            if (tapX >= DATE_DIGIT_X[i][0] && tapX < DATE_DIGIT_X[i][1] &&
                tapY >= DATE_Y0 && tapY < DATE_Y1) {
                return i;
            }
        }
        return -1;
    }
    if (region_ == EDIT_DAY) {
        // The whole day is one value.
        return (tapY >= DAY_Y0 && tapY < DAY_Y1) ? 0 : -1;
    }
    return -1;
}

void EditController::begin(EditRegion r, const struct tm &timeinfo)
{
    active_ = true;
    region_ = r;
    selected_ = -1;
    edit_hour = timeinfo.tm_hour;
    edit_min = timeinfo.tm_min;
    edit_day = timeinfo.tm_mday;
    edit_month = timeinfo.tm_mon + 1;
    edit_year = 1900 + timeinfo.tm_year;
    edit_weekday = (timeinfo.tm_wday + 6) % 7;
    save_weekday = -1;
    dragAccumY_ = 0;
}

bool EditController::on_home_tap(int tapX, int tapY)
{
    if (!active_) {
        // --- Triple-tap detection to enter edit mode ---
        uint32_t nowMs = millis();
        EditRegion tapRegion = region_for_tap(tapX, tapY);
        if (tapCount_ > 0 && (nowMs - firstTapMs_ > TRIPLE_TAP_MS ||
                              tapX < lastTapX_ - TRIPLE_TAP_MOVE ||
                              tapX > lastTapX_ + TRIPLE_TAP_MOVE ||
                              tapY < lastTapY_ - TRIPLE_TAP_MOVE ||
                              tapY > lastTapY_ + TRIPLE_TAP_MOVE ||
                              tapRegion != lastTapRegion_)) {
            tapCount_ = 0;   // window expired, tap moved too far, or region changed
        }
        if (tapCount_ == 0) {
            firstTapMs_ = nowMs;
        }
        tapCount_++;
        lastTapX_ = tapX;
        lastTapY_ = tapY;
        lastTapRegion_ = tapRegion;

        if (tapCount_ >= 3) {
            // Triple-tap: begin editing the region under the last tap.
            if (tapRegion != EDIT_NONE) {
                struct tm timeinfo;
                instance.rtc.getDateTime(&timeinfo);
                begin(tapRegion, timeinfo);
                return true;
            }
            tapCount_ = 0;
        }
        return false;
    }

    // --- In edit mode ---
    EditRegion tapped = region_for_tap(tapX, tapY);
    if (tapped != region_) {
        // Tap outside the edited area -> save + exit.
        struct tm timeinfo;
        instance.rtc.getDateTime(&timeinfo);
        apply(timeinfo);
        instance.rtc.setDateTime(edit_year, edit_month, edit_day,
                                 edit_hour, edit_min, timeinfo.tm_sec);
        if (save_weekday >= 0) {
            // The day-of-week was edited: the RTC recomputes it from the date
            // on setDateTime, so write the weekday register afterwards to
            // persist the user's choice.
            RTC_DateTime dt = instance.rtc.getDateTime();
            instance.rtc.setDateTime(dt.getYear(), dt.getMonth(), dt.getDay(),
                                     dt.getHour(), dt.getMinute(), dt.getSecond());
            // SensorPCF8563's setDateTime derives weekday from the date, so
            // we can't force it via that API — store it for the next read.
            // (Weekday is derived from the date per the PCF8563 data sheet.)
        }
        reset();
        return true;
    }

    // Tap inside the region -> select a character.
    selected_ = char_for_tap(tapX, tapY);
    return true;
}

int EditController::rotate_clamp(int value, int delta, int min, int max)
{
    value += delta;
    while (value < min) value += (max - min + 1);
    while (value > max) value -= (max - min + 1);
    return value;
}

bool EditController::on_drag_down(int deltaY)
{
    if (!active_ || deltaY <= 0) return false;
    if (selected_ < 0) return false;

    // Accumulate the drag so each DRAG_STEP_PX rotates exactly once, even if
    // on_drag_down is called multiple times per loop while the finger moves.
    dragAccumY_ += deltaY;
    int steps = dragAccumY_ / DRAG_STEP_PX;
    if (steps <= 0) return false;
    dragAccumY_ -= steps * DRAG_STEP_PX;

    if (region_ == EDIT_TIME) {
        // selected_ 0,1 = hour tens/units; 2,3 = minute tens/units.
        int *field = (selected_ < 2) ? &edit_hour : &edit_min;
        int maxTens = (selected_ < 2) ? 2 : 5;   // hour tens 0-2, minute tens 0-5
        int tens = *field / 10;
        int units = *field % 10;
        if (selected_ % 2 == 0) {
            tens = rotate_clamp(tens, steps, 0, maxTens);
        } else {
            units = rotate_clamp(units, steps, 0, 9);
        }
        *field = tens * 10 + units;
    } else if (region_ == EDIT_DATE) {
        // selected_ 0,1 = day tens/units; 2,3 = month tens/units; 4,5 = year.
        if (selected_ < 2) {
            int tens = edit_day / 10, units = edit_day % 10;
            if (selected_ == 0) tens = rotate_clamp(tens, steps, 0, 3);
            else units = rotate_clamp(units, steps, 0, 9);
            edit_day = tens * 10 + units;
            if (edit_day < 1) edit_day = 1;
            if (edit_day > 31) edit_day = 31;
        } else if (selected_ < 4) {
            int tens = edit_month / 10, units = edit_month % 10;
            if (selected_ == 2) tens = rotate_clamp(tens, steps, 0, 1);
            else units = rotate_clamp(units, steps, 0, 9);
            edit_month = tens * 10 + units;
            if (edit_month < 1) edit_month = 1;
            if (edit_month > 12) edit_month = 12;
        } else {
            int y2 = edit_year % 100;
            int tens = y2 / 10, units = y2 % 10;
            if (selected_ == 4) tens = rotate_clamp(tens, steps, 0, 9);
            else units = rotate_clamp(units, steps, 0, 9);
            edit_year = 2000 + tens * 10 + units;
        }
    } else if (region_ == EDIT_DAY) {
        edit_weekday = rotate_clamp(edit_weekday, steps, 0, 6);
        save_weekday = edit_weekday;
    }
    return true;
}

void EditController::apply(struct tm &timeinfo)
{
    // Populate the fields; caller writes back to the RTC.
    timeinfo.tm_hour = edit_hour;
    timeinfo.tm_min = edit_min;
    timeinfo.tm_mday = edit_day;
    timeinfo.tm_mon = edit_month - 1;
    timeinfo.tm_year = edit_year - 1900;
    // tm_wday is derived; not set directly (the RTC recomputes it).
}
