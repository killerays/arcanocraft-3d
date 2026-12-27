extends CanvasLayer

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const JoystickScript = preload("res://scripts/touch_joystick.gd")

signal new_world_requested(seed_text: String)
signal continue_requested
signal resume_requested
signal save_requested
signal return_to_title_requested
signal inventory_requested
signal pause_requested
signal block_action_requested(action: String)
signal movement_changed(value: Vector2)
signal hotbar_selected(slot: int)
signal craft_requested(recipe: String)
signal inventory_slot_pressed(slot: int)
signal container_slot_pressed(slot: int)
signal inventory_closed
signal respawn_requested
signal bestiary_close_requested
signal performance_settings_changed(view_distance_chunks: int, generation_budget_ms: float, mesh_budget_ms: float, entity_distance: float)

var _root: Control
var _game_hud: Control
var _status_label: Label
var _hotbar_buttons: Array[Button] = []
var _rotation_button: Button
var _inventory_overlay: Control
var _inventory_buttons: Array[Button] = []
var _container_buttons: Array[Button] = []
var _container_section: VBoxContainer
var _container_title_label: Label
var _inventory_title_label: Label
var _inventory_subtitle_label: Label
var _recipe_title_label: Label
var _recipe_grid: GridContainer
var _recipe_buttons: Dictionary = {}
var _selected_slot := 0
var _menu_overlay: Control
var _inventory_open := false
var _bestiary_overlay: Control
var _bestiary_open := false
var _bestiary_data: Dictionary = {}
var _is_mobile := false
var _game_icon: Texture2D
var _health_label: Label
var _health_bar: ProgressBar
var _target_panel: PanelContainer
var _target_label: Label
var _target_bar: ProgressBar
var _combat_notice: Label
var _combat_notice_timer := 0.0
var _performance_panel: PanelContainer
var _performance_stats_label: Label
var _performance_button: Button
var _performance_sliders: Dictionary = {}
var _performance_value_labels: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_is_mobile = OS.has_feature("mobile")
	var icon_image := Image.new()
	var icon_data := FileAccess.get_file_as_bytes("res://assets/icon.png")
	if icon_image.load_png_from_buffer(icon_data) == OK:
		_game_icon = ImageTexture.create_from_image(icon_image)
	_root = Control.new()
	_root.name = "Interface"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_game_hud()

func _process(delta: float) -> void:
	if _combat_notice_timer > 0.0:
		_combat_notice_timer -= delta
		if _combat_notice_timer <= 0.0 and _combat_notice != null:
			_combat_notice.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if _bestiary_open and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		bestiary_close_requested.emit()
		get_viewport().set_input_as_handled()

func show_start_menu(can_continue: bool) -> void:
	_inventory_open = false
	if _bestiary_overlay != null and is_instance_valid(_bestiary_overlay):
		_bestiary_overlay.queue_free()
	_bestiary_overlay = null
	_bestiary_open = false
	if _inventory_overlay != null:
		_inventory_overlay.visible = false
	_game_hud.visible = false
	_remove_menu()
	var overlay := _make_overlay("StartMenu")
	_menu_overlay = overlay
	var card := _make_card(overlay, 0.08, 0.035, 0.92, 0.965)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(scroll)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5 if _is_mobile else 10)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)
	var icon := TextureRect.new()
	icon.texture = _game_icon
	var icon_size := 62.0 if _is_mobile else 88.0
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(icon)
	var title := _label("ARCANOCRAFT", 24 if _is_mobile else 28, Color(0.98, 0.91, 0.69))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var subtitle := _label("SUPERVIVENCIA VOXEL · GODOT 4", 13, Color(0.73, 0.86, 0.78))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)
	var seed_input := LineEdit.new()
	seed_input.placeholder_text = "Semilla opcional (vacío = aleatoria)"
	seed_input.custom_minimum_size.y = 44 if _is_mobile else 48
	seed_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(seed_input)
	var new_button := _button("Crear mundo", 48 if _is_mobile else 52)
	new_button.pressed.connect(func() -> void: new_world_requested.emit(seed_input.text))
	column.add_child(new_button)
	var continue_button := _button("Continuar partida", 44 if _is_mobile else 48)
	continue_button.disabled = not can_continue
	continue_button.pressed.connect(func() -> void: continue_requested.emit())
	column.add_child(continue_button)
	var footer := _label("WASD / ratón en escritorio · joystick y gestos táctiles en móvil", 12, Color(0.69, 0.79, 0.73))
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(footer)
	new_button.grab_focus()

func show_loading(progress: float = 0.0) -> void:
	_game_hud.visible = false
	_remove_menu()
	var overlay := _make_overlay("Loading")
	_menu_overlay = overlay
	var card := _make_card(overlay, 0.12, 0.40, 0.88, 0.60)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	card.add_child(column)
	var title := _label("Preparando el mundo…", 22, Color(0.98, 0.91, 0.69))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var bar := ProgressBar.new()
	bar.name = "Progress"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = clampf(progress, 0.0, 1.0)
	bar.custom_minimum_size.y = 20
	column.add_child(bar)

