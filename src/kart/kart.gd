extends CharacterBody3D

# ==============================================================================
# CONFIGURATION
# ==============================================================================

@export_node_path("Path3D") var track_path: NodePath = NodePath("../Pista")

@export_range(0.0, 1.0, 0.05) var ai_terrain_forgiveness: float = 0.35
@export var ai_rubberband_max_gap: float = 0.2
@export var is_player: bool = false
@export var grid_slot: int = 0
## Character + kart shown on this kart (see res://pilotos/).
@export var piloto_def: PilotoDef = preload("res://pilotos/pingu.tres")
## Minimum speed (m/s) at which hitting a wall plays the "golpe" reaction.
@export var golpe_min_speed: float = 8.0

@export var ai_catchup_accel_mult: float = 1.5    # Extra corner-exit acceleration when behind


@export var target_laps: int = 5
@export_file("*.tscn") var main_menu_scene: String = "res://interfaz/menus/main_menu.tscn"

@export var max_speed: float = 34.0
@export var acceleration: float = 28.0
@export var brake_decel: float = 38.0
@export var reverse_max_speed: float = 10.0
@export var reverse_acceleration: float = 16.0
@export var steer_speed: float = 2.15
@export var gravity: float = 24.0

# ==============================================================================
# SIGNALS
# ==============================================================================

signal lap_completed(lap_count: int)
signal checkpoint_passed(checkpoint_index: int)

# ==============================================================================
# SHARED RACE STATE (Across player & AI karts in the scene)
# ==============================================================================

static var _shared_race_ended: bool = false
static var _shared_finish_counter: int = 0

# ==============================================================================
# REFERENCES
# ==============================================================================

var _track: Node = null

var _chase_cam: Camera3D = null
var _overview_cam: Camera3D = null
var _hud_label: Label = null

# ==============================================================================
# PHYSICS
# ==============================================================================

var _horizontal_vel: Vector3 = Vector3.ZERO

var _boost_timer: float = 0.0
var _active_boost_mult: float = 1.0

# ==============================================================================
# LAP TRACKING
# ==============================================================================

var _checkpoints_hit: Dictionary = {}
var _next_checkpoint_index: int = 0
var _lap_count: int = 0

var _kart_finished: bool = false
var _race_finished: bool = false
var _finish_place: int = 0
var _finish_panel: Control = null
var _finish_label: Label = null

# ==============================================================================
# EXIT CONFIRMATION UI
# ==============================================================================

var _exit_panel: Control = null
var _exit_confirm_open: bool = false
var _esc_was_pressed: bool = false

# ==============================================================================
# INPUT
# ==============================================================================

var _c_was_pressed: bool = false
var _r_was_pressed: bool = false
var _looking_back: bool = false

# ==============================================================================
# VISUALS (character + kart model, see res://pilotos/piloto.gd)
# ==============================================================================

var _piloto: Piloto = null
var _golpe_cooldown: float = 0.0

# ==============================================================================
# AI CONTROL
# ==============================================================================

var ai_steer: float = 0.0
var ai_drive: float = 0.0

var _ai_control_enabled: bool = false
var _tiempo_vigilado: float = 0.0
var _posicion_vigilada: Vector3 = Vector3.INF


# ==============================================================================
# READY
# ==============================================================================

func _ready() -> void:

	target_laps = Carrera.vueltas
	if is_player:
		add_to_group("player")
		piloto_def = Carrera.piloto
	else:
		add_to_group("ai_kart")

	floor_max_angle = deg_to_rad(45.0)
	floor_snap_length = 0.65

	_build_kart_visuals_and_collider()

	if is_player:
		_build_cameras_and_hud()

	call_deferred("_init_on_track")


# ==============================================================================
# TRACK INITIALIZATION
# ==============================================================================

func _init_on_track() -> void:

	_track = get_node_or_null(track_path)

	if _track == null:
		_track = get_tree().get_first_node_in_group("pista")

	if _track == null:
		push_error("Could not find RaceTrack.")
		return

	reset_to_start()


