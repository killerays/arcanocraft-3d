extends CharacterBody3D

signal player_hit(damage: int, enemy_type: String)
signal attack_windup(enemy_type: String)
signal discovered(enemy_type: String)
signal defeated(enemy_type: String)
signal health_changed(enemy_type: String, health: int, maximum: int)

const GRAVITY := 24.0

var enemy_type := "cave_stalker"
var target: CharacterBody3D
var max_health := 56
var health := 56
var move_speed := 2.7
var attack_damage := 12
var perception_range := 17.0
var attack_range := 1.8
var telegraph_seconds := 0.78

var _attack_cooldown := 0.0
var _windup_timer := 0.0
var _memory_timer := 0.0
var _last_known_position := Vector3.ZERO
var _has_discovered := false
var _is_defeated := false
var _body_material: StandardMaterial3D
var _attack_indicator: Label3D
var _damage_flash_timer := 0.0

func configure(kind: String, player: CharacterBody3D) -> void:
	enemy_type = kind
	target = player
	if kind == "crystal_guardian":
		max_health = 160
		health = max_health
		move_speed = 2.15
		attack_damage = 24
		perception_range = 23.0
		attack_range = 2.35
		telegraph_seconds = 1.05

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.2
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42 if enemy_type == "cave_stalker" else 0.58
	capsule.height = 1.8 if enemy_type == "cave_stalker" else 2.35
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = capsule.height * 0.5
	add_child(collision)
	_body_material = StandardMaterial3D.new()
	_body_material.albedo_color = Color(0.22, 0.30, 0.34) if enemy_type == "cave_stalker" else Color(0.17, 0.46, 0.54)
	_body_material.roughness = 0.8
	if enemy_type == "crystal_guardian":
		_body_material.emission_enabled = true
		_body_material.emission = Color(0.08, 0.62, 0.72)
		_body_material.emission_energy_multiplier = 0.7
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = capsule.radius
	body_mesh.height = capsule.height
	body_mesh.material = _body_material
	var body := MeshInstance3D.new()
	body.mesh = body_mesh
	body.position.y = capsule.height * 0.5
	add_child(body)
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.34 if enemy_type == "cave_stalker" else 0.46
	head_mesh.height = head_mesh.radius * 2.0
	head_mesh.material = _body_material
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	head.position.y = capsule.height * 0.78
	add_child(head)
	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(1.0, 0.42, 0.18) if enemy_type == "cave_stalker" else Color(0.68, 1.0, 0.96)
	eye_material.emission_enabled = true
	eye_material.emission = eye_material.albedo_color
	eye_material.emission_energy_multiplier = 1.4
	for side in [-1.0, 1.0]:
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = 0.075 if enemy_type == "cave_stalker" else 0.095
		eye_mesh.height = eye_mesh.radius * 2.0
		eye_mesh.material = eye_material
		var eye := MeshInstance3D.new()
		eye.mesh = eye_mesh
		eye.position = Vector3(side * 0.16, capsule.height * 0.8, -0.27 if enemy_type == "cave_stalker" else -0.39)
		add_child(eye)
	_attack_indicator = Label3D.new()
	_attack_indicator.text = "!"
	_attack_indicator.font_size = 42
	_attack_indicator.pixel_size = 0.008
	_attack_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_attack_indicator.modulate = Color(1.0, 0.62, 0.2)
	_attack_indicator.position.y = capsule.height + 0.45
	_attack_indicator.visible = false
	add_child(_attack_indicator)

func _physics_process(delta: float) -> void:
	if _is_defeated or target == null or not is_instance_valid(target):
		return
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_damage_flash_timer = maxf(0.0, _damage_flash_timer - delta)
	if _damage_flash_timer <= 0.0 and _body_material != null:
		_body_material.albedo_color = Color(0.22, 0.30, 0.34) if enemy_type == "cave_stalker" else Color(0.17, 0.46, 0.54)
	var to_player := target.global_position - global_position
	var flat_distance := Vector2(to_player.x, to_player.z).length()
	if flat_distance <= perception_range and _has_line_of_sight():
		_last_known_position = target.global_position
		_memory_timer = 4.5
		if not _has_discovered:
			_has_discovered = true
			discovered.emit(enemy_type)
	else:
		_memory_timer = maxf(0.0, _memory_timer - delta)
	if _windup_timer > 0.0:
		_windup_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 8.0 * delta)
		_apply_gravity(delta)
		move_and_slide()
		if _windup_timer <= 0.0:
			_attack_indicator.visible = false
			var attack_distance := Vector2(target.global_position.x - global_position.x, target.global_position.z - global_position.z).length()
			if attack_distance <= attack_range + 0.25 and _has_line_of_sight():
				player_hit.emit(attack_damage, enemy_type)
			return
	var pursuing := _memory_timer > 0.0
	var destination := _last_known_position if pursuing else global_position
	var direction := destination - global_position
	direction.y = 0.0
	var distance_to_destination := direction.length()
	if pursuing and flat_distance <= attack_range and _attack_cooldown <= 0.0 and _has_line_of_sight():
		_windup_timer = telegraph_seconds
		_attack_cooldown = telegraph_seconds + 0.8
		_attack_indicator.visible = true
		attack_windup.emit(enemy_type)
		return
	if pursuing and distance_to_destination > 0.75:
		direction = _steer_around_obstacles(direction.normalized())
		velocity.x = direction.x * move_speed
		velocity.z = direction.z * move_speed
		if direction.length_squared() > 0.01:
			rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), delta * 5.0)
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 5.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 5.0 * delta)
	_apply_gravity(delta)
	move_and_slide()

func take_damage(amount: int) -> void:
	if _is_defeated or amount <= 0:
		return
	health = maxi(0, health - amount)
	_damage_flash_timer = 0.16
	if _body_material != null:
		_body_material.albedo_color = Color(1.0, 0.92, 0.72)
	health_changed.emit(enemy_type, health, max_health)
	if health <= 0:
		_is_defeated = true
		defeated.emit(enemy_type)

func health_status() -> Dictionary:
	return {"type": enemy_type, "health": health, "maximum": max_health}

func set_simulation_active(active: bool) -> void:
	set_physics_process(active)
	visible = active

func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

func _has_line_of_sight() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var origin := global_position + Vector3(0.0, 1.35, 0.0)
	var destination := target.global_position + Vector3(0.0, 1.25, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, destination, 1)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.get("collider") == target

func _steer_around_obstacles(direction: Vector3) -> Vector3:
	var origin := global_position + Vector3(0.0, 0.8, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 1.15, 1)
	query.exclude = [get_rid()]
	if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return direction
	var side := Vector3(-direction.z, 0.0, direction.x)
	for candidate in [side, -side]:
		var side_query := PhysicsRayQueryParameters3D.create(origin, origin + candidate * 1.2, 1)
		side_query.exclude = [get_rid()]
		if get_world_3d().direct_space_state.intersect_ray(side_query).is_empty():
			return candidate
	return Vector3.ZERO
