#!/usr/bin/env bash
# Caffeine: keep awake, lid, idle suspend and screen off for the laptop, all in one place.
# hypridle.conf, binds.lua, monitors.lua and waybar call this, nothing else decides when the laptop sleeps.
#
#   caffeine.sh awake [toggle|on|off|status]   keep awake (Super+O): screen goes dark, the laptop does not suspend
#   caffeine.sh screen on|off                  screen and keyboard light together
#   caffeine.sh lid close|open|sync            lid switch: docked keeps running on the external screen, else lock and suspend
#   caffeine.sh idle start|cancel              what happens after the last idle timeout in hypridle.conf
#   caffeine.sh resume                         after a suspend: keep awake is cleared, screen back on
#   caffeine.sh waybar                         json for the waybar indicator
#   caffeine.sh status                         what it sees right now
#
# Keep awake only holds on AC. On battery it gets 10 minutes, then the laptop suspends anyway.
# An open ssh connection (in or out) also stops the idle suspend, and for 5 minutes after it ends.
# Decisions go to the journal: journalctl --user -t caffeine
#
# The CAFFEINE_* variables are there so the tests can point this at fake hardware, the defaults are the real thing.

set -u

STATE="${CAFFEINE_STATE_DIR:-${XDG_RUNTIME_DIR:-/tmp}/caffeine}"      # gone at logout and reboot, on purpose
SYSFS="${CAFFEINE_SYSFS:-/sys/class/power_supply}"
LID_STATE="${CAFFEINE_LID_STATE:-/proc/acpi/button/lid/*/state}"
INTERNAL_RE="${CAFFEINE_INTERNAL_RE:-^(eDP|LVDS|DSI)}"             # which outputs are the laptop panel
SSH_PORT="${CAFFEINE_SSH_PORT:-22}"
TICK="${CAFFEINE_TICK:-30}"                                        # seconds between checks while suspend is held off
SSH_GRACE="${CAFFEINE_SSH_GRACE:-300}"
BATTERY_GRACE="${CAFFEINE_BATTERY_GRACE:-600}"
SUSPEND="${CAFFEINE_SUSPEND_CMD:-systemctl suspend}"

mkdir -p "$STATE"

log()  { logger -t caffeine -- "$*"; }
die()  { echo "caffeine.sh: $*" >&2; exit 2; }
note() { notify-send -h string:x-dunst-stack-tag:caffeine -i "$1" -- "$2" "$3" 2>/dev/null; return 0; }
refresh_bar() { pkill -RTMIN+10 -x waybar 2>/dev/null; return 0; }

# ---- what the machine is doing ----

# Battery says Discharging means we are unplugged. No battery at all (a desktop) counts as plugged in.
on_battery() {
    local s
    for s in "$SYSFS"/BAT*/status; do
        [ "$(cat "$s" 2>/dev/null)" = Discharging ] && return 0
    done
    return 1
}

# Any established connection on the ssh port, ours to a server or somebody else's to us. -H drops the header line.
ssh_active() {
    [ -n "$(ss -Htn state established "( dport = :$SSH_PORT or sport = :$SSH_PORT )" 2>/dev/null)" ]
}

awake_on() { [ -e "$STATE/awake" ]; }

# shellcheck disable=SC2086  # the glob has to expand
lid_closed() { grep -qs closed $LID_STATE; }

idle_pid() {
    local pid
    pid=$(cat "$STATE/idle.pid" 2>/dev/null) || return 1
    # only if that pid is still one of ours, a pid number can be reused
    [[ "$(2>/dev/null tr '\0' ' ' < "/proc/$pid/cmdline")" == *"${0##*/} idle"* ]] || return 1
    echo "$pid"
}

# Enabled monitors that are not the laptop panel. "independent" leaves out the ones that only mirror it (a projector).
# Needs "monitors all": plain "hyprctl monitors" does not list mirrors, and an unknown monitor is a mirror of the panel
# (the catch-all rule in monitors.lua).
outputs() {
    hyprctl monitors all -j | jq --arg re "$INTERNAL_RE" --arg kind "$1" \
        '[.[] | select((.disabled | not) and (.name | test($re) | not) and ($kind == "all" or .mirrorOf == "none"))] | length'
}

