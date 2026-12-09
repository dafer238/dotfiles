#!/bin/sh
# CPU / RAM / GPU segment (and, with "battery", the battery segment) for the
# tmux status bar. No plugins: everything is read from /proc and /sys (plus
# nvidia-smi for NVIDIA cards, which expose no load in sysfs). Called once per
# status-interval by #(...) in .tmux.conf.
#
# Output (tmux styles inline):
#   <cpu icon> [pill bar] 12% <thermometer>48°  <ram icon> [pill bar] 50% 15.9GB  <gpu icon> [pill bar] 3% <thermometer>41°
# The GPU part only appears for a discrete GPU that is awake; integrated
# graphics are never shown, and a sleeping laptop dGPU is never woken up.

# --- "status.sh battery": battery segment for status-right.
# With several batteries (e.g. ThinkPads with BAT0 + BAT1) it shows the real
# total: sum of the energy left / sum of the energy when full, so a big battery
# counts more than a small one. "full" is energy_full, the worn battery's real
# capacity today (not energy_full_design), like KDE Plasma / UPower.
# It reads energy_* (µWh) or charge_* (µAh),
# falling back to capacity (%). Charging icon whenever the AC adapter is
# plugged in; no battery (desktop) prints nothing.
if [ "$1" = battery ]; then
    now_sum=0 full_sum=0 discharging=
    for b in /sys/class/power_supply/BAT*; do
        read -r st 2>/dev/null < "$b/status" || continue
        if read -r now 2>/dev/null < "$b/energy_now" && read -r full 2>/dev/null < "$b/energy_full"; then :
        elif read -r now 2>/dev/null < "$b/charge_now" && read -r full 2>/dev/null < "$b/charge_full"; then :
        elif read -r now 2>/dev/null < "$b/capacity"; then full=100
        else continue; fi
        now_sum=$((now_sum + now)) full_sum=$((full_sum + full))
        [ "$st" = Discharging ] && discharging=1
    done
    [ "$full_sum" -gt 0 ] || exit 0
    # Plugged in? Trust the AC adapter when there is one: with two batteries,
    # the one not in use reports "Not charging"/"Unknown" whatever the source.
    for p in /sys/class/power_supply/*; do
        read -r type 2>/dev/null < "$p/type" || continue
        [ "$type" = Mains ] || continue
        read -r online 2>/dev/null < "$p/online" && { [ "$online" = 1 ] && discharging= || discharging=1; }
        break
    done
    pct=$(((now_sum * 100 + full_sum / 2) / full_sum)); [ $pct -gt 100 ] && pct=100
    if [ -n "$discharging" ]; then set -- 󰂎 󰁺 󰁻 󰁼 󰁽 󰁾 󰁿 󰂀 󰂁 󰂂 󰁹
    else set -- 󰢟 󰢜 󰂆 󰂇 󰂈 󰢝 󰂉 󰢞 󰂊 󰂋 󰂅; fi
    shift $((pct / 10))
    echo " $1 $pct% "
    exit 0
fi

state="${XDG_RUNTIME_DIR:-/tmp}/tmux-status.${USER:-$(id -u)}" # previous /proc/stat totals (tmpfs, in RAM)
nv_cache="$state.nvidia"                                         # cached nvidia-smi reading
nv_every=5                                                       # seconds between nvidia-smi calls

# --- CPU temperature: hwmon driver for Intel (coretemp) or AMD (k10temp/zenpower).
# temp1 is the package (Intel) or Tctl (AMD) sensor.
cpu_temp=
for h in /sys/class/hwmon/hwmon*; do
    read -r name 2>/dev/null < "$h/name" || continue
    case $name in coretemp | k10temp | zenpower)
        read -r cpu_temp 2>/dev/null < "$h/temp1_input"; break ;;
    esac
done

# --- Discrete GPU: "util temp" (temp in °C), or empty.
gpu=
# NVIDIA (proprietary driver). Skip it while the card is runtime-suspended:
# querying it would wake it and drain a laptop battery.
for d in /proc/driver/nvidia/gpus/*; do
    [ -d "$d" ] || break
    read -r pm 2>/dev/null < "/sys/bus/pci/devices/${d##*/}/power/runtime_status"
    [ "$pm" = suspended ] && break
    command -v nvidia-smi > /dev/null || break
    read -r now _ < /proc/uptime; now=${now%.*}
    stamp=0; [ -r "$nv_cache" ] && read -r stamp nv_util nv_temp < "$nv_cache"
    if [ $((now - stamp)) -ge $nv_every ]; then
        IFS=', ' read -r nv_util nv_temp <<- END
		$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits -i 0 2> /dev/null)
		END
        echo "$now $nv_util $nv_temp" > "$nv_cache"
    fi
    # nvidia-smi gives °C, and newer drivers add decimals ("37.50"), so pass it as is.
    [ -n "$nv_util" ] && gpu="$nv_util $nv_temp"
    break
