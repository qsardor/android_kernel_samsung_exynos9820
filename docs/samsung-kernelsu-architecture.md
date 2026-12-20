# Samsung Hardware & KernelSU Architecture (Snapdragon & Exynos)

## Purpose
Engineering reference for compiling, patching, and maintaining KernelSU-Next, PMIC power delivery / Direct Power (0W bypass), and headless ART services across Samsung devices (Qualcomm Snapdragon 865+ / SM8250 Kona, Exynos 9820/9825, Galaxy Note 20 Ultra / S10 / Note 10 series) and running headless motherboards via ADB/DeX.

---

## 1. Hardware Architecture & Defconfig Requirements

### Exynos 9820 vs Exynos 9825 Discrepancies
- **Exynos 9820 (Cheetah / S10 series):** `SM-G970F/N`, `SM-G973F/N`, `SM-G975F/N` -> `beyond0lte`, `beyond1lte`, `beyond2lte`.
- **Exynos 9825 (Note 10 series):** `SM-N970F/N` (`d1`), `SM-N975F/N` (`d2`), `SM-N976N/B` (`d2xks` / 5G).
- **The Shutdown Trap:** Building an Exynos 9825 kernel with an S10 (9820) defconfig causes immediate hardware shutdown (audible PMIC disconnect "click") on boot. The 9825 utilizes altered clock gating tables, dynamic voltage scaling (DVFS), and PMIC power delivery trees.

### Mandatory Defconfig Flags for SM-N976N (d2xks)
```ini
CONFIG_SOC_EXYNOS9825=y
CONFIG_MODEL_D2XKS=y
CONFIG_ARCH_EXYNOS=y
CONFIG_ARCH_EXYNOS9=y
CONFIG_SOC_S5E9825=y
```
When compiling from an upstream unified Exynos 9820/9825 source (e.g. `GoRhanHee/android_kernel_samsung_exynos9820` or `qsardor/android_kernel_samsung_exynos9820`), verify that the build script targets the `d2xks` configuration, not `beyond1qlte_kor_defconfig`.

---

## 2. Compiler & Build Log Verification (Sardor's Law)

> [!CRITICAL]
> **Artifact Existence != Compilation Success**
> Build scripts (`build.sh`, `run_compile.sh`, `Makefile`) frequently ignore sub-module failures, suppress errors, or skip non-critical objects while still spitting out a final `Image` binary.

### Verification Checklist Before Flashing:
1. **Never declare success solely because `Image` exists and has non-zero size.**
2. **Inspect the actual compile stdout/stderr logs:**
   - Grep for fatal compiler warnings or skipped object generation (`.o`).
   - Check symbol link warnings (`unresolved symbol`, `undefined reference`).
   - Check Kconfig redefinition warnings (`warning: override: ...`).
3. **Verify KernelSU compilation explicitly:**
   ```bash
   grep -E "(drivers/kernelsu|ksu)" build.log
   test -f out/drivers/kernelsu/kernelsu.o || test -f out/drivers/kernelsu/ksu.o
   ```
   If the KSU object was skipped or not compiled, the resulting kernel binary will boot as a clean stock kernel without root capabilities.

---

## 3. Samsung SAR (System-as-Root) & Empty Ramdisk Architecture

### The Repack Trap
On Samsung Android 10, 11, and 12 with System-as-Root (SAR):
- The root filesystem `/` and `init` live inside `system.img`, NOT `boot.img`.
- Stock `boot.img` contains a stub or zero-byte ramdisk:
  - `ramdisk_size = 0`
  - `ramdisk_offset = 0xf0000000`
- **Fatal Error:** Injecting KernelSU or Magisk ramdisk hooks into Samsung SAR `boot.img` will corrupt the bootloader offsets, triggering an unrecoverable bootloop or download-mode panic (`BOOT_IMAGE_OFFSET_MISMATCH`).

### Correct Integration:
- KernelSU MUST be compiled **inline** into the kernel image (`drivers/kernelsu` integrated via Kconfig and Makefile).
- Repack only `Image` into the stock `boot.img` without altering ramdisk headers or ramdisk payloads (`magiskboot repack boot.img`).

---

