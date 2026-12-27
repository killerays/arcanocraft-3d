class_name BlockCatalog
extends RefCounted

const AIR := 0
const GRASS := 1
const DIRT := 2
const STONE := 3
const SAND := 4
const WOOD := 5
const LEAVES := 6
const COAL_ORE := 7
const IRON_ORE := 8
const CRYSTAL_ORE := 9
const SNOW := 10
const PLANKS := 11
const WATER := 12
const BEDROCK := 13
const STICK := 14
const WHEAT_SEEDS := 15
const APPLE_SAPLING := 16
const WHEAT := 17
const APPLE := 18
const CHEST := 19
const MARINE_CHEST := 20
const BACKPACK := 21
const FURNACE := 22
const STONECUTTER := 23
const IRON_INGOT := 24
const CRYSTAL_SHARD := 25
const STONE_BRICKS := 26
const CHISELED_STONE := 27
const STALKER_FANG := 28
const GUARDIAN_CORE := 29
const IRON_SWORD := 30
const ARCANE_SHARD := 31
const MAX_ITEM_ID := 255
const BASE_MAX_ITEM_ID := ARCANE_SHARD
const BLOCKS_PATH := "res://data/blocks.json"
const PACKAGES_PATH := "res://data/packages"
const FORMAT_VERSION := 1

static var _initialized := false
static var _definitions_by_id: Dictionary = {}
static var _definitions_by_runtime_id: Dictionary = {}

static func display_name(block_id: int) -> String:
	initialize()
	if _definitions_by_runtime_id.has(block_id):
		return str(_definitions_by_runtime_id[block_id].get("name", "Bloque"))
	var names := {
		GRASS: "Hierba",
		DIRT: "Tierra",
		STONE: "Piedra",
		SAND: "Arena",
		WOOD: "Tronco",
		LEAVES: "Hojas",
		COAL_ORE: "Mena de carbón",
		IRON_ORE: "Mena de hierro",
		CRYSTAL_ORE: "Mena de cristal",
		SNOW: "Nieve",
		PLANKS: "Tablones",
		WATER: "Agua",
		BEDROCK: "Roca madre",
		STICK: "Palo",
		WHEAT_SEEDS: "Semillas de trigo",
		APPLE_SAPLING: "Retoño de manzano",
		WHEAT: "Trigo",
		APPLE: "Manzana",
		CHEST: "Cofre",
		MARINE_CHEST: "Cofre marino",
		BACKPACK: "Mochila",
		FURNACE: "Horno",
		STONECUTTER: "Cortapiedras",
		IRON_INGOT: "Lingote de hierro",
		CRYSTAL_SHARD: "Fragmento de cristal",
		STONE_BRICKS: "Ladrillos de piedra",
		CHISELED_STONE: "Piedra tallada",
		STALKER_FANG: "Colmillo de acechador",
		GUARDIAN_CORE: "Núcleo del guardián",
		IRON_SWORD: "Espada de hierro",
		ARCANE_SHARD: "Fragmento arcano"
	}
	return str(names.get(block_id, "Bloque"))

static func short_name(block_id: int) -> String:
	initialize()
	if _definitions_by_runtime_id.has(block_id):
		var definition: Dictionary = _definitions_by_runtime_id[block_id]
		return str(definition.get("short_name", definition.get("name", "—")))
	var names := {
		GRASS: "Hierba",
		DIRT: "Tierra",
		STONE: "Piedra",
		SAND: "Arena",
		WOOD: "Madera",
		LEAVES: "Hojas",
		COAL_ORE: "Carbón",
		IRON_ORE: "Hierro",
		CRYSTAL_ORE: "Cristal",
		SNOW: "Nieve",
		PLANKS: "Tablón",
		STICK: "Palo",
		WHEAT_SEEDS: "Semillas",
		APPLE_SAPLING: "Retoño",
		WHEAT: "Trigo",
		APPLE: "Manzana",
		CHEST: "Cofre",
		MARINE_CHEST: "Cofre marino",
		BACKPACK: "Mochila",
		FURNACE: "Horno",
		STONECUTTER: "Cortapiedras",
		IRON_INGOT: "Lingote",
		CRYSTAL_SHARD: "Fragmento",
		STONE_BRICKS: "Ladrillos",
		CHISELED_STONE: "Tallada",
		STALKER_FANG: "Colmillo",
		GUARDIAN_CORE: "Núcleo",
		IRON_SWORD: "Espada",
		ARCANE_SHARD: "Arcano"
	}
	return str(names.get(block_id, "—"))

