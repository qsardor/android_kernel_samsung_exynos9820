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


---

## 6. `d1x` (`SM-N971N`, `R3CM80KNGWE`) Independent Live Audit & Fixes (2026-12-20)
Independent audit of the live `d1x` headless appliance (LineageOS 23.2 / Android 16, `4.14.356-openela-rc1 #3`, `ksud 3.4.2`, `12 GB RAM`) uncovered and fixed the following defects left by earlier scripts:
1. **Fake `/dev/hidg0` & `/dev/hidg1` (`/dev/null` `1, 3`):** Earlier `00_headless_appliance.sh` ran `mknod /dev/hidg0 c 1 3` while `# CONFIG_USB_CONFIGFS_F_HID is not set` in `/proc/config.gz`. Removed fake nodes and `mknod` lines.
2. **Dead `xrdp-sesman` (stale PID file):** `xrdp` was listening on `:3389`, but `xrdp-sesman` had not started since Nov 17 due to stale `/var/run/xrdp/xrdp-sesman.pid` / missing `/run/xrdp/sockdir`. Cleaned PID files and verified `xrdp-sesman` live alongside `xrdp`, `dbus-daemon`, and `sshd`.
3. **Duplicate `sshd` & Non-Idempotent `iptables`:** Replaced raw `iptables -I` and double `sshd` launch with idempotent `-C || -I` rules (allowing `lo`, `wlan0 192.168.1.0/24`, and `tailscale0`) and `pgrep`-guarded single starts.
4. **USB Mode & Storage/TCP Tuning:** Switched `persist.sys.usb.config` / `sys.usb.config` from `adb` (charging-only) to `mtp,adb`, switched UFS `sda` scheduler `cfq -> noop`, and switched TCP CC `bic -> westwood`. Clean script archived at `headless_patches/d1x_00_headless_appliance.sh`.
5. **Remaining Kernel/Repo Discrepancies (Noted for Kernel Rebuild / `d2x` Pass):**
   - `/system/etc/init/headless_usb.rc` on `d1x` still hardcodes `adb` at early boot (overridden post-boot by `00_headless_appliance.sh` to `mtp,adb`).
   - `fps_qbt2000_work_func_debug` spams `dmesg` every 11s on headless boards.
   - `README.md` references `lineage-23.2` / `build_lineage.yml` / `build_lineage.sh`, whereas local repo is on branch `gorhanhee` with only `.github/workflows/build.yml`.


---

## 7. `d2x` (`SM-N976N`, `R3CM802JJ4D`) Independent Live Audit & Doc Reconciliation (2026-12-20)
Live audit of `d2x` (`SM-N976N`, `lineage_d2x` Android 16 `BP4A.251205.006`, `4.14.356-openela-rc1 #2 Oct 16`, `ksud 3.4.2`, `headless_guardian` module, `wlan0 192.168.1.111/24`, `store_mode=1`, `airplane_mode=1`, `persist=mtp,adb`) revealed major drift between `docs/samsung-headless-lineageos-nethunter.md` (Sections 10–14) and actual live state:
- **Doc vs. Reality Drift:**
  - `TCP`: live was `bic` (`bbr` not compiled into `Oct 16` kernel; available: `reno bic cubic westwood htcp`) — switched live & persistently to `westwood`.
  - `ZRAM`: live is `2.5 GB LZ4` (`lzo [lz4] deflate`), NOT `6 GB ZSTD`.
  - `Daemons`: only `sshd (:22)`, `dbus-daemon`, `xrdp (:3389)`, `xrdp-sesman`, and `adbd (:5555)` are active; `Cockpit (:9090)`, `Tailscale`, and `virgl_test_server_android` are NOT running on the current Dec 6 clean install.
- **Fixes Applied Live on `d2x`:**
  - Removed fake `/dev/hidg0` & `/dev/hidg1` (`/dev/null` `1, 3`) and cleaned `/data/adb/service.d/00_headless_appliance.sh` (archived at `headless_patches/d2x_00_headless_appliance.sh`).
  - Added `iw dev wlan0 set power_save off`, `noop` UFS scheduler (`cfq -> noop`), `westwood` TCP CC (`bic -> westwood`), and idempotent `iptables` rules (`lo`, `wlan0 192.168.1.0/24`, `tailscale0`).
  - Confirmed `fps_qbt2000_ioctl: SENSOR_RESET` / `power_control` loop also fires in `dmesg` on `d2x` headless board.


