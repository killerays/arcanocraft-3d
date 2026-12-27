extends Node3D

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const BlockStateScript = preload("res://scripts/block_state.gd")
const CHUNK_SIZE := 16
const WORLD_HEIGHT := 40
const SEA_LEVEL := 10
const VIEW_RADIUS := 2
const MIN_VIEW_RADIUS := 1
const MAX_VIEW_RADIUS := 4
const DEFAULT_WORK_BUDGET_MS := 2.0
const MIN_WORK_BUDGET_MS := 0.5
const MAX_WORK_BUDGET_MS := 4.0
const MAX_GENERATION_COLUMNS_PER_FRAME := 32
const MIN_MESH_CELLS_PER_FRAME := 16
const MAX_MESH_CELLS_PER_FRAME := 512
const CHUNK_VOLUME := CHUNK_SIZE * WORLD_HEIGHT * CHUNK_SIZE
const CROP_STAGE_SECONDS := 45.0
const SAPLING_STAGE_SECONDS := 120.0
const SANCTUARY_CENTER := Vector2i(36, 36)
const SANCTUARY_RADIUS := 4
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
var _chunk_revisions: Dictionary = {}
var _next_chunk_revision := 0
var _active_mesh_job: Dictionary = {}
var _center_chunk := Vector2i.ZERO
var view_radius_chunks := VIEW_RADIUS
var _generation_budget_target_ms := DEFAULT_WORK_BUDGET_MS
var _mesh_budget_target_ms := DEFAULT_WORK_BUDGET_MS
var _generation_average_column_ms := 0.12
var _mesh_average_cell_ms := 0.01
var _generation_columns_last_frame := 0
var _mesh_cells_last_frame := 0
var _generation_ms_last_frame := 0.0
var _mesh_ms_last_frame := 0.0
var _frame_ms_last := 0.0
var _last_chunk_generation_cpu_ms := 0.0
var _average_chunk_generation_cpu_ms := 0.0
var _max_chunk_generation_cpu_ms := 0.0
var _last_chunk_generation_wall_ms := 0.0
var _average_chunk_generation_wall_ms := 0.0
var _total_chunks_generated := 0
var _total_meshes_completed := 0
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
			if not index_text.is_valid_int():
				continue
			var index := int(index_text)
			if index < 0 or index >= CHUNK_VOLUME:
				continue
			var state: Variant = _decode_saved_block_state(saved_changes[raw_index])
			if state != null:
				clean_changes[str(index)] = state.to_dictionary()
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
	_frame_ms_last = delta * 1000.0
	_generation_columns_last_frame = 0
	_mesh_cells_last_frame = 0
	_stream_timer -= delta
	if _stream_timer <= 0.0:
		_stream_timer = 0.35
		_queue_nearby_chunks()
		_unload_distant_chunks()
	_advance_generation(_generation_column_budget())
	_advance_mesh_build(_mesh_cell_budget())

func update_streaming(center: Vector3) -> void:
	_center_chunk = Vector2i(floori(center.x / float(CHUNK_SIZE)), floori(center.z / float(CHUNK_SIZE)))

func set_view_distance_chunks(distance: int) -> void:
	view_radius_chunks = clampi(distance, MIN_VIEW_RADIUS, MAX_VIEW_RADIUS)
	_stream_timer = 0.0

func set_generation_budget_ms(budget_ms: float) -> void:
	_generation_budget_target_ms = clampf(budget_ms, MIN_WORK_BUDGET_MS, MAX_WORK_BUDGET_MS)

func set_mesh_budget_ms(budget_ms: float) -> void:
	_mesh_budget_target_ms = clampf(budget_ms, MIN_WORK_BUDGET_MS, MAX_WORK_BUDGET_MS)

