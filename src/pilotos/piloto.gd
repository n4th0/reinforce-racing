class_name Piloto
extends Node3D
## Everything visual about one kart + driver, behind a small API for the physics code.
##
## Add pilotos/piloto.tscn as a child of the physics kart (e.g. named "Visual") and call:
##   set_inputs(giro, acelerador, velocidad, delta)   every physics frame
##   evento("turbo" | "golpe" | "aterrizar")           on boost pads, wall hits, landings
##   set_derrape(true/false)                           on slippery ice
##   cinematica("cin_victoria" | ...) / volver_al_coche()
## The physics code never needs to know which character or kart is being shown.

## Extra render layer of every kart and character. Lights with only this layer in
## their cull mask light the karts and nothing else.
const CAPA_KARTS: int = 2

@export var definicion: PilotoDef:
	set(value):
		definicion = value
		if is_inside_tree():
			montar(value)

@export_group("Smoothing")
## Steering units per second (the same smoothed value moves the wheels and the flippers).
@export var suavizado_giro: float = 6.0
@export var suavizado_acelerador: float = 4.0

@export_group("Cinematics")
## Where the character stands for cinematics, relative to the kart (kart forward is +Z here).
@export var posicion_cinematica: Vector3 = Vector3(1.0, 0.0, 0.4)
## Yaw (degrees) of the character during cinematics, relative to the kart.
@export var giro_cinematica_grados: float = 0.0

var personaje: Personaje
var coche: CocheVisual

var _giro: float = 0.0
var _acelerador: float = 0.0

## Blender models face +Z, Godot (and the physics kart) use -Z as forward.
@onready var _orientacion: Node3D = $Orientacion


func _ready() -> void:
	if definicion:
		montar(definicion)


func montar(def: PilotoDef) -> void:
	desmontar()
	if def == null or def.coche == null or def.personaje == null:
		return
	coche = def.coche.instantiate() as CocheVisual
	_orientacion.add_child(coche)
	personaje = def.personaje.instantiate() as Personaje
	coche.get_asiento().add_child(personaje)
	for malla: VisualInstance3D in coche.find_children("*", "VisualInstance3D", true, false):
		malla.set_layer_mask_value(CAPA_KARTS, true)


func desmontar() -> void:
	if personaje:
		personaje.queue_free()
		personaje = null
	if coche:
		coche.queue_free()
		coche = null


## giro: -1 (right) .. +1 (left). acelerador: -1 (brake) .. +1 (throttle).
## velocidad: signed forward speed in m/s (for the wheel spin).
func set_inputs(giro: float, acelerador: float, velocidad: float, delta: float) -> void:
	_giro = move_toward(_giro, clampf(giro, -1.0, 1.0), suavizado_giro * delta)
	_acelerador = move_toward(_acelerador, clampf(acelerador, -1.0, 1.0), suavizado_acelerador * delta)
	if coche:
		coche.actualizar(_giro, velocidad, delta)
	if personaje:
		personaje.actualizar_conduccion(_giro, _acelerador)


func set_derrape(activo: bool) -> void:
	if personaje:
		personaje.set_derrape(activo)


func evento(nombre: String) -> void:
	if personaje:
		personaje.lanzar_evento(nombre)
	if coche:
		coche.lanzar_evento(nombre)


## Takes the character out of the kart and plays a cinematic.
func cinematica(nombre: String) -> void:
	if personaje == null:
		return
	if personaje.get_parent() != _orientacion:
		personaje.reparent(_orientacion, false)
	personaje.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(giro_cinematica_grados)), posicion_cinematica)
	personaje.reproducir_cinematica(nombre)


## Puts the character back in the seat and returns to the driving animations.
func volver_al_coche() -> void:
	if personaje == null or coche == null:
		return
	if personaje.get_parent() != coche.get_asiento():
		personaje.reparent(coche.get_asiento(), false)
	personaje.transform = Transform3D.IDENTITY
	personaje.volver_a_conducir()