func set_loading_progress(progress: float) -> void:
	if _menu_overlay == null:
		return
	var bar := _menu_overlay.find_child("Progress", true, false) as ProgressBar
	if bar != null:
		bar.value = clampf(progress, 0.0, 1.0)

func show_pause_menu() -> void:
	_inventory_open = false
	_game_hud.visible = false
	_remove_menu()
	var overlay := _make_overlay("PauseMenu")
	_menu_overlay = overlay
	var card := _make_card(overlay, 0.12, 0.17, 0.88, 0.83)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7 if _is_mobile else 12)
	card.add_child(column)
	var title := _label("PAUSA", 24 if _is_mobile else 27, Color(0.98, 0.91, 0.69))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var resume_button := _button("Reanudar", 46 if _is_mobile else 50)
	resume_button.pressed.connect(func() -> void: resume_requested.emit())
	column.add_child(resume_button)
	var save_button := _button("Guardar mundo", 44 if _is_mobile else 48)
	save_button.pressed.connect(func() -> void: save_requested.emit())
	column.add_child(save_button)
	var title_button := _button("Volver al menú", 44 if _is_mobile else 46)
	title_button.pressed.connect(func() -> void: return_to_title_requested.emit())
	column.add_child(title_button)
	resume_button.grab_focus()

func show_defeat_menu() -> void:
	if _inventory_open:
		close_inventory()
	_game_hud.visible = false
	_remove_menu()
	var overlay := _make_overlay("DefeatMenu")
	_menu_overlay = overlay
	var card := _make_card(overlay, 0.10, 0.30, 0.90, 0.70)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	var title := _label("HAS CAÍDO", 28, Color(1.0, 0.66, 0.48))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var detail := _label("Conservas tu inventario. Reaparecerás en el punto inicial.", 15, Color(0.83, 0.88, 0.80))
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(detail)
	var respawn_button := _button("Reaparecer", 50)
	respawn_button.pressed.connect(func() -> void: respawn_requested.emit())
	column.add_child(respawn_button)
	respawn_button.grab_focus()

func open_bestiary(entries: Dictionary) -> void:
	_bestiary_data = entries.duplicate(true)
	_bestiary_open = true
	_game_hud.visible = false
	if _bestiary_overlay != null and is_instance_valid(_bestiary_overlay):
		_bestiary_overlay.queue_free()
	_bestiary_overlay = _make_overlay("BestiaryOverlay")
	var card := _make_card(_bestiary_overlay, 0.06, 0.08, 0.94, 0.92)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	card.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	var title := _label("BESTIARIO", 23, Color(0.98, 0.91, 0.69))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close_button := _button("Cerrar", 42)
	close_button.custom_minimum_size.x = 84
	close_button.pressed.connect(func() -> void: bestiary_close_requested.emit())
	heading.add_child(close_button)
	var intro := _label("Las criaturas aparecen en zonas concretas. Observa su señal de ataque y aprovecha la pausa para contraatacar.", 14, Color(0.73, 0.86, 0.78))
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(intro)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var entries_column := VBoxContainer.new()
	entries_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entries_column.add_theme_constant_override("separation", 12)
	scroll.add_child(entries_column)
	_add_bestiary_entry(entries_column, "cave_stalker", "ACECHADOR", "Acecha al verte y se detiene para preparar un golpe. Debilítalo con la espada o el hechizo.")
	_add_bestiary_entry(entries_column, "crystal_guardian", "GUARDIÁN DE CRISTAL", "Protege el santuario de piedra. Su golpe hace mucho daño; aléjate cuando aparezca «!».")

func _add_bestiary_entry(parent: VBoxContainer, enemy_type: String, title_text: String, description: String) -> void:
	var record: Dictionary = _bestiary_data.get(enemy_type, {})
	var seen := bool(record.get("seen", false))
	var defeated_count := int(record.get("defeated", 0))
	var entry := PanelContainer.new()
	entry.add_theme_stylebox_override("panel", _panel_style())
	parent.add_child(entry)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	entry.add_child(content)
	var title := _label(title_text if seen else "???", 18, Color(0.98, 0.91, 0.69))
	content.add_child(title)
	var detail := _label("Avistamientos: conocido · Derrotas: %d\n%s" % [defeated_count, description] if seen else "Aún no has descubierto esta criatura.", 14, Color(0.83, 0.88, 0.80))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(detail)

func close_bestiary() -> void:
	if _bestiary_overlay != null and is_instance_valid(_bestiary_overlay):
		_bestiary_overlay.queue_free()
	_bestiary_overlay = null
	_bestiary_open = false
	_game_hud.visible = true

func is_bestiary_open() -> bool:
	return _bestiary_open

