#!/system/bin/sh
# Headless Appliance Watchdog — Audited & Cleaned (d2x / SM-N976N)
while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done

locksettings set-disabled true 2>/dev/null
pm disable org.lineageos.setupwizard 2>/dev/null
settings put global device_provisioned 1
settings put secure user_setup_complete 1

# Display & Sleep Policy for Headless Server
settings put global stay_on_while_plugged_in 0
settings put system screen_off_timeout 60000
dumpsys deviceidle disable 2>/dev/null

# Network & Connectivity: Cellular Cutoff & Guaranteed WLAN/BT Invariant
settings put global airplane_mode_radios "cell" 2>/dev/null
settings put global airplane_mode_toggleable_radios "bluetooth,wifi" 2>/dev/null
cmd connectivity airplane-mode enable 2>/dev/null
svc wifi enable 2>/dev/null
iw dev wlan0 set power_save off 2>/dev/null
svc bluetooth enable 2>/dev/null

# Headless USB (File Transfer + ADB) & Wireless ADB Invariants
setprop service.adb.tcp.port 5555 2>/dev/null
setprop persist.sys.usb.config mtp,adb 2>/dev/null
setprop persist.service.adb.enable 1 2>/dev/null

# Persistent Symlink for NetHunter Chroot
ln -sf /data/local/nhsystem/kali-arm64 /data/local/nhsystem/kalifs 2>/dev/null

# Hardware Battery Preservation & I/O / TCP Tuning
echo 1 > /sys/class/power_supply/battery/store_mode 2>/dev/null
echo noop > /sys/block/sda/queue/scheduler 2>/dev/null
echo bbr > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo westwood > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null

cmd audio set-volume 3 15 2>/dev/null
cmd audio set-volume 4 15 2>/dev/null

# Launch Kali NetHunter Chroot & Services
sleep 3
/data/data/com.offsec.nethunter/scripts/bootkali uname >/dev/null 2>&1

# Stale PID cleanup & runtime preparation
rm -f /data/local/nhsystem/kali-arm64/var/run/xrdp/*.pid /data/local/nhsystem/kali-arm64/run/xrdp/*.pid /data/local/nhsystem/kali-arm64/var/run/sshd/*.pid 2>/dev/null
mkdir -p /data/local/nhsystem/kali-arm64/var/run/sshd /data/local/nhsystem/kali-arm64/var/run/xrdp /data/local/nhsystem/kali-arm64/run/xrdp/sockdir /data/local/nhsystem/kali-arm64/tmp/.X11-unix
chmod 1777 /data/local/nhsystem/kali-arm64/tmp/.X11-unix 2>/dev/null

# 1. Idempotent Firewall for SSH (:22 -> LAN + lo + Tailscale only)
iptables -C INPUT -p tcp --dport 22 -j DROP 2>/dev/null || iptables -I INPUT -p tcp --dport 22 -j DROP
iptables -C INPUT -i tailscale0 -p tcp --dport 22 -j ACCEPT 2>/dev/null || iptables -I INPUT -i tailscale0 -p tcp --dport 22 -j ACCEPT
iptables -C INPUT -i wlan0 -s 192.168.1.0/24 -p tcp --dport 22 -j ACCEPT 2>/dev/null || iptables -I INPUT -i wlan0 -s 192.168.1.0/24 -p tcp --dport 22 -j ACCEPT
iptables -C INPUT -i lo -p tcp --dport 22 -j ACCEPT 2>/dev/null || iptables -I INPUT -i lo -p tcp --dport 22 -j ACCEPT

# 2. SSH Server (:22)
pgrep -x sshd >/dev/null 2>&1 || /data/adb/ksu/bin/nh "/usr/sbin/sshd" 2>/dev/null

# 3. D-Bus
/data/adb/ksu/bin/nh "/etc/init.d/dbus restart" 2>/dev/null

# 4. XRDP & Sesman (:3389)
/data/adb/ksu/bin/nh "/etc/init.d/xrdp restart" 2>/dev/null