static func item_id_from_identifier(identifier: String) -> int:
	initialize()
	if _definitions_by_id.has(identifier):
		return int(_definitions_by_id[identifier].get("runtime_id", -1))
	var identifiers := {
		"arcanocraft:air": AIR,
		"arcanocraft:grass": GRASS,
		"arcanocraft:dirt": DIRT,
		"arcanocraft:stone": STONE,
		"arcanocraft:sand": SAND,
		"arcanocraft:wood": WOOD,
		"arcanocraft:leaves": LEAVES,
		"arcanocraft:coal_ore": COAL_ORE,
		"arcanocraft:iron_ore": IRON_ORE,
		"arcanocraft:crystal_ore": CRYSTAL_ORE,
		"arcanocraft:snow": SNOW,
		"arcanocraft:planks": PLANKS,
		"arcanocraft:stick": STICK,
		"arcanocraft:wheat_seeds": WHEAT_SEEDS,
		"arcanocraft:apple_sapling": APPLE_SAPLING,
		"arcanocraft:wheat": WHEAT,
		"arcanocraft:apple": APPLE,
		"arcanocraft:water": WATER,
		"arcanocraft:bedrock": BEDROCK,
		"arcanocraft:chest": CHEST,
		"arcanocraft:marine_chest": MARINE_CHEST,
		"arcanocraft:backpack": BACKPACK,
		"arcanocraft:furnace": FURNACE,
		"arcanocraft:stonecutter": STONECUTTER,
		"arcanocraft:iron_ingot": IRON_INGOT,
		"arcanocraft:crystal_shard": CRYSTAL_SHARD,
		"arcanocraft:stone_bricks": STONE_BRICKS,
		"arcanocraft:chiseled_stone": CHISELED_STONE,
		"arcanocraft:stalker_fang": STALKER_FANG,
		"arcanocraft:guardian_core": GUARDIAN_CORE,
		"arcanocraft:iron_sword": IRON_SWORD,
		"arcanocraft:arcane_shard": ARCANE_SHARD
	}
	return int(identifiers.get(identifier, -1))

static func initialize() -> void:
	if _initialized:
		return
	_initialized = true
	_definitions_by_id.clear()
	_definitions_by_runtime_id.clear()
	var base_data: Variant = _read_json_file(BLOCKS_PATH)
	if not base_data is Dictionary:
		_report_data_error("%s debe contener un objeto JSON." % BLOCKS_PATH)
	else:
		if base_data.get("format_version") != FORMAT_VERSION or not base_data.get("blocks") is Array:
			_report_data_error("%s debe incluir format_version %d y una lista blocks." % [BLOCKS_PATH, FORMAT_VERSION])
		else:
			_register_block_batch(base_data["blocks"], BLOCKS_PATH)
	var package_directory := DirAccess.open(PACKAGES_PATH)
	if package_directory == null:
		_validate_drop_references()
		return
	var package_files := package_directory.get_files()
	package_files.sort()
	for file_name in package_files:
		if not str(file_name).to_lower().ends_with(".json"):
			continue
		var package_path := PACKAGES_PATH.path_join(str(file_name))
		var package_data: Variant = _read_json_file(package_path)
		if not package_data is Dictionary or package_data.get("format_version") != FORMAT_VERSION or not package_data.get("blocks") is Array or not package_data.get("recipes") is Array:
			_report_data_error("%s debe ser un paquete JSON con format_version %d, blocks y recipes." % [package_path, FORMAT_VERSION])
			continue
		_register_block_batch(package_data["blocks"], package_path)
	_validate_drop_references()

