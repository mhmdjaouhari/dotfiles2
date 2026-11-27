#!/usr/bin/env bash
# Copy the dotfiles listed in manifest.txt from this machine into the repo.
#
#   ./sync.sh            copy into ./home and show what changed
#   ./sync.sh --commit   ...and commit (push yourself with: git push)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

COMMIT=0
[ "${1:-}" = "--commit" ] && COMMIT=1

# Remove personal data from the repo copy. Runs after every sync.
scrub() {
    local s="$STORE/.local/state/noctalia/settings.toml"
    if [ -f "$s" ]; then
        # [location] holds latitude/longitude for weather/nightlight.
        perl -0pi -e 's/^\[location\]\n(?:(?!\[)[^\n]*\n)*//m' "$s"
    fi
    # Absolute home paths -> portable token (restored by install.sh).
    replace_in_text_files "$STORE" "$HOME" "$HOME_TOKEN"
}

mkdir -p "$STORE"
while IFS= read -r entry; do
    src="$HOME/$entry"
    if [ ! -e "$src" ]; then
        warn "missing on this machine, skipped: ~/$entry"
        continue
    fi
    info "~/$entry"
    # --delete keeps the repo an exact mirror of each tracked directory.
    copy_entry "$src" "$STORE/$entry" --delete --delete-excluded
done < <(manifest_entries)

scrub

cd "$REPO_DIR"
git add -A home manifest.txt
if git diff --cached --quiet; then
    info "No changes."
    exit 0
fi
git diff --cached --stat
if [ $COMMIT = 1 ]; then
    git commit -q -m "sync: $(hostname) $(date +%F)"
    info "Committed. Push with: git push"
else
    info "Staged. Review, then: git commit -m '...' && git push"
fi
