#!/usr/bin/env python3
"""Produce the end-user release package.

The release is a PowerShell installer that patches the player's own copy of the
game in place, with a backup and a working uninstaller. It contains no game
content of any kind.

The patch operations are not hand-written here. They are recorded by running
build.py's own patch functions and capturing every substitution they make, so
the installer can never drift from the build script.

    python tools/make_release.py
"""

import importlib.util
import json
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REC = os.path.join(ROOT, "build", "recovered")
RELEASE = os.path.join(ROOT, "release")
STAGE = os.path.join(RELEASE, "ProjectPITT-SplitScreen-Mod")

VERSION = "1.0.0"


def load_build():
    spec = importlib.util.spec_from_file_location("ppbuild", os.path.join(ROOT, "build.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def record_patches(b):
    """Run each patch function, capturing the substitutions it performs."""
    ops_by_file = {}
    current = []

    real_sub, real_sub_all = b.sub, b.sub_all
    real_route, real_bench = b.route_actions, b.patch_bench

    def rec_sub(text, old, new, what):
        out = real_sub(text, old, new, what)
        current.append({"find": old, "replace": new, "count": 1})
        return out

    def rec_sub_all(text, old, new, what, expect=None):
        n = text.count(old)
        out = real_sub_all(text, old, new, what, expect)
        current.append({"find": old, "replace": new, "count": n})
        return out

    def rec_route(text, tag):
        for old, new in (
            ("Input.is_action_just_pressed(", "_ss_jp("),
            ("Input.is_action_just_released(", "_ss_jr("),
            ("Input.is_action_pressed(", "_ss_p("),
        ):
            n = text.count(old)
            if n:
                text = text.replace(old, new)
                current.append({"find": old, "replace": new, "count": n})
        return text

    def rec_bench(text):
        text = rec_sub_all(
            text,
            'var ui = get_tree().get_first_node_in_group("WorkbenchProgress")',
            "var ui = _ss_progress_bar()",
            "bench progress lookup",
            expect=2,
        )
        current.append({"append": b.BENCH_HELPER})
        return text + b.BENCH_HELPER

    b.sub, b.sub_all, b.route_actions, b.patch_bench = rec_sub, rec_sub_all, rec_route, rec_bench

    # PATCHES was built with the original patch_bench; rebind the bench entries.
    table = dict(b.PATCHES)
    for rel in list(table):
        if table[rel] is real_bench:
            table[rel] = rec_bench

    for rel, fn in table.items():
        src = os.path.join(REC, rel)
        if not os.path.isfile(src):
            raise SystemExit(
                f"Missing {rel}.\nRun `python build.py` first so the sources exist."
            )
        current = []
        with open(src, "r", encoding="utf-8") as f:
            fn(f.read())
        ops_by_file[rel] = list(current)
        print(f"  {rel}: {len(current)} ops")

    b.sub, b.sub_all, b.route_actions, b.patch_bench = real_sub, real_sub_all, real_route, real_bench

    # The bootstrap is a plain append onto an existing autoload.
    ops_by_file["scripts/impact_audio.gd"] = [{"append": b.BOOTSTRAP}]
    print("  scripts/impact_audio.gd: 1 op (bootstrap)")

    return ops_by_file


def verify(b, ops_by_file):
    """Replay the recorded ops and confirm they reproduce build.py's output."""
    table = dict(b.PATCHES)
    for rel, fn in table.items():
        with open(os.path.join(REC, rel), "r", encoding="utf-8") as f:
            original = f.read()

        expected = fn(original)
        replayed = original

        for op in ops_by_file[rel]:
            if "append" in op:
                replayed += op["append"]
                continue
            n = replayed.count(op["find"])
            if n != op["count"]:
                raise SystemExit(f"{rel}: replay expected {op['count']} matches, found {n}")
            replayed = replayed.replace(op["find"], op["replace"])

        if replayed != expected:
            raise SystemExit(f"{rel}: replayed output differs from build.py output")

        print(f"  {rel}: replay matches")


def main():
    print("Recording patch operations")
    b = load_build()
    ops_by_file = record_patches(b)

    print("\nVerifying replay reproduces build.py exactly")
    verify(b, ops_by_file)

    manifest = {
        "version": VERSION,
        "bytecode": b.BYTECODE,
        "gdre_version": b.GDRE_VERSION,
        "gdre_url": b.GDRE_URL,
        "files": [
            {
                "path": rel,
                "dest": "res://" + rel.replace(".gd", ".gdc"),
                "ops": ops,
            }
            for rel, ops in ops_by_file.items()
        ],
        "new_scripts": [
            {
                "src": name,
                "dest": "res://scripts/splitscreen/" + name.replace(".gd", ".gdc"),
                "remap": "res://scripts/splitscreen/" + name.replace(".gd", ".gd.remap"),
                "remap_target": "res://scripts/splitscreen/" + name.replace(".gd", ".gdc"),
            }
            for name in ("ss_input.gd", "ss_core.gd")
        ],
    }

    if os.path.isdir(RELEASE):
        shutil.rmtree(RELEASE)
    os.makedirs(os.path.join(STAGE, "mod"))

    with open(os.path.join(STAGE, "patches.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=1)

    for name in ("ss_input.gd", "ss_core.gd"):
        shutil.copy(os.path.join(ROOT, "src", name), os.path.join(STAGE, "mod", name))

    for name, dest in (
        ("Install-SplitScreen.ps1", STAGE),
        ("Uninstall-SplitScreen.ps1", STAGE),
        ("INSTALL-SPLITSCREEN.bat", RELEASE),
        ("UNINSTALL-SPLITSCREEN.bat", RELEASE),
    ):
        shutil.copy(os.path.join(ROOT, "installer", name), os.path.join(dest, name))

    shutil.copy(os.path.join(ROOT, "docs", "ingame-README.txt"),
                os.path.join(STAGE, "README.txt"))

    zip_path = os.path.join(RELEASE, f"ProjectPITT-SplitScreen-v{VERSION}.zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for base, _, names in os.walk(RELEASE):
            for n in names:
                if n.endswith(".zip"):
                    continue
                full = os.path.join(base, n)
                z.write(full, os.path.relpath(full, RELEASE))

    size = os.path.getsize(zip_path)
    print(f"\nRelease: {zip_path}  ({size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
