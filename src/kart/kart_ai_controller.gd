extends AIController3D

# ==============================================================================
# CONFIGURATION
# ==============================================================================


const MAX_EPISODE_STEPS: int = 1200
const STAGNATION_LIMIT: int = 60

const PROGRESS_REWARD: float = 200.0
const LAP_REWARD: float = 20.0

const CHECKPOINT_REWARD: float = 0.2
const BOOST_REWARD: float = 0.2

const STEER_MAG_PENALTY: float = 0.03
const STEER_JERK_PENALTY: float = 0.04
const DRIVE_FLIP_PENALTY: float = 0.04

# ==============================================================================
# REFERENCES
# ==============================================================================

var _kart: CharacterBody3D
var _track: Node = null

# ==============================================================================
# EPISODE TRACKING
# ==============================================================================

var _episode_steps: int = 0
var _steps_without_progress: int = 0

var _previous_progress: float = 0.0
var _pending_episode_reset: bool = false

var _prev_steer: float = 0.0
var _prev_drive: float = 0.0

@export var lane_weave_width: float = 1.6      # Max meters left/right from centerline
@export var lane_weave_speed: float = 0.45     # How fast a kart shifts its preferred line
@export var steer_noise_amp: float = 0.04      # Subtle steering variation [-0.08, 0.08]
@export var drive_noise_amp: float = 0.03     # Subtle throttle variation [-0.06, 0.06]

var _rng := RandomNumberGenerator.new()
var _lane_phase: float = 0.0
var _lane_freq_mult: float = 1.0
var _personality_time: float = 0.0

var _steer_noise_target: float = 0.0
var _steer_noise_current: float = 0.0
var _drive_noise_target: float = 0.0
var _drive_noise_current: float = 0.0
var _noise_timer: float = 0.0


# ==============================================================================
# READY
# ==============================================================================

func _ready() -> void:

	super._ready()

	if _kart == null:
		_kart = get_parent() as CharacterBody3D

	# If parent kart is marked as human player, do not register as an RL agent
	if _kart and ("is_player" in _kart) and _kart.is_player:
		set_physics_process(false)
		return

	add_to_group("AGENT")
	onnx_model_path = Etapas.modelo_actual()
	
	_rng.randomize()
	_lane_phase = _rng.randf() * TAU
	_lane_freq_mult = _rng.randf_range(0.75, 1.35)

	if _kart == null:

		push_error(
			"AIController3D must be child of CharacterBody3D."
		)

		return

	_track = get_tree().get_first_node_in_group(
		"pista"
	)

	if _track == null:

		push_error(
			"ArcticTrack not found in group 'pista'."
		)

		return

	# --------------------------------------------------------------------------
	# CONNECT KART SIGNALS
	# --------------------------------------------------------------------------

	if _kart.has_signal("lap_completed"):

		if not _kart.lap_completed.is_connected(
			_on_kart_lap_completed
		):

			_kart.lap_completed.connect(
				_on_kart_lap_completed
			)

	if _kart.has_signal("checkpoint_passed"):

		if not _kart.checkpoint_passed.is_connected(
			_on_kart_checkpoint_passed
		):

			_kart.checkpoint_passed.connect(
				_on_kart_checkpoint_passed
			)

	# --------------------------------------------------------------------------
	# CONNECT SENSOR
	# --------------------------------------------------------------------------

	var sensor = _kart.get_node_or_null("KartSensor")

	if sensor is Area3D:

		if not sensor.area_entered.is_connected(
			_on_kart_sensor_area_entered
		):

			sensor.area_entered.connect(
				_on_kart_sensor_area_entered
			)


# ==============================================================================
# RESET
# ==============================================================================

func reset() -> void:

	super.reset()

	zero_reward()

	_episode_steps = 0
	_steps_without_progress = 0
	_pending_episode_reset = false

	_prev_steer = 0.0
	_prev_drive = 0.0

	if _kart and control_mode != ControlModes.ONNX_INFERENCE:

		_kart.reset_to_start()

		if "_horizontal_vel" in _kart:
			_kart._horizontal_vel = Vector3.ZERO

		if "velocity" in _kart:
			_kart.velocity = Vector3.ZERO

	if _track and _kart:

		_previous_progress = _track.get_progress(
			_kart.global_position
		)

	else:

		_previous_progress = 0.0


func _finish_episode(reason: String) -> void:

	if control_mode == ControlModes.ONNX_INFERENCE:
		# During inference racing, keep racing instead of resetting laps/position
		_episode_steps = 0
		_steps_without_progress = 0
		return

	done = true
	_pending_episode_reset = true
	print(reason)
	reset()


# ==============================================================================
# OBSERVATIONS: 11 VALUES
# ==============================================================================