## 4. VFS ABBA Deadlock in KernelSU `pkg_observer.c`

### Root Cause
During Android app installation, updates, or background compilation, Android's `PackageManagerService` (PMS) performs an atomic file replacement:
```
packages.list.tmp -> packages.list (via rename())
```
In legacy KernelSU drivers (Linux 4.14 / 4.19), `pkg_observer.c` intercepting this rename inside `fsnotify` historically called `track_throne(false)` synchronously.
1. `track_throne()` calls `filp_open()` to read `packages.list`.
2. `filp_open()` attempts to acquire VFS inode / directory locks.
3. However, PMS thread holds the directory lock for `rename()`, waiting on the kernel filesystem notify queue.
4. **Result:** Classic ABBA deadlock. The kernel thread enters state `D` (uninterruptible sleep), locking up `system_server` and freezing the entire Android user space.

### The Workqueue Patch
To prevent VFS deadlocks, `track_throne` must never perform synchronous file I/O inside the `fsnotify` callback. Offload execution to a Linux workqueue:
```c
static struct work_struct ksu_throne_work;

static void ksu_throne_work_fn(struct work_struct *work)
{
    track_throne(false);
}

// Inside pkg_observer rename notify hook:
schedule_work(&ksu_throne_work);
```

---

## 5. Cold-Boot Manager Persistence & First-Match Preemption

### First-Match Preemption Trap
KernelSU's `search_manager()` function parses package signatures sequentially and binds the throne to the first valid package it finds.
- If a stale or mismatched manager APK (e.g. v1.1.0) remains installed alongside a modern manager (e.g. v3.4.0), the kernel grants root privileges to the legacy app ID, causing the current manager to report `KernelSU: Not Installed / Unauthorized`.

### Cold-Boot Dropping Trap
On cold boots, `on_boot_completed()` in legacy KernelSU invokes `track_throne(true)` with `prune_only = true`. If the package database was not yet populated or cached, discovery is skipped, resetting `ksu_manager_appid` to `-1`.

### Crown Manager Supercall Script
To guarantee manager persistence on cold boots, deploy a boot service script:
`/data/adb/service.d/00-crown-manager.sh`
```bash
#!/system/bin/sh
# Wait until system is booted
while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done

# Resolve UID of active manager package
MANAGER_UID=$(pm list packages -U | grep "io.github.tiann.kernelsu" | head -n1 | sed -n 's/.*uid:\([0-9]*\).*/\1/p')

if [ -n "$MANAGER_UID" ]; then
    # Trigger dynamic crown supercall via ksu daemon / proc interface
    /data/adb/ksu/bin/ksud manager crown "$MANAGER_UID"
fi
```
Ensure permissions:
```bash
chmod 755 /data/adb/service.d/00-crown-manager.sh
```

---

## 6. Headless One UI & DeX Integrity Rules

When running a screenless Samsung motherboard (OLED display physically broken or removed) as a 24/7 compute / build server connected via ADB, scrcpy, or Samsung DeX:

### 1. The Launcher Dependency Trap
- **NEVER freeze, uninstall, or disable `com.sec.android.app.launcher` (Samsung One UI Home).**
- Unlike AOSP Android, Samsung's `system_server` and Desktop System UI (DeX) bind directly to One UI Home for virtual display management and window focus.
- Disabling `com.sec.android.app.launcher` causes `system_server` to repeatedly crash when an external screen, dummy HDMI plug, or scrcpy virtual display is attached.

### 2. Headless Wake & Thermal Guard
- Screenless devices do not have OLED thermal dissipation issues, but PMIC power throttling remains active:
  ```bash
  # Prevent deep sleep CPU downclocking during long tasks
  dumpsys deviceidle disable
  settings put global stay_on_while_plugged_in 3
  ```
- Keep battery charging clamped at 60-70% via root battery controller (`/sys/class/power_supply/battery/store_mode` or ACC) to prevent Li-ion swelling on 24/7 plugged motherboards.

---

## 7. Migration from Legacy Magisk / Kitsune Mask to KernelSU (Recovery Partition Hygiene)

