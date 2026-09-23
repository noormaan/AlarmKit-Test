/**
 * Watchful Mode State — implementation.
 *
 * C3 + user decision (2026-08-07): every boot starts in GNRL. The active
 * mode is NOT persisted across reboots — the watch always boots to GNRL,
 * regardless of what mode was active before power-off. (This also matches
 * C3's "reboot resets to GNRL" for STOP, extended to all modes.)
 */

#include "modes.h"

void ModeState::init()
{
    active_ = MODE_GNRL;
    output_ = OUTPUT_VIB;
    volume_ = VOLUME_DEFAULT;   // nothing is persisted; boot starts at 50%
}

void ModeState::set(int mode)
{
    if (mode < 0 || mode >= MODE_COUNT) {
        return;
    }
    // A newly selected mode always starts alerting by vibration; the user
    // must tap the selected row again to switch it to sound.
    if (mode != active_) {
        output_ = OUTPUT_VIB;
    }
    active_ = mode;
}
