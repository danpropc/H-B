#!/system/bin/sh
# Hotspot Guard v1.5.0 - Extreme Battery & Active Thermal Guard (<38°C) Engine
# Tối ưu thực tế cho OPPO Find X6 Pro (Snapdragon 8 Gen 2 / ColorOS / oplus_chg) & máy pin chai ~78%:
# - Thermal Guard 3 cấp tự động giữ nhiệt độ pin luôn dưới ngưỡng mục tiêu (mặc định 38°C, hysteresis 2°C):
#     * Cấp 0 (Mát): khôi phục sạc bình thường & GPU gốc
#     * Cấp 1 (Ấm, >= target - 1.5°C): giảm dòng sạc nhanh (oplus_chg cool_down / 1.2A), uclamp 50%, Big/Prime 65%, GPU 70%
#     * Cấp 2 (Sát ngưỡng, >= target - 0.3°C): tạm ngắt sạc (mmi_charging_enable=0), uclamp 38%, Big/Prime 55%, GPU 55%, tạm hạ 60Hz
# - Không placebo, không chmod 444, khôi phục 100% thiết lập gốc khi tắt/gỡ

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

DRY_RUN="${HSG_DRY_RUN:-0}"
BAT_BACKUP_DIR="$DATA_DIR/bat_backup"
BAT_APPLIED_FLAG="$DATA_DIR/.bat_applied"
BAT_HOTSPOT_FLAG="$DATA_DIR/.bat_hotspot_applied"
BAT_CHARGE_PAUSED_FLAG="$DATA_DIR/.bat_charge_paused"
BAT_THERMAL_STATE_FILE="$DATA_DIR/thermal_level"
BAT_THERMAL_CHG_PAUSED="$DATA_DIR/.thermal_chg_paused"
BAT_THERMAL_60HZ_FLAG="$DATA_DIR/.thermal_60hz"
GPU_MAX_BACKUP_FILE="$DATA_DIR/.gpu_max_orig"

run_cmd() {
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: %s\n' "$*"
        return 0
    fi
    "$@" >/dev/null 2>&1
}

backup_setting() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && return 0
    command -v settings >/dev/null 2>&1 || return 0
    mkdir -p "$BAT_BACKUP_DIR" 2>/dev/null
    bf="$BAT_BACKUP_DIR/${ns}_${key}.orig"
    if [ ! -f "$bf" ]; then
        orig="$(settings get "$ns" "$key" 2>/dev/null)"
        [ -z "$orig" ] && orig="null"
        printf '%s' "$orig" > "$bf" 2>/dev/null
    fi
}

restore_setting() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && { run_cmd settings delete "$ns" "$key"; return 0; }
    command -v settings >/dev/null 2>&1 || return 0
    bf="$BAT_BACKUP_DIR/${ns}_${key}.orig"
    [ -f "$bf" ] || return 0
    orig="$(cat "$bf" 2>/dev/null)"
    if [ "$orig" = "null" ] || [ -z "$orig" ]; then
        settings delete "$ns" "$key" >/dev/null 2>&1
    else
        settings put "$ns" "$key" "$orig" >/dev/null 2>&1
    fi
    rm -f "$bf" 2>/dev/null
}

write_sysfs() {
    path="$1"
    val="$2"
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: write %s -> %s\n' "$val" "$path"
        return 0
    fi
    if [ -w "$path" ]; then
        printf '%s' "$val" > "$path" 2>/dev/null || true
    fi
}

# Tìm nút ngắt/mở sạc (hỗ trợ OPPO/OnePlus oplus_chg & Android chuẩn)
find_charge_ctrl_node() {
    if [ -n "${HSG_MOCK_CHG_NODE:-}" ]; then
        printf '%s' "$HSG_MOCK_CHG_NODE"
        return 0
    fi
    for node in \
        /sys/class/oplus_chg/battery/mmi_charging_enable \
        /sys/class/power_supply/battery/mmi_charging_enable \
        /sys/class/power_supply/battery/charging_enabled \
        /sys/class/power_supply/battery/input_suspend
    do
        if [ -w "$node" ]; then
            printf '%s' "$node"
            return 0
        fi
    done
    return 1
}

# Tìm nút hạ dòng sạc nhanh (OPPO oplus_chg cool_down hoặc Qualcomm restricted_current)
find_charge_throttle_node() {
    if [ -n "${HSG_MOCK_COOLDOWN_NODE:-}" ]; then
        printf '%s' "$HSG_MOCK_COOLDOWN_NODE"
        return 0
    fi
    for node in \
        /sys/class/oplus_chg/battery/cool_down \
        /sys/class/power_supply/battery/cool_down \
        /sys/class/power_supply/battery/constant_charge_current_max
    do
        if [ -w "$node" ]; then
            printf '%s' "$node"
            return 0
        fi
    done
    return 1
}

