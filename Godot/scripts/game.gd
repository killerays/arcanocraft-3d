extends Node3D

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const VoxelWorldScript = preload("res://scripts/voxel_world.gd")
const VoxelPlayerScript = preload("res://scripts/voxel_player.gd")
const HUDScript = preload("res://scripts/hud.gd")
const SAVE_PATH := "user://arcanocraft_survival.json"
const DAY_LENGTH_SECONDS := 240.0
const AUTO_SAVE_SECONDS := 24.0

var world
var player
var hud
var _world_environment: WorldEnvironment
var _sun: DirectionalLight3D
var _weather_particles: GPUParticles3D
var _weather_process: ParticleProcessMaterial
var _rain_mesh: BoxMesh
var _snow_mesh: SphereMesh
var _inventory: Array = []
var _selected_slot := 0
var _day_time := 12.0
var _world_seconds := 0.0
var _weather := "Despejado"
var _weather_timer := 42.0
var _weather_rng := RandomNumberGenerator.new()
var _save_timer := AUTO_SAVE_SECONDS
var _ui_timer := 0.0
var _world_loading := false
var _world_ready := false
var _new_world_spawn := true
var _paused := false
var _touch_look_index := -1

func _ready() -> void:
	_setup_environment()
	player = VoxelPlayerScript.new()
	player.name = "Player"
	add_child(player)
	player.set_physics_process(false)
	hud = HUDScript.new()
	add_child(hud)
	hud.new_world_requested.connect(_on_new_world_requested)
	hud.continue_requested.connect(_on_continue_requested)
	hud.resume_requested.connect(_resume_game)
	hud.save_requested.connect(_save_game)
	hud.return_to_title_requested.connect(_return_to_title)
	hud.inventory_requested.connect(_toggle_inventory)
	hud.pause_requested.connect(_pause_game)
	hud.block_action_requested.connect(_on_block_action)
	hud.movement_changed.connect(player.set_move_vector)
	hud.hotbar_selected.connect(_select_hotbar)
	hud.inventory_slot_pressed.connect(_select_inventory_slot)
	hud.craft_requested.connect(_craft_recipe)
	_reset_inventory()
	hud.update_hotbar(_inventory, _selected_slot)
	hud.show_start_menu(FileAccess.file_exists(SAVE_PATH))
	set_process(true)

func _process(delta: float) -> void:
	if world == null:
		return
	world.update_streaming(player.global_position)
	if _world_loading:
		hud.set_loading_progress(world.loading_progress())
		if world.has_chunk_at(player.global_position):
			_finish_world_loading()
		return
	if not _world_ready or _paused:
		return
	_day_time = fposmod(_day_time + delta * 24.0 / DAY_LENGTH_SECONDS, 24.0)
	_world_seconds += delta
	world.update_plant_growth(_world_seconds, delta)
	_weather_timer -= delta
	if _weather_timer <= 0.0:
		_roll_weather()
	_update_lighting()
	if _weather_particles.emitting:
		_weather_particles.global_position = player.global_position + Vector3(0, 5, 0)
	_save_timer -= delta
	if _save_timer <= 0.0:
		_save_timer = AUTO_SAVE_SECONDS
		_save_game()
	_ui_timer -= delta
	if _ui_timer <= 0.0:
		_ui_timer = 0.35
		hud.update_status(_biome_label(world.biome_at(player.global_position)), _weather, _day_time, player.global_position)
		hud.update_hotbar(_inventory, _selected_slot)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if hud.is_inventory_open():
				hud.close_inventory()
			elif _paused:
				_resume_game()
			elif _world_ready:
				_pause_game()
			get_viewport().set_input_as_handled()
			return
		if not _world_ready or _paused:
			return
		if event.keycode == KEY_I or event.keycode == KEY_TAB:
			_toggle_inventory()
			get_viewport().set_input_as_handled()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
			_select_hotbar(event.keycode - KEY_1)
		elif event.keycode == KEY_SPACE:
			player.request_jump()
	elif event is InputEventMouseButton and event.pressed and _world_ready and not _paused and not hud.is_inventory_open():
		if not _is_mobile() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mine_block()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_place_block()
	elif event is InputEventMouseMotion and _world_ready and not _paused and not _is_mobile() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.add_look_delta(event.relative)
	elif event is InputEventScreenDrag and _world_ready and not _paused and not hud.is_inventory_open():
		if event.position.y > 82.0:
			player.add_look_delta(event.relative)

