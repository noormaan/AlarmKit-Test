/**
 * Watchful Haptics — DRV2605 pattern driver implementation.
 */

#include "haptics.h"

#include <LilyGoLib.h>

// Pattern timing (ms) — updated 2026-08-07 (user spec):
//   GNRL 5-min : 2s ON / 1s OFF, 20 cycles = 60s (fires at every :00/:05/...)
//   DHYN       : 2s ON / 1s OFF x3 = 8s, ends on the 3rd vibration
//   ACTV       : 2s ON / 1s OFF, continuous (30-min mode; stopped on expiry)
static const uint32_t GNRL_5_ON_MS = 2000;
static const uint32_t GNRL_5_OFF_MS = 1000;
static const uint32_t DHYN_ON_MS = 2000;
static const uint32_t DHYN_OFF_MS = 1000;
static const uint32_t ACTV_ON_MS = 2000;
static const uint32_t ACTV_OFF_MS = 1000;
static const int GNRL_5_CYCLES = 20;    // 1 min / (2+1)s
static const int DHYN_CYCLES = 3;       // 3 pulses

void Haptics::fire(bool on)
{
    if (on) {
        // Full-strength effect (single slot, then end-of-sequence).
        // Re-assert the full driver state on EVERY trigger: the DRV2605 can
        // silently ignore a GO=1 write if it's still busy or if its mode/
        // library registers were disturbed (e.g. across a light-sleep power
        // cycle). Clearing GO first, re-asserting INTTRIG + library 1, then
        // writing the waveform and GO guarantees a clean re-trigger each time.
        instance.drv.stop();                 // GO=0, ensure not busy
        instance.drv.setMode(SensorDRV2605::MODE_INTTRIG);
        instance.drv.selectLibrary(1);
        instance.drv.setWaveform(0, HAPTIC_EFFECT);
        instance.drv.setWaveform(1, 0);
        instance.drv.run();                  // GO=1
    } else {
        instance.drv.stop();
    }
}

void Haptics::start(CueType cue)
{
    if (active_) {
        stop();
    }
    cue_ = cue;
    active_ = true;
    cycle_ = 0;
    onPhase_ = true;          // start with vibration ON
    phaseStartMs_ = millis();
    fire(true);
}

void Haptics::stop()
{
    if (active_) {
        fire(false);
    }
    active_ = false;
    cue_ = CUE_NONE;
}

void Haptics::update()
{
    if (!active_) return;

    uint32_t now = millis();
    uint32_t onMs, offMs;
    int maxCycles;

    switch (cue_) {
    case CUE_GNRL_5MIN:
        onMs = GNRL_5_ON_MS;
        offMs = GNRL_5_OFF_MS;
        maxCycles = GNRL_5_CYCLES;
        break;
    case CUE_DHYN:
        onMs = DHYN_ON_MS;
        offMs = DHYN_OFF_MS;
        maxCycles = DHYN_CYCLES;
        break;
    case CUE_ACTV:
        // Continuous 2s/1s loop until the mode expires (interval engine
        // switches to GNRL and stops haptics). maxCycles = 0 = no limit.
        onMs = ACTV_ON_MS;
        offMs = ACTV_OFF_MS;
        maxCycles = 0;
        break;
    default:
        stop();
        return;
    }

    uint32_t phaseMs = onPhase_ ? onMs : offMs;
    if (now - phaseStartMs_ >= phaseMs) {
        if (onPhase_) {
            // ON phase complete: silence the motor.
            fire(false);
            onPhase_ = false;
            phaseStartMs_ = now;

            if (cue_ == CUE_DHYN) {
                // DHYN: 3 vibrations, each 2s ON / 1s OFF, ending ON the 3rd
                // vibration (8s total, no trailing pause).
                cycle_++;
                if (cycle_ >= maxCycles) {
                    stop();
                    return;
                }
            }
        } else {
            // OFF phase complete -> next vibration.
            cycle_++;   // a full ON+OFF cycle done
            if (cue_ != CUE_DHYN && maxCycles > 0 && cycle_ >= maxCycles) {
                // GNRL: 20 (or 15) full ON+OFF cycles = exactly 60s total.
                stop();
                return;
            }
            fire(true);
            onPhase_ = true;
            phaseStartMs_ = now;
        }
    }
}
