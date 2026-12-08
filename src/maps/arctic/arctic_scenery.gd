extends Node3D
class_name ArcticScenery

@export_node_path("Path3D") var track_path: NodePath = NodePath("../Pista")
@export var props_folder: String = "res://assets/props/hielo"
@export var random_seed: int = 2026
@export var enable_snowfall: bool = true
@export var prop_scale_multiplier: float = 1.0

var _track: ArcticTrack = null
var _snow_particles: GPUParticles3D = null
var _prop_cache: Dictionary = {}


func _ready() -> void:
	# Defer one frame so Pista._ready() is guaranteed to finish first regardless of tree order
	call_deferred("_build_all")


func _process(_delta: float) -> void:
	# Keep snowfall centered around the active camera so snow falls everywhere on the 960m loop
	if _snow_particles and is_instance_valid(_snow_particles):
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			_snow_particles.global_position = Vector3(cam.global_position.x, cam.global_position.y + 18.0, cam.global_position.z)


func _build_all() -> void:
	_track = get_node_or_null(track_path) as ArcticTrack
	if _track == null:
		_track = get_tree().get_first_node_in_group("pista") as ArcticTrack
	if _track == null:
		push_error("ArcticScenery could not find Pista (ArcticTrack).")
		return

	_setup_lighting_and_sky()
	_build_snow_valley_terrain()
	if enable_snowfall:
		_setup_snowfall()
	_place_start_arch()
	_place_trackside_lanterns()
	_scatter_arctic_props()


# ==============================================================================
# LIGHTING & COMPATIBILITY-SAFE ARCTIC SKY / FOG
# ==============================================================================
func _setup_lighting_and_sky() -> void:
	# Polar twilight-blue + glacial cyan sky & depth fog (100% Compatibility-safe)
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.10, 0.22, 0.46)
	sky_mat.sky_horizon_color = Color(0.64, 0.87, 0.95)
	sky_mat.ground_bottom_color = Color(0.76, 0.86, 0.93)
	sky_mat.ground_horizon_color = Color(0.64, 0.87, 0.95)
	sky_mat.sun_angle_max = 18.0
	sky.sky_material = sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.74, 0.88, 0.96)
	env.fog_density = 0.0018
	env.fog_sky_affect = 0.35

	var we := WorldEnvironment.new()
	we.name = "ArcticWorldEnvironment"
	we.environment = env
	add_child(we)

	# Crisp low-angle Arctic sunlight with shadows
	var sun := DirectionalLight3D.new()
	sun.name = "ArcticSun"
	sun.light_color = Color(0.95, 0.98, 1.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	add_child(sun)


# ==============================================================================
# SNOW VALLEY FLOOR & RING OF ARCTIC MOUNTAINS
# ==============================================================================
func _build_snow_valley_terrain() -> void:
	var frames: Array[Dictionary] = _track.get_sampled_frames()
	var clearance: float = _track.get_total_half_width() + 14.0
	var base_y: float = _track.valley_floor_y

	var grid_size: float = 780.0
	var divs: int = 84
	var step: float = grid_size / float(divs)
	var half: float = grid_size * 0.5

	# Precompute heights so terrain stays flat under the road and rises into snowy hills outside
	var heights: Array[float] = []
	heights.resize((divs + 1) * (divs + 1))

	for iz in range(divs + 1):
		var z: float = -half + float(iz) * step
		for ix in range(divs + 1):
			var x: float = -half + float(ix) * step
			var min_d2: float = 1e12
			# Sample every 3rd track frame for fast distance check
			for k in range(0, frames.size(), 3):
				var p: Vector3 = frames[k]["pos"] as Vector3
				var dx: float = x - p.x
				var dz: float = z - p.z
				var d2: float = dx * dx + dz * dz
				if d2 < min_d2:
					min_d2 = d2

			var dist_to_track: float = sqrt(min_d2)
			var y: float = base_y
			if dist_to_track > clearance:
				var blend: float = clampf((dist_to_track - clearance) / 45.0, 0.0, 1.0)
				var dunes: float = (sin(x * 0.028) * cos(z * 0.025) + 0.5 * sin((x + z) * 0.045)) * 7.5 + 5.0
				var radial: float = Vector2(x, z).length()
				var mountain_ring: float = maxf(0.0, (radial - 225.0) * 0.42) * (0.7 + 0.5 * absf(sin(atan2(z, x) * 7.0)))
				y = base_y + blend * maxf(0.0, dunes + mountain_ring)

			heights[iz * (divs + 1) + ix] = y

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(divs):
		for ix in range(divs):
			var i00: int = iz * (divs + 1) + ix
			var i10: int = i00 + 1
			var i01: int = (iz + 1) * (divs + 1) + ix
			var i11: int = i01 + 1

			var v00 := Vector3(-half + float(ix) * step, heights[i00], -half + float(iz) * step)
			var v10 := Vector3(-half + float(ix + 1) * step, heights[i10], -half + float(iz) * step)
			var v01 := Vector3(-half + float(ix) * step, heights[i01], -half + float(iz + 1) * step)
			var v11 := Vector3(-half + float(ix + 1) * step, heights[i11], -half + float(iz + 1) * step)

			# CW winding from above (+Y normal)
			st.add_vertex(v00); st.add_vertex(v10); st.add_vertex(v11)
			st.add_vertex(v00); st.add_vertex(v11); st.add_vertex(v01)

	st.generate_normals()
	var terrain_mi := MeshInstance3D.new()
	terrain_mi.name = "ArcticValleyTerrain"
	terrain_mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.96, 1.0)
	mat.roughness = 0.90
	terrain_mi.material_override = mat
	add_child(terrain_mi)


