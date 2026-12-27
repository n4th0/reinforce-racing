extends CanvasLayer
## Autoload "Etapas": keys 1-4 choose how much training the AI karts have.
## Changing stage restarts the race, so each attempt can be compared.

const ETAPAS: Array[Dictionary] = [
	{"nombre": "Sin entrenar", "modelo": "res://ia/modelos/entrega2_0k.onnx"},
	{"nombre": "10.000 pasos", "modelo": "res://ia/modelos/entrega2_10k.onnx"},
	{"nombre": "20.000 pasos", "modelo": "res://ia/modelos/entrega2_20k.onnx"},
	{"nombre": "50.000 pasos", "modelo": "res://ia/modelos/entrega2_50k.onnx"},
]

## F1 shows or hides the training panel.
var _mostrar: bool = false
var indice: int = ETAPAS.size() - 1
## True when the stage was chosen with the keys instead of the difficulty.
var forzada: bool = false
var _texto := Label.new()


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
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
	visible = _mostrar and not karts.is_empty()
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
	if tecla.keycode == KEY_F1:
		_mostrar = not _mostrar
		return
	var nueva := int(tecla.keycode) - KEY_1
	if not _mostrar or nueva < 0 or nueva >= ETAPAS.size():
		return
	var jugador := get_tree().get_first_node_in_group("player")
	if jugador == null or get_tree().paused or _entrenando():
		return
	indice = nueva
	forzada = true
	get_tree().reload_current_scene()
