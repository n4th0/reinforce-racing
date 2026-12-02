using Godot;
using Microsoft.ML.OnnxRuntime;
using Microsoft.ML.OnnxRuntime.Tensors;
using System.Collections.Generic;
using System.Linq;
using System;

namespace GodotONNX
{
	/// <include file='docs/ONNXInference.xml' path='docs/members[@name="ONNXInference"]/ONNXInference/*'/>
	public partial class ONNXInference : GodotObject
	{

		private InferenceSession session;
		/// <summary>
		/// Path to the ONNX model. Use Initialize to change it. 
		/// </summary>
		private string modelPath;
		private int batchSize;

		private SessionOptions SessionOpt;

		/// <summary>
		/// init function
		/// </summary>
		/// <param name="Path"></param>
		/// <param name="BatchSize"></param>
		/// <returns>Returns the output size of the model</returns>
		/// public int Initialize(string Path, int BatchSize)
		/// {
		/// 	modelPath = Path;
		/// 	batchSize = BatchSize;
		/// 	SessionOpt = SessionConfigurator.MakeConfiguredSessionOptions();
		/// 	session = LoadModel(modelPath);
		/// 	return session.OutputMetadata["output"].Dimensions[1];
		/// }

public int Initialize(string Path, int BatchSize)
{
	try
	{
		GD.Print("[ONNX] Initialize started");
		GD.Print($"[ONNX] Model path: {Path}");
		GD.Print($"[ONNX] Batch size: {BatchSize}");

		modelPath = Path;
		batchSize = BatchSize;

		GD.Print("[ONNX] Creating session options...");
		SessionOpt = SessionConfigurator.MakeConfiguredSessionOptions();

		GD.Print("[ONNX] Loading ONNX model...");
		session = LoadModel(modelPath);

		GD.Print("[ONNX] Model loaded successfully");

		GD.Print("[ONNX] Reading output metadata...");
		foreach (var output in session.OutputMetadata)
		{
			GD.Print($"[ONNX] Output: {output.Key}, shape: {string.Join(", ", output.Value.Dimensions)}");
		}

		if (!session.OutputMetadata.ContainsKey("output"))
		{
			GD.PushError("[ONNX] Output named 'output' was not found");
			return -1;
		}

		var dimensions = session.OutputMetadata["output"].Dimensions;

		if (dimensions.Length < 2)
		{
			GD.PushError("[ONNX] Output tensor has fewer than 2 dimensions");
			return -1;
		}

		int outputSize = dimensions[1];

		GD.Print($"[ONNX] Action output size: {outputSize}");
		return outputSize;
	}
	catch (Exception e)
{
	GD.PrintErr("========== ONNX INITIALIZATION ERROR ==========");
	GD.PrintErr($"Exception type: {e.GetType().FullName}");
	GD.PrintErr($"Message: {e.Message}");
	GD.PrintErr($"Stack trace:\n{e.StackTrace}");

	if (e.InnerException != null)
	{
		GD.PrintErr($"Inner exception: {e.InnerException}");
	}

	GD.PrintErr("================================================");

	return -1;
}
}


		/// <include file='docs/ONNXInference.xml' path='docs/members[@name="ONNXInference"]/Run/*'/>
		public Godot.Collections.Dictionary<string, Godot.Collections.Array<float>> RunInference(Godot.Collections.Dictionary<string, Godot.Collections.Array<float>> obs, int state_ins)
		{
			//Current model: Any (Godot Rl Agents)
			//Expects a tensor of shape [batch_size, input_size] type float for any output of the agents observation dictionary and a tensor of shape [batch_size] type float named state_ins

			var modelInputsList = new List<NamedOnnxValue>
			{
				NamedOnnxValue.CreateFromTensor("state_ins", new DenseTensor<float>(new float[] { state_ins }, new int[] { batchSize }))
			};
			foreach (var key in obs.Keys)
			{
				var subObs = obs[key];
				// Fill the input tensors for each key of the observation
				// create span of observation from specific inputSize
				var obsData = new float[subObs.Count]; //There's probably a better way to do this
				for (int i = 0; i < subObs.Count; i++)
				{
					obsData[i] = subObs[i];
				}
				modelInputsList.Add(
					NamedOnnxValue.CreateFromTensor(key, new DenseTensor<float>(obsData, new int[] { batchSize, subObs.Count }))
				);
			}

			IReadOnlyCollection<string> outputNames = new List<string> { "output", "state_outs" }; //ONNX is sensible to these names, as well as the input names

			IDisposableReadOnlyCollection<DisposableNamedOnnxValue> results;
			//We do not use "using" here so we get a better exception explaination later
			try
			{
				results = session.Run(modelInputsList, outputNames);
			}
			catch (OnnxRuntimeException e)
			{
				//This error usually means that the model is not compatible with the input, beacause of the input shape (size)
				GD.Print("Error at inference: ", e);
				return null;
			}
			//Can't convert IEnumerable<float> to Variant, so we have to convert it to an array or something
			Godot.Collections.Dictionary<string, Godot.Collections.Array<float>> output = new Godot.Collections.Dictionary<string, Godot.Collections.Array<float>>();
			DisposableNamedOnnxValue output1 = results.First();
			DisposableNamedOnnxValue output2 = results.Last();
			Godot.Collections.Array<float> output1Array = new Godot.Collections.Array<float>();
			Godot.Collections.Array<float> output2Array = new Godot.Collections.Array<float>();

			foreach (float f in output1.AsEnumerable<float>())
			{
				output1Array.Add(f);
			}

			foreach (float f in output2.AsEnumerable<float>())
			{
				output2Array.Add(f);
			}

			output.Add(output1.Name, output1Array);
			output.Add(output2.Name, output2Array);

			//Output is a dictionary of arrays, ex: { "output" : [0.1, 0.2, 0.3, 0.4, ...], "state_outs" : [0.5, ...]}
			results.Dispose();
			return output;
		}
		/// <include file='docs/ONNXInference.xml' path='docs/members[@name="ONNXInference"]/Load/*'/>
		public InferenceSession LoadModel(string Path)
{
	GD.Print($"[ONNX] Opening model: {Path}");

	using Godot.FileAccess file = Godot.FileAccess.Open(
		Path,
		Godot.FileAccess.ModeFlags.Read
	);

	if (file == null)
	{
		throw new Exception(
			$"Could not open ONNX model: {Path}. Error: {Godot.FileAccess.GetOpenError()}"
		);
	}

	long fileSize = (long)file.GetLength();

	GD.Print($"[ONNX] Model file size: {fileSize} bytes");

	if (fileSize <= 0)
	{
		throw new Exception("ONNX model file is empty");
	}

	byte[] model = file.GetBuffer((int)fileSize);

	GD.Print($"[ONNX] Bytes loaded: {model.Length}");

	if (model.Length != fileSize)
	{
		throw new Exception("Model file was not read completely");
	}

	GD.Print("[ONNX] Creating InferenceSession...");

	var loadedSession = new InferenceSession(model, SessionOpt);

	GD.Print("[ONNX] InferenceSession created successfully");

	return loadedSession;
}
		public void FreeDisposables()
		{
			session.Dispose();
			SessionOpt.Dispose();
		}
	}
}
