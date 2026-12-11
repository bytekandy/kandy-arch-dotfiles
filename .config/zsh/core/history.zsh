### History ###
HISTFILE="$XDG_STATE_HOME/zsh/history"

HISTSIZE=100000
SAVEHIST=100000

HISTDUP=erase

setopt appendhistory
setopt sharehistory

setopt hist_ignore_space
setopt hist_ignore_dups
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_find_no_dups