# ==============================================================================
# GRID OFFSET HELPER
# ==============================================================================

func _get_grid_offset(basis_ref: Basis) -> Vector3:

	# Stagger karts in 2 columns behind the start line so they don't overlap
	var col: int = 1 if (grid_slot % 2) == 1 else -1
	var row: int = grid_slot / 2

	var lateral_offset: Vector3 = basis_ref.x * (float(col) * 2.4)
	var backward_offset: Vector3 = basis_ref.z * (float(row) * 4.2)

	return lateral_offset + backward_offset + (Vector3.UP * 0.6)


# ==============================================================================
# RESET
# ==============================================================================

func reset_to_start() -> void:

	if _track:

		var t: Transform3D = _track.get_start_transform()

		global_transform = Transform3D(
			t.basis,
			t.origin + _get_grid_offset(t.basis)
		)

	velocity = Vector3.ZERO
	_horizontal_vel = Vector3.ZERO

	_boost_timer = 0.0
	_active_boost_mult = 1.0

	_checkpoints_hit.clear()
	_next_checkpoint_index = 0

	_lap_count = 0

	ai_steer = 0.0
	ai_drive = 0.0

	_c_was_pressed = false
	_r_was_pressed = false
	_esc_was_pressed = false

	_kart_finished = false
	_race_finished = false
	_finish_place = 0

	_set_exit_confirm_open(false)

	if _finish_panel:
		_finish_panel.hide()

	if _piloto:
		_piloto.volver_al_coche()


func reset_entire_race() -> void:
	_shared_race_ended = false
	_shared_finish_counter = 0

	reset_to_start()

	for ai_node: Node in get_tree().get_nodes_in_group("ai_kart"):
		if ai_node != self and ai_node.has_method("reset_to_start"):
			ai_node.reset_to_start()


func get_total_race_progress() -> float:
	if _track == null:
		return float(_lap_count)
	var p: float = float(_track.get_progress(global_position))
	# Behind the start line the track reports 0.9-1.0, but this lap has not started yet.
	if _next_checkpoint_index == 0 and p > 0.5:
		p -= 1.0
	return float(_lap_count) + p


func _get_ai_rubberband_multiplier() -> float:
	if not _ai_control_enabled or _track == null:
		return 1.0

	var player: Node = get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("get_total_race_progress"):
		return Carrera.ajustes_ia()["velocidad"]

	var player_total: float = float(player.get_total_race_progress())
	var my_total: float = get_total_race_progress()

	# Positive = AI is behind player; the bonus grows until a gap of ai_rubberband_max_gap laps.
	var ajustes: Dictionary = Carrera.ajustes_ia()
	var t: float = clampf((player_total - my_total) / maxf(ai_rubberband_max_gap, 0.001), 0.0, 1.0)
	return ajustes["velocidad"] * lerpf(1.0, ajustes["alcance"], t)


# ==============================================================================
# EXIT CONFIRMATION HELPERS
# ==============================================================================

func _set_exit_confirm_open(open: bool) -> void:
	_exit_confirm_open = open
	if _exit_panel:
		_exit_panel.visible = open


func _exit_to_main_menu() -> void:
	_shared_race_ended = false
	_shared_finish_counter = 0
	_exit_confirm_open = false
	if main_menu_scene.is_empty():
		push_error("Main menu scene path is empty on kart.")
		return
	if ResourceLoader.exists(main_menu_scene):
		get_tree().change_scene_to_file(main_menu_scene)
	else:
		push_error("Main menu scene not found: " + main_menu_scene)


# ==============================================================================
# PHYSICS PROCESS
# ==============================================================================

