"""Prepare an axolotl (rig "Axolotl_Rig", kart "Coche_Raiz") and export it for Godot.

blender --background <axolotl.blend> --python blender/exportar_ajolote.py -- <name> <src folder>

It never saves the .blend. The result uses the same node, bone and clip names as Pingu,
so the game's scripts and AnimationTree work without changes.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Quaternion, Vector

nombre, src = sys.argv[sys.argv.index("--") + 1:]
D, C = bpy.data, bpy.context
escena = C.scene
FPS = 24        # Like Pingu's clips.
ESCALA = 0.46   # Makes the kart as long as Pingu's (1.7 m).
TEXTURA = 512
MAX_VERTICES = 10000  # Per piece; only the blue axolotl needs reducing.

rig, coche = D.objects["Axolotl_Rig"], D.objects["Coche_Raiz"]
if C.mode != "OBJECT":
    bpy.ops.object.mode_set(mode="OBJECT")

# 1. Read the clips of the .blend before changing anything.
# Each clip is a list of poses: {bone: (location, rotation, scale)} at 24 fps.
CONDUCIR = "Conducir"
fps_origen = escena.render.fps / escena.render.fps_base


def buscar_accion(clave):
    return next((a for a in D.actions if a.name.split(".")[0] == clave), None)


def leer_pose(clave, fotograma):
    a = buscar_accion(clave)
    if a is None:
        raise SystemExit(f"Missing action: {clave}")
    ranura = next((s for s in a.slots if s.identifier == "OBAxolotl_Rig"), None)
    # Driving actions only store the bones they move: the rest stay as in the seated pose.
    base = leer_pose(CONDUCIR, 1) if ranura and clave != CONDUCIR else {}
    for h in rig.pose.bones:
        h.matrix_basis = Matrix.LocRotScale(*base[h.name]) if base else Matrix()
    datos = rig.animation_data_create()
    for pista in datos.nla_tracks:
        pista.mute = True
    datos.action = a
    datos.action_slot = ranura or a.slots[0]
    escena.frame_set(int(fotograma), subframe=fotograma - int(fotograma))
    return {h.name: tuple(x.copy() for x in h.matrix_basis.decompose()) for h in rig.pose.bones}


def leer_clip(clave, segundos=None):
    """Whole action resampled to 24 fps; `segundos` stretches or shortens it."""
    ini, fin = buscar_accion(clave).frame_range
    segundos = segundos or (fin - ini) / fps_origen
    n = max(1, round(segundos * FPS))
    return [leer_pose(clave, ini + (fin - ini) * i / n) for i in range(n + 1)]


def girar(pose, hueso, x=0.0, y=0.0, z=0.0):
    """Add a rotation (degrees) around the character's own axes: x = nod, y = lean, z = turn."""
    b = rig.data.bones[hueso].matrix_local.to_quaternion()
    q = Quaternion((0, 0, 1), math.radians(z)) @ Quaternion((0, 1, 0), math.radians(y)) @ Quaternion((1, 0, 0), math.radians(x))
    loc, rot, esc = pose[hueso]
    pose[hueso] = (loc, (b.inverted() @ q @ b) @ rot, esc)


def mover(pose, hueso, v):
    b = rig.data.bones[hueso].matrix_local.to_quaternion()
    loc, rot, esc = pose[hueso]
    pose[hueso] = (loc + b.inverted() @ Vector(v), rot, esc)


def cola_y_branquias(pose, fase, fuerza=1.0):
    for i in range(1, 5):
        girar(pose, f"tail.00{i}", z=4 * fuerza * math.sin(fase - i * 0.6))
    for lado, s in (("L", 1), ("R", -1)):
        for fila in ("gill_out", "gill_in"):
            girar(pose, f"{fila}.001.{lado}", y=s * 2.5 * fuerza * math.sin(fase))


def generar(n, base, cambio):
    """n + 1 poses; cambio(pose, t) edits a copy of the base pose, with t from 0 to 1."""
    poses = []
    for i in range(n + 1):
        p = dict(base)
        cambio(p, i / n)
        poses.append(p)
    return poses


def pose_media(clave, fraccion):
    ini, fin = buscar_accion(clave).frame_range
    p = leer_pose(clave, round(ini + (fin - ini) * fraccion))
    return [p, p]


sentado = leer_pose(CONDUCIR, buscar_accion(CONDUCIR).frame_range[0])
de_pie = leer_pose("Idle", 1)


def respirar(p, t):
    f = math.tau * t
    girar(p, "chest", x=1.2 * math.sin(f))
    girar(p, "head", x=-1.2 * math.sin(f))
    cola_y_branquias(p, f)


