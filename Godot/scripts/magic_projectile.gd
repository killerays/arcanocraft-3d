extends Area3D

const WORLD_AND_ENEMY_MASK := 3
const SPEED := 22.0
const LIFETIME := 2.6

var damage := 44
var direction := Vector3.FORWARD
var shooter: CollisionObject3D
var _remaining := LIFETIME
var _spent := false

func configure(source: CollisionObject3D, travel_direction: Vector3, damage_amount: int) -> void:
	shooter = source
	direction = travel_direction.normalized()
	damage = maxi(damage_amount, 1)

func _ready() -> void:
	collision_layer = 0
	collision_mask = WORLD_AND_ENEMY_MASK
	monitoring = true
	monitorable = false
	var sphere := SphereShape3D.new()
	sphere.radius = 0.18
	var collision := CollisionShape3D.new()
	collision.shape = sphere
	add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.26, 0.86, 1.0)
	material.emission_enabled = true
	material.emission = Color(0.12, 0.66, 1.0)
	material.emission_energy_multiplier = 2.0
	material.roughness = 0.22
	mesh.material = material
	visual.mesh = mesh
	add_child(visual)
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	if _spent:
		return
	_remaining -= delta
	if _remaining <= 0.0:
		queue_free()
		return
	var next_position := global_position + direction * SPEED * delta
	var query := PhysicsRayQueryParameters3D.create(global_position, next_position, WORLD_AND_ENEMY_MASK)
	query.exclude = [get_rid()]
	if shooter != null and is_instance_valid(shooter):
		query.exclude.append(shooter.get_rid())
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_impact(hit.get("collider"))
		return
	global_position = next_position

func _on_body_entered(body: Node3D) -> void:
	_impact(body)

func _impact(target: Object) -> void:
	if _spent or target == shooter:
		return
	_spent = true
	if target != null and target.has_method("take_damage"):
		target.take_damage(damage)
	queue_free()