done
# AMD (amdgpu). APUs use the same driver, so treat a card as discrete only if
# it has at least 2 GiB of its own VRAM (an APU's carve-out is usually smaller).
if [ -z "$gpu" ]; then
    for c in /sys/class/drm/card[0-9]*/device; do
        read -r vendor 2>/dev/null < "$c/vendor" || continue
        [ "$vendor" = 0x1002 ] && [ -r "$c/gpu_busy_percent" ] || continue
        read -r pm 2>/dev/null < "$c/power/runtime_status"
        [ "$pm" = suspended ] && continue
        read -r vram 2>/dev/null < "$c/mem_info_vram_total" || continue
        [ "$vram" -ge 2147483648 ] || continue
        read -r util < "$c/gpu_busy_percent"
        t=; for h in "$c"/hwmon/hwmon*; do read -r t 2>/dev/null < "$h/temp1_input"; break; done
        gpu="$util ${t:+$((t / 1000))}" # hwmon reports millidegrees
        break
    done
fi

[ -r "$state" ] || : > "$state"

# --- One awk run does the maths and the formatting.
awk -v state="$state" -v cpu_temp="$cpu_temp" -v gpu="$gpu" '
function color(p) { return p < 50 ? "#a9b665" : p < 80 ? "#d8a657" : "#ea6962" }
function tcolor(t) { return t < 60 ? "#e2cca9" : t < 80 ? "#d8a657" : "#ea6962" }
# 6-cell rounded bar from the Nerd Font progress glyphs: empty left/mid/right
# (U+EE00-EE02) and full left/mid/right (U+EE03-EE05).
function bar(p,   n, k, i, s) {
    n = 6; k = int(p * n / 100 + 0.5); s = ""
    for (i = 0; i < n; i++)
        s = s (i == 0 ? (i < k ? "" : "") \
            : i == n - 1 ? (i < k ? "" : "") \
            : (i < k ? "" : ""))
    return "#[fg=" color(p) "]" s "#[fg=#e2cca9]"
}
# Icons: md-thermometer, md-cpu_64_bit, md-memory, md-expansion_card.
function temp(t) { return " #[fg=" tcolor(t) "]󰔏" sprintf("%2d", t + 0.5) "°#[fg=#e2cca9]" }
FILENAME == state      { prev_total = $1; prev_idle = $2; next }
FILENAME == "/proc/stat" && $1 == "cpu" {
    # user nice system idle iowait irq softirq steal: busy = total - (idle + iowait)
    for (i = 2; i <= 9; i++) total += $i
    idle = $5 + $6
    nextfile
}
FILENAME == "/proc/meminfo" {
    if ($1 == "MemTotal:") mem_total = $2
    if ($1 == "MemAvailable:") { mem_avail = $2; nextfile }
}
END {
    print total, idle > state
    dt = total - prev_total
    cpu = dt > 0 ? 100 * (dt - (idle - prev_idle)) / dt : 0
    used = mem_total - mem_avail
    ram = 100 * used / mem_total
    out = " 󰻠 " bar(cpu) sprintf(" %2d%%", cpu)
    if (cpu_temp != "") out = out temp(cpu_temp / 1000)
    out = out "  󰍛 " bar(ram) sprintf(" %2d%% %.1fGB", ram, used / 1048576)  # used, in GiB
    if (gpu != "") {
        split(gpu, g, " ")
        out = out "  󰢮 " bar(g[1]) sprintf(" %2d%%", g[1])
        if (g[2] != "") out = out temp(g[2])
    }
    print out " "
}' "$state" /proc/stat /proc/meminfo