def temblar(p, t):
    f = math.tau * t
    girar(p, "chest", y=5 * math.sin(f), x=2 * math.sin(2 * f))
    girar(p, "head", y=-4 * math.sin(f), z=5 * math.sin(f))
    cola_y_branquias(p, f, 2.5)


def acelerar(p, t):
    # Gentle: this pose is on screen for most of the race.
    girar(p, "chest", x=-4)
    girar(p, "head", x=-2)
    for lado, s in (("L", 1), ("R", -1)):
        girar(p, f"gill_out.001.{lado}", z=s * 8)


def aterrizar(p, t):
    k = math.sin(math.pi * min(1.0, t * 1.15)) * (1 - 0.4 * t)
    mover(p, "hips", (0, 0, -0.08 * k))
    girar(p, "chest", x=10 * k)
    girar(p, "head", x=8 * k)


def derrota(p, t):
    k = min(1.0, t / 0.35)
    k = k * k * (3 - 2 * k)
    no = math.sin(math.tau * 2 * max(0.0, t - 0.35) / 0.65) if t > 0.35 else 0.0
    girar(p, "spine", x=8 * k)
    girar(p, "chest", x=10 * k)
    girar(p, "head", x=14 * k, z=9 * no)
    for lado, s in (("L", 1), ("R", -1)):
        girar(p, f"arm.{lado}", y=s * 12 * k)
        for fila in ("gill_out", "gill_in"):
            girar(p, f"{fila}.001.{lado}", y=s * 22 * k)


def parpadear(p, t):
    k = 1 - 0.92 * math.sin(math.pi * t)
    for ojo in ("eye.L", "eye.R"):
        eje = max(range(3), key=lambda i: abs(rig.data.bones[ojo].matrix_local.to_3x3().col[i].z))
        esc = Vector((1, 1, 1))
        esc[eje] = k
        p[ojo] = (p[ojo][0], p[ojo][1], esc)


feliz = leer_clip("Happy")
CLIPS = {
    # In the kart
    "conducir_loop": generar(48, sentado, respirar),
    "girar_izq": pose_media("Girar volante izquierda", 0.45),
    "girar_der": pose_media("Girar volante derecha", 0.45),
    "acelerar": generar(1, sentado, acelerar),
    "frenar": pose_media("Frenazo", 0.4),
    "derrapar_loop": generar(16, sentado, temblar),
    "turbo": leer_clip("Viento de cara", 1.0),
    "golpe": leer_clip("Frenazo", 0.65),
    "aterrizar": generar(12, sentado, aterrizar),
    "parpadeo": generar(6, sentado, parpadear),
    # Standing
    "cin_victoria": feliz + feliz[1:],
    "cin_derrota": generar(48, de_pie, derrota),
    "cin_saludo": leer_clip("Wave"),
    "cin_caminar_loop": leer_clip("Walk"),
}
SENTADOS = [c for c in CLIPS if not c.startswith("cin_")]
# Seat position: where the driving action puts the rig, relative to the kart.
leer_pose(CONDUCIR, 1)
movil, accion = rig.parent, buscar_accion(CONDUCIR)
ranura_movil = next((s for s in accion.slots if movil and s.identifier == "OB" + movil.name), None)
if ranura_movil:
    datos_movil = movil.animation_data_create()
    for pista in datos_movil.nla_tracks:
        pista.mute = True
    datos_movil.action, datos_movil.action_slot = accion, ranura_movil
    escena.frame_set(1)
C.view_layer.update()
asiento = (coche.matrix_world.inverted() @ rig.matrix_world).translation.copy()
if asiento.length > 1.0:
    raise SystemExit(f"The axolotl is not in its seat while driving: {asiento}")

# 2. Keep only the axolotl and its kart, in the rest pose.
for o in D.objects:
    o.animation_data_clear()
utiles = {o for o in [*coche.children_recursive, *rig.children_recursive] if not (o.type == "MESH" and o.hide_render)}
for o in list(D.objects):
    if o not in utiles and o not in (rig, coche):
        D.objects.remove(o, do_unlink=True)
for c in list(rig.constraints):
    rig.constraints.remove(c)
rig.data.pose_position = "REST"
rig.hide_set(False)
C.view_layer.update()
mallas = [o for o in D.objects if o.type == "MESH"]
for o in mallas:
    o.hide_set(False)
    o.hide_viewport = False

# 3. Bake procedural paint: glTF only understands plain colours and images.
escena.render.engine = "CYCLES"
escena.cycles.device = "CPU"
escena.cycles.samples = 1
escena.render.bake.use_selected_to_active = False


def principled(mat):
    return next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if mat and mat.node_tree else None


