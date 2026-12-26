extends Node3D
class_name UnderwaterScenery

@export_node_path("Path3D") var track_path: NodePath = NodePath("../Pista")
@export var props_folder: String = "res://assets/props/submarino"
@export var random_seed: int = 2026
@export var enable_bubbles: bool = true
@export var water_surface_y: float = 45.0
@export var fog_density: float = 0.011
## Brightness of the lights that only affect the karts.
@export var energia_luz_karts: float = 0.6
@export var prop_scale_multiplier: float = 1.0

var _track: Node = null
var _bubbles: GPUParticles3D = null
var _water_ceiling: MeshInstance3D = null
var _prop_cache: Dictionary = {}
var _time: float = 0.0


func _ready() -> void:
	# Defer one frame so Pista._ready() finishes first regardless of tree order
	call_deferred("_build_all")


func _process(delta: float) -> void:
	_time += delta

	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return

	if _bubbles and is_instance_valid(_bubbles):
		_bubbles.global_position = Vector3(
			cam.global_position.x,
			cam.global_position.y - 4.0,
			cam.global_position.z
		)

	if _water_ceiling and is_instance_valid(_water_ceiling):
		# Gently undulate the overhead water plane
		_water_ceiling.position = Vector3(
			cam.global_position.x,
			water_surface_y + sin(_time * 1.4) * 0.4,
			cam.global_position.z
		)


func _build_all() -> void:
	_track = get_node_or_null(track_path)
	if _track == null:
		_track = get_tree().get_first_node_in_group("pista")
	if _track == null:
		push_error("UnderwaterScenery could not find Pista track node.")
		return

	_setup_underwater_lighting_and_fog()
	_build_seabed_terrain()
	_build_water_surface_canopy()
	if enable_bubbles:
		_setup_bubbles()
	_place_start_arch()
	_place_trackside_beacons()
	_scatter_underwater_props()


# ==============================================================================
# DEEP WATER LIGHTING, SKY & FOG
# ==============================================================================
func _setup_underwater_lighting_and_fog() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.01, 0.06, 0.12)
	sky_mat.sky_horizon_color = Color(0.02, 0.12, 0.20)
	sky_mat.ground_bottom_color = Color(0.01, 0.04, 0.08)
	sky_mat.ground_horizon_color = Color(0.02, 0.10, 0.16)
	sky_mat.sun_angle_max = 10.0
	sky.sky_material = sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.06, 0.20, 0.30)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_ACES

	# Moody deep-water fog with low energy so distant shapes sink into dark blue-teal
	env.fog_enabled = true
	env.fog_light_color = Color(0.02, 0.12, 0.20)
	env.fog_light_energy = 0.40
	env.fog_density = maxf(fog_density, 0.013)
	env.fog_sky_affect = 0.90

	var we := WorldEnvironment.new()
	we.name = "UnderwaterWorldEnvironment"
	we.environment = env
	add_child(we)

	# Distant, diffused overhead light with shadows off for a deep-sea feel
	var sun := DirectionalLight3D.new()
	sun.name = "UnderwaterDistantLight"
	sun.light_color = Color(0.28, 0.56, 0.72)
	sun.light_energy = 0.42
	sun.shadow_enabled = false
	sun.rotation_degrees = Vector3(-82.0, 15.0, 0.0)
	add_child(sun)

	_iluminar_karts()


## Two opposite lights that only affect the karts, so they stand out from any side.
func _iluminar_karts() -> void:
	for giro: float in [0.0, 180.0]:
		var luz := DirectionalLight3D.new()
		luz.name = "LuzKarts%d" % int(giro)
		luz.rotation_degrees = Vector3(-50.0, giro, 0.0)
		luz.light_color = Color(0.85, 0.95, 1.0)
		luz.light_energy = energia_luz_karts
		luz.light_cull_mask = 1 << (Piloto.CAPA_KARTS - 1)
		luz.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(luz)



