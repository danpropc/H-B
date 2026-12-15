# Hotspot Guard — Module KernelSU (WebUI)

Module dành cho thiết bị Android đã root bằng **KernelSU / KernelSU-Next / APatch** (hoặc Magisk + KSUWebUI / WebUI-X), giúp **giới hạn tốc độ truy cập mạng** và **chặn / bóp băng thông các ứng dụng tốn nhiều dữ liệu** (TikTok, YouTube, Facebook Reels, Instagram, Netflix, Twitch, Shopee Live, Bilibili/Douyin...) khi bạn bật **Phát Wi-Fi (Hotspot / Tethering)**.

## Tính năng chính

1. **Giới hạn tốc độ mạng khi phát Wi-Fi Hotspot (Tổng & Từng thiết bị)**:
   - Hỗ trợ **2 chế độ mặc định**:
     - **Mỗi thiết bị độc lập (`per_device`)**: mỗi máy kết nối đều nhận riêng tối đa mức tốc độ bạn đặt (VD: mỗi máy tối đa `5 Mbps` Download / `2 Mbps` Upload).
     - **Chia chung tổng (`shared`)**: toàn bộ thiết bị kết nối chia chung tổng băng thông.
   - **Đặt tốc độ riêng cho từng thiết bị theo MAC**: ngay trong tab **Thiết bị**, bạn có thể chọn bất kỳ máy nào đang kết nối để giới hạn tốc độ Download/Upload riêng (VD: điện thoại A `1 Mbps`, laptop B `10 Mbps`, máy C cấp **VIP không giới hạn**, hoặc **Chặn**).
   - Daemon nền tự động nhận diện thiết bị mới kết nối vào Hotspot để cấp nhánh `tc` HTB riêng trong vài giây.
   - Ưu tiên dùng Linux Traffic Control (`tc` HTB + `fq_codel` / TBF + `ingress`), tự động dự phòng sang `iptables hashlimit` nếu kernel bị rút gọn.

2. **Chặn hoặc Bóp băng thông ứng dụng tốn dữ liệu (4 lớp bảo vệ)**:
   - Hỗ trợ 3 chế độ cho từng ứng dụng:
     - **Cho phép**: truy cập bình thường.
     - **Bóp tốc độ (Throttle)**: đánh dấu kết nối (`CONNMARK` dùng bit 29 `0x20000000` an toàn, không đụng bit định tuyến của Android `netd`) và đưa vào nhánh `tc` HTB tốc độ thấp (mặc định 300 Kbps) — giúp video tự hạ xuống 144p–240p thay vì ngốn hết data 4G/5G.
     - **Chặn hẳn (Block)**: kết hợp chặn DNS wire-format (cả `INPUT` vào `dnsmasq` lẫn `FORWARD` ra `8.8.8.8`/`1.1.1.1`) + chặn TLS SNI TCP 443 (`tcp-reset`) + chặn QUIC UDP 443 + chặn DoT TCP 853 trên cả **IPv4 và IPv6**.
   - **Tự động tắt BPF/Hardware Tether Offload** khi phát Wi-Fi để đảm bảo gói tin không đi tắt bỏ qua `iptables`/`tc` trên Android 11–16 (và tự khôi phục khi tắt Hotspot hoặc gỡ module).
   - Hỗ trợ thêm **tên miền tùy chỉnh** và tùy chọn **chặn luôn app trên chính máy phát (theo UID)** khi đang chia sẻ Wi-Fi.

3. **Mở rộng chặn quảng cáo AdAway / Re-Malwack sang thiết bị Hotspot (`dnsmasq` :5354)**:
   - Tự động khởi chạy proxy `dnsmasq` đọc trực tiếp `/system/etc/hosts` (AdAway, Re-Malwack hoặc bất kỳ module chặn quảng cáo hosts nào) + tự động chèn `address=/domain/0.0.0.0` cho các app đang bị chặn.
   - Chuyển hướng DNS IPv4 (`NAT PREROUTING` cổng `53 -> 5354`, thiết bị VIP tự động bỏ qua), xóa rule DNAT DNS cạnh tranh của Android, xóa bảng `conntrack` DNS và **chặn rò rỉ DNS IPv6** (chỉ chặn cổng 53, vẫn giữ web IPv6 bình thường).
   - Hỗ trợ chọn nhanh DNS đầu nguồn (Cloudflare + Google, AdGuard DNS, Quad9, Google DNS) ngay trên WebUI.

