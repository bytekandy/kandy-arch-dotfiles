#!/usr/bin/env zsh

autoload -U colors && colors
autoload -Uz vcs_info add-zsh-hook
setopt PROMPT_SUBST

export VIRTUAL_ENV_DISABLE_PROMPT=1

zstyle ':vcs_info:*' enable git
zstyle ':vcs_info:*' check-for-changes true
zstyle ':vcs_info:*' stagedstr '●'
zstyle ':vcs_info:*' unstagedstr '✚'
zstyle ':vcs_info:git:*' formats '%b%c%u'
zstyle ':vcs_info:git:*' actionformats '%b|%a%c%u'

typeset -g _ZSH_RETC="green" _ZSH_GIT_STATUS="" _ZSH_JOBS="" _ZSH_VI_MODE="I" _ZSH_VI_ENABLED=0
typeset -g _ZSH_EXIT_CODE=0
typeset -gF _ZSH_CMD_START=0 _ZSH_CMD_DURATION=0

typeset -g ZSH_DISK_THRESHOLD=90
typeset -g ZSH_DURATION_THRESHOLD=1
typeset -g ZSH_ENABLE_K8S=1
typeset -g ZSH_ENABLE_AWS=1
typeset -g ZSH_ENABLE_GCP=1
typeset -g ZSH_ENABLE_DOCKER=1
typeset -g ZSH_ENABLE_NODE=1
typeset -g ZSH_ENABLE_PYTHON=1
typeset -g ZSH_ENABLE_DISK=1
typeset -g ZSH_ENABLE_BATTERY=1
typeset -g ZSH_ENABLE_LOAD=1

typeset -g _ZSH_CACHE_K8S="" _ZSH_CACHE_K8S_TIME=0
typeset -g _ZSH_CACHE_DOCKER="" _ZSH_CACHE_DOCKER_TIME=0
typeset -g ZSH_CACHE_TIMEOUT=30

bindkey -lL main 2>/dev/null | grep -q vi && _ZSH_VI_ENABLED=1

_zsh_wrap() { print -n "%F{$1}─%B%F{green}[%b${2:+$2:}%F{$1}$3%B%F{green}]%b%f"; }

_zsh_preexec() { _ZSH_CMD_START=$EPOCHREALTIME; }

_zsh_precmd() {
    _ZSH_EXIT_CODE=$?

    (( _ZSH_CMD_START > 0 )) && _ZSH_CMD_DURATION=$(( EPOCHREALTIME - _ZSH_CMD_START )) || _ZSH_CMD_DURATION=0
    _ZSH_CMD_START=0

    [[ $_ZSH_EXIT_CODE -eq 0 ]] && _ZSH_RETC="green" || _ZSH_RETC="red"

    vcs_info
    _ZSH_GIT_STATUS=""
    if [[ -n "${vcs_info_msg_0_}" ]]; then
        _ZSH_GIT_STATUS="${vcs_info_msg_0_}"
        local a=$(git rev-list --count @{upstream}..HEAD 2>/dev/null)
        local b=$(git rev-list --count HEAD..@{upstream} 2>/dev/null)
        local u=$(git ls-files --others --exclude-standard 2>/dev/null | wc -l)
        local s=$(git stash list 2>/dev/null | wc -l)
        (( a > 0 )) && _ZSH_GIT_STATUS+="↑$a"
        (( b > 0 )) && _ZSH_GIT_STATUS+="↓$b"
        (( u > 0 )) && _ZSH_GIT_STATUS+="…$u"
        (( s > 0 )) && _ZSH_GIT_STATUS+="⚑$s"
    fi

    _ZSH_JOBS=""
    local j=$(jobs -l 2>/dev/null)
    [[ -n "$j" ]] && while IFS= read -r l; do
        _ZSH_JOBS+="%F{$_ZSH_RETC}│ %F{yellow}${l}%f"$'\n'
    done <<< "$j"
}

add-zsh-hook precmd _zsh_precmd
add-zsh-hook preexec _zsh_preexec