func close_menu() -> void:
	_remove_menu()
	_game_hud.visible = true

func open_inventory(items: Array, selected_slot: int, recipes: Array, recipe_state: Dictionary, container_items: Array = [], container_title: String = "", screen_title: String = "INVENTARIO") -> void:
	_selected_slot = selected_slot
	if _inventory_overlay == null:
		_build_inventory_overlay()
	_inventory_overlay.visible = true
	_inventory_open = true
	_game_hud.visible = false
	_refresh_inventory(items, recipes, recipe_state, container_items, container_title, screen_title)
	if not _inventory_buttons.is_empty():
		_inventory_buttons[mini(_selected_slot, _inventory_buttons.size() - 1)].grab_focus()

func close_inventory() -> void:
	if not _inventory_open:
		return
	if _inventory_overlay != null:
		_inventory_overlay.visible = false
	_inventory_open = false
	_game_hud.visible = true
	inventory_closed.emit()

func is_inventory_open() -> bool:
	return _inventory_open

func update_status(biome: String, weather: String, hour: float, position: Vector3) -> void:
	if _status_label == null:
		return
	var time_text := "%02d:%02d" % [int(hour) % 24, int(fmod(hour * 60.0, 60.0))]
	_status_label.text = "%s  ·  %s\n%s   X %d  Y %d  Z %d" % [biome.capitalize(), weather, time_text, roundi(position.x), roundi(position.y), roundi(position.z)]

func update_combat(health: int, maximum: int) -> void:
	if _health_bar == null:
		return
	var safe_maximum := maxi(maximum, 1)
	_health_bar.max_value = safe_maximum
	_health_bar.value = clampi(health, 0, safe_maximum)
	_health_label.text = "SALUD  %d / %d" % [maxi(health, 0), safe_maximum]
	var health_ratio := float(health) / float(safe_maximum)
	_health_bar.modulate = Color(0.35, 0.82, 0.48) if health_ratio > 0.55 else (Color(0.96, 0.72, 0.24) if health_ratio > 0.25 else Color(0.94, 0.32, 0.24))

func update_target(status: Dictionary = {}) -> void:
	if _target_panel == null:
		return
	_target_panel.visible = not status.is_empty()
	if status.is_empty():
		return
	var enemy_type := str(status.get("type", ""))
	var enemy_name := "Guardián de cristal" if enemy_type == "crystal_guardian" else "Acechador"
	var health := int(status.get("health", 0))
	var maximum := maxi(int(status.get("maximum", 1)), 1)
	_target_label.text = "%s  %d / %d" % [enemy_name, health, maximum]
	_target_bar.max_value = maximum
	_target_bar.value = clampi(health, 0, maximum)

func show_combat_notice(text: String) -> void:
	if _combat_notice == null:
		return
	_combat_notice.text = text
	_combat_notice.visible = not text.is_empty()
	_combat_notice_timer = 2.3

func toggle_performance_panel() -> void:
	if _performance_panel == null:
		return
	_performance_panel.visible = not _performance_panel.visible
	_performance_button.text = "Cerrar" if _performance_panel.visible else "FPS"

func is_performance_panel_visible() -> bool:
	return _performance_panel != null and _performance_panel.visible

func update_performance(stats: Dictionary, fps: int, frame_ms: float, peak_frame_ms: float, active_entities: int, total_entities: int, entity_distance: float) -> void:
	if not is_performance_panel_visible() or _performance_stats_label == null:
		return
	var mesh_status := "%d" % int(stats.get("mesh_queue", 0))
	if bool(stats.get("mesh_active", false)):
		mesh_status += "+1"
	_performance_stats_label.text = "FPS %d · %.1f ms (pico %.1f)\nChunks %d/%d · R%d · gen cola %d\nGen %.2f/%.1f ms · %d/%d columnas\nChunk CPU últ %.1f · prom %.1f · máx %.1f ms\nChunk wall últ %.0f · prom %.0f ms\nMalla %.2f/%.1f ms · %d celdas · cola %s\nEntidades %d/%d activas · radio %.0f m" % [
		fps,
		frame_ms,
		peak_frame_ms,
		int(stats.get("loaded_chunks", 0)),
		int(stats.get("mesh_ready_chunks", 0)),
		int(stats.get("view_distance_chunks", 0)),
		int(stats.get("generation_queue", 0)),
		float(stats.get("generation_ms_last_frame", 0.0)),
		float(stats.get("generation_budget_ms", 0.0)),
		int(stats.get("generation_columns_last_frame", 0)),
		int(stats.get("generation_columns_budget", 0)),
		float(stats.get("last_chunk_generation_cpu_ms", 0.0)),
		float(stats.get("average_chunk_generation_cpu_ms", 0.0)),
		float(stats.get("max_chunk_generation_cpu_ms", 0.0)),
		float(stats.get("last_chunk_generation_wall_ms", 0.0)),
		float(stats.get("average_chunk_generation_wall_ms", 0.0)),
		float(stats.get("mesh_ms_last_frame", 0.0)),
		float(stats.get("mesh_budget_ms", 0.0)),
		int(stats.get("mesh_cells_last_frame", 0)),
		mesh_status,
		active_entities,
		total_entities,
		entity_distance
	]

