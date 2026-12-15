#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - Uninstall Cleanup Script

MODDIR="${0%/*}"
DATA_DIR="/data/adb/hotspot_guard"
PID_FILE="$DATA_DIR/daemon.pid"

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# 1. Dừng daemon nền gọn gàng (tự dọn các tiến trình con & FIFO qua trap TERM)
if [ -f "$PID_FILE" ]; then
    pid="$(cat "$PID_FILE" 2>/dev/null)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null
        sleep 1
        kill -9 "$pid" 2>/dev/null
    fi
    rm -f "$PID_FILE"
fi

# 2. Gỡ sạch 100% rules Hotspot, AdBlock 24/7 OUTPUT, port guard INPUT, dnsmasq, tc và khôi phục tether_offload
if [ -f "$MODDIR/bin/engine.sh" ]; then
    sh "$MODDIR/bin/engine.sh" clear-all >/dev/null 2>&1
fi

# 3. Khôi phục toàn bộ thiết lập pin, device_config Doze, unforce Doze và gỡ mọi thiết lập 60Hz cũ
if [ -f "$MODDIR/bin/battery.sh" ]; then
    sh "$MODDIR/bin/battery.sh" restore >/dev/null 2>&1
fi

# 4. Xóa thư mục cấu hình và nhật ký
rm -rf "$DATA_DIR"