static func namespaced_id(block_id: int) -> String:
	initialize()
	if _definitions_by_runtime_id.has(block_id):
		return str(_definitions_by_runtime_id[block_id].get("id", ""))
	match block_id:
		AIR: return "arcanocraft:air"
		GRASS: return "arcanocraft:grass"
		DIRT: return "arcanocraft:dirt"
		STONE: return "arcanocraft:stone"
		SAND: return "arcanocraft:sand"
		WOOD: return "arcanocraft:wood"
		LEAVES: return "arcanocraft:leaves"
		COAL_ORE: return "arcanocraft:coal_ore"
		IRON_ORE: return "arcanocraft:iron_ore"
		CRYSTAL_ORE: return "arcanocraft:crystal_ore"
		SNOW: return "arcanocraft:snow"
		PLANKS: return "arcanocraft:planks"
		WATER: return "arcanocraft:water"
		BEDROCK: return "arcanocraft:bedrock"
		STICK: return "arcanocraft:stick"
		WHEAT_SEEDS: return "arcanocraft:wheat_seeds"
		APPLE_SAPLING: return "arcanocraft:apple_sapling"
		WHEAT: return "arcanocraft:wheat"
		APPLE: return "arcanocraft:apple"
		CHEST: return "arcanocraft:chest"
		MARINE_CHEST: return "arcanocraft:marine_chest"
		BACKPACK: return "arcanocraft:backpack"
		FURNACE: return "arcanocraft:furnace"
		STONECUTTER: return "arcanocraft:stonecutter"
		IRON_INGOT: return "arcanocraft:iron_ingot"
		CRYSTAL_SHARD: return "arcanocraft:crystal_shard"
		STONE_BRICKS: return "arcanocraft:stone_bricks"
		CHISELED_STONE: return "arcanocraft:chiseled_stone"
		STALKER_FANG: return "arcanocraft:stalker_fang"
		GUARDIAN_CORE: return "arcanocraft:guardian_core"
		IRON_SWORD: return "arcanocraft:iron_sword"
		ARCANE_SHARD: return "arcanocraft:arcane_shard"
	return ""

static func runtime_id(identifier: String) -> int:
	return item_id_from_identifier(identifier)

static func is_valid_identifier(identifier: String) -> bool:
	return _is_namespaced_id(identifier)

static func has_runtime_id(block_id: int) -> bool:
	initialize()
	return _definitions_by_runtime_id.has(block_id) or (block_id >= AIR and block_id <= BASE_MAX_ITEM_ID)

static func property(block_id: int, property_name: String, fallback: Variant = null) -> Variant:
	initialize()
	if not _definitions_by_runtime_id.has(block_id):
		return fallback
	var properties: Dictionary = _definitions_by_runtime_id[block_id].get("properties", {})
	return properties.get(property_name, fallback)

static func material(block_id: int) -> String:
	initialize()
	if not _definitions_by_runtime_id.has(block_id):
		return "unknown"
	return str(_definitions_by_runtime_id[block_id].get("material", "unknown"))

static func hardness(block_id: int) -> float:
	initialize()
	if not _definitions_by_runtime_id.has(block_id):
		return 0.0
	return float(_definitions_by_runtime_id[block_id].get("hardness", 0.0))

static func is_transparent(block_id: int) -> bool:
	return bool(property(block_id, "transparent", block_id == WATER))

static func is_rotatable(block_id: int) -> bool:
	return bool(property(block_id, "rotatable", block_id in [WOOD, CHEST, MARINE_CHEST, FURNACE, STONECUTTER]))