func _physics_process(delta: float) -> void:

	if is_player:
		var esc_down: bool = Input.is_key_pressed(KEY_ESCAPE)
		if esc_down and not _esc_was_pressed:
			if _exit_confirm_open:
				_set_exit_confirm_open(false)
			else:
				_set_exit_confirm_open(true)
		_esc_was_pressed = esc_down

		if _exit_confirm_open:
			if Input.is_key_pressed(KEY_Y) or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER):
				_exit_to_main_menu()
				return
			if Input.is_key_pressed(KEY_N):
				_set_exit_confirm_open(false)

	if is_player and _chase_cam and _overview_cam and not _exit_confirm_open:
		var c_down: bool = Input.is_key_pressed(KEY_C)

		if c_down and not _c_was_pressed:

			_chase_cam.current = not _chase_cam.current
			_overview_cam.current = not _chase_cam.current

		_c_was_pressed = c_down

		var want_look_back: bool = (
			Input.is_key_pressed(KEY_B) or Input.is_key_pressed(KEY_E)
		)
		if want_look_back != _looking_back:
			_set_look_back(want_look_back)

	if is_player:
		var r_down: bool = Input.is_key_pressed(KEY_R)

		if r_down and not _r_was_pressed:
			reset_entire_race()

		_r_was_pressed = r_down

	var info: Dictionary = {}

	var speed_mult: float = 1.0
	var grip_mult: float = 1.0

	if _track:

		info = _track.get_surface_info(global_position)

		speed_mult = float(info["base_speed_multiplier"])
		grip_mult = float(info["grip_multiplier"])

		if bool(info["on_slippery"]):
			speed_mult *= _track.slippery_speed_multiplier

		# Soften off-track and slippery surface penalties for AI karts
		if not is_player and ai_terrain_forgiveness > 0.0:
			speed_mult = lerpf(minf(speed_mult, 1.0), 1.0, ai_terrain_forgiveness) if speed_mult < 1.0 else speed_mult
			grip_mult = lerpf(minf(grip_mult, 1.0), 1.0, ai_terrain_forgiveness) if grip_mult < 1.0 else grip_mult

	grip_mult = maxf(grip_mult, 0.05)
	speed_mult = maxf(speed_mult, 0.05)

	if _boost_timer > 0.0:

		_boost_timer = maxf(
			0.0,
			_boost_timer - delta
		)

		if _boost_timer <= 0.0:
			_active_boost_mult = 1.0

	var drive: float = 0.0
	var steer: float = 0.0

	var ai_controller = get_node_or_null("AIController3D")
	if ai_controller == null:
		for node in get_tree().get_nodes_in_group("AGENT"):
			if node is Node and not is_ancestor_of(node) and node.get_parent() == self:
				ai_controller = node
				break

	if not is_player and ai_controller and ai_controller.control_mode != AIController3D.ControlModes.HUMAN:

		_ai_control_enabled = true

		steer = _apply_ai_stability_assist(info)
		drive = ai_drive

	elif is_player and not _exit_confirm_open:

		_ai_control_enabled = false

		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			drive += 1.0

		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			drive -= 1.0

		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			steer += 1.0

		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			steer -= 1.0

	# During the countdown nobody drives; after the finish the player's kart brakes.
	if Carrera.cuenta_atras or (is_player and _kart_finished):
		drive = 0.0
		steer = 0.0

	drive = clampf(drive, -1.0, 1.0)
	steer = clampf(steer, -1.0, 1.0)

	var forward_dir: Vector3 = -global_transform.basis.z
	forward_dir.y = 0.0
	if forward_dir.length_squared() > 0.0001:
		forward_dir = forward_dir.normalized()
	else:
		forward_dir = Vector3.FORWARD

	var forward_speed: float = _horizontal_vel.dot(forward_dir)
	var speed_mag: float = _horizontal_vel.length()

	var turn_factor: float = clampf(
		maxf(speed_mag, 2.5) / 8.0,
		0.25,
		1.0
	)

	var reverse_turn_sign: float = -1.0 if forward_speed < -0.2 else 1.0

	var ai_mult: float = _get_ai_rubberband_multiplier()
	var is_catching_up: bool = _ai_control_enabled and ai_mult > Carrera.ajustes_ia()["velocidad"]

	# Give catching-up AI extra steering authority so higher speed doesn't push them wide on corners
	var boost_ratio: float = clampf((ai_mult - 1.0) / 0.45, 0.0, 1.0)
	var effective_steer_speed: float = steer_speed * (lerpf(1.0, 1.24, boost_ratio) if is_catching_up else 1.0)

	rotate_y(
		steer * effective_steer_speed * turn_factor * reverse_turn_sign * delta
	)

	forward_dir = -global_transform.basis.z
	forward_dir.y = 0.0
	if forward_dir.length_squared() > 0.0001:
		forward_dir = forward_dir.normalized()

	var target_max: float = (
		max_speed *
		speed_mult *
		_active_boost_mult *
		ai_mult
	)

	var desired_vel: Vector3 = Vector3.ZERO
	var accel_rate: float = 0.0

	if drive > 0.0:

		desired_vel = forward_dir * target_max * drive
		var extra_accel: float = lerpf(1.0, ai_catchup_accel_mult, boost_ratio) if is_catching_up else 1.0
		accel_rate = acceleration * grip_mult * ai_mult * extra_accel

	elif drive < 0.0:

		if _ai_control_enabled:
			desired_vel = Vector3.ZERO
			accel_rate = brake_decel * grip_mult * absf(drive)
		elif forward_speed > 0.25:
			desired_vel = Vector3.ZERO
			accel_rate = brake_decel * grip_mult * absf(drive)
		else:
			var rev_target: float = reverse_max_speed * speed_mult * absf(drive)
			desired_vel = -forward_dir * rev_target
			accel_rate = reverse_acceleration * grip_mult * absf(drive)

	else:

		desired_vel = Vector3.ZERO
		accel_rate = brake_decel * 0.45 * grip_mult

	_horizontal_vel = _horizontal_vel.move_toward(
		desired_vel,
		accel_rate * delta
	)

	velocity.x = _horizontal_vel.x
	velocity.z = _horizontal_vel.z

	if not is_on_floor():

		velocity.y -= gravity * delta

	elif velocity.y < 0.0:

		velocity.y = -1.0

	var was_on_floor: bool = is_on_floor()
	var speed_before_move: float = _horizontal_vel.length()

	move_and_slide()

	_horizontal_vel = Vector3(
		velocity.x,
		0.0,
		velocity.z
	)

	_update_visual(steer, drive, info, was_on_floor, speed_before_move, delta)
	_rescatar_si_atascado(delta)

	if is_player:
		_update_hud(info)


