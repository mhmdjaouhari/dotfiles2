#!/usr/bin/env bash
# Fresh-machine bootstrap for a default CachyOS + Hyprland (Noctalia) install.
# Safe to re-run: every step skips what is already done.
#
#   ./setup.sh               packages + zsh + nvm + LazyVim + HyprMod, then install.sh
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
# (~/.zshrc and ~/.p10k.zsh themselves come from the dotfiles, step 7.)

# --- 4. nvm (lives in ~/.config/nvm; ~/.config/zsh/nvm-lazy.zsh loads it on first use)
export NVM_DIR="$HOME/.config/nvm"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    info "Installing nvm into $NVM_DIR"
    git clone --quiet https://github.com/nvm-sh/nvm.git "$NVM_DIR"
    git -C "$NVM_DIR" -c advice.detachedHead=false checkout --quiet v0.40.7
    (set +u; . "$NVM_DIR/nvm.sh" && nvm install --lts)
fi

# --- 5. LazyVim (https://www.lazyvim.org/installation)
if grep -rqs "LazyVim/LazyVim" "$HOME/.config/nvim"; then
    info "LazyVim already installed"
else
    if [ -e "$HOME/.config/nvim" ]; then
        warn "Existing non-LazyVim nvim config: moving to *.bak"
        for d in .config/nvim .local/share/nvim .local/state/nvim .cache/nvim; do
            if [ -e "$HOME/$d" ]; then mv "$HOME/$d" "$HOME/$d.bak.$(date +%s)"; fi
        done
    fi
    info "Installing LazyVim starter"
    git clone https://github.com/LazyVim/starter "$HOME/.config/nvim"
    rm -rf "$HOME/.config/nvim/.git"
fi

# --- 6. HyprMod (GUI that writes ~/.config/hypr/hyprland-gui.lua)
if ! command -v hyprmod >/dev/null && [ ! -x "$HOME/.local/bin/hyprmod" ]; then
    info "Installing HyprMod"
    uv tool install git+https://github.com/BlueManCZ/hyprmod.git
fi

# --- 7. opencode beta as `opencode-beta` (stable `opencode` comes from pacman)
# Installed into its own prefix with the system npm, so nvm version switches don't affect it.
# It's a native binary; npm only downloads it. Re-run this step to update.
OC_PREFIX="$HOME/.local/share/opencode-beta"
if [ ! -x "$HOME/.local/bin/opencode-beta" ] || [ "${OPENCODE_BETA_UPDATE:-0}" = 1 ]; then
    info "Installing opencode beta (@opencode/cli@beta) as opencode-beta"
    /usr/bin/npm install -g --prefix "$OC_PREFIX" @opencode/cli@beta
    mkdir -p "$HOME/.local/bin"
    # The bin name has changed between betas (opencode2 / opencode); prefix bin is not on PATH.
    for b in opencode2 opencode; do
        if [ -e "$OC_PREFIX/bin/$b" ]; then ln -sf "$OC_PREFIX/bin/$b" "$HOME/.local/bin/opencode-beta"; break; fi
    done
fi

# --- 8. Dotfiles
if [ "${1:-}" != "--no-install" ]; then
    "$REPO_DIR/install.sh"
fi

# --- 8b. Noctalia location (weather, night light): the repo ships the author's city
NC="$HOME/.config/noctalia/config.toml"
if [ -f "$NC" ] && [ -t 0 ]; then
    cur=$(perl -0ne 'print $1 if /^\[location\]\n(?:(?!\[)[^\n]*\n)*?address\s*=\s*"([^"]*)"/m' "$NC")
    read -rp ":: Noctalia location as \"City, Country\" (Enter keeps \"$cur\", 'auto' locates by IP): " loc
    if [ "$loc" = auto ]; then
        perl -0pi -e 's/^(\[location\]\n(?:(?!\[)[^\n]*\n)*?auto_locate\s*=\s*)\w+/${1}true/m' "$NC"
    elif [ -n "$loc" ]; then
        LOC="${loc//\"/}" perl -0pi -e 's/^(\[location\]\n(?:(?!\[)[^\n]*\n)*?address\s*=\s*)"[^"]*"/$1"$ENV{LOC}"/m' "$NC"
    fi
fi

# --- 9. Startup: systemd user units (start at next login)
# tailscaled is a system unit, not a user one.
if command -v tailscale >/dev/null; then
    systemctl is-enabled -q tailscaled 2>/dev/null || { info "Enabling tailscaled"; sudo systemctl enable --now tailscaled; }
fi
# gtk4-blur-guard.* comes from the dotfiles, the rest from packages.
systemctl --user daemon-reload
for unit in vicinae.service hyprpolkitagent.service ssh-agent.socket gtk4-blur-guard.service gtk4-blur-guard.path; do
    if systemctl --user cat "$unit" >/dev/null 2>&1; then
        systemctl --user is-enabled -q "$unit" 2>/dev/null || { info "Enabling $unit"; systemctl --user enable "$unit"; }
    else
        warn "$unit not found (package or dotfiles missing?), not enabled"
    fi
done
# The .path unit only fires on later changes; run the guard once now.
systemctl --user start gtk4-blur-guard.service 2>/dev/null || warn "gtk4-blur-guard failed to run"

# --- 10. VSCodium extensions (Open VSX) + tsgo (TypeScript 7 native preview, from the VS Marketplace)
if command -v codium >/dev/null; then
    installed=$(codium --list-extensions 2>/dev/null | tr '[:upper:]' '[:lower:]')
    while IFS= read -r ext; do
        grep -qx "${ext,,}" <<<"$installed" && continue
        info "VSCodium: installing $ext"
        codium --install-extension "$ext" >/dev/null 2>&1 || warn "VSCodium: could not install $ext"
    done < <(list "$REPO_DIR/packages/vscodium-extensions.txt")
    if ! grep -qx 'typescriptteam.vscode-typescript' <<<"$installed"; then
        "$REPO_DIR/home/.local/bin/update-tsgo-ext" || warn "update-tsgo-ext failed (re-run it later)"
    fi
fi

# --- 11. Brave extensions (packages/brave-extensions.txt, exported by sync.sh)
# Brave reads Chromium's "external extensions" dir: a <id>.json pointing at the Web Store
# update URL makes it download the extension on its next start. On Linux Chromium adds
# these disabled and shows an "extension added" alert (menu ⋮) to enable each one; an
# extension removed in the browser afterwards is remembered and not reinstalled.
EXT_DIR=/usr/share/chromium/extensions
BRAVE_PREFS="$HOME/.config/BraveSoftware/Brave-Browser/Default/Preferences"
if command -v brave >/dev/null && [ -s "$REPO_DIR/packages/brave-extensions.txt" ]; then
    have=""
    [ -f "$BRAVE_PREFS" ] && have=$(jq -r '.extensions.settings // {} | keys[]' "$BRAVE_PREFS" 2>/dev/null || true)
    while IFS= read -r id; do
        grep -qx "$id" <<<"$have" && continue
        [ -f "$EXT_DIR/$id.json" ] && continue
        info "Brave: queueing extension $id (installs on next Brave start)"
        printf '{ "external_update_url": "https://clients2.google.com/service/update2/crx" }\n' \
            | sudo install -D -m 644 /dev/stdin "$EXT_DIR/$id.json"
    done < <(list "$REPO_DIR/packages/brave-extensions.txt")
fi

info "Setup complete. Log out and back in for the shell change to apply."
