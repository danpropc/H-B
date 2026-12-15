#!/system/bin/sh
# H&B (Hotspot and Battery manager) - Boot Service Script (late_start)

case "$0" in
    */*) MODDIR="${0%/*}" ;;
    *) MODDIR="." ;;
esac
MODDIR="$(CDPATH= cd -- "$MODDIR" 2>/dev/null && pwd)"
[ -d "$MODDIR/bin" ] || MODDIR="/data/adb/modules/hotspot_guard"

# Thoát khỏi BusyBox ASH_STANDALONE của KernelSU sang /system/bin/sh để dùng đúng iproute2/setsid hệ thống
if [ "${ASH_STANDALONE:-0}" = "1" ] && [ -x /system/bin/sh ] && [ "${HSG_REEXEC_SYSSH:-0}" != "1" ]; then
    unset ASH_STANDALONE
    export HSG_REEXEC_SYSSH=1
    exec /system/bin/sh "$MODDIR/service.sh" "$@"
fi
unset ASH_STANDALONE

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# Chờ hệ thống khởi động hoàn tất (tối đa ~180 giây, kiểm tra mỗi 1 giây)
tries=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$tries" -lt 180 ]; do
    sleep 1
    tries=$((tries + 1))
done

# Chờ ngắn 2 giây để dịch vụ mạng / sysfs ổn định
sleep 2

. "$MODDIR/bin/common.sh"
boot_start_services "service.sh"
