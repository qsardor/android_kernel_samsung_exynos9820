#!/system/bin/sh
OUT="/cache/usb_diag_loop.txt"
: > "$OUT"
chmod 644 "$OUT"

ensure_adb_gadget() {
  TAG="$1"
  echo "=== T=$TAG DATE=$(date) ===" >> "$OUT"
  if [ -z "$(pidof adbd)" ]; then
    echo "Starting adbd..." >> "$OUT"
    start adbd >> "$OUT" 2>&1
    i=0
    while [ $i -lt 25 ]; do
      [ -e /dev/usb-ffs/adb/ep1 ] && break
      sleep 0.2
      i=$((i + 1))
    done
  fi

  HAS_ADB=$(ls -la /config/usb_gadget/g1/configs/b.1/ 2>/dev/null | grep -c "ffs.adb")
  UDC_NOW=$(cat /config/usb_gadget/g1/UDC 2>/dev/null)
  VID_NOW=$(cat /config/usb_gadget/g1/idVendor 2>/dev/null)
  PID_NOW=$(cat /config/usb_gadget/g1/idProduct 2>/dev/null)
  echo "pre: boot=$(getprop sys.boot_completed) adbd=$(pidof adbd) ep1=$(ls /dev/usb-ffs/adb/ep1 2>/dev/null) UDC=$UDC_NOW VID=$VID_NOW PID=$PID_NOW has_adb=$HAS_ADB" >> "$OUT"

  if [ "$HAS_ADB" -eq 0 ] && [ -e /dev/usb-ffs/adb/ep1 ]; then
    echo "Binding ffs.adb to configfs b.1..." >> "$OUT"
    echo "" > /config/usb_gadget/g1/UDC 2>>"$OUT"
    if [ "$PID_NOW" = "0x0000" ] || [ -z "$PID_NOW" ]; then
      echo "0x18d1" > /config/usb_gadget/g1/idVendor 2>>"$OUT"
      echo "0x4ee7" > /config/usb_gadget/g1/idProduct 2>>"$OUT"
    fi
    if [ ! -e /config/usb_gadget/g1/configs/b.1/function1 ]; then
      ln -s /config/usb_gadget/g1/functions/ffs.adb /config/usb_gadget/g1/configs/b.1/function1 2>>"$OUT"
    elif [ ! -e /config/usb_gadget/g1/configs/b.1/f2 ]; then
      ln -s /config/usb_gadget/g1/functions/ffs.adb /config/usb_gadget/g1/configs/b.1/f2 2>>"$OUT"
    fi
    echo "10c00000.dwc3" > /config/usb_gadget/g1/UDC 2>>"$OUT"
    echo "post: UDC=$(cat /config/usb_gadget/g1/UDC 2>/dev/null) b.1=$(ls /config/usb_gadget/g1/configs/b.1/ 2>/dev/null | tr '\n' ' ')" >> "$OUT"
  elif [ -z "$UDC_NOW" ] && [ -e /dev/usb-ffs/adb/ep1 ] && [ "$HAS_ADB" -gt 0 ]; then
    echo "Rebinding empty UDC..." >> "$OUT"
    echo "10c00000.dwc3" > /config/usb_gadget/g1/UDC 2>>"$OUT"
  fi
  sync
}

sleep 10
ensure_adb_gadget "10s"
sleep 15
ensure_adb_gadget "25s"
sleep 20
ensure_adb_gadget "45s"
sleep 30
ensure_adb_gadget "75s"
