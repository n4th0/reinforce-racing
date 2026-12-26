extends Control
## Character and race setup. Goes between the main menu and the circuit selection.

@onready var piloto: Piloto = %Piloto

var _indice: int = 0


func _ready() -> void:
	_indice = maxi(Carrera.ROSTER.pilotos.find(Carrera.piloto), 0)
	%Camara.look_at_from_position(Vector3(1.5, 1.15, -2.2), Vector3(0.0, 0.55, 0.0))
	%Anterior.pressed.connect(_cambiar_piloto.bind(-1))
	%Siguiente.pressed.connect(_cambiar_piloto.bind(1))
	_conectar("Vueltas", func(d: int) -> void: Carrera.vueltas = clampi(Carrera.vueltas + d, 1, 9))
	_conectar("Rivales", func(d: int) -> void: Carrera.rivales = clampi(Carrera.rivales + d, 1, 9))
	_conectar("Dificultad", func(d: int) -> void:
		Carrera.dificultad = clampi(Carrera.dificultad + d, 0, Carrera.DIFICULTADES.size() - 1))
	%Continuar.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://interfaz/menus/map_select.tscn"))
	%Volver.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://interfaz/menus/main_menu.tscn"))
	_cambiar_piloto(0)
	_actualizar()
	%Continuar.grab_focus()


func _process(delta: float) -> void:
	piloto.rotate_y(delta * 0.6)


func _conectar(fila: String, cambio: Callable) -> void:
	for signo: int in [-1, 1]:
		var boton: Button = get_node("%" + fila + ("Menos" if signo < 0 else "Mas"))
		boton.pressed.connect(func() -> void:
			cambio.call(signo)
			_actualizar())


func _cambiar_piloto(paso: int) -> void:
	_indice = wrapi(_indice + paso, 0, Carrera.ROSTER.pilotos.size())
	Carrera.piloto = Carrera.ROSTER.pilotos[_indice]
	piloto.definicion = Carrera.piloto
	%Nombre.text = Carrera.piloto.nombre.to_upper()


func _actualizar() -> void:
	%Vueltas.text = "Vueltas: %d" % Carrera.vueltas
	%Rivales.text = "Rivales: %d" % Carrera.rivales
	%Dificultad.text = Carrera.ajustes_ia()["nombre"]
