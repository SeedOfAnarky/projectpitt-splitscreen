extends RefCounted

# Per-player input router for the split-screen mod.
#
# The game normally asks the global Input singleton whether an action is down.
# That is fine for one player but cannot serve two, because the global state is
# shared. This router evaluates the game's own InputMap actions against a single
# physical device set instead, so each player gets an independent answer while
# still honouring whatever the player rebound in the options menu.

const DEADZONE: = 0.2

var is_kbm: bool = true
var joy_device: int = -1

# Only the primary keyboard player steers with the mouse; a second
# keyboard player looks with keys instead.
var uses_mouse: bool = false

# When set, every action reads as released. Kept as a safety valve for
# temporarily muting a player without detaching the router.
var suspended: bool = false

# When non-empty, these action -> Array[InputEvent] bindings replace the
# project's InputMap for this player. Used to give a second keyboard-only
# player its own keys (arrows / IJKL) without disturbing player one.
var override_map: Dictionary = {}

var _cur: Dictionary = {}
var _prev: Dictionary = {}
var _last_poll_frame: int = -1


func setup(kbm: bool, device: int) -> void:
	is_kbm = kbm
	joy_device = device


func using_gamepad() -> bool:
	return not is_kbm


# Does a real, incoming InputEvent belong to this player?
# Runtime events carry a true device id, unlike the InputMap templates.
func owns_event(ev: InputEvent) -> bool:
	if suspended:
		return false

	if ev is InputEventKey:
		if not is_kbm:
			return false

		# Two keyboard players share one keyboard, so the secondary profile
		# only claims the keys it was actually given.
		if not override_map.is_empty():
			return _key_in_override(ev)

		return true

	if ev is InputEventMouseButton or ev is InputEventMouseMotion:
		return is_kbm and uses_mouse

	if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
		return joy_device >= 0 and ev.device == joy_device

	return false


func _key_in_override(ev: InputEventKey) -> bool:
	for action in override_map.keys():
		for cand in override_map[action]:
			if cand is InputEventKey and cand.physical_keycode == ev.physical_keycode:
				return true

	return false


# Evaluate one InputMap template event against THIS player's device.
# The template's own device field is ignored (it is normally -1 = "any").
func _eval(ev: InputEvent) -> bool:
	if ev is InputEventKey:
		if not is_kbm:
			return false

		if ev.physical_keycode != 0:
			return Input.is_physical_key_pressed(ev.physical_keycode)

		if ev.keycode != 0:
			return Input.is_key_pressed(ev.keycode)

		return false

	if ev is InputEventMouseButton:
		if not is_kbm:
			return false

		# Wheel "buttons" are momentary and never report as held.
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP or ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			return false

		return Input.is_mouse_button_pressed(ev.button_index)

	if ev is InputEventJoypadButton:
		if joy_device < 0:
			return false

		return Input.is_joy_button_pressed(joy_device, ev.button_index)

	if ev is InputEventJoypadMotion:
		if joy_device < 0:
			return false

		var v: float = Input.get_joy_axis(joy_device, ev.axis)
		var want: float = ev.axis_value

		if want >= 0.0:
			return v >= maxf(DEADZONE, want * 0.5)

		return v <= minf( - DEADZONE, want * 0.5)

	return false


# Latch the state of every action once per physics frame so that
# just_pressed / just_released stay stable for all readers in that frame.
# Guarded by the frame counter so extra defensive calls are free.
func poll() -> void:
	if suspended:
		_prev.clear()
		_cur.clear()
		return

	var frame: int = Engine.get_physics_frames()

	if frame == _last_poll_frame:
		return

	_last_poll_frame = frame
	_prev = _cur.duplicate()
	_cur.clear()

	if not override_map.is_empty():
		for action in override_map.keys():
			var hit: bool = false

			for ev in override_map[action]:
				if _eval(ev):
					hit = true
					break

			_cur[action] = hit

		return

	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue

		var down: bool = false

		for ev in InputMap.action_get_events(action):
			if _eval(ev):
				down = true
				break

		_cur[action] = down


func pressed(action: StringName) -> bool:
	if suspended:
		return false

	return _cur.get(action, false)


func just_pressed(action: StringName) -> bool:
	if suspended:
		return false

	return _cur.get(action, false) and not _prev.get(action, false)


func just_released(action: StringName) -> bool:
	if suspended:
		return false

	return _prev.get(action, false) and not _cur.get(action, false)


func axis(neg: StringName, pos: StringName) -> float:
	var a: float = 1.0 if pressed(pos) else 0.0
	var b: float = 1.0 if pressed(neg) else 0.0
	return a - b


# Mirrors Input.get_vector() for this player, including analog stick reads.
func vector(neg_x: StringName, pos_x: StringName, neg_y: StringName, pos_y: StringName) -> Vector2:
	var v: = Vector2(axis(neg_x, pos_x), axis(neg_y, pos_y))

	if not is_kbm and joy_device >= 0:
		var stick: = Vector2(
			Input.get_joy_axis(joy_device, JOY_AXIS_LEFT_X),
			Input.get_joy_axis(joy_device, JOY_AXIS_LEFT_Y)
		)

		if stick.length() > DEADZONE:
			v = stick

	if v.length() > 1.0:
		v = v.normalized()

	return v


func right_stick() -> Vector2:
	if joy_device < 0:
		return Vector2.ZERO

	return Vector2(
		Input.get_joy_axis(joy_device, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(joy_device, JOY_AXIS_RIGHT_Y)
	)


# Look input for this player: right stick on a pad, or the dedicated
# ss_look_* keys when this player is on the secondary keyboard profile.
func look_vector() -> Vector2:
	if joy_device >= 0:
		return right_stick()

	return Vector2(
		axis(&"ss_look_left", &"ss_look_right"),
		axis(&"ss_look_up", &"ss_look_down")
	)