# ==============================================================================
# FALLING SNOW PARTICLES (Compatibility-Safe)
# ==============================================================================
func _setup_snowfall() -> void:
	var p := GPUParticles3D.new()
	p.name = "ArcticSnowfall"
	p.amount = 900
	p.lifetime = 5.5
	p.preprocess = 2.0
	p.visibility_aabb = AABB(Vector3(-90.0, -45.0, -90.0), Vector3(180.0, 90.0, 180.0))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(65.0, 18.0, 65.0)
	pmat.direction = Vector3(0.28, -1.0, 0.14)
	pmat.spread = 16.0
	pmat.initial_velocity_min = 4.0
	pmat.initial_velocity_max = 7.5
	pmat.gravity = Vector3(0.0, -1.2, 0.0)
	pmat.scale_min = 0.65
	pmat.scale_max = 1.45
	p.process_material = pmat

	var qmesh := QuadMesh.new()
	qmesh.size = Vector2(0.26, 0.26)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(0.96, 0.99, 1.0, 0.85)
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmesh.material = qmat
	p.draw_pass_1 = qmesh

	add_child(p)
	_snow_particles = p


# ==============================================================================
# BLENDER .GLB PROP LOADER + PROCEDURAL FALLBACKS
# ==============================================================================
func _instantiate_prop(prop_name: String) -> Node3D:
	if not _prop_cache.has(prop_name):
		var path: String = "%s/%s.glb" % [props_folder, prop_name]
		if ResourceLoader.exists(path):
			_prop_cache[prop_name] = load(path)
		else:
			_prop_cache[prop_name] = null

	var res: Variant = _prop_cache[prop_name]
	if res is PackedScene:
		return (res as PackedScene).instantiate() as Node3D

	return _build_fallback_prop(prop_name)


