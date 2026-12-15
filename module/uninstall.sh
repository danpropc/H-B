#!/system/bin/sh
# Hotspot Guard - Uninstall Cleanup Script

MODDIR="${0%/*}"
DATA_DIR="/data/adb/hotspot_guard"
PID_FILE="$DATA_DIR/daemon.pid"

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# Dừng daemon nền
if [ -f "$PID_FILE" ]; then
    pid="$(cat "$PID_FILE" 2>/dev/null)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null
        sleep 1
        kill -9 "$pid" 2>/dev/null
    fi
    rm -f "$PID_FILE"
fi

# Gỡ sạch toàn bộ rules iptables / ip6tables / tc và khôi phục tether_offload
if [ -f "$MODDIR/bin/engine.sh" ]; then
    sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1
fi

# Khôi phục toàn bộ thiết lập pin về mặc định hệ thống
if [ -f "$MODDIR/bin/battery.sh" ]; then
    sh "$MODDIR/bin/battery.sh" restore >/dev/null 2>&1
fi

# Xóa thư mục cấu hình và nhật ký
rm -rf "$DATA_DIR"
