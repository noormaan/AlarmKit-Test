/**
 * Watchful Input — touch handling (tap + swipe).
 */

#include "input.h"

#include <LilyGoLib.h>

void Input::reset()
{
    tracking_ = false;
    maxDx_ = 0;
    maxDxNeg_ = 0;
    maxDyAbs_ = 0;
}

InputEvent Input::poll(int16_t *tapX, int16_t *tapY)
{
    int16_t x = -1, y = -1;
    bool down = instance.getPoint(&x, &y, 1) > 0;

    if (down && !tracking_) {
        // Touch started.
        tracking_ = true;
        startX_ = x;
        startY_ = y;
        startMs_ = millis();
        maxDx_ = 0;
        maxDxNeg_ = 0;
        maxDyAbs_ = 0;
        releaseX_ = x;
        releaseY_ = y;
        return INPUT_NONE;
    }

    if (down && tracking_) {
        // Still touching — track peak movement in each axis/direction.
        int dx = x - startX_;
        int dy = y - startY_;
        if (dx > maxDx_) maxDx_ = dx;
        if (dx < -maxDxNeg_) maxDxNeg_ = -dx;
        int ady = dy < 0 ? -dy : dy;
        if (ady > maxDyAbs_) maxDyAbs_ = ady;
        releaseX_ = x;
        releaseY_ = y;
        return INPUT_NONE;
    }

    // Released (down == false && tracking_).
    if (tracking_) {
        tracking_ = false;
        uint32_t dt = millis() - startMs_;

        if (dt <= SWIPE_MAX_MS) {
            // Use peak movement per direction (validated for right swipe).
            if (maxDx_ >= SWIPE_THRESHOLD_PX && maxDx_ > maxDyAbs_ * 2) {
                return INPUT_SWIPE_RIGHT;
            }
            if (maxDxNeg_ >= SWIPE_THRESHOLD_PX && maxDxNeg_ > maxDyAbs_ * 2) {
                return INPUT_SWIPE_LEFT;
            }
            if (maxDyAbs_ >= SWIPE_THRESHOLD_PX && maxDyAbs_ > maxDx_ * 2 &&
                maxDyAbs_ > maxDxNeg_ * 2) {
                return releaseY_ > startY_ ? INPUT_SWIPE_DOWN : INPUT_SWIPE_UP;
            }
        }

        // Tap: small movement, within tap window.
        if (dt <= TAP_MAX_MS) {
            int moveX = releaseX_ - startX_;
            int moveY = releaseY_ - startY_;
            if (moveX < 0) moveX = -moveX;
            if (moveY < 0) moveY = -moveY;
            if (moveX <= TAP_MAX_MOVE_PX && moveY <= TAP_MAX_MOVE_PX) {
                if (tapX) *tapX = releaseX_;
                if (tapY) *tapY = releaseY_;
                return INPUT_TAP;
            }
        }
    }

    return INPUT_NONE;
}