func get_obs() -> Dictionary:

	var obs: Array[float] = []

	if _track == null or _kart == null:
		return {"obs": obs}

	var track_length: float = _track.get_total_length()

	if track_length <= 0.0:
		return {"obs": obs}

	var info: Dictionary = _track.get_surface_info(
		_kart.global_position
	)

	var speed: float = _kart._horizontal_vel.length()

	var max_speed: float = maxf(
		_kart.max_speed,
		0.1
	)

	var progress: float = float(info["progress"])

	# --------------------------------------------------------------------------
	# 1. LOOK-AHEAD TARGET
	# --------------------------------------------------------------------------

	var look_ahead_dist: float = 15.0 + (
		speed / max_speed
	) * 25.0

	var look_ahead_progress: float = fposmod(
		progress + look_ahead_dist / track_length,
		1.0
	)

	var look_ahead_frame: Dictionary = _track.sample_frame(
		look_ahead_progress * track_length
	)

	var max_safe_lane: float = maxf(_track.get_total_half_width() - 2.2, 0.5)

	# Nudge preferred lane sideways if another kart is close ahead to set up an overtake
	var overtake_shift: float = 0.0
	for group_name: String in ["player", "ai_kart"]:
		for other: Node in get_tree().get_nodes_in_group(group_name):
			if other == _kart or not (other is Node3D):
				continue
			var rel_pos: Vector3 = _kart.to_local((other as Node3D).global_position)
			# rel_pos.z < 0 means ahead in Godot's local space
			if rel_pos.z < -1.5 and rel_pos.z > -16.0 and absf(rel_pos.x) < 3.5:
				# Pass on whichever side has more room
				overtake_shift = 2.6 if rel_pos.x < 0.0 else -2.6
				break
		if overtake_shift != 0.0:
			break

	var desired_lane: float = (
		sin(_personality_time * lane_weave_speed * _lane_freq_mult + _lane_phase) * lane_weave_width
		+ overtake_shift
	)
	desired_lane = clampf(desired_lane, -max_safe_lane, max_safe_lane)

	var target_world: Vector3 = (look_ahead_frame["pos"] as Vector3) + (look_ahead_frame["right"] as Vector3) * desired_lane
	desired_lane = clampf(desired_lane, -max_safe_lane, max_safe_lane)


	var goal_local: Vector3 = _kart.to_local(
		target_world
	)

	# --------------------------------------------------------------------------
	# 2. HEADING ERROR
	# --------------------------------------------------------------------------

	var heading_error: float = atan2(
		goal_local.x,
		-goal_local.z
	)

	# --------------------------------------------------------------------------
	# 3. LOCAL VELOCITY
	# --------------------------------------------------------------------------

	var local_velocity: Vector3 = (
		_kart.global_transform.basis.inverse() * _kart._horizontal_vel
	)

	var lateral_velocity: float = (
		local_velocity.x / max_speed
	)

	var forward_velocity: float = (
		-local_velocity.z / max_speed
	)

	# --------------------------------------------------------------------------
	# 4. BUILD OBSERVATIONS
	# --------------------------------------------------------------------------

	obs.append(clampf(speed / max_speed, 0.0, 1.5))
	obs.append(clampf(goal_local.x / 30.0, -1.0, 1.0))
	obs.append(clampf(goal_local.z / 30.0, -1.0, 1.0))
	obs.append(
		clampf(
			float(info["lateral_offset"]) /
			maxf(_track.get_total_half_width(), 0.1),
			-1.0,
			1.0
		)
	)
	obs.append(float(info["base_speed_multiplier"]))
	obs.append(float(info["grip_multiplier"]))
	obs.append(1.0 if bool(info["on_slippery"]) else 0.0)
	obs.append(sin(heading_error))
	obs.append(cos(heading_error))
	obs.append(clampf(lateral_velocity, -1.0, 1.0))
	obs.append(clampf(forward_velocity, -1.0, 1.0))

	return {"obs": obs}


# ==============================================================================
# ACTION SPACE: 2 CONTINUOUS ACTIONS
# ==============================================================================

func get_action_space() -> Dictionary:

	# Alphabetical order: Python sorts the actions, and ONNX inference follows this order.
	return {

		"drive": {
			"size": 1,
			"action_type": "continuous"
		},

		"steer": {
			"size": 1,
			"action_type": "continuous"
		}

	}


# ==============================================================================
# APPLY ACTIONS
# ==============================================================================

func set_action(action) -> void:

	if _kart == null:
		return

	var steer: float = clampf(
		float(action["steer"][0]) + _steer_noise_current,
		-1.0,
		1.0
	)

	var drive: float = clampf(
		float(action["drive"][0]) + _drive_noise_current,
		-1.0,
		1.0
	)

	_kart.ai_steer = steer
	_kart.ai_drive = drive


# ==============================================================================
# REWARD FUNCTION
# ==============================================================================

