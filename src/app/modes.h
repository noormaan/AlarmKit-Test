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

// How the active mode alerts: vibration (filled square indicator) or sound
// (filled circle indicator). Toggled by tapping the already-selected mode in
// the Mode Selector; reset to vibration whenever a different mode is picked.
enum OutputMode {
    OUTPUT_VIB = 0,
    OUTPUT_SND,
};

class ModeState {
public:
    // Reset to GNRL (every boot starts fresh, mode is not persisted).
    void init();

    // Get the current active mode.
    int active() const { return active_; }

    // Set the active mode (in-memory only; not persisted). Selecting a
    // DIFFERENT mode resets the output back to vibration.
    void set(int mode);

    // Active output channel (vibration or sound).
    OutputMode output() const { return output_; }

    // Flip the output channel (selector tap on the already-selected mode).
    void toggle_output()
    {
        output_ = (output_ == OUTPUT_VIB) ? OUTPUT_SND : OUTPUT_VIB;
    }

private:
    int active_ = MODE_GNRL;
    OutputMode output_ = OUTPUT_VIB;
};

#endif // WATCHFUL_MODES_H
