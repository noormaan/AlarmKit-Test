#include <LilyGoLib.h>
#include <LV_Helper.h>

void setup()
{
    // Enable Serial Monitor
    Serial.begin(115200);

    // Initialize the watch
    instance.begin();

    // Initialize LVGL
    beginLvglHelper(instance);

    // Set display brightness
    instance.setBrightness(DEVICE_MAX_BRIGHTNESS_LEVEL);

    // Create a single label
    lv_obj_t *label = lv_label_create(lv_screen_active());

    lv_label_set_text(label, "WATCHFUL");

    lv_obj_center(label);
}

void loop()
{
    lv_timer_handler();
    delay(2);
}