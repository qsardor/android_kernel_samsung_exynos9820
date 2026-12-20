#!/system/bin/sh
# Headless Appliance Guardian & Anti-Lockscreen
(
    while [ "$(getprop sys.boot_completed)" != "1" ]; do
        sleep 2
    done

    # 1. Zero Display/Sleep Timeouts & Keyguard
    settings put global stay_on_while_plugged_in 7
    settings put system screen_off_timeout 2147483647
    settings put secure doze_enabled 0
    settings put secure doze_always_on 0
    settings put secure screensaver_enabled 0
    dumpsys deviceidle disable
    locksettings set-disabled true
    wm dismiss-keyguard

    # 2. Provisioning & ADB
    settings put global device_provisioned 1
    settings put secure user_setup_complete 1
    settings put global adb_enabled 1
    setprop persist.sys.usb.config mtp,adb
    setprop sys.usb.config mtp,adb

    # 3. SEC battery store mode
    echo 1 > /sys/class/power_supply/battery/store_mode 2>/dev/null

    # 4. Watchdog loop for USB keeping MTP/ADB alive
    while true; do
        sleep 5
        echo 1 > /sys/class/usb_notify/usb_control/usb_data_enabled 2>/dev/null
        setprop persist.sys.usb.config mtp,adb
    done
) &
