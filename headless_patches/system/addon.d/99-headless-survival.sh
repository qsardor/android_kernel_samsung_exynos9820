#!/sbin/sh
#
# ADDOND_VERSION=2
#
# /system/addon.d/99-headless-survival.sh
# Headless LineageOS 23.2 & KernelSU Survival Hook
# Preserves custom headless kernel, headless_usb.rc, usb_diag.sh, and addon.d hook across OTAs.
# Created by Antigravity & Q.S@RDOR
#

. /tmp/backuptool.functions

BOOT_DEV="/dev/block/by-name/boot"
BACKUP_PATH="/tmp/headless_boot_backup.img"
DATA_BACKUP="/data/adb/headless_guardian/boot_backup.img"

list_files() {
cat <<EOF
etc/init/headless_usb.rc
etc/headless_vendor_manifest.xml
bin/usb_diag.sh
addon.d/99-headless-survival.sh
EOF
}

case "$1" in
  backup)
    list_files | while read FILE REPLACEMENT; do
      backup_file "$S/$FILE"
    done
    if [ -b "$BOOT_DEV" ]; then
      dd if="$BOOT_DEV" of="$BACKUP_PATH" bs=4096 2>/dev/null
    elif [ -f "$DATA_BACKUP" ]; then
      cp -f "$DATA_BACKUP" "$BACKUP_PATH"
    fi
  ;;
  restore)
    list_files | while read FILE REPLACEMENT; do
      R=""
      [ -n "$REPLACEMENT" ] && R="$S/$REPLACEMENT"
      [ -f "$C/$S/$FILE" ] && restore_file "$S/$FILE" "$R"
    done
    [ -f "$S/etc/init/headless_usb.rc" ] && chmod 644 "$S/etc/init/headless_usb.rc"
    [ -f "$S/bin/usb_diag.sh" ] && chmod 755 "$S/bin/usb_diag.sh"
  ;;
  pre-backup) ;;
  post-backup) ;;
  pre-restore) ;;
  post-restore)
    if [ -f "$BACKUP_PATH" ] && [ -b "$BOOT_DEV" ]; then
      dd if="$BACKUP_PATH" of="$BOOT_DEV" bs=4096 2>/dev/null
      sync
    elif [ -f "$DATA_BACKUP" ] && [ -b "$BOOT_DEV" ]; then
      dd if="$DATA_BACKUP" of="$BOOT_DEV" bs=4096 2>/dev/null
      sync
    fi
  ;;
esac
