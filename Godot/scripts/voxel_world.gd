extends Node3D

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const CHUNK_SIZE := 16
const WORLD_HEIGHT := 40
const SEA_LEVEL := 10
const VIEW_RADIUS := 2
const CHUNK_VOLUME := CHUNK_SIZE * WORLD_HEIGHT * CHUNK_SIZE
const CROP_STAGE_SECONDS := 45.0
const SAPLING_STAGE_SECONDS := 120.0
const FACE_DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0),
	Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)
]
const FACE_CORNERS: Array = [
	[Vector3i(1, 0, 0), Vector3i(1, 1, 0), Vector3i(1, 1, 1), Vector3i(1, 0, 1)],
	[Vector3i(0, 0, 1), Vector3i(0, 1, 1), Vector3i(0, 1, 0), Vector3i(0, 0, 0)],
	[Vector3i(0, 1, 0), Vector3i(0, 1, 1), Vector3i(1, 1, 1), Vector3i(1, 1, 0)],
	[Vector3i(0, 0, 1), Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 0, 1)],
	[Vector3i(1, 0, 1), Vector3i(1, 1, 1), Vector3i(0, 1, 1), Vector3i(0, 0, 1)],
	[Vector3i(0, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 0), Vector3i(1, 0, 0)]
]
const TRIANGLE_ORDER := [0, 1, 2, 0, 2, 3]
const UV_CORNERS := [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]

var seed_value: int = 1
var modifications: Dictionary = {}
var plants: Dictionary = {}
var world_time_seconds := 0.0
var _plant_nodes: Dictionary = {}
var _plant_refresh_timer := 0.0
var _chunk_data: Dictionary = {}
var _chunk_nodes: Dictionary = {}
var _generation_queue: Array[Dictionary] = []
var _queued_chunks: Dictionary = {}
var _rebuild_queue: Array[Vector2i] = []
var _queued_rebuilds: Dictionary = {}
var _center_chunk := Vector2i.ZERO
var _stream_timer := 0.0
var _height_noise := FastNoiseLite.new()
var _detail_noise := FastNoiseLite.new()
var _temperature_noise := FastNoiseLite.new()
var _moisture_noise := FastNoiseLite.new()
var _cave_noise := FastNoiseLite.new()
var _ore_noise := FastNoiseLite.new()
var _solid_material := StandardMaterial3D.new()
var _water_material := StandardMaterial3D.new()
var _work_progress := 0.0

func configure(world_seed: int, saved_modifications: Dictionary = {}, saved_plants: Dictionary = {}, saved_world_time: float = 0.0) -> void:
	seed_value = world_seed
	world_time_seconds = maxf(saved_world_time, 0.0)
	plants.clear()
	_plant_nodes.clear()
	for raw_key in saved_plants:
		var raw_plant: Variant = saved_plants[raw_key]
		if not raw_plant is Dictionary:
			continue
		var kind := str(raw_plant.get("kind", ""))
		if kind != "wheat" and kind != "apple_tree":
			continue
		var coordinates := _plant_coordinates(str(raw_key))
		if coordinates.y < 1 or coordinates.y >= WORLD_HEIGHT:
			continue
		var planted_at: Variant = raw_plant.get("planted_at", 0.0)
		var fruit_ready_at: Variant = raw_plant.get("fruit_ready_at", 0.0)
		plants[str(raw_key)] = {
			"kind": kind,
			"planted_at": maxf(float(planted_at), 0.0) if planted_at is int or planted_at is float else 0.0,
			"fruit_ready_at": maxf(float(fruit_ready_at), 0.0) if fruit_ready_at is int or fruit_ready_at is float else 0.0
		}
	modifications.clear()
	for chunk_key in saved_modifications:
		var saved_changes: Variant = saved_modifications[chunk_key]
		if not saved_changes is Dictionary:
			continue
		var clean_changes: Dictionary = {}
		for raw_index in saved_changes:
			var index_text := str(raw_index)
			var raw_block_id: Variant = saved_changes[raw_index]
			if not index_text.is_valid_int() or not (raw_block_id is int or raw_block_id is float):
				continue
			var index := int(index_text)
			var block_id := int(raw_block_id)
			if index >= 0 and index < CHUNK_VOLUME and block_id >= BlockCatalog.AIR and block_id <= BlockCatalog.STICK:
				clean_changes[str(index)] = block_id
		modifications[str(chunk_key)] = clean_changes
	_height_noise.seed = world_seed + 11
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_height_noise.frequency = 0.012
	_detail_noise.seed = world_seed + 23
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail_noise.frequency = 0.045
	_temperature_noise.seed = world_seed + 37
	_temperature_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_temperature_noise.frequency = 0.0035
	_moisture_noise.seed = world_seed + 53
	_moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_moisture_noise.frequency = 0.006
	_cave_noise.seed = world_seed + 71
	_cave_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_cave_noise.frequency = 0.072
	_ore_noise.seed = world_seed + 89
	_ore_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_ore_noise.frequency = 0.16
	_solid_material.vertex_color_use_as_albedo = true
	_solid_material.roughness = 1.0
	_solid_material.cull_mode = BaseMaterial3D.CULL_BACK
	_water_material.vertex_color_use_as_albedo = true
	_water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_material.roughness = 0.16
	_water_material.cull_mode = BaseMaterial3D.CULL_DISABLED

