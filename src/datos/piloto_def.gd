class_name PilotoDef
extends Resource
## A driver: which character drives which kart. One .tres per driver in res://datos/pilotos/.

@export var nombre: String = ""
## Inherited scene of the character's .glb with personaje.gd on its root.
@export var personaje: PackedScene
## Inherited scene of the kart's .glb with coche_visual.gd on its root.
@export var coche: PackedScene
@export var icono: Texture2D