_zsh_keymap_select() {
    case $KEYMAP in
        vicmd) _ZSH_VI_MODE="N" ;;
        viins|main) _ZSH_VI_MODE="I" ;;
        visual) _ZSH_VI_MODE="V" ;;
    esac
    zle reset-prompt
}

_zsh_line_init() { _ZSH_VI_MODE="I"; }

zle -N zle-keymap-select _zsh_keymap_select
zle -N zle-line-init _zsh_line_init

_zsh_format_duration() {
    local d=${1%.*}
    local ms=$(printf "%.0f" $(( ($1 - d) * 1000 )))
    if (( d >= 86400 )); then
        printf '%dd%dh%dm' $((d/86400)) $((d%86400/3600)) $((d%3600/60))
    elif (( d >= 3600 )); then
        printf '%dh%dm%ds' $((d/3600)) $((d%3600/60)) $((d%60))
    elif (( d >= 60 )); then
        printf '%dm%ds' $((d/60)) $((d%60))
    elif (( d >= 10 )); then
        printf '%ds' $d
    elif (( d >= 1 )); then
        printf '%.1fs' $1
    else
        printf '%dms' $ms
    fi
}

_zsh_k8s_context() {
    (( ! ZSH_ENABLE_K8S )) && return
    command -v kubectl &>/dev/null || return

    local now=$EPOCHSECONDS
    if (( now - _ZSH_CACHE_K8S_TIME < ZSH_CACHE_TIMEOUT )) && [[ -n "$_ZSH_CACHE_K8S" ]]; then
        print -n "$_ZSH_CACHE_K8S"
        return
    fi

    local ctx ns
    ctx=$(kubectl config current-context 2>/dev/null) || return
    ns=$(kubectl config view --minify -o 'jsonpath={..namespace}' 2>/dev/null)
    [[ -n "$ns" && "$ns" != "default" ]] && ctx+="/$ns"

    _ZSH_CACHE_K8S="$ctx"
    _ZSH_CACHE_K8S_TIME=$now
    print -n "$ctx"
}

_zsh_aws_profile() {
    (( ! ZSH_ENABLE_AWS )) && return
    local p=${AWS_PROFILE:-${AWS_DEFAULT_PROFILE:-}}
    [[ -n "$AWS_VAULT" ]] && p="$AWS_VAULT"
    [[ -n "$AWS_SSO_PROFILE" ]] && p="$AWS_SSO_PROFILE"
    [[ -n "$p" ]] && print -n "$p"
}

_zsh_gcp_project() {
    (( ! ZSH_ENABLE_GCP )) && return
    local p=${CLOUDSDK_CORE_PROJECT:-${GOOGLE_CLOUD_PROJECT:-}}
    if [[ -z "$p" ]]; then
        local cfg=${CLOUDSDK_ACTIVE_CONFIG_NAME:-default}
        local cfg_file="${CLOUDSDK_CONFIG_DIR:-$HOME/.config/gcloud}/configurations/config_$cfg"
        [[ -f "$cfg_file" ]] && p=$(awk -F= '/^project/{gsub(/ /,"",$2); print $2}' "$cfg_file" 2>/dev/null)
    fi
    [[ -n "$p" ]] && print -n "$p"
}

_zsh_docker_context() {
    (( ! ZSH_ENABLE_DOCKER )) && return
    command -v docker &>/dev/null || return

    local now=$EPOCHSECONDS
    if (( now - _ZSH_CACHE_DOCKER_TIME < ZSH_CACHE_TIMEOUT )) && [[ -n "$_ZSH_CACHE_DOCKER" ]]; then
        [[ "$_ZSH_CACHE_DOCKER" != "default" ]] && print -n "$_ZSH_CACHE_DOCKER"
        return
    fi

    local ctx=${DOCKER_CONTEXT:-$(docker context show 2>/dev/null)}
    _ZSH_CACHE_DOCKER="${ctx:-default}"
    _ZSH_CACHE_DOCKER_TIME=$now
    [[ -n "$ctx" && "$ctx" != "default" ]] && print -n "$ctx"
}

