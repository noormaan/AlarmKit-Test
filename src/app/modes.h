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

// Sound-output volume: 0..100 in 10% steps (eleven increments: 0,10,...,100).
// Shown by the volume bar on the Mode Selector while the active mode alerts by
// sound. In-memory only — it resets to VOLUME_DEFAULT on every boot, like the
// mode and the output channel (nothing is persisted).
#define VOLUME_STEP    10
#define VOLUME_DEFAULT 50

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

    // Sound-output volume, 0..100 in VOLUME_STEP increments.
    int volume() const { return volume_; }
    void set_volume(int v) { volume_ = snap_volume(v); }
    // Move the volume by `steps` increments (+1 = louder, -1 = quieter).
    void step_volume(int steps) { volume_ = snap_volume(volume_ + steps * VOLUME_STEP); }

private:
    // Clamp to 0..100 and snap to a 10% increment (the 11 bar positions).
    static int snap_volume(int v)
    {
        if (v < 0) return 0;
        if (v > 100) return 100;
        return (v / VOLUME_STEP) * VOLUME_STEP;
    }

    int active_ = MODE_GNRL;
    OutputMode output_ = OUTPUT_VIB;
    int volume_ = VOLUME_DEFAULT;
};

#endif // WATCHFUL_MODES_H
