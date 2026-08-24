#!/usr/bin/env python3
"""Build the Project P.I.T.T local split-screen co-op mod.

This script ships no game content. It reads the copy of Project P.I.T.T you
already own, applies the split-screen patches to it, and writes a standalone
modded copy into build/. Your original installation is never modified.

Usage:
    python build.py                      # auto-detect the Steam install
    python build.py --game "D:/path/to/Project P.I.T.T"
    python build.py --clean              # rebuild from scratch

Requirements:
    - A legally owned copy of Project P.I.T.T (Godot 4.7.x build)
    - Python 3.8+
    - Internet access on first run, to fetch GDRE Tools
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "src")
BUILD = os.path.join(ROOT, "build")
TOOLS = os.path.join(ROOT, ".tools")

REC = os.path.join(BUILD, "recovered")
WORK = os.path.join(BUILD, "work")
OUT = os.path.join(BUILD, "ProjectPITT-SplitScreen")

# GDRE Tools decompiles and recompiles Godot bytecode. Fetched on first run.
GDRE_VERSION = "v2.6.4"
GDRE_URL = (
    "https://github.com/GDRETools/gdsdecomp/releases/download/"
    f"{GDRE_VERSION}/GDRE_tools-{GDRE_VERSION}-windows.zip"
)
GDRE = os.path.join(TOOLS, "GDRETools", "gdre_tools.exe")

# Project P.I.T.T 4.7.x uses GDScript bytecode revision 101, which is the
# revision GDRE knows as 4.5.0. Compiling to it produces loadable scripts.
BYTECODE = "4.5.0"

GAME_FILES = (
    "projectpitt.exe",
    "steam_api64.dll",
    "libgodotsteam.windows.template_release.x86_64.dll",
)

STEAM_APP_ID = "4026250"


class PatchError(Exception):
    pass


def info(msg):
    print("  " + msg)


def step(msg):
    print("\n==> " + msg)


def sub(text, old, new, what):
    """Replace exactly one occurrence of `old`, failing loudly otherwise."""
    n = text.count(old)
    if n != 1:
        raise PatchError(f"{what}: expected 1 match, found {n}")
    return text.replace(old, new)


def sub_all(text, old, new, what, expect=None):
    n = text.count(old)
    if n == 0:
        raise PatchError(f"{what}: no match")
    if expect is not None and n != expect:
        raise PatchError(f"{what}: expected {expect} matches, found {n}")
    return text.replace(old, new)


# ------------------------------------------------------------ locating things

def _steam_libraries():
    """Every Steam library folder this machine knows about."""
    roots = []
    for base in (
        os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"),
        os.environ.get("ProgramFiles", r"C:\Program Files"),
    ):
        roots.append(os.path.join(base, "Steam"))

    vdf_paths = [os.path.join(r, "steamapps", "libraryfolders.vdf") for r in roots]
    libs = list(roots)

    for vdf in vdf_paths:
        if not os.path.isfile(vdf):
            continue
        try:
            with open(vdf, "r", encoding="utf-8", errors="ignore") as f:
                for m in re.finditer(r'"path"\s+"([^"]+)"', f.read()):
                    libs.append(m.group(1).replace("\\\\", "\\"))
        except OSError:
            pass

    return libs


def find_game(explicit=None):
    if explicit:
        if os.path.isfile(os.path.join(explicit, "projectpitt.pck")):
            return explicit
        raise SystemExit(f"No projectpitt.pck in: {explicit}")

    for lib in _steam_libraries():
        cand = os.path.join(lib, "steamapps", "common", "Project P.I.T.T")
        if os.path.isfile(os.path.join(cand, "projectpitt.pck")):
            return cand

    raise SystemExit(
        "Could not find Project P.I.T.T automatically.\n"
        'Pass it explicitly:  python build.py --game "D:/path/to/Project P.I.T.T"'
    )


def ensure_gdre():
    if os.path.isfile(GDRE):
        return

    step(f"Fetching GDRE Tools {GDRE_VERSION} (first run only)")
    os.makedirs(TOOLS, exist_ok=True)
    archive = os.path.join(TOOLS, "gdre.zip")

    info(GDRE_URL)
    urllib.request.urlretrieve(GDRE_URL, archive)

    # Extract the whole distribution: the exe needs the files beside it.
    with zipfile.ZipFile(archive) as z:
        z.extractall(os.path.join(TOOLS, "GDRETools"))

    os.remove(archive)

    if not os.path.isfile(GDRE):
        raise SystemExit("GDRE Tools did not extract as expected.")

    info("ready")


def run_gdre(args, what):
    r = subprocess.run([GDRE, "--headless"] + args, capture_output=True, text=True)
    blob = (r.stdout or "") + (r.stderr or "")
    if r.returncode != 0:
        print(blob[-3000:])
        raise SystemExit(f"{what} failed.")
    return blob


# --------------------------------------------------------------- helper code

PC_HEADER = '''

# ---- split-screen mod ----
var ss_input = null
var ss_is_clone: bool = false


func _ss_p(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.pressed(a)

	return Input.is_action_pressed(a)


func _ss_jp(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.just_pressed(a)

	return Input.is_action_just_pressed(a)


func _ss_vec() -> Vector2:
	if ss_input != null:
		return ss_input.vector(&"left", &"right", &"up", &"down")

	return Input.get_vector("left", "right", "up", "down")


func _ss_gamepad() -> bool:
	if ss_input != null:
		return ss_input.using_gamepad()

	return InputManager.using_gamepad


func _ss_mouse_look() -> bool:
	return ss_input == null or ss_input.uses_mouse


func _ss_look_vec() -> Vector2:
	if ss_input != null:
		return ss_input.look_vector()

	return Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))


# A cloned second player must not re-run save loading or game start.
func _ss_clone_ready() -> void :
	default_footstep_stream = footstep_audio_3d.stream

	if collision_shape.shape is CapsuleShape3D:
		collision_shape.shape = collision_shape.shape.duplicate()
		collision_shape.shape.height = standing_height
		crouching_height = max(crouching_height, collision_shape.shape.radius * 2.0)

	standing_shape_y = collision_shape.position.y
	standing_pivot_y = camera_pivot.position.y
	MenuManager.settings_changed.connect(update_settings)
	update_settings()
	last_position = global_position
	last_tick_position = global_position
	last_safe_position = global_position
	_clip_probe.radius = 0.15
# ---- end split-screen mod ----
'''

MC_HEADER = '''

# ---- split-screen mod ----
var ss_input = null
var ss_hud_root: Node = null


func _ss_p(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.pressed(a)

	return Input.is_action_pressed(a)


func _ss_jp(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.just_pressed(a)

	return Input.is_action_just_pressed(a)


func _ss_jr(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.just_released(a)

	return Input.is_action_just_released(a)


func _ss_gamepad() -> bool:
	if ss_input != null:
		return ss_input.using_gamepad()

	return InputManager.using_gamepad


func _ss_dev() -> int:
	if ss_input != null:
		return ss_input.joy_device

	return InputManager.active_device


func _ss_hud_node(n: String) -> Panel:
	if ss_hud_root != null:
		var x = ss_hud_root.get_node_or_null(n)

		if x != null:
			return x

	return get_node_or_null("../../../HUD/" + n)
# ---- end split-screen mod ----
'''

IR_HEADER = '''

# ---- split-screen mod ----
var ss_input = null
var ss_hud_root: Node = null


func _ss_p(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.pressed(a)

	return Input.is_action_pressed(a)


func _ss_jp(a: StringName) -> bool:
	if ss_input != null:
		return ss_input.just_pressed(a)

	return Input.is_action_just_pressed(a)


func _ss_gamepad() -> bool:
	if ss_input != null:
		return ss_input.using_gamepad()

	return InputManager.using_gamepad


# Tag an object with this player's HUD so anything it displays (the bench
# craft timer, for one) lands on the half of the screen this player is using.
func _ss_claim(obj) -> void :
	if obj != null:
		obj.set("ss_user_hud", ss_hud_root)


# InputManager.get_action_key_name() decides between keyboard and gamepad
# glyphs from a single global flag, so one player picking up a pad flips the
# on-screen prompts for BOTH players. This resolves the glyph against this
# player's own device instead.
func _ss_key_name(action: String) -> String:
	if _ss_gamepad():
		var trig = InputManager.gamepad_trigger_bindings.get(action, -1)

		if trig >= 0:
			return InputManager.get_trigger_name(trig)

		var gp = InputManager.current_gamepad_bindings.get(action, -1)

		if gp >= 0:
			return InputManager.get_gamepad_name(gp)

	return InputManager.get_key_name(InputManager.get_action_keycode(action))


func _ss_label(n: String) -> Label:
	if ss_hud_root != null:
		var x = ss_hud_root.get_node_or_null("PlayerHUD/" + n)

		if x != null:
			return x

	return get_node_or_null("../../../../HUD/PlayerHUD/" + n)
# ---- end split-screen mod ----
'''

BENCH_HELPER = '''

# ---- split-screen mod ----
# Set by the interact ray of whichever player is using this bench, so the craft
# timer shows on that player's half instead of always on player one's.
var ss_user_hud: Node = null


func _ss_progress_bar():
	if ss_user_hud != null:
		var bar = ss_user_hud.get_node_or_null("TextureProgressBar")

		if bar != null:
			return bar

	return get_tree().get_first_node_in_group("WorkbenchProgress")
# ---- end split-screen mod ----
'''

BOOTSTRAP = '''

# ---- split-screen mod bootstrap ----
func _ready() -> void :
	var s = load("res://scripts/splitscreen/ss_core.gd")

	if s == null:
		push_error("[SplitScreen] core script missing")
		return

	var n = s.new()
	get_tree().root.call_deferred("add_child", n)
# ---- end split-screen mod bootstrap ----
'''


def patch_player_controller(t):
    # Route first: the helper bodies added later must keep calling the real
    # Input singleton, so the header is inserted after this rewrite.
    t = route_actions(t, "player_controller")

    # Guard the clone against re-running game start / save loading.
    t = sub(t,
            "func _ready():\n\tdefault_footstep_stream = footstep_audio_3d.stream",
            "func _ready():\n\tif ss_is_clone:\n\t\t_ss_clone_ready()\n\t\treturn\n\n"
            "\tdefault_footstep_stream = footstep_audio_3d.stream",
            "PC clone ready guard")

    # Hotkeys move out of _input so the frame-latched edge detection is read
    # exactly once per frame instead of once per input event.
    t = sub(t, "func _input(_event: InputEvent) -> void :",
            "func _ss_hotkeys() -> void :", "PC hotkeys rename")

    t = sub(t,
            "func _physics_process(delta: float) -> void :\n\tif get_tree().paused:\n\t\treturn",
            "func _physics_process(delta: float) -> void :\n"
            "\tif ss_input != null:\n\t\tss_input.poll()\n\n"
            "\tif get_tree().paused:\n\t\treturn\n\n\t_ss_hotkeys()",
            "PC hotkeys call")

    # Only events from this player's own device reach this player.
    t = sub(t,
            "func _unhandled_input(event):\n"
            "\tvar rotation_mode = main_camera.get(\"rotation_mode\") if main_camera else false",
            "func _unhandled_input(event):\n"
            "\tif ss_input != null and not ss_input.owns_event(event):\n\t\treturn\n\n"
            "\tvar rotation_mode = main_camera.get(\"rotation_mode\") if main_camera else false",
            "PC unhandled_input gate")

    t = sub(t,
            "\tif event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:",
            "\tif event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED and _ss_mouse_look():",
            "PC mouse look gate")

    # Per-player gamepad look.
    t = sub(t,
            "\tvar look_x = Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)\n"
            "\tvar look_y = Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)",
            "\tvar _ss_look: Vector2 = _ss_look_vec()\n"
            "\tvar look_x = _ss_look.x\n"
            "\tvar look_y = _ss_look.y",
            "PC gamepad look device")

    t = sub(t, "\tif InputManager.using_gamepad and not rotation_mode_active",
            "\tif _ss_gamepad() and not rotation_mode_active", "PC using_gamepad")

    t = sub(t, 'input_dir = Input.get_vector("left", "right", "up", "down")',
            "input_dir = _ss_vec()", "PC move vector")

    t = sub(t, "extends CharacterBody3D\n",
            "extends CharacterBody3D\n" + PC_HEADER, "PC header")
    return t


def patch_main_camera(t):
    t = route_actions(t, "main_camera")

    # HUD indicators become lazy so player two can point at its own copy.
    t = sub(t,
            '@onready var snap_mode_panel_indicator: Panel = $"../../../HUD/RotationModePanelIndicator"\n'
            '@onready var axis_lock_panel_indicator: Panel = $"../../../HUD/CoplanarModePanelIndicator"',
            "var snap_mode_panel_indicator: Panel:\n"
            "\tget:\n"
            '\t\treturn _ss_hud_node("RotationModePanelIndicator")\n'
            "var axis_lock_panel_indicator: Panel:\n"
            "\tget:\n"
            '\t\treturn _ss_hud_node("CoplanarModePanelIndicator")',
            "MC hud indicators")

    t = sub(t,
            "func _input(event: InputEvent) -> void :\n\tif get_tree().paused:\n\t\treturn",
            "func _input(event: InputEvent) -> void :\n"
            "\tif ss_input != null and not ss_input.owns_event(event):\n\t\treturn\n\n"
            "\tif get_tree().paused:\n\t\treturn",
            "MC input gate")

    t = sub(t,
            "\tvar x = Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)\n"
            "\tvar y = Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)",
            "\tvar _ss_rs: Vector2 = ss_input.right_stick() if ss_input != null else Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))\n"
            "\tvar x = _ss_rs.x\n"
            "\tvar y = _ss_rs.y",
            "MC right stick device")

    t = sub(t, "\tvar dev: int = InputManager.active_device",
            "\tvar dev: int = _ss_dev()", "MC dpad device")

    t = sub_all(t, "if InputManager.using_gamepad:", "if _ss_gamepad():",
                "MC using_gamepad", expect=2)

    t = sub(t, "extends Camera3D\n", "extends Camera3D\n" + MC_HEADER, "MC header")
    return t


def patch_interact_ray(t):
    t = route_actions(t, "interact_ray")

    t = sub(t,
            '@onready var interact_label: Label = $"../../../../HUD/PlayerHUD/interact_label"\n'
            '@onready var controls_label: Label = $"../../../../HUD/PlayerHUD/controls_label"\n'
            '@onready var snap_mode_label: Label = $"../../../../HUD/PlayerHUD/rotation_step_label"',
            "var interact_label: Label:\n"
            "\tget:\n"
            '\t\treturn _ss_label("interact_label")\n'
            "var controls_label: Label:\n"
            "\tget:\n"
            '\t\treturn _ss_label("controls_label")\n'
            "var snap_mode_label: Label:\n"
            "\tget:\n"
            '\t\treturn _ss_label("rotation_step_label")',
            "IR labels")

    t = sub(t, "\t\tif InputManager.using_gamepad:", "\t\tif _ss_gamepad():",
            "IR using_gamepad")

    # Control prompts must show this player's own glyphs.
    t = sub_all(t, "InputManager.get_action_key_name(", "_ss_key_name(",
                "IR per-player glyphs", expect=3)

    # Whoever starts a craft owns that bench's progress bar.
    t = sub(t,
            '\t\t\tif last_collider.has_method("start_crafting") and not last_collider.is_crafting:\n'
            "\t\t\t\tlast_collider.start_crafting()",
            '\t\t\tif last_collider.has_method("start_crafting") and not last_collider.is_crafting:\n'
            "\t\t\t\t_ss_claim(last_collider)\n"
            "\t\t\t\tlast_collider.start_crafting()",
            "IR claim crafting")

    t = sub(t,
            '\t\t\tif last_collider.has_method("interact"):\n'
            "\t\t\t\tlast_collider.interact()",
            '\t\t\tif last_collider.has_method("interact"):\n'
            "\t\t\t\t_ss_claim(last_collider)\n"
            "\t\t\t\tlast_collider.interact()",
            "IR claim terminal")

    t = sub(t,
            '\t\telif last_collider.has_method("interact"):\n'
            "\t\t\tlast_collider.interact()",
            '\t\telif last_collider.has_method("interact"):\n'
            "\t\t\t_ss_claim(last_collider)\n"
            "\t\t\tlast_collider.interact()",
            "IR claim button")

    t = sub(t, "extends RayCast3D\n", "extends RayCast3D\n" + IR_HEADER, "IR header")
    return t


def route_actions(t, tag):
    """Send the remaining per-player action reads through the router."""
    pairs = [
        ("Input.is_action_just_pressed(", "_ss_jp("),
        ("Input.is_action_just_released(", "_ss_jr("),
        ("Input.is_action_pressed(", "_ss_p("),
    ]
    for old, new in pairs:
        if old in t:
            t = t.replace(old, new)
    return t


def patch_bench(t):
    """Route a workbench's craft timer to the player actually using it."""
    t = sub_all(t,
                'var ui = get_tree().get_first_node_in_group("WorkbenchProgress")',
                "var ui = _ss_progress_bar()",
                "bench progress lookup", expect=2)
    return t + BENCH_HELPER


