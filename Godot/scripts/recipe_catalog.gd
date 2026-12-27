class_name RecipeCatalog
extends RefCounted

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const DATA_PATH := "res://data/recipes.json"
const VALID_STATIONS := ["inventory", "furnace", "stonecutter"]

var _recipes: Array[Dictionary] = []
var _recipes_by_id: Dictionary = {}

func load_recipes(path: String = DATA_PATH) -> bool:
	_recipes.clear()
	_recipes_by_id.clear()
	BlockCatalog.initialize()
	if not FileAccess.file_exists(path):
		push_error("No se encontró el archivo de recetas: %s" % path)
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("No se pudo abrir el archivo de recetas: %s" % path)
		return false
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	file.close()
	if parse_error != OK:
		push_error("JSON de recetas inválido en %s, línea %d: %s" % [path, parser.get_error_line(), parser.get_error_message()])
		return false
	if not parser.data is Array:
		push_error("El archivo de recetas debe contener una lista: %s" % path)
		return false
	var has_errors := not _append_recipe_list(parser.data, path)
	var package_directory := DirAccess.open("res://data/packages")
	if package_directory != null:
		var package_files := package_directory.get_files()
		package_files.sort()
		for file_name in package_files:
			if not str(file_name).to_lower().ends_with(".json"):
				continue
			var package_path := "res://data/packages".path_join(str(file_name))
			if not FileAccess.file_exists(package_path):
				continue
			var package_file := FileAccess.open(package_path, FileAccess.READ)
			if package_file == null:
				push_error("No se pudo abrir el paquete de recetas: %s" % package_path)
				has_errors = true
				continue
			var package_parser := JSON.new()
			var package_error := package_parser.parse(package_file.get_as_text())
			package_file.close()
			if package_error != OK:
				push_error("JSON inválido en %s, línea %d: %s" % [package_path, package_parser.get_error_line(), package_parser.get_error_message()])
				has_errors = true
				continue
			var package_data: Variant = package_parser.data
			if not package_data is Dictionary or package_data.get("format_version") != 1 or not package_data.get("recipes") is Array:
				push_error("%s debe incluir format_version 1 y una lista recipes." % package_path)
				has_errors = true
				continue
			if not _append_recipe_list(package_data["recipes"], package_path):
				has_errors = true
	return not has_errors

func _append_recipe_list(raw_recipes: Array, source: String) -> bool:
	var has_errors := false
	for index in range(raw_recipes.size()):
		var normalized := _normalize_recipe(raw_recipes[index])
		if normalized.has("error"):
			push_error("Receta %d rechazada en %s: %s" % [index + 1, source, normalized["error"]])
			has_errors = true
			continue
		var recipe: Dictionary = normalized["recipe"]
		var recipe_id := str(recipe["id"])
		if _recipes_by_id.has(recipe_id):
			push_error("ID de receta duplicado rechazado en %s: %s" % [source, recipe_id])
			has_errors = true
			continue
		_recipes.append(recipe)
		_recipes_by_id[recipe_id] = recipe
	return not has_errors

func get_recipes() -> Array[Dictionary]:
	return _recipes.duplicate(true)

func get_recipes_for_station(station_id: String) -> Array[Dictionary]:
	var station_recipes: Array[Dictionary] = []
	for recipe in _recipes:
		if str(recipe.get("station", "inventory")) == station_id:
			station_recipes.append(recipe.duplicate(true))
	return station_recipes

func get_recipe(recipe_id: String) -> Dictionary:
	var recipe: Variant = _recipes_by_id.get(recipe_id, {})
	return recipe.duplicate(true) if recipe is Dictionary else {}

func _normalize_recipe(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"error": "la definición debe ser un objeto"}
	var definition: Dictionary = value
	if not _has_exact_keys(definition, ["id", "ingredients", "output"]) and not _has_exact_keys(definition, ["id", "ingredients", "output", "station"]):
		return {"error": "se requieren id, ingredients y output; station es opcional"}
	var recipe_id: Variant = definition["id"]
	if not _is_identifier(recipe_id):
		return {"error": "id inválido; usa un identificador namespace:nombre"}
	var station := str(definition.get("station", "inventory"))
	if station not in VALID_STATIONS:
		return {"error": "station debe ser inventory, furnace o stonecutter"}
	var raw_ingredients: Variant = definition["ingredients"]
	if not raw_ingredients is Array or raw_ingredients.is_empty():
		return {"error": "ingredients debe ser una lista no vacía"}
	var ingredients: Array[Dictionary] = []
	var seen_items: Dictionary = {}
	for raw_ingredient in raw_ingredients:
		var ingredient := _normalize_item_amount(raw_ingredient)
		if ingredient.has("error"):
			return {"error": "ingrediente inválido: %s" % ingredient["error"]}
		var item_id := int(ingredient["item_id"])
		if seen_items.has(item_id):
			return {"error": "un ingrediente aparece más de una vez"}
		seen_items[item_id] = true
		ingredients.append(ingredient)
	var output := _normalize_item_amount(definition["output"])
	if output.has("error"):
		return {"error": "resultado inválido: %s" % output["error"]}
	return {
		"recipe": {
			"id": str(recipe_id),
			"station": station,
			"ingredients": ingredients,
			"output": output
		}
	}

func _normalize_item_amount(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"error": "se requiere un objeto item/count"}
	var definition: Dictionary = value
	if not _has_exact_keys(definition, ["item", "count"]):
		return {"error": "se requieren exactamente item y count"}
	var item_identifier: Variant = definition["item"]
	if not _is_identifier(item_identifier):
		return {"error": "identificador de item inválido"}
	var item_id := BlockCatalog.item_id_from_identifier(str(item_identifier))
	if item_id <= BlockCatalog.AIR:
		return {"error": "item desconocido: %s" % str(item_identifier)}
	var amount: Variant = definition["count"]
	if not (amount is int or amount is float):
		return {"error": "count debe ser un entero positivo"}
	var amount_value := float(amount)
	if amount_value != floorf(amount_value) or amount_value <= 0.0:
		return {"error": "count debe ser un entero positivo"}
	return {"item_id": item_id, "count": int(amount)}

func _has_exact_keys(value: Dictionary, expected: Array) -> bool:
	if value.size() != expected.size():
		return false
	for key in expected:
		if not value.has(key):
			return false
	return true

func _is_identifier(value: Variant) -> bool:
	return value is String and BlockCatalog.is_valid_identifier(str(value))
