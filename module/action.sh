#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - KernelSU Action Button Script
# Nhấn nút Action trong KernelSU Manager để bật/tắt nhanh H&B

MODDIR="${0%/*}"
export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

. "$MODDIR/bin/common.sh"

load_config

if [ "$ENABLED" = "1" ]; then
    ENABLED="0"
    save_config_kv "ENABLED" "0"
    sh "$MODDIR/bin/engine.sh" clear-all >/dev/null 2>&1
    echo "H&B (Hotspot and Battery manager): ĐÃ TẮT"
    echo "Đã gỡ toàn bộ quy tắc giới hạn tốc độ, chặn ứng dụng và AdBlock 24/7."
else
    ENABLED="1"
    save_config_kv "ENABLED" "1"
    start_daemon_detached >/dev/null 2>&1 || true
    sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
    IFACE="$(detect_hotspot_iface 2>/dev/null || true)"
    echo "H&B (Hotspot and Battery manager): ĐÃ BẬT"
    if [ -n "$IFACE" ]; then
        echo "Hotspot đang phát trên giao diện: $IFACE"
    else
        echo "Đang chờ bật phát Wi-Fi Hotspot (AdBlock 24/7 & Thermal Guard vẫn hoạt động nền)."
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
echo "Mở 'Open WebUI' để quản lý thiết bị, chặn quảng cáo 24/7 & giới hạn nhiệt độ (35–45°C)."