static func drop_id(block_id: int) -> int:
	var configured_drop: Variant = property(block_id, "drop", null)
	if configured_drop is String:
		return item_id_from_identifier(str(configured_drop)) if not str(configured_drop).is_empty() else AIR
	if block_id == GRASS:
		return DIRT
	if block_id == WATER or block_id == BEDROCK or block_id == AIR:
		return AIR
	return block_id

static func is_placeable(block_id: int) -> bool:
	return bool(property(block_id, "placeable", block_id in [GRASS, DIRT, STONE, SAND, WOOD, LEAVES, COAL_ORE, IRON_ORE, CRYSTAL_ORE, SNOW, PLANKS, CHEST, MARINE_CHEST, FURNACE, STONECUTTER, STONE_BRICKS, CHISELED_STONE]))

static func base_color(block_id: int, face: int) -> Color:
	initialize()
	if _definitions_by_runtime_id.has(block_id):
		var properties: Dictionary = _definitions_by_runtime_id[block_id].get("properties", {})
		var value: Variant = properties.get("color", [0.8, 0.8, 0.8])
		if block_id == WOOD and (face == 2 or face == 3):
			value = properties.get("end_color", value)
		elif block_id == GRASS and face == 2:
			value = properties.get("top_color", value)
		var configured_color := _color_from_value(value, Color(0.8, 0.8, 0.8))
		if is_transparent(block_id) and configured_color.a >= 1.0:
			configured_color.a = 0.68
		return _shade_color(configured_color, face)
	var color := Color(0.8, 0.8, 0.8)
	match block_id:
		GRASS:
			color = Color(0.34, 0.59, 0.28) if face == 2 else Color(0.43, 0.34, 0.23)
		DIRT:
			color = Color(0.47, 0.34, 0.23)
		STONE:
			color = Color(0.48, 0.52, 0.52)
		SAND:
			color = Color(0.78, 0.68, 0.45)
		WOOD:
			color = Color(0.47, 0.29, 0.15) if face != 2 and face != 3 else Color(0.69, 0.48, 0.27)
		LEAVES:
			color = Color(0.20, 0.45, 0.25)
		COAL_ORE:
			color = Color(0.27, 0.30, 0.30) if face != 2 else Color(0.20, 0.23, 0.23)
		IRON_ORE:
			color = Color(0.62, 0.43, 0.31)
		CRYSTAL_ORE:
			color = Color(0.28, 0.72, 0.78)
		SNOW:
			color = Color(0.83, 0.91, 0.92)
		PLANKS:
			color = Color(0.62, 0.40, 0.22)
		WATER:
			color = Color(0.28, 0.58, 0.76, 0.68)
		BEDROCK:
			color = Color(0.19, 0.21, 0.22)
		STICK:
			color = Color(0.69, 0.48, 0.27)
		CHEST:
			color = Color(0.58, 0.34, 0.16)
		MARINE_CHEST:
			color = Color(0.20, 0.48, 0.58)
		FURNACE:
			color = Color(0.34, 0.37, 0.38)
		STONECUTTER:
			color = Color(0.61, 0.64, 0.60)
		IRON_INGOT:
			color = Color(0.74, 0.72, 0.62)
		CRYSTAL_SHARD:
			color = Color(0.32, 0.82, 0.88)
		STONE_BRICKS:
			color = Color(0.57, 0.60, 0.59)
		CHISELED_STONE:
			color = Color(0.67, 0.67, 0.62)
	if face == 3:
		return color.darkened(0.30)
	if face == 0 or face == 1 or face == 4 or face == 5:
		return color.darkened(0.12)
	return color



