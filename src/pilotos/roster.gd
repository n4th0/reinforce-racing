class_name Roster
extends Resource
## List of available drivers (res://pilotos/roster.tres).

@export var pilotos: Array[PilotoDef] = []


func buscar(nombre: String) -> PilotoDef:
	for p in pilotos:
		if p and p.nombre == nombre:
			return p
	return null


func aleatorio() -> PilotoDef:
	return pilotos.pick_random() if not pilotos.is_empty() else null
