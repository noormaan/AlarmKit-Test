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
}

void ModeState::set(int mode)
{
    if (mode < 0 || mode >= MODE_COUNT) {
        return;
    }
    active_ = mode;
}
