# ADB & Fastboot Diagnostic Recovery

## Purpose
Standard operating procedures for recovering boot-looping OEM Android devices, pulling crash logs, and diagnosing hardware faults via shell.

## 0. The Tri-Tier Hardware Triage Law (Operational Boundaries)
Before connecting to or executing commands on any Android hardware, classify the device into one of three operational tiers:

1. **Tier 1: Guest Patient / Hospital Triage (`[DEVICE: GUEST_PATIENT]`):**
   - Transient, unmanaged client or infected hardware (e.g. malware forensics, unbricking, third-party repair).
   - **Connection Mandate:** Strictly physical USB cable (`adb -d`).
   - **OPSEC Boundary:** NEVER install persistent remote daemons (no Tailscale, no background SSH, no wireless auto-start scripts).
   - **Workflow:** Plug in -> Extract logs / triage -> Apply surgical fix -> Disconnect. Zero persistent network footprint.

2. **Tier 2: Bench Hardware (`[DEVICE: BENCH_OWNED]`):**
   - Personal devices being tested or developed on the workbench.
   - **Connection Mandate:** Physical USB cable is the primary standard.
   - **Rationale:** Wireless ADB is prone to Doze mode sleep, socket disconnects during screen-off, and router DHCP drops. Physical USB guarantees 0ms latency, high transfer stability, and uninterrupted access into Bootloader, Fastboot, and TWRP recovery states.

3. **Tier 3: Fixed Autonomous Appliances (`[DEVICE: FIXED_APPLIANCE]`):**
   - Dedicated 24/7 headless appliances deployed in physically inaccessible locations (e.g. Huawei P20 Lite school bell on roof, wall-mounted Smart TV).
   - **The Sole Exception:** The ONLY tier where background wireless daemons (Tailscale Mesh, `persist.adb.tcp.port 5555`, `service.d` boot scripts) are sanctioned.

---

## 1. State Verification
```bash
adb devices
fastboot devices
```

---

## 2. Log Extraction (Pre-Boot & Runtime)

```bash
# Extract kernel crash logs preserved across reboots via pstore
adb pull /sys/fs/pstore/console-ramoops-0 ./last_crash.txt

# Dump full runtime system logs
adb logcat -d > diagnostic_boot.log

# Extract ANR (Application Not Responding) traces
adb pull /data/anr/traces.txt ./crash_traces/

# Dump hardware state (battery, thermal, memory)
adb shell dumpsys battery
adb shell dumpsys meminfo
```

---

## 3. Recovery & Unbricking (Standard Devices)

```bash
# Reboot into bootloader/fastboot for firmware flashing
adb reboot bootloader

# Flash factory boot image (if boot partition is corrupted)
fastboot flash boot boot.img

# Wipe data for factory reset (if userdata partition is corrupted)
fastboot format:ext4 userdata
```

---

## 4. Huawei Kirin Architecture Rules (Hi6250 / Hi3660 / Kirin 659)

> [!CAUTION]
> **HUAWEI KIRIN DOES NOT USE `boot.img`!**
> Huawei explicitly splits the kernel and ramdisk into separate partitions:
> - **`kernel`**: The Linux kernel Image.gz.
> - **`system`**: System-as-Root (SAR) init.
> - **`recovery_ramdisk`**: TWRP / Recovery environment.
> - **`erecovery_kernel`**: Fallback emergency kernel (**Stock 4.9.148**).
> 
> Running `fastboot flash boot boot.img` will cause fatal partition length errors or brick the partition table! Always flash strictly to `kernel`:
> ```bash
> fastboot flash kernel kernel.img
> ```

### The TWRP & `dd` Flashing Trap:
* **NEVER flash kernels via `dd` inside TWRP.** TWRP on Kirin cannot clear the Bootloader Control Block (BCB) on the `misc` partition or the `bootfail_info` partition (`/dev/block/bootdevice/by-name/bootfail_info` or `/dev/block/mmcblk0p49`).
* Flashing via `dd` bypasses fastboot state registration, leaving boot failure counters incremented and trapping the device in an endless eRecovery / TWRP loop.
* **The Image Packaging Rule:** Never flash raw unpackaged `Image.gz` directly into `kernel` via fastboot without packaging it with `mkbootimg` (must contain `ANDROID!` magic header, correct base addresses, and cmdline). Raw binary dumps cause immediate kernel panic into eRecovery.
* To clear a stuck TWRP/eRecovery loop:
  ```bash
  adb shell "dd if=/dev/zero of=/dev/block/bootdevice/by-name/misc bs=2048 count=1 && sync"
  adb shell "dd if=/dev/zero of=/dev/block/bootdevice/by-name/bootfail_info bs=2048 count=1 && sync"
  ```

