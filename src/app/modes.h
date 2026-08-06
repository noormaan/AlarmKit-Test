/**
 * Watchful Mode State — active mode + persistence.
 *
 * C3: 3 hard-coded modes (GNRL, DHYN, STOP).
 * C8: active mode persists across reboot via NVS, EXCEPT STOP which resets
 *     to GNRL immediately on boot (STOP is a temporary 60-min pause).
 *
 * Persistence uses ESP32 Preferences (NVS).
 */

#ifndef WATCHFUL_MODES_H
#define WATCHFUL_MODES_H

#include <stdint.h>

// Mode indices (must match MODES[] order in screens.cpp).
enum WatchMode {
    MODE_GNRL = 0,
    MODE_DHYN,
    MODE_STOP,
    MODE_COUNT,
};

class ModeState {
public:
    // Load the persisted active mode from NVS. STOP is never restored:
    // on boot the mode is always GNRL unless a non-STOP mode was saved.
    void init();

    // Get the current active mode.
    int active() const { return active_; }

    // Set the active mode (persists to NVS; STOP is persisted but never
    // restored on boot — see init()).
    void set(int mode);

private:
    int active_ = MODE_GNRL;
};

#endif // WATCHFUL_MODES_H
