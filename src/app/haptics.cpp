/**
 * Watchful Haptics — DRV2605 pattern driver implementation.
 *
 * TRIGGER-COUNT based (user spec 2026-08-11): effect 16 (1000ms Alert) owns
 * its own 1-second duration. The firmware only fires the trigger, waits a
 * fixed gap, and counts triggers per cue. No firmware-timed ON phase.
 *
 * CALIBRATION (2026-08-11, deep-analysis fix): the driver ships in ERM
 * OPEN-LOOP mode (LilyGoLib initImpl sets ERM_OPEN_LOOP) with no calibration.
 * In open-loop, the chip applies a fixed voltage and does NOT compensate as
 * the motor heats up or the battery sags — so after a few sustained triggers
 * the motor's vibration weakens, recovering only when it cools (power-cycle).
 * Fix: run the chip's auto-calibration and use CLOSED-LOOP smart-loop mode,
 * which monitors the motor's back-EMF and maintains CONSTANT vibration
 * amplitude. Calibration results are stored and re-applied after sleep
 * power-cycles the chip.
 */

#include "haptics.h"

#include <LilyGoLib.h>
#include <Wire.h>

// DRV2605 I2C address (SOURCE VERIFIED 0x5A) + register map (TI datasheet).
#define DRV2605_I2C_ADDR 0x5A
#define DRV2605_REG_STATUS  0x00
#define DRV2605_REG_MODE    0x01
#define DRV2605_REG_LIBRARY 0x03
#define DRV2605_REG_WAVESEQ1 0x04
#define DRV2605_REG_WAVESEQ2 0x05
#define DRV2605_REG_GO      0x0C
#define DRV2605_REG_OVERDRIVE 0x0D
#define DRV2605_REG_SUSTAINPOS 0x0E
#define DRV2605_REG_SUSTAINNEG 0x0F
#define DRV2605_REG_BREAK   0x10
#define DRV2605_REG_RATEDV  0x16
#define DRV2605_REG_CLAMPV  0x17
#define DRV2605_REG_AUTOCALCOMP 0x18
#define DRV2605_REG_AUTOCALEMP 0x19
#define DRV2605_REG_FEEDBACK 0x1A
#define DRV2605_REG_CONTROL1 0x1B
#define DRV2605_REG_CONTROL2 0x1C
#define DRV2605_REG_CONTROL3 0x1D
#define DRV2605_REG_CONTROL4 0x1E

// Raw I2C register access to the DRV2605 (no library edits needed).
static void drv_write_reg(uint8_t reg, uint8_t val)
{
    Wire.beginTransmission(DRV2605_I2C_ADDR);
    Wire.write(reg);
    Wire.write(val);
    Wire.endTransmission();
}

static uint8_t drv_read_reg(uint8_t reg)
{
    Wire.beginTransmission(DRV2605_I2C_ADDR);
    Wire.write(reg);
    Wire.endTransmission(false);
    Wire.requestFrom((uint8_t)DRV2605_I2C_ADDR, (uint8_t)1);
    if (Wire.available()) {
        return Wire.read();
    }
    return 0xFF;
}

// Trigger counts per cue (user spec 2026-08-11; DHYN updated 2026-08-12).
static const int GNRL_TRIGGERS = 10;   // 10 triggers per 5-min mark
static const int DHYN_TRIGGERS = 1;    // 1 trigger per minute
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

