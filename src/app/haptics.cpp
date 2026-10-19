/**
 * Watchful Haptics — DRV2605 pattern driver implementation.
 *
 * TRIGGER-COUNT based (user spec 2026-08-11): effect 16 (1000ms Alert) owns
 * its own 1-second duration. The firmware only fires the trigger, waits a
 * fixed gap, and counts triggers per cue. No firmware-timed ON phase.
 *
 * DRIVE CONFIG (reworked 2026-10): LilyGoLib's initImpl() leaves the driver in
 * ERM OPEN-LOOP with factory-default voltages and no calibration. Open-loop
 * means the output simply follows the supply, so the buzz weakens as the
 * battery sags or the motor warms — "sometimes strong, sometimes not". We
 * instead auto-calibrate the motor and drive it CLOSED-LOOP (the chip regulates
 * to a constant amplitude using the motor's back-EMF), with RATED_VOLTAGE /
 * OD_CLAMP / OVERDRIVE configured explicitly (HAPTIC_* in haptics.h).
 *
 * The whole configuration is written by apply_config(), which runs at boot and
 * is re-applied after every sleep power-cycle (light sleep switches the driver
 * rail off, clearing its registers — the library's init even zeroes OVERDRIVE).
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

// Trigger counts per cue (user spec). GNRL was removed 2026-10.
static const int DHYN_TRIGGERS = 3;    // 3 triggers per cue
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

void Haptics::apply_config()
{
    // Drive voltage. In CLOSED-LOOP, RATED_VOLTAGE is the target the chip
    // regulates to and OD_CLAMP caps it; in OPEN-LOOP, OD_CLAMP alone sets the
    // drive level. Both come from the HAPTIC_* constants (haptics.h), so the
    // motor drive is configured here rather than inherited from chip defaults.
    drv_write_reg(DRV2605_REG_RATEDV, HAPTIC_RATED_VOLTAGE);
    drv_write_reg(DRV2605_REG_CLAMPV, HAPTIC_OD_CLAMP);

    // The auto-calibration results measured for THIS motor. Only meaningful
    // when calibration succeeded; without them the chip still drives (below).
    if (calibrated_) {
        drv_write_reg(DRV2605_REG_AUTOCALCOMP, calComp_);
        drv_write_reg(DRV2605_REG_AUTOCALEMP, calBemf_);
        drv_write_reg(DRV2605_REG_FEEDBACK, calFeedback_);
        drv_write_reg(DRV2605_REG_CONTROL1, calControl1_);
        drv_write_reg(DRV2605_REG_CONTROL2, calControl2_);
    }

    // ERM loop mode (CONTROL3 bit 5 = ERM_OPEN_LOOP). Closed-loop keeps the
    // buzz at a constant strength as the battery sags / the motor warms, but it
    // regulates from the auto-calibration data — if that failed, erm_open_loop()
    // falls back to open-loop. The register is written from an explicit
    // baseline (haptics.h) rather than read-modify-write, so a failed I2C read
    // can't leave garbage behind.
    calControl3_ = (uint8_t)(HAPTIC_CONTROL3_BASE |
                             (erm_open_loop() ? 0x20 : 0x00));
    drv_write_reg(DRV2605_REG_CONTROL3, calControl3_);

    // Overdrive kick (without it this motor spins but does not vibrate) and
    // INTTRIG playback from ROM library 1.
    drv_write_reg(DRV2605_REG_OVERDRIVE, HAPTIC_OVERDRIVE);
    drv_write_reg(DRV2605_REG_MODE, 0x00);      // internal trigger, out of standby
    drv_write_reg(DRV2605_REG_LIBRARY, 0x01);   // ROM library 1
}

void Haptics::calibrate()
{
    // Set the drive inputs BEFORE calibrating: the chip calibrates around
    // RATED_VOLTAGE / OD_CLAMP (previously these were left at the factory
    // defaults and never configured for this motor), and auto-cal runs with
    // the intended loop mode.
    calControl3_ = (uint8_t)(HAPTIC_CONTROL3_BASE |
                             (HAPTIC_ERM_OPEN_LOOP ? 0x20 : 0x00));
    drv_write_reg(DRV2605_REG_RATEDV, HAPTIC_RATED_VOLTAGE);
    drv_write_reg(DRV2605_REG_CLAMPV, HAPTIC_OD_CLAMP);
    drv_write_reg(DRV2605_REG_CONTROL3, calControl3_);

    // TI DRV2605 auto-calibration procedure (datasheet 7.5.6): ERM mode
    // (N_ERM_LRA=0, set by the library's useERM), mode = auto-calibration
    // (0x07), then GO = 1.
    drv_write_reg(DRV2605_REG_MODE, 0x07);
    drv_write_reg(DRV2605_REG_GO, 0x01);

    // Wait for GO to self-clear (calibration complete). Datasheet: up to
    // ~1.2s worst case (AUTO_CAL_TIME). Poll with a timeout.
    uint32_t start = millis();
    while (drv_read_reg(DRV2605_REG_GO) & 0x01) {
        if (millis() - start > 1500) break;   // safety timeout
        delay(10);
    }

    // DIAG_RESULT (status bit 3): 0 = passed, 1 = failed.
    uint8_t status = drv_read_reg(DRV2605_REG_STATUS);
    calibrated_ = !(status & 0x08);

    // Store the results (measured for this motor) so they can be re-applied
    // after every power-cycle.
    calRatedV_   = drv_read_reg(DRV2605_REG_RATEDV);
    calClamp_    = drv_read_reg(DRV2605_REG_CLAMPV);
    calComp_     = drv_read_reg(DRV2605_REG_AUTOCALCOMP);
    calBemf_     = drv_read_reg(DRV2605_REG_AUTOCALEMP);
    calFeedback_ = drv_read_reg(DRV2605_REG_FEEDBACK);
    calControl1_ = drv_read_reg(DRV2605_REG_CONTROL1);
    calControl2_ = drv_read_reg(DRV2605_REG_CONTROL2);
    // CONTROL3 is NOT read back: it is the value we set explicitly above, and
    // a failed read (0xFF) would otherwise poison the config we re-apply.

    Serial.printf("DRV2605 %s: RATED=%02X CLAMP=%02X COMP=%02X BEMF=%02X loop=%s\n",
                  calibrated_ ? "calibrated" : "calibration FAILED (DIAG_RESULT=1)",
                  calRatedV_, calClamp_, calComp_, calBemf_,
                  erm_open_loop() ? "open" : "closed");

    // Apply the working configuration (voltage, loop mode, results, kick).
    apply_config();
}

bool Haptics::apply_calibration()
{
    // ALWAYS restore the working configuration, calibration or not. Light
    // sleep switches the haptic rail off, which clears the chip's registers
    // (the library's init zeroes OVERDRIVE). Returning early when
    // !calibrated_ used to drop the overdrive kick after the first sleep and
    // leave the motor "spinning but not vibrating" with no error.
    apply_config();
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
    // A new cue picks up the latest gap setting (ACTV period step).
    if (pendingGapMs_) {
        gapMs_ = pendingGapMs_;
        pendingGapMs_ = 0;
    }
    // First trigger fires immediately (nextTriggerMs_ set in the past so the
    // first update() call's gap check passes right away).
    nextTriggerMs_ = millis() - gapMs_;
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
            // The gap that follows this trigger picks up any pending change
            // (ACTV period step), so it never cuts the trigger short.
            if (pendingGapMs_) {
                gapMs_ = pendingGapMs_;
                pendingGapMs_ = 0;
            }
        } else if ((int32_t)(now - burstNextMs_) >= 0) {
            fire(true);                      // boosted re-fire
            burstCount_++;
            burstNextMs_ = now + HAPTIC_BURST_PERIOD_MS;
        }
        return;
    }

    // Not bursting: start the next trigger once the gap has elapsed. The gap is
    // gapMs_ (default HAPTIC_GAP_MS; ACTV raises it with its period step).
    if ((int32_t)(now - nextTriggerMs_) >= (int32_t)gapMs_) {
        fire(true);                       // first fire of this trigger
        burstCount_ = 1;
        burstNextMs_ = now + HAPTIC_BURST_PERIOD_MS;
        onStartMs_ = now;                 // ON window starts now
    }
}
