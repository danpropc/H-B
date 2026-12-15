# HANDOFF — Hotspot Guard (KernelSU Module + WebUI)

- **Repository**: `https://github.com/danpropc/ksu-hotspot-guard`
- **Phiên bản hiện tại**: `v1.6.0` (`versionCode=160`)
- **Thiết bị mục tiêu chính**: **OPPO Find X6 Pro** (Snapdragon 8 Gen 2 / ColorOS / `oplus_chg` / pin dung lượng tối đa ~78%), root bằng **KernelSU / KernelSU-Next / APatch**
- **Trạng thái kiểm thử**: `sh test.sh` — **PASS 100%** (strict POSIX `dash -n` & `sh -n`, `node --check`, unit tests, dry-run networking + 4-stage Continuous Cool-Charge Thermal Guard + Screen-Off Ultra Sleep, CLI JSON schema, đóng gói & kiểm tra toàn vẹn `dist/HotspotGuard-KSU-v1.6.0.zip`, 0 ký tự CRLF).

---

## 1. Tóm tắt bài toán & Mục tiêu dự án

Xây dựng module KernelSU có giao diện **WebUI offline hoàn toàn** (không CDN ngoài) đáp ứng 4 nhóm yêu cầu cốt lõi:
1. **Giới hạn tốc độ mạng khi phát Wi-Fi Hotspot**:
   - Chế độ mặc định **Mỗi thiết bị độc lập (`per_device`)** hoặc **Chia chung tổng (`shared`)**.
   - **Thanh trượt chỉnh trực tiếp tốc độ Download / Upload riêng cho từng thiết bị kết nối** (theo MAC) ngay trên thẻ thiết bị trong tab **Thiết bị**, kèm nút **VIP không giới hạn** và **Chặn mạng**.
2. **Chặn / Bóp tốc độ ứng dụng tốn dữ liệu (tách riêng tab, giữ cấu hình nhanh 1 chạm)**:
   - Kiểm soát riêng TikTok, YouTube, Facebook Reels, Instagram, Netflix, Twitch, Shopee Live, Bilibili/Douyin + tên miền tùy chỉnh.
   - 4 lớp bảo vệ: DNS wire-format (`INPUT` + `FORWARD`), TLS SNI TCP 443 (`tcp-reset`), chặn QUIC UDP 443, chặn DoT TCP 853 trên cả IPv4 & IPv6; bóp băng thông qua `CONNMARK` bit 29 (`0x20000000`) -> nhánh `tc` HTB tốc độ thấp.
   - Mở rộng bộ lọc `/system/etc/hosts` (AdAway / Re-Malwack) sang thiết bị Hotspot qua `dnsmasq :5354` + `NAT REDIRECT` + `conntrack` flush + chặn rò rỉ DNS IPv6.
3. **Tối ưu Pin Cực Hạn 24/7 (kể cả khi KHÔNG phát Hotspot, không placebo, 100% có thể khôi phục)**:
   - App Freezer (`cached_apps_freezer=enabled`), Aggressive Doze (30s), Ngủ siêu sâu khi tắt màn hình (`uclamp 25/20/5` + `force-idle`), trần CPU `uclamp` + Big/Prime + GPU nền 80% (không `chmod 444`), tùy chọn Android Battery Saver 24/7, tắt quét nền Wi-Fi/BLE & `mobile_data_always_on=0`, Standby Restricted (giữ Zalo/Messenger), GMS Doze, khóa 60Hz AMOLED, Ngắt sạc bảo vệ pin chai theo %.
4. **Sạc Duy Trì Siêu Mát & Khống chế nhiệt độ pin `< 38°C` 24/7 (4 cấp)**:
   - Chạm 38°C **vẫn sạc liên tục** bằng cách giảm dòng 4 cấp qua `oplus_chg/battery/cool_down` (`2 -> 4 -> 6`), `bcc_current` (`2000 -> 1200 -> 600mA`), `constant_charge_current_max` & `usb/current_max` (`~500mA`), kết hợp hạ CPU/GPU + tạm 60Hz. Chỉ tạm ngắt sạc khẩn cấp nếu vượt `39.2°C` và tự mở sạc lại ở `37.8°C`.
   - Hoạt động 24/7 cho mọi tác vụ (chơi game, 5G, quay video, sạc nhanh) kể cả khi tắt Hotspot hay tắt lọc mạng.

---

## 2. Cấu trúc mã nguồn