func _setup_environment() -> void:
	_world_environment = WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.31, 0.50, 0.60)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.66, 0.72, 0.70)
	environment.ambient_light_energy = 0.75
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_world_environment.environment = environment
	add_child(_world_environment)
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.shadow_enabled = false
	_sun.light_energy = 1.15
	_sun.rotation_degrees = Vector3(-38, -32, 0)
	add_child(_sun)
	_rain_mesh = BoxMesh.new()
	_rain_mesh.size = Vector3(0.025, 0.34, 0.025)
	var rain_material := StandardMaterial3D.new()
	rain_material.albedo_color = Color(0.48, 0.76, 0.91, 0.82)
	rain_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rain_mesh.material = rain_material
	_snow_mesh = SphereMesh.new()
	_snow_mesh.radius = 0.045
	_snow_mesh.height = 0.09
	var snow_material := StandardMaterial3D.new()
	snow_material.albedo_color = Color(0.92, 0.97, 1.0, 0.96)
	snow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_snow_mesh.material = snow_material
	_weather_particles = GPUParticles3D.new()
	_weather_particles.name = "Weather"
	_weather_particles.amount = 160
	_weather_particles.lifetime = 1.6
	_weather_particles.emitting = false
	_weather_particles.visibility_aabb = AABB(Vector3(-18, -8, -18), Vector3(36, 20, 36))
	_weather_process = ParticleProcessMaterial.new()
	_weather_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_weather_process.emission_box_extents = Vector3(12, 5, 12)
	_weather_process.direction = Vector3(0, -1, 0)
	_weather_process.spread = 7.0
	_weather_process.gravity = Vector3(0, -16, 0)
	_weather_process.initial_velocity_min = 10.0
	_weather_process.initial_velocity_max = 14.0
	_weather_particles.process_material = _weather_process
	_weather_particles.draw_pass_1 = _rain_mesh
	add_child(_weather_particles)

func _on_new_world_requested(seed_text: String) -> void:
	var seed_value := randi()
	if not seed_text.strip_edges().is_empty():
		seed_value = int(seed_text.strip_edges())
	_start_world(seed_value, {})

func _on_continue_requested() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		hud.show_start_menu(false)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not parsed is Dictionary:
		hud.show_start_menu(false)
		return
	var saved_seed: Variant = parsed.get("seed", 1)
	var world_seed := int(saved_seed) if saved_seed is int or saved_seed is float else 1
	_start_world(world_seed, parsed)