# ---- screen and keyboard light ----

kbd_dev() {
    brightnessctl -l -c leds 2>/dev/null | sed -n "s/^Device '\([^']*kbd_backlight\)'.*/\1/p" | head -n1
}

# off remembers the level and turns the light off, on puts it back. Asking for off twice must not forget the level.
kbd() {
    local dev cur
    dev=$(kbd_dev)
    [ -n "$dev" ] || return 0
    case "$1" in
        off)
            cur=$(brightnessctl -d "$dev" get) || return 0
            [ "$cur" -gt 0 ] || return 0    # already dark: keep the level that was saved
            echo "$cur" > "$STATE/kbd"
            brightnessctl -q -d "$dev" set 0 ;;
        on)
            [ -e "$STATE/kbd" ] || return 0
            brightnessctl -q -d "$dev" set "$(cat "$STATE/kbd")"
            rm -f "$STATE/kbd" ;;
    esac
}

screen() {
    case "${1:-}" in
        off) hyprctl dispatch 'hl.dsp.dpms({ action = "off" })' >/dev/null; kbd off ;;
        on)  hyprctl dispatch 'hl.dsp.dpms({ action = "on" })' >/dev/null; kbd on ;;
        *)   die "screen needs on or off" ;;
    esac
}

# ---- lock and suspend ----

# Lock now and wait until hyprlock is really up, so the suspend can not outrun it. Fails if it never shows.
lock() {
    local i
    pidof hyprlock >/dev/null || loginctl lock-session
    for i in $(seq 30); do
        pidof hyprlock >/dev/null && return 0
        sleep 0.1
    done
    return 1
}

# Never suspend a laptop that is not locked, it would wake up open.
suspend_now() {
    local -a cmd
    if ! lock; then
        log "$1: hyprlock did not start, not suspending"
        note dialog-error "Not suspending" "The lock screen did not start"
        return 1
    fi
    log "$1: suspending"
    read -ra cmd <<<"$SUSPEND"
    "${cmd[@]}"
}

# ---- keep awake ----

awake() {
    case "${1:-toggle}" in
        toggle) if awake_on; then awake off; else awake on; fi ;;
        on)
            touch "$STATE/awake"
            refresh_bar
            note system-suspend "Keep awake" "On. Screen off, no suspend on AC"
            sleep 1     # the keys that started this have to be up, or they wake the screen right away
            screen off ;;
        off)
            rm -f "$STATE/awake"
            refresh_bar
            screen on
            note system-suspend "Keep awake" "Off" ;;
        status) awake_on && echo on || echo off ;;
        *) die "awake takes toggle, on, off or status" ;;
    esac
}

# ---- lid ----

# Docked: the lid closes, the external screen carries on and the panel is switched off, no suspend.
# Alone: lock, screen off, suspend, unless keep awake is on and we are plugged in.
# The panel only goes off when a real second screen is there, a mirror (projector) needs it as its source.
internal_off() {
    local name
    name=$(hyprctl monitors all -j | jq -r --arg re "$INTERNAL_RE" '[.[] | select((.disabled | not) and (.name | test($re)))][0].name // empty')
    [ -n "$name" ] || return 0      # already off
    echo "$name" > "$STATE/panel-off"
    hyprctl eval "hl.monitor({ output = \"$name\", disabled = true })" >/dev/null
}

# The layout comes back from monitors.lua, same as after any reload.
internal_on() {
    [ -e "$STATE/panel-off" ] || return 0
    rm -f "$STATE/panel-off"
    hyprctl reload >/dev/null
}

