
extends CharacterBody3D

# ==============================================================================
# CONFIGURATION
# ==============================================================================

@export_node_path("Path3D") var track_path: NodePath = NodePath("../Pista")

@export var max_speed: float = 34.0
@export var acceleration: float = 28.0
@export var brake_decel: float = 38.0
@export var steer_speed: float = 2.15
@export var gravity: float = 24.0

# ==============================================================================
# SIGNALS
# ==============================================================================

signal lap_completed(lap_count: int)
signal checkpoint_passed(checkpoint_index: int)

# ==============================================================================
# REFERENCES
# ==============================================================================

var _track: ArcticTrack = null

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

# ==============================================================================
# INPUT
# ==============================================================================

var _c_was_pressed: bool = false
var _r_was_pressed: bool = false

# ==============================================================================
# AI CONTROL
# ==============================================================================

# Steering: [-1, 1]
# Drive:    [-1, 1]
# Negative drive means braking.

var ai_steer: float = 0.0
var ai_drive: float = 0.0

var _ai_control_enabled: bool = false


# ==============================================================================
# READY
# ==============================================================================

func _ready() -> void:

    add_to_group("player")

    floor_max_angle = deg_to_rad(45.0)
    floor_snap_length = 0.65

    _build_kart_visuals_and_collider()
    _build_cameras_and_hud()

    call_deferred("_init_on_track")


# ==============================================================================
# TRACK INITIALIZATION
# ==============================================================================

func _init_on_track() -> void:

    _track = get_node_or_null(track_path) as ArcticTrack

    if _track == null:
        _track = get_tree().get_first_node_in_group("pista") as ArcticTrack

    if _track == null:
        push_error("Could not find ArcticTrack.")
        return

    reset_to_start()


# ==============================================================================
# RESET
# ==============================================================================

func reset_to_start() -> void:

    if _track:

        var t: Transform3D = _track.get_start_transform()

        global_transform = Transform3D(
            t.basis,
            t.origin + Vector3.UP * 0.6
        )

    velocity = Vector3.ZERO
    _horizontal_vel = Vector3.ZERO

    _boost_timer = 0.0
    _active_boost_mult = 1.0

    _checkpoints_hit.clear()
    _next_checkpoint_index = 0

    _lap_count = 0

    # Clear previous AI commands.
    ai_steer = 0.0
    ai_drive = 0.0

    # Reset input state.
    _c_was_pressed = false
    _r_was_pressed = false


# ==============================================================================
# PHYSICS PROCESS
# ==============================================================================

