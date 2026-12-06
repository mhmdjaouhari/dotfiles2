#!/usr/bin/env python3
"""Export/import selected Brave settings (the Default profile's Preferences file).

    brave-prefs.py export FILE
    brave-prefs.py import FILE [--dry-run] [--backup DIR]

Preferences is one JSON file holding settings next to account state, wallet keyrings,
stats and per-site history, so only the paths in SETTINGS are exported. Chromium
only stores values that differ from the default, so a path missing from the export
is reset to its default on import (removed from Preferences).

Left out on purpose: homepage, startup pages, default search engine, home button and
pinned tabs. Brave signs those (protection.macs) and resets them when they are edited
from outside. Also left out: brave.account / wallet / rewards / stats, per-site
content settings (profile.content_settings) and machine-specific media devices.

import needs Brave closed (it rewrites Preferences on exit) and a profile Brave has
already created (start it once on a new machine).
"""
import json
import os
import shutil
import subprocess
import sys

PROFILE = os.path.expanduser("~/.config/BraveSoftware/Brave-Browser/Default")
PREFS = os.path.join(PROFILE, "Preferences")
HOME = os.path.expanduser("~")
HOME_TOKEN = "@HOME@"

# Paths into Preferences. "drop": sub-keys not exported (and left as they are on import).
SETTINGS = [
    # Look: dark/darker mode, wide address bar, rounded corners, title bar, GTK/Qt/classic
    {"path": "brave.darker_mode"},
    {"path": "brave.location_bar_is_wide"},
    {"path": "brave.web_view_rounded_corners"},
    {"path": "browser.custom_chrome_frame"},
    {"path": "extensions.theme.system_theme"},
    # Tabs: vertical tabs (side, width, collapsed...), sidebar, bookmarks bar
    {"path": "brave.tabs"},
    {"path": "vertical_tabs.uncollapsed_width"},
    {"path": "brave.sidebar", "drop": ["last_used_built_in_item_type"]},
    {"path": "bookmark_bar.visibility_state"},
    {"path": "bookmark_bar.show_on_all_tabs"},
    # Toolbar buttons
    {"path": "toolbar.pinned_actions"},
    {"path": "browser.pin_split_tab_button"},
    {"path": "brave.show_side_panel_button"},
    {"path": "brave.ai_chat.show_toolbar_button"},
    {"path": "brave.wallet.show_wallet_icon_on_toolbar"},
    {"path": "brave.enable_window_closing_confirm"},
    # New tab page (the custom background image itself is tracked via manifest.txt)
    {"path": "brave.new_tab_page", "drop": ["p3a_*"]},
    {"path": "brave.brave_search.show-ntp-search"},
    {"path": "brave.brave_search.show-ntp-chat"},
    {"path": "brave.news.open-articles-in-new-tab"},
    # Address bar
    {"path": "omnibox.prevent_url_elisions"},
    # Languages, spellcheck, translation
    {"path": "intl.accept_languages"},
    {"path": "intl.selected_languages"},
    {"path": "spellcheck.dictionaries"},
    {"path": "spellcheck.use_spelling_service"},
    {"path": "translate_blocked_languages"},
    # Fonts (per-script families, sizes)
    {"path": "webkit.webprefs"},
    # Downloads
    {"path": "download.default_directory"},
    {"path": "download.prompt_for_download"},
    {"path": "savefile.default_directory"},
    # Privacy/security defaults (global; per-site exceptions are not exported)
    {"path": "https_only_mode_enabled"},
    {"path": "https_first_balanced_mode_enabled"},
    {"path": "profile.default_content_setting_values", "drop": ["has_migrated_*"]},
    {"path": "profile.cookie_controls_mode"},
    {"path": "enable_do_not_track"},
    {"path": "brave.de_amp"},
    {"path": "brave.debounce"},
    {"path": "brave.reduce_language"},
    {"path": "brave.webtorrent_enabled"},
    {"path": "brave.gcm"},
    # Keyboard shortcuts: only the ones changed from Brave's defaults
    {"path": "brave.accelerators", "diff_from": "brave.default_accelerators"},
]