### The Legacy "Magisk-in-Recovery" Architecture
On older Samsung SAR devices (Android 10-12), official modern Magisk dropped or complicated SAR recovery patching. Historically, **Kitsune Mask** (abandoned Magisk Delta) was used by patching TWRP and flashing it into the `recovery` partition (`/dev/block/by-name/recovery` -> `/dev/block/sda15`).
- In this setup, `recovery` contains a modified ramdisk with `magiskinit` replacing `/init`.
- Key mechanism: If booted normally, `boot` partition runs unrooted. If booted via recovery keycombo without holding keys, `magiskinit` intercepts and boots the Android system using the **recovery partition's kernel** while injecting root.

### The "Deadly Rollback" Trap During KernelSU Migration
When migrating to KernelSU (which runs inline in `boot.img`):
1. **The Mistake:** Deleting `/data/adb/magisk/`, `magisk.db`, and uninstalling the Kitsune Mask APK (`pm uninstall io.github.huskydg.magisk`) **WHILE leaving the patched recovery partition in place**.
2. **The Failure Cascade:**
   - Triggering "Reboot to Recovery" (from KernelSU Manager or shell) sends the device to the `recovery` partition (`sda15`).
   - The recovery's `magiskinit` attempts to initialize root by looking for `/data/adb/magisk/`.
   - Finding no database or daemon, `magiskinit` crashes/aborts and executes an emergency reboot directly into the Android system.
   - However, during this aborted boot, `magiskinit` injects a broken `/system/bin/su` stub pointing to the missing `magisk` daemon, breaking terminal root and conflicting with KernelSU.
   - Even worse: The system boots under the recovery partition's older stock kernel (e.g. 2023 stock kernel without KernelSU), making it look like KernelSU was completely erased!

### The Mandatory Migration Sequence (Clean TWRP Restoration):
To safely eradicate Magisk/Kitsune without breaking recovery or terminal root:
1. **Flash Clean TWRP First:**
   Before or immediately upon removing Magisk userland, flash an **unmodified, clean official TWRP image** (`twrp-*-d2x.img`) directly into the `recovery` partition:
   ```bash
   adb push twrp-3.7.0_9-1-d2x.img /sdcard/twrp.img
   adb shell su -c "dd if=/sdcard/twrp.img of=/dev/block/by-name/recovery bs=4096"
   adb shell rm /sdcard/twrp.img
   ```
2. **Purge Magisk Userland & Dead Symlinks:**
   Only after the recovery partition is restored to clean TWRP, execute userland cleanup:
   ```bash
   adb shell pm uninstall io.github.huskydg.magisk 2>/dev/null
   adb shell pm uninstall com.topjohnwu.magisk 2>/dev/null
   adb shell su -c "rm -rf /data/adb/magisk /data/adb/magisk.db /data/adb/modules /data/adb/post-fs-data.d /data/adb/service.d/00-magisk*"
   ```
3. **Verify Partition Separation:**
   - `boot` (`/dev/block/sda14`): Clean inline KernelSU-Next kernel (`uname -r` reflects custom build).
   - `recovery` (`/dev/block/sda15`): Clean untainted official TWRP (direct boot with zero button combinations).
   - `/data/adb`: Clean KernelSU environment (`ksud`, `modules/`, `service.d/00-crown-manager.sh`).

---

## 8. Samsung PMIC Direct Power (Bypass Charging) & ART App Architecture

### The Maxim MAX77705 `batt_slate_mode` Trap
Generic Android bypass modules frequently recommend:
```bash
echo 1 > /sys/class/power_supply/battery/batt_slate_mode
```
- **Hardware Reality:** In Samsung kernel drivers (`sec_battery.c`, `max77705_charger.c`), setting `batt_slate_mode = 1` commands the Maxim PMIC into `MAX77705_MODE_0_ALL_OFF` (`SEC_BAT_CHG_MODE_BUCK_OFF`).
- **Fatal Result:** The buck converter is completely shut off. The SoC and motherboard draw up to `-1774 mA` **directly from the battery**, discharging it rapidly under load rather than bypassing.

