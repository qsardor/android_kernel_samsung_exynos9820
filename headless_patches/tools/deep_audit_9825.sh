#!/system/bin/sh
echo "=========================================="
echo "DEVICE: $(getprop ro.product.device) ($(getprop ro.product.model)) | BL: $(getprop ro.bootloader)"
echo "KERNEL: $(uname -a)"
echo "=========================================="

echo "--- 1. CPU & SIMD/LLM FEATURES ---"
grep -m1 "^Features" /proc/cpuinfo
for c in 0 4 6; do
  echo "cpu$c: gov=$(cat /sys/devices/system/cpu/cpu$c/cpufreq/scaling_governor 2>/dev/null) cur=$(cat /sys/devices/system/cpu/cpu$c/cpufreq/scaling_cur_freq 2>/dev/null) max=$(cat /sys/devices/system/cpu/cpu$c/cpufreq/cpuinfo_max_freq 2>/dev/null)"
done
echo "online_cpus: $(cat /sys/devices/system/cpu/online)"

echo "--- 2. GPU (MALI-G76 MP12) & NPU ---"
echo "mali_clock: $(cat /sys/devices/platform/18500000.mali/clock 2>/dev/null) | dvfs_table: $(cat /sys/devices/platform/18500000.mali/dvfs_table 2>/dev/null)"
echo "libOpenCL: $(ls -lh /vendor/lib64/libOpenCL.so* /vendor/lib64/egl/libGLES_mali.so 2>/dev/null | tr '\n' ' ')"
echo "NPU_NODES: $(ls -la /dev/vertex* /dev/npu* /sys/class/misc/*npu* 2>/dev/null | tr '\n' ' ')"
echo "VIRGL_LOCAL: $(ls -la /data/local/virgl /data/local/tmp/mali-boost /data/local/tmp/gpu-suite 2>/dev/null | head -n 8)"

echo "--- 3. KERNEL CAPABILITIES (DOCKER / KVM / WIREGUARD / BBR / ZSTD / HID / MONITOR) ---"
zcat /proc/config.gz | grep -E "^(CONFIG_KVM|CONFIG_VIRTUALIZATION|CONFIG_USER_NS|CONFIG_PID_NS|CONFIG_NET_NS|CONFIG_CGROUP_PIDS|CONFIG_OVERLAY_FS|CONFIG_VETH|CONFIG_BRIDGE|CONFIG_WIREGUARD|CONFIG_TCP_CONG_BBR|CONFIG_CRYPTO_ZSTD|CONFIG_USB_CONFIGFS_F_HID|CONFIG_MAC80211|CONFIG_CFG80211|CONFIG_BPF_JIT|CONFIG_ANDROID_PARANOID_NETWORK)=" | sort

echo "--- 4. STORAGE & UFS 3.0 QUICK BENCH (128 MB) ---"
df -h /data /system /vendor 2>/dev/null
T1=$(cat /proc/uptime | awk '{print $1}')
dd if=/dev/zero of=/data/local/tmp/_ufs_bench.bin bs=1048576 count=128 2>/dev/null
sync
T2=$(cat /proc/uptime | awk '{print $1}')
echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
T3=$(cat /proc/uptime | awk '{print $1}')
dd if=/data/local/tmp/_ufs_bench.bin of=/dev/null bs=1048576 2>/dev/null
T4=$(cat /proc/uptime | awk '{print $1}')
rm -f /data/local/tmp/_ufs_bench.bin
echo "UFS_128M_WRITE: $T1 -> $T2 | UFS_128M_READ: $T3 -> $T4"

echo "--- 5. WIFI & NETWORK ---"
iw dev wlan0 link 2>/dev/null || true
iw dev wlan0 get power_save 2>/dev/null || true
echo "PING_PEER: $(ping -c 1 -W 1 192.168.1.110 >/dev/null 2>&1 && echo 110_OK || echo 110_NO) | $(ping -c 1 -W 1 192.168.1.111 >/dev/null 2>&1 && echo 111_OK || echo 111_NO)"

echo "--- 6. BATTERY HEALTH & THERMALS ---"
for f in capacity status voltage_now current_now temp battery_cycle store_mode store_mode_max store_mode_min batt_full_capacity; do
  v=$(cat /sys/class/power_supply/battery/$f 2>/dev/null)
  [ -n "$v" ] && printf "%s=%s " "$f" "$v"
done
echo ""
for tz in /sys/class/thermal/thermal_zone*; do
  t=$(cat "$tz/type" 2>/dev/null)
  v=$(cat "$tz/temp" 2>/dev/null)
  case "$t" in
    BIG|MID|LITTLE|G3D|ISP|NPU|battery) printf "%s=%s " "$t" "$v" ;;
  esac
done
echo ""

echo "--- 7. KALI CHROOT & INSTALLED TOOLS ---"
KALI=/data/local/nhsystem/kali-arm64
if [ -d "$KALI" ]; then
  echo "KALI_OPT: $(ls $KALI/opt 2>/dev/null | tr '\n' ' ')"
  echo "KALI_USR_LOCAL_BIN: $(ls $KALI/usr/local/bin 2>/dev/null | tr '\n' ' ')"
  echo "KALI_BINS: $(for b in python3 gcc clang go rustc node docker tailscale cockpit-ws nmap aircrack-ng llama-cli; do [ -x "$KALI/usr/bin/$b" -o -x "$KALI/usr/local/bin/$b" -o -x "$KALI/usr/sbin/$b" ] && printf "%s " "$b"; done)"
  echo "KALI_OS: $(grep PRETTY_NAME $KALI/etc/os-release 2>/dev/null)"
else
  echo "NO_KALI_CHROOT"
fi

echo "--- 8. UNUSUAL / INTERESTING DMESG & KSU MODULES ---"
echo "KSU_MODULES: $(ls /data/adb/modules 2>/dev/null | tr '\n' ' ')"
echo "CONFIGFS_FUNCS: $(ls /config/usb_gadget/g1/functions 2>/dev/null | tr '\n' ' ')"
dmesg | grep -iE "npu|mali|ufs|bcmdhd|dhd|exynos-drm|qbt2000" | head -n 12
