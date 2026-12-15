#!/system/bin/sh
# Hotspot Guard - KernelSU Action Button Script
# Nhấn nút Action trong KernelSU Manager để bật/tắt nhanh bảo vệ Hotspot

MODDIR="${0%/*}"
export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

. "$MODDIR/bin/common.sh"

load_config

if [ "$ENABLED" = "1" ]; then
    ENABLED="0"
    save_config_kv "ENABLED" "0"
    sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1
    echo "Hotspot Guard: ĐÃ TẮT"
    echo "Đã gỡ toàn bộ giới hạn tốc độ và bộ lọc ứng dụng."
else
    ENABLED="1"
    save_config_kv "ENABLED" "1"
    sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
    IFACE="$(detect_hotspot_iface)"
    echo "Hotspot Guard: ĐÃ BẬT"
    if [ -n "$IFACE" ]; then
        echo "Hotspot đang phát trên giao diện: $IFACE"
    else
        echo "Đang chờ bật phát Wi-Fi Hotspot (tự động áp dụng khi phát)."
    fi
    if [ "$SPEED_LIMIT_ENABLED" = "1" ]; then
        scope_txt="chia chung tổng"
        [ "$SPEED_LIMIT_SCOPE" = "per_device" ] && scope_txt="mỗi thiết bị"
        echo "Giới hạn tốc độ ($scope_txt): Tải xuống ${DOWNLOAD_KBPS} Kbps | Tải lên ${UPLOAD_KBPS} Kbps"
    else
        echo "Giới hạn tốc độ: Đang tắt"
    fi
fi

echo ""
echo "Mở 'Open WebUI' để cấu hình chi tiết tốc độ, ứng dụng và thiết bị."
