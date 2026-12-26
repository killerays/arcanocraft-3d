extends CharacterBody3D

const GRAVITY := 24.0
const WALK_SPEED := 5.2
const JUMP_SPEED := 8.0
const MOUSE_SENSITIVITY := 0.0025

var camera: Camera3D
var move_vector := Vector2.ZERO
var jump_requested := false
var look_enabled := true
var _pitch := 0.0

func _ready() -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.8
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.9
	add_child(collision)
	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.position = Vector3(0, 1.62, 0)
	camera.fov = 78.0
	camera.current = true
	add_child(camera)
	floor_snap_length = 0.25
	floor_max_angle = deg_to_rad(48.0)

func _physics_process(delta: float) -> void:
	var keyboard := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		keyboard.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		keyboard.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		keyboard.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		keyboard.y += 1.0
	var input_vector := keyboard + move_vector
	if input_vector.length_squared() > 1.0:
		input_vector = input_vector.normalized()
	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	var horizontal := (right * input_vector.x + forward * -input_vector.y).normalized()
	velocity.x = horizontal.x * WALK_SPEED
	velocity.z = horizontal.z * WALK_SPEED
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif jump_requested or Input.is_key_pressed(KEY_SPACE):
		velocity.y = JUMP_SPEED
	jump_requested = false
	move_and_slide()

func set_move_vector(value: Vector2) -> void:
	move_vector = value.limit_length(1.0)

func request_jump() -> void:
	jump_requested = true

func add_look_delta(delta: Vector2) -> void:
	if not look_enabled:
		return
	rotate_y(-delta.x * MOUSE_SENSITIVITY)
	set_view_pitch(_pitch - delta.y * MOUSE_SENSITIVITY)

func set_view_pitch(pitch: float) -> void:
	_pitch = clampf(pitch, deg_to_rad(-83.0), deg_to_rad(83.0))
	camera.rotation.x = _pitch

func ray_target(max_distance: float = 5.0) -> Dictionary:
	var origin := camera.global_position
	var end := origin - camera.global_transform.basis.z * max_distance
	var query := PhysicsRayQueryParameters3D.create(origin, end, 3)
	query.collide_with_areas = true
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