_zsh_node_version() {
    (( ! ZSH_ENABLE_NODE )) && return
    [[ -f package.json || -f .nvmrc || -f .node-version || -d node_modules ]] || return
    command -v node &>/dev/null || return
    local v=$(node -v 2>/dev/null)
    [[ -n "$v" ]] && print -n "${v#v}"
}

_zsh_python_version() {
    (( ! ZSH_ENABLE_PYTHON )) && return
    [[ -f requirements.txt || -f setup.py || -f pyproject.toml || -f Pipfile || -f .python-version || -f poetry.lock ]] || return

    local py v
    if [[ -n "$VIRTUAL_ENV" ]]; then
        py="$VIRTUAL_ENV/bin/python"
    elif [[ -n "$CONDA_DEFAULT_ENV" ]]; then
        py="python"
    else
        py=$(command -v python3 || command -v python) || return
    fi
    v=$($py --version 2>/dev/null | awk '{print $2}')
    [[ -n "$v" ]] && print -n "$v"
}

_zsh_disk_warning() {
    (( ! ZSH_ENABLE_DISK )) && return
    local usage=$(df -P . 2>/dev/null | awk 'NR==2 {gsub(/%/,""); print $5}')
    (( usage >= ZSH_DISK_THRESHOLD )) && print -n "${usage}%%"
}

_zsh_battery() {
    (( ! ZSH_ENABLE_BATTERY )) && return
    local cap batt_status

    if [[ -f /sys/class/power_supply/BAT0/capacity ]]; then
        batt_status=$(cat /sys/class/power_supply/BAT0/status 2>/dev/null)
        cap=$(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null)
    elif [[ -f /sys/class/power_supply/BAT1/capacity ]]; then
        batt_status=$(cat /sys/class/power_supply/BAT1/status 2>/dev/null)
        cap=$(cat /sys/class/power_supply/BAT1/capacity 2>/dev/null)
    elif command -v acpi &>/dev/null; then
        acpi -a 2>/dev/null | grep -q off || return
        cap=$(acpi -b 2>/dev/null | grep -oP '\d+(?=%)' | head -1)
        batt_status="Discharging"
    elif command -v pmset &>/dev/null; then
        local info=$(pmset -g batt 2>/dev/null)
        echo "$info" | grep -q "Battery Power" || return
        cap=$(echo "$info" | grep -oP '\d+(?=%)' | head -1)
        batt_status="Discharging"
    else
        return
    fi

    [[ "$batt_status" == "Discharging" && -n "$cap" ]] && print -n "$cap"
}

_zsh_load() {
    (( ! ZSH_ENABLE_LOAD )) && return
    local load=$(awk '{print $1}' /proc/loadavg 2>/dev/null || uptime | awk -F'load average:' '{print $2}' | cut -d, -f1 | tr -d ' ')
    [[ -n "$load" ]] && print -n "$load"
}

_zsh_terraform_workspace() {
    [[ -d .terraform ]] || return
    command -v terraform &>/dev/null || return
    local ws=$(terraform workspace show 2>/dev/null)
    [[ -n "$ws" && "$ws" != "default" ]] && print -n "$ws"
}

_zsh_container() {
    if [[ -f /run/.containerenv ]]; then
        local name=$(awk -F'=' '/^name=/{print $2}' /run/.containerenv 2>/dev/null | tr -d '\"')
        if [[ -n "$name" ]]; then
            print -n "$name"
        else
            print -n "${HOSTNAME:-podman}"
        fi
    elif [[ -f /.dockerenv ]]; then
        print -n "${HOSTNAME:-docker}"
    fi
}

