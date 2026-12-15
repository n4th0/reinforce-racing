extends Node3D
## Test bench for drivers: shows a Piloto and drives it with the keyboard.
##   W/S throttle/brake · A/D steer · Space (hold) skid
##   1 turbo · 2 golpe · 3 aterrizar
##   V victoria · B derrota · N saludo · M caminar · C back to the kart
##   Tab next driver in the roster

@export var roster: Roster
@export var velocidad_max: float = 12.0

@onready var piloto: Piloto = $Piloto
@onready var camara: Camera3D = $Camara
@onready var sol: DirectionalLight3D = $Sol
@onready var hud: Label = $HUD/Texto

var _indice: int = 0
var _velocidad: float = 0.0


func _ready() -> void:
	camara.look_at_from_position(Vector3(1.35, 1.15, -1.9), Vector3(0.0, 0.5, 0.0))
	sol.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	if roster and not roster.pilotos.is_empty():
		piloto.definicion = roster.pilotos[0]
	_actualizar_hud()


func _physics_process(delta: float) -> void:
	var acelerador := 0.0
	if Input.is_key_pressed(KEY_W):
		acelerador += 1.0
	if Input.is_key_pressed(KEY_S):
		acelerador -= 1.0
	var giro := 0.0
	if Input.is_key_pressed(KEY_A):
		giro += 1.0
	if Input.is_key_pressed(KEY_D):
		giro -= 1.0
	# Fake speed, only to spin the wheels.
	_velocidad = move_toward(_velocidad, acelerador * velocidad_max, 10.0 * delta)
	piloto.set_inputs(giro, acelerador, _velocidad, delta)
	piloto.set_derrape(Input.is_key_pressed(KEY_SPACE))


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_1: piloto.evento("turbo")
		KEY_2: piloto.evento("golpe")
		KEY_3: piloto.evento("aterrizar")
		KEY_V: piloto.cinematica("cin_victoria")
		KEY_B: piloto.cinematica("cin_derrota")
		KEY_N: piloto.cinematica("cin_saludo")
		KEY_M: piloto.cinematica("cin_caminar")
		KEY_C: piloto.volver_al_coche()
		KEY_TAB:
			if roster and not roster.pilotos.is_empty():
				_indice = (_indice + 1) % roster.pilotos.size()
				piloto.definicion = roster.pilotos[_indice]
				_actualizar_hud()


func _actualizar_hud() -> void:
	var nombre := piloto.definicion.nombre if piloto.definicion else "(none)"
	hud.text = ("Driver: %s\n" % nombre
		+ "W/S throttle/brake · A/D steer · Space skid\n"
		+ "1 turbo · 2 golpe · 3 aterrizar\n"
		+ "V victoria · B derrota · N saludo · M caminar · C back to kart · Tab next driver")
