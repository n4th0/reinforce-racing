extends Resource
class_name ONNXModel
var inferencer_script = load("res://addons/godot_rl_agents/onnx/csharp/ONNXInference.cs")

var inferencer = null

## How many action values the model outputs
var action_output_size: int

## Used to differentiate models
## that only output continuous action mean (e.g. sb3, cleanrl export)
## versus models that output mean and logstd (e.g. rllib export)
var action_means_only: bool

## Whether action_means_value has been set already for this model
var action_means_only_set: bool

# Must provide the path to the model and the batch size
#func _init(model_path, batch_size):
#	inferencer = inferencer_script.new()
#	action_output_size = inferencer.Initialize(model_path, batch_size)
	
func _init(model_path, batch_size):
	print("\n========== ONNX INITIALIZATION ==========")
	print("Model path: ", model_path)
	print("File exists: ", FileAccess.file_exists(model_path))
	print("Batch size: ", batch_size)

	print("CSharp script: ", inferencer_script)

	if inferencer_script == null:
		push_error("ONNXInference.cs could not be loaded")
		return

	inferencer = inferencer_script.new()

	print("Inferencer instance: ", inferencer)

	if inferencer == null:
		push_error("Could not instantiate ONNXInference")
		return

	var result = inferencer.Initialize(model_path, batch_size)

	print("Initialize returned: ", result)
	print("Result type: ", typeof(result))

	if result == null:
		push_error("ONNX Initialize returned NIL")
		return

	action_output_size = int(result)

	print("Action output size: ", action_output_size)
	print("========== ONNX READY ==========\n")





# This function is the one that will be called from the game,
# requires the observations as an Dictionary and the state_ins as an int
# returns a Dictionary containing the action the model takes.
func run_inference(obs: Dictionary, state_ins: int) -> Dictionary:
	if inferencer == null:
		printerr("Inferencer not initialized")
		return {}
	return inferencer.RunInference(obs, state_ins)


func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		inferencer.FreeDisposables()
		inferencer.free()

# Check whether agent uses a continuous actions model with only action means or not
func set_action_means_only(agent_action_space):
	action_means_only_set = true
	var continuous_only: bool = true
	var continuous_actions: int
	for action in agent_action_space:
		if not agent_action_space[action]["action_type"] == "continuous":
			continuous_only = false
			break
		else:
			continuous_actions += agent_action_space[action]["size"]
	if continuous_only:
		if continuous_actions == action_output_size:
			action_means_only = true