func performance_stats() -> Dictionary:
	var active_mesh_cursor := int(_active_mesh_job.get("cursor", 0)) if not _active_mesh_job.is_empty() else 0
	return {
		"frame_ms": _frame_ms_last,
		"loaded_chunks": _chunk_data.size(),
		"mesh_ready_chunks": _chunk_nodes.size(),
		"view_distance_chunks": view_radius_chunks,
		"generation_queue": _generation_queue.size(),
		"generation_budget_ms": _generation_budget_target_ms,
		"generation_columns_budget": _generation_column_budget(),
		"generation_columns_last_frame": _generation_columns_last_frame,
		"generation_ms_last_frame": _generation_ms_last_frame,
		"average_generation_column_ms": _generation_average_column_ms,
		"last_chunk_generation_cpu_ms": _last_chunk_generation_cpu_ms,
		"average_chunk_generation_cpu_ms": _average_chunk_generation_cpu_ms,
		"max_chunk_generation_cpu_ms": _max_chunk_generation_cpu_ms,
		"last_chunk_generation_wall_ms": _last_chunk_generation_wall_ms,
		"average_chunk_generation_wall_ms": _average_chunk_generation_wall_ms,
		"total_chunks_generated": _total_chunks_generated,
		"mesh_queue": _rebuild_queue.size(),
		"mesh_active": not _active_mesh_job.is_empty(),
		"mesh_active_cursor": active_mesh_cursor,
		"mesh_budget_ms": _mesh_budget_target_ms,
		"mesh_cells_budget": _mesh_cell_budget(),
		"mesh_cells_last_frame": _mesh_cells_last_frame,
		"mesh_ms_last_frame": _mesh_ms_last_frame,
		"average_mesh_cell_ms": _mesh_average_cell_ms,
		"total_meshes_completed": _total_meshes_completed
	}

func streaming_is_idle() -> bool:
	return _generation_queue.is_empty() and _rebuild_queue.is_empty() and _active_mesh_job.is_empty()

func _generation_column_budget() -> int:
	return clampi(floori(_generation_budget_target_ms / maxf(_generation_average_column_ms, 0.01)), 1, MAX_GENERATION_COLUMNS_PER_FRAME)

func _mesh_cell_budget() -> int:
	return clampi(floori(_mesh_budget_target_ms / maxf(_mesh_average_cell_ms, 0.001)), MIN_MESH_CELLS_PER_FRAME, MAX_MESH_CELLS_PER_FRAME)

func has_chunk_at(position: Vector3) -> bool:
	var key := Vector2i(floori(position.x / float(CHUNK_SIZE)), floori(position.z / float(CHUNK_SIZE)))
	return _chunk_data.has(key) and _chunk_nodes.has(key)

func surface_height_at(x: float, z: float) -> int:
	return _surface_height(floori(x), floori(z))

func guardian_sanctuary_position() -> Vector3:
	return Vector3(SANCTUARY_CENTER.x + 0.5, _sanctuary_floor_y() + 1.0, SANCTUARY_CENTER.y + SANCTUARY_RADIUS - 1.5)

func _sanctuary_floor_y() -> int:
	return clampi(_surface_height(SANCTUARY_CENTER.x, SANCTUARY_CENTER.y), 4, WORLD_HEIGHT - 6)

func loading_progress() -> float:
	if _chunk_nodes.has(_center_chunk):
		return 1.0
	if _chunk_data.has(_center_chunk):
		if not _active_mesh_job.is_empty() and _active_mesh_job.get("key") == _center_chunk:
			return 0.85 + 0.15 * float(_active_mesh_job.get("cursor", 0)) / float(CHUNK_VOLUME)
		return 0.85
	if _generation_queue.is_empty():
		return 0.0
	var center_job: Dictionary = _generation_queue[0]
	return 0.85 * clampf(float(center_job.get("cursor", 0)) / float(CHUNK_SIZE * CHUNK_SIZE), 0.0, 1.0)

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

