extends Control

signal value_changed(value: Vector2)

var value := Vector2.ZERO
var _pointer_index := -1
var _mouse_active := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	var local_event := make_input_local(event)
	if local_event is InputEventScreenTouch:
		if local_event.pressed and _pointer_index == -1:
			_pointer_index = local_event.index
			_update_value(local_event.position)
		elif not local_event.pressed and local_event.index == _pointer_index:
			_pointer_index = -1
			_set_value(Vector2.ZERO)
			accept_event()
	elif local_event is InputEventScreenDrag and local_event.index == _pointer_index:
		_update_value(local_event.position)
	elif local_event is InputEventMouseButton and local_event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_active = local_event.pressed
		if _mouse_active:
			_update_value(local_event.position)
		else:
			_set_value(Vector2.ZERO)
	elif local_event is InputEventMouseMotion and _mouse_active:
		_update_value(local_event.position)

func _update_value(position: Vector2) -> void:
	var radius := minf(size.x, size.y) * 0.38
	var direction := (position - size * 0.5) / maxf(radius, 1.0)
	_set_value(direction.limit_length(1.0))

func _set_value(next_value: Vector2) -> void:
	value = next_value
	value_changed.emit(value)
	queue_redraw()
	accept_event()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.43
	draw_circle(center, radius, Color(0.04, 0.17, 0.14, 0.62))
	draw_arc(center, radius, 0.0, TAU, 48, Color(0.88, 0.78, 0.42, 0.84), 2.0, true)
	var knob_center := center + value * radius * 0.58
	draw_circle(knob_center, radius * 0.39, Color(0.37, 0.73, 0.54, 0.84))
	draw_arc(knob_center, radius * 0.39, 0.0, TAU, 32, Color(0.97, 0.89, 0.62, 0.95), 2.0, true)