func get_reward() -> float:

	if _pending_episode_reset:
		_pending_episode_reset = false
		return 0.0

	_episode_steps += 1

	if _track == null or _kart == null:
		return 0.0

	var info: Dictionary = _track.get_surface_info(
		_kart.global_position
	)

	var current_progress: float = float(
		info["progress"]
	)

	var step_reward: float = 0.0

	# --------------------------------------------------------------------------
	# 1. FORWARD PROGRESS
	# --------------------------------------------------------------------------

	var progress_delta: float = (
		current_progress - _previous_progress
	)

	if progress_delta < -0.5:
		progress_delta += 1.0
	elif progress_delta > 0.5:
		progress_delta -= 1.0

	_previous_progress = current_progress

	step_reward += (
		progress_delta * PROGRESS_REWARD
	)

	# --------------------------------------------------------------------------
	# 2. LATERAL DEVIATION
	# --------------------------------------------------------------------------

	var half_width: float = maxf(
		_track.get_total_half_width(),
		0.1
	)

	var lateral_error: float = absf(
		float(info["lateral_offset"])
	) / half_width

	step_reward -= (
		0.05 * pow(lateral_error, 2.0)
	)

	# --------------------------------------------------------------------------
	# 3. FORWARD SPEED
	# --------------------------------------------------------------------------

	var local_velocity: Vector3 = (
		_kart.global_transform.basis.inverse() * _kart._horizontal_vel
	)

	var forward_speed: float = maxf(
		-local_velocity.z,
		0.0
	)

	var speed_ratio: float = clampf(
		forward_speed / maxf(_kart.max_speed, 0.1),
		0.0,
		1.0
	)

	step_reward += speed_ratio * 0.01

	# --------------------------------------------------------------------------
	# 4. ACTION SMOOTHNESS & BOUND REGULARIZATION
	# --------------------------------------------------------------------------

	var current_steer: float = _kart.ai_steer
	var current_drive: float = _kart.ai_drive

	step_reward -= STEER_MAG_PENALTY * absf(current_steer)
	step_reward -= STEER_JERK_PENALTY * absf(current_steer - _prev_steer)
	step_reward -= DRIVE_FLIP_PENALTY * absf(current_drive - _prev_drive)

	_prev_steer = current_steer
	_prev_drive = current_drive

	# --------------------------------------------------------------------------
	# 5. TIME PENALTY
	# --------------------------------------------------------------------------

	step_reward -= 0.002

	# --------------------------------------------------------------------------
	# 6. STAGNATION DETECTION
	# --------------------------------------------------------------------------

	if progress_delta <= 0.0003 or forward_speed < 1.2:

		_steps_without_progress += 1

	else:

		_steps_without_progress = 0

	if _steps_without_progress >= STAGNATION_LIMIT:

		step_reward -= 5.0
		_finish_episode("AI STAGNATED at step %d" % _episode_steps)
		return step_reward

	# --------------------------------------------------------------------------
	# 7. EVENT REWARDS
	# --------------------------------------------------------------------------

	var event_reward: float = reward

	zero_reward()

	# --------------------------------------------------------------------------
	# 8. TIME LIMIT
	# --------------------------------------------------------------------------

	if _episode_steps >= MAX_EPISODE_STEPS:

		_finish_episode("AI TIME LIMIT at step %d" % _episode_steps)

	return step_reward + event_reward


# ==============================================================================
# CHECKPOINT REWARD
# ==============================================================================

func _on_kart_checkpoint_passed(
	checkpoint_index: int
) -> void:

	reward += CHECKPOINT_REWARD

	print(
		"AI CHECKPOINT: ",
		checkpoint_index
	)


# ==============================================================================
# BOOST REWARD
# ==============================================================================

func _on_kart_sensor_area_entered(
	area: Area3D
) -> void:

	if area.is_in_group("zona_turbo"):

		reward += BOOST_REWARD


# ==============================================================================
# LAP COMPLETED
# ==============================================================================

func _on_kart_lap_completed(
	lap_count: int
) -> void:

	print(
		"AI COMPLETED LAP: ",
		lap_count
	)

	_finish_episode("AI COMPLETED LAP %d" % lap_count)

	reward += LAP_REWARD
	

func _physics_process(delta: float) -> void:
	_personality_time += delta
	_noise_timer -= delta

	if _noise_timer <= 0.0:
		_noise_timer = _rng.randf_range(0.35, 0.85)
		_steer_noise_target = _rng.randf_range(-steer_noise_amp, steer_noise_amp)
		_drive_noise_target = _rng.randf_range(-drive_noise_amp, drive_noise_amp)

	_steer_noise_current = lerpf(_steer_noise_current, _steer_noise_target, clampf(delta * 4.0, 0.0, 1.0))
	_drive_noise_current = lerpf(_drive_noise_current, _drive_noise_target, clampf(delta * 4.0, 0.0, 1.0))
