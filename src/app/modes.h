/**
 * Watchful Mode State — active mode.
 *
 * 4 hard-coded modes (DHYN, ACTV, SLEP, STOP) — GNRL was removed 2026-10.
 * Every boot starts in STOP; the active mode is NOT persisted (no NVS).
 *
 * SLEP inherits the previous mode's state (output channel + period step), so
 * switching to it must NOT reset the output.
 */

#ifndef WATCHFUL_MODES_H
#define WATCHFUL_MODES_H

#include <stdint.h>

// Mode indices (must match MODES[] order in screens.cpp).
enum WatchMode {
    MODE_DHYN = 0,
    MODE_ACTV,
    MODE_SLEP,   // continue the previous mode 1 h, silence 8 h, then resume it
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

// Period steps, 1..10, for the modes with a period control (in-memory only):
//   DHYN: cue every N MINUTES.
//   ACTV: N-second gap between the 1 s pulses of the continuous loop.
#define PERIOD_STEP_MIN     1
#define PERIOD_STEP_MAX     10
#define DHY_STEP_DEFAULT    1    // DHYN cues every minute
#define ACTV_STEP_DEFAULT   10   // ACTV: 1 s pulse every 10 s

class ModeState {
public:
    // Reset for boot: DHYN, vibration, default volume/steps. GNRL was removed
    // 2026-10, so boot starts in the first mode instead.
    void init();

    // Get the current active mode.
    int active() const { return active_; }

    // Set the active mode (in-memory only; not persisted).
    // resetOutput=false keeps the current output channel — used when entering
    // SLEP, which inherits the previous mode's state.
    void set(int mode, bool resetOutput = true);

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

    // Period steps (1..10). ACTV = seconds between pulses; DHYN = minutes
    // between cues.
    int actv_step() const { return actv_step_; }
    void step_actv(int steps) { actv_step_ = snap_step(actv_step_ + steps); }
    int dhy_step() const { return dhy_step_; }
    void step_dhy(int steps) { dhy_step_ = snap_step(dhy_step_ + steps); }

private:
    // Clamp to 0..100 and snap to a 10% increment (the 11 bar positions).
    static int snap_volume(int v)
    {
        if (v < 0) return 0;
        if (v > 100) return 100;
        return (v / VOLUME_STEP) * VOLUME_STEP;
    }

    // Clamp to PERIOD_STEP_MIN..PERIOD_STEP_MAX (the 10 bar positions).
    static int snap_step(int v)
    {
        if (v < PERIOD_STEP_MIN) return PERIOD_STEP_MIN;
        if (v > PERIOD_STEP_MAX) return PERIOD_STEP_MAX;
        return v;
    }

    int active_ = MODE_DHYN;
    OutputMode output_ = OUTPUT_VIB;
    int volume_ = VOLUME_DEFAULT;
    int actv_step_ = ACTV_STEP_DEFAULT;
    int dhy_step_ = DHY_STEP_DEFAULT;
};

#endif // WATCHFUL_MODES_H
