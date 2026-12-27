extends Node3D

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const BlockStateScript = preload("res://scripts/block_state.gd")
const RecipeCatalogScript = preload("res://scripts/recipe_catalog.gd")
const VoxelWorldScript = preload("res://scripts/voxel_world.gd")
const VoxelPlayerScript = preload("res://scripts/voxel_player.gd")
const HUDScript = preload("res://scripts/hud.gd")
const HostileCreatureScript = preload("res://scripts/hostile_creature.gd")
const MagicProjectileScript = preload("res://scripts/magic_projectile.gd")
const SAVE_PATH := "user://arcanocraft_survival.json"
const DAY_LENGTH_SECONDS := 240.0
const AUTO_SAVE_SECONDS := 24.0
const PLAYER_MAX_HEALTH := 100
const MAX_MOBILE_HOSTILES := 3
const MAX_DESKTOP_HOSTILES := 4
const HOSTILE_CELL_SIZE := 64.0
const HOSTILE_SPAWN_RADIUS := 34.0
const HOSTILE_DESPAWN_RADIUS := 52.0
const HOSTILE_SIMULATION_RADIUS := 36.0
const BASE_INVENTORY_SLOTS := 24
const BACKPACK_EXTRA_SLOTS := 12
const CHEST_SLOTS := 27
const MARINE_CHEST_SLOTS := 36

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
var _containers: Dictionary = {}
var _recipe_catalog
var _active_container_key := ""
var _active_container_type := BlockCatalog.AIR
var _active_station_block := BlockCatalog.AIR
var _backpack_unlocked := false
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
var _placement_rotation := 0
var _hostile_enemies: Dictionary = {}
var _defeated_enemy_ids: Dictionary = {}
var _bestiary: Dictionary = {}
var _pending_loot: Array[Dictionary] = []
var _combat_health := PLAYER_MAX_HEALTH
var _damage_cooldown := 0.0
var _sword_cooldown := 0.0
var _spell_cooldown := 0.0
var _enemy_spawn_timer := 0.0
var _respawn_pending := false
var _respawn_position := Vector3.ZERO
var _needs_respawn_on_load := false
var _player_defeated := false
var _entity_simulation_distance := HOSTILE_SIMULATION_RADIUS
var _entity_update_timer := 0.0
var _performance_update_timer := 0.0
var _frame_time_ms := 0.0
var _frame_time_peak_ms := 0.0
var _active_entity_count := 0
var _total_entity_count := 0

func _ready() -> void:
	BlockCatalog.initialize()
	_recipe_catalog = RecipeCatalogScript.new()
	_recipe_catalog.load_recipes()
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
	hud.container_slot_pressed.connect(_select_container_slot)
	hud.inventory_closed.connect(_on_inventory_closed)
	hud.craft_requested.connect(_craft_recipe)
	hud.respawn_requested.connect(_respawn_player)
	hud.bestiary_close_requested.connect(_close_bestiary)
	hud.performance_settings_changed.connect(_on_performance_settings_changed)
	_reset_inventory()
	hud.update_hotbar(_inventory, _selected_slot)
	_update_rotation_control()
	hud.show_start_menu(FileAccess.file_exists(SAVE_PATH))
	set_process(true)