func _physics_process(delta: float) -> void:

    # --------------------------------------------------------------------------
    # CAMERA TOGGLE
    # --------------------------------------------------------------------------

    var c_down: bool = Input.is_key_pressed(KEY_C)

    if c_down and not _c_was_pressed:

        _chase_cam.current = not _chase_cam.current
        _overview_cam.current = not _chase_cam.current

    _c_was_pressed = c_down

    # --------------------------------------------------------------------------
    # MANUAL RESET
    # --------------------------------------------------------------------------

    var r_down: bool = Input.is_key_pressed(KEY_R)

    if r_down and not _r_was_pressed:
        reset_to_start()

    _r_was_pressed = r_down

    # --------------------------------------------------------------------------
    # TRACK SURFACE
    # --------------------------------------------------------------------------

    var info: Dictionary = {}

    var speed_mult: float = 1.0
    var grip_mult: float = 1.0

    if _track:

        info = _track.get_surface_info(global_position)

        speed_mult = float(info["base_speed_multiplier"])
        grip_mult = float(info["grip_multiplier"])

        if bool(info["on_slippery"]):
            speed_mult *= _track.slippery_speed_multiplier

    grip_mult = maxf(grip_mult, 0.05)
    speed_mult = maxf(speed_mult, 0.05)

    # --------------------------------------------------------------------------
    # BOOST TIMER
    # --------------------------------------------------------------------------

    if _boost_timer > 0.0:

        _boost_timer = maxf(
            0.0,
            _boost_timer - delta
        )

        if _boost_timer <= 0.0:
            _active_boost_mult = 1.0

    # --------------------------------------------------------------------------
    # CONTROL SOURCE
    # --------------------------------------------------------------------------

    var drive: float = 0.0
    var steer: float = 0.0

    var ai_controller = get_node_or_null("AIController3D")

    if ai_controller and ai_controller.control_mode != AIController3D.ControlModes.HUMAN:

        _ai_control_enabled = true

        steer = ai_steer
        drive = ai_drive

    else:

        _ai_control_enabled = false

        if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
            drive += 1.0

        if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
            drive -= 1.0

        if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
            steer += 1.0

        if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
            steer -= 1.0

    drive = clampf(drive, -1.0, 1.0)
    steer = clampf(steer, -1.0, 1.0)

    # --------------------------------------------------------------------------
    # STEERING
    # --------------------------------------------------------------------------

    var speed_mag: float = _horizontal_vel.length()

    var turn_factor: float = clampf(
        speed_mag / 8.0,
        0.0,
        1.0
    )

    rotate_y(
        steer * steer_speed * turn_factor * delta
    )

    # --------------------------------------------------------------------------
    # FORWARD DIRECTION
    # --------------------------------------------------------------------------

    var forward_dir: Vector3 = -global_transform.basis.z

    forward_dir.y = 0.0
    forward_dir = forward_dir.normalized()

    # --------------------------------------------------------------------------
    # LONGITUDINAL CONTROL
    # --------------------------------------------------------------------------

    var target_max: float = (
        max_speed *
        speed_mult *
        _active_boost_mult
    )

    var desired_vel: Vector3 = Vector3.ZERO
    var accel_rate: float

    if drive > 0.0:

        # Forward acceleration.
        desired_vel = forward_dir * target_max * drive

        accel_rate = acceleration * grip_mult

    elif drive < 0.0:

        # Brake. Never reverse.
        desired_vel = Vector3.ZERO

        accel_rate = (
            brake_decel *
            grip_mult *
            absf(drive)
        )

    else:

        # Natural deceleration.
        desired_vel = Vector3.ZERO

        accel_rate = (
            brake_decel *
            0.45 *
            grip_mult
        )

    _horizontal_vel = _horizontal_vel.move_toward(
        desired_vel,
        accel_rate * delta
    )

    # --------------------------------------------------------------------------
    # GRAVITY AND MOVEMENT
    # --------------------------------------------------------------------------

    velocity.x = _horizontal_vel.x
    velocity.z = _horizontal_vel.z

    if not is_on_floor():

        velocity.y -= gravity * delta

    elif velocity.y < 0.0:

        velocity.y = -1.0

    move_and_slide()

    _horizontal_vel = Vector3(
        velocity.x,
        0.0,
        velocity.z
    )

    # --------------------------------------------------------------------------
    # HUD
    # --------------------------------------------------------------------------

    _update_hud(info)


# ==============================================================================
# SENSOR EVENTS
# ==============================================================================

func _on_sensor_area_entered(area: Area3D) -> void:

    # --------------------------------------------------------------------------
    # BOOST
    # --------------------------------------------------------------------------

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

    # --------------------------------------------------------------------------
    # CHECKPOINTS
    # --------------------------------------------------------------------------

    elif area.is_in_group("checkpoint"):

        var idx: int = int(
            area.get_meta("checkpoint_index", -1)
        )

        # Only accept the expected checkpoint.
        if idx == _next_checkpoint_index:

            _checkpoints_hit[idx] = true

            _next_checkpoint_index += 1

            checkpoint_passed.emit(idx)

    # --------------------------------------------------------------------------
    # FINISH LINE
    # --------------------------------------------------------------------------

    elif area.is_in_group("meta"):

        if _track and _next_checkpoint_index >= _track.num_checkpoints:

            _lap_count += 1

            _checkpoints_hit.clear()
            _next_checkpoint_index = 0

            print("LAP COMPLETED: ", _lap_count)

            lap_completed.emit(_lap_count)


