#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.4 - KernelSU / APatch / Magisk Installer Script

SKIPUNZIP=0

ui_print "================================================"
ui_print "  H&B — Hotspot and Battery manager v2.0.4      "
ui_print "  ColorOS 15 Safe • 120Hz Preserved • 24/7 Ads  "
ui_print "================================================"

if [ -n "$KSU" ]; then
    ui_print "- Phát hiện môi trường: KernelSU ($KSU_VER_CODE)"
elif [ -n "$APATCH" ]; then
    ui_print "- Phát hiện môi trường: APatch ($APATCH_VER_CODE)"
else
    ui_print "- Phát hiện môi trường: Magisk / Root khác"
    ui_print "  (Cần KSUWebUI / WebUI-X để mở giao diện WebUI)"
fi

# Thiết lập quyền thực thi cho scripts, thư mục bin và lệnh terminal hguard
# LƯU Ý: KHÔNG thay đổi quyền/SELinux context của thư mục webroot!
ui_print "- Thiết lập quyền thực thi cho module..."
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
set_perm "$MODPATH/bin/default.conf" 0 0 0644
set_perm "$MODPATH/bin/adblock_base.conf" 0 0 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/boot-completed.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
if [ -d "$MODPATH/system/bin" ]; then
    set_perm_recursive "$MODPATH/system/bin" 0 0 0755 0755
fi

# Giữ thư mục dữ liệu bền vững ngoài module (bảo toàn cấu hình & tên gợi nhớ khi cập nhật từ 1.x -> 2.0)
DATA_DIR="/data/adb/hotspot_guard"
mkdir -p "$DATA_DIR"
chmod 0755 "$DATA_DIR"

if [ ! -f "$DATA_DIR/config.conf" ]; then
    ui_print "- Khởi tạo cấu hình mặc định tại $DATA_DIR/config.conf"
    cp "$MODPATH/bin/default.conf" "$DATA_DIR/config.conf"
    chmod 0644 "$DATA_DIR/config.conf"
else
    ui_print "- Giữ nguyên cấu hình & tên gợi nhớ hiện có tại $DATA_DIR"
fi

# Kiểm tra công cụ hệ thống hỗ trợ
ui_print "- Kiểm tra công cụ hệ thống:"
for bin in tc iptables ip6tables ip settings conntrack inotifyd; do
    if command -v "$bin" >/dev/null 2>&1; then
        ui_print "  [OK] $bin"
    else
        ui_print "  [TÙY CHỌN] Không tìm thấy $bin"
    fi
done

DNSMASQ_FOUND=""
for p in "$MODPATH/bin/dnsmasq" "$DATA_DIR/dnsmasq" "$(command -v dnsmasq 2>/dev/null || true)" /system/bin/dnsmasq /apex/com.android.tethering/bin/dnsmasq /vendor/bin/dnsmasq; do
    if [ -n "$p" ] && [ -x "$p" ]; then
        DNSMASQ_FOUND="$p"
        break
    fi
done
if [ -n "$DNSMASQ_FOUND" ]; then
    ui_print "  [OK] dnsmasq ($DNSMASQ_FOUND) — hỗ trợ Chặn QC 24/7 & Hotspot"
else
    ui_print "  [LƯU Ý] Không tìm thấy dnsmasq — vẫn lọc tốt qua iptables/tc"
fi

ui_print "================================================"
ui_print " Cài đặt hoàn tất! Hãy khởi động lại máy."
ui_print " Mở KernelSU -> Modules -> Hotspot and Battery"
ui_print " manager -> 'Open WebUI' hoặc: su -c hguard"
ui_print "================================================"