func get_block_state(x: int, y: int, z: int):
	var runtime_id := get_block(x, y, z)
	var state := BlockStateScript.new(BlockCatalog.namespaced_id(runtime_id), 0, {})
	if y < 0 or y >= WORLD_HEIGHT:
		return state
	var cx := floori(x / float(CHUNK_SIZE))
	var cz := floori(z / float(CHUNK_SIZE))
	var local_x := x - cx * CHUNK_SIZE
	var local_z := z - cz * CHUNK_SIZE
	var chunk_key := _chunk_key_name(Vector2i(cx, cz))
	var index_text := str(_index(local_x, y, local_z))
	if modifications.has(chunk_key) and modifications[chunk_key].has(index_text):
		var saved_state: Variant = _decode_saved_block_state(modifications[chunk_key][index_text])
		if saved_state != null:
			return saved_state
	return state

func set_block(x: int, y: int, z: int, block_id: int) -> void:
	var namespaced_id := BlockCatalog.namespaced_id(block_id)
	if namespaced_id.is_empty():
		return
	set_block_state(x, y, z, BlockStateScript.new(namespaced_id, 0, {}))

func set_block_state(x: int, y: int, z: int, state: Variant) -> void:
	if y < 1 or y >= WORLD_HEIGHT or state == null:
		return
	var namespaced_id := str(state.id)
	var block_id := BlockCatalog.runtime_id(namespaced_id)
	if block_id < 0:
		return
	var rotation := posmod(int(state.rotation), 4)
	var dynamic_data: Dictionary = state.data.duplicate(true) if state.data is Dictionary else {}
	var clean_state = BlockStateScript.new(namespaced_id, rotation, dynamic_data)
	var cx := floori(x / float(CHUNK_SIZE))
	var cz := floori(z / float(CHUNK_SIZE))
	var key := Vector2i(cx, cz)
	var lx := x - cx * CHUNK_SIZE
	var lz := z - cz * CHUNK_SIZE
	var index := _index(lx, y, lz)
	var chunk_key := _chunk_key_name(key)
	if not modifications.has(chunk_key):
		modifications[chunk_key] = {}
	modifications[chunk_key][str(index)] = clean_state.to_dictionary()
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

func _chunk_stream_radius() -> float:
	return maxf(float(view_radius_chunks + 1), sqrt(2.0) * float(view_radius_chunks))

func _queue_nearby_chunks() -> void:
	for i in range(_generation_queue.size() - 1, -1, -1):
		var job: Dictionary = _generation_queue[i]
		var key: Vector2i = job["key"]
		if _chunk_distance(key, _center_chunk) > _chunk_stream_radius():
			_queued_chunks.erase(key)
			_generation_queue.remove_at(i)
	var candidates: Array[Vector2i] = []
	for z in range(_center_chunk.y - view_radius_chunks, _center_chunk.y + view_radius_chunks + 1):
		for x in range(_center_chunk.x - view_radius_chunks, _center_chunk.x + view_radius_chunks + 1):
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
	var job := {
		"key": key,
		"cursor": 0,
		"data": PackedByteArray(),
		"queued_usec": Time.get_ticks_usec(),
		"work_usec": 0
	}
	job["data"].resize(CHUNK_VOLUME)
	_queued_chunks[key] = true
	_generation_queue.append(job)

func _advance_generation(column_budget: int) -> void:
	var start_usec := Time.get_ticks_usec()
	var remaining := column_budget
	while remaining > 0 and not _generation_queue.is_empty():
		var job: Dictionary = _generation_queue[0]
		var key: Vector2i = job["key"]
		var cursor: int = int(job["cursor"])
		if cursor >= CHUNK_SIZE * CHUNK_SIZE:
			var finalize_start_usec := Time.get_ticks_usec()
			_finish_chunk(job)
			job["work_usec"] = int(job.get("work_usec", 0)) + maxi(Time.get_ticks_usec() - finalize_start_usec, 0)
			_record_chunk_generation(job)
			_generation_queue.pop_front()
			_queued_chunks.erase(key)
			continue
		var local_x := cursor % CHUNK_SIZE
		var local_z := int(cursor / CHUNK_SIZE)
		var column_start_usec := Time.get_ticks_usec()
		_generate_column(job["data"], key.x * CHUNK_SIZE + local_x, key.y * CHUNK_SIZE + local_z, local_x, local_z)
		var column_usec := maxi(Time.get_ticks_usec() - column_start_usec, 1)
		job["work_usec"] = int(job.get("work_usec", 0)) + column_usec
		_generation_average_column_ms = lerpf(_generation_average_column_ms, float(column_usec) / 1000.0, 0.12)
		job["cursor"] = cursor + 1
		_generation_columns_last_frame += 1
		remaining -= 1
	_generation_ms_last_frame = float(Time.get_ticks_usec() - start_usec) / 1000.0