PATCHES = {
    "scripts/player_controller.gd": patch_player_controller,
    "scripts/main_camera.gd": patch_main_camera,
    "scripts/interact_ray.gd": patch_interact_ray,
    "scripts/workbench.gd": patch_bench,
    "scripts/manual_cash_workbench.gd": patch_bench,
    "scripts/manual_pinata_workbench.gd": patch_bench,
    "scripts/anomaly_workbench.gd": patch_bench,
}

# --------------------------------------------------------------------- build

MOD_SCRIPTS = ("ss_input.gd", "ss_core.gd")


def decompile(game):
    """Recover GDScript sources from the player's own copy of the game."""
    marker = os.path.join(REC, "scripts", "player_controller.gd")

    if os.path.isfile(marker):
        info("already decompiled, reusing build/recovered")
        return

    step("Decompiling your copy of the game (takes a minute)")
    os.makedirs(REC, exist_ok=True)
    run_gdre(
        ["--recover=" + os.path.join(game, "projectpitt.pck"), "--output=" + REC],
        "Decompile",
    )

    if not os.path.isfile(marker):
        raise SystemExit("Decompile did not produce the expected sources.")

    info("done")


def apply_patches(dev_test):
    step("Patching game scripts")
    if os.path.isdir(WORK):
        shutil.rmtree(WORK)
    os.makedirs(WORK)

    produced = []

    for rel, fn in PATCHES.items():
        src = os.path.join(REC, rel)
        if not os.path.isfile(src):
            raise SystemExit(f"Missing decompiled file: {rel}")

        with open(src, "r", encoding="utf-8") as f:
            text = f.read()

        text = fn(text)

        dst = os.path.join(WORK, os.path.basename(rel))
        with open(dst, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)

        produced.append((dst, "res://" + rel.replace(".gd", ".gdc")))
        info(rel)

    # The mod is started from a tiny existing autoload, which avoids having to
    # binary-patch project.binary just to register one.
    boot_src = os.path.join(REC, "scripts/impact_audio.gd")
    with open(boot_src, "r", encoding="utf-8") as f:
        boot = f.read()

    if "_ready" in boot:
        raise SystemExit("impact_audio.gd already defines _ready; bootstrap needs updating.")

    code = BOOTSTRAP
    if dev_test:
        code = code.replace(
            '\tget_tree().root.call_deferred("add_child", n)',
            '\tget_tree().root.call_deferred("add_child", n)\n'
            '\tvar ts = load("res://scripts/splitscreen/ss_test.gd")\n\n'
            "\tif ts != null:\n"
            '\t\tget_tree().root.call_deferred("add_child", ts.new())',
        )

    boot_dst = os.path.join(WORK, "impact_audio.gd")
    with open(boot_dst, "w", encoding="utf-8", newline="\n") as f:
        f.write(boot.rstrip("\n") + "\n" + code)

    produced.append((boot_dst, "res://scripts/impact_audio.gdc"))
    info("scripts/impact_audio.gd (bootstrap)")

    names = list(MOD_SCRIPTS)
    for name in names:
        shutil.copy(os.path.join(SRC, name), os.path.join(WORK, name))
        produced.append((os.path.join(WORK, name),
                         "res://scripts/splitscreen/" + name.replace(".gd", ".gdc")))
        info("src/" + name)

    if dev_test:
        shutil.copy(os.path.join(ROOT, "tools", "ss_test.gd"),
                    os.path.join(WORK, "ss_test.gd"))
        produced.append((os.path.join(WORK, "ss_test.gd"),
                         "res://scripts/splitscreen/ss_test.gdc"))
        names.append("ss_test.gd")
        info("tools/ss_test.gd (dev harness)")

    return produced, names


