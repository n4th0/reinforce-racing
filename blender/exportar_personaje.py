"""Prepare a character that uses Pingu's rig (Pato, Panda) and export it for Godot.

blender --background <character.blend> --python exportar_personaje.py -- <pingu.blend> <name> <src folder>
"""
import sys
from pathlib import Path

import bpy

pingu, nombre, src = sys.argv[sys.argv.index("--") + 1:]
D, C = bpy.data, bpy.context
escena = C.scene

# 1. Keep only what the game needs: the armature, the kart and their visible meshes.
rig = next(o for o in D.objects if o.type == "ARMATURE")
coche = D.objects["Control coche"]


def cuelga_de(o, raiz):
    while o:
        if o == raiz:
            return True
        o = o.parent
    return False


for o in list(D.objects):
    util = cuelga_de(o, rig) or cuelga_de(o, coche)
    if not util or (o.hide_render and o.type != "EMPTY" and not o.children):
        D.objects.remove(o, do_unlink=True)

# 2. Replace every action with Pingu's: the skeletons are identical.
rig.name = "Rig"
rig.parent = None  # In these files the character hangs from the kart.
rig.location, rig.rotation_euler, rig.scale = (0, 0, 0), (0, 0, 0), (1, 1, 1)
for o in D.objects:
    o.animation_data_clear()
for a in list(D.actions):
    D.actions.remove(a)
with D.libraries.load(pingu) as (origen, destino):
    destino.actions = list(origen.actions)
for hueso in rig.pose.bones:
    hueso.matrix_basis.identity()
coche.location, coche.rotation_euler = (0, 0, 0), (0, 0, 0)

# 3. Lighter meshes, then apply every modifier except the armature.
for o in list(D.objects):
    if o.type not in {"MESH", "CURVE"}:
        continue
    o.hide_set(False)
    o.hide_viewport = False
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    C.view_layer.objects.active = o
    for m in o.modifiers:
        if m.type == "SUBSURF":
            m.levels = min(m.levels, 1)
    if o.type == "CURVE":
        bpy.ops.object.convert(target="MESH")
        continue
    if o.data.users > 1:
        o.data = o.data.copy()
    for m in list(o.modifiers):
        if m.type != "ARMATURE":
            try:
                bpy.ops.object.modifier_apply(modifier=m.name)
            except RuntimeError:
                o.modifiers.remove(m)

# 4. glTF only understands plain colours and images: bake procedural colours to textures.
escena.render.engine = "CYCLES"
escena.cycles.device = "CPU"
escena.cycles.samples = 1


def principled(mat):
    return next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)


def procedural(mat):
    p = principled(mat)
    c = p.inputs["Base Color"] if p else None
    return bool(c and c.is_linked and c.links[0].from_node.type != "TEX_IMAGE")


for o in [o for o in D.objects if o.type == "MESH"]:
    for i, ranura in enumerate(o.material_slots):
        if not ranura.material or not procedural(ranura.material):
            continue
        mat = ranura.material = ranura.material.copy()
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        C.view_layer.objects.active = o
        uv = o.data.uv_layers.new(name="Horneado")
        o.data.uv_layers.active = uv
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(island_margin=0.01)
        bpy.ops.object.mode_set(mode="OBJECT")
        imagen = D.images.new(f"{nombre}_{mat.name.split('.')[0]}_{o.name}", 1024, 1024)
        nodos, enlaces = mat.node_tree.nodes, mat.node_tree.links
        destino = nodos.new("ShaderNodeTexImage")
        destino.image = imagen
        nodos.active = destino
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, margin=8)
        imagen.pack()
        p = principled(mat)
        enlaces.new(destino.outputs["Color"], p.inputs["Base Color"])
        for capa in [c for c in o.data.uv_layers if c.name != "Horneado"]:
            o.data.uv_layers.remove(capa)
        for entrada in ("Roughness", "Normal"):
            for e in list(p.inputs[entrada].links):
                enlaces.remove(e)

for mat in D.materials:
    p = principled(mat) if mat.node_tree else None
    if p:
        for entrada in ("Roughness", "Normal"):
            for e in list(p.inputs[entrada].links):
                if e.from_node.type not in {"TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR"}:
                    mat.node_tree.links.remove(e)


# 5. Export the character and the kart separately, each with its own clips.
def exportar(raiz, con_coche, ruta):
    ruta.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    objetos = [o for o in D.objects if cuelga_de(o, raiz)]
    for o in objetos:
        o.hide_set(False)
        o.select_set(True)
    animado = D.objects["Chasis"] if con_coche else rig
    animado.animation_data_create()
    for a in D.actions:
        if a.name.startswith("coche_") != con_coche:
            continue
        pista = animado.animation_data.nla_tracks.new()
        pista.name = a.name
        tira = pista.strips.new(a.name, 1, a)
        tira.action_slot = a.slots[0]
    bpy.ops.export_scene.gltf(
        filepath=str(ruta), export_format="GLB", use_selection=True,
        export_animation_mode="NLA_TRACKS", export_yup=True, export_apply=False,
    )
    animado.animation_data_clear()
    print("OK", ruta)


base = Path(src) / "assets"
exportar(rig, False, base / "personajes" / nombre / f"{nombre}.glb")
exportar(coche, True, base / "coches" / f"coche_{nombre}" / f"coche_{nombre}.glb")
