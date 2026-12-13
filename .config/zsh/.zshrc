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

# private tokens (secrets.zsh stays out of the dotfiles repo)
[ -f "${ZDOTDIR:-$HOME/.config/zsh}/secrets.zsh" ] && source "${ZDOTDIR:-$HOME/.config/zsh}/secrets.zsh"

### ROS2 Jazzy ###
if [ -f /opt/ros/jazzy/setup.zsh ]; then
    source /opt/ros/jazzy/setup.zsh
fi
# source /opt/ros/jazzy/setup.zsh

### Freeze terminal settings ###
ttyctl -f

export NVM_DIR="$HOME/.config/nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion
