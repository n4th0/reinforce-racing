extends Control

@export_file("*.tscn") var map_select_scene: String

@onready var start_button: Button = %StartButton
@onready var options_button: Button = %OptionsButton
@onready var quit_button: Button = %QuitButton
@onready var options_panel: Control = %OptionsPanel
@onready var volume_slider: HSlider = %VolumeSlider
@onready var fullscreen_check: CheckButton = %FullscreenCheck
@onready var back_button: Button = %BackButton


func _ready() -> void:
	options_panel.hide()

	# Show the current settings in the options panel
	volume_slider.value = db_to_linear(AudioServer.get_bus_volume_db(0))
	fullscreen_check.button_pressed = \
		DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN

	# Connect the buttons to their functions
	start_button.pressed.connect(_on_start_pressed)
	options_button.pressed.connect(_on_options_pressed)
	quit_button.pressed.connect(get_tree().quit)
	back_button.pressed.connect(_on_back_pressed)
	volume_slider.value_changed.connect(_on_volume_changed)
	fullscreen_check.toggled.connect(_on_fullscreen_toggled)

	# Subtle hover/focus scale feedback on menu buttons
	for btn: Button in [start_button, options_button, quit_button, back_button]:
		btn.pivot_offset = btn.custom_minimum_size * 0.5
		btn.mouse_entered.connect(_animate_button.bind(btn, 1.05))
		btn.mouse_exited.connect(_animate_button.bind(btn, 1.0))
		btn.focus_entered.connect(_animate_button.bind(btn, 1.05))
		btn.focus_exited.connect(_animate_button.bind(btn, 1.0))

	# Lets keyboard and gamepad users navigate right away
	start_button.grab_focus()


func _animate_button(btn: Button, target_scale: float) -> void:
	btn.pivot_offset = btn.size * 0.5
	var tween: Tween = create_tween()
	tween.tween_property(btn, "scale", Vector2.ONE * target_scale, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	# Esc (or gamepad B) closes the options panel
	if options_panel.visible and event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()


func _on_start_pressed() -> void:
	if map_select_scene.is_empty():
		push_error("Map Select Scene not assigned in the Inspector!")
		return
	get_tree().change_scene_to_file(map_select_scene)


func _on_options_pressed() -> void:
	options_panel.show()
	volume_slider.grab_focus()


func _on_back_pressed() -> void:
	options_panel.hide()
	options_button.grab_focus()


func _on_volume_changed(value: float) -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(value))


func _on_fullscreen_toggled(on: bool) -> void:
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