func _process(delta: float) -> void:
	_stream_timer -= delta
	if _stream_timer <= 0.0:
		_stream_timer = 0.35
		_queue_nearby_chunks()
		_unload_distant_chunks()
	_advance_generation(32)
	if not _rebuild_queue.is_empty():
		var key: Vector2i = _rebuild_queue.pop_front()
		_queued_rebuilds.erase(key)
		if _chunk_data.has(key):
			_build_chunk_mesh(key, _chunk_data[key])

func update_streaming(center: Vector3) -> void:
	_center_chunk = Vector2i(floori(center.x / float(CHUNK_SIZE)), floori(center.z / float(CHUNK_SIZE)))

func has_chunk_at(position: Vector3) -> bool:
	var key := Vector2i(floori(position.x / float(CHUNK_SIZE)), floori(position.z / float(CHUNK_SIZE)))
	return _chunk_data.has(key)

func surface_height_at(x: float, z: float) -> int:
	return _surface_height(floori(x), floori(z))

func loading_progress() -> float:
	if _chunk_data.has(_center_chunk):
		return 1.0
	if _generation_queue.is_empty():
		return 0.0
	var center_job: Dictionary = _generation_queue[0]
	return clampf(float(center_job.get("cursor", 0)) / float(CHUNK_SIZE * CHUNK_SIZE), 0.0, 1.0)

func biome_at(position: Vector3) -> String:
	return _biome_at(floori(position.x), floori(position.z), _surface_height(floori(position.x), floori(position.z)))

func get_block(x: int, y: int, z: int) -> int:
	if y < 0 or y >= WORLD_HEIGHT:
		return BlockCatalog.AIR
	var cx := floori(x / float(CHUNK_SIZE))
	var cz := floori(z / float(CHUNK_SIZE))
	var key := Vector2i(cx, cz)
	if not _chunk_data.has(key):
		return BlockCatalog.AIR
	var lx := x - cx * CHUNK_SIZE
	var lz := z - cz * CHUNK_SIZE
	return int(_chunk_data[key][_index(lx, y, lz)])

func set_block(x: int, y: int, z: int, block_id: int) -> void:
	if y < 1 or y >= WORLD_HEIGHT:
		return
	var cx := floori(x / float(CHUNK_SIZE))
	var cz := floori(z / float(CHUNK_SIZE))
	var key := Vector2i(cx, cz)
	var lx := x - cx * CHUNK_SIZE
	var lz := z - cz * CHUNK_SIZE
	var index := _index(lx, y, lz)
	var chunk_key := _chunk_key_name(key)
	if not modifications.has(chunk_key):
		modifications[chunk_key] = {}
	modifications[chunk_key][str(index)] = block_id
	if _chunk_data.has(key):
		var data: PackedByteArray = _chunk_data[key]
		data[index] = block_id
		_chunk_data[key] = data
		_schedule_rebuild(key)
		if lx == 0:
			_schedule_rebuild(Vector2i(cx - 1, cz))
		if lx == CHUNK_SIZE - 1:
			_schedule_rebuild(Vector2i(cx + 1, cz))
		if lz == 0:
			_schedule_rebuild(Vector2i(cx, cz - 1))
		if lz == CHUNK_SIZE - 1:
			_schedule_rebuild(Vector2i(cx, cz + 1))
	else:
		_queue_chunk(key)

func get_saved_modifications() -> Dictionary:
	return modifications.duplicate(true)

