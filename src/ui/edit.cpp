/**
 * Watchful Edit Mode — implementation.
 */

#include "edit.h"

#include <LilyGoLib.h>

// Triple-tap window (ms) — used for BOTH entry and save+exit.
#define TRIPLE_TAP_MS 800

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
    firstTapMs_ = 0;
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

int EditController::char_for_tap(int tapX, int tapY, EditRegion r)
{
    if (r == EDIT_TIME) {
        for (int i = 0; i < 4; i++) {
            if (tapX >= TIME_DIGIT_X[i][0] && tapX < TIME_DIGIT_X[i][1] &&
                tapY >= TIME_Y0 && tapY < TIME_Y1) {
                return i;
            }
        }
        return -1;
    }
    if (r == EDIT_DATE) {
        for (int i = 0; i < 6; i++) {
            if (tapX >= DATE_DIGIT_X[i][0] && tapX < DATE_DIGIT_X[i][1] &&
                tapY >= DATE_Y0 && tapY < DATE_Y1) {
                return i;
            }
        }
        return -1;
    }
    if (r == EDIT_DAY) {
        // The whole day is one value.
        return (tapY >= DAY_Y0 && tapY < DAY_Y1) ? 0 : -1;
    }
    return -1;
}

void EditController::begin(const struct tm &timeinfo)
{
    active_ = true;
    region_ = EDIT_NONE;
    selected_ = -1;
    edit_hour = timeinfo.tm_hour;
    edit_min = timeinfo.tm_min;
    edit_day = timeinfo.tm_mday;
    edit_month = timeinfo.tm_mon + 1;
    edit_year = 1900 + timeinfo.tm_year;
    edit_weekday = (timeinfo.tm_wday + 6) % 7;
}

void EditController::increment()
{
    if (region_ == EDIT_TIME) {
        // selected_ 0,1 = hour tens/units; 2,3 = minute tens/units.
        int *field = (selected_ < 2) ? &edit_hour : &edit_min;
        int maxTens = (selected_ < 2) ? 2 : 5;   // hour tens 0-2, minute tens 0-5
        int tens = *field / 10;
        int units = *field % 10;
        if (selected_ % 2 == 0) {
            // tens digit: rotate 0..maxTens
            tens = (tens + 1) % (maxTens + 1);
        } else {
            units = (units + 1) % 10;
        }
        *field = tens * 10 + units;
    } else if (region_ == EDIT_DATE) {
        // selected_ 0,1 = day tens/units; 2,3 = month tens/units; 4,5 = year.
        if (selected_ < 2) {
            int tens = edit_day / 10, units = edit_day % 10;
            if (selected_ == 0) tens = (tens + 1) % 4;   // 0-3
            else units = (units + 1) % 10;
            edit_day = tens * 10 + units;
            if (edit_day < 1) edit_day = 1;
            if (edit_day > 31) edit_day = 31;
        } else if (selected_ < 4) {
            int tens = edit_month / 10, units = edit_month % 10;
            if (selected_ == 2) tens = (tens + 1) % 2;   // 0-1
            else units = (units + 1) % 10;
            edit_month = tens * 10 + units;
            if (edit_month < 1) edit_month = 1;
            if (edit_month > 12) edit_month = 12;
        } else {
            int y2 = edit_year % 100;
            int tens = y2 / 10, units = y2 % 10;
            if (selected_ == 4) tens = (tens + 1) % 10;
            else units = (units + 1) % 10;
            edit_year = 2000 + tens * 10 + units;
        }
    } else if (region_ == EDIT_DAY) {
        edit_weekday = (edit_weekday + 1) % 7;
    }
}

bool EditController::on_home_tap(int tapX, int tapY)
{
    uint32_t nowMs = millis();

    if (!active_) {
        // --- Triple-tap ANYWHERE to enter edit mode ---
        if (tapCount_ > 0 && (nowMs - firstTapMs_ > TRIPLE_TAP_MS)) {
            tapCount_ = 0;   // window expired
        }
        if (tapCount_ == 0) {
            firstTapMs_ = nowMs;
        }
        tapCount_++;
        if (tapCount_ >= 3) {
            struct tm timeinfo;
            instance.rtc.getDateTime(&timeinfo);
            begin(timeinfo);
            tapCount_ = 0;
            return true;   // enter edit mode (draw highlight state)
        }
        return false;
    }

    // --- In edit mode ---
    EditRegion tapped = region_for_tap(tapX, tapY);
    int idx = char_for_tap(tapX, tapY, tapped);

    if (tapped != EDIT_NONE && idx >= 0) {
        // A valid character tap.
        if (region_ == tapped && selected_ == idx) {
            // Same char again -> advance it.
            increment();
        } else {
            // Select this char (highlight it).
            region_ = tapped;
            selected_ = idx;
        }
        tapCount_ = 0;   // any char tap resets the exit triple-tap
        return true;
    }

    // Tap in a non-editable area -> counts toward save+exit (3 taps).
    if (tapCount_ == 0) {
        firstTapMs_ = nowMs;
    }
    tapCount_++;
    if (nowMs - firstTapMs_ > TRIPLE_TAP_MS) {
        tapCount_ = 1;   // window expired mid-way; restart
        firstTapMs_ = nowMs;
    }
    if (tapCount_ >= 3) {
        // Save + exit.
        struct tm timeinfo;
        instance.rtc.getDateTime(&timeinfo);
        apply(timeinfo);
        instance.rtc.setDateTime(edit_year, edit_month, edit_day,
                                 edit_hour, edit_min, timeinfo.tm_sec);
        reset();
        return true;
    }
    return false;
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
