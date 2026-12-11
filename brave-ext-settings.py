#!/usr/bin/env python3
"""Export/import Brave extension settings (chrome.storage.local / .sync) as JSON.

    brave-ext-settings.py export DIR
    brave-ext-settings.py import DIR [--dry-run] [--backup DIR]

Brave keeps each extension's storage in a LevelDB database per extension:
  <profile>/Local Extension Settings/<id>   chrome.storage.local
  <profile>/Sync Extension Settings/<id>    chrome.storage.sync
Keys are plain strings, values are JSON text. Only the extensions and keys allowed in
RULES are exported: the rest is caches, counters, sign-in state or private ids, and
this ends up in git.

export reads a copy of each database (Brave holds a lock on the live one), so it works
while Brave is running. import writes the exported keys into the live databases (keys
not in the export are left alone), so Brave must be closed, and the extension must
already be installed (Brave fetches them on first start, see setup.sh).

Needs plyvel (python-plyvel, or `uv run --python 3.12 --with plyvel`, see lib.sh).
"""
import fnmatch
import json
import os
import shutil
import sys
import tempfile

import plyvel

PROFILE = os.path.expanduser("~/.config/BraveSoftware/Brave-Browser/Default")
KINDS = {"local": "Local Extension Settings", "sync": "Sync Extension Settings"}

# id -> file name, and per storage area the keys to keep: "include" globs (default:
# everything) minus "exclude" globs. An area left out is not exported at all.
# Not listed on purpose: Bitwarden + Proton VPN (app ids, server config, session
# state; their settings come with signing in), Decentraleyes (counters only),
# uBlock Origin Scope and Vicinae Integration (store nothing).
RULES = {
    "ddkjiahejlhfcafbddmgiahcphecmpfh": {  # uBlock Origin Lite
        "file": "ublock-origin-lite",
        # Enabled filter lists + filtering mode. css.* is a ~1 MB generated cache,
        # admin.* mirrors managed policy, permissions.* mirrors granted host access.
        "local": {"include": ["rulesetConfig"]},
    },
    "eimadpbcbfnmbkopoojfekhnkhdbieeh": {  # Dark Reader
        "file": "dark-reader",
        # location = latitude/longitude for sunset/sunrise automation; enabledFor /
        # disabledFor = per-site lists (browsing habits). Import leaves keys missing
        # from the export alone, so each machine keeps its own site lists.
        "local": {"exclude": ["installation", "displayedNews", "location", "enabledFor", "disabledFor"]},
        "sync": {"exclude": ["installation", "displayedNews", "location", "enabledFor", "disabledFor"]},
    },
    "mnjggcdmjocbbbhaepdhchncahnbgone": {  # SponsorBlock
        "file": "sponsorblock",
        # userID is the private id segment submissions/votes are made with.
        "sync": {"exclude": ["userID", "isVip", "minutesSaved", "skipCount"]},
    },
    "ppdjgkniggbikifojmkindmbhppmoell": {  # FocusTube
        "file": "focustube",
        "local": {},
    },
}


def keep(key, rule):
    inc = rule.get("include", ["*"])
    exc = rule.get("exclude", [])
    return any(fnmatch.fnmatchcase(key, p) for p in inc) and not any(
        fnmatch.fnmatchcase(key, p) for p in exc
    )


def db_path(kind, ext_id):
    return os.path.join(PROFILE, KINDS[kind], ext_id)


def read_copy(path):
    """Read a LevelDB that may be open in Brave, through a lock-free copy."""
    with tempfile.TemporaryDirectory() as tmp:
        copy = os.path.join(tmp, "db")
        shutil.copytree(path, copy, ignore=shutil.ignore_patterns("LOCK"))
        db = plyvel.DB(copy)
        try:
            return {k.decode(): json.loads(v) for k, v in db}
        finally:
            db.close()


def export(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    for ext_id, rules in RULES.items():
        data = {}
        for kind in KINDS:
            if kind not in rules or not os.path.isdir(db_path(kind, ext_id)):
                continue
            values = {k: v for k, v in read_copy(db_path(kind, ext_id)).items() if keep(k, rules[kind])}
            if values:
                data[kind] = dict(sorted(values.items()))
        if data:
            with open(os.path.join(out_dir, rules["file"] + ".json"), "w") as f:
                json.dump({"id": ext_id, **data}, f, indent=2, ensure_ascii=False)
                f.write("\n")


def import_(in_dir, dry_run, backup):
    status = 0
    for name in sorted(os.listdir(in_dir)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(in_dir, name)) as f:
            data = json.load(f)
        ext_id = data["id"]
        label = name[:-5]
        if not os.path.isdir(os.path.join(PROFILE, "Extensions", ext_id)):
            print(f"     {label}: not installed in Brave yet, skipped")
            status = max(status, 2)
            continue
        for kind in KINDS:
            wanted = data.get(kind)
            if not wanted:
                continue
            path = db_path(kind, ext_id)
            current = read_copy(path) if os.path.isdir(path) else {}
            changed = [k for k, v in wanted.items() if current.get(k, object()) != v]
            if not changed:
                continue
            print(f"     {label} ({kind}): {', '.join(changed)}")
            if dry_run:
                continue
            if backup and os.path.isdir(path):
                dst = os.path.join(backup, KINDS[kind], ext_id)
                shutil.copytree(path, dst, ignore=shutil.ignore_patterns("LOCK"), dirs_exist_ok=True)
            try:
                db = plyvel.DB(path, create_if_missing=True)
            except plyvel.IOError:
                sys.exit("Brave is running: close it, then re-run ./install.sh")
            try:
                with db.write_batch() as wb:
                    for k in changed:
                        wb.put(k.encode(), json.dumps(wanted[k], separators=(",", ":"), ensure_ascii=False).encode())
            finally:
                db.close()
    return status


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
