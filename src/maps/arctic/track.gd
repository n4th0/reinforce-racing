extends Path3D
class_name ArcticTrack

# ==============================================================================
# INSPECTOR PARAMETERS — All parametric so you can rescale when the kart arrives
# ==============================================================================
@export_group("Track Geometry")
## Scales all hill elevations. Set to 0.0 anytime for a completely flat track.
@export_range(0.0, 1.5, 0.05) var hill_height_scale: float = 1.0
@export var center_half_width: float = 5.0   # Center fast strip = 10 m wide
@export var border_width: float = 2.5        # Medium strip on each side
@export var outer_width: float = 6.5         # Deep snow off-track on each side
@export var wall_height: float = 3.0
@export var wall_thickness: float = 1.4
@export var sample_spacing: float = 2.5      # Lower = smoother hills/curves
@export var valley_floor_y: float = -3.0     # Embankment skirt drops down to here

@export_group("Speed & Ice Mechanics (Published to Agent)")
@export var mult_rapida: float = 1.0
@export var mult_media: float = 0.7
@export var mult_lenta: float = 0.3
@export var slippery_grip_multiplier: float = 0.25
@export var slippery_speed_multiplier: float = 1.08
@export var boost_multiplier: float = 1.55
@export var boost_duration: float = 1.5
@export var ramp_jump_impulse: float = 6.5

@export_group("Arctic Palette (Compatibility-Safe PBR)")
@export var color_rapida: Color = Color(0.56, 0.84, 0.98)   # Polished glacial ice
@export var color_media: Color = Color(0.84, 0.93, 0.99)    # Packed snow shoulders
@export var color_lenta: Color = Color(0.95, 0.98, 1.00)    # Deep powder snow
@export var color_muro: Color = Color(0.70, 0.88, 0.98)     # Ice barrier walls
@export var color_skirt: Color = Color(0.89, 0.95, 0.99)    # Snow embankment skirt
@export var color_slippery: Color = Color(0.28, 0.78, 1.00, 0.88)
@export var color_boost: Color = Color(1.00, 0.74, 0.14)

@export_group("Track Layout (3D Control Points)")
## Custom ~960 m North Pole circuit with gentle hills (max grade ~7 deg) and zero curve pinching.
@export var control_points: PackedVector3Array = PackedVector3Array([
	Vector3(-90.0, 0.0, 115.0),   # 0: Start straight entry (flat)
	Vector3(25.0, 0.0, 115.0),    # 1: Start straight end (flat)
	Vector3(125.0, 1.0, 95.0),    # 2: Fast sweeper into Frozen Bowl
	Vector3(185.0, 5.0, 30.0),    # 3: Frozen Bowl apex (climbing)
	Vector3(175.0, 11.0, -55.0),  # 4: Snow Hill climb
	Vector3(105.0, 12.0, -120.0), # 5: Snow Hill crest (+12 m)
	Vector3(10.0, 7.0, -125.0),   # 6: Downhill rush
	Vector3(-75.0, 3.0, -90.0),   # 7: Iceberg Pass entry
	Vector3(-105.0, 5.0, -25.0),  # 8: Iceberg Pass mid-ridge
	Vector3(-165.0, 3.0, 25.0),   # 9: Wide S-bend west
	Vector3(-155.0, 1.0, 90.0),   # 10: Final sweeper onto start straight
])

## Slippery ice patches expressed as [start_progress, end_progress] in 0.0..1.0
@export var slippery_zones_progress: Array[Vector2] = [
	Vector2(0.20, 0.28), # Frozen Bowl turn
	Vector2(0.52, 0.60), # Downhill off Snow Hill
	Vector2(0.75, 0.83), # Iceberg Pass S-curve
]

## Boost/jump ramp centers expressed as progress in 0.0..1.0
@export var boost_ramps_progress: PackedFloat32Array = PackedFloat32Array([
	0.11, # End of start straight
	0.44, # Approaching Snow Hill crest
	0.91, # Final sprint toward finish line
])

@export var num_checkpoints: int = 7

