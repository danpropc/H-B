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

4. **Tối ưu Pin Cực Hạn 24/7 & Sạc Duy Trì Siêu Mát `< 38°C` (hoạt động cả khi KHÔNG phát Wi-Fi)**:
   - **4-Stage Continuous Cool-Charge Thermal Guard (`< 38°C`, chỉnh được 35–44°C — chạm 38°C VẪN SẠC LIÊN TỤC!)**:
     - **Cấp 0 (`<= 34.8°C`)**: Sạc bình thường; GPU 80% (chế độ Cực hạn) / 100% (Cân bằng).
     - **Cấp 1 (`>= 35.5°C`)**: Chặn nóng sớm — giảm dòng sạc SuperVOOC (`oplus_chg cool_down=2` / `~2A`), CPU `uclamp 52%` / Big-Prime `68%`, GPU `75%`.
     - **Cấp 2 (`>= 36.5°C`)**: Hạ nhiệt mạnh — sạc chậm mát (`cool_down=4` / `~1.2A`), CPU `uclamp 44%` / Big-Prime `58%`, GPU `60%`.
     - **Cấp 3 (`>= 37.5°C` — Sạc duy trì siêu mát)**: Hạ dòng xuống `cool_down=6` / `~500–600mA` (`~2.5W` thay vì `60–100W`), **VẪN GIỮ SẠC CHẠY LIÊN TỤC KHÔNG CẮT SẠC**, kết hợp CPU `uclamp 34%` / Big-Prime `48%`, GPU `48%`, tạm hạ 60Hz → giữ nhiệt ổn định `36.8°C–37.8°C` trong khi pin vẫn lên %.
     - **Cấp 4 (`>= 39.2°C` — Bảo vệ khẩn cấp)**: Chỉ tạm ngắt sạc nếu nhiệt vẫn vượt ngưỡng an toàn (chơi game nặng ngoài nắng...) và lập tức mở lại sạc duy trì Cấp 3 khi nguội về `37.8°C`.
   - **Tiết kiệm pin cực hạn 24/7 (dù tắt Hotspot hay tắt lọc mạng)**:
     - **App Freezer (`cached_apps_freezer=enabled`)**, **Aggressive Doze 30s**, **Ngủ siêu sâu khi tắt màn hình (`uclamp 25/20/5` + `force-idle`)**, **GPU nền 80%**, **tùy chọn Android Battery Saver 24/7**, tắt quét nền Wi-Fi/BLE & `mobile_data_always_on=0`, Standby Restricted (giữ nguyên Zalo/Messenger), GMS Doze, khóa 60Hz AMOLED, Ngắt sạc bảo vệ pin chai theo %.
   - **0% CPU khi tắt màn hình & không sạc** (netlink `ip monitor` + 0-fork read nhiệt độ mỗi 10s khi màn hình sáng/đang sạc). Khôi phục 100% thiết lập gốc khi tắt hoặc gỡ module.

5. **Giao diện WebUI 5 tab rõ ràng & Điều khiển nhanh**:
   - **Tổng quan** (giữ đầy đủ **Chế độ cấu hình nhanh** 1 chạm), **Tốc độ**, **Chặn App** (tách riêng toàn bộ chặn/bóp TikTok, YouTube, Reels, AdBlock hosts), **Thiết bị** (**thanh trượt kéo trực tiếp tốc độ Download/Upload cho từng máy kết nối**, VIP, Chặn), và **Pin cực hạn** (kèm điều khiển **Khống chế nhiệt 24/7 `< 38°C`**).
   - Tự cập nhật trạng thái trực tiếp trên thẻ module (`module.prop`), hỗ trợ nút **Action** và lệnh `su -c hguard`.

## Cách cài đặt

1. Tải tệp `dist/HotspotGuard-KSU-v1.6.0.zip` (hoặc tải từ [GitHub Releases](https://github.com/danpropc/ksu-hotspot-guard/releases)) về điện thoại.
2. Mở **KernelSU Manager** (hoặc KernelSU-Next / APatch) -> chọn tab **Modules** -> **Install** -> chọn tệp `.zip`.
3. Khởi động lại điện thoại (**Reboot**).
4. Mở lại **KernelSU Manager** -> **Modules** -> tìm **Hotspot Guard** -> nhấn **Open WebUI** (hoặc dùng `su -c hguard` trong Terminal).

## Tự đóng gói và kiểm thử từ mã nguồn

```sh
sh test.sh
```
Tệp module hoàn chỉnh sẽ được tạo tại `dist/HotspotGuard-KSU-v1.6.0.zip`.
