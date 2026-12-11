#!/usr/bin/env bash
# Copy the dotfiles from the repo onto this machine.
# Anything that would be overwritten is first backed up to ~/.dotfiles-backup/<timestamp>/.
#
#   ./install.sh           apply
#   ./install.sh --dry-run show what would change, touch nothing
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Stage a copy with @HOME@ expanded to this machine's $HOME.
copy_entry "$STORE" "$TMP/home"
replace_in_text_files "$TMP/home" "$HOME_TOKEN" "$HOME"

# sync.sh strips Noctalia's [location]; keep this machine's one if it has it.
NS=.local/state/noctalia/settings.toml
if [ -f "$HOME/$NS" ] && [ -f "$TMP/home/$NS" ]; then
    loc=$(perl -0ne 'print $1 if /^(\[location\]\n(?:(?!\[)[^\n]*\n)*)/m' "$HOME/$NS")
    [ -n "$loc" ] && printf '\n%s' "$loc" >> "$TMP/home/$NS"
fi

# sync.sh blanks the KeePassXC vault path in Vicinae's settings; keep this machine's one.
VS=.config/vicinae/settings.json
KP='("\@system7\/store\.vicinae\.keepassxc"\s*:\s*\{.*?"database"\s*:\s*)"([^"]*)"'
if [ -f "$HOME/$VS" ] && [ -f "$TMP/home/$VS" ]; then
    db=$(KP="$KP" perl -0ne 'print $2 if /$ENV{KP}/s' "$HOME/$VS")
    [ -n "$db" ] && KP="$KP" DB="$db" perl -0pi -e 's/$ENV{KP}/$1"$ENV{DB}"/s' "$TMP/home/$VS"
fi

while IFS= read -r entry; do
    src="$TMP/home/$entry"
    dst="$HOME/$entry"
    [ -e "$src" ] || { warn "not in repo, skipped: $entry"; continue; }

    # Files that differ from (or don't exist on) this machine.
    if [ -d "$src" ] && [ ! -L "$src" ]; then  # symlinks are copied as links
        changed=$(rsync -ai --dry-run --checksum "$src/" "$dst/" | grep -E '^[<>c]f' | cut -c13- || true)
    elif [ -L "$src" ]; then
        changed=$( [ "$(readlink "$src")" = "$(readlink "$dst" 2>/dev/null)" ] || echo "$(basename "$entry") -> $(readlink "$src")" )
    else
        changed=$( [ -e "$dst" ] && cmp -s "$src" "$dst" || echo "$(basename "$entry")" )
    fi
    if [ -z "$changed" ]; then
        info "up to date: ~/$entry"
        continue
    fi
    info "~/$entry"
    printf '%s\n' "$changed" | sed 's/^/     /'

    [ $DRY = 1 ] && continue
    if [ -e "$dst" ]; then
        mkdir -p "$(dirname "$BACKUP/$entry")"
        cp -a "$dst" "$BACKUP/$entry"
    fi
    copy_entry "$src" "$dst"
done < <(manifest_entries)

# Brave settings (packages/brave-settings.json) and extension settings
# (packages/brave-extension-settings), exported by sync.sh, go into Brave's Preferences
# and its extension storage databases, which Brave rewrites while open: it must be closed. Extensions Brave hasn't
# installed yet (fresh machine, see setup.sh) are skipped: re-run once they are in.
BES="$REPO_DIR/packages/brave-extension-settings"
if [ -d "$BES" ] && [ -d "$HOME/.config/BraveSoftware/Brave-Browser/Default" ]; then
    if [ $DRY = 0 ] && pgrep -x brave >/dev/null; then
        warn "Brave is running: extension settings not applied (close it and re-run ./install.sh)"
    else
        if [ -f "$REPO_DIR/packages/brave-settings.json" ]; then
            info "Brave settings"
            args=(import "$REPO_DIR/packages/brave-settings.json" --backup "$BACKUP/brave-settings")
            [ $DRY = 1 ] && args+=(--dry-run)
            python3 -I "$REPO_DIR/brave-prefs.py" "${args[@]}" || warn "Brave settings not applied"
        fi
        info "Brave extension settings"
        args=(import "$BES" --backup "$BACKUP/brave-extension-settings")
        [ $DRY = 1 ] && args+=(--dry-run)
        rc=0; brave_ext_settings "${args[@]}" || rc=$?
        [ $rc = 2 ] && warn "Some extensions aren't installed in Brave yet: start Brave once, close it, re-run ./install.sh"
        [ $rc = 1 ] && warn "Brave extension settings not applied"
    fi
fi

if [ $DRY = 1 ]; then
    info "Dry run, nothing written."
    exit 0
fi

[ -d "$BACKUP" ] && info "Previous versions backed up to $BACKUP"
command -v fc-cache >/dev/null && fc-cache -f >/dev/null 2>&1 || true
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl reload >/dev/null && info "Hyprland reloaded."
fi
info "Done. Restart Noctalia (or log out/in) to pick up its settings."
