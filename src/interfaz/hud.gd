extends CanvasLayer
## Race HUD: position, lap, time and floating banners.

@export var jugador: Node
@export var gestor: Node


var _animacion: Tween


func _ready() -> void:
	%Aviso.hide()
	gestor.cuenta.connect(avisar)
	jugador.lap_completed.connect(_on_vuelta)
	jugador.terminada.connect(_on_terminada)
	%Final.hide()


func _process(_delta: float) -> void:
	%Puesto.text = "%d" % jugador._compute_current_place()
	%Total.text = "/%d" % (Carrera.rivales + 1)
	%Vuelta.text = "VUELTA %d/%d" % [mini(jugador._lap_count + 1, Carrera.vueltas), Carrera.vueltas]
	%Tiempo.text = Carrera.texto_tiempo()


func _on_vuelta(vuelta: int) -> void:
	if vuelta >= Carrera.vueltas:
		avisar("¡META!")
	elif vuelta == Carrera.vueltas - 1:
		avisar("¡ÚLTIMA VUELTA!")
	else:
		avisar("VUELTA %d/%d" % [vuelta + 1, Carrera.vueltas])


func _on_terminada(puesto: int) -> void:
	await get_tree().create_timer(1.5).timeout
	%Resultado.text = "%dº puesto  -  %s\nR: repetir   Esc: menú" % [puesto, Carrera.texto_tiempo()]
	%Final.show()


func avisar(texto: String) -> void:
	# Stop the previous banner, or its fade-out would hide this one.
	if _animacion:
		_animacion.kill()
	%Aviso.text = texto
	%Aviso.pivot_offset = %Aviso.size / 2.0
	%Aviso.scale = Vector2.ZERO
	%Aviso.modulate.a = 1.0
	%Aviso.show()
	_animacion = create_tween()
	_animacion.tween_property(%Aviso, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animacion.tween_interval(0.5)
	_animacion.tween_property(%Aviso, "modulate:a", 0.0, 0.15)
