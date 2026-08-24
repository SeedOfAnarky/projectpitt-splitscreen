extends Node

# Test-build only. Boots straight into the level and writes a report so the
# split-screen path can be exercised without clicking through the menus.

var t: float = 0.0
var jumped: bool = false
var reported: bool = false
var lines: Array = []
var _last_sample: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_say("test harness ready")


func _say(s: String) -> void:
	lines.append(s)
	print("[SSTest] ", s)


func _process(delta: float) -> void:
	t += delta

	if not jumped and t > 3.0:
		jumped = true
		_say("loading world.tscn")
		var err = get_tree().change_scene_to_file("res://scenes/world.tscn")
		_say("change_scene err=" + str(err))

	# Sample player two's position over time to see if something relocates it.
	if jumped and int(t) != _last_sample and int(t) >= 5:
		_last_sample = int(t)
		var ss = get_tree().root.get_node_or_null("SplitScreen")

		if ss != null and ss.p2 != null:
			_say("t=%d p2=%s p1=%s" % [int(t), str(ss.p2.global_position), str(ss.p1.global_position)])

	if not reported and t > 14.0:
		reported = true
		_report()


func _find_bench(node: Node):
	if node == null:
		return null

	if node.has_method("_ss_progress_bar"):
		return node

	for c in node.get_children():
		var hit = _find_bench(c)

		if hit != null:
			return hit

	return null


func _report() -> void:
	var ss = get_tree().root.get_node_or_null("SplitScreen")
	_say("core node found=" + str(ss != null))

	if ss != null:
		_say("active=" + str(ss.active))
		_say("p1=" + str(ss.p1))
		_say("p2=" + str(ss.p2))
		_say("p1_input=" + str(ss.p1_input))
		_say("p2_input=" + str(ss.p2_input))
		_say("left_view=" + str(ss.left_view))
		_say("right_view=" + str(ss.right_view))
		_say("p1_mask=" + str(ss.p1_mask) + " p2_mask=" + str(ss.p2_mask))

		if ss.p1 != null and ss.p2 != null:
			_say("p1_pos=" + str(ss.p1.global_position))
			_say("p2_pos=" + str(ss.p2.global_position))
			_say("p2_has_router=" + str(ss.p2.get("ss_input") != null))
			_say("p2_is_clone=" + str(ss.p2.get("ss_is_clone")))
			var cam = ss.p2.get_node_or_null("CameraPivot/MainCamera")
			_say("p2_cam_router=" + str(cam != null and cam.get("ss_input") != null))
			_say("p2_hud_root=" + str(cam.get("ss_hud_root") if cam != null else "n/a"))
			var ray = ss.p2.get_node_or_null("CameraPivot/MainCamera/InteractRay")
			_say("p2_ray_router=" + str(ray != null and ray.get("ss_input") != null))
			_say("p2_interact_label=" + str(ray.get("interact_label") if ray != null else "n/a"))

	# Exercise the F9 side swap.
	if ss != null and ss.container_a != null:
		var size_before = ss.container_a.size
		var vsize_before = ss.left_view.size
		_say("before: A.pos=" + str(ss.container_a.position) + " B.pos=" + str(ss.container_b.position) \
			+ " A.size=" + str(size_before))

		var paused_before = get_tree().paused
		ss.swap_sides()

		# The swap now pauses, waits for clean frames, then restores.
		for i in range(10):
			await get_tree().process_frame

		_say("swap1:  A.pos=" + str(ss.container_a.position) + " B.pos=" + str(ss.container_b.position) \
			+ " A.size=" + str(ss.container_a.size))
		_say("size unchanged=" + str(ss.container_a.size == size_before) \
			+ " subviewport unchanged=" + str(ss.left_view.size == vsize_before))
		_say("pause restored=" + str(get_tree().paused == paused_before) \
			+ " swapping flag cleared=" + str(not ss._swapping))
		_say("render modes restored: L=" + str(ss.left_view.render_target_update_mode) \
			+ " R=" + str(ss.right_view.render_target_update_mode))

		ss.swap_sides()

		for i in range(10):
			await get_tree().process_frame

		_say("swap2:  A.pos=" + str(ss.container_a.position) + " B.pos=" + str(ss.container_b.position))
	else:
		_say("NO CONTAINERS")

	# Regression: player one's tooltips must still resolve after the HUD is
	# moved into a SubViewport. These were silently returning null.
	if ss != null and ss.p1 != null:
		var r1 = ss.p1.get_node_or_null("CameraPivot/MainCamera/InteractRay")
		var c1 = ss.p1.get_node_or_null("CameraPivot/MainCamera")
		var r2 = ss.p2.get_node_or_null("CameraPivot/MainCamera/InteractRay")

		if r1 != null:
			_say("P1 hud_root=" + str(r1.get("ss_hud_root")))
			_say("P1 interact_label=" + str(r1.get("interact_label")))
			_say("P1 controls_label=" + str(r1.get("controls_label")))

			# Regression: player two picking up a pad flips InputManager's
			# global flag. Player one's prompts must stay on keyboard glyphs.
			var was = InputManager.using_gamepad
			InputManager.using_gamepad = true
			_say("with global gamepad flag ON:")
			_say("  global glyph for interact=" + InputManager.get_action_key_name("interact"))
			_say("  P1 glyph for interact=" + str(r1.call("_ss_key_name", "interact")))

			if r2 != null:
				_say("  P2 glyph for interact=" + str(r2.call("_ss_key_name", "interact")))

			InputManager.using_gamepad = was

		if c1 != null:
			_say("P1 snap_indicator=" + str(c1.get("snap_mode_panel_indicator")))

		if r2 != null:
			_say("P2 interact_label=" + str(r2.get("interact_label")))

	# Craft timer must exist on both halves and be routable per player.
	if ss != null and ss.hud2 != null:
		var bar2 = ss.hud2.get_node_or_null("TextureProgressBar")
		_say("P2 craft bar present=" + str(bar2 != null) + " visible=" + str(bar2.visible if bar2 != null else "n/a"))

	var bench = _find_bench(get_tree().current_scene)

	if bench != null:
		_say("bench=" + bench.name)

		# Drive the real path: each player's own interact ray claims the bench,
		# exactly as it does when that player starts crafting.
		var ray2 = ss.p2.get_node_or_null("CameraPivot/MainCamera/InteractRay")
		var ray1 = ss.p1.get_node_or_null("CameraPivot/MainCamera/InteractRay")

		if ray2 != null and ray2.has_method("_ss_claim"):
			bench.set("ss_user_hud", null)
			ray2.call("_ss_claim", bench)
			var b2 = bench.call("_ss_progress_bar")
			_say("P2 ray claims -> hud=" + str(bench.get("ss_user_hud")) \
				+ " bar under=" + str(b2.get_parent().name if b2 != null else "null"))
		else:
			_say("P2 RAY HAS NO _ss_claim")

		if ray1 != null and ray1.has_method("_ss_claim"):
			ray1.call("_ss_claim", bench)
			var b1 = bench.call("_ss_progress_bar")
			_say("P1 ray claims -> hud=" + str(bench.get("ss_user_hud")) \
				+ " bar under=" + str(b1.get_parent().name if b1 != null else "null"))
	else:
		_say("no bench found in scene")

	var players = get_tree().get_nodes_in_group("player")
	_say("players in group=" + str(players.size()))

	var f = FileAccess.open("user://ss_diag.log", FileAccess.WRITE)

	if f:
		for l in lines:
			f.store_line(l)

		f.close()

	_say("report written")
	get_tree().quit()