func _build_fallback_prop(prop_name: String) -> Node3D:
	var root := Node3D.new()
	root.name = prop_name + "_Fallback"

	var make_m := func(mesh: Mesh, col: Color, pos: Vector3, rough: float = 0.75, emit: float = 0.0) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = pos
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = rough
		if emit > 0.0:
			mat.emission_enabled = true
			mat.emission = col
			mat.emission_energy_multiplier = emit
		mi.material_override = mat
		return mi

	match prop_name:
		"iglu":
			var sph := SphereMesh.new(); sph.radius = 3.0; sph.height = 3.2; sph.is_hemisphere = true
			root.add_child(make_m.call(sph, Color(0.94, 0.97, 1.0), Vector3.ZERO, 0.85))
			var tun := BoxMesh.new(); tun.size = Vector3(1.8, 1.7, 1.8)
			root.add_child(make_m.call(tun, Color(0.84, 0.92, 0.98), Vector3(0.0, 0.85, -2.8), 0.75))
		"pino_nevado":
			var tr := CylinderMesh.new(); tr.top_radius = 0.35; tr.bottom_radius = 0.45; tr.height = 2.4
			root.add_child(make_m.call(tr, Color(0.32, 0.19, 0.11), Vector3(0.0, 1.2, 0.0), 0.9))
			for i in range(3):
				var cone := CylinderMesh.new()
				cone.top_radius = 0.05; cone.bottom_radius = 2.8 - i * 0.65; cone.height = 2.6
				root.add_child(make_m.call(cone, Color(0.10, 0.35, 0.22), Vector3(0.0, 2.8 + i * 1.9, 0.0), 0.8))
				var snow := CylinderMesh.new()
				snow.top_radius = 0.02; snow.bottom_radius = 1.9 - i * 0.45; snow.height = 1.3
				root.add_child(make_m.call(snow, Color(0.96, 0.99, 1.0), Vector3(0.0, 3.55 + i * 1.9, 0.0), 0.85))
		"iceberg":
			var spire := CylinderMesh.new(); spire.top_radius = 0.4; spire.bottom_radius = 4.2; spire.height = 11.5; spire.radial_segments = 6
			root.add_child(make_m.call(spire, Color(0.45, 0.80, 0.97), Vector3(0.0, 5.75, 0.0), 0.2))
		"poste_polo_norte":
			var pole := CylinderMesh.new(); pole.top_radius = 0.2; pole.bottom_radius = 0.24; pole.height = 5.4
			root.add_child(make_m.call(pole, Color(0.86, 0.13, 0.16), Vector3(0.0, 2.7, 0.0), 0.4))
			var lamp := SphereMesh.new(); lamp.radius = 0.45; lamp.height = 0.9
			root.add_child(make_m.call(lamp, Color(1.0, 0.88, 0.45), Vector3(0.0, 5.6, 0.0), 0.2, 2.0))
		"muneco_nieve":
			for pair in [[0.9, 0.9], [2.0, 0.68], [2.85, 0.48]]:
				var s := SphereMesh.new(); s.radius = pair[1]; s.height = pair[1] * 2.0
				root.add_child(make_m.call(s, Color(0.96, 0.98, 1.0), Vector3(0.0, pair[0], 0.0), 0.85))
			var hat := CylinderMesh.new(); hat.top_radius = 0.35; hat.bottom_radius = 0.38; hat.height = 0.65
			root.add_child(make_m.call(hat, Color(0.1, 0.1, 0.12), Vector3(0.0, 3.55, 0.0), 0.6))
		"arco_meta_pinguino":
			var span: float = 8.2
			for side in [-1.0, 1.0]:
				var pil := CylinderMesh.new(); pil.top_radius = 0.65; pil.bottom_radius = 0.72; pil.height = 9.2
				root.add_child(make_m.call(pil, Color(0.85, 0.13, 0.16), Vector3(side * span, 4.6, 0.0), 0.4))
			var beam := BoxMesh.new(); beam.size = Vector3(span * 2.15, 1.3, 1.2)
			root.add_child(make_m.call(beam, Color(0.48, 0.83, 0.98), Vector3(0.0, 9.4, 0.0), 0.25))

	return root


