/**
 * Watchful Edit Mode — implementation.
 *
 * Live editing: the selected digit is advanced against the CURRENT RTC value
 * and written straight back, so the clock never freezes.
 */

#include "edit.h"

#include <LilyGoLib.h>

// Triple-tap window (ms) — used for BOTH entry and exit.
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
    return -1;
}

void EditController::begin()
{
    active_ = true;
    region_ = EDIT_NONE;
    selected_ = -1;
    tapCount_ = 0;
    firstTapMs_ = 0;
}

void EditController::increment()
{
    // Advance the selected digit of the LIVE RTC value and write it straight
    // back, so the running clock reflects the edit immediately.
    struct tm t;
    instance.rtc.getDateTime(&t);

    if (region_ == EDIT_TIME) {
        // selected_ 0,1 = hour tens/units; 2,3 = minute tens/units.
        int hour = t.tm_hour;
        int minute = t.tm_min;
        int *field = (selected_ < 2) ? &hour : &minute;
        int maxTens = (selected_ < 2) ? 2 : 5;   // hour tens 0-2, minute tens 0-5
        int tens = *field / 10;
        int units = *field % 10;
        if (selected_ % 2 == 0) {
            tens = (tens + 1) % (maxTens + 1);
        } else {
            units = (units + 1) % 10;
        }
        *field = tens * 10 + units;
        if (hour > 23) hour -= 24;   // tens 0-2 + units can overshoot
        instance.rtc.setDateTime(t.tm_year + 1900, t.tm_mon + 1, t.tm_mday,
                                 hour, minute, t.tm_sec);
    } else if (region_ == EDIT_DATE) {
        // selected_ 0,1 = day tens/units; 2,3 = month tens/units; 4,5 = year.
        int day = t.tm_mday;
        int month = t.tm_mon + 1;
        int year = t.tm_year + 1900;
        if (selected_ < 2) {
            int tens = day / 10, units = day % 10;
            if (selected_ == 0) tens = (tens + 1) % 4;   // 0-3
            else units = (units + 1) % 10;
            day = tens * 10 + units;
            if (day < 1) day = 1;
            if (day > 31) day = 31;
        } else if (selected_ < 4) {
            int tens = month / 10, units = month % 10;
            if (selected_ == 2) tens = (tens + 1) % 2;   // 0-1
            else units = (units + 1) % 10;
            month = tens * 10 + units;
            if (month < 1) month = 1;
            if (month > 12) month = 12;
        } else {
            int y2 = year % 100;
            int tens = y2 / 10, units = y2 % 10;
            if (selected_ == 4) tens = (tens + 1) % 10;
            else units = (units + 1) % 10;
            year = 2000 + tens * 10 + units;
        }
        instance.rtc.setDateTime(year, month, day, t.tm_hour, t.tm_min, t.tm_sec);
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
            begin();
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
            // Same char again -> advance it (writes the RTC live).
            increment();
        } else {
            // Select this char (highlight it).
            region_ = tapped;
            selected_ = idx;
        }
        tapCount_ = 0;   // any char tap resets the exit triple-tap
        return true;
    }

    // Tap in a non-editable area -> counts toward exit (3 taps).
    if (tapCount_ == 0) {
        firstTapMs_ = nowMs;
    }
    tapCount_++;
    if (nowMs - firstTapMs_ > TRIPLE_TAP_MS) {
        tapCount_ = 1;   // window expired mid-way; restart
        firstTapMs_ = nowMs;
    }
    if (tapCount_ >= 3) {
        // Exit (no save step: every digit tap already wrote the RTC).
        reset();
        return true;
    }
    return false;
}