func _record_chunk_generation(job: Dictionary) -> void:
	_last_chunk_generation_cpu_ms = float(job.get("work_usec", 0)) / 1000.0
	_last_chunk_generation_wall_ms = float(Time.get_ticks_usec() - int(job.get("queued_usec", Time.get_ticks_usec()))) / 1000.0
	_total_chunks_generated += 1
	if _total_chunks_generated == 1:
		_average_chunk_generation_cpu_ms = _last_chunk_generation_cpu_ms
		_average_chunk_generation_wall_ms = _last_chunk_generation_wall_ms
	else:
		var sample_count := float(_total_chunks_generated)
		_average_chunk_generation_cpu_ms += (_last_chunk_generation_cpu_ms - _average_chunk_generation_cpu_ms) / sample_count
		_average_chunk_generation_wall_ms += (_last_chunk_generation_wall_ms - _average_chunk_generation_wall_ms) / sample_count
	_max_chunk_generation_cpu_ms = maxf(_max_chunk_generation_cpu_ms, _last_chunk_generation_cpu_ms)

func _finish_chunk(job: Dictionary) -> void:
	var key: Vector2i = job["key"]
	var data: PackedByteArray = job["data"]
	_place_trees(data, key)
	_stamp_guardian_sanctuary(data, key)
	var saved_key := _chunk_key_name(key)
	if modifications.has(saved_key):
		var changed: Dictionary = modifications[saved_key]
		for index_text in changed.keys():
			var index := int(index_text)
			if index >= 0 and index < data.size():
				var state: Variant = _decode_saved_block_state(changed[index_text])
				if state != null:
					var saved_runtime_id := BlockCatalog.runtime_id(str(state.id))
					if saved_runtime_id >= 0:
						data[index] = saved_runtime_id
	_chunk_data[key] = data
	_schedule_rebuild(key)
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

func _stamp_guardian_sanctuary(data: PackedByteArray, key: Vector2i) -> void:
	if key != Vector2i(2, 2):
		return
	var floor_y := _sanctuary_floor_y()
	for z in range(SANCTUARY_CENTER.y - SANCTUARY_RADIUS, SANCTUARY_CENTER.y + SANCTUARY_RADIUS + 1):
		for x in range(SANCTUARY_CENTER.x - SANCTUARY_RADIUS, SANCTUARY_CENTER.x + SANCTUARY_RADIUS + 1):
			var surface_y := _surface_height(x, z)
			for y in range(mini(surface_y, floor_y), WORLD_HEIGHT):
				data[_index(x - key.x * CHUNK_SIZE, y, z - key.y * CHUNK_SIZE)] = BlockCatalog.AIR
			for y in range(surface_y + 1, floor_y):
				data[_index(x - key.x * CHUNK_SIZE, y, z - key.y * CHUNK_SIZE)] = BlockCatalog.STONE
			data[_index(x - key.x * CHUNK_SIZE, floor_y, z - key.y * CHUNK_SIZE)] = BlockCatalog.STONE
	for post in [Vector2i(-3, -3), Vector2i(3, -3), Vector2i(-3, 3), Vector2i(3, 3)]:
		for height in range(1, 4):
			var x: int = SANCTUARY_CENTER.x + post.x
			var z: int = SANCTUARY_CENTER.y + post.y
			data[_index(x - key.x * CHUNK_SIZE, floor_y + height, z - key.y * CHUNK_SIZE)] = BlockCatalog.STONE
	data[_index(SANCTUARY_CENTER.x - key.x * CHUNK_SIZE, floor_y + 1, SANCTUARY_CENTER.y - key.y * CHUNK_SIZE)] = BlockCatalog.CRYSTAL_ORE

