# Reinforce Racing

Kart de carreras en un circuito helado (**Godot 4.7 .NET / C#**) controlado por un agente entrenado con **aprendizaje por refuerzo (PPO)** usando [Godot RL Agents](https://github.com/edbeeching/godot_rl_agents) y **Stable-Baselines3**. El modelo entrenado se exporta a **ONNX** y se ejecuta dentro de Godot con **ONNX Runtime** (C#).

```
Godot (.NET)  <──── TCP (godot-rl) ────>  Python (Stable-Baselines3 · PPO)
   kart + pista                              entrena la política
   ▲                                              │
   └──── arctic_kart_2actions_11obs.onnx ◄────────┘  (exportación ONNX)
```

---

## Índice

1. [Estructura del repositorio](#estructura-del-repositorio)
2. [Requisitos](#requisitos)
3. [Instalación](#instalación)
4. [Abrir el proyecto en Godot](#abrir-el-proyecto-en-godot)
5. [Entrenar](#entrenar)
6. [Ver las métricas](#ver-las-métricas)
7. [Ejecutar el modelo entrenado (inferencia)](#ejecutar-el-modelo-entrenado-inferencia)
8. [Exportar el juego](#exportar-el-juego)
9. [Detalles del entorno RL](#detalles-del-entorno-rl)
10. [Problemas frecuentes](#problemas-frecuentes)
11. [Licencia y créditos](#licencia-y-créditos)

---

## Estructura del repositorio

```
reinforce-racing/
├── LICENSE
└── src/                                  ← raíz del proyecto Godot (project.godot)
    ├── KartMapas.csproj / KartMapas.sln  ← proyecto C# (Godot.NET.Sdk 4.7.2, net8.0)
    ├── project.godot
    ├── environment.yml                   ← entorno conda de Python (kart-onnx)
    ├── export_presets.cfg                ← preset de exportación Linux
    ├── arctic_kart_2actions_11obs.onnx   ← modelo entrenado (política)
    ├── arctic_kart_2actions_11obs.onnx.data  ← pesos del modelo (necesario junto al .onnx)
    ├── addons/godot_rl_agents/           ← plugin Godot RL Agents (Sync, sensores, ONNX en C#)
    ├── maps/
    │   ├── mapa_hielo.tscn               ← escena principal
    │   ├── track.gd                      ← pista (Path3D), checkpoints, superficies
    │   ├── arctic_scenery.gd             ← decorado ártico
    │   ├── test_kart.gd                  ← física del kart
    │   └── kart_ai_controller.gd         ← observaciones, acciones y recompensas
    ├── assets/props/hielo/               ← modelos .glb (iglú, iceberg, pinos…)
    ├── python/stable_baselines3_example.py   ← script de entrenamiento
    ├── runs/                             ← logs de TensorBoard y checkpoints
    └── exports/                          ← ejecutables exportados (ice-v1, ice-v2)
```

---

## Requisitos

| Componente | Versión | Notas |
|---|---|---|
| **Godot Engine – .NET** | **4.7.2** (versión *.NET*, no la estándar) | El proyecto usa `Godot.NET.Sdk/4.7.2` y la feature `C#` |
| **.NET SDK** | **8.0** | `TargetFramework = net8.0` |
| **Python** | **3.11** | Definido en `environment.yml` |
| **Conda** (Miniconda/Anaconda) | cualquiera reciente | Recomendado para recrear el entorno exacto |
| `Microsoft.ML.OnnxRuntime` | 1.20.1 | Paquete NuGet, se restaura solo al compilar |
| GPU NVIDIA | opcional | El entorno trae librerías CUDA 13, pero PPO con MLP también funciona en CPU |

> ⚠️ Hay que descargar **“Godot Engine – .NET”** desde <https://godotengine.org/download/>. La versión estándar (sin .NET) **no** puede compilar ni ejecutar este proyecto.

---

## Instalación

### 1. Clonar / descomprimir el proyecto

```bash
git clone <url-del-repositorio> reinforce-racing
cd reinforce-racing/src
```

(o descomprime `reinforce-racing.zip` y entra en la carpeta `reinforce-racing/src`).

### 2. Instalar el SDK de .NET 8

Comprueba si ya lo tienes:

```bash
dotnet --list-sdks
```

Si no aparece una versión `8.x`, instálalo (Ubuntu/Debian):

```bash
sudo apt update
sudo apt install -y dotnet-sdk-8.0
```

En Windows/macOS usa el instalador oficial: <https://dotnet.microsoft.com/download/dotnet/8.0>.

### 3. Instalar Godot 4.7.2 (.NET)

1. Descarga **Godot 4.7.2 – .NET** desde <https://godotengine.org/download/>.
2. Descomprime y (en Linux) dale permisos:
   ```bash
   chmod +x Godot_v4.7.2-stable_mono_linux.x86_64   # el nombre puede variar según tu descarga
   ```
3. *(Solo si vas a exportar el juego)* instala las **plantillas de exportación .NET 4.7.2** desde `Editor → Administrar plantillas de exportación`.

### 4. Crear el entorno de Python con las librerías del proyecto

El archivo `src/environment.yml` contiene todas las librerías con las versiones exactas con las que se entrenó (entorno `kart-onnx`).

```bash
cd src

conda env create -f environment.yml
conda activate kart-onnx
```

Librerías principales que se instalan:

| Librería | Versión | Para qué |
|---|---|---|
| `godot-rl` | 0.8.2 | Conexión Python ⇄ Godot |
| `stable-baselines3` | 2.4.0 | Algoritmo PPO |
| `gymnasium` | 1.0.0 | Interfaz de entornos RL |
| `torch` | 2.15.0 | Redes neuronales |
| `onnx` / `onnxscript` / `onnxruntime` | 1.23.2 / 0.7.2 / 1.32.0 | Exportar y probar el modelo `.onnx` |
| `tensorboard` | 2.21.0 | Visualizar el entrenamiento |
| `numpy` | 1.26.4 | Cálculo numérico |
| `huggingface-sb3` / `huggingface-hub` | 3.0 / 0.36.2 | Dependencias de `godot-rl` |

Verifica la instalación:

```bash
python -c "import godot_rl, stable_baselines3, torch, onnx; print('OK', stable_baselines3.__version__, torch.__version__)"
```

<details>
<summary><b>Alternativa sin conda (venv + pip)</b></summary>

```bash
python3.11 -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install --upgrade pip
pip install godot-rl==0.8.2 stable-baselines3==2.4.0 gymnasium==1.0.0 \
            numpy==1.26.4 torch==2.15.0 onnx==1.23.2 onnxscript==0.7.2 \
            onnxruntime==1.32.0 tensorboard==2.21.0
```

`godot-rl` ya arrastra el resto de dependencias. Si no tienes GPU NVIDIA, puedes instalar la build de `torch` para CPU siguiendo <https://pytorch.org/get-started/locally/>.
</details>

> 💡 **Sin GPU NVIDIA:** si `conda env create` falla por los paquetes `nvidia-*` / `cuda-*`, borra esas líneas de `environment.yml` y crea el entorno de nuevo. El entrenamiento funciona igual en CPU.

---

## Abrir el proyecto en Godot

1. Ejecuta **Godot .NET 4.7.2** → `Importar` → selecciona `src/project.godot`.
2. Compila el código C# (restaura `Microsoft.ML.OnnxRuntime` desde NuGet, hace falta internet la primera vez). Cualquiera de estas dos formas:
   - Botón del **martillo** (*Build*) arriba a la derecha en el editor, o
   - Desde terminal:
     ```bash
     cd src
     dotnet build
     ```
3. Comprueba que el plugin está activo en `Proyecto → Configuración del proyecto → Plugins` (**GodotRLAgents**). Ya viene habilitado en `project.godot`.
4. La escena principal es `maps/arctic/mapa_hielo.tscn`. Contiene:
   - `Pista` (Path3D con `track.gd`)
   - `ArcticScene` (decorado)
   - `TestKart` (kart) → hijo `AIController3D` (agente RL)
   - `Sync` (nodo que comunica con Python o ejecuta el ONNX)

---

## Entrenar

### ⚠️ Paso previo: poner el nodo `Sync` en modo *Training*

En la escena guardada, el nodo `Sync` está en **modo 2 (`ONNX_INFERENCE`)**, es decir, ejecuta el modelo ya entrenado. Para entrenar:

1. Abre `maps/arctic/mapa_hielo.tscn`.
2. Selecciona el nodo **`Sync`**.
3. En el Inspector pon **`Control Mode = Training`** y guarda la escena (`Ctrl+S`).

Valores posibles de `Control Mode`: `Human` (0, prueba manual), `Training` (1), `Onnx Inference` (2).

Otros parámetros útiles del nodo `Sync`: `Action Repeat` (8 por defecto), `Speed Up`, `Onnx Model Path` y `Deterministic Inference`.

### Opción A — Entrenar con el editor de Godot (más simple)

Terminal 1 (Python):

```bash
cd src
conda activate kart-onnx

python python/stable_baselines3_example.py \
    --experiment_dir=runs/arctic_training \
    --experiment_name=arctic_ppo_2actions_5 \
    --timesteps=1000000 \
    --save_checkpoint_frequency=200000 \
    --onnx_export_path=arctic_kart_2actions_11obs.onnx
```

Python se quedará esperando conexión. Entonces, en el editor de Godot, pulsa **▶ Play** (`F5`). El entrenamiento comienza y verás el kart conduciendo en la ventana.

### Opción B — Entrenar con el ejecutable exportado (más rápido, permite paralelismo)

Primero exporta el juego (ver [Exportar el juego](#exportar-el-juego)) con `Sync` en modo *Training*. Después:

```bash
cd src
conda activate kart-onnx

python python/stable_baselines3_example.py \
    --env_path=exports/ice-v2.x86_64 \
    --experiment_dir=runs/arctic_training \
    --experiment_name=arctic_ppo_2actions_5 \
    --timesteps=1000000 \
    --save_checkpoint_frequency=200000 \
    --onnx_export_path=arctic_kart_2actions_11obs.onnx \
    --n_parallel=4 \
    --speedup=8
```

Añade `--viz` si quieres ver la ventana del juego mientras entrena.

### Parámetros del script de entrenamiento

| Parámetro | Por defecto | Descripción |
|---|---|---|
| `--env_path` | *(ninguno)* | Ejecutable de Godot. Sin él, entrena con el editor abierto |
| `--experiment_dir` | `logs/sb3` | Carpeta de logs y checkpoints (aquí se usó `runs/arctic_training`) |
| `--experiment_name` | `experiment` | Nombre de la ejecución. **Debe ser único** si guardas checkpoints |
| `--timesteps` | `1000000` | Pasos totales de entrenamiento |
| `--save_checkpoint_frequency` | *(desactivado)* | Guarda un `.zip` cada N pasos |
| `--save_model_path` | *(ninguno)* | Guarda el modelo final de SB3 (`.zip`) |
| `--onnx_export_path` | *(ninguno)* | Exporta el modelo a `.onnx` al terminar |
| `--resume_model_path` | *(ninguno)* | Continúa desde un `.zip` guardado |
| `--n_parallel` | `1` | Instancias paralelas (requiere `--env_path`) |
| `--speedup` | `1` | Acelera la física |
| `--action_repeat` | *(el del nodo Sync)* | Frame-skip |
| `--learning_rate` | `0.0003` | Tasa de aprendizaje |
| `--linear_lr_schedule` | `False` | Reduce el LR linealmente hasta 0 |
| `--n_steps` / `--batch_size` | `64` / `64` | Hiperparámetros PPO. `n_steps × n_envs` debe ser divisible entre `batch_size` |
| `--ent_coef` / `--clip_range` | `0.0001` / `0.2` | Entropía y *clipping* de PPO |
| `--seed` | `0` | Semilla |
| `--inference` | `False` | No entrena, solo ejecuta un modelo (requiere `--resume_model_path`) |

### Continuar un entrenamiento desde un checkpoint

```bash
python python/stable_baselines3_example.py \
    --resume_model_path=runs/arctic_training/arctic_ppo_2actions_checkpoints/arctic_ppo_2actions_1000000_steps.zip \
    --experiment_dir=runs/arctic_training \
    --experiment_name=arctic_ppo_2actions_6 \
    --timesteps=500000 \
    --save_checkpoint_frequency=100000 \
    --onnx_export_path=arctic_kart_2actions_11obs.onnx
```

> Si interrumpes el entrenamiento con `Ctrl+C`, el script guarda/exporta igualmente lo que se haya pedido con `--save_model_path` y/o `--onnx_export_path`.

---

## Ver las métricas

```bash
cd src
conda activate kart-onnx
tensorboard --logdir runs
```

Abre <http://localhost:6006>. Las ejecuciones anteriores están en `runs/arctic_training/` y las pruebas rápidas en `runs/smoke/`.

---

## Ejecutar el modelo entrenado (inferencia)

### Dentro de Godot (ONNX Runtime en C#)

1. Asegúrate de que **ambos** archivos están en la raíz del proyecto (`src/`):
   - `arctic_kart_2actions_11obs.onnx`
   - `arctic_kart_2actions_11obs.onnx.data` *(contiene los pesos; sin él el modelo no carga)*
2. En `maps/arctic/mapa_hielo.tscn`, nodo **`Sync`**:
   - `Control Mode = Onnx Inference`
   - `Onnx Model Path = res://arctic_kart_2actions_11obs.onnx`
3. Compila el proyecto C# y pulsa **▶ Play** (`F5`).

### Desde Python con un checkpoint de SB3

Con el editor de Godot abierto (o con `--env_path`):

```bash
python python/stable_baselines3_example.py \
    --inference \
    --resume_model_path=runs/arctic_training/arctic_ppo_2actions_checkpoints/arctic_ppo_2actions_1000000_steps.zip \
    --timesteps=20000 \
    --viz
```

### Ejecutables ya exportados

```bash
cd src/exports
chmod +x ice-v2.sh ice-v2.x86_64
./ice-v2.sh
```

> Los ejecutables de `exports/` son para **Linux x86_64**. `ice-v2` es la versión más reciente. Dependen de la carpeta `data_KartMapas_linuxbsd_x86_64/` situada junto a ellos, así que no la muevas ni la borres.

---

## Exportar el juego

El preset **Linux** ya está definido en `export_presets.cfg` (salida `exports/ice-v2.x86_64`).

1. Instala las plantillas de exportación **.NET 4.7.2** (`Editor → Administrar plantillas de exportación`).
2. Pon el nodo `Sync` en el modo que necesites (`Training` para entrenar con `--env_path`, `Onnx Inference` para jugar con la IA).
3. `Proyecto → Exportar… → Linux → Exportar proyecto` (desmarca *Exportar con depuración* si quieres la versión *release*).

Se generan `ice-v2.x86_64`, `ice-v2.pck`, `ice-v2.sh` y la carpeta `data_KartMapas_linuxbsd_x86_64/` con el runtime .NET y ONNX Runtime.

---

## Detalles del entorno RL

**Algoritmo:** PPO (`MultiInputPolicy`) de Stable-Baselines3.

### Observaciones (11 valores)

| # | Valor |
|---|---|
| 1 | Velocidad normalizada |
| 2 | Objetivo *look-ahead* en X (coordenadas locales) |
| 3 | Objetivo *look-ahead* en Z (coordenadas locales) |
| 4 | Desplazamiento lateral respecto al centro de la pista |
| 5 | Multiplicador de velocidad de la superficie |
| 6 | Multiplicador de agarre de la superficie |
| 7 | Superficie resbaladiza (0/1) |
| 8 | Seno del error de rumbo |
| 9 | Coseno del error de rumbo |
| 10 | Velocidad lateral |
| 11 | Velocidad hacia delante |

### Acciones (2 continuas, rango [-1, 1])

| Acción | Efecto |
|---|---|
| `steer` | Dirección (izquierda / derecha) |
| `drive` | Acelerar (+) / frenar (−) |

### Recompensas (`kart_scripts/kart_ai_controller.gd`)

| Componente | Valor |
|---|---|
| Progreso a lo largo de la pista | `+200 × Δprogreso` |
| Desviación lateral | `−0.05 × (offset/ancho)²` |
| Velocidad hacia delante | `+0.01 × ratio de velocidad` |
| Penalización por tiempo | `−0.002` por paso |
| Checkpoint | `+0.2` |
| Zona turbo | `+0.2` |
| Vuelta completada | `+20` (y termina el episodio) |
| Estancamiento (60 pasos sin avanzar) | `−5` y termina el episodio |
| Límite de episodio | 1200 pasos |

---

## Problemas frecuentes

| Problema | Solución |
|---|---|
| Godot no compila / aparece error de C# | Usa la versión **.NET** de Godot 4.7.2 y el SDK de .NET 8. Ejecuta `dotnet build` en `src/` |
| `NuGet`: no se puede restaurar `Microsoft.ML.OnnxRuntime` | Necesitas conexión a internet la primera vez que compilas |
| Python se queda esperando y Godot no conecta | Comprueba que `Sync` está en **Training** y que ejecutaste Python *antes* de pulsar Play. Si el puerto está ocupado, cierra instancias antiguas o usa otro con `--port=XXXX` en Godot |
| `RuntimeError: ... checkpoints folder already exists` | Cambia `--experiment_name` (o `--experiment_dir`), o borra la carpeta de checkpoints anterior |
| El kart no se mueve con el modelo ONNX | Falta el archivo `.onnx.data` junto al `.onnx`, o `Sync` no está en `Onnx Inference` |
| Error de dimensiones al cargar un modelo | El modelo espera **11 observaciones y 2 acciones**; si cambias el controlador hay que reentrenar y reexportar |
| `conda env create` falla con paquetes CUDA | Elimina las líneas `nvidia-*` y `cuda-*` de `environment.yml` (se entrena en CPU) |
| Advertencia por `res://icon.svg` | El `config/icon` apunta a un icono que no está en el repositorio; es inofensiva |
| `x86_64` no se ejecuta | `chmod +x exports/ice-v2.x86_64 exports/ice-v2.sh` |

---

## Licencia y créditos

- Plugin [Godot RL Agents](https://github.com/edbeeching/godot_rl_agents) por Edward Beeching.
- [Stable-Baselines3](https://github.com/DLR-RM/stable-baselines3), [ONNX Runtime](https://onnxruntime.ai/) y [Godot Engine](https://godotengine.org/).