# ==============================================================================
# AUTOMATED PROP PLACEMENT
# ==============================================================================
func _place_start_arch() -> void:
	var f0: Dictionary = _track.sample_frame(0.0)
	var arch: Node3D = _instantiate_prop("arco_meta_pinguino")
	arch.name = "StartFinishArch"

	# Scale arch cleanly to match the track's fast+medium width (defaults to ~15m)
	var desired_half_span: float = _track.center_half_width + _track.border_width + 0.7
	var scale_x: float = desired_half_span / 8.2
	arch.scale = Vector3(scale_x, maxf(0.85, scale_x), maxf(0.85, scale_x))
	arch.transform = Transform3D(Basis.looking_at(f0["forward"], f0["up"]) * Basis.from_scale(arch.scale), f0["pos"])
	add_child(arch)


func _place_trackside_lanterns() -> void:
	var holder := Node3D.new()
	holder.name = "NorthPoleLanterns"
	add_child(holder)

	var total_len: float = _track.get_total_length()
	var spacing: float = 48.0
	var count: int = int(total_len / spacing)
	var offset_x: float = _track.get_total_half_width() + _track.wall_thickness + 1.8

	for i in range(1, count):
		var f: Dictionary = _track.sample_frame(float(i) * spacing)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var post: Node3D = _instantiate_prop("poste_polo_norte")
		var p_pos: Vector3 = (f["pos"] as Vector3) + (f["right"] as Vector3) * (side * offset_x)
		post.position = Vector3(p_pos.x, p_pos.y - 0.35, p_pos.z)
		post.scale = Vector3.ONE * prop_scale_multiplier
		holder.add_child(post)


func _scatter_arctic_props() -> void:
	var holder := Node3D.new()
	holder.name = "ArcticProps"
	add_child(holder)

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	var frames: Array[Dictionary] = _track.get_sampled_frames()
	var safe_clearance: float = _track.get_total_half_width() + _track.wall_thickness + 9.0
	var placed_positions: Array[Vector3] = []

	var plan: Array[Dictionary] = [
		{"name": "iglu", "count": 10, "min_r": 0.0, "max_r": 215.0, "s_min": 0.95, "s_max": 1.35, "sep": 24.0},
		{"name": "muneco_nieve", "count": 14, "min_r": 0.0, "max_r": 195.0, "s_min": 0.90, "s_max": 1.25, "sep": 14.0},
		{"name": "pino_nevado", "count": 60, "min_r": 0.0, "max_r": 255.0, "s_min": 0.85, "s_max": 1.65, "sep": 11.0},
		{"name": "iceberg", "count": 30, "min_r": 65.0, "max_r": 280.0, "s_min": 1.00, "s_max": 2.20, "sep": 22.0},
	]

	for entry in plan:
		var spawned: int = 0
		var attempts: int = 0
		var target: int = int(entry["count"])
		var min_sep: float = float(entry["sep"])
		var prop_name: String = str(entry["name"])

		while spawned < target and attempts < target * 25:
			attempts += 1
			var angle: float = rng.randf() * TAU
			var dist: float = sqrt(rng.randf()) * float(entry["max_r"])
			if dist < float(entry["min_r"]):
				continue

			var cand := Vector3(cos(angle) * dist, _track.valley_floor_y, sin(angle) * dist)

			# Ensure zero overlap with the track corridor
			var too_close: bool = false
			for k in range(0, frames.size(), 2):
				var tp: Vector3 = frames[k]["pos"] as Vector3
				if Vector2(cand.x - tp.x, cand.z - tp.z).length() < safe_clearance:
					too_close = true
					break
			if too_close:
				continue

			# Ensure spacing between props
			for pp in placed_positions:
				if Vector2(cand.x - pp.x, cand.z - pp.z).length() < min_sep:
					too_close = true
					break
			if too_close:
				continue

			var prop: Node3D = _instantiate_prop(prop_name)
			var s: float = rng.randf_range(float(entry["s_min"]), float(entry["s_max"])) * prop_scale_multiplier
			prop.position = cand
			prop.rotation.y = rng.randf() * TAU
			prop.scale = Vector3.ONE * s
			holder.add_child(prop)

			placed_positions.append(cand)
			spawned += 1