func get_saved_plants() -> Dictionary:
	return plants.duplicate(true)

func update_plant_growth(world_time: float, delta: float) -> void:
	world_time_seconds = maxf(world_time, 0.0)
	_plant_refresh_timer -= delta
	if _plant_refresh_timer > 0.0:
		return
	_plant_refresh_timer = 0.75
	for plant_key in _plant_nodes.keys():
		if not plants.has(plant_key):
			continue
		var plant: Dictionary = plants[plant_key]
		var stage := _plant_stage(plant, world_time_seconds)
		var node: Node3D = _plant_nodes[plant_key]
		if is_instance_valid(node) and int(node.get_meta("growth_stage", 0)) != stage:
			_create_plant_visual(str(plant_key), plant, stage)

func plant_at(x: int, y: int, z: int, kind: String, world_time: float) -> bool:
	if kind != "wheat" and kind != "apple_tree":
		return false
	if y < 1 or y >= WORLD_HEIGHT or get_block(x, y, z) != BlockCatalog.AIR:
		return false
	var soil := get_block(x, y - 1, z)
	if soil != BlockCatalog.GRASS and soil != BlockCatalog.DIRT:
		return false
	var plant_key := _plant_key(x, y, z)
	if plants.has(plant_key):
		return false
	var planted_at := maxf(world_time, 0.0)
	var plant := {
		"kind": kind,
		"planted_at": planted_at,
		"fruit_ready_at": planted_at + SAPLING_STAGE_SECONDS * 2.0 + 60.0
	}
	plants[plant_key] = plant
	world_time_seconds = planted_at
	if _chunk_data.has(Vector2i(floori(x / float(CHUNK_SIZE)), floori(z / float(CHUNK_SIZE)))):
		_create_plant_visual(plant_key, plant, _plant_stage(plant, planted_at))
	return true

func get_plant_harvest(plant_key: String, world_time: float) -> Dictionary:
	if not plants.has(plant_key):
		return {}
	var plant: Dictionary = plants[plant_key]
	var stage := _plant_stage(plant, world_time)
	if plant["kind"] == "wheat" and stage >= 4:
		return {"item_id": BlockCatalog.WHEAT, "count": 2}
	if plant["kind"] == "apple_tree" and stage >= 4:
		return {"item_id": BlockCatalog.APPLE, "count": 1}
	return {}

func harvest_plant(plant_key: String, world_time: float) -> Dictionary:
	var result := get_plant_harvest(plant_key, world_time)
	if result.is_empty():
		return {}
	var plant: Dictionary = plants[plant_key]
	if plant["kind"] == "wheat":
		plants.erase(plant_key)
		_remove_plant_visual(plant_key)
	else:
		plant["fruit_ready_at"] = maxf(world_time, 0.0) + 90.0
		plants[plant_key] = plant
		_create_plant_visual(plant_key, plant, _plant_stage(plant, world_time))
	return result

func _queue_nearby_chunks() -> void:
	for i in range(_generation_queue.size() - 1, -1, -1):
		var job: Dictionary = _generation_queue[i]
		var key: Vector2i = job["key"]
		if _chunk_distance(key, _center_chunk) > VIEW_RADIUS + 1:
			_queued_chunks.erase(key)
			_generation_queue.remove_at(i)
	var candidates: Array[Vector2i] = []
	for z in range(_center_chunk.y - VIEW_RADIUS, _center_chunk.y + VIEW_RADIUS + 1):
		for x in range(_center_chunk.x - VIEW_RADIUS, _center_chunk.x + VIEW_RADIUS + 1):
			var key := Vector2i(x, z)
			if not _chunk_data.has(key) and not _queued_chunks.has(key):
				candidates.append(key)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _chunk_distance(a, _center_chunk) < _chunk_distance(b, _center_chunk)
	)
	for key in candidates:
		_queue_chunk(key)

func _queue_chunk(key: Vector2i) -> void:
	if _chunk_data.has(key) or _queued_chunks.has(key):
		return
	var job := {"key": key, "cursor": 0, "data": PackedByteArray()}
	job["data"].resize(CHUNK_VOLUME)
	_queued_chunks[key] = true
	_generation_queue.append(job)

