extends Node
## Autoload "Carrera": what the player chose in the menus, and the state of the race.

const ROSTER: Roster = preload("res://pilotos/roster.tres")
## etapa: index in Etapas.ETAPAS. velocidad: AI top speed relative to the player.
## alcance: extra speed the AI can get when it is behind the player.
const DIFICULTADES: Array[Dictionary] = [
	{"nombre": "Fácil", "etapa": 2, "velocidad": 0.85, "alcance": 1.0},
	{"nombre": "Normal", "etapa": 3, "velocidad": 1.0, "alcance": 1.1},
	{"nombre": "Difícil", "etapa": 3, "velocidad": 1.1, "alcance": 1.25},
]

var piloto: PilotoDef = ROSTER.pilotos[0]
var vueltas: int = 3
var rivales: int = 3
var dificultad: int = 1

var cuenta_atras: bool = false
## True from the start signal until the player finishes: the clock runs and pausing is allowed.
var en_marcha: bool = false
var tiempo: float = 0.0


func ajustes_ia() -> Dictionary:
	return DIFICULTADES[dificultad]


func _physics_process(delta: float) -> void:
	if en_marcha:
		tiempo += delta


func texto_tiempo() -> String:
	return "%d:%05.2f" % [int(tiempo) / 60, fmod(tiempo, 60.0)]
