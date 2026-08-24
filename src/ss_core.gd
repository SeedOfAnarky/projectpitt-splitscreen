extends Node

# Local split-screen for Project P.I.T.T.
#
# Player two is a duplicate of the real in-world player node, so it keeps every
# child the original has (audio players, raycasts, lights, the grab joint) and
# runs the game's own player and camera scripts. Both players are driven through
# per-player input routers rather than the global Input singleton.
#
# Rendering uses two SubViewports that share the root viewport's World3D. The
# real cameras stop being "current" and instead drive a mirror camera inside
# each half.

const INPUT_SCRIPT_PATH: = "res://scripts/splitscreen/ss_input.gd"

# Visual layer used for player two's body so each camera can hide its own
# avatar while still showing the other player.
const P2_BODY_LAYER_BIT: = 18
const P1_BODY_LAYER_BIT: = 1

# Player two starts exactly where player one is standing: that spot is known
# good ground. The two never collide (the player layer is not in the player
# collision mask), so they simply walk apart.
const SPAWN_SIDE_OFFSET: = 0.0

var enabled: bool = true
var active: bool = false

var p1: Node = null
var p2: Node = null
var p1_cam: Camera3D = null
var p2_cam: Camera3D = null

var p1_input = null
var p2_input = null

var layer_root: CanvasLayer = null
var left_view: SubViewport = null
var right_view: SubViewport = null
var left_cam: Camera3D = null
var right_cam: Camera3D = null

var hud1: CanvasLayer = null
var hud2: CanvasLayer = null
var hud_home: Node = null

var p1_mask: int = 0
var p2_mask: int = 0

# False = player one on the left. Survives toggling split-screen off and on.
var sides_swapped: bool = false

var views_box: Control = null
var container_a: SubViewportContainer = null
var container_b: SubViewportContainer = null

var _scan: float = 0.0
var _f8_was_down: bool = false
var _f9_was_down: bool = false
var _swapping: bool = false
var _log_done: bool = false


func _ready() -> void:
	name = "SplitScreen"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	set("process_physics_priority", -1000)
	_log("Split-screen module loaded. F8 toggles, F10 swaps sides.")


func _log(msg: String) -> void:
	print("[SplitScreen] ", msg)


func _process(delta: float) -> void:
	var f8: bool = Input.is_key_pressed(KEY_F8)

	if f8 and not _f8_was_down:
		set_split_enabled(not enabled)

	_f8_was_down = f8

	# F10, not F9: the game binds F9 to quick_load, so swapping on F9 also
	# reloaded the save mid-swap, which froze and crashed the game.
	var f9: bool = Input.is_key_pressed(KEY_F10)

	if f9 and not _f9_was_down:
		swap_sides()

	_f9_was_down = f9

	if active:
		if not is_instance_valid(p2) or not is_instance_valid(p1):
			_teardown()
		else:
			_layout_halves()
			_sync_cameras()
		return

	if not enabled:
		return

	_scan -= delta

	if _scan <= 0.0:
		_scan = 0.5
		_try_start()


func _physics_process(_delta: float) -> void:
	if p1_input != null:
		p1_input.poll()

	if p2_input != null:
		p2_input.poll()


# ---------------------------------------------------------------- activation

func _try_start() -> void:
	var players: = get_tree().get_nodes_in_group("player")

	if players.is_empty():
		return

	var host = players[0]

	if not (host is CharacterBody3D):
		return

	var cam = host.get_node_or_null("CameraPivot/MainCamera")

	if cam == null:
		return

	# Only run inside the real level, never on menus.
	if host.get_parent() == null:
		return

	p1 = host
	p1_cam = cam

	_spawn_second_player()

	if p2 == null:
		p1 = null
		p1_cam = null
		return

	_make_routers()
	_build_views()
	_split_hud()

	active = true
	_log("Active. Player two spawned.")


