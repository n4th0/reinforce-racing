extends AIController3D

# --- Cached References ---
var _kart: CharacterBody3D
var _track: ArcticTrack

var _episode_steps: int = 0
const MAX_EPISODE_STEPS: int = 800  # ~16s of play at action_repeat=8

# --- Reward & Episode Tracking ---
var _previous_progress: float = 0.0
var _steps_without_progress: int = 0

func _ready() -> void:
	add_to_group("AGENT")
	# The AIController3D is a child of the kart, so its parent is the kart.
	_kart = get_parent() as CharacterBody3D
	if _kart == null:
		push_error("AIController3D must be a child of a CharacterBody3D (the kart).")
		return
	# Find the track in the scene tree (it adds itself to the 'pista' group).
	_track = get_tree().get_first_node_in_group("pista") as ArcticTrack
	if _track == null:
		push_error("Could not find the ArcticTrack. Ensure it is in the 'pista' group.")
	
	# These signals are connected to the kart's existing sensor logic.
	# We only need to connect to them for reward tracking; the kart handles the logic.
	var sensor = _kart.get_node_or_null("KartSensor")
	if sensor and sensor is Area3D:
		sensor.area_entered.connect(_on_kart_sensor_area_entered)

func reset() -> void:
	super.reset()
	_episode_steps = 0
	_steps_without_progress = 0
	if _kart:
		_kart.reset_to_start()                        # <-- ADD THIS LINE
	_previous_progress = _track.get_progress(_kart.global_position) if _track else 0.0
# ==============================================================================
# OBSERVATIONS
# ==============================================================================
func get_obs() -> Dictionary:
	var obs: Array = []
	if _track == null:
		return {"obs": obs}

	# --- 1. Core Track State (from ArcticTrack.get_surface_info) ---
	var info: Dictionary = _track.get_surface_info(_kart.global_position)
	var progress: float = float(info["progress"])
	var speed: float = _kart._horizontal_vel.length()
	var max_speed: float = _kart.max_speed

	# --- 2. Localized Goal Vector (look-ahead point on the track) ---
	var look_ahead_dist: float = 15.0 + (speed / max_speed) * 25.0
	var look_ahead_progress: float = fposmod(progress + look_ahead_dist / _track.get_total_length(), 1.0)
	var look_ahead_frame: Dictionary = _track.sample_frame(look_ahead_progress * _track.get_total_length())
	var goal_vector_local: Vector3 = _kart.to_local(look_ahead_frame["pos"])
	
	# --- 3. Assemble Observation Array ---
	# Normalized speed
	obs.append(speed / max_speed)
	# Normalized local goal direction (this is the most important signal)
	obs.append_array([
		clampf(goal_vector_local.x / 30.0, -1.0, 1.0),
		clampf(goal_vector_local.z / 30.0, -1.0, 1.0)
	])
	# Lateral offset from track center (normalized)
	obs.append(clampf(float(info["lateral_offset"]) / _track.get_total_half_width(), -1.0, 1.0))
	# Current zone & surface multipliers
	obs.append(float(info["base_speed_multiplier"]))
	obs.append(float(info["grip_multiplier"]))
	# Is the kart on a slippery patch?
	obs.append(1.0 if bool(info["on_slippery"]) else 0.0)
	
	# NOTE: For best results, add a RaycastSensor3D to the kart (see section 4 below)
	# and append its data here:
	# obs.append_array($RaycastSensor3D.get_observation())

	return {"obs": obs}

# ==============================================================================
# ACTION SPACE
# ==============================================================================
func get_action_space() -> Dictionary:
	return {
		"steer": {"size": 1, "action_type": "continuous"},
		"throttle": {"size": 1, "action_type": "continuous"},
		"brake": {"size": 1, "action_type": "continuous"},
	}

# ==============================================================================
# SET ACTION (Writes to AI control variables on the kart)
# ==============================================================================
func set_action(action) -> void:
	# These variables will be read by the modified test_kart.gd script.
	_kart.ai_steer = clampf(action["steer"][0], -1.0, 1.0)
	_kart.ai_throttle = clampf(action["throttle"][0], 0.0, 1.0)
	_kart.ai_brake = clampf(action["brake"][0], 0.0, 1.0)
	
	# The kart's _physics_process will use ai_throttle and ai_brake to
	# determine the final throttle/brake values, overriding keyboard input.

# ==============================================================================
# REWARD FUNCTION
# ==============================================================================
func get_reward() -> float:
	_episode_steps += 1
	if _track == null:
		return 0.0
	
	var info: Dictionary = _track.get_surface_info(_kart.global_position)
	var current_progress: float = float(info["progress"])
	var speed: float = _kart._horizontal_vel.length()
	
	var step_reward: float = 0.0
	
	# 1. Progress Reward: The primary signal for moving forward.
	# We reward the delta in progress, giving a small bonus for speed.
	var progress_delta: float = current_progress - _previous_progress
	# Handle the wrap-around at the finish line (0.99 -> 0.01)
	if progress_delta < -0.5: 
		progress_delta += 1.0 
	step_reward += progress_delta * 100.0 * (1.0 + speed / _kart.max_speed)
	_previous_progress = current_progress
	
	# 2. Penalty for being off-center. Encourages staying on the fast line.
	var lateral_penalty: float = absf(float(info["lateral_offset"])) / _track.get_total_half_width()
	step_reward -= lateral_penalty * 0.01
	
	# 3. Small time penalty to encourage faster lap times.
	step_reward -= 0.001
	
	# 4. Stagnation Penalty: If the kart makes no progress for too long, end the episode.
	if absf(progress_delta) < 0.0001:
		_steps_without_progress += 1
	else:
		_steps_without_progress = 0
	
	if _steps_without_progress > 200: # Roughly 4-5 seconds at 50 physics steps/sec
		done = true # Tells the Sync node to reset the episode.
		step_reward -= 5.0 # A significant penalty for getting stuck.
	
	# NOTE: Boost and checkpoint rewards are handled by the kart's sensor signal.
	# We use a signal connection (see _on_kart_sensor_area_entered) to add bonuses
	# when those events occur, then reset the internal reward counter.
	var signal_reward: float = reward
	reward = 0.0
	if _episode_steps >= MAX_EPISODE_STEPS:
		done = true
		_episode_steps = 0
	return step_reward + signal_reward

# ==============================================================================
# EVENT-BASED REWARD BONUSES
# ==============================================================================
func _on_kart_sensor_area_entered(area: Area3D) -> void:
	if area.is_in_group("zona_turbo"):
		reward += 2.0 # Big bonus for hitting a boost pad.
	elif area.is_in_group("checkpoint"):
		reward += 1.0 # Small bonus for checkpoints.
	elif area.is_in_group("meta"):
		reward += 10.0 # Large bonus for crossing the finish line.
