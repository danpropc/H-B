# Handoff — H&B (Hotspot and Battery manager) v2.0.0

## 1. Tổng quan dự án
- **Thương hiệu & Tên KernelSU:** `H&B` — `name=Hotspot and Battery manager` (`id=hotspot_guard`, giữ tương thích nâng cấp trực tiếp từ `v1.x` không mất `/data/adb/hotspot_guard`).
- **Phiên bản hiện tại:** `v2.0.0` (`versionCode=200`).
- **GitHub Repository:** `https://github.com/danpropc/H-B` *(GitHub không cho phép ký tự `&` trong tên repo nên sử dụng slug `H-B`, tên cũ `ksu-hotspot-guard` tự động redirect)*.
- **Thiết bị mục tiêu chính:** OPPO Find X6 Pro (Snapdragon 8 Gen 2, ColorOS 15.0.0.861 / Android 15, pin chai ~78%).
- **Gói phát hành:** `dist/HnB-KSU-v2.0.0.zip` (~85 KB, tự động đính kèm vào GitHub Release qua `.github/workflows/ci.yml`).

---

## 2. Kiến trúc H&B v2.0.0

```text
module/
├── module.prop                 # id=hotspot_guard, name=Hotspot and Battery manager, v2.0.0
├── customize.sh                # Installer KernelSU/APatch/Magisk (giữ config cũ, set quyền adblock_base.conf)
├── service.sh                  # Boot: migrate 60Hz/unforce -> battery apply -> sync-adblock 24/7 -> setsid daemon.sh
├── action.sh                   # Nút Action bật/tắt nhanh trong KernelSU Manager
├── uninstall.sh                # Dừng daemon, engine clear-all, battery restore (gỡ sạch 100%)
├── system/bin/hguard           # Lệnh terminal `su -c hguard [toggle|on|off|status|reload|logs]`
├── bin/
│   ├── common.sh               # Config parser 0-fork, parse_max_temp (35–45°C/0.5°C), compute_thermal_thresholds, aliases, caps cache
│   ├── default.conf            # Cấu hình mặc định v2.0.0 (không còn key 60Hz)
│   ├── adblock_base.conf       # Danh sách 203 tên miền chặn QC/tracker tích hợp sẵn (quốc tế + Việt Nam)
│   ├── battery.sh              # Thermal Guard 4 cấp tỷ lệ thuận, Hotspot Cool Mode, ColorOS 15 device_config Doze, migrate 60Hz
│   ├── engine.sh               # AdBlock 24/7 OUTPUT (owner gid=3004 + fail-open), Fast-Path, tc class change tức thì
│   ├── daemon.sh               # 1 daemon hướng sự kiện Single-FIFO (ip monitor link neigh + inotifyd + adaptive ticker 10s/60s)
│   └── cli.sh                  # JSON API v2.0.0 cho WebUI (status, save-config, alias, adblock-domain, client-limit)
└── webroot/
    ├── index.html              # 5 tab WebUI H&B (100% offline)
    ├── style.css               # Dark/Light theme + numeric temp input, alias editor, custom adblock domain rows
    ├── app.js                  # Logic WebUI: validation 35–45°C, inline alias, per-device limit toggle, custom adblock
    └── ksu.js                  # KernelSU bridge + Preview Mode mock backend v2.0.0
```

---

## 3. Các quyết định kỹ thuật quan trọng trong v2.0.0

1. **Giới hạn nhiệt độ tối đa 35°C – 45°C (bước 0.5°C):**
   - `parse_max_temp()` trong `common.sh` chuẩn hóa 0-fork thành phần mười độ C (`BAT_MAX_TEMP_T`, kẹp cứng `350..450`) và `compute_thermal_thresholds()` nội suy tỷ lệ thuận 4 cấp theo `eff_t / 380`.
   - Khi vừa phát Wi-Fi (`HOTSPOT_COOL_MODE=1`) vừa cắm sạc, ngưỡng hiệu dụng tự động giảm sớm `1.0°C` (`eff_t - 10`).
2. **Gỡ bỏ hoàn toàn khóa 60Hz & tối ưu ColorOS 15.0.0.861:**
   - Xóa sạch toàn bộ logic ép `peak_refresh_rate`/`min_refresh_rate` 60Hz; `battery.sh migrate` tự động khôi phục các khóa 60Hz sót lại từ `v1.x` và chạy `dumpsys deviceidle unforce`.
   - Đã loại bỏ `dumpsys deviceidle force-idle` ở chế độ tắt màn hình (vốn gây trễ thông báo trên ColorOS 15); thay bằng `cmd device_config put device_idle` (Android 12–15) kết hợp nén `uclamp` CPU.