# ==============================================================================
# RUNTIME DATA
# ==============================================================================
var _total_length: float = 0.0
var _frames: Array[Dictionary] = []
var _generated_root: Node3D = null
var _punto_inicio: Marker3D = null


func _ready() -> void:
	add_to_group("pista")
	rebuild_track()


func rebuild_track() -> void:
	if _generated_root and is_instance_valid(_generated_root):
		_generated_root.queue_free()

	_generated_root = Node3D.new()
	_generated_root.name = "GeneratedTrack"
	add_child(_generated_root)

	_build_smooth_closed_curve()
	_sample_track_frames()
	_build_road_strips()
	_build_walls_and_skirts()
	_build_start_line_and_checkpoints()
	_build_slippery_patches()
	_build_boost_ramps()

	print("Pista Artica lista: %.1f m | %d tramos | hills=%.2fx | %d zonas hielo | %d rampas turbo" % [
		_total_length, _frames.size(), hill_height_scale, slippery_zones_progress.size(), boost_ramps_progress.size()
	])


# ==============================================================================
# CURVE & ZERO-TWIST 3D FRAME SAMPLING
# ==============================================================================
func _build_smooth_closed_curve() -> void:
	var c := Curve3D.new()
	c.bake_interval = 1.0
	var n: int = control_points.size()
	if n < 3:
		push_error("ArcticTrack needs at least 3 control_points.")
		return

	var scaled_pts: Array[Vector3] = []
	for p in control_points:
		scaled_pts.append(Vector3(p.x, p.y * hill_height_scale, p.z))

	var handle_factor: float = 0.22
	for i in range(n):
		var prev_p: Vector3 = scaled_pts[(i - 1 + n) % n]
		var curr_p: Vector3 = scaled_pts[i]
		var next_p: Vector3 = scaled_pts[(i + 1) % n]
		var tangent_vec: Vector3 = (next_p - prev_p) * handle_factor
		c.add_point(curr_p, -tangent_vec, tangent_vec)

	# Close the loop smoothly by repeating point 0 with identical handles
	var first_in: Vector3 = c.get_point_in(0)
	var first_out: Vector3 = c.get_point_out(0)
	c.add_point(scaled_pts[0], first_in, first_out)

	self.curve = c
	_total_length = c.get_baked_length()


func _sample_track_frames() -> void:
	_frames.clear()
	var count: int = maxi(32, int(round(_total_length / sample_spacing)))
	var step: float = _total_length / float(count)

	for i in range(count):
		var d: float = float(i) * step
		_frames.append(sample_frame(d))


## Returns world-space frame {pos, forward, right, up, dist, progress} at any curve distance.
func sample_frame(dist: float) -> Dictionary:
	var d: float = fposmod(dist, _total_length)
	var d_prev: float = fposmod(d - 0.6, _total_length)
	var d_next: float = fposmod(d + 0.6, _total_length)

	var p_local: Vector3 = curve.sample_baked(d, true)
	var p_prev: Vector3 = curve.sample_baked(d_prev, true)
	var p_next: Vector3 = curve.sample_baked(d_next, true)

	var forward_local: Vector3 = (p_next - p_prev).normalized()
	if forward_local.length_squared() < 0.0001:
		forward_local = Vector3.FORWARD

	# World-Up horizontal right vector keeps road level side-to-side (zero banking twist)
	var right_local: Vector3 = forward_local.cross(Vector3.UP)
	if right_local.length_squared() < 0.0001:
		right_local = Vector3.RIGHT
	else:
		right_local = right_local.normalized()

	var up_local: Vector3 = right_local.cross(forward_local).normalized()

	return {
		"pos": to_global(p_local),
		"pos_local": p_local,
		"forward": (global_transform.basis * forward_local).normalized(),
		"right": (global_transform.basis * right_local).normalized(),
		"up": (global_transform.basis * up_local).normalized(),
		"dist": d,
		"progress": d / _total_length if _total_length > 0.0 else 0.0,
	}


func get_total_length() -> float:
	return _total_length


func get_total_half_width() -> float:
	return center_half_width + border_width + outer_width


