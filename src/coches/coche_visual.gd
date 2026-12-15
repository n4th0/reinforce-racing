class_name CocheVisual
extends Node3D
## Visual side of a kart: wheel spin and steering, steering wheel, and the chassis clips.
##
## Every kart scene is an inherited scene of its .glb with this script on the root.
## Node names come from Blender; change the exported names below if a new kart uses
## other names (better: name every kart's nodes the same way in Blender).
## The chassis clips must be called coche_idle, coche_turbo, coche_golpe and coche_aterrizar.

const ANIM_REPOSO := "coche_idle"

@export_group("Nodes")
@export var nombre_chasis: String = "Chasis"
@export var nombre_volante: String = "Pivote volante"
@export var ruedas_delanteras: PackedStringArray = ["Rueda delantera izquierda", "Rueda delantera derecha"]
@export var ruedas_traseras: PackedStringArray = ["Rueda trasera izquierda", "Rueda trasera derecha"]

@export_group("Steering")
## Front wheel angle at full lock.
@export var giro_max_ruedas_grados: float = 25.0
## Steering wheel angle at full lock. Must match the girar_izq / girar_der poses (50 deg for Pingu).
@export var giro_max_volante_grados: float = 50.0

@onready var _anim: AnimationPlayer = $AnimationPlayer

var _chasis: Node3D
var _volante: Node3D
var _volante_base: Basis
var _ruedas: Array[Dictionary] = []


func _ready() -> void:
	_chasis = find_child(nombre_chasis, true, false) as Node3D
	_volante = find_child(nombre_volante, true, false) as Node3D
	if _volante:
		_volante_base = _volante.basis
	for n in ruedas_delanteras:
		_registrar_rueda(n, true)
	for n in ruedas_traseras:
		_registrar_rueda(n, false)
	_anim.animation_finished.connect(_on_animacion_terminada)
	_anim.play(ANIM_REPOSO)


func _registrar_rueda(nombre: String, delantera: bool) -> void:
	var nodo := find_child(nombre, true, false) as Node3D
	if nodo == null:
		push_warning("CocheVisual: wheel '%s' not found" % nombre)
		return
	_ruedas.append({
		"nodo": nodo,
		"base": nodo.basis,
		"delantera": delantera,
		# Wheel centre height = radius, since the kart's origin is on the ground.
		"radio": maxf(nodo.position.y, 0.05),
		# Right-hand wheels are rotated 180 deg, so their local X points the other way.
		"signo": signf(nodo.basis.x.x),
		"angulo": 0.0,
	})


## giro: -1 (right) .. +1 (left), already smoothed. velocidad: forward speed in m/s.
func actualizar(giro: float, velocidad: float, delta: float) -> void:
	var direccion := deg_to_rad(giro_max_ruedas_grados) * giro
	for r in _ruedas:
		r.angulo = fposmod(r.angulo + velocidad / r.radio * delta * r.signo, TAU)
		var b: Basis = r.base * Basis(Vector3.RIGHT, r.angulo)
		if r.delantera:
			b = Basis(Vector3.UP, direccion) * b
		r.nodo.basis = b
	if _volante:
		_volante.basis = _volante_base * Basis(Vector3.UP, -deg_to_rad(giro_max_volante_grados) * giro)


## nombre: "turbo", "golpe" or "aterrizar" (plays coche_<nombre> once, then back to idle).
func lanzar_evento(nombre: String) -> void:
	var anim := "coche_" + nombre
	if _anim.has_animation(anim):
		_anim.play(anim)


## Node the driver is attached to. The driving clips already include the seat offset,
## so the character goes at (0, 0, 0) of this node and bounces with the chassis.
func get_asiento() -> Node3D:
	return _chasis if _chasis else self


func _on_animacion_terminada(anim: StringName) -> void:
	if anim != ANIM_REPOSO:
		_anim.play(ANIM_REPOSO)