MISSING = object()


def get(d, path):
    for k in path.split("."):
        if not isinstance(d, dict) or k not in d:
            return MISSING
        d = d[k]
    return d


def put(d, path, value):
    *parents, last = path.split(".")
    for k in parents:
        d = d.setdefault(k, {})
    d[last] = value


def delete(d, path):
    *parents, last = path.split(".")
    for k in parents:
        if not isinstance(d, dict) or k not in d:
            return
        d = d[k]
    d.pop(last, None)


def dropped(key, rule):
    from fnmatch import fnmatchcase
    return any(fnmatchcase(key, p) for p in rule.get("drop", []))


def swap_home(v, a, b):
    if isinstance(v, str):
        return v.replace(a, b)
    if isinstance(v, list):
        return [swap_home(x, a, b) for x in v]
    if isinstance(v, dict):
        return {k: swap_home(x, a, b) for k, x in v.items()}
    return v


def export(out_file):
    with open(PREFS) as f:
        prefs = json.load(f)
    out = {}
    for rule in SETTINGS:
        path = rule["path"]
        v = get(prefs, path)
        if v is MISSING:
            continue
        if "diff_from" in rule:
            default = get(prefs, rule["diff_from"])
            default = default if isinstance(default, dict) else {}
            v = {k: x for k, x in v.items() if default.get(k) != x}
        elif isinstance(v, dict) and "drop" in rule:
            v = {k: x for k, x in v.items() if not dropped(k, rule)}
        if v in ({}, []) and ("drop" in rule or "diff_from" in rule):
            continue
        out[path] = swap_home(v, HOME, HOME_TOKEN)
    with open(out_file, "w") as f:
        json.dump(out, f, indent=2, ensure_ascii=False, sort_keys=True)
        f.write("\n")


def import_(in_file, dry_run, backup):
    if not os.path.isfile(PREFS):
        print("     no Brave profile yet: start Brave once, close it, re-run ./install.sh")
        return 2
    if not dry_run and subprocess.run(["pgrep", "-x", "brave"], capture_output=True).returncode == 0:
        sys.exit("Brave is running: close it, then re-run ./install.sh")
    with open(in_file) as f:
        wanted = swap_home(json.load(f), HOME_TOKEN, HOME)
    with open(PREFS) as f:
        prefs = json.load(f)

    changed = []
    for rule in SETTINGS:
        path = rule["path"]
        cur = get(prefs, path)
        want = wanted.get(path, MISSING)
        if "diff_from" in rule:
            if cur is MISSING:
                continue  # Brave fills in its accelerators on start
            default = get(prefs, rule["diff_from"])
            default = default if isinstance(default, dict) else {}
            custom = want if want is not MISSING else {}
            new = {k: custom.get(k, default.get(k, x)) for k, x in cur.items()}
            new.update(custom)
            want = new
        elif "drop" in rule:
            if want is MISSING:
                continue  # an all-dropped value: nothing of ours to apply
            if isinstance(cur, dict):
                want = {**{k: x for k, x in cur.items() if dropped(k, rule)}, **want}
        if want == cur:
            continue
        changed.append(path)
        if want is MISSING:
            delete(prefs, path)
        else:
            put(prefs, path, want)

    if not changed:
        return 0
    print("     " + "\n     ".join(changed))
    if dry_run:
        return 0
    if backup:
        os.makedirs(backup, exist_ok=True)
        shutil.copy2(PREFS, os.path.join(backup, "Preferences"))
    tmp = PREFS + ".dotfiles-tmp"
    with open(tmp, "w") as f:
        json.dump(prefs, f, separators=(",", ":"), ensure_ascii=False)
    shutil.copymode(PREFS, tmp)
    os.replace(tmp, PREFS)
    return 0


def main(argv):
    if len(argv) < 2 or argv[0] not in ("export", "import"):
        sys.exit(__doc__)
    if argv[0] == "export":
        export(argv[1])
        return 0
    backup = argv[argv.index("--backup") + 1] if "--backup" in argv else None
    return import_(argv[1], "--dry-run" in argv, backup)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