# ==============================================================================
# SENSOR EVENTS
# ==============================================================================

func _on_sensor_area_entered(area: Area3D) -> void:

	if area.is_in_group("zona_turbo"):

		_active_boost_mult = float(
			area.get_meta("boost_multiplier", 1.55)
		)

		_boost_timer = float(
			area.get_meta("boost_duration", 1.5)
		)

		var jump_imp: float = float(
			area.get_meta("jump_impulse", 6.5)
		)

		if is_on_floor():
			velocity.y = jump_imp

		if _piloto:
			_piloto.evento("turbo")

	elif area.is_in_group("checkpoint"):

		var idx: int = int(
			area.get_meta("checkpoint_index", -1)
		)

		if idx == _next_checkpoint_index:

			_checkpoints_hit[idx] = true
			_next_checkpoint_index += 1
			checkpoint_passed.emit(idx)

	elif area.is_in_group("meta"):
		var req_cp: int = int(_track.num_checkpoints) if (_track and "num_checkpoints" in _track) else 0
		print("META | cp=", _next_checkpoint_index, "/", req_cp, " lap=", _lap_count, "/", target_laps)

		if _track and _next_checkpoint_index >= req_cp:

			_lap_count += 1
			_checkpoints_hit.clear()
			_next_checkpoint_index = 0

			print("LAP COMPLETED: ", _lap_count, " / ", target_laps)
			lap_completed.emit(_lap_count)

			if _lap_count >= target_laps and not _kart_finished:
				_register_kart_finished()


