# SM-N976N (`d2x`) Headless LineageOS 23.2 & KernelSU Master Dossier

> **Purpose:** Complete engineering context for rebuilding the `exynos9825` (`d2x`) kernel and maintaining headless LineageOS 23.2 (Android 16) on Samsung Galaxy Note 10+ 5G Korea (`SM-N976N`).

## 1. Device & Hardware Identity
- **Model / Codename:** Samsung Galaxy Note 10+ 5G Korea (`SM-N976N`, `d2x`, `exynos9825`, `R3CM802JJ4D`)
- **Headless State:** Physical OLED + touchscreen digitizer disconnected (`lcdtype=-1`, `DISP:ERR:s6e3ha9_probe: panel was not connected`).
- **OS:** Official LineageOS 23.2 (Android 16, Dec 6 build `BP4A.251205.006`, `userdebug`).
- **Critical Partitions:**
  - `boot`: `/dev/block/by-name/boot` (`/dev/block/sda14`)
  - `recovery`: `/dev/block/by-name/recovery` (`/dev/block/sda15`) — **MUST NEVER BE OVERWRITTEN**
  - `super`: `/dev/block/sda26` (4K UFS sectors — do NOT use `losetup`; use `headless_patches/tools/dm_map.c` with `DM_VERSION 4.0.0`):
    - `system`: start sector `2048`, length `2234896`
    - `vendor`: start sector `2237440`, length `390624` (`erofs`, `ro`)
    - `product`: start sector `2628608`, length `4962424`
    - `odm`: start sector `7591936`, length `2040`
    - `system_ext`: start sector `7593984`, length `1131744`
  - `cache`: `/dev/block/sda29` (`ext4`, unencrypted, writable in both Android `su` and Recovery)

## 2. Verified Known-Good Baselines
- **Working `boot.img`:** `Oct 16` kernel (`Linux localhost 4.14.356-openela-rc1 #2 SMP PREEMPT Fri Oct 16 01:09:22 +05 2026`), `KernelSU 3.4.2`, ramdisk `adb_keys` (`Sardor@LOQ`), SHA256 `9b18cda36b3e526a4ad6f7e49dbd626f8c76e3a680cfd56e0be17a7525daf2bf`.
- **Working `recovery.img`:** SHA256 `d13ae2144b9a2be56eab3013e03c175204c7dc405dd83133edcfbc6008d28d36`.

## 3. Dec 6 LineageOS 23.2 Headless Fixes (`headless_patches/`)
Two independent issues broke headless boot & USB ADB on Dec 6 LineageOS 23.2:
1. **66s `Watchdog` Soft-Bootloop (`BootAnimation` infinite loop, `sys.boot_completed` never set):**
   - `InputMethodManagerService.updateTouchPollingRate()` -> `LineageHardwareManager.getAIDLService()` -> `ServiceManager.waitForDeclaredService()` blocked `system_server`'s main thread forever waiting for `vendor.lineage.touch` (`IHighTouchPollingRate/default`), which never registers when the touchscreen is disconnected (`lcdtype=-1`).
   - **Fix:** `headless_patches/system/etc/headless_vendor_manifest.xml` strips `vendor.lineage.touch` and `vendor.lineage.livedisplay` from `/vendor/etc/vintf/manifest.xml` and is bind-mounted at `on post-fs` via `headless_patches/system/etc/init/headless_usb.rc`.
2. **Missing USB ADB (`VID_04E8&PID_6860` MTP-only):**
   - `/vendor/etc/init/init.exynos9820.usb.rc` sets `sys.usb.configfs=2` (USB Gadget HAL), so AOSP `init.usb.configfs.rc` (`configfs=1`) never starts `adbd`. Additionally, `/system_ext/etc/build.prop` ships `ro.adb.secure=1`.
   - **Fix:** Set `ro.adb.secure=0` in `/system/build.prop` and `/system_ext/etc/build.prop`, and launch `headless_patches/system/bin/usb_diag.sh` in `u:r:su:s0` on `boot` to `start adbd`, bind `ffs.adb` to `/config/usb_gadget/g1/configs/b.1/function1`, and rebind `10c00000.dwc3` `UDC`.

## 4. WSL2 Kernel WIP Audit (`docs/wsl_wip/lineage_kernel_9820_wip.patch`)
The experimental `Oct 21` rebuilds from WSL2 `/root/lineage_kernel_9820` bootlooped. Audit found these defects in `docs/wsl_wip/lineage_kernel_9820_wip.patch`:
1. **`fs/read_write.c`:** `ksu_handle_sys_read` was mistakenly placed inside `SYSCALL_DEFINE3(write, ...)`.
2. **`kernel/reboot.c`:** 3x duplicate `extern` declarations and 3x `0xDEADBEEF` `ksu_handle_sys_reboot` blocks.
3. **`drivers/usb/gadget/configfs.c`:** `[ANTI-DISCONNECT]` UDC/`enable=0` bypass breaks userspace USB mode switching.
4. **`AIK/ramdisk` & header mismatch (`d1x` vs `d2x`):** Never use `d1x` (`SM-N971N`, `rsize=1344927`) ramdisk/headers for `d2x` (`SM-N976N`, `rsize=1490951`, `board=""`, `cmdline=" androidboot.super_partition=system"`).

## 5. Additional References in `docs/`
- `docs/samsung-headless-lineageos-nethunter.md` — Full empirical post-mortem, NetHunter Kali chroot, BusyBox DAC trap, `sshd`, and XRDP setup.
- `docs/android-kernel-doctrine.md` — Kernel compilation, `CONFIG_KPROBES`, vermagic, and bootlog verification rules.
- `docs/wsl_wip/` — Raw `lineage_kernel_9820_wip.patch`, `build_lineage.sh`, `anti_disconnect.patch`, and `build_d2x_clean.log`.

Created by Antigravity & Q.S@RDOR
