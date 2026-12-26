"""Export SB3 checkpoints to ONNX so Godot can show each training stage.

Run:  python entrenamiento/exportar_checkpoints.py
"""
from pathlib import Path

import torch
from stable_baselines3 import PPO

CHECKPOINTS = Path("runs/arctic_training/arctic_ppo_2actions_checkpoints")
SALIDA = Path(__file__).resolve().parents[1] / "src/ia/modelos"


class Politica(torch.nn.Module):
    def __init__(self, policy):
        super().__init__()
        self.policy = policy

    def forward(self, obs, state_ins):
        acciones, _, _ = self.policy({"obs": obs}, deterministic=True)
        return acciones, state_ins


def exportar(policy, nombre):
    destino = SALIDA / f"{nombre}.onnx"
    torch.onnx.export(
        Politica(policy).eval(),
        (torch.zeros(1, 11), torch.zeros(1)),
        str(destino),
        input_names=["obs", "state_ins"],
        output_names=["output", "state_outs"],
        dynamic_axes={n: {0: "batch_size"} for n in ("obs", "state_ins", "output", "state_outs")},
        opset_version=17,
        dynamo=False,
    )
    print("OK", destino)


SALIDA.mkdir(exist_ok=True)
for pasos in (200_000, 600_000):
    modelo = PPO.load(CHECKPOINTS / f"arctic_ppo_2actions_{pasos}_steps.zip", device="cpu")
    exportar(modelo.policy, f"arctic_{pasos // 1000}k")

# Same network with new random weights: the starting point, before any learning.
torch.manual_seed(0)
sin_entrenar = modelo.policy_class(
    modelo.observation_space, modelo.action_space, modelo.lr_schedule, **modelo.policy_kwargs
)
exportar(sin_entrenar, "arctic_0k")