# ==============================================================================
# VISUALS AND COLLIDER
# ==============================================================================

func _set_look_back(active: bool) -> void:
	if _chase_cam == null:
		return

	_looking_back = active

	if _looking_back:
		# Move in front of the kart and face backward toward the karts behind
		_chase_cam.position = Vector3(0.0, 4.8, -9.5)
		_chase_cam.rotation_degrees = Vector3(-16.0, 180.0, 0.0)
	else:
		_chase_cam.position = Vector3(0.0, 4.8, 9.5)
		_chase_cam.rotation_degrees = Vector3(-16.0, 0.0, 0.0)


func _build_kart_visuals_and_collider() -> void:

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 1.0, 2.5)
	col.shape = box
	col.position = Vector3(0.0, 0.55, 0.0)
	add_child(col)

	var sensor := Area3D.new()
	sensor.name = "KartSensor"
	var scol := CollisionShape3D.new()
	scol.shape = box
	scol.position = col.position
	sensor.add_child(scol)
	sensor.area_entered.connect(_on_sensor_area_entered)
	add_child(sensor)

	# Character + kart model. piloto.tscn turns the Blender model (+Z forward) to face -Z.
	_piloto = preload("res://pilotos/piloto.tscn").instantiate() as Piloto
	_piloto.name = "Visual"
	# Set before add_child: Piloto builds the model in _ready().
	_piloto.definicion = piloto_def
	add_child(_piloto)


# Feeds the driving animations and triggers the reactions. Called every physics frame.
func _update_visual(steer: float, drive: float, info: Dictionary, was_on_floor: bool, speed_before_move: float, delta: float) -> void:
	if _piloto == null:
		return

	var forward_dir: Vector3 = -global_transform.basis.z
	forward_dir.y = 0.0
	var forward_speed: float = _horizontal_vel.dot(forward_dir.normalized()) if forward_dir.length_squared() > 0.0001 else 0.0

	_piloto.set_inputs(steer, drive, forward_speed, delta)
	_piloto.set_derrape(not info.is_empty() and bool(info["on_slippery"]))

	if not was_on_floor and is_on_floor():
		_piloto.evento("aterrizar")

	_golpe_cooldown = maxf(0.0, _golpe_cooldown - delta)
	if is_on_wall() and speed_before_move >= golpe_min_speed and _golpe_cooldown <= 0.0:
		_piloto.evento("golpe")
		_golpe_cooldown = 0.8


# ==============================================================================
# CAMERAS AND HUD
# ==============================================================================

