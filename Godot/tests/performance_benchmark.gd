extends SceneTree

const BlockCatalog = preload("res://scripts/block_catalog.gd")
const VoxelWorldScript = preload("res://scripts/voxel_world.gd")
const DEFAULT_SEED := 41027
const DEFAULT_RADIUS := 1
const MAX_RUN_SECONDS := 120.0

func _initialize() -> void:
	call_deferred("_run_benchmark")

func _run_benchmark() -> void:
	var options := _read_options()
	var seed_value: int = options["seed"]
	var view_radius: int = options["radius"]
	var generation_budget: float = options["generation_ms"]
	var mesh_budget: float = options["mesh_ms"]
	BlockCatalog.initialize()
	var world = VoxelWorldScript.new()
	root.add_child(world)
	world.configure(seed_value)
	world.set_view_distance_chunks(view_radius)
	world.set_generation_budget_ms(generation_budget)
	world.set_mesh_budget_ms(mesh_budget)
	world.update_streaming(Vector3.ZERO)
	var expected_chunks := (view_radius * 2 + 1) * (view_radius * 2 + 1)
	var frame_samples: Array[float] = []
	var start_usec := Time.get_ticks_usec()
	var timed_out := false
	var stats: Dictionary = world.performance_stats()
	while not world.streaming_is_idle() or int(stats.get("mesh_ready_chunks", 0)) < expected_chunks:
		if float(Time.get_ticks_usec() - start_usec) / 1000000.0 >= MAX_RUN_SECONDS:
			timed_out = true
			break
		await process_frame
		stats = world.performance_stats()
		frame_samples.append(float(stats.get("frame_ms", 0.0)))
	stats = world.performance_stats()
	var elapsed_seconds := float(Time.get_ticks_usec() - start_usec) / 1000000.0
	var checksum := _terrain_checksum(world, view_radius)
	var result := {
		"benchmark": "voxel_streaming_v1",
		"godot_version": str(Engine.get_version_info().get("string", "unknown")),
		"platform": OS.get_name(),
		"seed": seed_value,
		"view_radius_chunks": view_radius,
		"generation_budget_ms": generation_budget,
		"mesh_budget_ms": mesh_budget,
		"expected_chunks": expected_chunks,
		"loaded_chunks": int(stats.get("loaded_chunks", 0)),
		"mesh_ready_chunks": int(stats.get("mesh_ready_chunks", 0)),
		"chunks_generated": int(stats.get("total_chunks_generated", 0)),
		"elapsed_seconds": elapsed_seconds,
		"measured_frames": frame_samples.size(),
		"frame_ms_average": _average(frame_samples),
		"frame_ms_p95": _percentile(frame_samples, 0.95),
		"frame_ms_max": _maximum(frame_samples),
		"chunk_generation_cpu_ms_last": float(stats.get("last_chunk_generation_cpu_ms", 0.0)),
		"chunk_generation_cpu_ms_average": float(stats.get("average_chunk_generation_cpu_ms", 0.0)),
		"chunk_generation_cpu_ms_max": float(stats.get("max_chunk_generation_cpu_ms", 0.0)),
		"chunk_generation_wall_ms_last": float(stats.get("last_chunk_generation_wall_ms", 0.0)),
		"chunk_generation_wall_ms_average": float(stats.get("average_chunk_generation_wall_ms", 0.0)),
		"generation_columns_per_frame": int(stats.get("generation_columns_budget", 0)),
		"mesh_cells_per_frame": int(stats.get("mesh_cells_budget", 0)),
		"generation_queue_remaining": int(stats.get("generation_queue", 0)),
		"mesh_queue_remaining": int(stats.get("mesh_queue", 0)),
		"mesh_job_active": bool(stats.get("mesh_active", false)),
		"terrain_checksum": checksum,
		"timed_out": timed_out
	}
	print(JSON.stringify(result))
	world.queue_free()
	quit(1 if timed_out else 0)

func _read_options() -> Dictionary:
	var options := {
		"seed": DEFAULT_SEED,
		"radius": DEFAULT_RADIUS,
		"generation_ms": 2.0,
		"mesh_ms": 2.0
	}
	for argument in OS.get_cmdline_user_args():
		var parts := argument.split("=", false, 1)
		if parts.size() != 2:
			continue
		match parts[0]:
			"--seed":
				options["seed"] = int(parts[1])
			"--radius":
				options["radius"] = clampi(int(parts[1]), 1, 4)
			"--generation-ms":
				options["generation_ms"] = clampf(float(parts[1]), 0.5, 4.0)
			"--mesh-ms":
				options["mesh_ms"] = clampf(float(parts[1]), 0.5, 4.0)
	return options

func _terrain_checksum(world, view_radius: int) -> int:
	var checksum := 1
	var minimum := -view_radius * VoxelWorldScript.CHUNK_SIZE
	var maximum := (view_radius + 1) * VoxelWorldScript.CHUNK_SIZE
	for z in range(minimum, maximum, 4):
		for x in range(minimum, maximum, 4):
			for y in [0, 6, 10, 16, 24, 32, VoxelWorldScript.WORLD_HEIGHT - 1]:
				checksum = posmod(checksum * 31 + world.get_block(x, y, z) + 1, 2147483647)
	return checksum

func _average(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += value
	return total / float(values.size())

func _maximum(values: Array[float]) -> float:
	var maximum := 0.0
	for value in values:
		maximum = maxf(maximum, value)
	return maximum

func _percentile(values: Array[float], percentile: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted_values: Array[float] = values.duplicate()
	sorted_values.sort()
	var index := clampi(floori(float(sorted_values.size() - 1) * percentile), 0, sorted_values.size() - 1)
	return sorted_values[index]
