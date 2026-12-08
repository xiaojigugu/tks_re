extends Node
## Original 40C044 profiles, restored snapshots, and the actual Nanman approach.

const MAIN := preload("res://app/main/Main.tscn")
var _checks := 0
var _errors := 0

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("MAP_SCENE_MOVEMENT_PROFILE FAIL ", description)

func _profile(map: MapScene, expected_size: Vector2, expected_step: int) -> void:
	var hero: EntityRoot = map.entities[0]
	_check(hero.get_box_size() == expected_size, "scene %d collision size" % map.scene_id)
	_check(hero.record.bound_width == int(expected_size.x) \
		and hero.record.bound_height == int(expected_size.y),
		"scene %d raw collision dimensions" % map.scene_id)
	_check(hero.record.walk_step_pixels == expected_step, "scene %d pixel budget" % map.scene_id)
	var expected_corner := Vector2(int(hero.position.x) - (int(expected_size.x) >> 1),
		int(hero.position.y) - (int(expected_size.y) >> 1))
	_check(hero.record.box.position == expected_corner \
		and int(hero.record.raw[18]) == int(expected_corner.x) \
		and int(hero.record.raw[19]) == int(expected_corner.y),
		"scene %d collision origin" % map.scene_id)

func _ready() -> void:
	if OS.get_environment("SANGUO_SAVE_ROOT").is_empty() \
			or not OS.get_environment("SANGUO_STORY_RUN").is_empty():
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_SCENE", "0")
	OS.set_environment("SANGUO_SHOW_HERO", "1")
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	var main := MAIN.instantiate()
	add_child(main)
	for frame in 5:
		await get_tree().process_frame
	var map: MapScene = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(5, 5), 10)
	_check_keyboard_click_speed(map)
	_check_city_boxes(map)
	# #2166 requires L2 depth 8 and an upward-facing entry (d51=1/2/8).
	# The original world-map entrance is the southern road, not the northern
	# mountain path that passes outside the gate box.
	var origin := Vector2(770, 2570)
	map.player.set_map_position(origin)
	var original_l2 := map.l2_bytes.duplicate()
	var goal := map.debug_walk_towards(Vector2(769, 2480))
	_check(goal == Vector2i(769, 2480) and map.walk_in_progress(),
		"Nanman has a complete route with the original world-map profile")
	_check(map.player.position == origin, "planning does not move the player")
	var ticks := 0
	var all_steps_legal := true
	while map.walk_in_progress() and ticks < 1000:
		map._advance_debug_walk(0.06)
		all_steps_legal = all_steps_legal and map.can_walk(map.player.position, map.player)
		ticks += 1
	_check(all_steps_legal, "every normal movement tick respects the original terrain")
	_check(map.player.position.distance_to(Vector2(769, 2480)) < 0.01,
		"ordinary movement reaches the Nanman entrance")
	_check(not map.walk_in_progress() and map.debug_walk_error.is_empty(),
		"the route finishes without a stall")
	_check(map.l2_bytes == original_l2, "navigation preserves every terrain byte")
	_check(map.entities[2166].enabled_state and not map.is_entity_blocked(2166),
		"the original Nanman gate stays enabled and open")
	print("MAP_SCENE_MOVEMENT_PROFILE Nanman ticks=", ticks,
		" position=", map.player.position, " direction=", map.player.record.direction)
	GameState.capture_active_map_runtime(map)
	_check(GameState.save_game(1), "JSON save persists")
	_check(GameState.load_game(1), "JSON reload succeeds")
	var saved_raw: Array = GameState.entity_overrides[0].runtime_raw
	_check(int(saved_raw[20]) == 5 and int(saved_raw[21]) == 5 \
		and int(saved_raw[50]) == 10, "JSON retains the world-map profile")
	map.player.set_direction_value(1)
	map._update_triggers()
	var deadline := Time.get_ticks_msec() + 3000
	while main.current_map.scene_id == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(main.current_map.scene_id == 140, "ordinary portal collision enters Nanman")
	map = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(18, 16), 8)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var shot := OS.get_environment("SANGUO_NAV_SCREENSHOT")
		if not shot.is_empty():
			get_viewport().get_texture().get_image().save_png(shot)
	main._mount_scene(6, Vector2i(290, 576), 2)
	map = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(18, 16), 8)
	GameState.capture_active_map_runtime(map)
	_check(int(GameState.entity_overrides[0].runtime_raw[20]) == 18,
		"the next map captures its own profile")
	main._mount_scene(201, Vector2i(300, 300), 1)
	map = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(5, 5), 10)
	GameState.capture_active_map_runtime(map)
	main._mount_scene(6, Vector2i(290, 576), 2)
	map = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(18, 16), 8)
	# A legacy checkpoint may contain the old town-sized world-map snapshot.
	GameState.capture_active_map_runtime(map)
	main._mount_scene(0, Vector2i(1400, 2450), 6)
	map = main.current_map
	map._abort_scripts_and_walks()
	map.set_process(false)
	_profile(map, Vector2(5, 5), 10)
	main.queue_free()
	await get_tree().process_frame
	await Audio.shutdown()
	print("MAP_SCENE_MOVEMENT_PROFILE ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	get_tree().quit(0 if _errors == 0 else 1)

func _check_keyboard_click_speed(map: MapScene) -> void:
	var terrain := map.l2_bytes
	var start := map.player.position
	var direction := map.player.direction
	map.l2_bytes = PackedByteArray()
	map.input_locks.clear()
	map.input_locked = false
	map.player_act = true
	for vector in [Vector2.RIGHT, Vector2.DOWN, Vector2(1, 1)]:
		map.player.set_map_position(start)
		map._move_tick_accum = 0.0
		if vector.x > 0:
			Input.action_press("move_right")
		if vector.y > 0:
			Input.action_press("move_down")
		for tick in 5:
			map._handle_player_movement(0.06)
		var keyboard_delta := map.player.position - start
		Input.action_release("move_right")
		Input.action_release("move_down")
		map.player.set_map_position(start)
		map._move_tick_accum = 0.0
		map._begin_click_walk(start + vector * 100.0)
		for tick in 5:
			map._handle_player_movement(0.06)
		_check(map.player.position - start == keyboard_delta,
			"keyboard and mouse movement share the same five-tick rate for %s" % vector)
	map.l2_bytes = terrain
	map.move_target_active = false
	map.player.set_map_position(start)
	map.player.set_direction_value(direction)
	map.player.set_manual_motion(Vector2.ZERO)

func _check_city_boxes(map: MapScene) -> void:
	var count := 0
	for entity: EntityRoot in map.entities.values():
		if not map._is_clickable_portal(entity) or not entity.enabled_state or not entity.visible_state:
			continue
		var area := map._trigger_rect(entity)
		_check(area == entity.record.box,
			"world gate %d keeps its complete original area" % entity.entity_id)
		var inside := area.position + Vector2(1, 1)
		_check(map._cursor_hit_portal(inside) != null,
			"world gate %d accepts a hover inside the original area" % entity.entity_id)
		count += 1
	_check(count > 20, "world-map coverage includes the original town-sized trigger areas")