func _advance_generation(column_budget: int) -> void:
	var remaining := column_budget
	while remaining > 0 and not _generation_queue.is_empty():
		var job: Dictionary = _generation_queue[0]
		var key: Vector2i = job["key"]
		var cursor: int = int(job["cursor"])
		if cursor >= CHUNK_SIZE * CHUNK_SIZE:
			_finish_chunk(job)
			_generation_queue.pop_front()
			_queued_chunks.erase(key)
			continue
		var local_x := cursor % CHUNK_SIZE
		var local_z := int(cursor / CHUNK_SIZE)
		_generate_column(job["data"], key.x * CHUNK_SIZE + local_x, key.y * CHUNK_SIZE + local_z, local_x, local_z)
		job["cursor"] = cursor + 1
		remaining -= 1

func _finish_chunk(job: Dictionary) -> void:
	var key: Vector2i = job["key"]
	var data: PackedByteArray = job["data"]
	_place_trees(data, key)
	var saved_key := _chunk_key_name(key)
	if modifications.has(saved_key):
		var changed: Dictionary = modifications[saved_key]
		for index_text in changed.keys():
			var index := int(index_text)
			if index >= 0 and index < data.size():
				data[index] = int(changed[index_text])
	_chunk_data[key] = data
	_build_chunk_mesh(key, data)
	_spawn_chunk_plants(key)
	for neighbor in [Vector2i(key.x - 1, key.y), Vector2i(key.x + 1, key.y), Vector2i(key.x, key.y - 1), Vector2i(key.x, key.y + 1)]:
		_schedule_rebuild(neighbor)

func _generate_column(data: PackedByteArray, world_x: int, world_z: int, local_x: int, local_z: int) -> void:
	var surface := _surface_height(world_x, world_z)
	var biome := _biome_at(world_x, world_z, surface)
	for y in range(WORLD_HEIGHT):
		var block_id := BlockCatalog.AIR
		if y == 0:
			block_id = BlockCatalog.BEDROCK
		elif y <= surface:
			if y == surface:
				block_id = _surface_block(biome)
			elif y >= surface - 3 and (biome == "desert" or surface <= SEA_LEVEL + 2):
				block_id = BlockCatalog.SAND
			elif y >= surface - 3:
				block_id = BlockCatalog.DIRT
			else:
				block_id = BlockCatalog.STONE
			if block_id == BlockCatalog.STONE and y > 2 and y < surface - 3:
				if _cave_noise.get_noise_3d(float(world_x), float(y), float(world_z)) > 0.55:
					block_id = BlockCatalog.AIR
				else:
					block_id = _ore_for(world_x, y, world_z, surface)
		elif y > surface and y <= SEA_LEVEL:
			block_id = BlockCatalog.WATER
		data[_index(local_x, y, local_z)] = block_id

func _place_trees(data: PackedByteArray, key: Vector2i) -> void:
	var min_cell_x := floori((key.x * CHUNK_SIZE - 4) / 8.0)
	var max_cell_x := floori(((key.x + 1) * CHUNK_SIZE + 4) / 8.0)
	var min_cell_z := floori((key.y * CHUNK_SIZE - 4) / 8.0)
	var max_cell_z := floori(((key.y + 1) * CHUNK_SIZE + 4) / 8.0)
	for cell_z in range(min_cell_z, max_cell_z + 1):
		for cell_x in range(min_cell_x, max_cell_x + 1):
			var tree_chance := _hash01(cell_x, 5, cell_z, seed_value + 117)
			if tree_chance < 0.68:
				continue
			var x := cell_x * 8 + int(_hash01(cell_x, 1, cell_z, seed_value + 121) * 8.0)
			var z := cell_z * 8 + int(_hash01(cell_x, 2, cell_z, seed_value + 127) * 8.0)
			var surface := _surface_height(x, z)
			var biome := _biome_at(x, z, surface)
			if biome != "forest" and (biome != "meadow" or tree_chance < 0.90):
				continue
			if surface <= SEA_LEVEL + 1 or surface > WORLD_HEIGHT - 8:
				continue
			var trunk_height := 4 + int(_hash01(cell_x, 3, cell_z, seed_value + 131) * 3.0)
			for dy in range(1, trunk_height + 1):
				_write_data(data, key, x, surface + dy, z, BlockCatalog.WOOD)
			for dy in range(trunk_height - 1, trunk_height + 3):
				var radius := 2 if dy < trunk_height + 1 else 1
				for dz in range(-radius, radius + 1):
					for dx in range(-radius, radius + 1):
						if abs(dx) + abs(dz) > radius + 1:
							continue
						if dx == 0 and dz == 0 and dy <= trunk_height:
							continue
						_write_data(data, key, x + dx, surface + dy, z + dz, BlockCatalog.LEAVES)