func update_hotbar(items: Array, selected_slot: int) -> void:
	_selected_slot = selected_slot
	for index in range(_hotbar_buttons.size()):
		var item: Dictionary = items[index] if index < items.size() else {"id": 0, "count": 0}
		var item_id := int(item.get("id", 0))
		var count := int(item.get("count", 0))
		var item_name := BlockCatalog.short_name(item_id)
		if _is_mobile and item_name.length() > 4:
			item_name = item_name.left(4)
		var label := "—" if count <= 0 else "%s\n%d" % [item_name, count]
		_hotbar_buttons[index].text = label
		_hotbar_buttons[index].add_theme_stylebox_override("normal", _button_style(index == selected_slot))
		_hotbar_buttons[index].add_theme_stylebox_override("hover", _button_style(index == selected_slot, true))
		_hotbar_buttons[index].add_theme_stylebox_override("pressed", _button_style(true, true))

func set_placement_rotation(rotation: int, can_rotate: bool) -> void:
	if _rotation_button == null:
		return
	var directions := ["N", "E", "S", "O"]
	_rotation_button.text = "Girar\n%s" % directions[posmod(rotation, 4)]
	_rotation_button.disabled = not can_rotate

func _build_game_hud() -> void:
	_game_hud = Control.new()
	_game_hud.name = "GameHUD"
	_game_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_game_hud)
	var status_panel := PanelContainer.new()
	status_panel.anchor_left = 0.0
	status_panel.anchor_top = 0.0
	status_panel.anchor_right = 0.0
	status_panel.anchor_bottom = 0.0
	status_panel.offset_left = 12
	status_panel.offset_top = 28
	status_panel.offset_right = 250
	status_panel.offset_bottom = 92
	status_panel.add_theme_stylebox_override("panel", _panel_style())
	_game_hud.add_child(status_panel)
	_status_label = _label("Pradera · Despejado\n12:00   X 0  Y 0  Z 0", 14, Color(0.96, 0.94, 0.84))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	status_panel.add_child(_status_label)
	var health_panel := PanelContainer.new()
	health_panel.anchor_left = 0.0
	health_panel.anchor_top = 0.0
	health_panel.anchor_right = 0.0
	health_panel.anchor_bottom = 0.0
	health_panel.offset_left = 12
	health_panel.offset_top = 100
	health_panel.offset_right = 250
	health_panel.offset_bottom = 150
	health_panel.add_theme_stylebox_override("panel", _panel_style())
	_game_hud.add_child(health_panel)
	var health_column := VBoxContainer.new()
	health_column.add_theme_constant_override("separation", 2)
	health_panel.add_child(health_column)
	_health_label = _label("SALUD  100 / 100", 12, Color(0.96, 0.94, 0.84))
	health_column.add_child(_health_label)
	_health_bar = ProgressBar.new()
	_health_bar.min_value = 0
	_health_bar.max_value = 100
	_health_bar.value = 100
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size.y = 12
	health_column.add_child(_health_bar)
	_target_panel = PanelContainer.new()
	_target_panel.anchor_left = 0.0
	_target_panel.anchor_top = 0.0
	_target_panel.anchor_right = 0.0
	_target_panel.anchor_bottom = 0.0
	_target_panel.offset_left = 12
	_target_panel.offset_top = 158
	_target_panel.offset_right = 250
	_target_panel.offset_bottom = 204
	_target_panel.add_theme_stylebox_override("panel", _panel_style())
	_target_panel.visible = false
	_game_hud.add_child(_target_panel)
	var target_column := VBoxContainer.new()
	target_column.add_theme_constant_override("separation", 2)
	_target_panel.add_child(target_column)
	_target_label = _label("Acechador  56 / 56", 12, Color(0.96, 0.94, 0.84))
	target_column.add_child(_target_label)
	_target_bar = ProgressBar.new()
	_target_bar.max_value = 100
	_target_bar.show_percentage = false
	_target_bar.custom_minimum_size.y = 10
	target_column.add_child(_target_bar)
	_performance_button = _button("FPS", 36)
	_performance_button.anchor_left = 0.0
	_performance_button.anchor_top = 0.0
	_performance_button.anchor_right = 0.0
	_performance_button.anchor_bottom = 0.0
	_performance_button.offset_left = 12
	_performance_button.offset_top = 210
	_performance_button.offset_right = 70
	_performance_button.offset_bottom = 246
	_performance_button.add_theme_font_size_override("font_size", 12)
	_performance_button.pressed.connect(toggle_performance_panel)
	_game_hud.add_child(_performance_button)
	_combat_notice = _label("", 18, Color(1.0, 0.80, 0.40))
	_combat_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combat_notice.anchor_left = 0.5
	_combat_notice.anchor_top = 0.10
	_combat_notice.anchor_right = 0.5
	_combat_notice.anchor_bottom = 0.10
	_combat_notice.offset_left = -220
	_combat_notice.offset_top = 0
	_combat_notice.offset_right = 220
	_combat_notice.offset_bottom = 34
	_combat_notice.visible = false
	_combat_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_hud.add_child(_combat_notice)
	var top_buttons := HBoxContainer.new()
	top_buttons.anchor_left = 1.0
	top_buttons.anchor_top = 0.0
	top_buttons.anchor_right = 1.0
	top_buttons.anchor_bottom = 0.0
	top_buttons.offset_left = -266 if not _is_mobile else -202
	top_buttons.offset_top = 26
	top_buttons.offset_right = -12
	top_buttons.offset_bottom = 78
	top_buttons.add_theme_constant_override("separation", 8)
	_game_hud.add_child(top_buttons)
	var inventory_button := _button("Bolsa", 48)
	inventory_button.custom_minimum_size.x = 58
	inventory_button.add_theme_font_size_override("font_size", 12)
	inventory_button.pressed.connect(func() -> void: inventory_requested.emit())
	top_buttons.add_child(inventory_button)
	var save_button := _button("Guardar", 48)
	save_button.custom_minimum_size.x = 58
	save_button.add_theme_font_size_override("font_size", 12)
	save_button.pressed.connect(func() -> void: save_requested.emit())
	top_buttons.add_child(save_button)
	var pause_button := _button("Pausa", 48)
	pause_button.custom_minimum_size.x = 58
	pause_button.add_theme_font_size_override("font_size", 12)
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	top_buttons.add_child(pause_button)
	if not _is_mobile:
		var bestiary_button := _button("Bestiario", 48)
		bestiary_button.custom_minimum_size.x = 58
		bestiary_button.add_theme_font_size_override("font_size", 11)
		bestiary_button.pressed.connect(func() -> void: block_action_requested.emit("bestiary"))
		top_buttons.add_child(bestiary_button)
	var crosshair := _label("+", 30, Color(1.0, 1.0, 0.93))
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -14
	crosshair.offset_top = -20
	crosshair.offset_right = 14
	crosshair.offset_bottom = 20
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_hud.add_child(crosshair)
	var joystick := Control.new()
	joystick.name = "TouchJoystick"
	joystick.set_script(JoystickScript)
	joystick.anchor_left = 0.0
	joystick.anchor_top = 1.0
	joystick.anchor_right = 0.0
	joystick.anchor_bottom = 1.0
	joystick.offset_left = 16
	joystick.offset_top = -210
	joystick.offset_right = 148
	joystick.offset_bottom = -78
	joystick.visible = _is_mobile
	joystick.connect("value_changed", func(value: Vector2) -> void: movement_changed.emit(value))
	_game_hud.add_child(joystick)
	var actions := GridContainer.new()
	actions.name = "TouchActions"
	actions.columns = 2
	actions.anchor_left = 1.0
	actions.anchor_top = 1.0
	actions.anchor_right = 1.0
	actions.anchor_bottom = 1.0
	actions.offset_left = -150
	actions.offset_top = -324
	actions.offset_right = -12
	actions.offset_bottom = -78
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 8)
	actions.visible = _is_mobile
	_game_hud.add_child(actions)
	var mine_button := _button("Minar", 54)
	mine_button.custom_minimum_size = Vector2(66, 54)
	mine_button.pressed.connect(func() -> void: block_action_requested.emit("mine"))
	actions.add_child(mine_button)
	var place_button := _button("Usar/Poner", 54)
	place_button.custom_minimum_size = Vector2(66, 54)
	place_button.pressed.connect(func() -> void: block_action_requested.emit("place"))
	actions.add_child(place_button)
	_rotation_button = _button("Girar\nN", 54)
	_rotation_button.custom_minimum_size = Vector2(66, 54)
	_rotation_button.pressed.connect(func() -> void: block_action_requested.emit("rotate"))
	actions.add_child(_rotation_button)
	var jump_button := _button("Saltar", 54)
	jump_button.custom_minimum_size = Vector2(66, 54)
	jump_button.pressed.connect(func() -> void: block_action_requested.emit("jump"))
	actions.add_child(jump_button)
	var inventory_action := _button("Bolsa", 54)
	inventory_action.custom_minimum_size = Vector2(66, 54)
	inventory_action.pressed.connect(func() -> void: inventory_requested.emit())
	actions.add_child(inventory_action)
	var attack_button := _button("Golpe", 54)
	attack_button.custom_minimum_size = Vector2(66, 54)
	attack_button.pressed.connect(func() -> void: block_action_requested.emit("attack"))
	actions.add_child(attack_button)
	var spell_button := _button("Hechizo", 54)
	spell_button.custom_minimum_size = Vector2(66, 54)
	spell_button.pressed.connect(func() -> void: block_action_requested.emit("spell"))
	actions.add_child(spell_button)
	var bestiary_action := _button("Bestiario", 54)
	bestiary_action.custom_minimum_size = Vector2(66, 54)
	bestiary_action.add_theme_font_size_override("font_size", 11)
	bestiary_action.pressed.connect(func() -> void: block_action_requested.emit("bestiary"))
	actions.add_child(bestiary_action)
	var hotbar := HBoxContainer.new()
	hotbar.name = "Hotbar"
	hotbar.anchor_left = 0.02 if _is_mobile else 0.5
	hotbar.anchor_top = 1.0
	hotbar.anchor_right = 0.98 if _is_mobile else 0.5
	hotbar.anchor_bottom = 1.0
	hotbar.offset_left = 0.0 if _is_mobile else -310.0
	hotbar.offset_top = -68
	hotbar.offset_right = 0.0 if _is_mobile else 310.0
	hotbar.offset_bottom = -10
	hotbar.add_theme_constant_override("separation", 5)
	_game_hud.add_child(hotbar)
	for index in range(9):
		var slot := _button("—", 54)
		slot.custom_minimum_size = Vector2(0, 54)
		slot.add_theme_font_size_override("font_size", 9 if _is_mobile else 12)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_on_hotbar_pressed.bind(index))
		hotbar.add_child(slot)
		_hotbar_buttons.append(slot)
	var hint := _label("WASD mover · ratón mirar · clic izq. minar · clic der. usar/colocar · E usar · R girar · Espacio saltar · I inventario · F espada · G hechizo · B bestiario · 1-9 barra", 12, Color(0.96, 0.94, 0.84))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.anchor_left = 0.5
	hint.anchor_top = 1.0
	hint.anchor_right = 0.5
	hint.anchor_bottom = 1.0
	hint.offset_left = -330
	hint.offset_top = -102
	hint.offset_right = 330
	hint.offset_bottom = -72
	hint.visible = not _is_mobile
	_game_hud.add_child(hint)
	_build_performance_panel()

