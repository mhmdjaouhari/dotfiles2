#!/usr/bin/env bash
# Fresh-machine bootstrap for a default CachyOS + Hyprland (Noctalia) install.
# Safe to re-run: every step skips what is already done.
#
#   ./setup.sh               packages + zsh + LazyVim + HyprMod, then install.sh
#   ./setup.sh --no-install  everything except copying the dotfiles
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }

[ "$(id -u)" -ne 0 ] || { echo "Run as your user, not root (sudo is used where needed)."; exit 1; }
command -v pacman >/dev/null || { echo "pacman not found: this script targets CachyOS/Arch."; exit 1; }

list() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$1"; }

# --- 1. Repo packages
info "Installing repo packages"
mapfile -t PKGS < <(list "$REPO_DIR/packages/pacman.txt")
sudo pacman -S --needed --noconfirm "${PKGS[@]}"

# --- 2. AUR packages
mapfile -t AUR < <(list "$REPO_DIR/packages/aur.txt")
if [ ${#AUR[@]} -gt 0 ]; then
    AURH=$(command -v yay || command -v paru || true)
    if [ -z "$AURH" ]; then
        info "Installing yay (no AUR helper found)"
        sudo pacman -S --needed --noconfirm yay || {
            tmp=$(mktemp -d); git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay"
            (cd "$tmp/yay" && makepkg -si --noconfirm); rm -rf "$tmp"; }
        AURH=$(command -v yay)
    fi
    info "Installing AUR packages with $(basename "$AURH")"
    "$AURH" -S --needed --noconfirm "${AUR[@]}"
fi

# --- 3. zsh as login shell (CachyOS defaults to fish)
if [ "$(getent passwd "$USER" | cut -d: -f7)" != "/usr/bin/zsh" ]; then
    info "Setting zsh as login shell"
    chsh -s /usr/bin/zsh
fi
if [ ! -f "$HOME/.zshrc" ]; then
    # cachyos-zsh-config ships oh-my-zsh + p10k + plugins.
    info "Creating ~/.zshrc from cachyos-zsh-config"
    echo 'source /usr/share/cachyos-zsh-config/cachyos-config.zsh' > "$HOME/.zshrc"
fi

# --- 4. LazyVim
if [ ! -e "$HOME/.config/nvim" ]; then
    info "Installing LazyVim starter"
    git clone --depth 1 https://github.com/LazyVim/starter "$HOME/.config/nvim"
    rm -rf "$HOME/.config/nvim/.git"
else
    info "~/.config/nvim exists, leaving it alone"
fi

# --- 5. HyprMod (GUI that writes ~/.config/hypr/hyprland-gui.lua)
if ! command -v hyprmod >/dev/null && [ ! -x "$HOME/.local/bin/hyprmod" ]; then
    info "Installing HyprMod"
    uv tool install git+https://github.com/BlueManCZ/hyprmod.git
fi

# --- 6. Dotfiles
if [ "${1:-}" != "--no-install" ]; then
    "$REPO_DIR/install.sh"
fi

info "Setup complete. Log out and back in for the shell change to apply."