### The True Bypass Implementation (BUCK_ON + CHARGING_OFF)
Grounded in first principles:
1. Keep buck converter active: `/sys/class/power_supply/battery/batt_slate_mode = 0` (`MAX77705_MODE_4_BUCK_ON`). External Type-C power feeds the motherboard rails directly.
2. Trip software cutoff: `/sys/class/power_supply/battery/batt_full_capacity = 50` (or below current capacity). The kernel enters `SEC_BAT_CHG_MODE_CHARGING_OFF` (`sec_battery.c:5662`).
3. **Telemetric Proof:** `/sys/class/power_supply/battery/current_now` drops to `-5 mA ~ +5 mA` (true **0.000W** battery load).

### Fast-Path Kernel Sensors & Flapping Prevention
- **CC Pin Physical Detection:** Samsung kernel drivers may drop `usb/online` to 0 during bypass charging. To prevent flapping loops, detect the physical Type-C CC pin register directly:
  ```bash
  test -d /sys/class/typec/port0-partner
  ```
- **Display Power State (DRM KMS):** Instead of executing heavy `dumpsys power` (which consumes ~130ms), query the Linux DRM driver directly (~0.5ms):
  ```bash
  cat /sys/class/drm/card0-DSI-1/dpms  # "On" or "Off"
  ```

### Headless ART (`app_process`) Dynamic App Detection
When building KernelSU/Magisk tools that inspect installed applications:
1. **Zero String Heuristics:** Never filter games or categories using hardcoded substring patterns (`cod`, `pubg`, `game`). That creates false positives and misses thousands of indie apps.
2. **Native AOSP Contracts:** Run a headless DEX utility via `app_process` to read official OS flags:
   - `ApplicationInfo.CATEGORY_GAME == 0` (Android 8.0+)
   - `ApplicationInfo.FLAG_IS_GAME == 0x02000000` (Android 5.0+)
3. **User Agency First:** Always initialize user whitelists with an empty array `[]`. Never pre-populate user apps without explicit consent.
4. **Differential Caching:** Heavy JVM cold-starts (`app_process`) take 2+ seconds and freeze UIs. Before running JVM scans, sort `cmd package list packages -3` and compare against `.pkg_cache` via `cmp -s`. If unchanged, return cached metadata instantly (~0.17s response).

---

## 9. Samsung One UI Performance Triage & GKI 5.10 Architecture (A-Series / Exynos Non-LTPO Doctrine)

### 1. Non-LTPO 120Hz GPU Frame Budget Collapse
- **Root Hardware Cause:** Midrange SoCs (e.g. Exynos 1280 / Mali-G68 MP4 in Galaxy A25) paired with non-LTPO 120Hz high-refresh displays have a rigid frame render budget of **8.33ms**. Samsung One UI renders real-time Gaussian blurs behind the notification shade, quick settings, and app drawer. The midrange GPU cannot sustain blur computation within 8.33ms, resulting in severe micro-stutter and dropped frames.
- **The Surgical Fix (Zero Quality Degradation):**
  ```bash
  adb shell settings put secure accessibility_reduce_transparency 1
  ```
  This replaces real-time GPU blur shaders with lightweight solid alpha scrims, immediately recovering the 8.33ms frame budget without disabling 120Hz fluid refresh.

### 2. RAM Plus UFS 2.2 Storage Thrashing
- **Root Hardware Cause:** Samsung enables RAM Plus by default (allocating 2GB–8GB of virtual swap on the internal UFS flash storage). On budget/midrange devices with UFS 2.1/2.2 flash (e.g. A-series), simultaneous read/write cycles on swap choke the flash controller, triggering massive Linux kernel `iowait` spikes. The UI locks up completely during app switching or background downloads.
- **The Elimination Sequence:**
  ```bash
  # Disable RAM Plus virtual swap file
  adb shell settings put global ram_expand_size 0
  adb reboot
  ```
  Post-reboot, the kernel drops the storage swap partition and falls back exclusively to Linux ZRAM (compressed in-memory swap using `zstd` or `lz4`), eliminating flash I/O bottlenecks.

