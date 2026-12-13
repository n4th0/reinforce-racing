extends Control

@export_file("*.tscn") var main_menu_scene: String
@export_file("*.tscn") var map_1_scene: String
@export_file("*.tscn") var map_2_scene: String

@onready var map_1_button: Button = %PlayMap1Button
@onready var map_2_button: Button = %PlayMap2Button
@onready var back_button: Button = %BackButton


func _ready() -> void:
	map_1_button.pressed.connect(_on_select_map.bind(map_1_scene))
	map_2_button.pressed.connect(_on_select_map.bind(map_2_scene))
	back_button.pressed.connect(_on_back_pressed)

	# Subtle hover/focus scale feedback matching MainMenu
	for btn: Button in [map_1_button, map_2_button, back_button]:
		btn.pivot_offset = btn.custom_minimum_size * 0.5
		btn.mouse_entered.connect(_animate_button.bind(btn, 1.04))
		btn.mouse_exited.connect(_animate_button.bind(btn, 1.0))
		btn.focus_entered.connect(_animate_button.bind(btn, 1.04))
		btn.focus_exited.connect(_animate_button.bind(btn, 1.0))

	# Focus first map for keyboard/gamepad navigation
	map_1_button.grab_focus()


func _animate_button(btn: Button, target_scale: float) -> void:
	btn.pivot_offset = btn.size * 0.5
	var tween: Tween = create_tween()
	tween.tween_property(btn, "scale", Vector2.ONE * target_scale, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	# Esc (or gamepad B) returns to main menu
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()


func _on_select_map(scene_path: String) -> void:
	if scene_path.is_empty():
		push_error("Map scene not assigned in the Inspector on MapSelect!")
		return
	get_tree().change_scene_to_file(scene_path)


func _on_back_pressed() -> void:
	if main_menu_scene.is_empty():
		push_error("Main menu scene not assigned in the Inspector on MapSelect!")
		return
	get_tree().change_scene_to_file(main_menu_scene)
