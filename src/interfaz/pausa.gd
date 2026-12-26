extends CanvasLayer
## Pause menu. The node's Process Mode must be "Always", or it would stop too.


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	%Seguir.pressed.connect(_alternar)
	%Reiniciar.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene())
	%Salir.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://interfaz/menus/main_menu.tscn"))


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if visible or Carrera.en_marcha:
		_alternar()
	elif not Carrera.cuenta_atras:
		%Salir.pressed.emit()  # The race is over: Esc goes back to the menu.


func _alternar() -> void:
	visible = not visible
	get_tree().paused = visible
	if visible:
		%Seguir.grab_focus()
