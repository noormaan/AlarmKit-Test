/**
 * Watchful Input — touch handling (tap + swipe) via getPoint() polling.
 *
 * Verified approach (hardware validation):
 *   - Poll instance.getPoint(&x,&y,1) > 0 for "finger down". NEVER use
 *     instance.getTouched() (it's a latched IRQ edge flag, not a poll).
 *   - Swipe detection tracks the PEAK dx during the touch (validated to
 *     work reliably), not just the release position.
 *
 * InputEvents:
 *   - TAP       : down->up with minimal movement, within time window.
 *   - SWIPE_LEFT / SWIPE_RIGHT / SWIPE_UP / SWIPE_DOWN : directional swipe.
 * The controller calls poll() each loop and returns one event at a time.
 */

#ifndef WATCHFUL_INPUT_H
#define WATCHFUL_INPUT_H

#include <stdint.h>

// Touch geometry (240x240 panel).
#define TOUCH_W 240
#define TOUCH_H 240

// Swipe threshold (px) and max duration (ms) — validated in the test build.
#define SWIPE_THRESHOLD_PX 40
#define SWIPE_MAX_MS       600
// Tap: max movement and max duration to count as a tap (not a swipe).
#define TAP_MAX_MOVE_PX    12
#define TAP_MAX_MS         400

enum InputEvent {
    INPUT_NONE = 0,
    INPUT_TAP,
    INPUT_SWIPE_LEFT,
    INPUT_SWIPE_RIGHT,
    INPUT_SWIPE_UP,
    INPUT_SWIPE_DOWN,
};

class Input {
public:
    // Reset internal tracking state (e.g., on screen change).
    void reset();

    // Poll touch; returns the event detected this call (INPUT_NONE if none).
    // x/y are the tap position (for taps) in panel pixels (0..239).
    InputEvent poll(int16_t *tapX, int16_t *tapY);

    // True while a finger is currently down (raw touch state).
    bool touching() const { return tracking_; }

    // Current drag delta from touch-start (panel px). Valid while touching.
    // dx>0 = right, dy>0 = down.
    void drag_delta(int *dx, int *dy) const {
        if (dx) *dx = (int)releaseX_ - (int)startX_;
        if (dy) *dy = (int)releaseY_ - (int)startY_;
    }

private:
    bool tracking_ = false;
    int16_t startX_ = 0;
    int16_t startY_ = 0;
    uint32_t startMs_ = 0;
    int maxDx_ = 0;       // peak positive dx (right)
    int maxDxNeg_ = 0;    // peak negative dx magnitude (left)
    int maxDyAbs_ = 0;    // peak |dy| (up/down)
    int16_t releaseX_ = 0;
    int16_t releaseY_ = 0;
};

#endif // WATCHFUL_INPUT_H