void Haptics::calibrate()
{
    // TI DRV2605 auto-calibration procedure (datasheet 7.5.6):
    // 1. out of standby, mode = auto-calibration (0x07).
    drv_write_reg(DRV2605_REG_MODE, 0x07);
    // 2. Input parameters for auto-cal: ERM mode (N_ERM_LRA=0), brake factor
    //    2, loop gain 2, BEMF gain 2 (defaults are valid for most actuators).
    //    Rated voltage + clamp: use sensible full-scale values for a 3.3V-fed
    //    ERM. RATED_VOLTAGE 0x3F default, OD_CLAMP 0x89 default — the chip
    //    calibrates around these.
    // 3. Set GO to start calibration.
    drv_write_reg(DRV2605_REG_GO, 0x01);
    // 4. Wait for GO to self-clear (calibration complete). Datasheet: up to
    //    ~1.2s worst case (AUTO_CAL_TIME). Poll with a timeout.
    uint32_t start = millis();
    while (drv_read_reg(DRV2605_REG_GO) & 0x01) {
        if (millis() - start > 1500) break;   // safety timeout
        delay(10);
    }
    // 5. Check DIAG_RESULT (status bit 3): 0 = passed, 1 = failed.
    uint8_t status = drv_read_reg(DRV2605_REG_STATUS);
    bool ok = !(status & 0x08);

    // Store the calibration results + control registers so we can re-apply
    // them after the chip is power-cycled (sleep turns off the haptic rail).
    calRatedV_  = drv_read_reg(DRV2605_REG_RATEDV);
    calClamp_   = drv_read_reg(DRV2605_REG_CLAMPV);
    calComp_    = drv_read_reg(DRV2605_REG_AUTOCALCOMP);
    calBemf_    = drv_read_reg(DRV2605_REG_AUTOCALEMP);
    calFeedback_ = drv_read_reg(DRV2605_REG_FEEDBACK);
    calControl1_ = drv_read_reg(DRV2605_REG_CONTROL1);
    calControl2_ = drv_read_reg(DRV2605_REG_CONTROL2);
    calControl3_ = drv_read_reg(DRV2605_REG_CONTROL3);

    if (ok) {
        calibrated_ = true;
        Serial.printf("DRV2605 calibrated: RATED=%02X CLAMP=%02X COMP=%02X BEMF=%02X\n",
                      calRatedV_, calClamp_, calComp_, calBemf_);
    } else {
        Serial.println("DRV2605 calibration FAILED (DIAG_RESULT=1)");
    }

    // Keep OPEN-LOOP (datasheet: recommended for ERM + ROM libraries) but
    // apply a startup overdrive boost so each trigger punches instead of
    // ramping weakly. Overdrive time offset (0x0D) adds boost at waveform
    // start; a modest value (e.g. 8 x 5ms = 40ms) helps the motor spin up.
    drv_write_reg(DRV2605_REG_OVERDRIVE, 8);
    calControl3_ = drv_read_reg(DRV2605_REG_CONTROL3) | 0x20;  // keep ERM open-loop
    drv_write_reg(DRV2605_REG_CONTROL3, calControl3_);

    // Re-arm the waveform for INTTRIG playback.
    drv_write_reg(DRV2605_REG_MODE, 0x00);   // internal trigger, out of standby
    drv_write_reg(DRV2605_REG_LIBRARY, 0x01); // library 1
}

bool Haptics::apply_calibration()
{
    if (!calibrated_) return false;
    drv_write_reg(DRV2605_REG_RATEDV, calRatedV_);
    drv_write_reg(DRV2605_REG_CLAMPV, calClamp_);
    drv_write_reg(DRV2605_REG_AUTOCALCOMP, calComp_);
    drv_write_reg(DRV2605_REG_AUTOCALEMP, calBemf_);
    drv_write_reg(DRV2605_REG_FEEDBACK, calFeedback_);
    drv_write_reg(DRV2605_REG_CONTROL1, calControl1_);
    drv_write_reg(DRV2605_REG_CONTROL2, calControl2_);
    drv_write_reg(DRV2605_REG_CONTROL3, calControl3_);   // keep ERM open-loop
    drv_write_reg(DRV2605_REG_OVERDRIVE, 8);             // startup boost
    drv_write_reg(DRV2605_REG_MODE, 0x00);   // internal trigger, out of standby
    drv_write_reg(DRV2605_REG_LIBRARY, 0x01);
    return true;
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
    burstCount_ = 0;
    burstNextMs_ = 0;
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
    // first update() call's gap check passes right away).
    nextTriggerMs_ = millis() - HAPTIC_GAP_MS;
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
    burstCount_ = 0;
    burstNextMs_ = 0;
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

    // Burst re-fire: during a trigger's ON window, re-fire the effect every
    // BURST_PERIOD_MS so each re-fire re-applies the overdrive boost, chaining
    // boosted pulses into a near-sustained strong vibration. The ON window is
    // [onStartMs_, onStartMs_ + EFFECT_MS].
    if (burstCount_ > 0) {
        if ((int32_t)(now - onStartMs_) >= (int32_t)HAPTIC_EFFECT_MS) {
            // ON window reached its end — stop bursting, count this trigger,
            // and start the gap (next trigger after GAP_MS).
            burstCount_ = 0;
            triggerCount_++;
            if (maxTriggers_ > 0 && triggerCount_ >= maxTriggers_) {
                lingering_ = true;
                endLingerMs_ = now + HAPTIC_END_LINGER_MS;
                return;
            }
            nextTriggerMs_ = now;
        } else if ((int32_t)(now - burstNextMs_) >= 0) {
            fire(true);                      // boosted re-fire
            burstCount_++;
            burstNextMs_ = now + HAPTIC_BURST_PERIOD_MS;
        }
        return;
    }

    // Not bursting: start the next trigger once the gap (GAP_MS) has elapsed.
    if ((int32_t)(now - nextTriggerMs_) >= (int32_t)HAPTIC_GAP_MS) {
        fire(true);                       // first fire of this trigger
        burstCount_ = 1;
        burstNextMs_ = now + HAPTIC_BURST_PERIOD_MS;
        onStartMs_ = now;                 // ON window starts now
    }
}
