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

static func display_name(block_id: int) -> String:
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
		APPLE: "Manzana"
	}
	return str(names.get(block_id, "Bloque"))

static func short_name(block_id: int) -> String:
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
		APPLE: "Manzana"
	}
	return str(names.get(block_id, "—"))

static func drop_id(block_id: int) -> int:
	if block_id == GRASS:
		return DIRT
	if block_id == WATER or block_id == BEDROCK or block_id == AIR:
		return AIR
	return block_id

static func is_placeable(block_id: int) -> bool:
	return block_id > AIR and block_id <= STICK and block_id != WATER and block_id != BEDROCK and block_id != STICK

static func base_color(block_id: int, face: int) -> Color:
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
	if face == 3:
		return color.darkened(0.30)
	if face == 0 or face == 1 or face == 4 or face == 5:
		return color.darkened(0.12)
	return color