func _process(delta: float) -> void:
	if world == null:
		return
	_frame_time_ms = delta * 1000.0
	_frame_time_peak_ms = maxf(_frame_time_peak_ms, _frame_time_ms)
	if _respawn_pending:
		world.update_streaming(_respawn_position)
		if world.has_chunk_at(_respawn_position):
			_finish_respawn()
		return
	world.update_streaming(player.global_position)
	if _world_loading:
		hud.set_loading_progress(world.loading_progress())
		if world.has_chunk_at(player.global_position):
			_finish_world_loading()
		return
	if not _world_ready or _paused:
		return
	_update_combat_timers(delta)
	_update_enemy_spawns(delta)
	_entity_update_timer -= delta
	if _entity_update_timer <= 0.0:
		_entity_update_timer = 0.35
		_update_entity_simulation()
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
		hud.update_combat(_combat_health, PLAYER_MAX_HEALTH)
		_update_aimed_enemy()
	_performance_update_timer -= delta
	if _performance_update_timer <= 0.0:
		_performance_update_timer = 0.35
		if hud.is_performance_panel_visible():
			hud.update_performance(world.performance_stats(), Engine.get_frames_per_second(), _frame_time_ms, _frame_time_peak_ms, _active_entity_count, _total_entity_count, _entity_simulation_distance)
		_frame_time_peak_ms = _frame_time_ms

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if hud.is_bestiary_open():
				_close_bestiary()
			elif hud.is_inventory_open():
				hud.close_inventory()
			elif _paused:
				_resume_game()
			elif _world_ready:
				_pause_game()
			get_viewport().set_input_as_handled()
			return
		if not _world_ready or _paused:
			return
		if event.keycode == KEY_F3:
			hud.toggle_performance_panel()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_I or event.keycode == KEY_TAB:
			_toggle_inventory()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F and not hud.is_inventory_open():
			_attack_with_sword()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_G and not hud.is_inventory_open():
			_cast_arcane_spell()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_B and not hud.is_inventory_open():
			_toggle_bestiary()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E and not hud.is_inventory_open():
			_interact_with_target()
			get_viewport().set_input_as_handled()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
			_select_hotbar(event.keycode - KEY_1)
		elif event.keycode == KEY_SPACE:
			player.request_jump()
		elif event.keycode == KEY_R and not hud.is_inventory_open():
			_rotate_placement()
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
	_player_defeated = false
	_respawn_pending = false
	_enemy_spawn_timer = 0.0
	_damage_cooldown = 0.0
	_sword_cooldown = 0.0
	_spell_cooldown = 0.0
	_clear_hostile_enemies()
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
	_load_combat_state(save_data)
	var inventory_data: Variant = save_data.get("inventory", [])
	var saved_inventory: Array = []
	if inventory_data is Array:
		saved_inventory = inventory_data
	var backpack_value: Variant = save_data.get("backpack_unlocked", false)
	_backpack_unlocked = backpack_value is bool and backpack_value
	if not save_data.has("backpack_unlocked"):
		for saved_slot in saved_inventory:
			if saved_slot is Dictionary and int(saved_slot.get("id", 0)) == BlockCatalog.BACKPACK:
				_backpack_unlocked = true
				break
	_load_inventory(saved_inventory)
	_ensure_starter_sword()
	_claim_pending_loot()
	var raw_containers: Variant = save_data.get("containers", {})
	var saved_containers: Dictionary = raw_containers if raw_containers is Dictionary else {}
	_load_containers(saved_containers)
	_active_container_key = ""
	_active_container_type = BlockCatalog.AIR
	_active_station_block = BlockCatalog.AIR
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
	_new_world_spawn = saved_player.is_empty() or _needs_respawn_on_load
	_needs_respawn_on_load = false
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
	_update_equipped_weapon()
	hud.update_combat(_combat_health, PLAYER_MAX_HEALTH)
	_update_enemy_spawns(0.0)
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
		var harvest_transaction: Array = _inventory.duplicate(true)
		if not _add_item_to(harvest_transaction, harvest_id, harvest_count):
			return
		var collected: Dictionary = world.harvest_plant(plant_key, _world_seconds)
		if not collected.is_empty():
			_inventory = harvest_transaction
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
	var transaction: Array = _inventory.duplicate(true)
	var drop_id := BlockCatalog.drop_id(block_id)
	if drop_id > BlockCatalog.AIR and not _add_item_to(transaction, drop_id, 1):
		return
	var container_key := _container_key(x, y, z)
	var stored_items: Array = []
	if _is_storage_block(block_id):
		var container_value: Variant = _containers.get(container_key, {})
		if container_value is Dictionary and int(container_value.get("type", BlockCatalog.AIR)) == block_id:
			var item_value: Variant = container_value.get("items", [])
			if item_value is Array:
				stored_items = item_value
	for stored_item in stored_items:
		if not stored_item is Dictionary:
			continue
		var stored_id := int(stored_item.get("id", BlockCatalog.AIR))
		var stored_count := int(stored_item.get("count", 0))
		if stored_count > 0 and not _add_item_to(transaction, stored_id, stored_count):
			return
	world.set_block(x, y, z, BlockCatalog.AIR)
	_inventory = transaction
	if _is_storage_block(block_id):
		_containers.erase(container_key)
	hud.update_hotbar(_inventory, _selected_slot)
	if hud.is_inventory_open():
		_refresh_inventory()
	_save_game()

func _place_block() -> void:
	var hit: Dictionary = player.ray_target(5.0)
	if hit.is_empty():
		return
	var hit_position: Vector3 = hit.position - hit.normal * 0.015
	var hit_x := floori(hit_position.x)
	var hit_y := floori(hit_position.y)
	var hit_z := floori(hit_position.z)
	var hit_block_id: int = world.get_block(hit_x, hit_y, hit_z)
	if _is_interactable_block(hit_block_id):
		_open_interactable_block(hit_block_id, hit_x, hit_y, hit_z)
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
	var block_rotation := _placement_rotation if BlockCatalog.is_rotatable(block_id) else 0
	var block_state = BlockStateScript.new(BlockCatalog.namespaced_id(block_id), block_rotation, {})
	world.set_block_state(x, y, z, block_state)
	_consume_item(block_id, 1)
	hud.update_hotbar(_inventory, _selected_slot)
	_update_rotation_control()
	_save_game()

func _interact_with_target() -> void:
	var hit: Dictionary = player.ray_target(5.0)
	if hit.is_empty():
		return
	var position: Vector3 = hit.position - hit.normal * 0.015
	var x := floori(position.x)
	var y := floori(position.y)
	var z := floori(position.z)
	var block_id: int = world.get_block(x, y, z)
	if _is_interactable_block(block_id):
		_open_interactable_block(block_id, x, y, z)

func _is_interactable_block(block_id: int) -> bool:
	return block_id in [BlockCatalog.CHEST, BlockCatalog.MARINE_CHEST, BlockCatalog.FURNACE, BlockCatalog.STONECUTTER]

func _is_storage_block(block_id: int) -> bool:
	return block_id == BlockCatalog.CHEST or block_id == BlockCatalog.MARINE_CHEST

func _open_interactable_block(block_id: int, x: int, y: int, z: int) -> void:
	if _is_storage_block(block_id):
		_active_container_key = _container_key(x, y, z)
		_active_container_type = block_id
		_active_station_block = BlockCatalog.AIR
		_ensure_container(_active_container_key, block_id)
		var chest_name := "COFRE MARINO · 36 ESPACIOS" if block_id == BlockCatalog.MARINE_CHEST else "COFRE NORMAL · 27 ESPACIOS"
		_open_inventory_screen(chest_name, chest_name)
		_save_game()
		return
	_active_container_key = ""
	_active_container_type = BlockCatalog.AIR
	_active_station_block = block_id
	var station_name := "HORNO · FUNDICIÓN" if block_id == BlockCatalog.FURNACE else "CORTAPIEDRAS"
	_open_inventory_screen(station_name)

func _open_inventory_screen(screen_title: String = "INVENTARIO", container_title: String = "") -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var recipes: Array = _recipes_for_context()
	hud.open_inventory(_inventory, _selected_slot, recipes, _recipe_state(recipes), _active_container_items(), container_title, screen_title)

