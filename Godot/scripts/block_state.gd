class_name BlockState
extends RefCounted

var id: String
var rotation: int
var data: Dictionary

func _init(namespaced_id: String = "", orientation: int = 0, dynamic_data: Dictionary = {}) -> void:
	id = namespaced_id
	rotation = posmod(orientation, 4)
	data = dynamic_data.duplicate(true)

func to_dictionary() -> Dictionary:
	return {
		"id": id,
		"rotation": rotation,
		"data": data.duplicate(true)
	}