func _build_performance_panel() -> void:
	_performance_panel = PanelContainer.new()
	_performance_panel.name = "PerformanceDiagnostics"
	_performance_panel.anchor_left = 0.0
	_performance_panel.anchor_top = 0.0
	_performance_panel.anchor_right = 0.0
	_performance_panel.anchor_bottom = 0.0
	_performance_panel.offset_left = 12
	_performance_panel.offset_top = 252
	_performance_panel.offset_right = 330
	_performance_panel.offset_bottom = 570
	_performance_panel.custom_minimum_size.x = 300
	_performance_panel.visible = false
	_performance_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_performance_panel.add_theme_stylebox_override("panel", _panel_style(true))
	_game_hud.add_child(_performance_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	_performance_panel.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	var title := _label("DIAGNÓSTICO", 14, Color(0.98, 0.91, 0.69))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close_button := _button("Cerrar", 32)
	close_button.custom_minimum_size.x = 66
	close_button.add_theme_font_size_override("font_size", 11)
	close_button.pressed.connect(toggle_performance_panel)
	heading.add_child(close_button)
	_performance_stats_label = _label("Midiendo rendimiento…", 11, Color(0.90, 0.94, 0.86))
	_performance_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_performance_stats_label)
	_add_performance_slider(column, "view_distance", "Chunks", 1.0, 4.0, 1.0, 2.0)
	_add_performance_slider(column, "generation_budget", "Generación", 0.5, 4.0, 0.25, 2.0)
	_add_performance_slider(column, "mesh_budget", "Malla", 0.5, 4.0, 0.25, 2.0)
	_add_performance_slider(column, "entity_distance", "Entidades", 16.0, 52.0, 4.0, 36.0)