4. **Tối ưu Pin Cực Hạn & Khống chế nhiệt độ pin `< 38°C` (không placebo, thiết kế cho pin chai ~78% / OPPO Find X6 Pro)**:
   - **Active Thermal Guard 3 cấp (`< 38°C`, chỉnh được 35–44°C, hysteresis 2°C)**:
     - **Cấp 0 (Mát)**: giữ tốc độ sạc & GPU gốc bình thường.
     - **Cấp 1 (từ `36.5°C`)**: tự hạ dòng sạc nhanh OPPO (`oplus_chg/battery/cool_down=4`), giới hạn `uclamp 50%`, cụm Big/Prime `65%`, GPU Adreno `70%`.
     - **Cấp 2 (từ `37.7°C`)**: tạm ngắt sạc (`mmi_charging_enable=0`) để cắt ngay nguồn nhiệt lớn nhất khi vừa sạc SuperVOOC vừa phát 5G Hotspot, hạ `uclamp 38%`, Big/Prime `55%`, GPU `55%`, và tạm hạ 60Hz (tự mở sạc lại & trả 120Hz ngay khi mát về `35.8°C`).
   - **Aggressive Doze**: vào Deep Doze sau 30 giây tắt màn hình thay vì 30–60 phút (giảm mạnh tụt pin chờ).
   - **Giới hạn trần CPU qua `uclamp` & hạ đỉnh xung Big/Prime** (mức Cân bằng 75% hoặc Cực hạn 55% — **không khóa `chmod 444`**, không xung đột thermal gốc ColorOS).
   - **Tắt quét nền Wi-Fi/BLE & `mobile_data_always_on=0`**, đưa app mạng xã hội nặng vào **Standby Restricted**, tùy chọn **GMS Doze**, tùy chọn **khóa 60Hz AMOLED**, và **Tiết kiệm cực hạn riêng khi đang phát Wi-Fi Hotspot**.
   - **Theo dõi Pin sống (%, °C, mA, mV, cấp bảo vệ nhiệt)** & tùy chọn **Ngắt sạc bảo vệ pin chai** (75%–90%, hỗ trợ OPPO `oplus_chg`). Khôi phục 100% thiết lập gốc khi tắt hoặc gỡ module.
   - **Ngủ sâu 0% CPU khi tắt Hotspot** (netlink `ip monitor` + tách phiên `setsid` ổn định + loại trừ Dual-WiFi `wlan1` ColorOS + Connbytes DPI chỉ quét 5 gói đầu).

5. **Giao diện WebUI 5 tab rõ ràng & Điều khiển nhanh**:
   - **Tổng quan** (giữ đầy đủ **Chế độ cấu hình nhanh** 1 chạm), **Tốc độ**, **Chặn App** (tách riêng toàn bộ chặn/bóp TikTok, YouTube, Reels, AdBlock hosts), **Thiết bị** (**thanh trượt kéo trực tiếp tốc độ Download/Upload cho từng máy kết nối**, VIP, Chặn), và **Pin cực hạn** (kèm điều khiển **Khống chế nhiệt `< 38°C`**).
   - Tự cập nhật trạng thái trực tiếp trên thẻ module (`module.prop`), hỗ trợ nút **Action** và lệnh `su -c hguard`.

## Cách cài đặt

1. Tải tệp `dist/HotspotGuard-KSU-v1.5.0.zip` về điện thoại.
2. Mở **KernelSU Manager** (hoặc KernelSU-Next / APatch) -> chọn tab **Modules** -> **Install** -> chọn tệp `.zip`.
3. Khởi động lại điện thoại (**Reboot**).
4. Mở lại **KernelSU Manager** -> **Modules** -> tìm **Hotspot Guard** -> nhấn **Open WebUI** (hoặc dùng `su -c hguard` trong Terminal).

## Tự đóng gói và kiểm thử từ mã nguồn

```sh
sh test.sh
```
Tệp module hoàn chỉnh sẽ được tạo tại `dist/HotspotGuard-KSU-v1.5.0.zip`.