func _write_data(data: PackedByteArray, key: Vector2i, x: int, y: int, z: int, block_id: int) -> void:
	if y < 1 or y >= WORLD_HEIGHT:
		return
	var lx := x - key.x * CHUNK_SIZE
	var lz := z - key.y * CHUNK_SIZE
	if lx < 0 or lx >= CHUNK_SIZE or lz < 0 or lz >= CHUNK_SIZE:
		return
	var index := _index(lx, y, lz)
	if data[index] == BlockCatalog.AIR:
		data[index] = block_id

func _surface_height(x: int, z: int) -> int:
	var broad := _height_noise.get_noise_2d(float(x), float(z))
	var detail := _detail_noise.get_noise_2d(float(x), float(z))
	var ridges := 1.0 - absf(_height_noise.get_noise_2d(float(x + 12000), float(z - 17000)))
	return clampi(17 + int(broad * 8.0 + detail * 3.0 + ridges * 3.5), 6, WORLD_HEIGHT - 8)

func _biome_at(x: int, z: int, height: int) -> String:
	if height >= 29:
		return "mountain"
	var temperature := _temperature_noise.get_noise_2d(float(x), float(z))
	var moisture := _moisture_noise.get_noise_2d(float(x), float(z))
	if temperature < -0.30:
		return "snow"
	if temperature > 0.30 and moisture < -0.10:
		return "desert"
	if moisture > 0.17:
		return "forest"
	return "meadow"

func _surface_block(biome: String) -> int:
	match biome:
		"snow":
			return BlockCatalog.SNOW
		"desert":
			return BlockCatalog.SAND
		"mountain":
			return BlockCatalog.STONE
		_:
			return BlockCatalog.GRASS

func _ore_for(x: int, y: int, z: int, surface: int) -> int:
	var vein := _ore_noise.get_noise_3d(float(x), float(y), float(z))
	var chance := _hash01(x, y, z, seed_value + 149)
	if y < 12 and vein > 0.57 and chance > 0.38:
		return BlockCatalog.CRYSTAL_ORE
	if y < surface - 7 and vein > 0.43 and chance > 0.46:
		if y < 22 and chance < 0.68:
			return BlockCatalog.COAL_ORE
		if y < 20:
			return BlockCatalog.IRON_ORE
	return BlockCatalog.STONE

func _hash01(x: int, y: int, z: int, salt: int) -> float:
	var value := sin(float(x) * 127.1 + float(y) * 311.7 + float(z) * 74.7 + float(salt) * 0.013) * 43758.5453
	return value - floor(value)

func _build_chunk_mesh(key: Vector2i, data: PackedByteArray) -> void:
	if _chunk_nodes.has(key) and is_instance_valid(_chunk_nodes[key]):
		_chunk_nodes[key].queue_free()
	var opaque_vertices := PackedVector3Array()
	var opaque_normals := PackedVector3Array()
	var opaque_colors := PackedColorArray()
	var opaque_uvs := PackedVector2Array()
	var water_vertices := PackedVector3Array()
	var water_normals := PackedVector3Array()
	var water_colors := PackedColorArray()
	var water_uvs := PackedVector2Array()
	for y in range(WORLD_HEIGHT):
		for z in range(CHUNK_SIZE):
			for x in range(CHUNK_SIZE):
				var block_id := int(data[_index(x, y, z)])
				if block_id == BlockCatalog.AIR:
					continue
				var is_water := block_id == BlockCatalog.WATER
				for face in range(FACE_DIRS.size()):
					var direction: Vector3i = FACE_DIRS[face]
					var neighbor_id := _neighbor_block(data, key, x + direction.x, y + direction.y, z + direction.z)
					var visible := neighbor_id == BlockCatalog.AIR
					if is_water:
						visible = neighbor_id == BlockCatalog.AIR
					elif neighbor_id == BlockCatalog.WATER:
						visible = true
					if not visible:
						continue
					var base := Vector3(x, y, z)
					var color := BlockCatalog.base_color(block_id, face)
					if is_water:
						_add_face(water_vertices, water_normals, water_colors, water_uvs, base, face, color)
					else:
						_add_face(opaque_vertices, opaque_normals, opaque_colors, opaque_uvs, base, face, color)
	var chunk_root := Node3D.new()
	chunk_root.name = "Chunk_%d_%d" % [key.x, key.y]
	chunk_root.position = Vector3(key.x * CHUNK_SIZE, 0.0, key.y * CHUNK_SIZE)
	add_child(chunk_root)
	var opaque_mesh := _make_mesh(opaque_vertices, opaque_normals, opaque_colors, opaque_uvs, _solid_material)
	if opaque_mesh != null:
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = opaque_mesh
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_root.add_child(mesh_instance)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 1
		chunk_root.add_child(body)
		var collision := CollisionShape3D.new()
		collision.shape = opaque_mesh.create_trimesh_shape()
		body.add_child(collision)
	if not water_vertices.is_empty():
		var water_mesh := _make_mesh(water_vertices, water_normals, water_colors, water_uvs, _water_material)
		if water_mesh != null:
			var water_instance := MeshInstance3D.new()
			water_instance.mesh = water_mesh
			water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk_root.add_child(water_instance)
	_chunk_nodes[key] = chunk_root

