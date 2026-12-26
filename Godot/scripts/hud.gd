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

var _root: Control
var _game_hud: Control
var _status_label: Label
var _hotbar_buttons: Array[Button] = []
var _inventory_overlay: Control
var _inventory_buttons: Array[Button] = []
var _recipe_buttons: Dictionary = {}
var _selected_slot := 0
var _menu_overlay: Control
var _inventory_open := false
var _is_mobile := false
var _game_icon: Texture2D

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

func show_start_menu(can_continue: bool) -> void:
	_inventory_open = false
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

func close_menu() -> void:
	_remove_menu()
	_game_hud.visible = true

func open_inventory(items: Array, selected_slot: int, recipe_state: Dictionary) -> void:
	_selected_slot = selected_slot
	if _inventory_overlay == null:
		_build_inventory_overlay()
	_inventory_overlay.visible = true
	_inventory_open = true
	_game_hud.visible = false
	_refresh_inventory(items, recipe_state)
	if not _inventory_buttons.is_empty():
		_inventory_buttons[mini(_selected_slot, _inventory_buttons.size() - 1)].grab_focus()

func close_inventory() -> void:
	if _inventory_overlay != null:
		_inventory_overlay.visible = false
	_inventory_open = false
	_game_hud.visible = true

func is_inventory_open() -> bool:
	return _inventory_open

func update_status(biome: String, weather: String, hour: float, position: Vector3) -> void:
	if _status_label == null:
		return
	var time_text := "%02d:%02d" % [int(hour) % 24, int(fmod(hour * 60.0, 60.0))]
	_status_label.text = "%s  ·  %s\n%s   X %d  Y %d  Z %d" % [biome.capitalize(), weather, time_text, roundi(position.x), roundi(position.y), roundi(position.z)]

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
	var top_buttons := HBoxContainer.new()
	top_buttons.anchor_left = 1.0
	top_buttons.anchor_top = 0.0
	top_buttons.anchor_right = 1.0
	top_buttons.anchor_bottom = 0.0
	top_buttons.offset_left = -202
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
	actions.offset_top = -204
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
	var place_button := _button("Poner", 54)
	place_button.custom_minimum_size = Vector2(66, 54)
	place_button.pressed.connect(func() -> void: block_action_requested.emit("place"))
	actions.add_child(place_button)
	var jump_button := _button("Saltar", 54)
	jump_button.custom_minimum_size = Vector2(66, 54)
	jump_button.pressed.connect(func() -> void: block_action_requested.emit("jump"))
	actions.add_child(jump_button)
	var inventory_action := _button("Bolsa", 54)
	inventory_action.custom_minimum_size = Vector2(66, 54)
	inventory_action.pressed.connect(func() -> void: inventory_requested.emit())
	actions.add_child(inventory_action)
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
	var hint := _label("WASD mover · ratón mirar · clic izq. minar · clic der. colocar · Espacio saltar · I inventario · 1-9 barra", 13, Color(0.96, 0.94, 0.84))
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
	var title := _label("INVENTARIO Y RECETAS", 22, Color(0.98, 0.91, 0.69))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var close_button := _button("Cerrar", 42)
	close_button.custom_minimum_size.x = 84
	close_button.pressed.connect(func() -> void: close_inventory())
	heading.add_child(close_button)
	var subtitle := _label("Elige una casilla para intercambiarla con la ranura seleccionada.", 13, Color(0.73, 0.86, 0.78))
	column.add_child(subtitle)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 6 if _is_mobile else 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 7)
	grid.add_theme_constant_override("v_separation", 7)
	scroll.add_child(grid)
	for index in range(24):
		var slot_height := 44.0 if _is_mobile else 58.0
		var slot := _button("—", slot_height)
		slot.custom_minimum_size = Vector2(0, slot_height)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.pressed.connect(_on_inventory_slot_pressed.bind(index))
		grid.add_child(slot)
		_inventory_buttons.append(slot)
	var recipe_title := _label("RECETAS BÁSICAS", 16, Color(0.98, 0.91, 0.69))
	column.add_child(recipe_title)
	var recipes := HBoxContainer.new()
	recipes.add_theme_constant_override("separation", 8)
	column.add_child(recipes)
	var recipe_height := 48.0 if _is_mobile else 58.0
	var planks := _button("Tablones ×4\n1 tronco", recipe_height)
	planks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	planks.pressed.connect(func() -> void: craft_requested.emit("planks"))
	recipes.add_child(planks)
	_recipe_buttons["planks"] = planks
	var sticks := _button("Palos ×4\n2 tablones", recipe_height)
	sticks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sticks.pressed.connect(func() -> void: craft_requested.emit("sticks"))
	recipes.add_child(sticks)
	_recipe_buttons["sticks"] = sticks

func _refresh_inventory(items: Array, recipe_state: Dictionary) -> void:
	for index in range(_inventory_buttons.size()):
		var item: Dictionary = items[index] if index < items.size() else {"id": 0, "count": 0}
		var item_id := int(item.get("id", 0))
		var count := int(item.get("count", 0))
		_inventory_buttons[index].text = "%02d  %s\n× %d" % [index + 1, "Vacío" if count <= 0 else BlockCatalog.display_name(item_id), count]
		_inventory_buttons[index].add_theme_stylebox_override("normal", _button_style(index == _selected_slot))
	for recipe in _recipe_buttons.keys():
		_recipe_buttons[recipe].disabled = not bool(recipe_state.get(recipe, false))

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

func _remove_menu() -> void:
	if _menu_overlay != null and is_instance_valid(_menu_overlay):
		_menu_overlay.queue_free()
	_menu_overlay = null
