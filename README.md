# dotfiles2

Dotfiles for a default **CachyOS + Hyprland (Noctalia)** install.

## New machine

```sh
git clone git@github.com:mhmdjaouhari/dotfiles2.git ~/Projects/dotfiles2
cd ~/Projects/dotfiles2
./setup.sh          # packages, zsh, LazyVim, HyprMod, then ./install.sh
```

Log out and back in afterwards (shell change + Noctalia settings).

## Day to day

| Command | Direction | What it does |
|---|---|---|
| `./sync.sh [--commit]` | machine → repo | Copies everything in `manifest.txt` into `home/`, scrubs personal data, stages (or commits) |
| `./install.sh [--dry-run]` | repo → machine | Copies `home/` into `$HOME`, backing up overwritten files to `~/.dotfiles-backup/<timestamp>/` |
| `./setup.sh [--no-install]` | — | Idempotent bootstrap: `packages/pacman.txt`, `packages/aur.txt` (yay/paru), zsh as login shell, LazyVim starter (if no `~/.config/nvim`), HyprMod via `uv` |

To track more files, add their `$HOME`-relative path to `manifest.txt` and run `./sync.sh`.

## What's tracked

- `~/.config/hypr`: Lua config (`config/*.lua`), HyprMod's `hyprland-gui.lua`, Noctalia's `noctalia.lua` colours, hypridle, xdph
- `~/.config/noctalia/config.toml`: hand-written Noctalia config
- `~/.local/state/noctalia/settings.toml`: settings changed in Noctalia's GUI (wallpaper, dock, font, panels...)
- `~/Pictures/bg`: wallpapers
- `~/.local/share/fonts/Dalton Maag Limited`: Aktiv Grotesk (shell font). UW Ttyp0 (terminal font) comes from the AUR (`uw-ttyp0-font`).

## Privacy

`sync.sh` → `scrub()` removes Noctalia's `[location]` (lat/long) and rewrites absolute
home paths to `@HOME@`. `install.sh` expands `@HOME@` back and keeps the target machine's
existing `[location]`.
