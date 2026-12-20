---
trigger: model_decision
description: Mandatory operational invariants for Android Linux kernel compilation, KernelSU-Next, SusFS stealth, and Samsung/Qualcomm hardware diagnostics.
---

# Android Linux Kernel, KernelSU & SusFS Stealth Doctrine

> **Authoritative Operational Doctrine & Invariants**  
> **Authors:** Created by Antigravity & Q.S@RDOR  
> **Deep Reference Manual:** `C:\Users\Sardor\.gemini\config\skills\mobile-hardware-diagnostics\references\android-kernel-susfs-master-doctrine.md`

---

## 1. Zero-Warning & Zero-Error Compilation Standard
1. **Artifact Existence != Compilation Success:** Never declare build success simply because `Image`, `boot.img`, or a `.zip` artifact exists. Build scripts frequently ignore sub-module failures or produce unpatched stock kernels while silently dropping KernelSU or driver hooks.
2. **Mandatory Build Log Inspection:** Parse compiler output for:
   - `WARNING: EXPORT symbol "..." [vmlinux] version generation failed, symbol will not be versioned.`
   - `No such file or directory` (missing vendor headers or scripts).
   - `pattern not found` or `patch unexpectedly failed`.
   - Fix all quirks at root cause; never silence diagnostics with `2>/dev/null`.

---

## 2. Kernel Configuration & Architecture Invariants
1. **Inline Macro Trap (`CONFIG_KPROBES` vs LKM):**
   - Out-of-tree loadable modules (LKM) calling `register_kprobe` must NEVER compile against headers where `CONFIG_KPROBES` is disabled.
   - Disabled kprobes inline `mov w0, #-38; ret` (-ENOSYS), preventing runtime symbol absolutization (`susfs_insmod`).
   - Mandate: Set `CONFIG_KPROBES=y`, `CONFIG_KRETPROBES=y`, `CONFIG_KSU_KPROBES_HOOK=y` before generating headers.
2. **Wi-Fi Vermagic Preservation:**
   - Vendor out-of-tree drivers (`dhd.ko`, `wlan.ko`) loaded from `/vendor/lib/modules/` reject the kernel if vermagic mismatches.
   - Set `CONFIG_LOCALVERSION_AUTO=n` and match exact `UTS_RELEASE` and vermagic string via `modinfo`.
3. **Module Signature Enforcement Bypass:**
   - In-memory symbol mutation (`susfs_insmod`) invalidates cryptographic signatures.
   - Disable `CONFIG_MODULE_SIG_FORCE` in kernel `.config`.

---

## 3. SusFS Stealth Invariants
1. **Tripartite Mount Hiding (`show_probes=3/3`):**
   - Intercept `/proc/<pid>/mountstats`, `/proc/<pid>/mountinfo`, and `/proc/mounts`.
   - Rewrite `stx_mnt_id` dynamically to match the parent underlying filesystem.
2. **Path & Directory Entry Hiding:**
   - All paths associated with root managers (`/data/adb/modules`, `/data/adb/ksu`, `/system/bin/su`) must return `ENOENT (-2)` to non-root callers (`uid >= 10000`).
3. **Self-Hiding Nodes & Boot-Time Supercall Arming:**
   - Control nodes (`/proc/susfs_*`, `/sys/module/susfs_guard_lkm`) must be self-hiding.
   - Arm SusFS in `post-fs-data` before Zygote forks applications:
     `/data/adb/modules/susfs_guard_lkm/susfs_sc 0x55561 0100000000000000`

---

## 4. Hardware Verification & Anti-Bootloop Invariants
1. **Dynamic Boot Verification:** Never push or flash a kernel without verifying checksums and target partition offsets. Verify live boot stability via `adb logcat` and `dmesg`.
2. **Hardware Sovereignty:** No temporary hacks or synthetic mock drivers. All patches must reside in source trees.

> For device-specific deep implementation walkthroughs, register layouts, and patch sets, consult:  
> [android-kernel-susfs-master-doctrine.md](file:///C:/Users/Sardor/.gemini/config/skills/mobile-hardware-diagnostics/references/android-kernel-susfs-master-doctrine.md)