static func _register_block_batch(raw_blocks: Array, source: String) -> bool:
	if source == BLOCKS_PATH and raw_blocks.size() != BASE_MAX_ITEM_ID + 1:
		_report_data_error("%s debe definir exactamente los IDs base 0–%d." % [source, BASE_MAX_ITEM_ID])
		return false
	var seen_ids: Dictionary = {}
	var seen_runtime_ids: Dictionary = {}
	for namespaced_id in _definitions_by_id:
		seen_ids[str(namespaced_id)] = true
	for runtime_id in _definitions_by_runtime_id:
		seen_runtime_ids[int(runtime_id)] = true
	var normalized_blocks: Array = []
	for index in range(raw_blocks.size()):
		var raw_block: Variant = raw_blocks[index]
		if not raw_block is Dictionary:
			_report_data_error("%s: bloque %d debe ser un objeto." % [source, index])
			return false
		var namespaced_id: Variant = raw_block.get("id")
		if not namespaced_id is String or not _is_namespaced_id(str(namespaced_id)):
			_report_data_error("%s: bloque %d requiere un ID válido con namespace." % [source, index])
			return false
		var runtime_id: Variant = raw_block.get("runtime_id")
		if not (runtime_id is int or runtime_id is float):
			_report_data_error("%s: '%s' requiere runtime_id entero entre 0 y %d." % [source, namespaced_id, MAX_ITEM_ID])
			return false
		var runtime_id_value := float(runtime_id)
		if runtime_id_value != floorf(runtime_id_value) or runtime_id_value < 0.0 or runtime_id_value > MAX_ITEM_ID:
			_report_data_error("%s: '%s' requiere runtime_id entero entre 0 y %d." % [source, namespaced_id, MAX_ITEM_ID])
			return false
		if source == BLOCKS_PATH:
			var expected_runtime_id := item_id_from_identifier(str(namespaced_id))
			if expected_runtime_id < 0 or int(runtime_id) != expected_runtime_id:
				_report_data_error("%s: '%s' debe conservar su runtime_id base %d." % [source, namespaced_id, expected_runtime_id])
				return false
		elif int(runtime_id) <= BASE_MAX_ITEM_ID:
			_report_data_error("%s: '%s' debe usar un runtime_id reservado para paquetes, entre %d y %d." % [source, namespaced_id, BASE_MAX_ITEM_ID + 1, MAX_ITEM_ID])
			return false
		if seen_ids.has(str(namespaced_id)):
			_report_data_error("%s: ID de bloque duplicado '%s'." % [source, namespaced_id])
			return false
		if seen_runtime_ids.has(int(runtime_id)):
			_report_data_error("%s: runtime_id duplicado %d; debe mantenerse único y estable." % [source, int(runtime_id)])
			return false
		var block_name: Variant = raw_block.get("name")
		var block_material: Variant = raw_block.get("material")
		var block_hardness: Variant = raw_block.get("hardness")
		var raw_properties: Variant = raw_block.get("properties")
		if not block_name is String or str(block_name).strip_edges().is_empty():
			_report_data_error("%s: '%s' requiere un nombre no vacío." % [source, namespaced_id])
			return false
		if not block_material is String or str(block_material).strip_edges().is_empty():
			_report_data_error("%s: '%s' requiere un material no vacío." % [source, namespaced_id])
			return false
		if not (block_hardness is int or block_hardness is float) or float(block_hardness) < 0.0:
			_report_data_error("%s: '%s' requiere dureza numérica no negativa." % [source, namespaced_id])
			return false
		if not raw_properties is Dictionary:
			_report_data_error("%s: '%s' requiere un objeto properties." % [source, namespaced_id])
			return false
		for color_key in ["color", "top_color", "end_color"]:
			if raw_properties.has(color_key) and not _is_valid_color(raw_properties[color_key]):
				_report_data_error("%s: color '%s' inválido en '%s'; use 3 o 4 canales entre 0 y 1." % [source, color_key, namespaced_id])
				return false
		if raw_properties.has("drop"):
			var drop_id: Variant = raw_properties["drop"]
			if not drop_id is String or (not str(drop_id).is_empty() and not _is_namespaced_id(str(drop_id))):
				_report_data_error("%s: drop inválido en '%s'; use un ID con namespace o una cadena vacía." % [source, namespaced_id])
				return false
		for boolean_key in ["placeable", "rotatable", "transparent", "solid"]:
			if raw_properties.has(boolean_key) and not raw_properties[boolean_key] is bool:
				_report_data_error("%s: '%s' debe ser booleano en '%s'." % [source, boolean_key, namespaced_id])
				return false
		var short_name: Variant = raw_block.get("short_name", block_name)
		if not short_name is String or str(short_name).strip_edges().is_empty():
			_report_data_error("%s: short_name inválido en '%s'." % [source, namespaced_id])
			return false
		seen_ids[str(namespaced_id)] = true
		seen_runtime_ids[int(runtime_id)] = true
		normalized_blocks.append({
			"id": str(namespaced_id),
			"runtime_id": int(runtime_id),
			"name": str(block_name),
			"short_name": str(short_name),
			"material": str(block_material),
			"hardness": float(block_hardness),
			"properties": raw_properties.duplicate(true),
			"source": source
		})
	for definition in normalized_blocks:
		_definitions_by_id[str(definition["id"])] = definition
		_definitions_by_runtime_id[int(definition["runtime_id"])] = definition
	return true

