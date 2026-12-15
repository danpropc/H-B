#!/system/bin/sh
# Hotspot Guard v1.6.0 - 24/7 Ultra Low-Power Hotspot, Screen-Off Sleep & 4-Stage Thermal Guard (<38°C) Daemon
# - Hoạt động 24/7 kể cả khi KHÔNG phát Hotspot hay tắt lọc mạng (miễn bật Tối ưu Pin)
# - Kiểm tra nhiệt độ pin & trạng thái màn hình bằng 1 lệnh read sysfs (0 fork!) -> chỉ gọi battery.sh khi đổi cấp
# - Khi màn hình SÁNG, đang sạc hoặc pin ấm: kiểm tra mỗi 10s (0-fork) để giữ pin <38°C mọi lúc (chơi game, 5G, sạc nhanh)
# - Khi màn hình TẮT + không sạc + pin mát + không phát Hotspot: ngủ sâu qua kernel netlink (0% CPU)

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

ensure_data_dir

if [ -f "$PID_FILE" ]; then
    read -r old_pid < "$PID_FILE" 2>/dev/null || old_pid=""
    if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && kill -0 "$old_pid" 2>/dev/null; then
        exit 0
    fi
fi
printf '%s\n' "$$" > "$PID_FILE"

CFG_STAMP="$DATA_DIR/.cfg_stamp"
THERMAL_STATE_FILE="$DATA_DIR/thermal_level"
MON_PID=""

