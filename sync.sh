#!/usr/bin/env bash
# Copy the dotfiles listed in manifest.txt from this machine into the repo.
#
#   ./sync.sh            copy into ./home and show what changed
#   ./sync.sh --commit   ...and commit (push yourself with: git push)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

COMMIT=0
[ "${1:-}" = "--commit" ] && COMMIT=1

# Remove personal data from a staged copy rooted at $1.
scrub() {
    local s="$1/.local/state/noctalia/settings.toml"
    if [ -f "$s" ]; then
        # [location] holds latitude/longitude for weather/nightlight.
        perl -0pi -e 's/^\[location\]\n(?:(?!\[)[^\n]*\n)*//m' "$s"
    fi
    # Absolute home paths -> portable token (restored by install.sh).
    replace_in_text_files "$1" "$HOME" "$HOME_TOKEN"
}

# 1. Copy into a temp dir and scrub there, so ./home never holds unscrubbed data,
#    even if a copy fails halfway.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ENTRIES=()
while IFS= read -r entry; do
    if [ ! -e "$HOME/$entry" ] && [ ! -L "$HOME/$entry" ]; then
        warn "missing on this machine, skipped: ~/$entry"
        continue
    fi
    info "~/$entry"
    copy_entry "$HOME/$entry" "$STAGE/$entry"
    ENTRIES+=("$entry")
done < <(manifest_entries)
scrub "$STAGE"

# 2. Mirror the scrubbed copy into ./home (--delete: files removed locally go away here too).
mkdir -p "$STORE"
for entry in "${ENTRIES[@]}"; do
    copy_entry "$STAGE/$entry" "$STORE/$entry" --delete --delete-excluded --checksum
done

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