func _start_world(world_seed: int, save_data: Dictionary) -> void:
	get_tree().paused = false
	_paused = false
	if world != null and is_instance_valid(world):
		world.queue_free()
	world = VoxelWorldScript.new()
	world.name = "VoxelWorld"
	add_child(world)
	var raw_modifications: Variant = save_data.get("modifications", {})
	var saved_modifications: Dictionary = {}
	if raw_modifications is Dictionary:
		saved_modifications = raw_modifications
	var plant_data: Variant = save_data.get("plants", {})
	var saved_plants: Dictionary = plant_data if plant_data is Dictionary else {}
	var world_seconds: Variant = save_data.get("world_seconds", 0.0)
	_world_seconds = maxf(float(world_seconds), 0.0) if world_seconds is int or world_seconds is float else 0.0
	world.configure(world_seed, saved_modifications, saved_plants, _world_seconds)
	var inventory_data: Variant = save_data.get("inventory", [])
	var saved_inventory: Array = []
	if inventory_data is Array:
		saved_inventory = inventory_data
	_load_inventory(saved_inventory)
	var selected_slot: Variant = save_data.get("selected_slot", 0)
	_selected_slot = clampi(int(selected_slot), 0, 8) if selected_slot is int or selected_slot is float else 0
	var day_time: Variant = save_data.get("day_time", 12.0)
	_day_time = fposmod(float(day_time), 24.0) if day_time is int or day_time is float else 12.0
	var weather_value := str(save_data.get("weather", "Despejado"))
	_weather = weather_value if weather_value in ["Despejado", "Lluvia", "Tormenta", "Nieve", "Viento"] else "Despejado"
	var weather_timer: Variant = save_data.get("weather_timer", 35.0)
	_weather_timer = maxf(float(weather_timer), 4.0) if weather_timer is int or weather_timer is float else 35.0
	var player_data: Variant = save_data.get("player", {})
	var saved_player: Dictionary = {}
	if player_data is Dictionary:
		saved_player = player_data
	_new_world_spawn = saved_player.is_empty()
	if _new_world_spawn:
		player.position = Vector3(0, 36, 0)
		player.rotation.y = 0.0
		player.set_view_pitch(0.0)
	else:
		player.position = Vector3(_number_or(saved_player.get("x", 0.0), 0.0), _number_or(saved_player.get("y", 26.0), 26.0), _number_or(saved_player.get("z", 0.0), 0.0))
		player.rotation.y = _number_or(saved_player.get("yaw", 0.0), 0.0)
		player.set_view_pitch(_number_or(saved_player.get("pitch", 0.0), 0.0))
	player.set_move_vector(Vector2.ZERO)
	player.velocity = Vector3.ZERO
	player.set_physics_process(false)
	world.update_streaming(player.global_position)
	_world_loading = true
	_world_ready = false
	_save_timer = AUTO_SAVE_SECONDS
	_weather_particles.emitting = false
	hud.update_hotbar(_inventory, _selected_slot)
	hud.show_loading(0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _finish_world_loading() -> void:
	_world_loading = false
	_world_ready = true
	if _new_world_spawn:
		player.position = Vector3(0, world.surface_height_at(0, 0) + 2.0, 0)
	player.velocity = Vector3.ZERO
	player.set_physics_process(true)
	world.update_streaming(player.global_position)
	_apply_weather_visuals()
	hud.close_menu()
	hud.update_status(_biome_label(world.biome_at(player.global_position)), _weather, _day_time, player.global_position)
	hud.update_hotbar(_inventory, _selected_slot)
	_save_game()

func _mine_block() -> void:
	var hit: Dictionary = player.ray_target(5.0)
	if hit.is_empty():
		return
	var collider = hit.get("collider")
	if collider != null and collider.has_meta("plant_key"):
		var plant_key := str(collider.get_meta("plant_key"))
		var harvest: Dictionary = world.get_plant_harvest(plant_key, _world_seconds)
		if harvest.is_empty():
			return
		var harvest_id := int(harvest.get("item_id", BlockCatalog.AIR))
		var harvest_count := int(harvest.get("count", 0))
		if not _can_add_item(harvest_id, harvest_count):
			return
		var collected: Dictionary = world.harvest_plant(plant_key, _world_seconds)
		if not collected.is_empty():
			_add_item(harvest_id, harvest_count)
			hud.update_hotbar(_inventory, _selected_slot)
			if hud.is_inventory_open():
				_refresh_inventory()
			_save_game()
		return
	var block_position: Vector3 = hit.position - hit.normal * 0.015
	var x := floori(block_position.x)
	var y := floori(block_position.y)
	var z := floori(block_position.z)
	var block_id: int = world.get_block(x, y, z)
	if block_id == BlockCatalog.AIR or block_id == BlockCatalog.BEDROCK:
		return
	var drop_id := BlockCatalog.drop_id(block_id)
	if drop_id > BlockCatalog.AIR and not _can_add_item(drop_id, 1):
		return
	world.set_block(x, y, z, BlockCatalog.AIR)
	if drop_id > BlockCatalog.AIR:
		_add_item(drop_id, 1)
	hud.update_hotbar(_inventory, _selected_slot)
	if hud.is_inventory_open():
		_refresh_inventory()

func _place_block() -> void:
	var hit: Dictionary = player.ray_target(5.0)
	if hit.is_empty():
		return
	var item: Dictionary = _inventory[_selected_slot]
	var block_id := int(item.get("id", 0))
	if int(item.get("count", 0)) <= 0:
		return
	var target: Vector3 = hit.position + hit.normal * 0.015
	var x := floori(target.x)
	var y := floori(target.y)
	var z := floori(target.z)
	if y < 1 or y >= VoxelWorldScript.WORLD_HEIGHT:
		return
	if block_id == BlockCatalog.WHEAT_SEEDS or block_id == BlockCatalog.APPLE_SAPLING:
		if hit.normal.y < 0.5:
			return
		var kind := "wheat" if block_id == BlockCatalog.WHEAT_SEEDS else "apple_tree"
		if world.plant_at(x, y, z, kind, _world_seconds):
			_consume_item(block_id, 1)
			hud.update_hotbar(_inventory, _selected_slot)
			if hud.is_inventory_open():
				_refresh_inventory()
			_save_game()
		return
	if not BlockCatalog.is_placeable(block_id):
		return
	if world.get_block(x, y, z) != BlockCatalog.AIR:
		return
	var block_center := Vector3(x + 0.5, y + 0.5, z + 0.5)
	if block_center.distance_to(player.global_position + Vector3(0, 0.9, 0)) < 0.95:
		return
	world.set_block(x, y, z, block_id)
	_consume_item(block_id, 1)
	hud.update_hotbar(_inventory, _selected_slot)

func _on_block_action(action: String) -> void:
	if not _world_ready or _paused:
		return
	match action:
		"mine":
			_mine_block()
		"place":
			_place_block()
		"jump":
			player.request_jump()

func _toggle_inventory() -> void:
	if not _world_ready or _paused:
		return
	if hud.is_inventory_open():
		hud.close_inventory()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.open_inventory(_inventory, _selected_slot, _recipe_state())

func _pause_game() -> void:
	if not _world_ready:
		return
	_save_game()
	_paused = true
	get_tree().paused = true
	player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_pause_menu()

func _resume_game() -> void:
	if not _paused:
		return
	get_tree().paused = false
	_paused = false
	player.set_physics_process(true)
	hud.close_menu()

func _return_to_title() -> void:
	_save_game()
	get_tree().paused = false
	_paused = false
	_world_ready = false
	_world_loading = false
	player.set_physics_process(false)
	if world != null and is_instance_valid(world):
		world.queue_free()
	world = null
	_weather_particles.emitting = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_start_menu(FileAccess.file_exists(SAVE_PATH))

func _select_hotbar(slot: int) -> void:
	_selected_slot = clampi(slot, 0, 8)
	hud.update_hotbar(_inventory, _selected_slot)
	if hud.is_inventory_open():
		_refresh_inventory()

func _select_inventory_slot(slot: int) -> void:
	if slot < 0 or slot >= _inventory.size():
		return
	if slot < 9:
		_selected_slot = slot
	else:
		var temporary: Dictionary = _inventory[_selected_slot]
		_inventory[_selected_slot] = _inventory[slot]
		_inventory[slot] = temporary
	hud.update_hotbar(_inventory, _selected_slot)
	_refresh_inventory()

func _reset_inventory() -> void:
	_inventory.clear()
	for index in range(24):
		_inventory.append({"id": BlockCatalog.AIR, "count": 0})
	_inventory[0] = {"id": BlockCatalog.DIRT, "count": 12}
	_inventory[1] = {"id": BlockCatalog.WOOD, "count": 8}
	_inventory[2] = {"id": BlockCatalog.STONE, "count": 12}
	_inventory[3] = {"id": BlockCatalog.SAND, "count": 6}
	_inventory[4] = {"id": BlockCatalog.WHEAT_SEEDS, "count": 8}
	_inventory[5] = {"id": BlockCatalog.APPLE_SAPLING, "count": 3}
	_selected_slot = 0

func _load_inventory(saved: Array) -> void:
	_reset_inventory()
	if saved.is_empty():
		return
	for index in range(mini(saved.size(), _inventory.size())):
		if saved[index] is Dictionary:
			_inventory[index] = {
				"id": clampi(int(saved[index].get("id", 0)), 0, BlockCatalog.APPLE),
				"count": clampi(int(saved[index].get("count", 0)), 0, 64)
			}

func _can_add_item(item_id: int, amount: int) -> bool:
	var capacity := 0
	for slot in _inventory:
		var count := int(slot.get("count", 0))
		if int(slot.get("id", 0)) == item_id:
			capacity += maxi(0, 64 - count)
		elif count <= 0:
			capacity += 64
		if capacity >= amount:
			return true
	return amount <= 0

func _add_item(item_id: int, amount: int) -> bool:
	if not _can_add_item(item_id, amount):
		return false
	var remaining := amount
	for index in range(_inventory.size()):
		var slot: Dictionary = _inventory[index]
		if int(slot.get("id", 0)) == item_id and int(slot.get("count", 0)) < 64:
			var added := mini(remaining, 64 - int(slot.get("count", 0)))
			slot["count"] = int(slot.get("count", 0)) + added
			_inventory[index] = slot
			remaining -= added
			if remaining <= 0:
				return true
	for index in range(_inventory.size()):
		var slot: Dictionary = _inventory[index]
		if int(slot.get("count", 0)) <= 0:
			var added := mini(remaining, 64)
			_inventory[index] = {"id": item_id, "count": added}
			remaining -= added
			if remaining <= 0:
				return true
	return remaining <= 0

func _consume_item(item_id: int, amount: int) -> bool:
	if _count_item(item_id) < amount:
		return false
	var remaining := amount
	for index in range(_inventory.size()):
		var slot: Dictionary = _inventory[index]
		if int(slot.get("id", 0)) != item_id:
			continue
		var taken := mini(remaining, int(slot.get("count", 0)))
		slot["count"] = int(slot.get("count", 0)) - taken
		if int(slot["count"]) <= 0:
			slot["id"] = BlockCatalog.AIR
		_inventory[index] = slot
		remaining -= taken
		if remaining <= 0:
			return true
	return true

func _count_item(item_id: int) -> int:
	var total := 0
	for slot in _inventory:
		if int(slot.get("id", 0)) == item_id:
			total += int(slot.get("count", 0))
	return total

func _recipe_state() -> Dictionary:
	return {
		"planks": _count_item(BlockCatalog.WOOD) >= 1,
		"sticks": _count_item(BlockCatalog.PLANKS) >= 2
	}

func _craft_recipe(recipe: String) -> void:
	var cost: Dictionary = {}
	var result_id := BlockCatalog.AIR
	var result_count := 0
	match recipe:
		"planks":
			cost = {BlockCatalog.WOOD: 1}
			result_id = BlockCatalog.PLANKS
			result_count = 4
		"sticks":
			cost = {BlockCatalog.PLANKS: 2}
			result_id = BlockCatalog.STICK
			result_count = 4
		_:
			return
	for item_id in cost:
		if _count_item(int(item_id)) < int(cost[item_id]):
			return
	var previous_inventory: Array = _inventory.duplicate(true)
	for item_id in cost:
		_consume_item(int(item_id), int(cost[item_id]))
	if not _can_add_item(result_id, result_count):
		_inventory = previous_inventory
		return
	_add_item(result_id, result_count)
	_refresh_inventory()
	hud.update_hotbar(_inventory, _selected_slot)
	_save_game()

func _refresh_inventory() -> void:
	if hud.is_inventory_open():
		hud.open_inventory(_inventory, _selected_slot, _recipe_state())

func _save_game() -> void:
	if world == null or not is_instance_valid(world):
		return
	var save_data := {
		"version": 1,
		"seed": world.seed_value,
		"player": {
			"x": player.global_position.x,
			"y": player.global_position.y,
			"z": player.global_position.z,
			"yaw": player.rotation.y,
			"pitch": player.camera.rotation.x
		},
		"inventory": _inventory.duplicate(true),
		"selected_slot": _selected_slot,
		"day_time": _day_time,
		"world_seconds": _world_seconds,
		"plants": world.get_saved_plants(),
		"weather": _weather,
		"weather_timer": _weather_timer,
		"modifications": world.get_saved_modifications()
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(save_data))
		file.close()

func _roll_weather() -> void:
	var biome: String = world.biome_at(player.global_position)
	_weather_rng.seed = int(world.seed_value + roundi(_day_time * 1000.0) + roundi(player.global_position.x * 17.0) + roundi(player.global_position.z * 31.0))
	var roll := _weather_rng.randf()
	if biome == "snow" or (biome == "mountain" and _day_time < 11.0):
		_weather = "Nieve" if roll < 0.42 else ("Viento" if roll < 0.62 else "Despejado")
	elif biome == "desert":
		_weather = "Viento" if roll < 0.28 else "Despejado"
	else:
		_weather = "Tormenta" if roll < 0.12 else ("Lluvia" if roll < 0.38 else "Despejado")
	_weather_timer = 38.0 + _weather_rng.randf_range(22.0, 55.0)
	_apply_weather_visuals()

func _apply_weather_visuals() -> void:
	_weather_particles.emitting = _weather == "Lluvia" or _weather == "Nieve" or _weather == "Tormenta"
	_weather_particles.draw_pass_1 = _snow_mesh if _weather == "Nieve" else _rain_mesh
	if _weather == "Nieve":
		_weather_particles.amount = 110
		_weather_particles.lifetime = 3.2
		_weather_process.gravity = Vector3(0, -2.5, 0)
		_weather_process.initial_velocity_min = 1.0
		_weather_process.initial_velocity_max = 2.3
	else:
		_weather_particles.amount = 160 if _weather == "Tormenta" else 110
		_weather_particles.lifetime = 1.6
		_weather_process.gravity = Vector3(0, -16, 0)
		_weather_process.initial_velocity_min = 10.0
		_weather_process.initial_velocity_max = 14.0

func _update_lighting() -> void:
	var phase := _day_time / 24.0 * TAU
	var daylight := clampf(sinf(phase - PI * 0.5) * 0.5 + 0.5, 0.08, 1.0)
	_sun.rotation_degrees.x = _day_time / 24.0 * 360.0 - 90.0
	_sun.light_energy = 0.12 + daylight * 1.25
	_sun.light_color = Color(1.0, 0.69, 0.45).lerp(Color(1.0, 0.97, 0.84), daylight)
	_world_environment.environment.background_color = Color(0.035, 0.075, 0.13).lerp(Color(0.35, 0.56, 0.67), daylight)
	_world_environment.environment.ambient_light_color = Color(0.10, 0.13, 0.23).lerp(Color(0.72, 0.76, 0.72), daylight)
	_world_environment.environment.ambient_light_energy = 0.35 + daylight * 0.55

func _biome_label(biome: String) -> String:
	match biome:
		"forest":
			return "Bosque"
		"desert":
			return "Desierto"
		"snow":
			return "Taiga nevada"
		"mountain":
			return "Montaña"
		_:
			return "Pradera"

func _is_mobile() -> bool:
	return OS.has_feature("mobile")

func _number_or(value: Variant, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	return fallback

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		_save_game()

func _exit_tree() -> void:
	_save_game()