# Tìm 1 lần đường dẫn backlight sysfs (0-fork cho tất cả lần kiểm tra sau)
BACKLIGHT_NODE=""
for bl in /sys/class/backlight/panel0-backlight/brightness /sys/class/backlight/*/brightness /sys/class/leds/lcd-backlight/brightness; do
    if [ -r "$bl" ]; then
        BACKLIGHT_NODE="$bl"
        break
    fi
done

stop_netlink_wait() {
    if [ -n "$MON_PID" ]; then
        kill "$MON_PID" 2>/dev/null
        MON_PID=""
    fi
}

cleanup() {
    stop_netlink_wait
    rm -f "$PID_FILE" "$CFG_STAMP" 2>/dev/null
    exit 0
}
trap cleanup INT TERM
trap 'stop_netlink_wait' USR1

load_config
check_capabilities
: > "$CFG_STAMP" 2>/dev/null

DAEMON_MODE="low_power_poll"
[ "$CAP_IP_MONITOR" = "1" ] && DAEMON_MODE="netlink_event"
printf '%s\n' "$DAEMON_MODE" > "$DATA_DIR/daemon_mode" 2>/dev/null

log_msg "Daemon Hotspot Guard v1.6.0 khởi động (PID $$, mode=$DAEMON_MODE, ThermalMax=${BAT_MAX_TEMP_C}°C, KeepChg=${BAT_THERMAL_KEEP_CHARGING})"

last_state="init"
last_iface=""
last_clients_fp=""
fail_streak=0
last_client_reload=0
last_screen_state="unknown"

reload_config_if_changed() {
    if [ ! -f "$CFG_STAMP" ] || [ "$CONFIG_FILE" -nt "$CFG_STAMP" ]; then
        load_config
        : > "$CFG_STAMP" 2>/dev/null
    fi
}

clients_fingerprint() {
    list_connected_client_pairs "$1" | sort | awk '{printf "%s=%s;", $1, $2}'
}

# 0-fork kiểm tra màn hình sáng (return 0 = sáng, return 1 = tắt)
is_screen_on() {
    if [ -n "$BACKLIGHT_NODE" ] && [ -r "$BACKLIGHT_NODE" ]; then
        read -r br < "$BACKLIGHT_NODE" 2>/dev/null || br=1
        case "$br" in
            ''|0) return 1 ;;
            *) return 0 ;;
        esac
    fi
    return 0
}

# 0-fork phát hiện chuyển trạng thái màn hình để kích hoạt Ngủ Siêu Sâu 24/7
check_screen_sleep_zero_fork() {
    [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_SCREEN_OFF_SLEEP" = "1" ] || return 0
    [ -n "$BACKLIGHT_NODE" ] || return 0

    if is_screen_on; then
        cur_scr="on"
    else
        cur_scr="off"
    fi

    if [ "$cur_scr" != "$last_screen_state" ]; then
        if [ "$cur_scr" = "off" ]; then
            sh "$MODDIR/bin/battery.sh" screen-off >/dev/null 2>&1 || true
        elif [ "$last_screen_state" = "off" ]; then
            sh "$MODDIR/bin/battery.sh" screen-on >/dev/null 2>&1 || true
        fi
        last_screen_state="$cur_scr"
    fi
}

# 0-fork kiểm tra nhiệt độ pin 4 cấp & giới hạn % sạc (chạy 24/7 kể cả khi tắt Hotspot)
check_thermal_and_charge_zero_fork() {
    [ "$BAT_OPT_ENABLED" = "1" ] || return 0

    bdir="/sys/class/power_supply/battery"
    bst=""
    [ -r "$bdir/status" ] && read -r bst < "$bdir/status" 2>/dev/null || bst=""

    # 1. Kiểm tra giới hạn % sạc nếu đang cắm sạc
    if [ "$BAT_CHARGE_LIMIT_ENABLED" = "1" ]; then
        case "$bst" in
            Charging|Full|"Not charging")
                sh "$MODDIR/bin/battery.sh" check-charge >/dev/null 2>&1 || true
                ;;
        esac
    fi

    # 2. Kiểm tra Thermal Guard 4 cấp (<38°C) bằng 0-fork read /sys/class/power_supply/battery/temp
    if [ "$BAT_THERMAL_GUARD" = "1" ] && [ -r "$bdir/temp" ]; then
        read -r t_now < "$bdir/temp" 2>/dev/null || t_now=0
        case "$t_now" in ''|*[!0-9-]*) t_now=0 ;; esac

        target_t=$((BAT_MAX_TEMP_C * 10))
        lvl1_on=$((target_t - 25))
        lvl1_off=$((target_t - 32))
        lvl2_on=$((target_t - 15))
        lvl2_off=$((target_t - 23))
        lvl3_on=$((target_t - 5))
        lvl3_off=$((target_t - 13))
        lvl4_on=$((target_t + 12))
        lvl4_off=$((target_t - 2))

        cur_lvl=0
        [ -r "$THERMAL_STATE_FILE" ] && read -r cur_lvl < "$THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
        case "$cur_lvl" in 0|1|2|3|4) ;; *) cur_lvl=0 ;; esac

        next_lvl="$cur_lvl"
        if [ "$t_now" -ge "$lvl4_on" ]; then
            next_lvl=4
        elif [ "$t_now" -ge "$lvl3_on" ]; then
            if [ "$cur_lvl" -eq 4 ] && [ "$t_now" -gt "$lvl4_off" ]; then next_lvl=4; else next_lvl=3; fi
        elif [ "$t_now" -ge "$lvl2_on" ]; then
            if [ "$cur_lvl" -ge 3 ] && [ "$t_now" -gt "$lvl3_off" ]; then next_lvl=3; else next_lvl=2; fi
        elif [ "$t_now" -ge "$lvl1_on" ]; then
            if [ "$cur_lvl" -ge 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then next_lvl=2; else next_lvl=1; fi
        else
            if [ "$cur_lvl" -eq 4 ] && [ "$t_now" -gt "$lvl4_off" ]; then next_lvl=4
            elif [ "$cur_lvl" -ge 3 ] && [ "$t_now" -gt "$lvl3_off" ]; then next_lvl=3
            elif [ "$cur_lvl" -ge 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then next_lvl=2
            elif [ "$cur_lvl" -ge 1 ] && [ "$t_now" -gt "$lvl1_off" ]; then next_lvl=1
            else next_lvl=0
            fi
        fi

        if [ "$next_lvl" != "$cur_lvl" ]; then
            sh "$MODDIR/bin/battery.sh" thermal-step >/dev/null 2>&1 || true
        fi
    fi
}

# Kiểm tra nhanh (0-fork): cần theo dõi nhiệt độ sát (10s) khi đang sạc, pin ấm/đang hạ nhiệt, hoặc màn hình đang SÁNG
needs_active_thermal_watch() {
    [ "$BAT_OPT_ENABLED" = "1" ] || return 1
    bdir="/sys/class/power_supply/battery"
    if [ "$BAT_THERMAL_GUARD" = "1" ] || [ "$BAT_CHARGE_LIMIT_ENABLED" = "1" ]; then
        if [ -r "$bdir/status" ]; then
            read -r bst < "$bdir/status" 2>/dev/null || bst=""
            case "$bst" in
                Charging|"Not charging") return 0 ;;
            esac
        fi
    fi
    if [ "$BAT_THERMAL_GUARD" = "1" ]; then
        cur_lvl=0
        [ -r "$THERMAL_STATE_FILE" ] && read -r cur_lvl < "$THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
        [ "$cur_lvl" -ge 1 ] 2>/dev/null && return 0
        if [ -r "$bdir/temp" ]; then
            read -r t_now < "$bdir/temp" 2>/dev/null || t_now=0
            warn_t=$((BAT_MAX_TEMP_C * 10 - 28))
            [ "$t_now" -ge "$warn_t" ] 2>/dev/null && return 0
        fi
        # Khi màn hình đang SÁNG (xem video, chơi game, dùng 5G không bật Hotspot): theo dõi 0-fork mỗi 10s
        if [ -n "$BACKLIGHT_NODE" ] && is_screen_on; then
            return 0
        fi
    fi
    return 1
}

wait_idle_event() {
    # Đang sạc, pin đang ấm, hoặc màn hình đang sáng: sleep 10s (0-fork check, 0.00% CPU) để giữ nhiệt độ < 38°C mọi lúc!
    if needs_active_thermal_watch; then
        sleep 10
        return 0
    fi

    # Khi màn hình TẮT + không sạc + pin mát + không bật Hotspot: ngủ sâu qua kernel netlink (0% CPU, Doze tối đa)
    if [ "$CAP_IP_MONITOR" = "1" ]; then
        fifo="$DATA_DIR/.mon.$$.fifo"
        rm -f "$fifo" 2>/dev/null
        if mkfifo "$fifo" 2>/dev/null; then
            ip -o monitor link >"$fifo" 2>/dev/null &
            MON_PID="$!"
            timer_pid=""
            if [ "$BAT_OPT_ENABLED" = "1" ] && { [ "$BAT_THERMAL_GUARD" = "1" ] || [ "$BAT_SCREEN_OFF_SLEEP" = "1" ]; }; then
                ( sleep 30; kill "$MON_PID" 2>/dev/null ) &
                timer_pid="$!"
            fi
            while IFS= read -r ev_line; do
                case "$ev_line" in
                    *" ap"*|*" swlan"*|*" softap"*|*" wlan1"*|*" wlan2"*|*" wlan3"*|*" rndis"*|*" ncm"*)
                        break
                        ;;
                esac
            done < "$fifo"
            [ -n "$timer_pid" ] && kill "$timer_pid" 2>/dev/null
            stop_netlink_wait
            rm -f "$fifo" 2>/dev/null
            sleep 1
            return 0
        fi
    fi
    sleep 20
}

while true; do
    reload_config_if_changed
    check_screen_sleep_zero_fork
    check_thermal_and_charge_zero_fork

    if [ "$ENABLED" != "1" ]; then
        if [ "$last_state" != "disabled" ]; then
            sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1
            update_module_prop_status inactive
            last_state="disabled"
            last_iface=""
            last_clients_fp=""
            fail_streak=0
        fi
        if needs_active_thermal_watch; then
            sleep 10
        else
            sleep 30
        fi
        continue
    fi

    cur_iface="$(detect_hotspot_iface 2>/dev/null || true)"

    if [ -n "$cur_iface" ]; then
        if [ "$last_state" != "active" ] || [ "$cur_iface" != "$last_iface" ]; then
            log_msg "Phát hiện Wi-Fi Hotspot hoạt động trên giao diện: $cur_iface"
            sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
            last_state="active"
            last_iface="$cur_iface"
            last_clients_fp="$(clients_fingerprint "$cur_iface")"
            fail_streak=0
            last_client_reload="$(date '+%s' 2>/dev/null || echo 0)"
        else
            need_reapply=0
            if ! sh "$MODDIR/bin/engine.sh" verify >/dev/null 2>&1; then
                fail_streak=$((fail_streak + 1))
                if [ "$fail_streak" -le 2 ]; then
                    log_msg "Phát hiện quy tắc bị hệ thống làm mới (lần $fail_streak) -> nạp lại trên $cur_iface"
                    need_reapply=1
                else
                    log_msg "Cảnh báo: verify lặp lại ($fail_streak lần) -> tạm giãn 60s để tránh hao pin"
                    sleep 60
                    fail_streak=0
                    continue
                fi
            else
                fail_streak=0
                if [ "$SPEED_LIMIT_SCOPE" = "per_device" ] || [ -n "$CLIENT_LIMITS" ] || [ -n "$WHITELIST_MACS" ] || [ -n "$BLOCKED_MACS" ]; then
                    cur_fp="$(clients_fingerprint "$cur_iface")"
                    if [ "$cur_fp" != "$last_clients_fp" ]; then
                        now_ts="$(date '+%s' 2>/dev/null || echo 0)"
                        if [ $((now_ts - last_client_reload)) -ge 15 ]; then
                            log_msg "Phát hiện thiết bị kết nối thay đổi -> cập nhật quy tắc từng thiết bị trên $cur_iface"
                            need_reapply=1
                            last_client_reload="$now_ts"
                        fi
                        last_clients_fp="$cur_fp"
                    fi
                fi
            fi

            if [ "$need_reapply" = "1" ]; then
                sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
            fi
        fi

        sleep "$POLL_INTERVAL"
    else
        if [ "$last_state" = "active" ]; then
            log_msg "Wi-Fi Hotspot đã tắt ($last_iface) -> dọn quy tắc và khôi phục hệ thống."
            sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1
            last_state="idle"
            last_iface=""
            last_clients_fp=""
            fail_streak=0
        elif [ "$last_state" != "idle" ]; then
            update_module_prop_status ready
            last_state="idle"
        fi

        wait_idle_event
    fi
done