3. **Chặn quảng cáo 24/7 trên máy chính + Hotspot + Web tùy biến:**
   - `dnsmasq :5354` chạy bằng `-k -u root -g net_raw` (GID `3004`). Chuỗi `HSG_LOCAL_DNS` (`nat OUTPUT`) loại trừ `-m owner --uid-owner 0 --gid-owner 3004 -j RETURN` trước khi `REDIRECT --to-ports 5354` để chống lặp vô hạn.
   - Bảo vệ cổng `5354` trên `filter INPUT` qua `HSG_DNSP` (chỉ mở cho `lo` và giao diện Hotspot).
   - Cơ chế **fail-open**: chỉ cài redirect khi `dnsmasq` thực sự chạy; daemon giám sát `kill -0` và tự gỡ redirect nếu `dnsmasq` chết không hồi phục.
   - Tự phát hiện `private_dns_mode=hostname` (Strict) để nhường Private DNS và hiện cảnh báo trên WebUI.
   - Tách bạch chặn ứng dụng Hotspot (TikTok/YouTube) khỏi máy chính khi `ADBLOCK_LOCAL_ENABLED=1` và `BLOCK_LOCAL_APPS=0`.
4. **Fast-Path & Tản nhiệt Hotspot:**
   - Trong `HSG_FWD_IN`, sau lọc MAC Block/VIP và `HSG_UL_LIMIT`, chèn `-m conntrack --ctstate ESTABLISHED,RELATED -m connbytes --connbytes 6: --connbytes-dir original --connbytes-mode packets -j RETURN` — bỏ qua DPI/DNS/QUIC cho toàn bộ lưu lượng đã thiết lập mà **không làm mất thống kê `tetherctrl_FORWARD`** và **không phá SNI DPI 5 gói đầu**.
   - Tốc độ riêng từng thiết bị áp dụng tức thì qua `engine.sh client-update <mac>` (`tc class change` trên `classid 1:100..250` lưu trong `tc_classes.map`) không làm rớt mạng máy khác.
5. **Tài nguyên dự kiến của daemon nền:**
   - Shell daemon + các tiến trình chặn sự kiện (`ip monitor`, `inotifyd`, ticker): **~1.5 – 2.5 MB RSS**, **~0.0% CPU khi nhàn rỗi** (block trong kernel syscall, 0 fork khi kiểm tra nhiệt, tắt hoàn toàn đọc cảm biến khi màn tắt & không sạc).
   - `dnsmasq --cache-size=1000 --no-poll`: **~2 – 10 MB RAM** tùy dung lượng `/system/etc/hosts`.

---

## 4. Hướng dẫn kiểm thử thực tế trên OPPO Find X6 Pro (ColorOS 15.0.0.861)

1. Flash `HnB-KSU-v2.0.0.zip` qua KernelSU Manager và khởi động lại máy.
2. Mở WebUI → kiểm tra pill **Daemon: Event-Driven (0% CPU)** và **AdBlock 24/7**.
3. Kiểm tra tần số quét màn hình trong Cài đặt ColorOS vẫn giữ **Tự động / 120Hz (LTPO)** mượt mà (kể cả khi bật Pin cực hạn hoặc sạc ấm).
4. Kiểm tra Chặn quảng cáo 24/7 (đặt Private DNS sang *Tự động* hoặc *Tắt*):
   ```sh
   su -c 'iptables -t nat -S OUTPUT'
   su -c 'iptables -t nat -S HSG_LOCAL_DNS'
   su -c 'ping -c 1 doubleclick.net'   # kỳ vọng phân giải về 0.0.0.0
   ```
5. Trong tab **Chặn App → Chặn quảng cáo 24/7**, thêm 1 tên miền thử nghiệm (VD `example.org`), kiểm tra chặn tức thì trên trình duyệt, sau đó bấm nút công tắc tạm tắt/xóa để kiểm tra nhả chặn tức thì.
6. Bật **Wi-Fi Hotspot**, vào tab **Thiết bị**:
   - Đặt tên gợi nhớ cho thiết bị kết nối, ngắt kết nối Wi-Fi thiết bị đó rồi kết nối lại để xác nhận tên gợi nhớ giữ nguyên theo MAC.
   - Kéo thanh giới hạn tốc độ riêng cho 1 máy và bấm **Áp dụng tức thì** → xác nhận máy còn lại không bị rớt mạng.
   - Kiểm tra Fast-Path: `su -c 'iptables -S HSG_FWD_IN'`.
7. Trong tab **Pin cực hạn**, thử nhập giá trị ngoài `35–45` (VD `30` hoặc `50`) để kiểm tra cảnh báo validate, sau đó đặt mức mong muốn (VD `37.5°C` hoặc `38°C`), vừa phát Hotspot vừa cắm sạc và xem log hoạt động:
   ```sh
   su -c hguard status
   su -c hguard logs
   ```