### Hardware Fastboot Key Combo (Bypasses Broken TWRP Reboot):
When `adb reboot bootloader` or TWRP reboot triggers a normal bootloop:
1. Disconnect USB cable.
2. Hold Power button for 10-15s until completely shut off.
3. **Press and hold `Volume Down`**.
4. While holding `Volume Down`, **insert the USB cable connected to PC**.
5. Phone will immediately enter **FASTBOOT & RESCUE MODE**.

---

## 5. Treble GSI Superuser Routing (`sucompat` vs Phh-SU)
* **The Missing `/system/bin/su` Trap:** Phhusson-based Treble GSIs only provide `/system/xbin/su` (PHH Superuser).
* **KernelSU Path Restriction:** In `sucompat.c`, KernelSU strictly matches `#define SU_PATH "/system/bin/su"` and ignores `/system/xbin/su`.
* **Fix for User App Root:**
  ```bash
  adb shell "su -c 'mount -o remount,rw / && ln -sf /system/bin/sh /system/bin/su'"
  ```
* **ADB Shell vs App Root:**
  * For ADB terminal root: `adb shell "/system/xbin/su -c <cmd>"` (calls Phh Superuser daemon, `u:r:phhsu_daemon:s0`).
  * For user apps (e.g. Lucky Patcher): calls `/system/bin/su` (intercepted by KernelSU, granted `u:r:ksu:s0`).
* **Lucky Patcher UI Trap:** `- Lucky Patcher requires root access!` in the About `(i)` window is static boilerplate, NOT a status error. Verify actual root via the `SYS` badges and unlocked `Toolbox` features.

---

## 6. Headless Remote ADB Over Mesh Network (Tailscale + Zero Google)

To achieve worldwide terminal-only access to unmanaged devices without Google accounts or GUI/scrcpy overhead:

### 1. Architecture
* **Daemon:** `Magisk-Tailscaled` installed under KernelSU / Magisk. Runs as native Go binary root service (`/data/adb/tailscale/bin/tailscaled-arm64`).
* **Zero Google Authentication:** Out-of-band authentication. Running `tailscale login` or `tailscale up` prints a one-time auth URL approved from any browser on PC.
* **Network Traversal:** Peer-to-peer encrypted WireGuard overlay; penetrates carrier NAT, firewalls, and dynamic mobile IPs.

### 2. Persistent Configuration
* **Service.d Auto-start:**
  * `/data/adb/service.d/tailscaled_service.sh`: Waits for `sys.boot_completed=1` and launches `/data/adb/tailscale/scripts/start.sh`.
  * `/data/adb/service.d/02_wireless_adb.sh`: Guarantees port 5555 binding on boot:
    ```sh
    #!/system/bin/sh
    while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 1; done
    sleep 2
    setprop service.adb.tcp.port 5555
    stop adbd
    start adbd
    ```
* **Persistent Property:** `setprop persist.adb.tcp.port 5555`

### 3. Remote Connection Commands
```bash
# Connect over Tailscale Mesh IP from anywhere
adb connect <tailscale-ip>:5555

# Root shell access
adb -s <tailscale-ip>:5555 shell "/system/xbin/su -c '<command>'"

# Optional native SSH terminal (if enabled via tailscale up --ssh)
ssh root@<tailscale-ip>
```

### 4. Remote Network Invariants & Failsafe Rules
* **Physical USB Priority:** When the device is physically connected via USB cable, immediately abort network/Tailscale ADB triage. Physical USB provides 0ms latency, bootloader/Fastboot access, and zero packet drop.
* **The Remote Failsafe Invariant:** When accessing headless appliances remotely over network ADB (`<ip>:5555`), NEVER disable Wi-Fi (`svc wifi disable`) or enable airplane mode (`cmd connectivity airplane-mode enable`) in scripts or CLI without an automatic background watchdog:
  ```bash
  # ALWAYS guard network toggles with automatic rollback:
  adb shell "(sleep 45 && svc wifi enable && cmd connectivity airplane-mode disable) &"
  ```
  Failing to set a watchdog permanently severs the remote VPN tunnel and bricks remote management.

