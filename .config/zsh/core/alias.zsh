alias nv='nvim'
alias cd='z'
alias bash='bash --rcfile "$XDG_CONFIG_HOME/bash/.bashrc"'
alias snv='sudoedit' # nvim with same config on sudo (EDITOR=nvim)
alias mkdir='mkdir -p' # better dir creation
alias c='clear'
alias l='eza -lh --icons=auto' # long list
alias ls='eza -1 --icons=auto' # short list
alias ll='eza -lha --icons=auto --sort=date --group-directories-last' # long list all
alias ld='eza -lhD --icons=auto' # long list dirs
alias lt='eza --icons=auto --tree --level=3' # tree view
alias pkc='paccache -rv'
alias prime-run="__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia __VK_LAYER_NV_optimus=NVIDIA_only LIBVA_DRIVER_NAME=nvidia NVD_BACKEND=direct"

# --- FZF Pacman & Paru Wrappers ---

# pki: Interactive & Multi-Package Installer (Pacman + Paru/AUR)
# Usage:
#   pki                        -> Interactive FZF search (Official repos)
#   pki -a                     -> Interactive FZF search (Official + AUR)
#   pki pkg1 pkg2 ...          -> Queue/search multiple packages, skip non-existent, install valid
#   pki -a pkg1 pkg2 ...       -> Same as above, including AUR
pki() {
    local use_aur=0
    if [[ "$1" == "-a" ]]; then
        use_aur=1
        shift
    fi

    local mgr="pacman"
    local prompt_str="Pacman > "
    local -a install_cmd=(sudo pacman -S)
    local all_pkgs

    if (( use_aur )); then
        if ! command -v paru &> /dev/null; then
            echo "[✗] paru is not installed or not in your PATH!"
            return 127
        fi
        mgr="paru"
        prompt_str="Paru (AUR) > "
        install_cmd=(paru -S)

        # XDG-compliant cache for the AUR package list (refreshes every 24 hours)
        local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
        local aur_cache="$cache_dir/aur_pkglist.txt"
        mkdir -p "$cache_dir"

        # Fetch and decompress cleanly if cache is missing, empty, or older than 1 day
        if [[ ! -s "$aur_cache" ]] || [[ -n $(find "$aur_cache" -mtime +1 2>/dev/null) ]]; then
            echo "[*] Syncing AUR package list..."
            curl -sL "https://aur.archlinux.org/packages.gz" | gzip -cd | grep -v '^#' > "$aur_cache"
        fi

        # Combine official repo packages + clean AUR text list (removing any control chars)
        all_pkgs=$( { pacman -Slq 2>/dev/null; cat "$aur_cache" 2>/dev/null; } | tr -d '\000-\011\013-\037' | sort -u )
    else
        all_pkgs=$(pacman -Slq 2>/dev/null)
    fi

    local -a final_pkgs=()
    local -a skipped_pkgs=()

    # Mode 1: No arguments -> Open full real-time interactive FZF browser
    if (( $# == 0 )); then
        local selected
        selected=$(printf "%s\n" "$all_pkgs" | fzf --multi \
            --preview "$mgr -Si {}" \
            --preview-window=right:60%:wrap \
            --prompt="$prompt_str")
        [[ -n "$selected" ]] && final_pkgs=(${(f)selected})
    else
        # Mode 2: Multiple arguments provided (pki pkg1 pkg2 ...)
        local arg selected
        for arg in "$@"; do
            # 1. Exact match check -> Queue immediately
            if printf "%s\n" "$all_pkgs" | grep -Fxq "$arg"; then
                final_pkgs+=("$arg")
                echo "[✓] Queued '$arg'"
            else
                # 2. Check if any fuzzy/substring matches exist
                local matches
                matches=$(printf "%s\n" "$all_pkgs" | fzf --filter="$arg")
                if [[ -z "$matches" ]]; then
                    skipped_pkgs+=("$arg")
                    echo "[✗] Skipped '$arg' (package does not exist)"
                else
                    # 3. Matches exist -> Open FZF pre-filled with this query so you can pick (Tab supported)
                    selected=$(printf "%s\n" "$all_pkgs" | fzf --multi --query="$arg" \
                        --bind 'change:first' \
                        --preview "$mgr -Si {}" \
                        --preview-window=right:60%:wrap \
                        --prompt="$prompt_str ($arg) > ")
                    if [[ -n "$selected" ]]; then
                        final_pkgs+=(${(f)selected})
                        echo "[✓] Selected: ${(f)selected}"
                    else
                        skipped_pkgs+=("$arg")
                        echo "[!] Skipped '$arg' (cancelled selection)"
                    fi
                fi
            fi
        done
    fi

    # Summary of skipped packages
    if (( ${#skipped_pkgs[@]} > 0 )); then
        echo "\n[!] Skipped packages: ${skipped_pkgs[*]}"
    fi

    # Install all valid collected packages in one go
    if (( ${#final_pkgs[@]} > 0 )); then
        typeset -U final_pkgs
        echo "\n[*] Installing: ${final_pkgs[*]}"
        "${install_cmd[@]}" "${final_pkgs[@]}"
    fi
}

# pkd: Search and Delete installed packages
pkd() {
    local pkgs
    # -Qq lists ALL installed packages (including AUR)
    pkgs=$(pacman -Qq | fzf --multi --query="$1" \
        --preview 'pacman -Qi {}' \
        --preview-window=right:60%:wrap \
        --prompt='Remove > ')

    if [[ -n "$pkgs" ]]; then
        echo "$pkgs" | xargs -ro sudo pacman -Rns
    fi
}

# pku: System Update
alias pku='paru' # Running paru with no arguments safely updates Repos + AUR
