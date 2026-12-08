extends Node
## 回归：南蛮村口北侧的窄路不能被村门触发盒当成入口。
##
## 现场（2026-12-08，槽位 1）：出村后落在世界地图 (770,2520)，沿村北窄路
## 离开时会被 #2166 传回 scene 140。该路 L2 深度是 6，而 #2166 的 d50
## 要求深度 8；触发判定必须像原版 4081F8 一样同时检查 d50/d51。

const MAIN := preload("res://app/main/Main.tscn")
const PORTAL_ID := 2166
const VILLAGE_SCENE := 140
const SAVE_POS := Vector2i(654, 2482)
const BYPASS_POS := Vector2i(734, 2426)
const NORTH_GOAL := Vector2i(650, 2200)
const SOUTH_START := Vector2i(770, 2560)
const GATE_CENTER := Vector2i(769, 2480)

var _checks := 0
var _errors := 0


func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("NANMAN_WORLD_EXIT FAIL ", description)


func _refresh_depth(map: MapScene) -> void:
	map.player.depth_dirty = true
	map.player.entity_depth = map.compute_entity_depth(map.player)


func _place(map: MapScene, cell: Vector2i, direction: int) -> void:
	map.player.set_map_position(Vector2(cell))
	map.player.set_direction_value(direction)
	_refresh_depth(map)
	map._arm_triggers()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := OS.get_environment("SANGUO_SAVE_ROOT")
	if root.is_empty():
		push_error("nanman_world_exit_probe requires isolated SANGUO_SAVE_ROOT")
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	OS.set_environment("SANGUO_SCENE", "0")
	OS.set_environment("SANGUO_X", str(SAVE_POS.x))
	OS.set_environment("SANGUO_Y", str(SAVE_POS.y))
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame
	var map: MapScene = main.current_map
	_check(map != null and map.scene_id == 0 and map.player != null,
		"real Main mounts the world map")
	if map == null or map.player == null:
		get_tree().quit(1)
		return
	map.set_process(false)
	map._abort_scripts_and_walks()
	map.vm_scripts.clear()
	map.input_locks.clear()
	map.input_locked = false
	map.player_act = true
	for entity in map.entities.values():
		if entity.entity_type == EntityRecord.TYPE_EVENT_ZONE:
			entity.set_entity_enabled(false)
	var portal: EntityRoot = map.entities.get(PORTAL_ID)
	_check(portal != null and portal.entity_type == EntityRecord.TYPE_PORTAL,
		"Nanman gate #2166 exists")
	if portal == null:
		get_tree().quit(1)
		return
	portal.set_entity_enabled(true)
	portal.set_entity_visible(true)

	# 北侧窄路在原版门盒之外，L2 深度 6 也不满足门的 d50=8。
	_place(map, BYPASS_POS, 2)
	_check(map._trigger_rect(portal) == portal.record.box,
		"the gate keeps its original TKMat trigger box")
	_check(not map._trigger_rect(portal).intersects(map._player_foot_rect()),
		"the northern path stays outside the original gate box")
	_check(not map._portal_condition_ok(portal),
		"depth 6 does not satisfy the gate's original depth 8")
	map.trigger_armed[PORTAL_ID] = true
	map._update_triggers()
	_check(map.pending_scene_change.is_empty() and map.scene_id == 0,
		"the northern path does not teleport")
	if not map.pending_scene_change.is_empty():
		print("NANMAN_WORLD_EXIT FAIL checks=", _checks, " errors=", _errors)
		await Audio.shutdown()
		get_tree().quit(1)
		return
	# 几何之外再验证 d50：即使临时把门盒盖到窄路上，深度 6 也不能触发。
	var original_box := portal.record.box
	portal.record.box = Rect2(Vector2(BYPASS_POS) - Vector2(10, 8), Vector2(20, 16))
	map.trigger_armed[PORTAL_ID] = true
	map._update_triggers()
	_check(map.pending_scene_change.is_empty() and map.scene_id == 0,
		"d50 rejects the depth-6 path even inside the box")
	portal.record.box = original_box

	# d51：站在门内、深度正确但朝向不在掩码里时仍不能进村。
	_place(map, GATE_CENTER, 3)
	_check(not map._portal_condition_ok(portal),
		"direction 3 fails the gate's d51 mask")
	map.trigger_armed[PORTAL_ID] = true
	map._update_triggers()
	_check(map.pending_scene_change.is_empty() and map.scene_id == 0,
		"d51 rejects a non-entry facing even at the gate")

	# 从存档位置实际走出南蛮谷地，途中不能换图。
	_place(map, SAVE_POS, 8)
	var goal := map.debug_walk_towards(Vector2(NORTH_GOAL))
	_check(goal.x >= 0 and map.walk_in_progress(),
		"a world route leaves the Nanman pocket")
	map.debug_walk_speed_multiplier = 4.0
	var deadline := Time.get_ticks_msec() + 10000
	while is_instance_valid(map) and map.scene_id == 0 and map.walk_in_progress() \
			and Time.get_ticks_msec() < deadline:
		map._advance_debug_walk(0.06)
		map._update_triggers()
		await get_tree().process_frame
	_check(is_instance_valid(map) and map.scene_id == 0 and map.pending_scene_change.is_empty(),
		"walking north out of the village never re-enters scene 140")
	_check(is_instance_valid(map) and map.player.position.distance_to(Vector2(NORTH_GOAL)) < 4.0,
		"the player actually reaches the northern world map")
	_check(is_instance_valid(map) and map.debug_walk_error.is_empty(),
		"the exit route finishes without a navigation error")
	if not is_instance_valid(map) or map.scene_id != 0:
		print("NANMAN_WORLD_EXIT FAIL checks=", _checks, " errors=", _errors)
		await Audio.shutdown()
		get_tree().quit(1)
		return

	# 从南侧正门沿路向北仍应正常进村。
	_place(map, SOUTH_START, 1)
	_check(bool(map.trigger_armed.get(PORTAL_ID, false)),
		"the southern road starts outside and armed")
	goal = map.debug_walk_towards(Vector2(GATE_CENTER))
	_check(goal.x >= 0 and map.walk_in_progress(),
		"the southern road reaches the gate entry")
	map.debug_walk_speed_multiplier = 4.0
	deadline = Time.get_ticks_msec() + 10000
	while is_instance_valid(map) and map.scene_id == 0 and Time.get_ticks_msec() < deadline:
		if map.pending_scene_change.is_empty():
			map._advance_debug_walk(0.06)
			map._update_triggers()
		await get_tree().process_frame
	var change_deadline := Time.get_ticks_msec() + 5000
	while main.changing and Time.get_ticks_msec() < change_deadline:
		await get_tree().process_frame
	_check(main.current_map != null and main.current_map.scene_id == VILLAGE_SCENE,
		"the southern gate still enters Nanman village")

	print("NANMAN_WORLD_EXIT ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)