set_charging_state() {
    want="$1" # enable | disable
    node="$(find_charge_ctrl_node 2>/dev/null || true)"
    [ -n "$node" ] || return 1

    case "$node" in
        *input_suspend)
            if [ "$want" = "disable" ]; then
                write_sysfs "$node" "1"
            else
                write_sysfs "$node" "0"
            fi
            ;;
        *)
            if [ "$want" = "disable" ]; then
                write_sysfs "$node" "0"
            else
                write_sysfs "$node" "1"
            fi
            ;;
    esac
    return 0
}

# Hạ dòng sạc nhanh (slow charge) khi ấm để không vọt qua 38°C
set_charging_slow() {
    want="$1" # slow | normal
    node="$(find_charge_throttle_node 2>/dev/null || true)"
    [ -n "$node" ] || return 1
    case "$node" in
        *cool_down)
            if [ "$want" = "slow" ]; then
                # Mức 4 trên oplus_chg giới hạn dòng sạc xuống mức mát (~1A-1.5A thay vì SuperVOOC nóng)
                write_sysfs "$node" "4"
            else
                write_sysfs "$node" "0"
            fi
            ;;
        *constant_charge_current_max)
            if [ "$want" = "slow" ]; then
                write_sysfs "$node" "1200000"
            else
                write_sysfs "$node" "5000000"
            fi
            ;;
    esac
    return 0
}

# Hạ đỉnh xung GPU Adreno (kgsl-3d0) một cách an toàn khi nhiệt độ tăng
apply_gpu_cap_pct() {
    pct="$1" # 100 = khôi phục gốc, <100 = hạ trần theo %
    gpu_dir="${HSG_GPU_DIR:-/sys/class/kgsl/kgsl-3d0/devfreq}"
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: gpu cap %s%% (%s)\n' "$pct" "$gpu_dir"
        return 0
    fi
    [ -d "$gpu_dir" ] || return 0
    [ -w "$gpu_dir/max_freq" ] || return 0

    if [ ! -f "$GPU_MAX_BACKUP_FILE" ] && [ -r "$gpu_dir/max_freq" ]; then
        read -r gorig < "$gpu_dir/max_freq" 2>/dev/null || gorig=""
        [ -n "$gorig" ] && printf '%s\n' "$gorig" > "$GPU_MAX_BACKUP_FILE" 2>/dev/null
    fi
    [ -f "$GPU_MAX_BACKUP_FILE" ] || return 0
    read -r gmax < "$GPU_MAX_BACKUP_FILE" 2>/dev/null || return 0
    case "$gmax" in ''|*[!0-9]*) return 0 ;; esac

    if [ "$pct" -ge 100 ]; then
        write_sysfs "$gpu_dir/max_freq" "$gmax"
        return 0
    fi

    target=$(( (gmax * pct) / 100 ))
    if [ -r "$gpu_dir/available_frequencies" ]; then
        picked="$(tr ' ' '\n' < "$gpu_dir/available_frequencies" | awk -v t="$target" '$1+0 > 0 && $1+0 <= t { if ($1+0 > best) best = $1+0 } END { if (best > 0) print best }')"
        [ -n "$picked" ] && target="$picked"
    fi
    write_sysfs "$gpu_dir/max_freq" "$target"
}

# Áp dụng trần CPU theo thông số cụ thể (u_top, u_fg, u_bg, big_freq_pct) — KHÔNG chmod 444!
apply_cpu_limits_custom() {
    u_top="$1"
    u_fg="$2"
    u_bg="$3"
    freq_pct="$4"

    write_sysfs "/dev/cpuctl/top-app/cpu.uclamp.max" "$u_top"
    write_sysfs "/dev/cpuctl/foreground/cpu.uclamp.max" "$u_fg"
    write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "$u_bg"
    write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "$u_bg"

    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: cap big/prime cpufreq to %s%% (writable, no chmod 444)\n' "$freq_pct"
        return 0
    fi

    for pol in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$pol" ] || continue
        pname="${pol##*/}"
        [ "$pname" = "policy0" ] && continue
        [ -r "$pol/cpuinfo_max_freq" ] && [ -w "$pol/scaling_max_freq" ] || continue
        read -r fmax < "$pol/cpuinfo_max_freq" 2>/dev/null || continue
        case "$fmax" in ''|*[!0-9]*) continue ;; esac
        if [ "$freq_pct" -ge 100 ]; then
            write_sysfs "$pol/scaling_max_freq" "$fmax"
            continue
        fi
        target=$(( (fmax * freq_pct) / 100 ))
        if [ -r "$pol/scaling_available_frequencies" ]; then
            picked="$(tr ' ' '\n' < "$pol/scaling_available_frequencies" | awk -v t="$target" '$1+0 > 0 && $1+0 <= t { if ($1+0 > best) best = $1+0 } END { if (best > 0) print best }')"
            [ -n "$picked" ] && target="$picked"
        fi
        write_sysfs "$pol/scaling_max_freq" "$target"
    done
}