func _spawn_second_player() -> void:
	var parent: = p1.get_parent()
	var clone = p1.duplicate()

	if clone == null:
		return

	clone.name = "PlayerControllerP2"

	# Must be set before the node enters the tree: _ready() checks this to skip
	# save loading, resource warming and GameState.start_game(), none of which
	# may run a second time.
	clone.set("ss_is_clone", true)

	# The fail-safe volume respawns anything in the "player" group that enters
	# it and bills the player for it. Join the group only once we have settled
	# on a valid spot, so spawning never costs money or breaks the combo.
	clone.remove_from_group("player")

	parent.add_child(clone)

	p2 = clone
	p2_cam = clone.get_node_or_null("CameraPivot/MainCamera")

	if p2_cam == null:
		clone.queue_free()
		p2 = null
		return

	# The torch code grabs the first node in this group; leave it to player one.
	if p2_cam.is_in_group("main_camera"):
		p2_cam.remove_from_group("main_camera")

	# Stand player two beside player one.
	var xf: Transform3D = p1.global_transform
	clone.global_position = xf.origin + xf.basis.x * SPAWN_SIDE_OFFSET

	_retag_body_visuals(clone)
	_settle_second_player(clone)


# Re-assert the spawn point after physics has ticked, then join the "player"
# group so the fail-safe volume never sees the clone mid-placement.
func _settle_second_player(clone: Node) -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame

	if not is_instance_valid(clone) or not is_instance_valid(p1):
		return

	clone.global_position = p1.global_position

	if not clone.is_in_group("player"):
		clone.add_to_group("player")

	_log("P2 settled at " + str(clone.global_position))


# Move player two's avatar meshes onto their own visual layer so the two
# cameras can each hide their own body but see the other player.
func _retag_body_visuals(root: Node) -> void:
	var own_bit: int = 1 << P1_BODY_LAYER_BIT
	var new_bit: int = 1 << P2_BODY_LAYER_BIT

	for node in _walk(root):
		if node is VisualInstance3D:
			var l: int = node.layers

			if (l & own_bit) != 0:
				node.layers = (l & ~own_bit) | new_bit


func _walk(node: Node, out: Array = []) -> Array:
	out.append(node)

	for c in node.get_children():
		_walk(c, out)

	return out


# ------------------------------------------------------------------- routers

func _make_routers() -> void:
	var script = load(INPUT_SCRIPT_PATH)

	if script == null:
		_log("ERROR: input router script missing.")
		return

	p1_input = script.new()
	p2_input = script.new()

	var pads: = Input.get_connected_joypads()

	if pads.size() >= 2:
		p1_input.setup(false, pads[0])
		p2_input.setup(false, pads[1])
		_log("Devices: P1 pad %d, P2 pad %d" % [pads[0], pads[1]])
	elif pads.size() == 1:
		p1_input.setup(true, -1)
		p1_input.uses_mouse = true
		p2_input.setup(false, pads[0])
		_log("Devices: P1 keyboard+mouse, P2 pad %d" % pads[0])
	else:
		p1_input.setup(true, -1)
		p1_input.uses_mouse = true
		p2_input.setup(true, -1)
		p2_input.override_map = _keyboard_profile()
		_log("Devices: P1 keyboard+mouse, P2 secondary keyboard layout")

	_attach(p1, p1_input)
	_attach(p2, p2_input)


func _attach(player: Node, router) -> void:
	for node in _walk(player):
		if node.get_script() != null:
			node.set("ss_input", router)


func _key(code: int) -> InputEventKey:
	var ev: = InputEventKey.new()
	ev.physical_keycode = code
	return ev


# Fallback bindings so a second player can join on the same keyboard.
func _keyboard_profile() -> Dictionary:
	return {
		&"up": [_key(KEY_UP)],
		&"down": [_key(KEY_DOWN)],
		&"left": [_key(KEY_LEFT)],
		&"right": [_key(KEY_RIGHT)],
		&"ss_look_up": [_key(KEY_I)],
		&"ss_look_down": [_key(KEY_K)],
		&"ss_look_left": [_key(KEY_J)],
		&"ss_look_right": [_key(KEY_L)],
		&"jump": [_key(KEY_ENTER)],
		# Not Shift: player one already sprints with it on the same keyboard.
		&"sprint": [_key(KEY_KP_0)],
		&"crouch": [_key(KEY_SLASH)],
		&"interact": [_key(KEY_QUOTELEFT)],
		&"equip": [_key(KEY_BRACKETLEFT)],
		&"lMouse": [_key(KEY_PERIOD)],
		&"rMouse": [_key(KEY_COMMA)],
		&"mMouse": [_key(KEY_SEMICOLON)],
		&"action": [_key(KEY_BRACKETRIGHT)],
		&"rotate": [_key(KEY_P)],
		&"reset": [_key(KEY_O)],
		&"torch": [_key(KEY_U)],
		&"scroll_up": [_key(KEY_EQUAL)],
		&"scroll_down": [_key(KEY_MINUS)],
	}


