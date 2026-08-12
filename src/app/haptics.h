/**
 * Watchful Haptics — DRV2605 pattern driver.
 *
 * Runs the mode haptic patterns as a NON-BLOCKING state machine, polled each
 * loop. TRIGGER-COUNT based (user spec 2026-08-11): the DRV2605 effect owns
 * its own duration (effect 16 = 1000ms Alert, self-terminating). The firmware
 * only fires the trigger and waits a fixed gap, counting triggers per cue.
 *
 * Patterns:
 *   GNRL 5-min : 10 triggers per 5-min mark
 *   DHYN       : 3 triggers per minute
 *   ACTV       : continuous trigger loop (unbounded; 30-min timed mode)
 *
 * The driver can be stopped immediately (touch, mode switch).
 *
 * Verified API: instance.drv.setWaveform(0,e); setWaveform(1,0); run();
 * stop via instance.drv.stop() (writes GO=0).
 */

#ifndef WATCHFUL_HAPTICS_H
#define WATCHFUL_HAPTICS_H

#include <stdint.h>
#include "interval.h"   // CueType

// Effect 16 = 1000ms Alert, self-terminating. Its duration is owned by the
// chip — the firmware does NOT time the ON phase; it only triggers.
#define HAPTIC_EFFECT 16

// Effect playback duration (ms) — matches effect 16's 1000ms alert.
#define HAPTIC_EFFECT_MS 1000UL

// Quiet gap between triggers (ms), measured AFTER the effect completes.
// User spec (2026-08-11): trigger (1s effect) -> wait -> trigger (repeat).
// Cadence per trigger = HAPTIC_EFFECT_MS + HAPTIC_GAP_MS.
#define HAPTIC_GAP_MS 1000UL

// After a bounded pattern's last trigger, keep the watch awake this long so
// the final effect's 1s tail finishes cleanly before auto-sleep (and the
// haptic rail isn't power-cycled mid-vibration).
#define HAPTIC_END_LINGER_MS 2000UL

// Burst: within each trigger's ON window, re-fire the effect every this many
// ms so each re-fire re-applies the overdrive boost, chaining boosted pulses
// into a near-sustained strong vibration.
#define HAPTIC_BURST_PERIOD_MS 200UL

class Haptics {
public:
    // Start a cue pattern (non-blocking). Stops any running pattern first.
    void start(CueType cue);

    // Immediately stop any running pattern (touch stop / mode switch).
    void stop();

    // Returns true if a pattern is currently running.
    bool active() const { return active_; }

    // Poll each loop; advances the pattern timing (non-blocking).
    void update();

    // Calibrate the DRV2605 for the motor: switch to closed-loop smart-loop
    // (which maintains CONSTANT vibration amplitude as the motor heats or the
    // battery sags — fixing the "weakens after a few triggers" issue), run the
    // chip's auto-calibration, and store the calibration results. Call once at
    // boot and after every sleep wake (sleep power-cycles the chip).
    void calibrate();

    // Re-apply the stored calibration + closed-loop config after the DRV2605
    // was power-cycled (e.g. after sleep). Returns true on success.
    bool apply_calibration();

private:
    void fire(bool on);

    bool active_ = false;
    CueType cue_ = CUE_NONE;
    uint32_t nextTriggerMs_ = 0;   // when to fire the next trigger
    int triggerCount_ = 0;         // triggers fired so far
    int maxTriggers_ = 0;          // 0 = unbounded (ACTV)
    uint32_t endLingerMs_ = 0;     // keep awake until this time (post-last-trigger)
    bool lingering_ = false;       // true after the last trigger, during linger
    int burstCount_ = 0;           // re-fires done within the current ON window
    uint32_t burstNextMs_ = 0;     // when the next burst re-fire happens
    uint32_t onStartMs_ = 0;       // when the current trigger's ON window started

    // Stored calibration results (written back after chip power-cycles).
    uint8_t calFeedback_ = 0;      // 0x1A feedback control (closed-loop params)
    uint8_t calControl1_ = 0;      // 0x1B
    uint8_t calControl2_ = 0;      // 0x1C
    uint8_t calControl3_ = 0;      // 0x1D
    uint8_t calComp_ = 0;          // 0x18 A_CAL_COMP
    uint8_t calBemf_ = 0;          // 0x19 A_CAL_BEMF
    uint8_t calRatedV_ = 0;        // 0x16 RATED_VOLTAGE
    uint8_t calClamp_ = 0;         // 0x17 OD_CLAMP
    bool calibrated_ = false;
};

#endif // WATCHFUL_HAPTICS_H