```text
ksu-hotspot-guard/
├── build.sh                     # Đóng gói module/ -> dist/HotspotGuard-KSU-<ver>.zip
├── test.sh                      # Bộ kiểm thử tự động toàn diện (7 nhóm test)
├── README.md                    # Hướng dẫn sử dụng & cài đặt
├── HANDOFF.md                   # Tài liệu bàn giao kỹ thuật (file này)
├── .github/workflows/ci.yml     # GitHub Actions CI chạy sh test.sh & tự upload Release ZIP
└── module/
    ├── module.prop              # Metadata module (v1.6.0, versionCode=160)
    ├── customize.sh             # Installer KernelSU (giữ nguyên quyền/SELinux webroot)
    ├── service.sh               # Boot service (áp dụng pin + khởi chạy daemon bằng setsid)
    ├── action.sh                # Nút Action nhanh trong KernelSU Manager
    ├── uninstall.sh             # Gỡ sạch iptables/tc/dnsmasq + khôi phục 100% thiết lập pin
    ├── system/bin/hguard        # Lệnh nhanh Terminal (`su -c hguard [toggle|status|...]`)
    ├── bin/
    │   ├── default.conf         # Cấu hình mặc định (Hotspot + AdBlock + Battery 24/7 + Cool-Charge <38°C)
    │   ├── common.sh            # Zero-fork config parser, sanitizers, detect_hotspot_iface (loại trừ wlan1 STA)
    │   ├── engine.sh            # Core tc HTB/fq_codel + iptables/ip6tables Connbytes DPI + dnsmasq proxy (setsid)
    │   ├── battery.sh           # 24/7 Extreme Battery + 4-stage Continuous Cool-Charge (<38°C) + Screen-Off Sleep
    │   ├── daemon.sh            # 24/7 0-fork thermal/screen watcher (10s khi màn sáng/sạc; netlink 0% CPU khi tắt màn)
    │   └── cli.sh               # JSON API cho WebUI + ensure_daemon_running() (setsid)
    └── webroot/
        ├── index.html           # Giao diện 5 tab: Tổng quan | Tốc độ | Chặn App | Thiết bị | Pin cực hạn
        ├── style.css            # Giao diện Dark/Light thích ứng mobile, thanh Save không đè nav bar
        ├── ksu.js               # Bridge gọi `ksu.exec()` thật + mock đầy đủ cho preview trình duyệt
        └── app.js               # State management, slider trực tiếp từng máy, Thermal Guard 4 cấp
```

---

## 3. Lịch sử nâng cấp (v1.0.0 -> v1.6.0)

| Phiên bản | Thay đổi chính |
|---|---|
| **v1.0.0** | Bản đầu tiên: giới hạn tốc độ Hotspot + chặn/bóp TikTok, YouTube... + WebUI KernelSU. |
| **v1.1.0** | Thêm giới hạn tốc độ độc lập theo từng thiết bị (`per_device` HTB + `CLIENT_LIMITS` theo MAC). |
| **v1.2.0** | Tích hợp AdBlock `/system/etc/hosts` (`dnsmasq :5354` + `NAT REDIRECT` + `conntrack` flush + IPv6 DNS guard), `hguard`, `action.sh`, cập nhật động `module.prop`. |
| **v1.3.0** | Sửa lỗi nóng máy & tụt pin trên OPPO Find X6 Pro: loại trừ Dual-WiFi `wlan1` STA khỏi false-positive Hotspot, tối ưu DPI bằng `xt_connbytes` (chỉ quét 5 gói đầu), daemon netlink ngủ sâu 0% CPU, zero-fork config parser, cache capabilities & hosts count. |
| **v1.4.0** | Cải tiến WebUI 5 tab (thanh trượt tốc độ ngay trên từng thẻ thiết bị, tách riêng tab Chặn App, giữ chế độ cấu hình nhanh) + bổ sung **Extreme Battery Engine** (Aggressive Doze 30s, `uclamp`, tắt bg scan, Standby Restricted, GMS Doze, 60Hz, Hotspot Saver, Charge Limit %, live telemetry). |
| **v1.5.0** | Bổ sung **Active Thermal Guard 3 cấp (`< 38°C`)** (`oplus_chg` `cool_down` + `mmi_charging_enable` + GPU Adreno `kgsl-3d0` + CPU `uclamp` + tạm 60Hz) + sửa dứt điểm lỗi `Daemon: Đã dừng` & `AdBlock: Chờ Hotspot` bằng `setsid` tách session khỏi `ksu.exec()`. |
| **v1.6.0** | Nâng cấp **4-Stage Continuous Cool-Charge (<38°C)** (chạm 38°C vẫn sạc liên tục ở dòng siêu mát ~500-600mA / `cool_down=6`, chỉ ngắt khẩn cấp khi >39.2°C) + **Tiết kiệm pin & Khống chế nhiệt 24/7 kể cả khi KHÔNG phát Hotspot** (Screen-Off Ultra Sleep, App Freezer, GPU nền 80%, Always Battery Saver, 0-fork 10s watch khi màn sáng). |

---

## 4. Ràng buộc kỹ thuật bắt buộc (KHÔNG ĐƯỢC PHÁ VỠ)

