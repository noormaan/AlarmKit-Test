/**
 * Watchful Haptics — DRV2605 pattern driver (C3).
 *
 * Runs the mode haptic patterns as a NON-BLOCKING state machine, polled each
 * loop. Full motor strength (a strong DRV2605 ROM effect) for all patterns.
 *
 * Patterns (updated 2026-08-07):
 *   GNRL 5-min  : 2s ON / 1s OFF, repeat for 60s (20 cycles)
 *   DHYN        : 2s ON / 1s OFF, 3 times = 8s (ends on 3rd vibration)
 *   ACTV        : 2s ON / 1s OFF, continuous (30-min timed mode)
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

// Full-strength DRV2605 ROM effect used for all patterns. Effect 80
// ("Smooth Hum 100%") is what LilyGoLib uses for the boot vibration, which
// is device-verified to vibrate strongly on this unit. (Effect 88 "Alert
// 100%" produced a weak/no vibration.)
#define HAPTIC_EFFECT 80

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

private:
    void fire(bool on);

    bool active_ = false;
    CueType cue_ = CUE_NONE;
    uint32_t phaseStartMs_ = 0;   // when the current ON/OFF phase started
    int cycle_ = 0;               // completed ON/OFF cycles
    bool onPhase_ = false;        // currently vibrating?
};

#endif // WATCHFUL_HAPTICS_H