func _recipes_for_context() -> Array:
	if _active_station_block == BlockCatalog.FURNACE:
		return _recipe_catalog.get_recipes_for_station("furnace")
	if _active_station_block == BlockCatalog.STONECUTTER:
		return _recipe_catalog.get_recipes_for_station("stonecutter")
	return _recipe_catalog.get_recipes_for_station("inventory")

func _active_container_items() -> Array:
	if _active_container_key.is_empty():
		return []
	var container_value: Variant = _containers.get(_active_container_key, {})
	if container_value is Dictionary:
		var items: Variant = container_value.get("items", [])
		if items is Array:
			return items
	return []

func _container_key(x: int, y: int, z: int) -> String:
	return "%d,%d,%d" % [x, y, z]

func _container_capacity(block_id: int) -> int:
	return MARINE_CHEST_SLOTS if block_id == BlockCatalog.MARINE_CHEST else CHEST_SLOTS

func _ensure_container(container_key: String, block_id: int) -> void:
	var container_value: Variant = _containers.get(container_key, {})
	if not container_value is Dictionary or int(container_value.get("type", BlockCatalog.AIR)) != block_id:
		_containers[container_key] = {"type": block_id, "items": _empty_slots(_container_capacity(block_id))}
		return
	var items: Variant = container_value.get("items", [])
	var normalized: Array = _normalize_slots(items, _container_capacity(block_id))
	_containers[container_key] = {"type": block_id, "items": normalized}

func _rotate_placement() -> void:
	var item_id := int(_inventory[_selected_slot].get("id", BlockCatalog.AIR))
	if not BlockCatalog.is_rotatable(item_id):
		return
	_placement_rotation = posmod(_placement_rotation + 1, 4)
	_update_rotation_control()

func _update_rotation_control() -> void:
	if hud == null or not is_instance_valid(hud):
		return
	var item_id := int(_inventory[_selected_slot].get("id", BlockCatalog.AIR))
	hud.set_placement_rotation(_placement_rotation, BlockCatalog.is_rotatable(item_id))

func _on_block_action(action: String) -> void:
	if not _world_ready or _paused:
		return
	match action:
		"mine":
			_mine_block()
		"place":
			_place_block()
		"rotate":
			_rotate_placement()
		"interact":
			_interact_with_target()
		"jump":
			player.request_jump()
		"attack":
			_attack_with_sword()
		"spell":
			_cast_arcane_spell()
		"bestiary":
			_toggle_bestiary()

func _toggle_inventory() -> void:
	if not _world_ready or _paused:
		return
	if hud.is_inventory_open():
		hud.close_inventory()
	else:
		_active_container_key = ""
		_active_container_type = BlockCatalog.AIR
		_active_station_block = BlockCatalog.AIR
		_open_inventory_screen()

func _toggle_bestiary() -> void:
	if not _world_ready or _paused or hud.is_inventory_open():
		return
	_paused = true
	get_tree().paused = true
	player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.open_bestiary(_bestiary)

func _close_bestiary() -> void:
	if not hud.is_bestiary_open():
		return
	get_tree().paused = false
	_paused = false
	player.set_physics_process(true)
	hud.close_bestiary()

func _on_inventory_closed() -> void:
	_active_container_key = ""
	_active_container_type = BlockCatalog.AIR
	_active_station_block = BlockCatalog.AIR
	_claim_pending_loot()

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
	_respawn_pending = false
	_clear_hostile_enemies()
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
	_update_rotation_control()
	_update_equipped_weapon()
	if hud.is_inventory_open():
		_refresh_inventory()

func _select_inventory_slot(slot: int) -> void:
	if slot < 0 or slot >= _inventory.size():
		return
	if not _active_container_key.is_empty():
		_transfer_inventory_to_container(slot)
		return
	if slot < 9:
		_selected_slot = slot
	else:
		var temporary: Dictionary = _inventory[_selected_slot]
		_inventory[_selected_slot] = _inventory[slot]
		_inventory[slot] = temporary
	hud.update_hotbar(_inventory, _selected_slot)
	_update_rotation_control()
	_update_equipped_weapon()
	_claim_pending_loot()
	_refresh_inventory()

func _select_container_slot(slot: int) -> void:
	if _active_container_key.is_empty():
		return
	_transfer_container_to_inventory(slot)

func _transfer_inventory_to_container(slot: int) -> void:
	if slot < 0 or slot >= _inventory.size():
		return
	var container_value: Variant = _containers.get(_active_container_key, {})
	if not container_value is Dictionary:
		return
	var raw_container_items: Variant = container_value.get("items", [])
	if not raw_container_items is Array:
		return
	var source_item: Dictionary = _inventory[slot]
	var item_id := int(source_item.get("id", BlockCatalog.AIR))
	var count := int(source_item.get("count", 0))
	if count <= 0 or item_id == BlockCatalog.BACKPACK:
		return
	var inventory_transaction: Array = _inventory.duplicate(true)
	var container_transaction: Array = raw_container_items.duplicate(true)
	if not _add_item_to(container_transaction, item_id, count):
		return
	inventory_transaction[slot] = {"id": BlockCatalog.AIR, "count": 0}
	_inventory = inventory_transaction
	_containers[_active_container_key] = {"type": int(container_value.get("type", _active_container_type)), "items": container_transaction}
	hud.update_hotbar(_inventory, _selected_slot)
	_refresh_inventory()
	_save_game()

func _transfer_container_to_inventory(slot: int) -> void:
	var container_value: Variant = _containers.get(_active_container_key, {})
	if not container_value is Dictionary:
		return
	var raw_container_items: Variant = container_value.get("items", [])
	if not raw_container_items is Array or slot < 0 or slot >= raw_container_items.size():
		return
	var source_item: Dictionary = raw_container_items[slot]
	var item_id := int(source_item.get("id", BlockCatalog.AIR))
	var count := int(source_item.get("count", 0))
	if count <= 0:
		return
	var inventory_transaction: Array = _inventory.duplicate(true)
	var container_transaction: Array = raw_container_items.duplicate(true)
	if not _add_item_to(inventory_transaction, item_id, count):
		return
	container_transaction[slot] = {"id": BlockCatalog.AIR, "count": 0}
	_inventory = inventory_transaction
	_containers[_active_container_key] = {"type": int(container_value.get("type", _active_container_type)), "items": container_transaction}
	hud.update_hotbar(_inventory, _selected_slot)
	_refresh_inventory()
	_save_game()