# ==============================================================================
# SEABED FLOOR & SURROUNDING TRENCH / REEFS
# ==============================================================================
func _build_seabed_terrain() -> void:
	var frames: Array = _track.get_sampled_frames()
	var clearance: float = _track.get_total_half_width() + 14.0
	var base_y: float = float(_track.valley_floor_y) if ("valley_floor_y" in _track) else -2.0

	var grid_size: float = 780.0
	var divs: int = 84
	var step: float = grid_size / float(divs)
	var half: float = grid_size * 0.5

	var heights: Array[float] = []
	heights.resize((divs + 1) * (divs + 1))

	for iz in range(divs + 1):
		var z: float = -half + float(iz) * step
		for ix in range(divs + 1):
			var x: float = -half + float(ix) * step
			var min_d2: float = 1e12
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
				var blend: float = clampf((dist_to_track - clearance) / 42.0, 0.0, 1.0)
				var ripples: float = (sin(x * 0.04) * cos(z * 0.035) + 0.5 * sin((x - z) * 0.06)) * 4.5
				var radial: float = Vector2(x, z).length()
				var reef_ridge: float = maxf(0.0, (radial - 190.0) * 0.35) * (0.65 + 0.5 * absf(cos(atan2(z, x) * 6.0)))
				y = base_y + blend * (ripples + reef_ridge)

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

			st.add_vertex(v00); st.add_vertex(v10); st.add_vertex(v11)
			st.add_vertex(v00); st.add_vertex(v11); st.add_vertex(v01)

	st.generate_normals()
	var terrain_mi := MeshInstance3D.new()
	terrain_mi.name = "UnderwaterSeabedTerrain"
	terrain_mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.36, 0.42)
	mat.roughness = 0.92
	terrain_mi.material_override = mat
	add_child(terrain_mi)


# ==============================================================================
# OVERHEAD WATER SURFACE
# ==============================================================================
func _build_water_surface_canopy() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(360.0, 360.0)
	plane.subdivide_width = 24
	plane.subdivide_depth = 24

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.24, 0.36, 0.14)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission = Color(0.04, 0.18, 0.28)
	mat.emission_energy_multiplier = 0.15

	var wc := MeshInstance3D.new()
	wc.name = "WaterSurfaceCeiling"
	wc.mesh = plane
	wc.material_override = mat
	wc.position = Vector3(0.0, water_surface_y, 0.0)
	add_child(wc)
	_water_ceiling = wc


# ==============================================================================
# RISING BUBBLE PARTICLES
# ==============================================================================
func _setup_bubbles() -> void:
	var p := GPUParticles3D.new()
	p.name = "UnderwaterBubbles"
	p.amount = 750
	p.lifetime = 5.0
	p.preprocess = 2.0
	p.visibility_aabb = AABB(Vector3(-80.0, -30.0, -80.0), Vector3(160.0, 80.0, 160.0))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(55.0, 14.0, 55.0)
	pmat.direction = Vector3(0.12, 1.0, 0.08)
	pmat.spread = 22.0
	pmat.initial_velocity_min = 2.2
	pmat.initial_velocity_max = 5.2
	pmat.gravity = Vector3(0.0, 0.8, 0.0)
	pmat.scale_min = 0.45
	pmat.scale_max = 1.35
	p.process_material = pmat

	var smesh := SphereMesh.new()
	smesh.radius = 0.16
	smesh.height = 0.32
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.75, 0.96, 1.0, 0.65)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.roughness = 0.05
	smesh.material = smat
	p.draw_pass_1 = smesh

	add_child(p)
	_bubbles = p


# ==============================================================================
# PROP LOADER + PROCEDURAL FALLBACKS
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
		"coral":
			for i in range(4):
				var branch := CylinderMesh.new()
				branch.top_radius = 0.25
				branch.bottom_radius = 0.55
				branch.height = 2.6 + float(i % 2) * 0.9
				var ang: float = float(i) * (TAU / 4.0)
				var m: MeshInstance3D = make_m.call(branch, Color(0.95, 0.42, 0.52), Vector3(cos(ang) * 0.7, branch.height * 0.5, sin(ang) * 0.7), 0.7)
				m.rotation_degrees = Vector3(cos(ang) * 14.0, 0.0, sin(ang) * 14.0)
				root.add_child(m)
		"kelp":
			var stalk := CylinderMesh.new()
			stalk.top_radius = 0.12
			stalk.bottom_radius = 0.22
			stalk.height = 6.5
			root.add_child(make_m.call(stalk, Color(0.12, 0.58, 0.36), Vector3(0.0, 3.25, 0.0), 0.65))
		"ruina_columna":
			var col := CylinderMesh.new()
			col.top_radius = 1.15
			col.bottom_radius = 1.3
			col.height = 7.5
			col.radial_segments = 12
			root.add_child(make_m.call(col, Color(0.32, 0.46, 0.50), Vector3(0.0, 3.75, 0.0), 0.85))
		"roca_marina":
			var rock := SphereMesh.new()
			rock.radius = 2.4
			rock.height = 3.2
			rock.radial_segments = 8
			rock.rings = 5
			root.add_child(make_m.call(rock, Color(0.20, 0.34, 0.42), Vector3(0.0, 1.1, 0.0), 0.88))
		"baliza_submarina":
			var pole := CylinderMesh.new()
			pole.top_radius = 0.22
			pole.bottom_radius = 0.28
			pole.height = 5.2
			root.add_child(make_m.call(pole, Color(0.14, 0.68, 0.82), Vector3(0.0, 2.6, 0.0), 0.4))
			var light := SphereMesh.new()
			light.radius = 0.42
			light.height = 0.84
			root.add_child(make_m.call(light, Color(0.35, 0.95, 1.0), Vector3(0.0, 5.4, 0.0), 0.15, 2.2))
		"arco_meta_submarino":
			var span: float = 8.2
			for side in [-1.0, 1.0]:
				var pil := CylinderMesh.new()
				pil.top_radius = 0.65
				pil.bottom_radius = 0.75
				pil.height = 9.0
				root.add_child(make_m.call(pil, Color(0.16, 0.65, 0.82), Vector3(side * span, 4.5, 0.0), 0.35))
			var beam := BoxMesh.new()
			beam.size = Vector3(span * 2.15, 1.2, 1.2)
			root.add_child(make_m.call(beam, Color(0.25, 0.88, 0.96), Vector3(0.0, 9.2, 0.0), 0.2, 0.8))

	return root