func get_sampled_frames() -> Array[Dictionary]:
	return _frames


# ==============================================================================
# MESH BUILDERS (5 SPEED STRIPS, WALLS, EMBANKMENT SKIRTS)
# ==============================================================================
func _make_material(col: Color, roughness: float, metallic: float = 0.0,
		transparent: bool = false, emission_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = roughness
	mat.metallic = metallic
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = emission_energy
	return mat


## Adds a CW-wound quad (front face matches `normal` in Godot 4 right-handed CW convention)
func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		normal: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2) -> void:
	# Triangle 1: a -> d -> c
	st.set_normal(normal); st.set_uv(uv_a); st.add_vertex(a)
	st.set_normal(normal); st.set_uv(uv_d); st.add_vertex(d)
	st.set_normal(normal); st.set_uv(uv_c); st.add_vertex(c)
	# Triangle 2: a -> c -> b
	st.set_normal(normal); st.set_uv(uv_a); st.add_vertex(a)
	st.set_normal(normal); st.set_uv(uv_c); st.add_vertex(c)
	st.set_normal(normal); st.set_uv(uv_b); st.add_vertex(b)


func _create_strip_body(strip_name: String, x0: float, x1: float, mat: StandardMaterial3D,
		group_name: String, speed_mult: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n: int = _frames.size()
	for i in range(n):
		var f0: Dictionary = _frames[i]
		var f1: Dictionary = _frames[(i + 1) % n]

		var p0: Vector3 = f0["pos_local"]
		var r0: Vector3 = f0["right"]
		var u0: Vector3 = f0["up"]

		var p1: Vector3 = f1["pos_local"]
		var r1: Vector3 = f1["right"]
		var u1: Vector3 = f1["up"]

		var a: Vector3 = p0 + r0 * x0
		var b: Vector3 = p0 + r0 * x1
		var c: Vector3 = p1 + r1 * x1
		var d: Vector3 = p1 + r1 * x0
		var norm: Vector3 = (u0 + u1).normalized()

		var v0: float = float(f0["dist"]) * 0.1
		var v1: float = v0 + sample_spacing * 0.1
		_add_quad(st, a, b, c, d, norm, Vector2(0, v0), Vector2(1, v0), Vector2(1, v1), Vector2(0, v1))

	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.name = strip_name + "_Mesh"
	mi.mesh = mesh
	mi.material_override = mat

	var body := StaticBody3D.new()
	body.name = strip_name
	body.add_to_group(group_name)
	body.set_meta("zone", group_name)
	body.set_meta("speed_multiplier", speed_mult)
	body.add_child(mi)

	var shape: ConcavePolygonShape3D = mesh.create_trimesh_shape()
	shape.backface_collision = true
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)

	_generated_root.add_child(body)


func _build_road_strips() -> void:
	var mat_fast := _make_material(color_rapida, 0.16, 0.06)
	var mat_med := _make_material(color_media, 0.72, 0.0)
	var mat_slow := _make_material(color_lenta, 0.92, 0.0)

	var w_c: float = center_half_width
	var w_m: float = w_c + border_width
	var w_o: float = w_m + outer_width

	# 5 symmetric strips: outer L | border L | center | border R | outer R
	_create_strip_body("ZonaLenta_Izq", -w_o, -w_m, mat_slow, "zona_lenta", mult_lenta)
	_create_strip_body("ZonaMedia_Izq", -w_m, -w_c, mat_med, "zona_media", mult_media)
	_create_strip_body("ZonaRapida_Centro", -w_c, w_c, mat_fast, "zona_rapida", mult_rapida)
	_create_strip_body("ZonaMedia_Der", w_c, w_m, mat_med, "zona_media", mult_media)
	_create_strip_body("ZonaLenta_Der", w_m, w_o, mat_slow, "zona_lenta", mult_lenta)

	# Crisp racing edge guide lines along center strip edges (visual clarity)
	_build_lane_stripe(-w_c + 0.12, -w_c + 0.42)
	_build_lane_stripe(w_c - 0.42, w_c - 0.12)