func _add_performance_slider(parent: VBoxContainer, key: String, label_text: String, minimum: float, maximum: float, step: float, initial_value: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)
	var title := _label(label_text, 11, Color(0.83, 0.89, 0.80))
	title.custom_minimum_size.x = 78
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = initial_value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.y = 24
	slider.value_changed.connect(_on_performance_slider_changed)
	row.add_child(slider)
	var value_label := _label("", 10, Color(0.98, 0.91, 0.69))
	value_label.custom_minimum_size.x = 46
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(value_label)
	_performance_sliders[key] = slider
	_performance_value_labels[key] = value_label
	_update_performance_value_label(key, initial_value)

func _update_performance_value_label(key: String, value: float) -> void:
	if not _performance_value_labels.has(key):
		return
	var value_label: Label = _performance_value_labels[key]
	if key == "view_distance":
		value_label.text = "%d" % roundi(value)
	elif key == "entity_distance":
		value_label.text = "%d m" % roundi(value)
	else:
		value_label.text = "%.2f ms" % value

func _on_performance_slider_changed(_value: float) -> void:
	for key in _performance_sliders:
		var slider: HSlider = _performance_sliders[key]
		_update_performance_value_label(str(key), slider.value)
	var view_distance: HSlider = _performance_sliders["view_distance"]
	var generation_budget: HSlider = _performance_sliders["generation_budget"]
	var mesh_budget: HSlider = _performance_sliders["mesh_budget"]
	var entity_distance: HSlider = _performance_sliders["entity_distance"]
	performance_settings_changed.emit(roundi(view_distance.value), generation_budget.value, mesh_budget.value, entity_distance.value)