lid() {
    local n
    case "${1:-}" in
        close)
            n=$(outputs all) || n=0
            if [ "${n:-0}" -gt 0 ]; then
                [ "$(outputs independent)" -gt 0 ] && internal_off
                log "lid closed, docked: no suspend"
                return 0
            fi
            lock
            screen off
            if awake_on && ! on_battery; then
                log "lid closed, keep awake on AC: locked, staying up"
                return 0
            fi
            suspend_now "lid closed" ;;
        open)
            internal_on
            screen on ;;
        sync)   # a monitor came or went: apply what the lid says now (unplugging the dock with the lid closed)
            if lid_closed; then lid close; else internal_on; fi ;;
        *) die "lid takes close, open or sync" ;;
    esac
}

# ---- idle ----

idle_cancel() {
    local pid
    pid=$(idle_pid) && kill "$pid" 2>/dev/null
    rm -f "$STATE/idle.pid"
    return 0
}

# Started by hypridle after the last timeout, stopped again the moment there is activity (on-resume).
# Suspends unless something holds it off, and looks again every $TICK seconds while that lasts.
idle_start() {
    local now hold last="" ssh_seen=0 ssh_gone="" on_bat_since=""
    idle_cancel
    echo $$ > "$STATE/idle.pid"
    trap '[ "$(cat "$STATE/idle.pid" 2>/dev/null)" = "$$" ] && rm -f "$STATE/idle.pid"' EXIT

    while :; do
        now=$SECONDS
        hold=""

        if ssh_active; then
            ssh_seen=1; ssh_gone=""
            hold="ssh connection open"
        elif [ "$ssh_seen" = 1 ]; then
            : "${ssh_gone:=$now}"
            [ $((now - ssh_gone)) -lt "$SSH_GRACE" ] && hold="ssh ended less than ${SSH_GRACE}s ago"
        fi

        if awake_on && on_battery; then : "${on_bat_since:=$now}"; else on_bat_since=""; fi
        if [ -z "$hold" ] && awake_on; then
            if [ -z "$on_bat_since" ]; then
                hold="keep awake on AC"
            elif [ $((now - on_bat_since)) -lt "$BATTERY_GRACE" ]; then
                hold="keep awake on battery, ${BATTERY_GRACE}s grace"
            fi
        fi

        if [ -z "$hold" ]; then
            suspend_now idle
            exit $?
        fi
        [ "$hold" != "$last" ] && log "idle: not suspending, $hold"
        last=$hold
        sleep "$TICK"
    done
}

idle() {
    case "${1:-}" in
        start)  idle_start ;;
        cancel) idle_cancel ;;
        *) die "idle takes start or cancel" ;;
    esac
}

# ---- the rest ----

# Whatever kept the laptop awake is over, and so is its dark screen.
resume() {
    idle_cancel
    rm -f "$STATE/awake"
    refresh_bar
    screen on
}

# An empty text hides the module, so the indicator only exists while keep awake is on.
# U+F0176 (md-coffee): unlike the fa-mug_saucer glyph used before, its ink stays close to its own
# advance box in the plain Nerd Font (no Mono variant needed to keep it from looking off-center).
waybar_json() {
    if awake_on; then
        jq -cn --arg text $'\U000f0176' \
            --arg tooltip "Keep awake: no suspend on AC. Click to turn off" --arg class on \
            '{text: $text, tooltip: $tooltip, class: $class}'
    else
        printf '{"text":""}\n'
    fi
}

status() {
    local pid
    echo "keep awake : $(awake_on && echo on || echo off)"
    echo "power      : $(on_battery && echo battery || echo AC)"
    echo "ssh        : $(ssh_active && echo "connection open" || echo none)"
    echo "lid        : $(lid_closed && echo closed || echo open)"
    echo "panel off  : $([ -e "$STATE/panel-off" ] && cat "$STATE/panel-off" || echo no)"
    echo "idle watch : $(pid=$(idle_pid) && echo "running, pid $pid" || echo none)"
}

case "${1:-}" in
    awake)  awake "${2:-toggle}" ;;
    screen) screen "${2:-}" ;;
    lid)    lid "${2:-}" ;;
    idle)   idle "${2:-}" ;;
    resume) resume ;;
    waybar) waybar_json ;;
    status) status ;;
    *)      sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