### 3. Samsung Knox Debloat Resurrection Trap
- **The Trap:** Using standard AOSP package removal (`pm uninstall -k --user 0 <pkg>`) on Samsung devices causes Knox / `com.samsung.android.knox.containercore` to restore packages on cold boot or OTA security policy sync.
- **The Permanent Freeze:** Use `pm disable-user` instead of `pm uninstall`:
  ```bash
  adb shell pm disable-user --user 0 <pkg>
  ```
  This flips the package state to `disabled-user`, which Knox respects without attempting auto-reinstallation.

### 4. Parasitic Background Process Containment
- **Problem:** Region-specific financial/payment services (e.g. Click.uz, Payme) and telemetry daemons frequently exploit wakelocks and IPC broadcasts, spiking CPU usage to >130% and draining battery.
- **Strict OS Restriction Without Root:**
  ```bash
  adb shell cmd appops set <pkg> RUN_IN_BACKGROUND ignore
  adb shell cmd appops set <pkg> RUN_ANY_IN_BACKGROUND ignore
  adb shell am set-standby-bucket <pkg> restricted
  ```
  This forces Android's JobScheduler to cut all unprompted background execution and freeze CPU loops when the app is out of foreground.

### 5. Samsung GKI 2.0 (Linux 5.10.x) Partition Routing
- **Partition Architecture:** Unlike Android 13+ devices running Linux 5.15+ (which feature dedicated `init_boot` partitions for GKI root ramdisks), Samsung Android 14 devices on Linux 5.10.x GKI 2.0 (e.g. Exynos 1280 / SM-A256E/B) have **NO `init_boot` partition**.
- **KernelSU-Next Target:** KernelSU-Next cannot patch an `init_boot` partition that does not exist. Root hooks and modules must be compiled or injected directly into the canonical `boot` partition (`/dev/block/by-name/boot` or `/dev/block/sda14`). Partition table mapping:
  - `boot` -> `/dev/block/sda14`
  - `vendor_boot` -> `/dev/block/sda15`
  - `recovery` -> `/dev/block/sda16`

### 6. Modern Multidisabler Encryption (FBE) Trap (Android 14+ Keymint/Keystore Preservation)
- **The Catastrophe:** Legacy multidisabler scripts blindly patch `fstab` to strip `fileencryption` (forcing unencrypted storage). On modern One UI (Android 14+), removing FBE completely destroys the hardware-backed **Keymint / Keystore** service.
- **Symptom:** Lockscreen PIN, pattern, password, biometric fingerprint sensor, and secure credential storage fail permanently upon boot.
- **The Invariant:** Multidisabler MUST preserve storage encryption intact. Patch strictly:
  - `vaultkeeper` -> disabled
  - `defex` -> disabled
  - `proca` -> disabled
  - `knoxguard` -> disabled
  - `fileencryption` -> **DO NOT TOUCH (LEAVE INTACT)**.

### 7. AOSP / LineageOS Exynos Dead-End vs Optimal Daily-Driver Stack
- **The AOSP Illusion:** Attempting to run AOSP, LineageOS, or Generic System Images (GSI) on modern Exynos SoCs (Exynos 1280, 1380, 9820, 9825) for daily use is an architectural dead-end.
- **Root Cause:** Samsung keeps its Radio Interface Layer (`cbd` cellular baseband daemon and `libsec-ril.so`) and camera ISP hardware pipelines strictly proprietary and closed-source. AOSP/GSI builds completely lack VoLTE (cellular voice calling over 4G/5G) and severely degrade camera sensor processing.
- **The Optimal Daily-Driver Production Stack:**
  1. **Base ROM:** Stock Samsung One UI (preserves VoLTE, RIL baseband, camera ISP, display calibration).
  2. **Security Stripping:** Selective Multidisabler (Knoxguard, Vaultkeeper, Defex stripped; FBE encryption preserved).
  3. **Root Engine:** Inline KernelSU-Next (GKI 5.10 boot image or inline custom kernel).
  4. **Banking / Integrity Cloak:** Zygisk Next + Shamiko + Play Integrity Fix (PIF) to maintain banking apps and Play Integrity passes without triggering root detections.

---

### 8. Headless Appliance & Screenless Recovery Protocol (SM-N976N & SM-N986N)

When operating or recovering Samsung devices with broken or absent displays (e.g. Note 10+ 5G appliance `SM-N976N` with `panel was not connected` or headless server motherboards):

