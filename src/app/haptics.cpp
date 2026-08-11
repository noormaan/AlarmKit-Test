/**
 * Watchful Haptics — DRV2605 pattern driver implementation.
 *
 * TRIGGER-COUNT based (user spec 2026-08-11): effect 16 (1000ms Alert) owns
 * its own 1-second duration. The firmware only fires the trigger, waits a
 * fixed gap, and counts triggers per cue. No firmware-timed ON phase.
 */

#include "haptics.h"

#include <LilyGoLib.h>

// Trigger counts per cue (user spec 2026-08-11).
static const int GNRL_TRIGGERS = 10;   // 10 triggers per 5-min mark
static const int DHYN_TRIGGERS = 3;    // 3 triggers per minute
// ACTV: continuous (maxTriggers_ = 0 = unbounded).

void Haptics::fire(bool on)
{
    if (on) {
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
        instance.drv.run();                  // GO=1 — effect plays its own 1s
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
    triggerCount_ = 0;
    lingering_ = false;
    endLingerMs_ = 0;
    switch (cue_) {
    case CUE_GNRL_5MIN:
        maxTriggers_ = GNRL_TRIGGERS;
        break;
    case CUE_DHYN:
        maxTriggers_ = DHYN_TRIGGERS;
        break;
    case CUE_ACTV:
        maxTriggers_ = 0;   // continuous
        break;
    default:
        maxTriggers_ = 1;
        break;
    }
    // First trigger fires immediately (nextTriggerMs_ set in the past so the
    // first update() call's cadence check passes right away).
    nextTriggerMs_ = millis() - (HAPTIC_EFFECT_MS + HAPTIC_GAP_MS);
}

void Haptics::stop()
{
    if (active_) {
        fire(false);
    }
    active_ = false;
    cue_ = CUE_NONE;
    lingering_ = false;
    endLingerMs_ = 0;
}

void Haptics::update()
{
    if (!active_) return;

    uint32_t now = millis();

    // Linger phase (after the last trigger of a bounded cue): keep the watch
    // awake until the final effect's tail + margin passes, then go inactive.
    if (lingering_) {
        if ((int32_t)(now - endLingerMs_) >= 0) {
            active_ = false;
            cue_ = CUE_NONE;
            lingering_ = false;
            endLingerMs_ = 0;
        }
        return;
    }

    // Cadence: trigger -> effect plays (EFFECT_MS) -> wait (GAP_MS) ->
    // next trigger. nextTriggerMs_ = when the NEXT trigger fires.
    if (now - nextTriggerMs_ >= (HAPTIC_EFFECT_MS + HAPTIC_GAP_MS)) {
        fire(true);
        triggerCount_++;
        if (maxTriggers_ > 0 && triggerCount_ >= maxTriggers_) {
            // Bounded cue done (GNRL/DHYN). The last effect plays its own
            // duration; enter the linger so the final vibration tail isn't
            // cut by auto-sleep.
            lingering_ = true;
            endLingerMs_ = now + HAPTIC_EFFECT_MS + HAPTIC_END_LINGER_MS;
            return;
        }
        nextTriggerMs_ = now;
    }
}