func _reset_inventory() -> void:
	_inventory = _empty_slots(_inventory_slot_count())
	_inventory[0] = {"id": BlockCatalog.DIRT, "count": 12}
	_inventory[1] = {"id": BlockCatalog.WOOD, "count": 8}
	_inventory[2] = {"id": BlockCatalog.STONE, "count": 12}
	_inventory[3] = {"id": BlockCatalog.SAND, "count": 6}
	_inventory[4] = {"id": BlockCatalog.WHEAT_SEEDS, "count": 8}
	_inventory[5] = {"id": BlockCatalog.APPLE_SAPLING, "count": 3}
	_inventory[6] = {"id": BlockCatalog.IRON_SWORD, "count": 1}
	_selected_slot = 0

func _inventory_slot_count() -> int:
	return BASE_INVENTORY_SLOTS + (BACKPACK_EXTRA_SLOTS if _backpack_unlocked else 0)

func _empty_slots(slot_count: int) -> Array:
	var slots: Array = []
	for index in range(maxi(slot_count, 0)):
		slots.append({"id": BlockCatalog.AIR, "count": 0})
	return slots

func _normalize_slots(saved: Variant, slot_count: int) -> Array:
	var slots := _empty_slots(slot_count)
	if not saved is Array:
		return slots
	for index in range(mini(saved.size(), slots.size())):
		if not saved[index] is Dictionary:
			continue
		var raw_slot: Dictionary = saved[index]
		var item_id := -1
		var namespaced_id: Variant = raw_slot.get("block_id", "")
		var preserve_unknown := false
		if namespaced_id is String and not str(namespaced_id).is_empty():
			item_id = BlockCatalog.runtime_id(str(namespaced_id))
			if item_id < 0:
				var saved_runtime_id: Variant = raw_slot.get("id", -1)
				if (saved_runtime_id is int or saved_runtime_id is float) and float(saved_runtime_id) == floorf(float(saved_runtime_id)) and int(saved_runtime_id) > BlockCatalog.BASE_MAX_ITEM_ID and int(saved_runtime_id) <= BlockCatalog.MAX_ITEM_ID and BlockCatalog.is_valid_identifier(str(namespaced_id)):
					item_id = int(saved_runtime_id)
					preserve_unknown = true
		else:
			var legacy_id: Variant = raw_slot.get("id", BlockCatalog.AIR)
			if legacy_id is int or legacy_id is float:
				item_id = int(legacy_id)
		var count := clampi(int(raw_slot.get("count", 0)), 0, 64)
		if (not BlockCatalog.has_runtime_id(item_id) and not preserve_unknown) or count <= 0:
			slots[index] = {"id": BlockCatalog.AIR, "count": 0}
		else:
			var normalized_slot := {"id": item_id, "count": count}
			if preserve_unknown:
				normalized_slot["block_id"] = str(namespaced_id)
			slots[index] = normalized_slot
	return slots

func _load_inventory(saved: Array) -> void:
	if saved.is_empty():
		_reset_inventory()
	else:
		_inventory = _normalize_slots(saved, _inventory_slot_count())
	_ensure_starter_sword()

func _load_containers(saved: Dictionary) -> void:
	_containers.clear()
	for raw_key in saved:
		var container_key := str(raw_key)
		var coordinates := container_key.split(",")
		if coordinates.size() != 3 or not coordinates[0].is_valid_int() or not coordinates[1].is_valid_int() or not coordinates[2].is_valid_int():
			continue
		var y := int(coordinates[1])
		if y < 1 or y >= VoxelWorldScript.WORLD_HEIGHT:
			continue
		var raw_container: Variant = saved[raw_key]
		if not raw_container is Dictionary:
			continue
		var raw_type_identifier: Variant = raw_container.get("block_id", "")
		var container_type := BlockCatalog.runtime_id(str(raw_type_identifier)) if raw_type_identifier is String else -1
		if container_type < 0:
			var legacy_type: Variant = raw_container.get("type", BlockCatalog.AIR)
			container_type = int(legacy_type) if legacy_type is int or legacy_type is float else BlockCatalog.AIR
		if not _is_storage_block(container_type):
			continue
		var raw_items: Variant = raw_container.get("items", [])
		_containers[container_key] = {
			"type": container_type,
			"items": _normalize_slots(raw_items, _container_capacity(container_type))
		}

func _serialized_containers() -> Dictionary:
	var result: Dictionary = {}
	for raw_key in _containers:
		var container_value: Variant = _containers[raw_key]
		if not container_value is Dictionary:
			continue
		var container_type := int(container_value.get("type", BlockCatalog.AIR))
		if not _is_storage_block(container_type):
			continue
		var raw_items: Variant = container_value.get("items", [])
		var items := _normalize_slots(raw_items, _container_capacity(container_type))
		var serialized_items: Array = []
		for item_value in items:
			var item_id := int(item_value.get("id", BlockCatalog.AIR))
			var serialized_item := {
				"id": item_id,
				"count": int(item_value.get("count", 0)),
				"block_id": str(item_value.get("block_id", BlockCatalog.namespaced_id(item_id)))
			}
			serialized_items.append(serialized_item)
		result[str(raw_key)] = {
			"type": container_type,
			"block_id": BlockCatalog.namespaced_id(container_type),
			"items": serialized_items
		}
	return result