static func _validate_drop_references() -> void:
	var invalid_drops: Dictionary = {}
	var changed := true
	while changed:
		changed = false
		for namespaced_id in _definitions_by_id:
			if invalid_drops.has(namespaced_id):
				continue
			var definition: Dictionary = _definitions_by_id[namespaced_id]
			var drop_id := str(definition["properties"].get("drop", ""))
			if not drop_id.is_empty() and (not _definitions_by_id.has(drop_id) or invalid_drops.has(drop_id)):
				invalid_drops[namespaced_id] = drop_id
				changed = true
	for namespaced_id in invalid_drops:
		var definition: Dictionary = _definitions_by_id[namespaced_id]
		_report_data_error("%s: '%s' referencia un drop desconocido '%s'." % [definition["source"], namespaced_id, invalid_drops[namespaced_id]])
		_definitions_by_id.erase(namespaced_id)
		_definitions_by_runtime_id.erase(int(definition["runtime_id"]))

static func _read_json_file(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		_report_data_error("No se encontró el archivo de datos %s." % path)
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_report_data_error("No se pudo leer el archivo de datos %s." % path)
		return null
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	file.close()
	if parse_error != OK:
		_report_data_error("%s:%d: %s" % [path, parser.get_error_line(), parser.get_error_message()])
		return null
	return parser.data

static func _report_data_error(message: String) -> void:
	push_error("BlockCatalog: " + message)

static func _is_namespaced_id(value: String) -> bool:
	if value.contains("..") or value.contains("//") or value.ends_with("/"):
		return false
	var pattern := RegEx.new()
	if pattern.compile("^[a-z0-9][a-z0-9_.-]*:[a-z0-9][a-z0-9_./-]*$") != OK:
		return false
	return pattern.search(value) != null

static func _is_valid_color(value: Variant) -> bool:
	if not value is Array or (value.size() != 3 and value.size() != 4):
		return false
	for channel in value:
		if not (channel is int or channel is float) or float(channel) < 0.0 or float(channel) > 1.0:
			return false
	return true

static func _color_from_value(value: Variant, fallback: Color) -> Color:
	if not _is_valid_color(value):
		return fallback
	var alpha := float(value[3]) if value.size() == 4 else 1.0
	return Color(float(value[0]), float(value[1]), float(value[2]), alpha)

static func _shade_color(color: Color, face: int) -> Color:
	if face == 3:
		return color.darkened(0.30)
	if face == 0 or face == 1 or face == 4 or face == 5:
		return color.darkened(0.12)
	return color
