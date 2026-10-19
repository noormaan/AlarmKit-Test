/**
 * Watchful Mode State — implementation.
 *
 * Every boot starts in DHYN. The active mode is NOT persisted across reboots,
 * regardless of what mode was active before power-off. (GNRL was removed
 * 2026-10, so boot starts in the first mode instead.)
 */

#include "modes.h"

void ModeState::init()
{
    active_ = MODE_DHYN;        // boot mode (GNRL removed 2026-10)
    output_ = OUTPUT_VIB;
    volume_ = VOLUME_DEFAULT;   // nothing is persisted
    actv_step_ = ACTV_STEP_DEFAULT;   // 10 s between pulses
    dhy_step_ = DHY_STEP_DEFAULT;     // every minute
}

void ModeState::set(int mode, bool resetOutput)
{
    if (mode < 0 || mode >= MODE_COUNT) {
        return;
    }
    // A newly selected mode normally starts alerting by vibration; the user
    // must tap the selected row again to switch it to sound. Entering SLEP
    // passes resetOutput=false so it inherits the current output.
    if (resetOutput && mode != active_) {
        output_ = OUTPUT_VIB;
    }
    active_ = mode;
}