func _new_mesh_job(key: Vector2i, data: PackedByteArray) -> Dictionary:
	return {
		"key": key,
		"data": data,
		"cursor": 0,
		"revision": int(_chunk_revisions.get(key, 0)),
		"opaque_vertices": PackedVector3Array(),
		"opaque_normals": PackedVector3Array(),
		"opaque_colors": PackedColorArray(),
		"opaque_uvs": PackedVector2Array(),
		"water_vertices": PackedVector3Array(),
		"water_normals": PackedVector3Array(),
		"water_colors": PackedColorArray(),
		"water_uvs": PackedVector2Array()
	}

func _advance_mesh_build(cell_budget: int) -> void:
	var start_usec := Time.get_ticks_usec()
	while _mesh_cells_last_frame < cell_budget:
		if _active_mesh_job.is_empty():
			if _rebuild_queue.is_empty():
				break
			var next_key: Vector2i = _rebuild_queue.pop_front()
			if not _queued_rebuilds.has(next_key) or not _chunk_data.has(next_key):
				_queued_rebuilds.erase(next_key)
				continue
			_active_mesh_job = _new_mesh_job(next_key, _chunk_data[next_key])
		var key: Vector2i = _active_mesh_job["key"]
		if not _chunk_data.has(key):
			_queued_rebuilds.erase(key)
			_active_mesh_job.clear()
			continue
		if int(_active_mesh_job.get("revision", -1)) != int(_chunk_revisions.get(key, 0)):
			_active_mesh_job = _new_mesh_job(key, _chunk_data[key])
		var job: Dictionary = _active_mesh_job
		var data: PackedByteArray = job["data"]
		var opaque_vertices: PackedVector3Array = job["opaque_vertices"]
		var opaque_normals: PackedVector3Array = job["opaque_normals"]
		var opaque_colors: PackedColorArray = job["opaque_colors"]
		var opaque_uvs: PackedVector2Array = job["opaque_uvs"]
		var water_vertices: PackedVector3Array = job["water_vertices"]
		var water_normals: PackedVector3Array = job["water_normals"]
		var water_colors: PackedColorArray = job["water_colors"]
		var water_uvs: PackedVector2Array = job["water_uvs"]
		while int(job["cursor"]) < CHUNK_VOLUME and _mesh_cells_last_frame < cell_budget:
			var cursor := int(job["cursor"])
			var x := cursor % CHUNK_SIZE
			var z := int(cursor / CHUNK_SIZE) % CHUNK_SIZE
			var y := int(cursor / (CHUNK_SIZE * CHUNK_SIZE))
			var block_id := int(data[cursor])
			if block_id != BlockCatalog.AIR:
				var is_transparent := BlockCatalog.is_transparent(block_id)
				for face in range(FACE_DIRS.size()):
					var direction: Vector3i = FACE_DIRS[face]
					var neighbor_id := _neighbor_block(data, key, x + direction.x, y + direction.y, z + direction.z)
					var neighbor_transparent := BlockCatalog.is_transparent(neighbor_id)
					var visible := neighbor_id == BlockCatalog.AIR
					if is_transparent:
						visible = neighbor_id == BlockCatalog.AIR or (neighbor_transparent and neighbor_id != block_id)
					elif neighbor_transparent:
						visible = true
					if not visible:
						continue
					var base := Vector3(x, y, z)
					var color := BlockCatalog.base_color(block_id, face)
					if is_transparent:
						_add_face(water_vertices, water_normals, water_colors, water_uvs, base, face, color)
					else:
						_add_face(opaque_vertices, opaque_normals, opaque_colors, opaque_uvs, base, face, color)
			job["cursor"] = cursor + 1
			_mesh_cells_last_frame += 1
		job["opaque_vertices"] = opaque_vertices
		job["opaque_normals"] = opaque_normals
		job["opaque_colors"] = opaque_colors
		job["opaque_uvs"] = opaque_uvs
		job["water_vertices"] = water_vertices
		job["water_normals"] = water_normals
		job["water_colors"] = water_colors
		job["water_uvs"] = water_uvs
		_active_mesh_job = job
		if int(job["cursor"]) >= CHUNK_VOLUME:
			if int(job["revision"]) != int(_chunk_revisions.get(key, 0)):
				_active_mesh_job = _new_mesh_job(key, _chunk_data[key])
			else:
				_finish_chunk_mesh(job)
				_queued_rebuilds.erase(key)
				_active_mesh_job.clear()
	_mesh_ms_last_frame = float(Time.get_ticks_usec() - start_usec) / 1000.0
	if _mesh_cells_last_frame > 0:
		var measured_cell_ms := maxf(_mesh_ms_last_frame / float(_mesh_cells_last_frame), 0.001)
		_mesh_average_cell_ms = lerpf(_mesh_average_cell_ms, measured_cell_ms, 0.12)