def compile_scripts(produced):
    step("Compiling to Godot bytecode")
    args = ["--compile=" + p for p, _ in produced]
    args += ["--bytecode=" + BYTECODE, "--output=" + WORK]
    blob = run_gdre(args, "Compile")

    if "error" in blob.lower():
        print(blob[-3000:])
        raise SystemExit("Compile reported errors.")

    info("ok")


def write_remaps(names):
    """So load("res://.../foo.gd") resolves to the compiled foo.gdc."""
    remaps = []
    for name in names:
        stem = name[:-3]
        path = os.path.join(WORK, stem + ".gd.remap")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write('[remap]\n\npath="res://scripts/splitscreen/%s.gdc"\n' % stem)
        remaps.append((path, "res://scripts/splitscreen/%s.gd.remap" % stem))
    return remaps


def assemble(game, produced, remaps):
    step("Building the modded copy")
    os.makedirs(OUT, exist_ok=True)

    args = ["--pck-patch=" + os.path.join(game, "projectpitt.pck")]
    for path, dest in produced:
        args.append("--patch-file=%s=%s" % (path[:-3] + ".gdc", dest))
    for path, dest in remaps:
        args.append("--patch-file=%s=%s" % (path, dest))
    args.append("--output=" + os.path.join(OUT, "projectpitt.pck"))

    run_gdre(args, "PCK patch")

    if not os.path.isfile(os.path.join(OUT, "projectpitt.pck")):
        raise SystemExit("Patched PCK was not produced.")

    for name in GAME_FILES:
        src = os.path.join(game, name)
        if os.path.isfile(src):
            shutil.copy(src, os.path.join(OUT, name))
        elif name == "projectpitt.exe":
            raise SystemExit("projectpitt.exe not found next to the PCK.")

    with open(os.path.join(OUT, "steam_appid.txt"), "w", encoding="utf-8") as f:
        f.write(STEAM_APP_ID + "\n")

    ingame = os.path.join(ROOT, "docs", "ingame-README.txt")
    if os.path.isfile(ingame):
        shutil.copy(ingame, os.path.join(OUT, "README.txt"))

    info("done")


def main():
    ap = argparse.ArgumentParser(description="Build the Project P.I.T.T split-screen mod.")
    ap.add_argument("--game", help="Path to your Project P.I.T.T folder")
    ap.add_argument("--clean", action="store_true", help="Discard build/ and start over")
    ap.add_argument("--dev-test", action="store_true",
                    help="Include the diagnostic harness (boots straight into the level)")
    a = ap.parse_args()

    if a.clean and os.path.isdir(BUILD):
        shutil.rmtree(BUILD)

    game = find_game(a.game)
    print("Project P.I.T.T: " + game)

    ensure_gdre()
    decompile(game)

    try:
        produced, names = apply_patches(a.dev_test)
    except PatchError as e:
        raise SystemExit(
            f"\nPatch failed: {e}\n"
            "This usually means the game updated and the patched lines moved.\n"
            "Please open an issue with your game version."
        )

    compile_scripts(produced)
    remaps = write_remaps(names)
    assemble(game, produced, remaps)

    print("\nBuilt: " + OUT)
    print("Run projectpitt.exe in that folder. Your Steam install is untouched.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