---

## 8. Dual-Node `d1x` + `d2x` Deep Hardware & Capability Research (2026-12-20)
Live comparative audit across both connected Exynos 9825 bare-motherboard appliances (`deep_audit_9825.sh`):

| Metric / Capability | `d1x` (`SM-N971N`, `R3CM80KNGWE`) | `d2x` (`SM-N976N`, `R3CM802JJ4D`) |
| :--- | :--- | :--- |
| **Kernel Build** | `4.14.356-openela-rc1 #3 Oct 27` *(newer)* | `4.14.356-openela-rc1 #2 Oct 16` |
| **CPU / SIMD** | 8c (`4x1.95 + 2x2.40 + 2x2.73 GHz`), `asimddp` + `fphp/asimdhp` + `aes/sha2` | Identical (8c, `asimddp` + `fphp/asimdhp` + `aes/sha2`) |
| **GPU / OpenCL** | Mali-G76 MP12 (`754 MHz`), `libOpenCL.so` (`41M`), Kali `mali-*` tools present | Mali-G76 MP12 (`754 MHz`), `libOpenCL.so` (`41M`) |
| **Dedicated NPU** | `/dev/npu_throughput`, `/dev/npu_throughput_max` | `/dev/npu_throughput`, `/dev/npu_throughput_max` |
| **Kernel Extras** | `CONFIG_TCP_CONG_BBR=y`, `CONFIG_CRYPTO_ZSTD=y`, `OVERLAY_FS`, `NET_NS`, `PID_NS`, `VETH`, `BPF_JIT` | `OVERLAY_FS`, `NET_NS`, `PID_NS`, `VETH`, `BPF_JIT` *(no BBR / ZSTD)* |
| **UFS 3.0 (128M)** | **336.8 MB/s** write / **581.8 MB/s** cold read (`211 GB` free) | **365.7 MB/s** write / **711.1 MB/s** cold read (`216 GB` free) |
| **Wi-Fi 5 GHz** | `866.5 Mbps` RX / `650 Mbps` TX (`-21 dBm`), **Power save: ON** *(bug)* | `780 Mbps` RX/TX (`-19 dBm`), Power save: OFF |
| **Battery / Temp** | `27%` Discharging (`-443 mA`), `22.5°C` (`SoC 30–32°C`), `store_mode=1` | `8%` Charging (`+206 mA`), `20.4°C` (`SoC 32–33°C`), `store_mode=1` |
| **USB ConfigFS** | `ncm.gs9`, `rndis.gs4`, `acm.gs6`, `ffs.adb`, `ffs.mtp`, `midi.gs5` | Identical |

### Key Findings & High-Value Opportunities
1. **`d1x` Kernel Is Ahead of `d2x`:** `d1x` (`Oct 27`) already has `CONFIG_TCP_CONG_BBR=y` and `CONFIG_CRYPTO_ZSTD=y` compiled in, whereas `d2x` (`Oct 16`) does not.
2. **2-Node Exynos 9825 Mini-Cluster Potential:** Combined **16 cores** (`asimddp` INT8 + FP16), **24 GB LPDDR4X RAM** (`~12.6 GB` free), **427 GB free UFS 3.0** (`580–711 MB/s` read), **2× Mali-G76 MP12 OpenCL**, **2× NPU**, interconnected over `780–866 Mbps` 5 GHz LAN (`192.168.1.110` <-> `192.168.1.111`) at `~21°C` — ideal for `llama.cpp` RPC distributed inference, local CI/build workers, or 24/7 self-hosted services.
3. **Caught Live Issues:** `d1x` Wi-Fi reverted to `Power save: on` (causing `dhdpcie_bus_suspend` D3 sleeps in `dmesg`) and is discharging at `-443 mA` on its current USB port; `d2x` is at `8%` battery.
