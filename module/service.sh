#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - Boot Service Script (late_start)

MODDIR="${0%/*}"
DATA_DIR="/data/adb/hotspot_guard"
PID_FILE="$DATA_DIR/daemon.pid"

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# Chờ hệ thống khởi động hoàn tất (tối đa ~180 giây)
tries=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$tries" -lt 90 ]; do
    sleep 2
    tries=$((tries + 1))
done

# Chờ thêm vài giây để dịch vụ mạng (netd / connectivity) sẵn sàng
sleep 5

mkdir -p "$DATA_DIR"

# Dừng tiến trình daemon cũ nếu còn tồn tại
if [ -f "$PID_FILE" ]; then
    old_pid="$(cat "$PID_FILE" 2>/dev/null)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
        kill "$old_pid" 2>/dev/null
        sleep 1
    fi
    rm -f "$PID_FILE"
fi

# 1. Tự động gỡ bỏ thiết lập ép 60Hz/force-idle cũ & áp dụng tối ưu pin + Thermal Guard 4 cấp
if [ -f "$MODDIR/bin/battery.sh" ]; then
    sh "$MODDIR/bin/battery.sh" migrate </dev/null >/dev/null 2>&1 || true
    sh "$MODDIR/bin/battery.sh" apply </dev/null >/dev/null 2>&1 &
fi

# 2. Kích hoạt ngay Chặn quảng cáo 24/7 trên máy chính (kể cả khi chưa bật Hotspot)
if [ -f "$MODDIR/bin/engine.sh" ]; then
    sh "$MODDIR/bin/engine.sh" sync-adblock </dev/null >/dev/null 2>&1 &
fi

# 3. Khởi chạy 1 daemon hướng sự kiện duy nhất (tách session hoàn toàn bằng setsid)
if command -v setsid >/dev/null 2>&1; then
    setsid sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
else
    nohup sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
fi
