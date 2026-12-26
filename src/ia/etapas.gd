extends CanvasLayer
## Autoload "Etapas": keys 1-4 choose how much training the AI karts have.
## Changing stage restarts the race, so each attempt can be compared.

const ETAPAS: Array[Dictionary] = [
	{"nombre": "Sin entrenar", "modelo": "res://ia/modelos/arctic_0k.onnx"},
	{"nombre": "200.000 pasos", "modelo": "res://ia/modelos/arctic_200k.onnx"},
	{"nombre": "600.000 pasos", "modelo": "res://ia/modelos/arctic_600k.onnx"},
	{"nombre": "Modelo final", "modelo": "res://arctic_kart_2actions_11obs.onnx"},
]

var indice: int = ETAPAS.size() - 1
var _texto := Label.new()


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 14)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.add_child(_texto)
	add_child(panel)


func modelo_actual() -> String:
	return ETAPAS[indice]["modelo"]


func _entrenando() -> bool:
	for agente in get_tree().get_nodes_in_group("AGENT"):
		if agente.control_mode == AIController3D.ControlModes.TRAINING:
			return true
	return false


func _process(_delta: float) -> void:
	var karts := get_tree().get_nodes_in_group("ai_kart")
	visible = not karts.is_empty()
	if not visible:
		return
	var vueltas := 0
	var checkpoint := 0
	for kart in karts:
		if kart._lap_count > vueltas:
			vueltas = kart._lap_count
			checkpoint = kart._next_checkpoint_index
		elif kart._lap_count == vueltas:
			checkpoint = maxi(checkpoint, kart._next_checkpoint_index)
	var etapa: String = "entrenando en directo" if _entrenando() else ETAPAS[indice]["nombre"] + "  (teclas 1-4)"
	_texto.text = "IA: %s\nMejor kart IA: %d vueltas, checkpoint %d" % [etapa, vueltas, checkpoint]


func _unhandled_key_input(event: InputEvent) -> void:
	var tecla := event as InputEventKey
	if tecla == null or not tecla.pressed or tecla.echo:
		return
	var nueva := int(tecla.keycode) - KEY_1
	if nueva < 0 or nueva >= ETAPAS.size():
		return
	var jugador := get_tree().get_first_node_in_group("player")
	if jugador == null or get_tree().paused or _entrenando():
		return
	indice = nueva
	jugador.reset_entire_race()
	get_tree().reload_current_scene()
