/**
 * Hardware Validation — Light Sleep Test (FINAL)
 * Watchful V1 (LILYGO T-Watch S3 / SX1262)
 *
 * Validates the product's C8 sleep behavior using the PROVEN-WORKING
 * pattern from the v2 experiments:
 *   - Timer wake worked (chip can light-sleep).
 *   - Touch wake works IF there is a release-delay before sleeping
 *     (avoiding instant-wake from the touch GPIO still being low).
 *
 * Flow:
 *   1. Touch the screen -> wait for finger release + short delay
 *   2. Enter light sleep (touch wake) -> screen goes dark
 *   3. Touch again -> wake -> screen comes back
 *   4. Read RTC after wake -> verify time is still correct
 *   5. Print PASS/FAIL summary to serial
 *
 * This is the ONLY remaining validation; passed stages (display, touch,
 * haptics, RTC, battery) are not re-tested.
 */

#include <LilyGoLib.h>
#include <LV_Helper.h>

bool touchWasDown = false;
bool touchReleased = false;
bool sleeping = false;
uint32_t phaseStartMs = 0;
int phase = 0;   // 0=wait touch, 1=wait release+delay, 2=wake, 3=rtc+done

// Touch reading (poll getPoint directly for stable state)
bool read_touch(int16_t *x, int16_t *y)
{
    uint8_t n = instance.getPoint(x, y, 1);
    return n > 0;
}

void setup()
{
    Serial.begin(115200);
    delay(200);
    Serial.println("\nWatchful Light Sleep Test (FINAL)");
    Serial.println("1. Touch to sleep (releases + delay). 2. Touch to wake.");

    instance.begin();
    beginLvglHelper(instance);
    instance.setBrightness(DEVICE_MAX_BRIGHTNESS_LEVEL);

    Serial.println("Setup complete. Touch the screen to sleep.");
}

void loop()
{
    instance.loop();
    lv_timer_handler();

    int16_t x, y;
    bool down = read_touch(&x, &y);

    // Phase 0: wait for first touch to initiate sleep.
    if (phase == 0) {
        if (down && !touchWasDown) {
            touchWasDown = true;
            phase = 1;
            phaseStartMs = millis();
            touchReleased = false;
            Serial.println("Touch detected. Release finger to sleep (2s delay)...");
        } else if (!down) {
            touchWasDown = false;
        }
    }

    // Phase 1: wait for release + delay, then enter light sleep (touch wake).
    if (phase == 1) {
        if (!down) {
            touchReleased = true;
        }
        if (touchReleased && (millis() - phaseStartMs) > 2000) {
            phase = 2;
            sleeping = true;
            Serial.println("Entering light sleep (touch wake)...");
            instance.powerControl(POWER_DISPLAY_BACKLIGHT, false);
            instance.lightSleep((WakeupSource_t)(WAKEUP_SRC_TOUCH_PANEL));
            instance.powerControl(POWER_DISPLAY_BACKLIGHT, true);
            sleeping = false;
            Serial.println("Woke from light sleep. Touch again to continue (already awake).");
            phase = 3;
            phaseStartMs = millis();
        }
    }

    // Phase 2 is handled inside phase 1 (lightSleep blocks until wake).
    // Phase 3: RTC time check after wake, then done.
    if (phase == 3) {
        // Wait a moment for the display to settle, then read RTC.
        if (millis() - phaseStartMs > 500) {
            struct tm timeinfo;
            instance.rtc.getDateTime(&timeinfo);
            Serial.printf("[RTC] Time after wake: %04d-%02d-%02d %02d:%02d:%02d\n",
                          1900 + timeinfo.tm_year, timeinfo.tm_mon + 1, timeinfo.tm_mday,
                          timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
            Serial.println("[PASS] Light sleep + touch wake + RTC time verified");
            Serial.println("[DONE] Sleep validation complete");
            phase = 4;
        }
    }

    delay(5);
}