# ----------------------------------------------------------------- rendering

func _build_views() -> void:
	var root: = get_tree().root
	var shared: World3D = root.world_3d

	p1_mask = p1_cam.cull_mask
	p1_mask = p1_mask | (1 << P2_BODY_LAYER_BIT)
	p1_mask = p1_mask & ~(1 << P1_BODY_LAYER_BIT)

	p2_mask = p2_cam.cull_mask
	p2_mask = p2_mask | (1 << P1_BODY_LAYER_BIT)
	p2_mask = p2_mask & ~(1 << P2_BODY_LAYER_BIT)

	layer_root = CanvasLayer.new()
	layer_root.name = "SplitScreenViews"
	layer_root.layer = -100
	root.add_child(layer_root)

	# A plain Control, deliberately not a Container. Containers re-sort their
	# children, which reassigns the SubViewport sizes and reallocates both
	# render targets; doing that to swap sides froze and crashed the game. The
	# halves are positioned by hand instead, so a swap only moves them.
	var box: = Control.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_root.add_child(box)

	var pair_l: = _make_half(box, true)
	var pair_r: = _make_half(box, false)

	left_view = pair_l[0]
	left_cam = pair_l[1]
	container_a = pair_l[2]
	right_view = pair_r[0]
	right_cam = pair_r[1]
	container_b = pair_r[2]
	views_box = box
	_apply_side_order()

	left_view.world_3d = shared
	right_view.world_3d = shared

	# Keep 3D audio anchored to player one's view.
	left_view.audio_listener_enable_3d = true

	# The real cameras stop rendering; the mirrors take over.
	p1_cam.current = false
	p2_cam.current = false
	left_cam.current = true
	right_cam.current = true

	_sync_cameras()


func _make_half(box: Control, is_left: bool) -> Array:
	var container: = SubViewportContainer.new()
	container.name = "HalfLeft" if is_left else "HalfRight"
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(container)

	var view: = SubViewport.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.handle_input_locally = false
	view.own_world_3d = false
	view.transparent_bg = false
	container.add_child(view)

	var cam: = Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.add_child(cam)

	return [view, cam, container]


func _sync_cameras() -> void:
	_copy_camera(p1_cam, left_cam, p1_mask)
	_copy_camera(p2_cam, right_cam, p2_mask)


func _copy_camera(src: Camera3D, dst: Camera3D, mask: int) -> void:
	if not is_instance_valid(src) or not is_instance_valid(dst):
		return

	# Use the interpolated transform so the view matches the interpolated world.
	dst.global_transform = src.get_global_transform_interpolated()
	dst.fov = src.fov
	dst.near = src.near
	dst.far = src.far
	dst.h_offset = src.h_offset
	dst.v_offset = src.v_offset
	dst.keep_aspect = src.keep_aspect
	dst.cull_mask = mask
	dst.environment = src.environment
	dst.attributes = src.attributes


# ----------------------------------------------------------------------- HUD

func _split_hud() -> void:
	var huds: = get_tree().get_nodes_in_group("HUD")

	if huds.is_empty():
		return

	var hud = huds[0]

	if not (hud is CanvasLayer):
		return

	hud1 = hud
	hud_home = hud.get_parent()

	# Player two gets a static copy: crosshair and the per-player labels the
	# interact ray and camera drive, without the shared score readouts.
	var copy = hud.duplicate()
	copy.name = "HUD_P2"
	copy.set_script(null)

	if copy.is_in_group("HUD"):
		copy.remove_from_group("HUD")

	for child in _walk(copy):
		if child.is_in_group("HUD"):
			child.remove_from_group("HUD")

	# TextureProgressBar stays visible: it is the craft timer, and the bench
	# scripts point it at whichever player is actually using the bench.
	for hidden in ["Money", "ComboBar", "ComboResult", "GamblingResult",
			"IntroLabel", "DeathLabel", "NotificationLabel"]:
		var n = copy.get_node_or_null(hidden)

		if n != null:
			n.visible = false

	hud_home.remove_child(hud1)
	left_view.add_child(hud1)

	right_view.add_child(copy)
	hud2 = copy

	# Point each player's scripts at its own labels and indicators.
	#
	# Player one needs this just as much as player two: its scripts reach the
	# HUD through relative paths like "../../../../HUD/PlayerHUD/...", and
	# moving the HUD into a SubViewport above leaves those paths dangling, so
	# player one's interact tooltips silently stop resolving.
	for node in _walk(p1):
		if node.get_script() != null:
			node.set("ss_hud_root", hud1)

	for node in _walk(p2):
		if node.get_script() != null:
			node.set("ss_hud_root", hud2)