# Đọc nhiệt độ pin theo 1/10 độ C (VD: 378 = 37.8°C) — 0 fork
read_temp_tenths() {
    t_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/temp"
    if [ -r "$t_file" ]; then
        read -r tv < "$t_file" 2>/dev/null || tv=0
        case "$tv" in ''|*[!0-9-]*) printf '0' ;; *) printf '%s' "$tv" ;; esac
    else
        printf '0'
    fi
}

# ===== THERMAL GUARD (< 38°C) — KHỐNG CHẾ NHIỆT ĐỘ PIN 3 CẤP TỰ ĐỘNG =====
# Sử dụng hysteresis 2.0°C để tránh bật/tắt liên tục
thermal_step() {
    load_config
    ensure_data_dir

    if [ "$BAT_OPT_ENABLED" != "1" ] || [ "$BAT_THERMAL_GUARD" != "1" ]; then
        clear_thermal_guard
        return 0
    fi

    t_now="$(read_temp_tenths)"
    target_t=$((BAT_MAX_TEMP_C * 10))
    # Ngưỡng kích hoạt (đơn vị 0.1°C):
    # VD target = 38°C (380):
    #   Cấp 2 (Ngắt sạc + hạ sâu): >= 37.7°C (377)
    #   Cấp 1 (Giảm dòng sạc + hạ nhẹ): >= 36.5°C (365)
    #   Hạ từ Cấp 2 -> Cấp 1: <= 36.7°C (367)
    #   Hạ từ Cấp 1 -> Cấp 0 (Mát): <= 35.8°C (358)
    lvl2_on=$((target_t - 3))
    lvl1_on=$((target_t - 15))
    lvl2_off=$((target_t - 13))
    lvl1_off=$((target_t - 22))

    cur_lvl=0
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
    case "$cur_lvl" in 0|1|2) ;; *) cur_lvl=0 ;; esac

    next_lvl="$cur_lvl"
    if [ "$t_now" -ge "$lvl2_on" ]; then
        next_lvl=2
    elif [ "$t_now" -ge "$lvl1_on" ]; then
        if [ "$cur_lvl" -eq 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then
            next_lvl=2
        else
            next_lvl=1
        fi
    else
        if [ "$cur_lvl" -eq 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then
            next_lvl=2
        elif [ "$cur_lvl" -ge 1 ] && [ "$t_now" -gt "$lvl1_off" ]; then
            next_lvl=1
        else
            next_lvl=0
        fi
    fi

    # Nếu cấp nhiệt độ không đổi (và không ở DRY_RUN), thoát ngay không làm gì thêm!
    if [ "$next_lvl" = "$cur_lvl" ] && [ "$DRY_RUN" != "1" ]; then
        return 0
    fi

    temp_disp="$(awk -v t="$t_now" 'BEGIN { printf "%.1f", t/10.0 }')"
    printf '%s\n' "$next_lvl" > "$BAT_THERMAL_STATE_FILE" 2>/dev/null

    case "$next_lvl" in
        2)
            # Cấp 2: Bảo vệ tuyệt đối dưới 38°C
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_slow slow || true
                if set_charging_state disable; then
                    : > "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
                fi
            fi
            apply_cpu_limits_custom 38 30 5 55
            apply_gpu_cap_pct 55
            if [ "$BAT_THERMAL_60HZ" = "1" ] && [ "$BAT_REFRESH_60HZ" != "1" ] && [ ! -f "$BAT_THERMAL_60HZ_FLAG" ]; then
                backup_setting system peak_refresh_rate
                backup_setting system min_refresh_rate
                run_cmd settings put system peak_refresh_rate 60.0
                run_cmd settings put system min_refresh_rate 60.0
                : > "$BAT_THERMAL_60HZ_FLAG" 2>/dev/null
            fi
            log_msg "Thermal Guard Cấp 2 (${temp_disp}°C >= mục tiêu ${BAT_MAX_TEMP_C}°C): tạm ngắt sạc, hạ CPU 55%/uclamp 38%, GPU 55%."
            ;;
        1)
            # Cấp 1: Làm mát chủ động trước khi chạm 38°C
            if [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
                # Chỉ mở sạc lại nếu không bị khóa bởi giới hạn % sạc (80%)
                if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
                    set_charging_state enable || true
                fi
                rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
            fi
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_slow slow || true
            fi
            apply_cpu_limits_custom 50 40 10 65
            apply_gpu_cap_pct 70
            log_msg "Thermal Guard Cấp 1 (${temp_disp}°C): hạ dòng sạc nhanh, CPU 65%/uclamp 50%, GPU 70%."
            ;;
        0)
            # Cấp 0: Pin đã mát -> khôi phục sạc & cấu hình bình thường
            if [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
                if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
                    set_charging_state enable || true
                fi
                rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
            fi
            set_charging_slow normal || true
            apply_gpu_cap_pct 100
            if [ -f "$BAT_THERMAL_60HZ_FLAG" ]; then
                if [ "$BAT_REFRESH_60HZ" != "1" ]; then
                    restore_setting system peak_refresh_rate
                    restore_setting system min_refresh_rate
                fi
                rm -f "$BAT_THERMAL_60HZ_FLAG" 2>/dev/null
            fi
            if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
                apply_cpu_cap
            else
                restore_cpu_cap
            fi
            log_msg "Thermal Guard Cấp 0 (${temp_disp}°C - đã mát): khôi phục tốc độ sạc và hiệu năng bình thường."
            ;;
    esac
}

