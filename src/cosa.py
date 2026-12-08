from pathlib import Path
from stable_baselines3 import PPO
import torch

CHECKPOINT_ZIP = (
    r"runs\custom_track\custom_track_ppo_1_checkpoints\custom_track_ppo_1_200000_steps.zip"
)
OUT_ONNX = "underwater_kart_200k.onnx"


class GodotRlOnnxWrapper(torch.nn.Module):
  """Wraps SB3 PPO policy with Dict obs ('obs') and state_ins/state_outs contract."""

  def __init__(self, policy):
    super().__init__()
    self.policy = policy

  def forward(self, obs: torch.Tensor, state_ins: torch.Tensor):
    obs_dict = {"obs": obs}
    actions, _, _ = self.policy.forward(obs_dict, deterministic=True)
    return actions, state_ins


def main() -> None:
  zip_path = Path(CHECKPOINT_ZIP)
  if not zip_path.exists():
    raise FileNotFoundError(f"Checkpoint not found: {zip_path}")

  model = PPO.load(str(zip_path), device="cpu")
  wrapper = GodotRlOnnxWrapper(model.policy).eval()

  dummy_obs = torch.zeros((1, 11), dtype=torch.float32)
  dummy_state_ins = torch.zeros((1,), dtype=torch.float32)

  torch.onnx.export(
        wrapper,
        (dummy_obs, dummy_state_ins),
        OUT_ONNX,
        input_names=["obs", "state_ins"],
        output_names=["output", "state_outs"],
        dynamic_axes={
            "obs": {0: "batch_size"},
            "state_ins": {0: "batch_size"},
            "output": {0: "batch_size"},
            "state_outs": {0: "batch_size"},
        },
        opset_version=17,
        dynamo=False,
    )
  print(f"Exported ONNX model to: {Path(OUT_ONNX).resolve()}")


if __name__ == "__main__":
  main()