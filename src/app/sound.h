/**
 * Watchful Sound — MAX98357A speaker driver for the bell alert.
 *
 * Plays the embedded Bell.wav (16-bit mono 48kHz PCM) on the T-Watch S3's
 * I2S amplifier as an alternative to the vibration output. Selection is the
 * Mode Selector's filled-circle state (see ModeState::output()).
 *
 * NON-BLOCKING: update() streams ~21ms of audio per call and is polled from
 * the main loop. It is deliberately driven ONLY by the loop — never gated on
 * touch/input state. (An early test build tied streaming to a touch poll and
 * felt like "hold the screen to keep playing"; that must never return.)
 *
 * Patterns (user spec, mirroring the haptics cues; GNRL removed 2026-10):
 *   DHYN: 1 play per DHYN cue (every DHYN period, 1..10 min)
 *   ACTV: continuous loop while ACTV is selected
 *   SLEP/STOP: none
 *
 * The speaker rail (POWER_SPEAK) is powered only while playing; after the
 * last sample is queued the DMA ring is allowed to drain before the rail is
 * cut, so the bell's decay isn't clipped.
 */

#ifndef WATCHFUL_SOUND_H
#define WATCHFUL_SOUND_H

#include <stdint.h>
#include "interval.h"   // CueType

class Sound {
public:
    // One-time setup: rail off, I2S TX retuned to the bell's format.
    void begin();

    // Set the playback volume, 0..100 (%). The MAX98357A has no gain register,
    // so the PCM is scaled in software as it is copied to the I2S ring.
    //
    // The value is PENDING: it takes effect at the start of the next play and,
    // for a looping cue (ACTV), at the next repetition. A bell already sounding
    // finishes at the volume it started with — changing it mid-strike would be
    // audible as a step in the decay.
    void set_volume(int pct);

    // Gap between repetitions of a LOOPING cue (ACTV period step), in ms.
    // It is counted AFTER the bell finishes, so the step is the silence between
    // rings (the bell itself is ~6.2 s, not 1 s). 0 = loop back-to-back.
    // Applies from the next repetition, never mid-ring.
    void set_loop_gap_ms(uint32_t ms) { loopGapMs_ = ms; }

    // Start the cue's sound pattern (stops any running playback first).
    void start(CueType cue);

    // Stop immediately (tap / mode switch).
    void stop();

    // True while playing or draining the amp tail.
    bool active() const { return active_; }

    // Poll every loop: stream the next chunk. Never gated on input.
    void update();

private:
    bool active_ = false;
    int repeatsLeft_ = 0;       // plays remaining; -1 = loop forever
    uint32_t pos_ = 0;          // next mono sample index
    bool draining_ = false;     // last sample queued; wait out the DMA tail
    uint32_t drainEndMs_ = 0;
    int volume_ = 100;          // volume the current play started with
    int pendingVolume_ = 100;   // applied at the next play / repetition
    uint32_t loopGapMs_ = 0;    // silence between loop repetitions (ACTV step)
    bool inGap_ = false;        // waiting out the inter-ring gap
    uint32_t gapEndMs_ = 0;     // when the gap ends
};

#endif // WATCHFUL_SOUND_H