func _build_cameras_and_hud() -> void:

	_chase_cam = Camera3D.new()
	_chase_cam.name = "ChaseCamera"
	_chase_cam.position = Vector3(0.0, 4.8, 9.5)
	_chase_cam.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
	_chase_cam.far = 1200.0
	_chase_cam.current = true
	add_child(_chase_cam)

	_overview_cam = Camera3D.new()
	_overview_cam.name = "OverviewCamera"
	_overview_cam.top_level = true
	_overview_cam.position = Vector3(10.0, 290.0, 5.0)
	_overview_cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_overview_cam.far = 1200.0
	add_child(_overview_cam)

	var canvas := CanvasLayer.new()
	var panel := PanelContainer.new()
	panel.position = Vector2(14.0, 14.0)

	_hud_label = Label.new()
	_hud_label.text = "Initializing..."

	panel.add_child(_hud_label)
	canvas.add_child(panel)

	_finish_panel = PanelContainer.new()
	_finish_panel.set_anchors_preset(Control.PRESET_CENTER)
	_finish_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_finish_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_finish_panel.hide()

	var finish_margin := MarginContainer.new()
	finish_margin.add_theme_constant_override("margin_left", 36)
	finish_margin.add_theme_constant_override("margin_top", 28)
	finish_margin.add_theme_constant_override("margin_right", 36)
	finish_margin.add_theme_constant_override("margin_bottom", 28)

	_finish_label = Label.new()
	_finish_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_finish_label.add_theme_font_size_override("font_size", 28)

	finish_margin.add_child(_finish_label)
	_finish_panel.add_child(finish_margin)
	canvas.add_child(_finish_panel)

	# Exit confirmation dialog (toggled via ESC during a race)
	_exit_panel = PanelContainer.new()
	_exit_panel.set_anchors_preset(Control.PRESET_CENTER)
	_exit_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_exit_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_exit_panel.hide()

	var exit_margin := MarginContainer.new()
	exit_margin.add_theme_constant_override("margin_left", 32)
	exit_margin.add_theme_constant_override("margin_top", 24)
	exit_margin.add_theme_constant_override("margin_right", 32)
	exit_margin.add_theme_constant_override("margin_bottom", 24)

	var exit_vbox := VBoxContainer.new()
	exit_vbox.add_theme_constant_override("separation", 16)

	var exit_label := Label.new()
	exit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	exit_label.add_theme_font_size_override("font_size", 24)
	exit_label.text = "Exit race and return to Main Menu?"

	var exit_hint := Label.new()
	exit_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	exit_hint.add_theme_font_size_override("font_size", 15)
	exit_hint.text = "[Y / Enter] Yes, Exit    |    [N / Esc] Cancel"

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)

	var yes_btn := Button.new()
	yes_btn.custom_minimum_size = Vector2(140, 44)
	yes_btn.text = "Exit to Menu"
	yes_btn.pressed.connect(_exit_to_main_menu)

	var no_btn := Button.new()
	no_btn.custom_minimum_size = Vector2(140, 44)
	no_btn.text = "Keep Racing"
	no_btn.pressed.connect(_set_exit_confirm_open.bind(false))

	btn_row.add_child(yes_btn)
	btn_row.add_child(no_btn)

	exit_vbox.add_child(exit_label)
	exit_vbox.add_child(exit_hint)
	exit_vbox.add_child(btn_row)
	exit_margin.add_child(exit_vbox)
	_exit_panel.add_child(exit_margin)
	canvas.add_child(_exit_panel)

	add_child(canvas)


# ==============================================================================
# HUD UPDATE
# ==============================================================================

func _update_hud(info: Dictionary) -> void:

	if _hud_label == null or info.is_empty():
		return

	var status: String = "NORMAL"

	if _boost_timer > 0.0:
		status = "TURBO! (%.1fs)" % _boost_timer
	elif bool(info["on_slippery"]):
		status = "SLIPPERY ZONE! (grip %.2f)" % float(info["grip_multiplier"])

	var mode: String = "AI" if _ai_control_enabled else "PLAYER"

	_hud_label.text = (
		"KART [%s] | WASD: Drive | C: Camera | R: Reset | ESC: Exit\n" % mode
		+ "Zone: %s (base x%.2f) | Status: %s\n" % [
			str(info["zone"]),
			float(info["base_speed_multiplier"]),
			status
		]
		+ "Speed: %.1f m/s | Segment: %s | Slope: %.1f deg\n" % [
			_horizontal_vel.length(),
			str(info["segment_type"]),
			float(info["slope_angle_deg"])
		]
		+ "Lateral Offset: %+.2f m | Progress: %.1f%% | CP: %d/%d | Laps: %d/%d" % [
			float(info["lateral_offset"]),
			float(info["progress"]) * 100.0,
			_checkpoints_hit.size(),
			_track.num_checkpoints if _track else 7,
			_lap_count,
			target_laps
		]
	)


func _compute_current_place() -> int:
	var my_prog: float = get_total_race_progress()
	var place: int = 1
	for group_name: String in ["player", "ai_kart"]:
		for kart: Node in get_tree().get_nodes_in_group(group_name):
			if kart != self and kart.has_method("get_total_race_progress"):
				if float(kart.get_total_race_progress()) > my_prog:
					place += 1
	return place


func _format_ordinal(place: int) -> String:
	if place % 100 >= 11 and place % 100 <= 13:
		return "%dth" % place
	match place % 10:
		1:
			return "%dst" % place
		2:
			return "%dnd" % place
		3:
			return "%drd" % place
		_:
			return "%dth" % place