func _make_mesh(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, material: Material) -> ArrayMesh:
	if vertices.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh

func _add_face(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, base: Vector3, face: int, color: Color) -> void:
	var corners: Array = FACE_CORNERS[face]
	var normal := Vector3(FACE_DIRS[face])
	for corner_index in TRIANGLE_ORDER:
		var corner: Vector3i = corners[corner_index]
		vertices.append(base + Vector3(corner))
		normals.append(normal)
		colors.append(color)
		uvs.append(UV_CORNERS[corner_index])

func _neighbor_block(data: PackedByteArray, key: Vector2i, x: int, y: int, z: int) -> int:
	if y < 0 or y >= WORLD_HEIGHT:
		return BlockCatalog.AIR
	if x >= 0 and x < CHUNK_SIZE and z >= 0 and z < CHUNK_SIZE:
		return int(data[_index(x, y, z)])
	var world_x := key.x * CHUNK_SIZE + x
	var world_z := key.y * CHUNK_SIZE + z
	return get_block(world_x, y, world_z)

func _schedule_rebuild(key: Vector2i) -> void:
	if not _chunk_data.has(key) or _queued_rebuilds.has(key):
		return
	_queued_rebuilds[key] = true
	_rebuild_queue.append(key)

func _unload_distant_chunks() -> void:
	for key in _chunk_data.keys():
		if _chunk_distance(key, _center_chunk) > VIEW_RADIUS + 1:
			_remove_chunk_plants(key)
			_chunk_data.erase(key)
			if _chunk_nodes.has(key):
				if is_instance_valid(_chunk_nodes[key]):
					_chunk_nodes[key].queue_free()
				_chunk_nodes.erase(key)

func _spawn_chunk_plants(chunk_key: Vector2i) -> void:
	for plant_key in plants.keys():
		var coordinates := _plant_coordinates(str(plant_key))
		var plant_chunk := Vector2i(floori(coordinates.x / float(CHUNK_SIZE)), floori(coordinates.z / float(CHUNK_SIZE)))
		if plant_chunk == chunk_key:
			_create_plant_visual(str(plant_key), plants[plant_key], _plant_stage(plants[plant_key], world_time_seconds))

func _remove_chunk_plants(chunk_key: Vector2i) -> void:
	for plant_key in _plant_nodes.keys():
		var coordinates := _plant_coordinates(str(plant_key))
		var plant_chunk := Vector2i(floori(coordinates.x / float(CHUNK_SIZE)), floori(coordinates.z / float(CHUNK_SIZE)))
		if plant_chunk == chunk_key:
			_remove_plant_visual(str(plant_key))