1. **Zero-Touch TWRP:**
   - The custom recovery ramdisk must have ADB enabled with root (`uid=0`) unconditionally. Never rely on on-screen swipe verification ("Swipe to Allow Modifications").
2. **The SAR Recovery Ramdisk Trap:**
   - On SAR (System-as-Root) devices (Exynos 9820/9825, Android 11/12), legacy Magisk installations hook the `recovery` partition ramdisk (`/dev/block/by-name/recovery`).
   - When using KernelSU in `boot.img`, ensure the `recovery` partition contains clean, unpatched TWRP. If Magisk remains in recovery, triggering `reboot recovery` causes Magisk to re-inject itself into the rootfs.
3. **The Samsung BCB PARAM Reboot Trap:**
   - Never execute standard `adb reboot` from TWRP. It resets the SoC without clearing the bootloader's `PARAM_BOOT_RECOVERY_ENTER` flag in the `PARAM` partition, causing a continuous loop back into TWRP.
   - **Mandate:** Always execute `twrp reboot system` (which invokes `clear_bootloader_message` in the BCB).
4. **Hardware Ramoops Crash Extraction:**
   - In headless operations, visual diagnosis of bootloops is impossible. Warm reboots preserve kernel panic buffers in dedicated RAM. Always pull upon recovery reboot:
     ```bash
     adb wait-for-recovery
     adb pull /proc/last_kmsg ./last_kmsg.log || adb pull /sys/fs/pstore/console-ramoops-0 ./last_kmsg.log
     adb pull /data/log/power_off_reset_reason.txt ./reset_reason.txt
     ```
5. **30-Second Hard Watchdog:**
   - After pushing and installing any kernel zip or module, enforce a strict 30-second watchdog timer:
     - If `adb get-state` reports `device` -> System booted successfully (`sys.boot_completed=1`).
     - If state drops to `recovery` -> Subsystem crash occurred; inspect `last_kmsg` immediately for `PF_NT` (Netd eBPF fault), MMU Level 0 translation faults, or driver oops. Never re-flash blindly.
6. **Samsung AIDL Gadget HAL Missing ConfigFS Node Trap (`ss_mon.etc` ENOENT):**
   - On Exynos 9825 running AOSP/LineageOS with Android 10+ AIDL Gadget HAL (`android.hardware.usb.gadget-service.samsung`), the HAL attempts to symlink `function0 -> .../functions/ss_mon.etc` when MTP/ADB (`functions: 5`) is requested.
   - On custom kernels lacking stock Samsung Monitor ConfigFS drivers, this fails with `errno 2` (`ENOENT`), causing `UsbDeviceManager` to abort, unbind `/config/usb_gadget/g1/UDC`, and leave the device trapped in unpowered "Charging Only" mode.
   - **Fix:** In `/data/adb/post-fs-data.d/00-usb-gadget-fix.sh`, inject a dummy directory before HAL startup:
     ```sh
     mkdir -p /config/usb_gadget/g1/functions/ss_mon.etc
     chown -R system:system /config/usb_gadget/g1/functions/ss_mon.etc
     chmod 755 /config/usb_gadget/g1/functions/ss_mon.etc
     ```
7. **Headless Daemon Detachment & The PTY Pipe Trap:**
   - In Android `mksh` / `adbd`, spawning background loops via `( ... ) &` leaks open file descriptors 1 (stdout) and 2 (stderr). `adbd` waits forever for EOF and hangs the calling CLI.
   - In `/data/adb/service.d/00-adb-guardian.sh`, all background watchdogs MUST use `nohup`, close stdio, and detach cleanly:
     ```sh
     nohup /system/bin/sh -c '
         while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
         settings put global adb_enabled 1 2>/dev/null
         while true; do
             pgrep -x adbd >/dev/null || start adbd
             [ -z "$(cat /config/usb_gadget/g1/UDC 2>/dev/null)" ] && echo 10c00000.dwc3 > /config/usb_gadget/g1/UDC 2>/dev/null
             sleep 5
         done
     ' >/dev/null 2>&1 </dev/null &
     exit 0
     ```



