# N976N (`d2x`) Headless LineageOS 23.2 / Android 16 USB ADB & Recovery Patch Kit

Fixes missing USB ADB on headless Samsung Galaxy Note 10+ 5G (`SM-N976N` / `d2x`, `lcdtype=-1`) running LineageOS 23.2 (Android 16) with KernelSU.

## Root Cause
1. `/vendor/etc/init/init.exynos9820.usb.rc` sets `sys.usb.configfs=2` (USB Gadget HAL), so AOSP `init.usb.configfs.rc` (`sys.usb.configfs=1`) never triggers `start adbd`.
2. `/vendor/etc/vintf/manifest.xml` declares `vendor.lineage.touch` (`IHighTouchPollingRate/default`) and `vendor.lineage.livedisplay`. On headless panels (`lcdtype=-1`), those HALs never register, causing `InputMethodManagerService.updateTouchPollingRate()` -> `LineageHardwareManager.getAIDLService()` -> `ServiceManager.waitForDeclaredService()` to deadlock `system_server`'s main thread until `Watchdog` kills it every 66s (soft-bootloop, `bootanim` stuck, `sys.boot_completed` never set).
3. `/system_ext/etc/build.prop` ships `ro.adb.secure=1`, overriding `/system/build.prop`.

## Contents
| Path | Purpose |
| :--- | :--- |
| `system/etc/init/headless_usb.rc` | Bind-mounts `headless_vendor_manifest.xml` on `post-fs`, sets `persist.sys.usb.config=mtp,adb`, and launches `usb_diag.sh` in `u:r:su:s0` on `boot` |
| `system/etc/headless_vendor_manifest.xml` | Patched `/vendor/etc/vintf/manifest.xml` with `vendor.lineage.touch` and `vendor.lineage.livedisplay` removed |
| `system/bin/usb_diag.sh` | Starts `adbd`, waits for `/dev/usb-ffs/adb/ep1`, binds `ffs.adb` to `/config/usb_gadget/g1/configs/b.1/function1`, and rebinds `10c00000.dwc3` `UDC` |
| `system/addon.d/99-headless-survival.sh` | Preserves `headless_usb.rc`, `usb_diag.sh`, and `boot` across LineageOS OTAs |
| `tools/dm_map.c` | Static ARM64 recovery utility (`DM_VERSION 4.0.0`) to map `super` (`/dev/block/sda26`) dynamic partitions without `losetup` 4K UFS `I/O error` |

## Recovery Deployment (Dynamic `super` Partitions)
```sh
aarch64-linux-gnu-gcc -O2 -static -o dm_map tools/dm_map.c
# Parse LP metadata from /dev/block/sda26, then map system & system_ext rw:
./dm_map system /dev/block/sda26 <start_sector> <num_sectors> rw
mount -o rw /dev/block/dm-0 /mnt/sys
# Install system/etc/init/headless_usb.rc (0644, u:object_r:system_file:s0)
# Install system/bin/usb_diag.sh (0755, u:object_r:system_file:s0)
# Set ro.adb.secure=0 in /system_ext/etc/build.prop
```

Created by Antigravity & Q.S@RDOR
