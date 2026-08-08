/**
 * Watchful Mode State — active mode.
 *
 * C3 + user decision (2026-08-07): 4 hard-coded modes (GNRL, DHYN, ACTV,
 * STOP). Every boot starts in GNRL; the active mode is NOT persisted. This
 * extends C3's "reboot resets to GNRL" (for STOP) to all modes.
 */

#ifndef WATCHFUL_MODES_H
#define WATCHFUL_MODES_H

#include <stdint.h>

// Mode indices (must match MODES[] order in screens.cpp).
enum WatchMode {
    MODE_GNRL = 0,
    MODE_DHYN,
    MODE_ACTV,
    MODE_STOP,
    MODE_COUNT,
};

class ModeState {
public:
    // Reset to GNRL (every boot starts fresh, mode is not persisted).
    void init();

    // Get the current active mode.
    int active() const { return active_; }

    // Set the active mode (in-memory only; not persisted).
    void set(int mode);

private:
    int active_ = MODE_GNRL;
};

#endif // WATCHFUL_MODES_H