func _create_plant_visual(plant_key: String, plant: Dictionary, stage: int) -> void:
	_remove_plant_visual(plant_key)
	var coordinates := _plant_coordinates(plant_key)
	var root := Node3D.new()
	root.name = "Plant_%s" % plant_key.replace(",", "_")
	root.position = Vector3(coordinates.x + 0.5, coordinates.y, coordinates.z + 0.5)
	root.set_meta("growth_stage", stage)
	var area := Area3D.new()
	area.name = "HarvestTarget"
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("plant_key", plant_key)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.9, 1.25, 0.9)
	collision.shape = shape
	collision.position.y = 0.62
	area.add_child(collision)
	root.add_child(area)
	if plant["kind"] == "wheat":
		var height := 0.24 + float(stage) * 0.15
		var leaf_color: Color = [Color(0.33, 0.62, 0.24), Color(0.48, 0.69, 0.22), Color(0.71, 0.68, 0.27), Color(0.86, 0.72, 0.35)][stage - 1]
		_add_plant_box(root, Vector3(0.045, height, 0.045), Vector3(0.0, height * 0.5, 0.0), Color(0.28, 0.45, 0.18))
		_add_plant_box(root, Vector3(0.055, height, 0.035), Vector3(0.0, height * 0.5, 0.0), leaf_color, deg_to_rad(38.0))
		_add_plant_box(root, Vector3(0.035, height * 0.78, 0.055), Vector3(0.0, height * 0.5, 0.0), leaf_color, deg_to_rad(-38.0))
		if stage >= 3:
			_add_plant_box(root, Vector3(0.16, 0.12, 0.16), Vector3(0.0, height + 0.035, 0.0), Color(0.89, 0.76, 0.35))
	else:
		var mature := stage >= 3
		var trunk_height := 0.28 if stage == 1 else (0.72 if stage == 2 else 1.35)
		var canopy_size := 0.32 if stage == 1 else (0.82 if stage == 2 else 1.5)
		_add_plant_box(root, Vector3(0.18 if mature else 0.10, trunk_height, 0.18 if mature else 0.10), Vector3(0.0, trunk_height * 0.5, 0.0), Color(0.43, 0.27, 0.14))
		_add_plant_box(root, Vector3(canopy_size, canopy_size * 0.68, canopy_size), Vector3(0.0, trunk_height + canopy_size * 0.22, 0.0), Color(0.20, 0.48, 0.23))
		if stage >= 4:
			for fruit_position in [Vector3(-0.38, trunk_height + 0.18, -0.25), Vector3(0.31, trunk_height + 0.24, 0.27), Vector3(0.05, trunk_height + 0.38, -0.34)]:
				var fruit := MeshInstance3D.new()
				var fruit_mesh := SphereMesh.new()
				fruit_mesh.radius = 0.13
				fruit_mesh.height = 0.26
				fruit.mesh = fruit_mesh
				fruit.position = fruit_position
				var fruit_material := StandardMaterial3D.new()
				fruit_material.albedo_color = Color(0.84, 0.19, 0.12)
				fruit_material.roughness = 0.85
				fruit.material_override = fruit_material
				root.add_child(fruit)
	add_child(root)
	_plant_nodes[plant_key] = root

func _add_plant_box(parent: Node3D, size: Vector3, local_position: Vector3, color: Color, yaw: float = 0.0) -> void:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.position = local_position
	visual.rotation.y = yaw
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	visual.material_override = material
	parent.add_child(visual)

func _remove_plant_visual(plant_key: String) -> void:
	if not _plant_nodes.has(plant_key):
		return
	var node: Node3D = _plant_nodes[plant_key]
	_plant_nodes.erase(plant_key)
	if is_instance_valid(node):
		node.queue_free()

func _plant_stage(plant: Dictionary, world_time: float) -> int:
	var elapsed := maxf(world_time - float(plant.get("planted_at", 0.0)), 0.0)
	if plant["kind"] == "wheat":
		return clampi(int(floori(elapsed / CROP_STAGE_SECONDS)) + 1, 1, 4)
	if elapsed < SAPLING_STAGE_SECONDS:
		return 1
	if elapsed < SAPLING_STAGE_SECONDS * 2.0:
		return 2
	return 4 if world_time >= float(plant.get("fruit_ready_at", INF)) else 3

func _plant_key(x: int, y: int, z: int) -> String:
	return "%d,%d,%d" % [x, y, z]

func _plant_coordinates(plant_key: String) -> Vector3i:
	var parts := plant_key.split(",")
	if parts.size() != 3:
		return Vector3i(-1, -1, -1)
	return Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))

func _chunk_distance(a: Vector2i, b: Vector2i) -> float:
	return Vector2(float(a.x - b.x), float(a.y - b.y)).length()

func _chunk_key_name(key: Vector2i) -> String:
	return "%d,%d" % [key.x, key.y]

func _index(x: int, y: int, z: int) -> int:
	return (y * CHUNK_SIZE + z) * CHUNK_SIZE + x
