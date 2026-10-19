/**
 * Watchful Haptics — DRV2605 pattern driver.
 *
 * Runs the mode haptic patterns as a NON-BLOCKING state machine, polled each
 * loop. TRIGGER-COUNT based (user spec 2026-08-11): the DRV2605 effect owns
 * its own duration (effect 16 = 1000ms Alert, self-terminating). The firmware
 * only fires the trigger and waits a fixed gap, counting triggers per cue.
 *
 * Patterns (GNRL removed 2026-10):
 *   DHYN : 3 triggers per cue; the cue repeats every DHYN period (1..10 min)
 *   ACTV : continuous trigger loop (unbounded; 60-min timed mode)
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

// ---------------------------------------------------------------------------
// DRV2605 drive configuration (written by Haptics::apply_config() at boot and
// re-asserted after every power-cycle; see haptics.cpp).
//
// Voltage scale: ~21.3 mV per register step (TI DRV2605 datasheet).
// ---------------------------------------------------------------------------

// CONTROL3 (0x1D) baseline, written EXPLICITLY rather than read-modify-write:
// 0x00 = ERM drive (LRA_DRIVE_MODE off), supply compensation ENABLED (bit 4
// clear, so the drive does not simply follow the supply sag), RTP format off,
// PWM output, LRA open-loop off. A failed I2C read would otherwise let a
// garbage 0xFF be inherited. The loop-mode bit below is OR'd into this.
#define HAPTIC_CONTROL3_BASE 0x00

// ERM loop mode (CONTROL3 bit 5):
//   0 = CLOSED-LOOP. The chip watches the motor's back-EMF and regulates the
//       drive to RATED_VOLTAGE, so the buzz keeps the same strength as the
//       battery sags or the motor warms. This is what fixes "sometimes strong,
//       sometimes not".
//   1 = OPEN-LOOP. The output follows the supply (what the library's useERM()
//       selects, and TI's recommendation for ERM + ROM waveforms). Flip this
//       to 1 if closed-loop behaves badly and we need to compare.
#define HAPTIC_ERM_OPEN_LOOP 0

// RATED_VOLTAGE (0x16) — the closed-loop target. 0x8D ≈ 3.0 V, a typical coin
// ERM's rated voltage. (Ignored by the chip in open-loop, where OD_CLAMP sets
// the drive instead.)
#define HAPTIC_RATED_VOLTAGE 0x8D

// OD_CLAMP (0x17) — ceiling on the drive voltage. In OPEN-LOOP this IS the
// drive level; in closed-loop it caps the peaks (and must be >= RATED_VOLTAGE
// or it would throttle the target). 0x99 ≈ 3.26 V gives headroom for the
// overdrive kick. Raise in small steps; watch motor heat in long ACTV runs.
#define HAPTIC_OD_CLAMP 0x99

// OVERDRIVE (0x0D) — extra drive held at the clamp for the start of each
// waveform, to break the ERM free of static friction. One step ≈ 5 ms, so 12
// ≈ 60 ms. Without any overdrive this motor spins but does not vibrate.
// Kept deliberately conservative: during ACTV the effect re-fires every
// HAPTIC_BURST_PERIOD_MS, so a long kick puts the motor at the raised clamp for
// a large duty cycle (heat). Raise in small steps only if it still feels weak.
#define HAPTIC_OVERDRIVE 12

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

    // Set the gap between triggers (ms). PENDING: it is applied at the start of
    // the next cue, or at the end of the current trigger's ON window — so an
    // ACTV period-step change never cuts the trigger already running.
    void set_gap_ms(uint32_t ms) { if (ms) pendingGapMs_ = ms; }

    // Configure and calibrate the DRV2605 for this motor: set the drive
    // parameters (rated/clamp voltage, loop mode), run the chip's
    // auto-calibration to measure the motor, and apply the working config.
    // Call once at boot.
    void calibrate();

    // Re-apply the drive configuration after the DRV2605 was power-cycled
    // (light sleep switches its rail off, which clears every register).
    // ALWAYS restores the working config — including the overdrive kick —
    // even if boot calibration failed, so the motor can never silently end up
    // un-driven. Returns true if the config was written.
    bool apply_calibration();

private:
    void fire(bool on);

    // Write the full drive configuration (rated/clamp voltage, loop mode, the
    // calibration results when we have them, overdrive kick, INTTRIG mode and
    // ROM library 1). Called at the end of calibrate() and again after every
    // power-cycle, so a reset chip is always restored to a working state.
    void apply_config();

    // Effective ERM loop mode. Closed-loop regulates using the motor's
    // back-EMF, so it NEEDS the auto-calibration results: if calibration
    // failed we fall back to open-loop (which needs no feedback data) rather
    // than let the chip regulate blind.
    bool erm_open_loop() const { return HAPTIC_ERM_OPEN_LOOP || !calibrated_; }

    bool active_ = false;
    CueType cue_ = CUE_NONE;
    uint32_t nextTriggerMs_ = 0;   // when to fire the next trigger
    uint32_t gapMs_ = HAPTIC_GAP_MS;        // current gap between triggers
    uint32_t pendingGapMs_ = 0;             // 0 = no change pending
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