_zsh_build_prompt() {
    local r=$_ZSH_RETC
    local p="%F{$r}┬─%B%F{green}[%b"

    if (( UID == 0 )); then
        p+="%B%F{red}%n%b"
    else
        p+="%B%F{yellow}%n%b"
    fi
    p+="%F{white}@%f"

    if [[ -n "$SSH_CLIENT" || -n "$SSH_TTY" || -n "$SSH_CONNECTION" ]]; then
        p+="%B%F{cyan}%m%b"
    else
        p+="%B%F{blue}%m%b"
    fi
    p+="%F{white}:%b%F{white}%~%f%B%F{green}]%b%f"

    p+="$(_zsh_wrap $r '' "%F{cyan}%D{%H:%M:%S}")"

    (( _ZSH_EXIT_CODE != 0 )) && p+="$(_zsh_wrap $r '✗' "%F{red}$_ZSH_EXIT_CODE")"

    (( _ZSH_CMD_DURATION >= ZSH_DURATION_THRESHOLD )) && {
        local dur=$(_zsh_format_duration $_ZSH_CMD_DURATION)
        p+="$(_zsh_wrap $r '⏱' "%F{yellow}$dur")"
    }

    (( _ZSH_VI_ENABLED )) && {
        local c
        case $_ZSH_VI_MODE in
            N) c="red" ;;
            I) c="green" ;;
            V) c="magenta" ;;
            *) c="green" ;;
        esac
        p+="$(_zsh_wrap $r '' "%B%F{$c}$_ZSH_VI_MODE%b")"
    }

    [[ -n "$VIRTUAL_ENV" ]] && p+="$(_zsh_wrap $r '🐍' "%F{yellow}${VIRTUAL_ENV:t}")"

    [[ -n "$CONDA_DEFAULT_ENV" ]] && p+="$(_zsh_wrap $r '🅒' "%F{green}$CONDA_DEFAULT_ENV")"

    local pyv=$(_zsh_python_version)
    [[ -n "$pyv" ]] && p+="$(_zsh_wrap $r 'Py' "%F{blue}$pyv")"

    local nv=$(_zsh_node_version)
    [[ -n "$nv" ]] && p+="$(_zsh_wrap $r '⬢' "%F{green}$nv")"

    [[ -n "$_ZSH_GIT_STATUS" ]] && p+="$(_zsh_wrap $r '' "%F{magenta}$_ZSH_GIT_STATUS")"

    local box=$(_zsh_container)
    [[ -n "$box" ]] && p+="$(_zsh_wrap $r '📦' "%F{yellow}$box")"

    local k8s=$(_zsh_k8s_context)
    [[ -n "$k8s" ]] && p+="$(_zsh_wrap $r '⎈' "%F{blue}$k8s")"

    local aws=$(_zsh_aws_profile)
    [[ -n "$aws" ]] && p+="$(_zsh_wrap $r '☁' "%F{yellow}$aws")"

    local gcp=$(_zsh_gcp_project)
    [[ -n "$gcp" ]] && p+="$(_zsh_wrap $r 'GCP' "%F{blue}$gcp")"

    local docker=$(_zsh_docker_context)
    [[ -n "$docker" ]] && p+="$(_zsh_wrap $r '🐳' "%F{cyan}$docker")"

    local tf=$(_zsh_terraform_workspace)
    [[ -n "$tf" ]] && p+="$(_zsh_wrap $r 'TF' "%F{magenta}$tf")"

    local load=$(_zsh_load)
    [[ -n "$load" ]] && p+="$(_zsh_wrap $r '↻' "%F{white}$load")"

    local batt=$(_zsh_battery)
    if [[ -n "$batt" ]]; then
        local bc icon
        if (( batt <= 10 )); then
            bc="red"; icon="󰂎"
        elif (( batt <= 25 )); then
            bc="red"; icon="󰁺"
        elif (( batt <= 50 )); then
            bc="yellow"; icon="󰁾"
        elif (( batt <= 75 )); then
            bc="green"; icon="󰂁"
        else
            bc="green"; icon="󰁹"
        fi
        p+="$(_zsh_wrap $r "${icon}" "%F{$bc}${batt}%%")"
    fi

    local disk=$(_zsh_disk_warning)
    [[ -n "$disk" ]] && p+="$(_zsh_wrap $r '💾' "%F{red}$disk")"

    print -n "${p}\n${_ZSH_JOBS}%F{$r}╰─>"
    (( UID == 0 )) && print -n "%B%F{red}# %b%f" || print -n "%B%F{red}\$ %b%f"
}

PROMPT='$(_zsh_build_prompt)'