func _serialized_inventory() -> Array:
	var result: Array = []
	for item in _inventory:
		var item_id := int(item.get("id", BlockCatalog.AIR))
		var namespaced_id := str(item.get("block_id", BlockCatalog.namespaced_id(item_id)))
		result.append({
			"id": item_id,
			"block_id": namespaced_id,
			"count": int(item.get("count", 0))
		})
	return result

func _can_add_item(item_id: int, amount: int) -> bool:
	return _can_add_item_to(_inventory, item_id, amount)

func _can_add_item_to(items: Array, item_id: int, amount: int) -> bool:
	var capacity := 0
	for slot in items:
		var count := int(slot.get("count", 0))
		if int(slot.get("id", 0)) == item_id:
			capacity += maxi(0, 64 - count)
		elif count <= 0:
			capacity += 64
		if capacity >= amount:
			return true
	return amount <= 0

func _add_item(item_id: int, amount: int) -> bool:
	return _add_item_to(_inventory, item_id, amount)

func _add_item_to(items: Array, item_id: int, amount: int) -> bool:
	if not _can_add_item_to(items, item_id, amount):
		return false
	var remaining := amount
	for index in range(items.size()):
		var slot: Dictionary = items[index]
		if int(slot.get("id", 0)) == item_id and int(slot.get("count", 0)) < 64:
			var added := mini(remaining, 64 - int(slot.get("count", 0)))
			slot["count"] = int(slot.get("count", 0)) + added
			items[index] = slot
			remaining -= added
			if remaining <= 0:
				return true
	for index in range(items.size()):
		var slot: Dictionary = items[index]
		if int(slot.get("count", 0)) <= 0:
			var added := mini(remaining, 64)
			items[index] = {"id": item_id, "count": added}
			remaining -= added
			if remaining <= 0:
				return true
	return remaining <= 0

func _consume_item(item_id: int, amount: int) -> bool:
	var consumed := _consume_item_from(_inventory, item_id, amount)
	if consumed:
		_claim_pending_loot()
	return consumed

func _consume_item_from(items: Array, item_id: int, amount: int) -> bool:
	if _count_item_in(items, item_id) < amount:
		return false
	var remaining := amount
	for index in range(items.size()):
		var slot: Dictionary = items[index]
		if int(slot.get("id", 0)) != item_id:
			continue
		var taken := mini(remaining, int(slot.get("count", 0)))
		slot["count"] = int(slot.get("count", 0)) - taken
		if int(slot["count"]) <= 0:
			slot["id"] = BlockCatalog.AIR
		items[index] = slot
		remaining -= taken
		if remaining <= 0:
			return true
	return true

func _count_item(item_id: int) -> int:
	return _count_item_in(_inventory, item_id)

func _count_item_in(items: Array, item_id: int) -> int:
	var total := 0
	for slot in items:
		if int(slot.get("id", 0)) == item_id:
			total += int(slot.get("count", 0))
	return total

func _recipe_state(recipes: Array) -> Dictionary:
	var state: Dictionary = {}
	for recipe_value in recipes:
		if not recipe_value is Dictionary:
			continue
		var recipe: Dictionary = recipe_value
		state[str(recipe.get("id", ""))] = _can_craft_recipe(recipe)
	return state

func _can_craft_recipe(recipe: Dictionary) -> bool:
	var output: Dictionary = recipe.get("output", {})
	var output_id := int(output.get("item_id", BlockCatalog.AIR))
	if output_id == BlockCatalog.BACKPACK and _backpack_unlocked:
		return false
	var transaction: Array = _inventory.duplicate(true)
	for ingredient_value in recipe.get("ingredients", []):
		if not ingredient_value is Dictionary:
			return false
		var ingredient: Dictionary = ingredient_value
		if _count_item_in(transaction, int(ingredient.get("item_id", BlockCatalog.AIR))) < int(ingredient.get("count", 0)):
			return false
	for ingredient_value in recipe.get("ingredients", []):
		var ingredient: Dictionary = ingredient_value
		if not _consume_item_from(transaction, int(ingredient.get("item_id", BlockCatalog.AIR)), int(ingredient.get("count", 0))):
			return false
	if output_id == BlockCatalog.BACKPACK:
		for index in range(BACKPACK_EXTRA_SLOTS):
			transaction.append({"id": BlockCatalog.AIR, "count": 0})
	return output_id > BlockCatalog.AIR and _add_item_to(transaction, output_id, int(output.get("count", 0)))

func _craft_recipe(recipe_id: String) -> void:
	var available_recipes: Array = _recipes_for_context()
	var recipe: Dictionary = _recipe_catalog.get_recipe(recipe_id)
	if recipe.is_empty() or not _recipe_state(available_recipes).get(recipe_id, false):
		return
	var transaction: Array = _inventory.duplicate(true)
	var ingredients: Array = recipe.get("ingredients", [])
	for ingredient_value in ingredients:
		var ingredient: Dictionary = ingredient_value
		if _count_item_in(transaction, int(ingredient.get("item_id", BlockCatalog.AIR))) < int(ingredient.get("count", 0)):
			return
	for ingredient_value in ingredients:
		var ingredient: Dictionary = ingredient_value
		if not _consume_item_from(transaction, int(ingredient.get("item_id", BlockCatalog.AIR)), int(ingredient.get("count", 0))):
			return
	var output: Dictionary = recipe.get("output", {})
	var output_id := int(output.get("item_id", BlockCatalog.AIR))
	if output_id == BlockCatalog.BACKPACK:
		if _backpack_unlocked:
			return
		for index in range(BACKPACK_EXTRA_SLOTS):
			transaction.append({"id": BlockCatalog.AIR, "count": 0})
	if output_id <= BlockCatalog.AIR or not _add_item_to(transaction, output_id, int(output.get("count", 0))):
		return
	_inventory = transaction
	_claim_pending_loot()
	if output_id == BlockCatalog.BACKPACK:
		_backpack_unlocked = true
	_update_rotation_control()
	_refresh_inventory()
	hud.update_hotbar(_inventory, _selected_slot)
	_save_game()