# ==============================================================================
# VISUALS AND COLLIDER
# ==============================================================================

func _build_kart_visuals_and_collider() -> void:

    # --------------------------------------------------------------------------
    # MAIN COLLIDER
    # --------------------------------------------------------------------------

    var col := CollisionShape3D.new()

    var box := BoxShape3D.new()
    box.size = Vector3(1.6, 1.0, 2.5)

    col.shape = box
    col.position = Vector3(0.0, 0.55, 0.0)

    add_child(col)

    # --------------------------------------------------------------------------
    # SENSOR
    # --------------------------------------------------------------------------

    var sensor := Area3D.new()

    sensor.name = "KartSensor"

    var scol := CollisionShape3D.new()

    scol.shape = box
    scol.position = col.position

    sensor.add_child(scol)

    sensor.area_entered.connect(
        _on_sensor_area_entered
    )

    add_child(sensor)

    # --------------------------------------------------------------------------
    # KART BODY
    # --------------------------------------------------------------------------

    var body_mi := MeshInstance3D.new()

    var bmesh := BoxMesh.new()
    bmesh.size = Vector3(1.5, 0.55, 2.4)

    body_mi.mesh = bmesh
    body_mi.position = Vector3(0.0, 0.45, 0.0)

    var bmat := StandardMaterial3D.new()

    bmat.albedo_color = Color(0.92, 0.16, 0.22)
    bmat.roughness = 0.35

    body_mi.material_override = bmat

    add_child(body_mi)

    # --------------------------------------------------------------------------
    # DRIVER
    # --------------------------------------------------------------------------

    var peng := MeshInstance3D.new()

    var pmesh := CapsuleMesh.new()

    pmesh.radius = 0.38
    pmesh.height = 1.1

    peng.mesh = pmesh
    peng.position = Vector3(0.0, 1.05, 0.15)

    var pmat := StandardMaterial3D.new()

    pmat.albedo_color = Color(0.10, 0.12, 0.18)

    peng.material_override = pmat

    add_child(peng)


# ==============================================================================
# CAMERAS AND HUD
# ==============================================================================

func _build_cameras_and_hud() -> void:

    # --------------------------------------------------------------------------
    # CHASE CAMERA
    # --------------------------------------------------------------------------

    _chase_cam = Camera3D.new()

    _chase_cam.name = "ChaseCamera"
    _chase_cam.position = Vector3(0.0, 4.8, 9.5)
    _chase_cam.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
    _chase_cam.far = 1200.0
    _chase_cam.current = true

    add_child(_chase_cam)

    # --------------------------------------------------------------------------
    # OVERVIEW CAMERA
    # --------------------------------------------------------------------------

    _overview_cam = Camera3D.new()

    _overview_cam.name = "OverviewCamera"
    _overview_cam.top_level = true
    _overview_cam.position = Vector3(10.0, 290.0, 5.0)
    _overview_cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
    _overview_cam.far = 1200.0

    add_child(_overview_cam)

    # --------------------------------------------------------------------------
    # HUD
    # --------------------------------------------------------------------------

    var canvas := CanvasLayer.new()

    var panel := PanelContainer.new()

    panel.position = Vector2(14.0, 14.0)

    _hud_label = Label.new()
    _hud_label.text = "Initializing..."

    panel.add_child(_hud_label)
    canvas.add_child(panel)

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

        status = "SLIPPERY ICE! (grip %.2f)" % float(
            info["grip_multiplier"]
        )

    var mode: String = "AI" if _ai_control_enabled else "PLAYER"

    _hud_label.text = (

        "ARCTIC KART [%s] | WASD: Drive | C: Camera | R: Reset\n" % mode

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

        + "Lateral Offset: %+.2f m | Progress: %.1f%% | CP: %d/%d | Laps: %d" % [
            float(info["lateral_offset"]),
            float(info["progress"]) * 100.0,
            _checkpoints_hit.size(),
            _track.num_checkpoints if _track else 7,
            _lap_count
        ]
    )