# --------------------------------------------------------------- hotkeys

func set_split_enabled(value: bool) -> void:
	if enabled == value:
		return

	enabled = value

	if active and not enabled:
		_teardown()
	elif enabled:
		_scan = 0.0

	_log("Split-screen " + ("enabled" if enabled else "disabled"))


# Swap which half of the screen each player occupies. The two halves are
# siblings in an HBoxContainer, so reordering them carries each player's
# viewport and HUD across together.
func swap_sides() -> void:
	if _swapping or not active:
		return

	_swap_sides_safely()


# Moving the halves while the two viewports are mid-render crashes the game.
# Pausing the tree first fixes it, so the swap freezes the game, stops both
# SubViewports drawing, moves them on a clean frame boundary, then restores
# rendering and the previous pause state.
func _swap_sides_safely() -> void:
	_swapping = true

	var was_paused: bool = get_tree().paused
	get_tree().paused = true

	# Let the frame that is already in flight finish.
	await get_tree().process_frame

	var l_mode = left_view.render_target_update_mode if is_instance_valid(left_view) else null
	var r_mode = right_view.render_target_update_mode if is_instance_valid(right_view) else null

	if is_instance_valid(left_view):
		left_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

	if is_instance_valid(right_view):
		right_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

	await get_tree().process_frame

	sides_swapped = not sides_swapped
	_layout_halves()

	await get_tree().process_frame

	# Always restore rendering, even if something above went sideways.
	if is_instance_valid(left_view) and l_mode != null:
		left_view.render_target_update_mode = l_mode

	if is_instance_valid(right_view) and r_mode != null:
		right_view.render_target_update_mode = r_mode

	await get_tree().process_frame

	if not was_paused:
		get_tree().paused = false

	_swapping = false
	_log("Left half is now " + ("player two" if sides_swapped else "player one"))


func _apply_side_order() -> void:
	_layout_halves()


# Lay the two halves out by hand. Both are given identical sizes, so swapping
# sides only changes their positions and never resizes a SubViewport. Called
# every frame, but only writes when a value actually changed, so it also picks
# up window resizes for free.
func _layout_halves() -> void:
	if not is_instance_valid(views_box):
		return

	if not is_instance_valid(container_a) or not is_instance_valid(container_b):
		return

	var full: Vector2 = views_box.size

	if full.x < 2.0 or full.y < 1.0:
		return

	var half: = Vector2(floorf(full.x * 0.5), full.y)
	var at_left: = Vector2.ZERO
	var at_right: = Vector2(full.x - half.x, 0.0)

	_place(container_a, at_right if sides_swapped else at_left, half)
	_place(container_b, at_left if sides_swapped else at_right, half)


func _place(c: Control, pos: Vector2, size: Vector2) -> void:
	if c.size != size:
		c.size = size

	if c.position != pos:
		c.position = pos


# ------------------------------------------------------------------ teardown

func _teardown() -> void:
	_log("Deactivating.")

	if is_instance_valid(hud1) and is_instance_valid(hud_home):
		if hud1.get_parent() != null:
			hud1.get_parent().remove_child(hud1)

		hud_home.add_child(hud1)

	if is_instance_valid(hud2):
		hud2.queue_free()

	if is_instance_valid(layer_root):
		layer_root.queue_free()

	if is_instance_valid(p2):
		p2.queue_free()

	if is_instance_valid(p1_cam):
		p1_cam.current = true

	if is_instance_valid(p1):
		_attach(p1, null)

	p1 = null
	p2 = null
	p1_cam = null
	p2_cam = null
	p1_input = null
	p2_input = null
	hud1 = null
	hud2 = null
	layer_root = null
	left_view = null
	right_view = null
	left_cam = null
	right_cam = null
	views_box = null
	container_a = null
	container_b = null
	active = false
	_scan = 1.0