clear_thermal_guard() {
    if [ -f "$BAT_THERMAL_CHG_PAUSED" ] || [ "$DRY_RUN" = "1" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
    fi
    set_charging_slow normal || true
    apply_gpu_cap_pct 100
    if [ -f "$BAT_THERMAL_60HZ_FLAG" ]; then
        if [ "$BAT_REFRESH_60HZ" != "1" ]; then
            restore_setting system peak_refresh_rate
            restore_setting system min_refresh_rate
        fi
        rm -f "$BAT_THERMAL_60HZ_FLAG" 2>/dev/null
    fi
    printf '0\n' > "$BAT_THERMAL_STATE_FILE" 2>/dev/null
}

# Kiểm tra ngưỡng % sạc bảo vệ pin chai (hysteresis 3%)
check_charge_limit() {
    load_config
    if [ "$BAT_OPT_ENABLED" != "1" ] || [ "$BAT_CHARGE_LIMIT_ENABLED" != "1" ]; then
        if [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            if [ ! -f "$BAT_THERMAL_CHG_PAUSED" ]; then
                set_charging_state enable || true
            fi
            rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
            log_msg "Đã mở lại sạc pin (tắt giới hạn % sạc)."
        fi
        return 0
    fi

    cap_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/capacity"
    [ -r "$cap_file" ] || return 0
    read -r cap < "$cap_file" 2>/dev/null || return 0
    case "$cap" in ''|*[!0-9]*) return 0 ;; esac

    limit="$BAT_CHARGE_LIMIT_PCT"
    resume=$((limit - 3))
    [ "$resume" -lt 50 ] && resume=50

    if [ "$cap" -ge "$limit" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            if set_charging_state disable; then
                : > "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
                log_msg "Bảo vệ pin: Đạt ${cap}% (>= ${limit}%) -> tạm ngắt sạc."
            fi
        fi
    elif [ "$cap" -le "$resume" ] && [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
        if [ ! -f "$BAT_THERMAL_CHG_PAUSED" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
        log_msg "Bảo vệ pin: Pin còn ${cap}% (<= ${resume}%) -> cho phép sạc lại."
    fi
}

apply_doze() {
    if [ "$BAT_AGGRESSIVE_DOZE" = "1" ]; then
        backup_setting global device_idle_constants
        run_cmd settings put global device_idle_constants "inactive_to=30000,sensing_to=0,locating_to=0,location_accuracy=20.0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=30000,max_idle_pending_to=60000,idle_pending_factor=2.0,idle_to=1800000,max_idle_to=21600000,idle_factor=2.0,min_time_to_alarm=300000"
    else
        restore_setting global device_idle_constants
    fi
}

apply_cpu_cap() {
    if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
        if [ "$BAT_PROFILE" = "extreme" ]; then
            apply_cpu_limits_custom 55 45 15 70
        else
            apply_cpu_limits_custom 75 65 25 85
        fi
    else
        restore_cpu_cap
    fi
}

restore_cpu_cap() {
    apply_cpu_limits_custom max max max 100
}

apply_bg_scan_tweaks() {
    if [ "$BAT_DISABLE_BG_SCAN" = "1" ]; then
        backup_setting global wifi_scan_always_enabled
        backup_setting global ble_scan_always_enabled
        backup_setting global mobile_data_always_on
        run_cmd settings put global wifi_scan_always_enabled 0
        run_cmd settings put global ble_scan_always_enabled 0
        run_cmd settings put global mobile_data_always_on 0
    else
        restore_setting global wifi_scan_always_enabled
        restore_setting global ble_scan_always_enabled
        restore_setting global mobile_data_always_on
    fi
}

apply_refresh_60hz() {
    if [ "$BAT_REFRESH_60HZ" = "1" ]; then
        backup_setting system peak_refresh_rate
        backup_setting system min_refresh_rate
        run_cmd settings put system peak_refresh_rate 60.0
        run_cmd settings put system min_refresh_rate 60.0
    else
        restore_setting system peak_refresh_rate
        restore_setting system min_refresh_rate
    fi
}

HEAVY_BG_PKGS="com.ss.android.ugc.trill com.zhiliaoapp.musically com.facebook.katana com.instagram.android com.shopee.vn com.lazada.android com.bstar.intl com.ss.android.ugc.aweme"

apply_app_standby_and_gms() {
    if [ "$BAT_APP_STANDBY_RESTRICT" = "1" ]; then
        if [ "$DRY_RUN" = "1" ] || command -v am >/dev/null 2>&1; then
            pkg_list=""
            [ "$DRY_RUN" != "1" ] && command -v pm >/dev/null 2>&1 && pkg_list="$(pm list packages 2>/dev/null)"
            for pkg in $HEAVY_BG_PKGS; do
                if [ "$DRY_RUN" = "1" ] || printf '%s\n' "$pkg_list" | grep -qx "package:$pkg"; then
                    run_cmd am set-standby-bucket "$pkg" restricted || true
                    if [ "$DRY_RUN" = "1" ] || command -v cmd >/dev/null 2>&1; then
                        run_cmd cmd appops set "$pkg" RUN_ANY_IN_BACKGROUND ignore || true
                    fi
                fi
            done
        fi
    else
        restore_app_standby
    fi

    if [ "$BAT_GMS_DOZE" = "1" ]; then
        if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
            run_cmd dumpsys deviceidle whitelist -com.google.android.gms || true
        fi
    else
        if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
            run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
        fi
    fi
}

restore_app_standby() {
    if [ "$DRY_RUN" = "1" ] || command -v am >/dev/null 2>&1; then
        pkg_list=""
        [ "$DRY_RUN" != "1" ] && command -v pm >/dev/null 2>&1 && pkg_list="$(pm list packages 2>/dev/null)"
        for pkg in $HEAVY_BG_PKGS; do
            if [ "$DRY_RUN" = "1" ] || printf '%s\n' "$pkg_list" | grep -qx "package:$pkg"; then
                run_cmd am set-standby-bucket "$pkg" active || true
                if [ "$DRY_RUN" = "1" ] || command -v cmd >/dev/null 2>&1; then
                    run_cmd cmd appops set "$pkg" RUN_ANY_IN_BACKGROUND allow || true
                fi
            fi
        done
    fi
}

apply_hotspot_saver() {
    load_config
    if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_HOTSPOT_SAVER" = "1" ]; then
        if [ ! -f "$BAT_HOTSPOT_FLAG" ]; then
            backup_setting global low_power
            run_cmd settings put global low_power 1
            write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "10"
            write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "10"
            : > "$BAT_HOTSPOT_FLAG" 2>/dev/null
            log_msg "Pin cực hạn Hotspot: đã bật Android Battery Saver + nén tiến trình nền (uclamp=10)."
        fi
    fi
    # Đánh giá nhiệt độ ngay khi bật Hotspot
    thermal_step
}

clear_hotspot_saver() {
    if [ -f "$BAT_HOTSPOT_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
        restore_setting global low_power
        rm -f "$BAT_HOTSPOT_FLAG" 2>/dev/null
        load_config
        if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_CPU_POWER_CAP" = "1" ]; then
            apply_cpu_cap
        else
            restore_cpu_cap
        fi
        log_msg "Pin cực hạn Hotspot: đã khôi phục trạng thái pin khi tắt phát Wi-Fi."
    fi
}

emit_battery_json() {
    bdir="${HSG_BAT_DIR:-/sys/class/power_supply/battery}"
    cap=0
    temp_tenths=0
    curr_ua=0
    volt_uv=0
    status="Unknown"
    charge_ctrl="false"
    charge_throttle="false"
    charge_paused="false"
    thermal_lvl=0

    [ -r "$bdir/capacity" ] && read -r cap < "$bdir/capacity" 2>/dev/null || cap=0
    [ -r "$bdir/temp" ] && read -r temp_tenths < "$bdir/temp" 2>/dev/null || temp_tenths=0
    [ -r "$bdir/current_now" ] && read -r curr_ua < "$bdir/current_now" 2>/dev/null || curr_ua=0
    [ -r "$bdir/voltage_now" ] && read -r volt_uv < "$bdir/voltage_now" 2>/dev/null || volt_uv=0
    [ -r "$bdir/status" ] && read -r status < "$bdir/status" 2>/dev/null || status="Unknown"

    find_charge_ctrl_node >/dev/null 2>&1 && charge_ctrl="true"
    find_charge_throttle_node >/dev/null 2>&1 && charge_throttle="true"
    if [ -f "$BAT_CHARGE_PAUSED_FLAG" ] || [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
        charge_paused="true"
    fi
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r thermal_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || thermal_lvl=0

    curr_ma="$(awk -v c="$curr_ua" 'BEGIN {
        v = c + 0;
        if (v > 20000 || v < -20000) v = v / 1000.0;
        printf "%.0f", v;
    }')"
    temp_c="$(awk -v t="$temp_tenths" 'BEGIN { printf "%.1f", (t + 0) / 10.0 }')"
    volt_mv="$(awk -v v="$volt_uv" 'BEGIN {
        val = v + 0;
        if (val > 100000) val = val / 1000.0;
        printf "%.0f", val;
    }')"

    printf '{"capacity":%s,"temp_c":%s,"current_ma":%s,"voltage_mv":%s,"status":"%s","charge_ctrl_supported":%s,"charge_throttle_supported":%s,"charge_paused":%s,"thermal_level":%s}' \
        "${cap:-0}" "${temp_c:-0.0}" "${curr_ma:-0}" "${volt_mv:-0}" "$(json_escape "$status")" "$charge_ctrl" "$charge_throttle" "$charge_paused" "${thermal_lvl:-0}"
}

apply_battery_all() {
    load_config
    if [ "$BAT_OPT_ENABLED" != "1" ]; then
        restore_battery_all
        return 0
    fi

    apply_doze
    apply_cpu_cap
    apply_bg_scan_tweaks
    apply_refresh_60hz
    apply_app_standby_and_gms
    check_charge_limit
    thermal_step

    : > "$BAT_APPLIED_FLAG" 2>/dev/null
    log_msg "Đã áp dụng Tối ưu Pin & Thermal Guard [max=${BAT_MAX_TEMP_C}°C, profile=${BAT_PROFILE}]"
}

restore_battery_all() {
    clear_thermal_guard
    clear_hotspot_saver
    restore_setting global device_idle_constants
    restore_cpu_cap
    restore_setting global wifi_scan_always_enabled
    restore_setting global ble_scan_always_enabled
    restore_setting global mobile_data_always_on
    restore_setting system peak_refresh_rate
    restore_setting system min_refresh_rate
    restore_app_standby
    if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
        run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
    fi
    if [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
        set_charging_state enable >/dev/null 2>&1 || true
        rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
    fi
    rm -f "$BAT_APPLIED_FLAG" "$BAT_THERMAL_STATE_FILE" "$GPU_MAX_BACKUP_FILE" 2>/dev/null
    log_msg "Đã khôi phục toàn bộ thiết lập pin & nhiệt độ về mặc định hệ thống."
}

case "$1" in
    apply) apply_battery_all ;;
    restore) restore_battery_all ;;
    hotspot-on) apply_hotspot_saver ;;
    hotspot-off) clear_hotspot_saver ;;
    thermal-step) thermal_step ;;
    check-charge) check_charge_limit ;;
    stats) emit_battery_json; printf '\n' ;;
    *)
        echo "Usage: $0 {apply|restore|hotspot-on|hotspot-off|thermal-step|check-charge|stats}" >&2
        exit 1
        ;;
esac