1. **Strict POSIX `sh` (Android `mksh` / `dash`)**:
   - Không dùng bashism (`[[`, arrays, `local` không chuẩn nếu tránh được, `paste -sd`).
   - Mọi script phải vượt qua cả `dash -n` và `sh -n`.
   - `load_config` trong `common.sh` phải kết thúc bằng `return 0` tường minh (tránh fail dưới `set -e`).
2. **Tách tiến trình nền khỏi `ksu.exec()`**:
   - Bất kỳ daemon hoặc `dnsmasq` nào khởi chạy từ `cli.sh` / `engine.sh` / `service.sh` **bắt buộc** dùng `setsid ... </dev/null` (fallback `nohup`), nếu không KernelSU Manager sẽ kill toàn bộ process group khi `ksu.exec()` trả về.
3. **An toàn với Android `netd` & ColorOS `horae` thermal HAL**:
   - Chỉ sử dụng `CONNMARK` **bit 29 (`0x20000000/0x20000000`)** — tuyệt đối không ghi đè các bit `0..25` của Android `netd` Fwmark.
   - Tuyệt đối **không `chmod 444`** trên sysfs `cpufreq` (gây treo/xung đột thermal HAL gốc của OPPO ColorOS).
   - Không sửa quyền hay SELinux context của `webroot/` trong `customize.sh`.
4. **Hiệu năng & Pin**:
   - `HSG_DPI` và `HSG_MANGLE_DPI` luôn đứng sau `-m connbytes --connbytes 0:5 --connbytes-dir original --connbytes-mode packets` để không chạy `xt_string` trên toàn bộ luồng video.
   - `is_wifi_client_sta()` phải giữ nguyên kiểm tra `iw ... type managed` và `ip -4 route show table all dev <dev>` (`^default `) để không nhầm ColorOS Dual-WiFi (`wlan1`) thành Hotspot.
   - Trong `battery.sh`, chuyển hướng `>/dev/null 2>&1` nằm **bên trong** `run_cmd` / `write_sysfs`, không đặt ở caller để giữ nguyên log `DRY_RUN` cho `test.sh`.
5. **WebUI thuần offline**:
   - Không dùng CDN, font ngoài hay bundler nặng; toàn bộ chạy trực tiếp trong WebView của KernelSU Manager.

---

## 5. Lệnh phát triển, kiểm thử & phát hành

```sh
# Chạy toàn bộ 7 bộ test + tự động build ZIP mới
sh test.sh

# Chỉ đóng gói file ZIP vào dist/
sh build.sh
```

Khi nâng phiên bản mới (ví dụ `v1.6.0`), cần cập nhật đồng bộ:
- `module/module.prop` (`version`, `versionCode`)
- `module/customize.sh`, `module/system/bin/hguard`, `module/webroot/index.html`, `module/webroot/ksu.js`, `module/webroot/app.js`
- `test.sh` & `README.md`

---

## 6. Checklist xác minh thực tế trên OPPO Find X6 Pro (bước tiếp theo)

Sau khi flash `HotspotGuard-KSU-v1.5.0.zip` và Reboot trên máy thật, kiểm tra các điểm sau:
- [ ] Mở WebUI -> Tab **Tổng quan**: `Daemon` hiện xanh (`Netlink (0% CPU)` hoặc `Low-Power`), không còn `Đã dừng`.
- [ ] Bật Wi-Fi Hotspot (`wlan2`): `AdBlock` hiện xanh `AdBlock :5354 (X hosts)` (hoặc nếu ROM chặn `dnsmasq`, kiểm tra log tab **Thiết bị** xem dòng `dnsmasq_err` báo lỗi gì để tinh chỉnh cờ `dnsmasq`).
- [ ] Vừa cắm sạc nhanh vừa bật 5G + Hotspot: mở tab **Pin cực hạn**, xác nhận dòng `Hỗ trợ ngắt & hạ dòng sạc ✓` hiển thị đúng, và khi pin vượt `36.5°C` / `37.7°C` thì chuyển sang **Cấp 1** / **Cấp 2** và kéo nhiệt độ xuống dưới `38°C`.
- [ ] Kiểm tra log thực tế nếu node `oplus_chg` trên bản ColorOS cụ thể khác đường dẫn chuẩn:
  ```sh
  su -c 'ls -la /sys/class/oplus_chg/battery/ /sys/class/power_supply/battery/'
  su -c 'hguard logs'
  ```

### Hướng mở rộng tiềm năng (nếu muốn làm tiếp ở phiên bản sau)
- Bổ sung biểu đồ lịch sử nhiệt độ pin & tốc độ mạng nhẹ (SVG thuần offline) trong WebUI.
- Tự động hạ tốc độ Hotspot tạm thời (VD về `2 Mbps`) ở Thermal Guard Cấp 2 nếu người dùng bật tùy chọn giảm nhiệt modem 5G khi không cắm sạc.
- Hỗ trợ JSON `update.json` để KernelSU Manager tự báo cập nhật trực tiếp từ GitHub Releases.