func _build_inventory_overlay() -> void:
	_inventory_overlay = _make_overlay("InventoryOverlay")
	_inventory_overlay.visible = false
	var panel := PanelContainer.new()
	panel.anchor_left = 0.035
	panel.anchor_top = 0.055
	panel.anchor_right = 0.965
	panel.anchor_bottom = 0.945
	panel.add_theme_stylebox_override("panel", _panel_style(true))
	_inventory_overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5 if _is_mobile else 8)
	panel.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	_inventory_title_label = _label("INVENTARIO", 22, Color(0.98, 0.91, 0.69))
	_inventory_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_inventory_title_label)
	var close_button := _button("Cerrar", 42)
	close_button.custom_minimum_size.x = 84
	close_button.pressed.connect(func() -> void: close_inventory())
	heading.add_child(close_button)
	_inventory_subtitle_label = _label("Elige una casilla para intercambiarla con la ranura seleccionada.", 13, Color(0.73, 0.86, 0.78))
	column.add_child(_inventory_subtitle_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 7)
	scroll.add_child(content)
	var inventory_label := _label("MOCHILA", 16, Color(0.98, 0.91, 0.69))
	content.add_child(inventory_label)
	var inventory_grid := GridContainer.new()
	inventory_grid.columns = 6 if _is_mobile else 6
	inventory_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inventory_grid.add_theme_constant_override("h_separation", 7)
	inventory_grid.add_theme_constant_override("v_separation", 7)
	content.add_child(inventory_grid)
	for index in range(36):
		var slot_height := 44.0 if _is_mobile else 58.0
		var slot := _button("—", slot_height)
		slot.custom_minimum_size = Vector2(0, slot_height)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_on_inventory_slot_pressed.bind(index))
		inventory_grid.add_child(slot)
		_inventory_buttons.append(slot)
	_container_section = VBoxContainer.new()
	_container_section.add_theme_constant_override("separation", 6)
	_container_section.visible = false
	content.add_child(_container_section)
	_container_title_label = _label("CONTENEDOR", 16, Color(0.98, 0.91, 0.69))
	_container_section.add_child(_container_title_label)
	var container_grid := GridContainer.new()
	container_grid.columns = 6 if _is_mobile else 6
	container_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container_grid.add_theme_constant_override("h_separation", 7)
	container_grid.add_theme_constant_override("v_separation", 7)
	_container_section.add_child(container_grid)
	for index in range(36):
		var slot_height := 44.0 if _is_mobile else 58.0
		var slot := _button("—", slot_height)
		slot.custom_minimum_size = Vector2(0, slot_height)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_on_container_slot_pressed.bind(index))
		container_grid.add_child(slot)
		_container_buttons.append(slot)
	_recipe_title_label = _label("RECETAS", 16, Color(0.98, 0.91, 0.69))
	content.add_child(_recipe_title_label)
	_recipe_grid = GridContainer.new()
	_recipe_grid.columns = 2 if _is_mobile else 3
	_recipe_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_grid.add_theme_constant_override("h_separation", 8)
	_recipe_grid.add_theme_constant_override("v_separation", 8)
	content.add_child(_recipe_grid)
	_recipe_buttons.clear()

func _refresh_inventory(items: Array, recipes: Array, recipe_state: Dictionary, container_items: Array, container_title: String, screen_title: String) -> void:
	_inventory_title_label.text = screen_title
	_inventory_subtitle_label.text = "Toca una pila para moverla entre el cofre y la mochila." if not container_title.is_empty() else "Elige una casilla para intercambiarla con la ranura seleccionada."
	for index in range(_inventory_buttons.size()):
		var has_slot := index < items.size()
		_inventory_buttons[index].visible = has_slot
		var item: Dictionary = items[index] if has_slot else {"id": 0, "count": 0}
		var item_id := int(item.get("id", 0))
		var count := int(item.get("count", 0))
		_inventory_buttons[index].text = "%02d  %s\n× %d" % [index + 1, "Vacío" if count <= 0 else BlockCatalog.display_name(item_id), count]
		_inventory_buttons[index].add_theme_stylebox_override("normal", _button_style(index == _selected_slot))
	_container_section.visible = not container_title.is_empty()
	_container_title_label.text = container_title
	for index in range(_container_buttons.size()):
		var has_slot := index < container_items.size()
		_container_buttons[index].visible = has_slot
		var item: Dictionary = container_items[index] if has_slot else {"id": 0, "count": 0}
		var item_id := int(item.get("id", 0))
		var count := int(item.get("count", 0))
		_container_buttons[index].text = "%02d  %s\n× %d" % [index + 1, "Vacío" if count <= 0 else BlockCatalog.display_name(item_id), count]
	_sync_recipe_buttons(recipes, recipe_state)

