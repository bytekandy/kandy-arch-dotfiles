### XDG Base Directories ###

export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"

### XDG App Overrides ###

# Go
export PATH="$GOPATH/bin:$PATH"

# Rust / Cargo
export CARGO_HOME="$XDG_DATA_HOME/cargo"
export RUSTUP_HOME="$XDG_DATA_HOME/rustup"

# Node / NPM
export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
export NPM_CONFIG_TMP="$XDG_RUNTIME_DIR/npm"

# NVIDIA Compute Cache
export CUDA_CACHE_PATH="$XDG_CACHE_HOME/nv"
export __GL_SHADER_DISK_CACHE_PATH="$XDG_CACHE_HOME/nv"

# Wine
export WINEPREFIX="$XDG_DATA_HOME/wine"

# Java
export _JAVA_OPTIONS="-Djava.util.prefs.userRoot=$XDG_CONFIG_HOME/java"

### Editors ###

export EDITOR="nvim"
export VISUAL="nvim"

### zsh ###

export ZDOTDIR="$XDG_CONFIG_HOME/zsh"

### History ###

export HISTFILE="$XDG_STATE_HOME/zsh/history"

### Less ###

export LESSHISTFILE="-"

### fzf ###

export FZF_DEFAULT_OPTS="--height=40% --layout=reverse --border"

### Pager ###

export PAGER="less"

### Man Pages ###

export MANPAGER='nvim +Man!'

### Applications ###

export BROWSER="zen-browser"

### Wayland ###

export NIXOS_OZONE_WL="1"

### Path ###

export PATH="$HOME/.local/bin:$PATH"

### Wine ###
export WINEFSYNC=1