# ==============================================================================
# AUTOMATED PROP PLACEMENT
# ==============================================================================
func _place_start_arch() -> void:
	var f0: Dictionary = _track.sample_frame(0.0)
	var arch: Node3D = _instantiate_prop("arco_meta_submarino")
	arch.name = "UnderwaterStartArch"

	var desired_half_span: float = float(_track.center_half_width) + float(_track.border_width) + 0.7
	var scale_x: float = desired_half_span / 8.2
	arch.scale = Vector3(scale_x, maxf(0.85, scale_x), maxf(0.85, scale_x))
	arch.transform = Transform3D(Basis.looking_at(f0["forward"], f0["up"]) * Basis.from_scale(arch.scale), f0["pos"])
	add_child(arch)


func _place_trackside_beacons() -> void:
	var holder := Node3D.new()
	holder.name = "UnderwaterBeacons"
	add_child(holder)

	var total_len: float = float(_track.get_total_length())
	var spacing: float = 48.0
	var count: int = int(total_len / spacing)
	var offset_x: float = float(_track.get_total_half_width()) + float(_track.wall_thickness) + 1.8

	for i in range(1, count):
		var f: Dictionary = _track.sample_frame(float(i) * spacing)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var post: Node3D = _instantiate_prop("baliza_submarina")
		var p_pos: Vector3 = (f["pos"] as Vector3) + (f["right"] as Vector3) * (side * offset_x)
		post.position = Vector3(p_pos.x, p_pos.y - 0.35, p_pos.z)
		post.scale = Vector3.ONE * prop_scale_multiplier
		holder.add_child(post)


func _scatter_underwater_props() -> void:
	var holder := Node3D.new()
	holder.name = "UnderwaterProps"
	add_child(holder)

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	var frames: Array = _track.get_sampled_frames()
	var safe_clearance: float = float(_track.get_total_half_width()) + float(_track.wall_thickness) + 9.0
	var base_y: float = float(_track.valley_floor_y) if ("valley_floor_y" in _track) else -2.0
	var placed_positions: Array[Vector3] = []

	var plan: Array[Dictionary] = [
		{"name": "coral", "count": 24, "min_r": 0.0, "max_r": 210.0, "s_min": 0.85, "s_max": 1.45, "sep": 14.0},
		{"name": "kelp", "count": 45, "min_r": 0.0, "max_r": 245.0, "s_min": 0.80, "s_max": 1.50, "sep": 10.0},
		{"name": "ruina_columna", "count": 16, "min_r": 25.0, "max_r": 230.0, "s_min": 0.90, "s_max": 1.65, "sep": 22.0},
		{"name": "roca_marina", "count": 32, "min_r": 40.0, "max_r": 270.0, "s_min": 1.00, "s_max": 2.10, "sep": 18.0},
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

			var cand := Vector3(cos(angle) * dist, base_y, sin(angle) * dist)

			var too_close: bool = false
			for k in range(0, frames.size(), 2):
				var tp: Vector3 = frames[k]["pos"] as Vector3
				if Vector2(cand.x - tp.x, cand.z - tp.z).length() < safe_clearance:
					too_close = true
					break
			if too_close:
				continue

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
