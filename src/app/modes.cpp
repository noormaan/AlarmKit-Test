/**
 * Watchful Mode State — implementation (NVS persistence).
 */

#include "modes.h"

#include <Preferences.h>

// NVS namespace + key for the active mode.
static const char *NVS_NS = "watchful";
static const char *NVS_KEY_MODE = "mode";

void ModeState::init()
{
    Preferences prefs;
    prefs.begin(NVS_NS, true);  // read-only
    int saved = prefs.getInt(NVS_KEY_MODE, MODE_GNRL);
    prefs.end();

    // Validate range.
    if (saved < 0 || saved >= MODE_COUNT) {
        saved = MODE_GNRL;
    }
    // STOP never survives reboot (C3): reset to GNRL.
    if (saved == MODE_STOP) {
        saved = MODE_GNRL;
    }
    active_ = saved;
}

void ModeState::set(int mode)
{
    if (mode < 0 || mode >= MODE_COUNT) {
        return;
    }
    active_ = mode;

    // Persist. STOP is stored (so a later set() knows), but init() never
    // restores it — a reboot always lands on GNRL (C3).
    Preferences prefs;
    prefs.begin(NVS_NS, false);  // read-write
    prefs.putInt(NVS_KEY_MODE, mode);
    prefs.end();
}
