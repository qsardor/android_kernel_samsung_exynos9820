# android_kernel_samsung_exynos9820

Production-grade Linux 4.14 kernels and headless deployment kits for Samsung Exynos 9820/9825 devices, engineered for bare-motherboard headless appliances running LineageOS 23.2 (Android 16) or Stock One UI 5.1 (Android 12) with KernelSU-Next.

[![LineageOS 23.2 CI](https://github.com/qsardor/android_kernel_samsung_exynos9820/actions/workflows/build_lineage.yml/badge.svg?branch=lineage-23.2)](https://github.com/qsardor/android_kernel_samsung_exynos9820/actions/workflows/build_lineage.yml)
[![Stock One UI CI](https://github.com/qsardor/android_kernel_samsung_exynos9820/actions/workflows/build.yml/badge.svg?branch=gorhanhee)](https://github.com/qsardor/android_kernel_samsung_exynos9820/actions/workflows/build.yml)
[![License: GPL-2.0](https://img.shields.io/badge/License-GPL--2.0-blue.svg)](LICENSE)

---

> [!IMPORTANT]
> ### Headless Appliance Architecture (`d2x` & `d1x`)
> Maintained for two bare-motherboard **Exynos 9825 (12 GB LPDDR4X, UFS 3.0)** headless appliances with detached AMOLED/touch assemblies (`lcdtype=-1`):
> - **`d2x` (`SM-N976N`, Note 10+ 5G Korea, `R3CM802JJ4D`):** LineageOS 23.2 (Android 16, `BP4A.251205.006`), `4.14.356-openela-rc1 #2 Oct 16`, `ksud 3.4.2`, `wlan0 192.168.1.111/24`.
> - **`d1x` (`SM-N971N`, Note 10 5G Korea, `R3CM80KNGWE`):** LineageOS 23.2 (Android 16, `BP4A.251205.006`), `4.14.356-openela-rc1 #3 Oct 27`, `ksud 3.4.2`, `wlan0 192.168.1.110/24`.
>
> Key verified headless fixes:
> 1. **VINTF Ghost-Touch Watchdog Fix (`headless_patches/`):** Removes `vendor.lineage.touch` / `vendor.lineage.livedisplay` (via `headless_vendor_manifest.xml` bind-mount or in-place EROFS XML comment) to prevent `system_server` 66–68s watchdog soft-bootloops when `lcdtype=-1`.
> 2. **Userspace USB `mtp,adb` Lifelines (`headless_patches/`):** Handles `sys.usb.configfs=2` + `ro.adb.secure=0` in userspace (`headless_usb.rc`, `usb_diag.sh`, and cleaned `d1x_00_headless_appliance.sh` / `d2x_00_headless_appliance.sh`). *(Note: the legacy kernel `drivers/usb/gadget/configfs.c` `[ANTI-DISCONNECT]` UDC bypass was deprecated because it broke userspace USB mode switching.)*
> 3. **Normal Boot Enforcer & Isolated Ramdisks:** Keep `d1x` (`rsize=1344927`) and `d2x` (`rsize=1490951`, `board=""`) AIK ramdisks strictly separate; always zero `/dev/block/by-name/misc` (`sda20`) BCB before rebooting from recovery.
> 4. **Live Hardware Audit & Dossier:** Full empirical audit (including UFS 3.0 benchmarks, Mali-G76 MP12 OpenCL, `bcmdhd` 11s `DHD_PCIE_RUNTIMEPM` Wi-Fi sleep root cause, and kernel build audit) is maintained in [`docs/N976N_KERNEL_AND_LINEAGEOS_DOSSIER.md`](docs/N976N_KERNEL_AND_LINEAGEOS_DOSSIER.md).

---

## Branch & Workspace Layout

| Branch / Tree | Target OS | Linux Kernel | Toolchain | Build Script / CI |
| :--- | :--- | :--- | :--- | :--- |
| **`gorhanhee`** *(this local Windows repo)* | Stock One UI 5.1 (Android 12) + Headless Docs/Patches | `4.14.113` | Samsung CFP Clang 6.0 + GCC 4.9 | `build_kernel.sh` / [`.github/workflows/build.yml`](.github/workflows/build.yml) |
| **`lineage-23.2`** *(WSL2 `/root/lineage_kernel_9820` & GitHub)* | LineageOS 23.2 (Android 16) | `4.14.356-openela-rc1` | Neutron Clang 24 (`antman`) | `build_lineage.sh` / `build_lineage.yml` |

> [!NOTE]
> See `docs/N976N_KERNEL_AND_LINEAGEOS_DOSSIER.md` (Sections 4, 6–8) for open build-system cleanups before cutting the next `lineage-23.2` kernel release (isolating per-device `AIK/ramdisk`, removing uncommitted `configfs.c` / `fs/read_write.c` WIP drift, silencing `fps_qbt2000` headless dmesg spam, and disabling `DHD_PCIE_RUNTIMEPM` for drop-free Wi-Fi ADB).

---

## Supported Devices

| Codename | Model | SoC | Status |
| :--- | :--- | :--- | :--- |
| `d2x` / `d2xks` | Samsung Galaxy Note 10+ 5G (`SM-N976N`) | Exynos 9825 | Live-verified headless (`LineageOS 23.2`) |
| `d1x` / `d1xks` | Samsung Galaxy Note 10 5G (`SM-N971N`) | Exynos 9825 | Live-verified headless (`LineageOS 23.2`) |
| `d2` / `d2s` | Samsung Galaxy Note 10+ 4G (`SM-N975F`) | Exynos 9825 | Supported |
| `d1` | Samsung Galaxy Note 10 4G (`SM-N970F`) | Exynos 9825 | Supported |
| `beyond0lte` / `1lte` / `2lte` / `x` | Galaxy S10e / S10 / S10+ / S10 5G | Exynos 9820 | Supported |

---

## Key Documentation
- [`docs/N976N_KERNEL_AND_LINEAGEOS_DOSSIER.md`](docs/N976N_KERNEL_AND_LINEAGEOS_DOSSIER.md) — Active ground-truth engineering dossier, `d1x`/`d2x` live audits, dual-node benchmarks, and WIP kernel audit.
- [`docs/samsung-headless-lineageos-nethunter.md`](docs/samsung-headless-lineageos-nethunter.md) — Deep post-mortem, SBOOT/Recovery invariants, Kali NetHunter chroot hardening, and `2026-12-20` errata.
- [`docs/android-kernel-doctrine.md`](docs/android-kernel-doctrine.md) — Kernel compilation, `CONFIG_KPROBES`, vermagic, and boot verification invariants.
- [`headless_patches/README.md`](headless_patches/README.md) — Headless USB ADB, VINTF manifest, `dm_map.c`, and audited `service.d` scripts.

---

## Credits & License
Created by **Antigravity** & **Q.S@RDOR**. Licensed under the [GNU General Public License v2.0](LICENSE).
