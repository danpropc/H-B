#!/system/bin/sh
# H&B (Hotspot and Battery manager) - KernelSU / APatch Boot-Completed Hook
# Tự động đảm bảo Daemon & dịch vụ H&B luôn khởi chạy ngay khi sys.boot_completed=1 (kể cả khi service.sh bị bỏ qua hoặc chậm ở late_start)

case "$0" in
    */*) MODDIR="${0%/*}" ;;
    *) MODDIR="." ;;
esac
MODDIR="$(CDPATH= cd -- "$MODDIR" 2>/dev/null && pwd)"
[ -d "$MODDIR/bin" ] || MODDIR="/data/adb/modules/hotspot_guard"

if [ "${ASH_STANDALONE:-0}" = "1" ] && [ -x /system/bin/sh ] && [ "${HSG_REEXEC_SYSSH:-0}" != "1" ]; then
    unset ASH_STANDALONE
    export HSG_REEXEC_SYSSH=1
    exec /system/bin/sh "$MODDIR/boot-completed.sh" "$@"
fi
unset ASH_STANDALONE

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# Nhường 3 giây cho service.sh chạy trước; nếu Daemon vẫn chưa lên thì khởi chạy ngay lập tức
sleep 3

. "$MODDIR/bin/common.sh"
boot_start_services "boot-completed.sh"