func _build_lane_stripe(x0: float, x1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = _frames.size()
	for i in range(n):
		var f0: Dictionary = _frames[i]
		var f1: Dictionary = _frames[(i + 1) % n]
		var lift0: Vector3 = f0["up"] * 0.025
		var lift1: Vector3 = f1["up"] * 0.025
		var a: Vector3 = f0["pos_local"] + f0["right"] * x0 + lift0
		var b: Vector3 = f0["pos_local"] + f0["right"] * x1 + lift0
		var c: Vector3 = f1["pos_local"] + f1["right"] * x1 + lift1
		var d: Vector3 = f1["pos_local"] + f1["right"] * x0 + lift1
		var norm: Vector3 = (f0["up"] + f1["up"]).normalized()
		_add_quad(st, a, b, c, d, norm, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN)

	var mi := MeshInstance3D.new()
	mi.name = "LaneStripe"
	mi.mesh = st.commit()
	mi.material_override = _make_material(Color(0.95, 0.99, 1.0), 0.3, 0.0, false, 0.12)
	_generated_root.add_child(mi)


func _build_walls_and_skirts() -> void:
	var w_o: float = get_total_half_width()
	var mat_wall := _make_material(color_muro, 0.28, 0.05)
	var mat_skirt := _make_material(color_skirt, 0.88, 0.0)

	for side in [-1.0, 1.0]:
		var st_wall := SurfaceTool.new()
		st_wall.begin(Mesh.PRIMITIVE_TRIANGLES)

		var st_skirt := SurfaceTool.new()
		st_skirt.begin(Mesh.PRIMITIVE_TRIANGLES)

		var n: int = _frames.size()
		for i in range(n):
			var f0: Dictionary = _frames[i]
			var f1: Dictionary = _frames[(i + 1) % n]

			var p0: Vector3 = f0["pos_local"]
			var r0: Vector3 = f0["right"]
			var p1: Vector3 = f1["pos_local"]
			var r1: Vector3 = f1["right"]

			var x_in: float = side * w_o
			var x_out: float = side * (w_o + wall_thickness)
			var x_skirt_foot: float = side * (w_o + wall_thickness + 6.5)

			var in_b0: Vector3 = p0 + r0 * x_in
			var in_t0: Vector3 = in_b0 + Vector3.UP * wall_height
			var in_b1: Vector3 = p1 + r1 * x_in
			var in_t1: Vector3 = in_b1 + Vector3.UP * wall_height

			var out_b0: Vector3 = p0 + r0 * x_out
			var out_t0: Vector3 = out_b0 + Vector3.UP * wall_height
			var out_b1: Vector3 = p1 + r1 * x_out
			var out_t1: Vector3 = out_b1 + Vector3.UP * wall_height

			var foot0: Vector3 = Vector3((p0 + r0 * x_skirt_foot).x, valley_floor_y, (p0 + r0 * x_skirt_foot).z)
			var foot1: Vector3 = Vector3((p1 + r1 * x_skirt_foot).x, valley_floor_y, (p1 + r1 * x_skirt_foot).z)

			var n_in: Vector3 = (-r0 * side).normalized()
			var n_out: Vector3 = (r0 * side).normalized()

			if side < 0.0:
				# Left wall: inner face looks +right, top looks +Y, outer looks -right
				_add_quad(st_wall, in_b0, in_t0, in_t1, in_b1, n_in, Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
				_add_quad(st_wall, out_t0, in_t0, in_t1, out_t1, Vector3.UP, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN)
				_add_quad(st_wall, out_t0, out_b0, out_b1, out_t1, n_out, Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
				_add_quad(st_skirt, out_b0, foot0, foot1, out_b1, (n_out + Vector3.UP * 0.6).normalized(),
						Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
			else:
				# Right wall: inner face looks -right, top looks +Y, outer looks +right
				_add_quad(st_wall, in_t0, in_b0, in_b1, in_t1, n_in, Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
				_add_quad(st_wall, in_t0, out_t0, out_t1, in_t1, Vector3.UP, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN)
				_add_quad(st_wall, out_b0, out_t0, out_t1, out_b1, n_out, Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
				_add_quad(st_skirt, foot0, out_b0, out_b1, foot1, (n_out + Vector3.UP * 0.6).normalized(),
						Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)

		# Solid wall collider
		var wall_mesh: ArrayMesh = st_wall.commit()
		var wall_mi := MeshInstance3D.new()
		wall_mi.mesh = wall_mesh
		wall_mi.material_override = mat_wall

		var wall_body := StaticBody3D.new()
		wall_body.name = "Muro_Izq" if side < 0.0 else "Muro_Der"
		wall_body.add_to_group("muro")
		wall_body.add_child(wall_mi)

		var wall_shape: ConcavePolygonShape3D = wall_mesh.create_trimesh_shape()
		wall_shape.backface_collision = true
		var wall_col := CollisionShape3D.new()
		wall_col.shape = wall_shape
		wall_body.add_child(wall_col)
		_generated_root.add_child(wall_body)

		# Visual snow embankment skirt (grounds elevated hills to the valley floor)
		var skirt_mi := MeshInstance3D.new()
		skirt_mi.name = "Embankment_Izq" if side < 0.0 else "Embankment_Der"
		skirt_mi.mesh = st_skirt.commit()
		skirt_mi.material_override = mat_skirt
		_generated_root.add_child(skirt_mi)


# ==============================================================================
# START POINT, FINISH LINE (META) & ORDERED CHECKPOINTS
# ==============================================================================
func _build_start_line_and_checkpoints() -> void:
	var f0: Dictionary = sample_frame(0.0)
	var start_basis := Basis.looking_at(f0["forward"], f0["up"])

	# Marker3D PuntoInicio facing -Z along the track forward direction
	_punto_inicio = Marker3D.new()
	_punto_inicio.name = "PuntoInicio"
	_punto_inicio.add_to_group("inicio")
	_punto_inicio.transform = Transform3D(start_basis, f0["pos_local"] + f0["up"] * 0.25)
	_generated_root.add_child(_punto_inicio)

	# Meta Area3D
	var meta_area := _create_gate_area("Meta", f0, "meta", -1)
	_generated_root.add_child(meta_area)

	# Visual checkered start/finish strip flush on the ice
	_build_checkered_finish_strip(f0, start_basis)

	# Ordered checkpoints evenly spaced around the circuit
	for i in range(num_checkpoints):
		var prog: float = float(i + 1) / float(num_checkpoints + 1)
		var f_cp: Dictionary = sample_frame(prog * _total_length)
		var cp_area := _create_gate_area("Checkpoint_%d" % i, f_cp, "checkpoint", i)
		cp_area.set_meta("progress", prog)
		_generated_root.add_child(cp_area)


func _create_gate_area(node_name: String, frame: Dictionary, group_name: String, cp_index: int) -> Area3D:
	var area := Area3D.new()
	area.name = node_name
	area.add_to_group(group_name)
	if cp_index >= 0:
		area.set_meta("checkpoint_index", cp_index)

	var gate_basis := Basis.looking_at(frame["forward"], frame["up"])
	area.transform = Transform3D(gate_basis, frame["pos_local"] + frame["up"] * 3.5)

	var box := BoxShape3D.new()
	box.size = Vector3(get_total_half_width() * 2.0, 8.0, 3.0)
	var col := CollisionShape3D.new()
	col.shape = box
	area.add_child(col)
	return area


func _build_checkered_finish_strip(frame: Dictionary, start_basis: Basis) -> void:
	var holder := Node3D.new()
	holder.name = "CheckeredFinishLine"
	holder.transform = Transform3D(start_basis, frame["pos_local"] + frame["up"] * 0.04)

	var mat_b := _make_material(Color(0.08, 0.09, 0.12), 0.35)
	var mat_w := _make_material(Color(0.97, 0.98, 1.00), 0.35)
	var cols: int = 10
	var rows: int = 2
	var total_w: float = (center_half_width + border_width) * 2.0
	var sq_w: float = total_w / float(cols)
	var sq_l: float = 1.4

	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(sq_w, 0.03, sq_l)

	for r in range(rows):
		for c in range(cols):
			var mi := MeshInstance3D.new()
			mi.mesh = box_mesh
			mi.material_override = mat_b if (r + c) % 2 == 0 else mat_w
			var x: float = -total_w * 0.5 + sq_w * (float(c) + 0.5)
			var z: float = -sq_l * 0.5 + float(r) * sq_l
			mi.position = Vector3(x, 0.0, z)
			holder.add_child(mi)

	_generated_root.add_child(holder)


# ==============================================================================
# ICE-SPECIFIC MECHANICS: SLIPPERY ICE PATCHES & BOOST/JUMP RAMPS
# ==============================================================================
func _build_slippery_patches() -> void:
	var mat_slip := _make_material(color_slippery, 0.04, 0.12, true, 0.22)
	var patch_half_w: float = center_half_width * 0.88

	for idx in range(slippery_zones_progress.size()):
		var span: Vector2 = slippery_zones_progress[idx]
		var d_start: float = span.x * _total_length
		var d_end: float = span.y * _total_length
		var seg_len: float = d_end - d_start
		if seg_len <= 2.0:
			continue

		var steps: int = maxi(4, int(round(seg_len / 3.0)))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

		var area := Area3D.new()
		area.name = "ZonaDeslizante_%d" % idx
		area.add_to_group("zona_deslizante")
		area.set_meta("grip_multiplier", slippery_grip_multiplier)
		area.set_meta("speed_multiplier", slippery_speed_multiplier)

		for s in range(steps):
			var d0: float = d_start + seg_len * (float(s) / float(steps))
			var d1: float = d_start + seg_len * (float(s + 1) / float(steps))
			var f0: Dictionary = sample_frame(d0)
			var f1: Dictionary = sample_frame(d1)

			var a: Vector3 = f0["pos_local"] - f0["right"] * patch_half_w + f0["up"] * 0.045
			var b: Vector3 = f0["pos_local"] + f0["right"] * patch_half_w + f0["up"] * 0.045
			var c: Vector3 = f1["pos_local"] + f1["right"] * patch_half_w + f1["up"] * 0.045
			var d: Vector3 = f1["pos_local"] - f1["right"] * patch_half_w + f1["up"] * 0.045
			var norm: Vector3 = (f0["up"] + f1["up"]).normalized()
			_add_quad(st, a, b, c, d, norm, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN)

			# Place overlapping box collider every 2 steps for accurate curved detection
			if s % 2 == 0:
				var f_mid: Dictionary = sample_frame((d0 + d1) * 0.5)
				var col := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(patch_half_w * 2.0, 2.5, (seg_len / float(steps)) * 2.4)
				col.shape = box
				col.transform = Transform3D(Basis.looking_at(f_mid["forward"], f_mid["up"]),
						f_mid["pos_local"] + f_mid["up"] * 1.2)
				area.add_child(col)

		var mi := MeshInstance3D.new()
		mi.name = "SlipperyIceMesh_%d" % idx
		mi.mesh = st.commit()
		mi.material_override = mat_slip
		area.add_child(mi)
		_generated_root.add_child(area)


func _build_boost_ramps() -> void:
	var mat_ramp := _make_material(color_boost, 0.22, 0.1, false, 0.65)
	var mat_side := _make_material(Color(0.15, 0.52, 0.85), 0.30, 0.1)

	var ramp_w: float = minf(6.5, center_half_width * 1.3)
	var ramp_len: float = 12.0
	var ramp_h: float = 1.65  # ~7.8 deg grade: smooth climb & Mario Kart hop!

	for idx in range(boost_ramps_progress.size()):
		var prog: float = boost_ramps_progress[idx]
		var f: Dictionary = sample_frame(prog * _total_length)
		var ramp_basis := Basis.looking_at(f["forward"], f["up"])

		var holder := Node3D.new()
		holder.name = "RampaTurbo_%d" % idx
		holder.transform = Transform3D(ramp_basis, f["pos_local"])

		# Build clean wedge geometry (entry at +Z = +ramp_len/2, launch lip at -Z = -ramp_len/2)
		var hw: float = ramp_w * 0.5
		var hl: float = ramp_len * 0.5
		# The slope continues 1 m further, below the road. An entry edge at road level stuck out
		# 1-2 cm where the road bends, and karts hit it like a wall.
		var entrada: float = 1.0
		var bajo_suelo: float = -ramp_h * entrada / ramp_len
		var bl_in := Vector3(-hw, bajo_suelo, hl + entrada)
		var br_in := Vector3(hw, bajo_suelo, hl + entrada)
		var bl_out := Vector3(-hw, 0.0, -hl)
		var br_out := Vector3(hw, 0.0, -hl)
		var tl_out := Vector3(-hw, ramp_h, -hl)
		var tr_out := Vector3(hw, ramp_h, -hl)

		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var slope_n := Vector3(0.0, ramp_len, ramp_h).normalized()
		# Top sloped surface (CW from above)
		_add_quad(st, bl_in, br_in, tr_out, tl_out, slope_n, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
		# Back vertical drop face (facing -Z)
		_add_quad(st, bl_out, tl_out, tr_out, br_out, Vector3.FORWARD, Vector2.ZERO, Vector2.DOWN, Vector2.ONE, Vector2.RIGHT)
		# Left & right triangular sides
		st.set_normal(Vector3.LEFT); st.add_vertex(bl_in); st.add_vertex(tl_out); st.add_vertex(bl_out)
		st.set_normal(Vector3.RIGHT); st.add_vertex(br_in); st.add_vertex(br_out); st.add_vertex(tr_out)

		var wedge_mesh: ArrayMesh = st.commit()
		var ramp_mi := MeshInstance3D.new()
		ramp_mi.mesh = wedge_mesh
		ramp_mi.material_override = mat_ramp

		# Physical StaticBody3D so the kart drives up and launches cleanly
		var ramp_body := StaticBody3D.new()
		ramp_body.name = "RampBody"
		ramp_body.add_to_group("zona_rapida")
		ramp_body.set_meta("speed_multiplier", mult_rapida)
		ramp_body.add_child(ramp_mi)

		var shape: ConcavePolygonShape3D = wedge_mesh.create_trimesh_shape()
		shape.backface_collision = true
		var col := CollisionShape3D.new()
		col.shape = shape
		ramp_body.add_child(col)
		holder.add_child(ramp_body)

		# Side glowing guide rails on ramp
		for s_dir in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rmesh := BoxMesh.new()
			rmesh.size = Vector3(0.32, 0.25, ramp_len)
			rail.mesh = rmesh
			rail.material_override = mat_side
			rail.position = Vector3(s_dir * (hw + 0.16), 0.12, 0.0)
			holder.add_child(rail)

		# Trigger Area3D in group "zona_turbo"
		var area := Area3D.new()
		area.name = "ZonaTurbo_%d" % idx
		area.add_to_group("zona_turbo")
		area.set_meta("boost_multiplier", boost_multiplier)
		area.set_meta("boost_duration", boost_duration)
		area.set_meta("jump_impulse", ramp_jump_impulse)

		var abox := BoxShape3D.new()
		abox.size = Vector3(ramp_w, ramp_h + 2.5, ramp_len)
		var acol := CollisionShape3D.new()
		acol.shape = abox
		acol.position = Vector3(0.0, (ramp_h + 2.5) * 0.5, 0.0)
		area.add_child(acol)
		holder.add_child(area)

		_generated_root.add_child(holder)


# ==============================================================================
# PUBLIC AGENT QUERY API (Teammate & RL Contract)
# ==============================================================================
func get_start_transform() -> Transform3D:
	if _punto_inicio and is_instance_valid(_punto_inicio):
		return _punto_inicio.global_transform
	var f0: Dictionary = sample_frame(0.0)
	return Transform3D(Basis.looking_at(f0["forward"], f0["up"]), f0["pos"] + f0["up"] * 0.25)


func get_progress(world_pos: Vector3) -> float:
	if _total_length <= 0.0:
		return 0.0
	var local_pos: Vector3 = to_local(world_pos)
	var offset: float = curve.get_closest_offset(local_pos)
	return clampf(offset / _total_length, 0.0, 1.0)


func get_lateral_offset(world_pos: Vector3) -> float:
	var local_pos: Vector3 = to_local(world_pos)
	var offset: float = curve.get_closest_offset(local_pos)
	var f: Dictionary = sample_frame(offset)
	var delta_vec: Vector3 = world_pos - (f["pos"] as Vector3)
	return delta_vec.dot(f["right"] as Vector3)


func get_zone(world_pos: Vector3) -> String:
	var abs_lat: float = absf(get_lateral_offset(world_pos))
	if abs_lat <= center_half_width:
		return "zona_rapida"
	elif abs_lat <= center_half_width + border_width:
		return "zona_media"
	return "zona_lenta"


func get_speed_multiplier(world_pos: Vector3) -> float:
	var info: Dictionary = get_surface_info(world_pos)
	return float(info["speed_multiplier"])


func get_segment_type(world_pos: Vector3) -> String:
	var local_pos: Vector3 = to_local(world_pos)
	var offset: float = curve.get_closest_offset(local_pos)
	var f_curr: Dictionary = sample_frame(offset)
	var f_ahead: Dictionary = sample_frame(offset + 18.0)

	var fwd_curr: Vector3 = Vector3((f_curr["forward"] as Vector3).x, 0.0, (f_curr["forward"] as Vector3).z).normalized()
	var fwd_ahead: Vector3 = Vector3((f_ahead["forward"] as Vector3).x, 0.0, (f_ahead["forward"] as Vector3).z).normalized()

	var cross_y: float = fwd_curr.cross(fwd_ahead).y
	if cross_y > 0.14:
		return "curva_izq"
	elif cross_y < -0.14:
		return "curva_der"
	return "recta"


## Full state vector helper for Q-learning / autonomous agents in a single call.
func get_surface_info(world_pos: Vector3) -> Dictionary:
	var local_pos: Vector3 = to_local(world_pos)
	var offset: float = curve.get_closest_offset(local_pos)
	var f: Dictionary = sample_frame(offset)
	var prog: float = float(f["progress"])
	var lat: float = (world_pos - (f["pos"] as Vector3)).dot(f["right"] as Vector3)
	var abs_lat: float = absf(lat)

	var zone: String = "zona_lenta"
	var base_mult: float = mult_lenta
	if abs_lat <= center_half_width:
		zone = "zona_rapida"
		base_mult = mult_rapida
	elif abs_lat <= center_half_width + border_width:
		zone = "zona_media"
		base_mult = mult_media

	var on_slippery: bool = false
	if abs_lat <= center_half_width * 0.92:
		for span in slippery_zones_progress:
			if prog >= span.x and prog <= span.y:
				on_slippery = true
				break

	var on_boost: bool = false
	if abs_lat <= center_half_width * 0.72:
		var ramp_prog_half: float = 6.5 / maxf(_total_length, 1.0)
		for rp in boost_ramps_progress:
			if absf(prog - rp) <= ramp_prog_half:
				on_boost = true
				break

	var effective_mult: float = base_mult
	var grip_mult: float = 1.0
	if on_slippery:
		grip_mult = slippery_grip_multiplier
		effective_mult *= slippery_speed_multiplier
	if on_boost:
		effective_mult *= boost_multiplier

	var fwd: Vector3 = f["forward"] as Vector3
	var slope_deg: float = rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))

	return {
		"zone": zone,
		"speed_multiplier": effective_mult,
		"base_speed_multiplier": base_mult,
		"grip_multiplier": grip_mult,
		"on_slippery": on_slippery,
		"on_boost": on_boost,
		"boost_multiplier": boost_multiplier if on_boost else 1.0,
		"jump_impulse": ramp_jump_impulse if on_boost else 0.0,
		"lateral_offset": lat,
		"progress": prog,
		"segment_type": get_segment_type(world_pos),
		"slope_angle_deg": slope_deg,
		"closest_point": f["pos"] as Vector3,
		"forward": fwd,
	}