def activar(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    C.view_layer.objects.active = o


def aplicar(o):
    """Apply every modifier. In the rest pose the armature changes nothing."""
    for m in list(o.modifiers):
        if m.type == "ARMATURE":
            o.modifiers.remove(m)
        elif m.type == "SUBSURF":
            m.levels = min(m.levels, 1)
    C.view_layer.update()
    grafo = C.evaluated_depsgraph_get()
    malla = D.meshes.new_from_object(o.evaluated_get(grafo), preserve_all_data_layers=True, depsgraph=grafo)
    o.modifiers.clear()
    o.data = malla
    if len(malla.vertices) > MAX_VERTICES:
        activar(o)
        m = o.modifiers.new("Reducir", "DECIMATE")
        m.ratio = MAX_VERTICES / len(malla.vertices)
        bpy.ops.object.modifier_apply(modifier=m.name)


for o in mallas:
    aplicar(o)
    for ranura in o.material_slots:
        p = principled(ranura.material)
        color = p.inputs["Base Color"] if p else None
        if not (color and color.is_linked and color.links[0].from_node.type != "TEX_IMAGE"):
            continue
        mat = ranura.material = ranura.material.copy()
        p = principled(mat)
        nodos, enlaces = mat.node_tree.nodes, mat.node_tree.links
        activar(o)
        for capa in list(o.data.uv_layers):
            o.data.uv_layers.remove(capa)
        o.data.uv_layers.active = o.data.uv_layers.new(name="Horneado")
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(island_margin=0.01)
        bpy.ops.object.mode_set(mode="OBJECT")
        imagen = D.images.new(f"{nombre}_{o.name}".replace("-", "m"), TEXTURA, TEXTURA)
        destino = nodos.new("ShaderNodeTexImage")
        destino.image = imagen
        nodos.active = destino
        salida = next(n for n in nodos if n.type == "OUTPUT_MATERIAL" and n.is_active_output)
        emision = nodos.new("ShaderNodeEmission")
        enlaces.new(p.inputs["Base Color"].links[0].from_socket, emision.inputs["Color"])
        superficie = salida.inputs["Surface"].links[0].from_socket
        enlaces.new(emision.outputs[0], salida.inputs["Surface"])
        bpy.ops.object.bake(type="EMIT", margin=6)
        enlaces.new(superficie, salida.inputs["Surface"])
        nodos.remove(emision)
        imagen.pack()
        enlaces.new(destino.outputs["Color"], p.inputs["Base Color"])

for mat in D.materials:
    p = principled(mat)
    for entrada in ("Roughness", "Metallic", "Normal", "Coat Normal", "Coat Weight") if p else ():
        for e in list(p.inputs[entrada].links):
            if e.from_node.type not in {"TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR"}:
                mat.node_tree.links.remove(e)

# 4. Kart: real size, centred on the origin, with the node names that coche_visual.gd expects.
a_coche = Matrix.Scale(ESCALA, 4) @ coche.matrix_world.inverted()


def vacio(nombre_nodo, padre, matriz):
    e = D.objects.new(nombre_nodo, None)
    escena.collection.objects.link(e)
    e.parent = padre
    e.matrix_local = matriz
    return e


def unir(objetos, nombre_nodo, padre, espacio):
    """Join the meshes into one, in the coordinates given by `espacio`."""
    for o in objetos:
        if o.data.users > 1:
            o.data = o.data.copy()
        m = espacio.inverted() @ a_coche @ o.matrix_world
        o.data.transform(m)
        if m.determinant() < 0:
            o.data.flip_normals()
        o.parent = None
        o.matrix_world = Matrix()
    activar(objetos[0])
    for o in objetos:
        o.select_set(True)
    if len(objetos) > 1:
        bpy.ops.object.join()
    o = C.view_layer.objects.active
    o.name = nombre_nodo
    o.parent = padre
    o.matrix_parent_inverse.identity()
    o.matrix_basis.identity()
    return o


def sitio(o):
    loc, rot, _ = (a_coche @ o.matrix_world).decompose()
    return Matrix.Translation(loc) @ rot.to_matrix().to_4x4()


raiz = vacio("Control coche", None, Matrix())
chasis = vacio("Chasis", raiz, Matrix())
RUEDAS = {"DI": "Rueda delantera izquierda", "DD": "Rueda delantera derecha",
          "TI": "Rueda trasera izquierda", "TD": "Rueda trasera derecha"}
sueltas = set()
for clave, nodo in RUEDAS.items():
    rueda = D.objects[f"Coche_Rueda_{clave}"]
    centro = Matrix.Translation((a_coche @ rueda.matrix_world).translation)
    unir([rueda], "Malla " + nodo.lower(), vacio(nodo, chasis, centro), centro)
    sueltas.add(rueda)
volante, base = D.objects["Coche_Volante"], D.objects["Coche_Volante_Base"]
lugar = sitio(base)
unir([volante], "Volante", vacio("Pivote volante", chasis, lugar), lugar)
sueltas.add(volante)
unir([o for o in coche.children_recursive if o.type == "MESH" and o not in sueltas], "Carroceria", chasis, Matrix())
for o in [coche, *coche.children_recursive]:
    if o.type == "EMPTY":
        D.objects.remove(o, do_unlink=True)

# 5. Axolotl: one skinned mesh. The pieces that hung from a bone follow it with full weight.
piezas = [o for o in rig.children_recursive if o.type == "MESH"]
for o in piezas:
    if o.data.users > 1:
        o.data = o.data.copy()
    o.data.transform(rig.matrix_world.inverted() @ o.matrix_world)
    if o.parent_type == "BONE":
        hueso = o.parent_bone
        o.vertex_groups.clear()
        o.vertex_groups.new(name=hueso).add(range(len(o.data.vertices)), 1.0, "REPLACE")
    o.parent = None
    o.matrix_world = Matrix()
cuerpo = D.objects["Axolotl_Cuerpo"]
activar(cuerpo)
for o in piezas:
    o.select_set(True)
bpy.ops.object.join()
cuerpo.name = "Ajolote"
rig.name = "Rig"
rig.parent = None
rig.matrix_world = Matrix.Scale(ESCALA, 4)
cuerpo.parent = rig
cuerpo.matrix_parent_inverse.identity()
cuerpo.matrix_basis.identity()
cuerpo.modifiers.new("Armature", "ARMATURE").object = rig
rig.data.pose_position = "POSE"

# 6. Write the clips. The seated ones include the seat position, like Pingu's.
for a in list(D.actions):
    D.actions.remove(a)
escena.render.fps, escena.render.fps_base = FPS, 1.0
# The AnimationTree only lets the blink move the bones called ojo.L and ojo.R.
NUEVO = {"eye.L": "ojo.L", "eye.R": "ojo.R"}
suelo = min((v.co.z for v in cuerpo.data.vertices))
for clip in CLIPS:
    poses = CLIPS[clip] = [dict(p) for p in CLIPS[clip]]  # Some clips use the same pose twice.
    for p in poses:
        mover(p, "root", asiento if clip in SENTADOS else (0, 0, -suelo))
for viejo, nuevo in NUEVO.items():
    rig.data.bones[viejo].name = nuevo
rig.animation_data_create()
for h in rig.pose.bones:
    h.rotation_mode = "QUATERNION"
for clip, poses in CLIPS.items():
    a = rig.animation_data.action = D.actions.new(clip)
    previo = {}
    for i, pose in enumerate(poses, 1):
        for hueso, (loc, rot, esc) in pose.items():
            h = rig.pose.bones[NUEVO.get(hueso, hueso)]
            rot = rot.copy()
            if hueso in previo and previo[hueso].dot(rot) < 0:
                rot.negate()
            previo[hueso] = rot
            h.location, h.rotation_quaternion, h.scale = loc, rot, esc
            for canal in ("location", "rotation_quaternion", "scale"):
                h.keyframe_insert(canal, frame=i)
    a.use_fake_user = True

# The chassis bounces are the ones of Pingu's kart, read from the game itself.
antes = set(D.objects)
bpy.ops.import_scene.gltf(filepath=str(Path(src) / "assets/coches/coche_pingu/coche_pingu.glb"))
for o in set(D.objects) - antes:
    o.animation_data_clear()
    D.objects.remove(o, do_unlink=True)


# 7. Export the character and the kart separately, each with its own clips.
def exportar(objeto, animado, prefijo, ruta):
    ruta.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in [objeto, *objeto.children_recursive]:
        o.select_set(True)
    datos = animado.animation_data_create()
    datos.action = None
    for a in D.actions:
        if a.name.startswith("coche_") != (prefijo == "coche_"):
            continue
        pista = datos.nla_tracks.new()
        pista.name = a.name
        pista.strips.new(a.name, 1, a).action_slot = a.slots[0]
    bpy.ops.export_scene.gltf(filepath=str(ruta), export_format="GLB", use_selection=True,
                              export_animation_mode="NLA_TRACKS", export_yup=True, export_apply=False)
    vertices = sum(len(o.data.vertices) for o in [objeto, *objeto.children_recursive] if o.type == "MESH")
    print(f"OK {ruta} | {vertices} vertices | {[t.name for t in datos.nla_tracks]}")


assets = Path(src) / "assets"
exportar(rig, rig, "", assets / "personajes" / nombre / f"{nombre}.glb")
exportar(raiz, chasis, "coche_", assets / "coches" / f"coche_{nombre}" / f"coche_{nombre}.glb")
