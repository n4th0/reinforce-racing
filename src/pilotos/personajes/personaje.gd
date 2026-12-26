class_name Personaje
extends Node3D
## Drives a character's AnimationTree.
##
## Every character scene is an inherited scene of its .glb with this script on the
## root and an AnimationTree that uses the shared res://pilotos/personajes/personaje_anim_tree.tres.
## For that to work, every character must be exported from Blender with:
##   - an armature object called "Rig" (tracks are "Rig/Skeleton3D:<bone>"),
##   - the same bone names (raiz, cadera, pecho, cabeza, ojo.L/R, aleta.L/R, punta.L/R, pie.L/R),
##   - the same clip names (see EVENTOS and CINEMATICAS, plus conducir, girar_izq/der,
##     acelerar, frenar, derrapar and parpadeo).

## One-shot reactions while driving.
const EVENTOS: Array[String] = ["turbo", "golpe", "aterrizar"]
## Ports of the "modo" Transition node (besides "conduccion").
const CINEMATICAS: Array[String] = ["cin_victoria", "cin_derrota", "cin_saludo", "cin_caminar"]

const _P_CONDUCCION := "parameters/conduccion/blend_position"
const _P_DERRAPE := "parameters/derrape/blend_amount"
const _P_MODO := "parameters/modo/transition_request"
const _P_MODO_ACTUAL := "parameters/modo/current_state"
const _P_PARPADEO := "parameters/parpadeo/request"

## How fast the skid layer fades in and out (blend amount per second).
@export var velocidad_derrape: float = 5.0

@onready var arbol: AnimationTree = $AnimationTree

var _derrape: float = 0.0
var _derrape_objetivo: float = 0.0


func _ready() -> void:
	arbol.active = true
	# The Transition node starts with no state (and then outputs nothing): select driving.
	volver_a_conducir()
	# The blink OneShot restarts itself (autorestart), but it needs a first shot.
	arbol.set(_P_PARPADEO, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _process(delta: float) -> void:
	_derrape = move_toward(_derrape, _derrape_objetivo, velocidad_derrape * delta)
	arbol.set(_P_DERRAPE, _derrape)


## giro: -1 (full right) .. +1 (full left). acelerador: -1 (braking) .. +1 (accelerating).
## Values are applied as they come; smooth them beforehand (Piloto does it).
func actualizar_conduccion(giro: float, acelerador: float) -> void:
	arbol.set(_P_CONDUCCION, Vector2(clampf(giro, -1.0, 1.0), clampf(acelerador, -1.0, 1.0)))


func set_derrape(activo: bool) -> void:
	_derrape_objetivo = 1.0 if activo else 0.0


## Plays one of EVENTOS on top of the driving animation.
func lanzar_evento(nombre: String) -> void:
	if not EVENTOS.has(nombre):
		push_warning("Personaje: unknown event '%s'" % nombre)
		return
	arbol.set("parameters/%s/request" % nombre, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Cross-fades to one of CINEMATICAS. The character should be out of the kart first
## (Piloto.cinematica() takes care of that).
func reproducir_cinematica(nombre: String) -> void:
	if not CINEMATICAS.has(nombre):
		push_warning("Personaje: unknown cinematic '%s'" % nombre)
		return
	arbol.set(_P_MODO, nombre)


func volver_a_conducir() -> void:
	arbol.set(_P_MODO, "conduccion")


func esta_en_cinematica() -> bool:
	return arbol.get(_P_MODO_ACTUAL) != &"conduccion"