func _refresh_inventory() -> void:
	if hud.is_inventory_open():
		var screen_title := "INVENTARIO"
		var container_title := ""
		if _active_container_type == BlockCatalog.CHEST:
			screen_title = "COFRE NORMAL"
			container_title = "COFRE NORMAL · 27 ESPACIOS"
		elif _active_container_type == BlockCatalog.MARINE_CHEST:
			screen_title = "COFRE MARINO"
			container_title = "COFRE MARINO · 36 ESPACIOS"
		elif _active_station_block == BlockCatalog.FURNACE:
			screen_title = "HORNO · FUNDICIÓN"
		elif _active_station_block == BlockCatalog.STONECUTTER:
			screen_title = "CORTAPIEDRAS"
		_open_inventory_screen(screen_title, container_title)

func _save_game() -> void:
	if world == null or not is_instance_valid(world):
		return
	var save_data := {
		"version": 2,
		"seed": world.seed_value,
		"player": {
			"x": player.global_position.x,
			"y": player.global_position.y,
			"z": player.global_position.z,
			"yaw": player.rotation.y,
			"pitch": player.camera.rotation.x
		},
		"inventory": _serialized_inventory(),
		"backpack_unlocked": _backpack_unlocked,
		"containers": _serialized_containers(),
		"selected_slot": _selected_slot,
		"health": _combat_health,
		"bestiary": _bestiary.duplicate(true),
		"defeated_enemies": _defeated_enemy_ids.keys(),
		"pending_loot": _pending_loot.duplicate(true),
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

func _load_combat_state(save_data: Dictionary) -> void:
	_bestiary = {
		"cave_stalker": {"seen": false, "defeated": 0},
		"crystal_guardian": {"seen": false, "defeated": 0}
	}
	var raw_bestiary: Variant = save_data.get("bestiary", {})
	if raw_bestiary is Dictionary:
		for enemy_type in _bestiary.keys():
			var raw_entry: Variant = raw_bestiary.get(enemy_type, {})
			if raw_entry is Dictionary:
				_bestiary[enemy_type] = {
					"seen": bool(raw_entry.get("seen", false)),
					"defeated": maxi(int(raw_entry.get("defeated", 0)), 0)
				}
	var raw_defeated: Variant = save_data.get("defeated_enemies", [])
	_defeated_enemy_ids.clear()
	if raw_defeated is Array:
		for enemy_id in raw_defeated:
			if enemy_id is String and not str(enemy_id).is_empty():
				_defeated_enemy_ids[str(enemy_id)] = true
	var raw_pending: Variant = save_data.get("pending_loot", [])
	_pending_loot.clear()
	if raw_pending is Array:
		for raw_reward in raw_pending:
			if not raw_reward is Dictionary:
				continue
			var item_id := int(raw_reward.get("id", BlockCatalog.AIR))
			var count := clampi(int(raw_reward.get("count", 0)), 0, 64)
			if item_id > BlockCatalog.AIR and BlockCatalog.has_runtime_id(item_id) and count > 0:
				_pending_loot.append({"id": item_id, "count": count})
	var raw_health: Variant = save_data.get("health", PLAYER_MAX_HEALTH)
	var saved_health := int(raw_health) if raw_health is int or raw_health is float else PLAYER_MAX_HEALTH
	_needs_respawn_on_load = saved_health <= 0
	_combat_health = PLAYER_MAX_HEALTH if _needs_respawn_on_load else clampi(saved_health, 1, PLAYER_MAX_HEALTH)

func _ensure_starter_sword() -> void:
	if _count_item(BlockCatalog.IRON_SWORD) > 0:
		return
	for reward in _pending_loot:
		if int(reward.get("id", BlockCatalog.AIR)) == BlockCatalog.IRON_SWORD:
			return
	if not _add_item(BlockCatalog.IRON_SWORD, 1):
		_pending_loot.append({"id": BlockCatalog.IRON_SWORD, "count": 1})

func _claim_pending_loot() -> void:
	if _pending_loot.is_empty() or _inventory.is_empty():
		return
	var remaining: Array[Dictionary] = []
	var claimed := false
	for reward in _pending_loot:
		var item_id := int(reward.get("id", BlockCatalog.AIR))
		var count := int(reward.get("count", 0))
		if _can_add_item(item_id, count):
			_add_item(item_id, count)
			claimed = true
		else:
			remaining.append(reward)
	_pending_loot = remaining
	if claimed:
		hud.update_hotbar(_inventory, _selected_slot)
		hud.show_combat_notice("Recompensas pendientes recuperadas.")
		if hud.is_inventory_open():
			_refresh_inventory()

func _update_equipped_weapon() -> void:
	if player == null or not is_instance_valid(player) or _inventory.is_empty():
		return
	var item_id := int(_inventory[_selected_slot].get("id", BlockCatalog.AIR))
	player.set_sword_equipped(item_id == BlockCatalog.IRON_SWORD)

func _clear_hostile_enemies() -> void:
	for enemy in _hostile_enemies.values():
		if is_instance_valid(enemy):
			enemy.queue_free()
	_hostile_enemies.clear()
	for projectile in get_tree().get_nodes_in_group("combat_projectiles"):
		if is_instance_valid(projectile):
			projectile.queue_free()

func _update_combat_timers(delta: float) -> void:
	_damage_cooldown = maxf(0.0, _damage_cooldown - delta)
	_sword_cooldown = maxf(0.0, _sword_cooldown - delta)
	_spell_cooldown = maxf(0.0, _spell_cooldown - delta)

func _update_enemy_spawns(delta: float) -> void:
	_enemy_spawn_timer -= delta
	if _enemy_spawn_timer > 0.0:
		return
	_enemy_spawn_timer = 1.0
	var player_position: Vector3 = player.global_position
	for enemy_id in _hostile_enemies.keys().duplicate():
		var enemy = _hostile_enemies[enemy_id]
		if not is_instance_valid(enemy):
			_hostile_enemies.erase(enemy_id)
			continue
		var distance := Vector2(enemy.global_position.x - player_position.x, enemy.global_position.z - player_position.z).length()
		if distance > HOSTILE_DESPAWN_RADIUS:
			enemy.queue_free()
			_hostile_enemies.erase(enemy_id)
		else:
			enemy.set_simulation_active(distance <= _entity_simulation_distance)
	var hostile_limit := MAX_MOBILE_HOSTILES if _is_mobile() else MAX_DESKTOP_HOSTILES
	if _hostile_enemies.size() >= hostile_limit:
		return
	var guardian_id := "guardian:shrine"
	var shrine_position: Vector3 = world.guardian_sanctuary_position()
	var shrine_distance := Vector2(shrine_position.x - player_position.x, shrine_position.z - player_position.z).length()
	if not _defeated_enemy_ids.has(guardian_id) and not _hostile_enemies.has(guardian_id) and shrine_distance <= HOSTILE_SPAWN_RADIUS and world.has_chunk_at(shrine_position):
		_spawn_hostile(guardian_id, "crystal_guardian", shrine_position)
		if _hostile_enemies.size() >= hostile_limit:
			return
	var cell_x := floori(player_position.x / HOSTILE_CELL_SIZE)
	var cell_z := floori(player_position.z / HOSTILE_CELL_SIZE)
	for offset_z in range(-1, 2):
		for offset_x in range(-1, 2):
			if _hostile_enemies.size() >= hostile_limit:
				return
			var spawn_cell_x := cell_x + offset_x
			var spawn_cell_z := cell_z + offset_z
			var enemy_id := "stalker:%d:%d" % [spawn_cell_x, spawn_cell_z]
			if _defeated_enemy_ids.has(enemy_id) or _hostile_enemies.has(enemy_id):
				continue
			if _hostile_hash(spawn_cell_x, spawn_cell_z, world.seed_value + 293) < 0.42:
				continue
			var x := spawn_cell_x * int(HOSTILE_CELL_SIZE) + 32 + roundi(_hostile_hash(spawn_cell_x, spawn_cell_z, world.seed_value + 307) * 42.0) - 21
			var z := spawn_cell_z * int(HOSTILE_CELL_SIZE) + 32 + roundi(_hostile_hash(spawn_cell_x, spawn_cell_z, world.seed_value + 311) * 42.0) - 21
			var surface_y: int = world.surface_height_at(x, z)
			if surface_y <= VoxelWorldScript.SEA_LEVEL + 1:
				continue
			var spawn_position := Vector3(x + 0.5, surface_y + 1.0, z + 0.5)
			var distance_to_player := Vector2(spawn_position.x - player_position.x, spawn_position.z - player_position.z).length()
			if distance_to_player < 12.0 or distance_to_player > HOSTILE_SPAWN_RADIUS or not world.has_chunk_at(spawn_position):
				continue
			if world.get_block(x, surface_y + 1, z) != BlockCatalog.AIR or world.get_block(x, surface_y + 2, z) != BlockCatalog.AIR:
				continue
			_spawn_hostile(enemy_id, "cave_stalker", spawn_position)

func _spawn_hostile(enemy_id: String, enemy_type: String, spawn_position: Vector3) -> void:
	var creature = HostileCreatureScript.new()
	creature.name = "Hostile_" + enemy_id.replace(":", "_").replace("-", "n")
	creature.configure(enemy_type, player)
	add_child(creature)
	creature.global_position = spawn_position
	creature.add_to_group("hostile_creatures")
	_hostile_enemies[enemy_id] = creature
	creature.player_hit.connect(_on_enemy_player_hit.bind(enemy_id))
	creature.attack_windup.connect(_on_enemy_attack_windup.bind(enemy_id))
	creature.discovered.connect(_on_enemy_discovered.bind(enemy_id))
	creature.defeated.connect(_on_enemy_defeated.bind(enemy_id))

func _hostile_hash(x: int, z: int, salt: int) -> float:
	var value := sin(float(x) * 127.1 + float(z) * 311.7 + float(salt) * 0.013) * 43758.5453
	return value - floor(value)

func _on_enemy_discovered(enemy_type: String, _enemy_id: String) -> void:
	if not _bestiary.has(enemy_type):
		return
	var record: Dictionary = _bestiary[enemy_type]
	record["seen"] = true
	_bestiary[enemy_type] = record
	hud.show_combat_notice("Nueva criatura: %s" % _enemy_title(enemy_type))
	_save_game()

func _on_enemy_attack_windup(enemy_type: String, _enemy_id: String) -> void:
	hud.show_combat_notice("¡%s prepara un ataque! Esquiva." % _enemy_title(enemy_type))

func _on_enemy_player_hit(damage: int, enemy_type: String, enemy_id: String) -> void:
	if _player_defeated or _damage_cooldown > 0.0:
		return
	_damage_cooldown = 0.72
	_combat_health = maxi(0, _combat_health - damage)
	var enemy = _hostile_enemies.get(enemy_id)
	if enemy != null and is_instance_valid(enemy):
		var knockback: Vector3 = player.global_position - enemy.global_position
		knockback.y = 0.0
		if knockback.length_squared() > 0.01:
			player.velocity += knockback.normalized() * 2.2 + Vector3.UP * 1.0
	hud.update_combat(_combat_health, PLAYER_MAX_HEALTH)
	hud.show_combat_notice("%s te golpea · −%d salud" % [_enemy_title(enemy_type), damage])
	if _combat_health <= 0:
		_player_defeated = true
		_paused = true
		player.set_physics_process(false)
		get_tree().paused = true
		hud.show_defeat_menu()
		_save_game()

func _on_enemy_defeated(enemy_type: String, enemy_id: String) -> void:
	var enemy = _hostile_enemies.get(enemy_id)
	_defeated_enemy_ids[enemy_id] = true
	var record: Dictionary = _bestiary.get(enemy_type, {"seen": true, "defeated": 0})
	record["seen"] = true
	record["defeated"] = int(record.get("defeated", 0)) + 1
	_bestiary[enemy_type] = record
	_hostile_enemies.erase(enemy_id)
	var rewards_pending := false
	if enemy_type == "crystal_guardian":
		rewards_pending = not _grant_reward(BlockCatalog.GUARDIAN_CORE, 1)
		rewards_pending = not _grant_reward(BlockCatalog.ARCANE_SHARD, 3) or rewards_pending
	else:
		rewards_pending = not _grant_reward(BlockCatalog.STALKER_FANG, 1)
		rewards_pending = not _grant_reward(BlockCatalog.ARCANE_SHARD, 1) or rewards_pending
	var message := "Derrotaste a %s · recompensas añadidas" % _enemy_title(enemy_type)
	if rewards_pending:
		message = "Derrotaste a %s · recompensa guardada hasta liberar espacio" % _enemy_title(enemy_type)
	hud.show_combat_notice(message)
	if hud.is_inventory_open():
		_refresh_inventory()
	hud.update_hotbar(_inventory, _selected_slot)
	_save_game()
	if enemy != null and is_instance_valid(enemy):
		enemy.queue_free()

func _grant_reward(item_id: int, count: int) -> bool:
	if count <= 0:
		return true
	if _can_add_item(item_id, count):
		_add_item(item_id, count)
		return true
	_pending_loot.append({"id": item_id, "count": count})
	return false

func _attack_with_sword() -> void:
	if _sword_cooldown > 0.0:
		return
	if int(_inventory[_selected_slot].get("id", BlockCatalog.AIR)) != BlockCatalog.IRON_SWORD:
		hud.show_combat_notice("Selecciona la espada en la barra rápida para atacar.")
		return
	_sword_cooldown = 0.48
	player.play_sword_swing()
	var hit: Dictionary = player.ray_target(3.4)
	var target = hit.get("collider") if not hit.is_empty() else null
	if target != null and target.has_method("take_damage"):
		target.take_damage(36)
		hud.show_combat_notice("¡Corte! 36 de daño")
	else:
		hud.show_combat_notice("No hay criatura al alcance.")

func _cast_arcane_spell() -> void:
	if _spell_cooldown > 0.0:
		hud.show_combat_notice("El hechizo aún se está recargando.")
		return
	_spell_cooldown = 1.15
	var forward: Vector3 = -player.camera.global_transform.basis.z
	var projectile = MagicProjectileScript.new()
	projectile.configure(player, forward, 44)
	projectile.add_to_group("combat_projectiles")
	add_child(projectile)
	projectile.global_position = player.camera.global_position + forward * 0.72
	hud.show_combat_notice("Fragmento arcano lanzado")

func _update_aimed_enemy() -> void:
	var hit: Dictionary = player.ray_target(7.0)
	var target = hit.get("collider") if not hit.is_empty() else null
	if target != null and target.has_method("health_status"):
		hud.update_target(target.health_status())
	else:
		hud.update_target()

func _enemy_title(enemy_type: String) -> String:
	return "Guardián de cristal" if enemy_type == "crystal_guardian" else "Acechador"

func _respawn_player() -> void:
	if not _player_defeated or world == null:
		return
	_respawn_position = Vector3(0.5, world.surface_height_at(0, 0) + 2.0, 0.5)
	_respawn_pending = true
	_player_defeated = false
	_combat_health = PLAYER_MAX_HEALTH
	_damage_cooldown = 0.0
	_paused = false
	get_tree().paused = false
	player.set_physics_process(false)
	world.update_streaming(_respawn_position)

func _finish_respawn() -> void:
	_respawn_pending = false
	player.global_position = _respawn_position
	player.velocity = Vector3.ZERO
	player.set_move_vector(Vector2.ZERO)
	player.set_physics_process(true)
	hud.close_menu()
	hud.update_combat(_combat_health, PLAYER_MAX_HEALTH)
	hud.update_hotbar(_inventory, _selected_slot)
	_update_equipped_weapon()
	_save_game()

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
	var daylight := clampf(sin(phase - PI * 0.5) * 0.5 + 0.5, 0.08, 1.0)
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

func _on_performance_settings_changed(view_distance_chunks: int, generation_budget_ms: float, mesh_budget_ms: float, entity_distance: float) -> void:
	if world != null and is_instance_valid(world):
		world.set_view_distance_chunks(view_distance_chunks)
		world.set_generation_budget_ms(generation_budget_ms)
		world.set_mesh_budget_ms(mesh_budget_ms)
	_entity_simulation_distance = clampf(entity_distance, 16.0, HOSTILE_DESPAWN_RADIUS)
	_update_entity_simulation()

func _update_entity_simulation() -> void:
	_active_entity_count = 0
	_total_entity_count = 0
	if player == null or not is_instance_valid(player):
		return
	var player_position: Vector3 = player.global_position
	for enemy in _hostile_enemies.values():
		if enemy == null or not is_instance_valid(enemy):
			continue
		_total_entity_count += 1
		var distance := Vector2(enemy.global_position.x - player_position.x, enemy.global_position.z - player_position.z).length()
		var active := distance <= _entity_simulation_distance
		if enemy.is_physics_processing() != active or enemy.visible != active:
			enemy.set_simulation_active(active)
		if active and enemy.is_physics_processing():
			_active_entity_count += 1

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
