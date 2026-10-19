/**
 * Watchful Sound — implementation (see sound.h).
 */

#include "sound.h"

#include <LilyGoLib.h>
#include <Arduino.h>

#include "bell_pcm.h"

// Bell format (must match bell_pcm.h).
#define SAMPLE_RATE 48000

// Stereo frames written per update(). ~21ms at 48kHz — larger than the loop
// period so the I2S DMA ring never underruns between calls. write() blocks
// until the data is queued, which self-paces playback to real time.
#define CHUNK_FRAMES 1024

// Let the amp wake before the first samples (datasheet enable time ~10ms).
#define AMP_WAKE_MS 15

// Let the DMA ring empty after the last sample before cutting the rail.
#define AMP_DRAIN_MS 60

static int16_t stereoBuf[CHUNK_FRAMES * 2];   // L,R interleaved

void Sound::begin()
{
    instance.powerControl(POWER_SPEAK, false);
    instance.player.configureTX(SAMPLE_RATE, I2S_DATA_BIT_WIDTH_16BIT,
                                I2S_SLOT_MODE_STEREO);
}

void Sound::start(CueType cue)
{
    int repeats;
    switch (cue) {
    case CUE_DHYN:      repeats = 1;  break;
    case CUE_ACTV:      repeats = -1; break;   // continuous
    default:            return;
    }

    stop();

    // Re-assert the I2S format (the peripheral state can be lost across a
    // light-sleep cycle) and power the speaker rail.
    instance.player.configureTX(SAMPLE_RATE, I2S_DATA_BIT_WIDTH_16BIT,
                                I2S_SLOT_MODE_STEREO);
    instance.powerControl(POWER_SPEAK, true);
    delay(AMP_WAKE_MS);

    // A new play picks up the latest volume setting.
    volume_ = pendingVolume_;
    repeatsLeft_ = repeats;
    pos_ = 0;
    draining_ = false;
    active_ = true;
    Serial.printf("Sound start: cue=%d repeats=%d\n", (int)cue, repeats);
}

void Sound::set_volume(int pct)
{
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    // Pending: applied at the next play / repetition, so the bell already
    // sounding keeps the volume it started with.
    pendingVolume_ = pct;
}

void Sound::stop()
{
    if (!active_) return;
    active_ = false;
    draining_ = false;
    inGap_ = false;
    repeatsLeft_ = 0;
    pos_ = 0;
    instance.powerControl(POWER_SPEAK, false);
}

void Sound::update()
{
    if (!active_) return;

    uint32_t now = millis();

    // Inter-ring gap for a looping cue (ACTV period step): the bell has
    // finished, so keep the I2S ring fed with silence until the step elapses,
    // then start the next ring. The gap is counted AFTER the bell, so the step
    // is the silence between rings (the bell is ~6.2 s, not 1 s).
    if (inGap_) {
        if ((int32_t)(now - gapEndMs_) >= 0) {
            inGap_ = false;
            volume_ = pendingVolume_;
            pos_ = 0;
        } else {
            for (int i = 0; i < CHUNK_FRAMES * 2; i++) {
                stereoBuf[i] = 0;
            }
            instance.player.write((const uint8_t *)stereoBuf, CHUNK_FRAMES * 4);
            return;
        }
    }

    // Tail drain: the rail is cut once the queued audio has had time to play.
    if (draining_) {
        if ((int32_t)(now - drainEndMs_) >= 0) {
            stop();
        }
        return;
    }

    uint32_t frames = CHUNK_FRAMES;
    if (pos_ + frames > BELL_PCM_SAMPLES) {
        frames = BELL_PCM_SAMPLES - pos_;
    }

    // Mono PCM -> interleaved stereo (both slots), so the amp sees the full
    // amplitude regardless of its channel-select configuration, scaled by the
    // current volume (the amp has no gain register). volume_ <= 100, so this
    // only attenuates — no clipping.
    for (uint32_t i = 0; i < frames; i++) {
        int32_t v = ((int32_t)BELL_PCM[pos_ + i] * volume_) / 100;
        stereoBuf[i * 2]     = (int16_t)v;
        stereoBuf[i * 2 + 1] = (int16_t)v;
    }

    instance.player.write((const uint8_t *)stereoBuf, frames * 4);
    pos_ += frames;

    if (pos_ >= BELL_PCM_SAMPLES) {
        if (repeatsLeft_ > 0) {
            repeatsLeft_--;
        }
        if (repeatsLeft_ == 0) {
            draining_ = true;
            drainEndMs_ = now + AMP_DRAIN_MS;
        } else {
            // Next repetition (or continuous loop): pick up any pending volume
            // change at the round boundary, never mid-strike. A looping cue
            // with a step waits out the gap first (counted after the bell).
            volume_ = pendingVolume_;
            if (loopGapMs_ > 0) {
                inGap_ = true;
                gapEndMs_ = now + loopGapMs_;
            } else {
                pos_ = 0;
            }
        }
    }
}
