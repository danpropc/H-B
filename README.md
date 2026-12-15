# H&B — Hotspot and Battery manager (v2.0.0)

> Module **KernelSU / APatch / Magisk + WebUI 100% offline**, thiết kế tối ưu cho **OPPO Find X6 Pro (Snapdragon 8 Gen 2 • ColorOS 15.0.0.861 / Android 15)** và các máy Android đã root có pin chai (~78%).
>
> **Tên hiển thị trong KernelSU:** `Hotspot and Battery manager`  
> **Repository GitHub:** [danpropc/H-B](https://github.com/danpropc/H-B) *(GitHub không hỗ trợ ký tự `&` trong URL repo nên dùng slug `H-B`)*

---

## Điểm nổi bật của H&B v2.0.0

### 1. Tuỳ chỉnh giới hạn nhiệt độ tối đa (35°C – 45°C, bước 0.5°C)
- Ô nhập số trực tiếp (`35` – `45°C`, bước `0.5°C`) đồng bộ hai chiều với thanh trượt và kiểm tra chặt chẽ giá trị ngoài khoảng.
- **4-Stage Continuous Cool-Charge Thermal Guard** tự động nội suy tỷ lệ thuận 4 cấp giảm dòng sạc (`oplus_chg cool_down`, `bcc_current`, `constant_charge_current_max`, `usb/current_max`) và trần CPU/GPU theo ngưỡng bạn chọn:
  - **Cấp 1** (~−2.5°C): giảm dòng sạc sớm ~2A, uclamp 52%, GPU 75%.
  - **Cấp 2** (~−1.5°C): sạc chậm mát ~1.2A, uclamp 44%, GPU 60%.
  - **Cấp 3** (~−0.5°C): **sạc duy trì siêu mát ~500–600mA** (vẫn sạc liên tục, không ngắt sạc trừ khi người dùng tắt tùy chọn giữ sạc), uclamp 34%, GPU 48%.
  - **Cấp 4** (~+1.2°C): chỉ tạm ngắt sạc khẩn cấp khi vượt an toàn, tự mở lại sạc duy trì ngay khi hạ về dưới ngưỡng.

### 2. Không khoá tần số quét 60Hz & Tối ưu mượt mà cho ColorOS 15.0.0.861
- **Gỡ bỏ hoàn toàn** mọi cơ chế ép 60Hz (`peak_refresh_rate`, `min_refresh_rate`, `oplus_customize_screen_refresh_rate`, SurfaceFlinger) — giữ nguyên tần số quét thích ứng **120Hz / LTPO** ở mọi chế độ.
- Tự động khôi phục các thiết lập ép 60Hz cũ và chạy `dumpsys deviceidle unforce` ngay khi khởi động / cập nhật từ bản 1.x lên 2.0.
- Hỗ trợ Android 15 Doze qua `cmd device_config put device_idle` (kèm sao lưu/khôi phục gốc), App Freezer (`cached_apps_freezer`), `uclamp`, `cmd power set-mode` và **không gọi `force-idle`** khi tắt màn hình để giữ thông báo Zalo/Messenger tức thì.

### 3. Quản lý, đặt tên gợi nhớ & giới hạn tốc độ độc lập từng thiết bị Hotspot
- Hiển thị theo thời gian thực toàn bộ thiết bị kết nối (gộp từ `ip neigh`, `/proc/net/arp` và `dnsmasq.leases`).
- **Tên gợi nhớ bền vững (Custom Alias):** đặt / sửa / xóa tên dễ nhớ (VD: *"iPad của tôi"*, *"Laptop làm việc"*, *"Máy khách"*), lưu theo ánh xạ `MAC -> Alias` tại `/data/adb/hotspot_guard/aliases.conf` — tự nhận đúng tên dù DHCP cấp lại IP khác.
- **Giới hạn tốc độ từng máy tức thì:** bật/tắt giới hạn Download/Upload riêng, cấp VIP hoặc Chặn; cập nhật ngay nhánh `tc` HTB bằng `tc class change` **không làm rớt kết nối các máy khác**.

### 4. Chặn quảng cáo 24/7 trên máy chính + Dùng chung Hotspot + Chặn web tuỳ biến
- **Chặn quảng cáo 24/7 trên chính điện thoại (kể cả khi tắt Hotspot):** hoạt động trên Wi-Fi và 4G/5G bằng cách chuyển hướng `OUTPUT :53` → `dnsmasq :5354`, **loại trừ chính tiến trình `dnsmasq` (`-m owner --uid-owner 0 --gid-owner 3004 -j RETURN`)** chống lặp vô hạn, tự động **fail-open** nếu `dnsmasq` ngừng và tự nhường nếu máy bật Private DNS cố định.
- **Tích hợp sẵn bộ lọc gọn nhẹ** (`bin/adblock_base.conf`, >200 tên miền QC/tracker phổ biến toàn cầu + Việt Nam), tự gộp với `/system/etc/hosts` (AdAway / Re-Malwack) nếu có.
- **Dùng chung khi phát Hotspot:** mọi máy kết nối tự động hưởng bộ lọc (trừ máy VIP) + chặn rò rỉ DNS IPv6 cổng 53.
- **Mục Chặn trang web tuỳ biến:** thêm, bật/tắt nhanh từng tên miền hoặc xóa trực tiếp trên WebUI; tự ghi `address=/domain/0.0.0.0` & `address=/domain/::`, reload `dnsmasq` và flush `conntrack` DNS tức thì.

### 5. Kiến trúc tiến trình siêu gọn & Chống nóng chuyên sâu khi phát Wi-Fi
- **Tối đa 1 daemon quản lý chính + 1 tiến trình `dnsmasq` (`--cache-size=1000 --no-poll`)**, không đẻ tiến trình rác/zombie.
- **100% Event-Driven (Single-FIFO):** lắng nghe `ip -o monitor link neigh` + `inotifyd` theo dõi thay đổi cấu hình + bộ hẹn giờ thích ứng (`10s` khi màn sáng/đang sạc/phát Wi-Fi, `60s` khi tắt màn không sạc). **Không vòng lặp polling `sleep 1`/`sleep 2`.**
- **0-fork kiểm tra nhiệt/pin:** chỉ dùng POSIX built-in `read < /sys/...`. Khi **tắt màn hình + không cắm sạc + pin mát**, tạm dừng hoàn toàn việc đọc cảm biến nhiệt độ.
- **Fast-Path gói tin:** chèn rule `ESTABLISHED,RELATED` (`connbytes 6:`) ở đầu `HSG_FWD_IN` và `HSG_FWD_OUT` để gói đã thiết lập thoát ngay O(1) mà vẫn giữ nguyên SNI DPI 5 gói đầu và thống kê `tetherctrl_FORWARD` của Android. Chỉ tắt BPF/Hardware Tether Offload khi thực sự có luật giới hạn tốc độ hoặc chặn app.
- **Hotspot Cool Mode:** khi phát Wi-Fi, tự hạ nhẹ trần cụm Big/Prime (`uclamp` + `scaling_max_freq`), hạn chế đồng bộ nền không thiết yếu và **hạ ngưỡng Thermal Guard sớm hơn 1.0°C** nếu vừa phát Wi-Fi vừa sạc.

---

## Cài đặt & Sử dụng

1. Tải file `HnB-KSU-v2.0.0.zip` từ mục [Releases](https://github.com/danpropc/H-B/releases).
2. Mở **KernelSU Manager → Modules → Install from storage** → chọn file ZIP → khởi động lại máy.
3. Mở **KernelSU → Modules → Hotspot and Battery manager → Open WebUI** (hoặc dùng lệnh `su -c hguard [status|toggle|reload|logs]`).

> Cập nhật từ bản `Hotspot Guard v1.x`: giữ nguyên `id=hotspot_guard` và thư mục `/data/adb/hotspot_guard` nên toàn bộ cấu hình cũ được bảo toàn, đồng thời tự động gỡ bỏ các thiết lập ép 60Hz cũ.

---

## Kiểm thử & Đóng gói từ mã nguồn

```sh
sh test.sh
```

File ZIP flashable được tạo tại `dist/HnB-KSU-v2.0.0.zip`.