func _register_kart_finished() -> void:
	_kart_finished = true
	_shared_finish_counter += 1
	_finish_place = _shared_finish_counter

	# First kart across target_laps ends the race for everyone
	if not _shared_race_ended:
		_shared_race_ended = true
		_notify_all_karts_race_ended()


func _notify_all_karts_race_ended() -> void:
	for group_name: String in ["player", "ai_kart"]:
		for kart: Node in get_tree().get_nodes_in_group(group_name):
			if kart.has_method("receive_race_ended"):
				kart.receive_race_ended()


func receive_race_ended() -> void:
	if _race_finished:
		return
	_race_finished = true

	var player_node: Node = get_tree().get_first_node_in_group("player")
	if not is_player:
		return

	# If the player hasn't crossed target_laps yet when an AI finishes the race,
	# compute their current rank behind already-finished karts
	var displayed_place: int = _finish_place
	if not _kart_finished:
		var finished_count: int = 0
		var ahead_unfinished: int = 0
		var my_prog: float = get_total_race_progress()

		for group_name: String in ["player", "ai_kart"]:
			for kart: Node in get_tree().get_nodes_in_group(group_name):
				if kart == self:
					continue
				if "_kart_finished" in kart and bool(kart.get("_kart_finished")):
					finished_count += 1
				elif kart.has_method("get_total_race_progress"):
					if float(kart.get_total_race_progress()) > my_prog:
						ahead_unfinished += 1

		displayed_place = finished_count + ahead_unfinished + 1

	var suffix_str: String = _format_ordinal(displayed_place)
	var status_line: String = (
		"You placed %s (%d Laps)" % [suffix_str, target_laps]
		if _kart_finished
		else "Leader finished %d laps! You placed %s (Lap %d/%d)" % [target_laps, suffix_str, mini(_lap_count + 1, target_laps), target_laps]
	)

	if _finish_label:
		_finish_label.text = (
			"RACE FINISHED!\n\n"
			+ status_line + "\n\n"
			+ "Press [R] to Race Again  |  Press [ESC] to Exit"
		)

	if _finish_panel:
		_finish_panel.show()

	if _piloto:
		_piloto.cinematica("cin_victoria" if displayed_place == 1 else "cin_derrota")


## AI karts that advance less than 4 m in 3 s go back to the centre of the track.
func _rescatar_si_atascado(delta: float) -> void:
	if is_player or _track == null or Carrera.cuenta_atras or not _ai_control_enabled:
		return
	if $AIController3D.control_mode == AIController3D.ControlModes.TRAINING:
		return
	_tiempo_vigilado += delta
	if _tiempo_vigilado < 3.0:
		return
	_tiempo_vigilado = 0.0
	if global_position.distance_to(_posicion_vigilada) < 4.0:
		var marco: Dictionary = _track.sample_frame(_track.get_progress(global_position) * _track.get_total_length())
		global_transform = Transform3D(
			Basis.looking_at(marco["forward"], marco["up"]), marco["pos"] + marco["up"] * 0.8)
		velocity = Vector3.ZERO
		_horizontal_vel = Vector3.ZERO
	_posicion_vigilada = global_position


func _apply_ai_stability_assist(info: Dictionary) -> float:
	if not _ai_control_enabled or _track == null or info.is_empty():
		return ai_steer

	var half_w: float = maxf(float(_track.get_total_half_width()), 1.0)
	var lat_ratio: float = float(info["lateral_offset"]) / half_w

	# If drifting near or past the edge (> 75% of road half-width), nudge steer back toward center
	if absf(lat_ratio) > 0.75:
		var rescue_strength: float = clampf((absf(lat_ratio) - 0.75) / 0.5, 0.0, 1.0)
		var center_steer: float = -signf(lat_ratio)
		return lerpf(ai_steer, center_steer, rescue_strength * 0.65)

	return ai_steer
