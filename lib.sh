# Shared helpers for sync.sh / install.sh (sourced, not executed).

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STORE="$REPO_DIR/home"
MANIFEST="$REPO_DIR/manifest.txt"
HOME_TOKEN="@HOME@"   # absolute $HOME paths are stored as this token in the repo

# Never copied in either direction.
EXCLUDES=(--exclude '*.bak*' --exclude '*~' --exclude '.DS_Store')

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

command -v rsync >/dev/null || die "rsync is required (sudo pacman -S rsync)"

# Manifest entries without comments/blank lines.
manifest_entries() {
    sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$MANIFEST"
}

# In every text file under $1 (file or dir), replace literal $2 with $3.
replace_in_text_files() {
    local target=$1 from=$2 to=$3
    [ -e "$target" ] || return 0
    grep -rIlF -- "$from" "$target" 2>/dev/null | while IFS= read -r f; do
        FROM="$from" TO="$to" perl -pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$f"
    done
}

# Copy $1 -> $2 (file or directory). Extra rsync args follow.
copy_entry() {
    local src=$1 dst=$2; shift 2
    mkdir -p "$(dirname "$dst")"
    if [ -d "$src" ] && [ ! -L "$src" ]; then  # symlinks are copied as links
        rsync -a "${EXCLUDES[@]}" "$@" "$src/" "$dst/"
    else
        # Copy into the parent dir (same basename): an existing symlink-to-dir at $dst
        # is then replaced, instead of rsync following it and writing inside its target.
        rsync -a "$@" "$src" "$(dirname "$dst")/"
    fi
}

# Run brave-ext-settings.py (needs plyvel): the system python-plyvel if installed,
# else through uv (plyvel has no wheel for Python 3.14 yet, hence 3.12; uv downloads
# it on first use and caches it).
brave_ext_settings() {
    if python3 -c 'import plyvel' 2>/dev/null; then
        python3 -I "$REPO_DIR/brave-ext-settings.py" "$@"
    elif command -v uv >/dev/null; then
        uv run --quiet --no-project --python 3.12 --with plyvel python -I "$REPO_DIR/brave-ext-settings.py" "$@"
    else
        warn "plyvel not available (install python-plyvel or uv), Brave extension settings skipped"
        return 1
    fi
}