func _finish_chunk_mesh(job: Dictionary) -> void:
	var key: Vector2i = job["key"]
	var opaque_vertices: PackedVector3Array = job["opaque_vertices"]
	var opaque_normals: PackedVector3Array = job["opaque_normals"]
	var opaque_colors: PackedColorArray = job["opaque_colors"]
	var opaque_uvs: PackedVector2Array = job["opaque_uvs"]
	var water_vertices: PackedVector3Array = job["water_vertices"]
	var water_normals: PackedVector3Array = job["water_normals"]
	var water_colors: PackedColorArray = job["water_colors"]
	var water_uvs: PackedVector2Array = job["water_uvs"]
	if _chunk_nodes.has(key) and is_instance_valid(_chunk_nodes[key]):
		_chunk_nodes[key].queue_free()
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
	_total_meshes_completed += 1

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
	if not _chunk_data.has(key):
		return
	_next_chunk_revision += 1
	_chunk_revisions[key] = _next_chunk_revision
	if _queued_rebuilds.has(key):
		return
	_queued_rebuilds[key] = true
	_rebuild_queue.append(key)

func _unload_distant_chunks() -> void:
	for key in _chunk_data.keys():
		if _chunk_distance(key, _center_chunk) > _chunk_stream_radius():
			_remove_chunk_plants(key)
			_chunk_data.erase(key)
			_chunk_revisions.erase(key)
			_queued_rebuilds.erase(key)
			_rebuild_queue.erase(key)
			if not _active_mesh_job.is_empty() and _active_mesh_job.get("key") == key:
				_active_mesh_job.clear()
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

func _decode_saved_block_state(raw_state: Variant):
	if raw_state is int or raw_state is float:
		var legacy_runtime_id := int(raw_state)
		if float(legacy_runtime_id) != float(raw_state):
			return null
		var legacy_namespaced_id := BlockCatalog.namespaced_id(legacy_runtime_id)
		if legacy_namespaced_id.is_empty():
			return null
		return BlockStateScript.new(legacy_namespaced_id, 0, {})
	if not raw_state is Dictionary:
		return null
	var raw_id: Variant = raw_state.get("id", "")
	var namespaced_id := str(raw_id) if raw_id is String else ""
	if namespaced_id.is_empty() and (raw_id is int or raw_id is float):
		namespaced_id = BlockCatalog.namespaced_id(int(raw_id))
	if namespaced_id.is_empty() or not BlockCatalog.is_valid_identifier(namespaced_id):
		return null
	var raw_rotation: Variant = raw_state.get("rotation", 0)
	var rotation := int(raw_rotation) if raw_rotation is int or raw_rotation is float else 0
	var raw_data: Variant = raw_state.get("data", {})
	var dynamic_data: Dictionary = raw_data.duplicate(true) if raw_data is Dictionary else {}
	return BlockStateScript.new(namespaced_id, rotation, dynamic_data)

func _index(x: int, y: int, z: int) -> int:
	return (y * CHUNK_SIZE + z) * CHUNK_SIZE + x
