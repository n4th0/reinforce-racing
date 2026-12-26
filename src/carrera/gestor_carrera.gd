extends Node
## One per map: creates the rivals and runs the countdown.

signal cuenta(texto: String)

const Kart := preload("res://kart/kart.gd")
const ControladorIA := preload("res://kart/kart_ai_controller.gd")

@onready var sync: Sync = get_node("../Sync")


func _enter_tree() -> void:
	Carrera.cuenta_atras = true
	Carrera.en_marcha = false
	Carrera.tiempo = 0.0
	Kart._shared_finish_counter = 0
	if not Etapas.forzada:
		Etapas.indice = Carrera.ajustes_ia()["etapa"]
	Etapas.forzada = false


func _ready() -> void:
	if sync.control_mode == Sync.ControlModes.TRAINING:
		Carrera.rivales = 3
	for i in Carrera.rivales:
		_crear_rival(i + 1)
	if sync.control_mode == Sync.ControlModes.TRAINING:
		_salida()
		return
	# Sync pauses the game while it loads the ONNX models: wait for it.
	while not sync.initialized or get_tree().paused:
		await get_tree().process_frame
	for texto in ["3", "2", "1"]:
		cuenta.emit(texto)
		await get_tree().create_timer(1.0, false).timeout
	_salida()
	cuenta.emit("¡YA!")


func _salida() -> void:
	Carrera.cuenta_atras = false
	Carrera.en_marcha = true


func _crear_rival(puesto: int) -> void:
	var kart := Kart.new()
	kart.name = "Rival%d" % puesto
	kart.grid_slot = puesto
	var pilotos := Carrera.ROSTER.pilotos
	kart.piloto_def = pilotos[(pilotos.find(Carrera.piloto) + puesto) % pilotos.size()]
	var ia := ControladorIA.new()
	ia.name = "AIController3D"
	ia.reset_after = 10000
	kart.add_child(ia)
	add_child(kart)
