#!/usr/bin/env zsh

# Auto-start tmux if not already running
if [[ -z "$TMUX" ]] && [ -z "$SSH_CONNECTION" ]; then
    exec tmux new-session -A -s default
fi

### Init ###
export ZCOMPDUMP="$XDG_CACHE_HOME/zsh/.zcompdump"
autoload -U compinit && compinit
autoload -U colors && colors

bindkey -e

### Integrations ###
eval "$(fzf --zsh)"
eval "$(zoxide init zsh)"

### Core ###
source "$ZDOTDIR/core/completion.zsh"
source "$ZDOTDIR/core/options.zsh"
source "$ZDOTDIR/core/history.zsh"
source "$ZDOTDIR/core/alias.zsh"
source "$ZDOTDIR/core/prompt.zsh"
source "$ZDOTDIR/core/exports.zsh"

### Plugins ###
source "$XDG_DATA_HOME/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
source "$XDG_DATA_HOME/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"

# Claude Code Auth Token : Ujwal
export CLAUDE_CODE_OAUTH_TOKEN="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"

### ROS2 Jazzy ###
if [ -f /opt/ros/jazzy/setup.zsh ]; then
    source /opt/ros/jazzy/setup.zsh
fi
# source /opt/ros/jazzy/setup.zsh

### Freeze terminal settings ###
ttyctl -f