func _sync_recipe_buttons(recipes: Array, recipe_state: Dictionary) -> void:
	var active_ids: Dictionary = {}
	for recipe_value in recipes:
		if not recipe_value is Dictionary:
			continue
		var recipe: Dictionary = recipe_value
		var recipe_id := str(recipe.get("id", ""))
		if recipe_id.is_empty():
			continue
		active_ids[recipe_id] = true
		var recipe_button: Button
		if _recipe_buttons.has(recipe_id):
			recipe_button = _recipe_buttons[recipe_id]
		else:
			recipe_button = _button("", 48.0 if _is_mobile else 58.0)
			recipe_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			recipe_button.add_theme_font_size_override("font_size", 12 if _is_mobile else 14)
			recipe_button.pressed.connect(_on_recipe_button_pressed.bind(recipe_id))
			_recipe_grid.add_child(recipe_button)
			_recipe_buttons[recipe_id] = recipe_button
		recipe_button.text = _recipe_button_text(recipe)
		recipe_button.disabled = not bool(recipe_state.get(recipe_id, false))
		recipe_button.visible = true
	for recipe_id in _recipe_buttons.keys():
		if not active_ids.has(recipe_id):
			_recipe_buttons[recipe_id].visible = false
	_recipe_title_label.visible = not recipes.is_empty()

func _recipe_button_text(recipe: Dictionary) -> String:
	var output: Dictionary = recipe.get("output", {})
	var output_name := BlockCatalog.display_name(int(output.get("item_id", BlockCatalog.AIR)))
	var ingredient_labels := PackedStringArray()
	for ingredient in recipe.get("ingredients", []):
		var ingredient_name := BlockCatalog.display_name(int(ingredient.get("item_id", BlockCatalog.AIR)))
		ingredient_labels.append("%d %s" % [int(ingredient.get("count", 0)), ingredient_name.to_lower()])
	return "%s ×%d\n%s" % [output_name, int(output.get("count", 0)), " + ".join(ingredient_labels)]

func _on_recipe_button_pressed(recipe_id: String) -> void:
	craft_requested.emit(recipe_id)

func _make_overlay(node_name: String) -> Control:
	var overlay := Control.new()
	overlay.name = node_name
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.015, 0.045, 0.04, 0.84)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(veil)
	_root.add_child(overlay)
	return overlay

func _make_card(parent: Control, left: float, top: float, right: float, bottom: float) -> PanelContainer:
	var card := PanelContainer.new()
	card.anchor_left = left
	card.anchor_top = top
	card.anchor_right = right
	card.anchor_bottom = bottom
	card.add_theme_stylebox_override("panel", _panel_style(true))
	parent.add_child(card)
	return card

func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.01, 0.03, 0.03, 0.9))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	return label

func _button(text: String, height: float) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, height)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", Color(0.98, 0.96, 0.86))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.77))
	button.add_theme_stylebox_override("normal", _button_style(false))
	button.add_theme_stylebox_override("hover", _button_style(false, true))
	button.add_theme_stylebox_override("pressed", _button_style(true, true))
	button.add_theme_stylebox_override("focus", _button_style(true))
	return button

func _panel_style(large: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.15, 0.12, 0.97)
	style.border_color = Color(0.83, 0.72, 0.40, 0.95)
	style.set_border_width_all(2 if large else 1)
	style.set_corner_radius_all(16 if large else 11)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

func _button_style(selected: bool, hovered: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.17, 0.40, 0.30, 0.98) if selected else Color(0.07, 0.25, 0.20, 0.96)
	if hovered:
		style.bg_color = style.bg_color.lightened(0.12)
	style.border_color = Color(0.98, 0.86, 0.53, 0.95) if selected else Color(0.56, 0.72, 0.55, 0.82)
	style.set_border_width_all(2 if selected else 1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	return style

func _on_hotbar_pressed(slot: int) -> void:
	hotbar_selected.emit(slot)

func _on_inventory_slot_pressed(slot: int) -> void:
	inventory_slot_pressed.emit(slot)

func _on_container_slot_pressed(slot: int) -> void:
	container_slot_pressed.emit(slot)

func _remove_menu() -> void:
	if _menu_overlay != null and is_instance_valid(_menu_overlay):
		_menu_overlay.queue_free()
	_menu_overlay = null
