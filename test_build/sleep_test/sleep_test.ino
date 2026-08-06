/**
 * Hardware Validation — Light Sleep with Timer Wake (proven method)
 * Watchful V1 (LILYGO T-Watch S3 / SX1262)
 *
 * Uses the PROVEN-WORKING method from the earlier 3s timer experiment:
 * light sleep with ESP32 timer wake (NOT the RTC alarm INT, which gave
 * wake cause 0 = undefined / no reliable wake).
 *
 * This is the model the interval engine will use:
 *   - Sleep with a timer wake (every 30s)
 *   - On wake, check the RTC clock
 *   - If a haptic cue is due, fire it; else re-sleep with the timer
 *
 * Test flow (read result from the WATCH SCREEN):
 *   1. Boot -> black screen with a big ticking clock (LVGL font)
 *   2. Clock ticks ~30s (proves RTC works), status "AWAKE"
 *   3. Enters light sleep with TIMER wake (30s) -> screen dark
 *   4. Timer wakes it -> screen back, clock advanced ~30s, status "WAKE-TIMER"
 *   5. Re-sleeps with timer again (loops), so you can watch multiple
 *      sleep/wake cycles on the watch itself.
 *
 * No touch needed. Wake cause printed to serial for the record.
 */

#include <LilyGoLib.h>
#include <LV_Helper.h>
#include <time.h>

#define AWAKE_MS     30000UL          // stay awake 30s first
#define TIMER_WAKE_US (30ULL * 1000000ULL)  // 30s timer wake

int phase = 0;
uint32_t phaseStartMs = 0;
int wakeCount = 0;

lv_obj_t *clockLabel = NULL;
lv_obj_t *statusLabel = NULL;

void draw_clock()
{
    struct tm timeinfo;
    instance.rtc.getDateTime(&timeinfo);
    char buf[16];
    snprintf(buf, sizeof(buf), "%02d:%02d:%02d", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    lv_label_set_text(clockLabel, buf);
}

void setup()
{
    Serial.begin(115200);
    delay(200);
    Serial.println("\nWatchful Light Sleep + Timer Wake Test");

    instance.begin();
    beginLvglHelper(instance);
    instance.setBrightness(DEVICE_MAX_BRIGHTNESS_LEVEL);

    // Black background.
    lv_obj_t *scr = lv_screen_active();
    lv_obj_set_style_bg_color(scr, lv_color_black(), 0);
    lv_obj_set_style_bg_opa(scr, LV_OPA_COVER, 0);

    // Big ticking clock.
    clockLabel = lv_label_create(scr);
    lv_obj_set_style_text_color(clockLabel, lv_color_white(), 0);
    lv_obj_set_style_text_font(clockLabel, &lv_font_montserrat_48, 0);
    lv_obj_center(clockLabel);

    // Status line.
    statusLabel = lv_label_create(scr);
    lv_obj_set_style_text_color(statusLabel, lv_color_white(), 0);
    lv_obj_set_style_text_font(statusLabel, &lv_font_montserrat_14, 0);
    lv_obj_align(statusLabel, LV_ALIGN_BOTTOM_MID, 0, -30);

    lv_obj_invalidate(scr);
    lv_timer_handler();

    // Log RTC time at boot.
    struct tm timeinfo;
    instance.rtc.getDateTime(&timeinfo);
    Serial.printf("RTC at boot: %04d-%02d-%02d %02d:%02d:%02d\n",
                  1900 + timeinfo.tm_year, timeinfo.tm_mon + 1, timeinfo.tm_mday,
                  timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);
    lv_label_set_text(statusLabel, "AWAKE - sleep in 30s");

    phaseStartMs = millis();
    Serial.println("Setup complete. Clock ticking. Will sleep (timer wake) in 30s.");
}

void loop()
{
    instance.loop();
    lv_timer_handler();

    // Always keep the clock ticking while awake.
    draw_clock();

    if (phase == 0) {
        // Stay awake 30s, then start the sleep/wake loop.
        if (millis() - phaseStartMs >= AWAKE_MS) {
            phase = 1;
            Serial.println("30s elapsed. Entering light sleep loop (timer wake 30s)...");
        }
    }

    if (phase == 1) {
        // Sleep with timer wake; on wake, update screen, re-sleep.
        wakeCount++;
        lv_label_set_text_fmt(statusLabel, "SLEEPING %d (30s timer wake)", wakeCount);
        lv_timer_handler();
        Serial.printf("Sleep cycle %d: entering light sleep (timer wake)...\n", wakeCount);

        instance.powerControl(POWER_DISPLAY_BACKLIGHT, false);

        esp_sleep_enable_timer_wakeup(TIMER_WAKE_US);
        esp_light_sleep_start();

        instance.powerControl(POWER_DISPLAY_BACKLIGHT, true);

        // Woke by timer.
        esp_sleep_wakeup_cause_t cause = esp_sleep_get_wakeup_cause();
        draw_clock();
        lv_label_set_text_fmt(statusLabel, "WAKE %d - timer (clock advanced?)", wakeCount);
        lv_timer_handler();

        Serial.printf("Wake %d: cause=%d. Time now: ", wakeCount, (int)cause);
        struct tm timeinfo;
        instance.rtc.getDateTime(&timeinfo);
        Serial.printf("%02d:%02d:%02d\n", timeinfo.tm_hour, timeinfo.tm_min, timeinfo.tm_sec);

        if (cause == ESP_SLEEP_WAKEUP_TIMER) {
            Serial.println("[PASS] Timer wake works (light sleep + timer = viable for haptics).");
        } else {
            Serial.printf("[INFO] Wake cause %d (not timer) — still woke.\n", (int)cause);
        }

        // Show the wake state ~3s so the user can read the advanced clock,
        // then re-sleep (loop continues, demonstrating the interval-engine model).
        delay(3000);
    }

    delay(50);
}
