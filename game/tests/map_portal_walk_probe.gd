extends Node
## 点击传送门必须是原版的直线点击行走（40701C→407AA8），不寻路。
##
## 历史：BUG-085 曾把门的点击行走改成 A* 格路径（走到最近入口格），
## 结果门的行走速度与普通点击移动不一致（A* 逐格用欧氏预算，斜向每拍只走
## 5.7px；普通点击行走按主轴像素采样，斜向每拍 11.3px），玩家能明显感到拖沓。
## 原版 408E5C→4099B0→40701C 只是把目标 d10/d11 交给 407AA8 直线推进，
## 点击传送区域仍使用普通移动，脚底接触整块区域时触发换图。
##
## 本探针用真实 Main 核对左慈住所（scene 4）门 #6：
##   1. 点击后走的是与普通点击同一个 click_walk 内核，目标 = 实体 d10/d11；
##   2. 逐拍位移始终落在起点到门中心的直线上（不绕行）；
##   3. 每拍位移与普通点击行走同量级（同一 walk_step_pixels 预算）；
##   4. 脚底进入门框后真实换图到桃源鄉（scene 2）。

const MAIN := preload("res://app/main/Main.tscn")

## 左慈住所：门 #6 在场景 4，目标场景 2。出生点 (400,330) 在门外的可走地板上，
## 到门中心 (193,466) 是一条斜线，且沿路会经过 d50=99 的门内 L2 深度。
const SOURCE_SCENE := 4
const SOURCE_START := Vector2i(400, 330)
const PORTAL_ID := 6
const TARGET_SCENE := 2

## 速度对照：同一张图里普通点击行走的候选目标（第一个可走格生效）。
const PLAIN_TARGETS: Array[Vector2i] = [
	Vector2i(300, 400), Vector2i(350, 420), Vector2i(300, 300), Vector2i(240, 300),
]

var _checks := 0
var _errors := 0


func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("MAP_PORTAL_WALK FAIL ", description)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := OS.get_environment("SANGUO_SAVE_ROOT")
	if root.is_empty():
		root = "user://probe_saves/map_portal_walk"
		GameState.save_root = root.trim_suffix("/")
		DirAccess.make_dir_recursive_absolute(root)
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	OS.set_environment("SANGUO_SCENE", str(SOURCE_SCENE))
	OS.set_environment("SANGUO_X", str(SOURCE_START.x))
	OS.set_environment("SANGUO_Y", str(SOURCE_START.y))
	OS.set_environment("SANGUO_STORY_RUN", root.path_join("portal_walk"))
	_start_watchdog(30.0)
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame

	var map: MapScene = main.current_map
	_check(map != null and map.scene_id == SOURCE_SCENE and map.player != null,
		"real Main mounts the 左慈住所 map")
	if map == null or map.scene_id != SOURCE_SCENE or map.player == null:
		get_tree().quit(1)
		return

	map.set_process(false)
	map._abort_scripts_and_walks()
	map.vm_scripts.clear()
	map.input_locks.clear()
	map.input_locked = false
	map.player_act = true
	map.player.set_map_position(Vector2(SOURCE_START))
	map._arm_triggers()

	var portal: EntityRoot = map.entities.get(PORTAL_ID)
	_check(portal != null and portal.entity_type == 10, "the clicked entity is a type-10 portal")
	if portal == null:
		get_tree().quit(1)
		return
	_check(map._portal_has_destination(portal), "the portal has a real destination")
	_check(not map._trigger_rect(portal).intersects(map._player_foot_rect()),
		"the player starts outside the portal box")
	_check(bool(map.trigger_armed.get(PORTAL_ID, false)), "the portal is armed before the click")

	# 1. 走的是与普通点击同一个内核，目标就是实体 d10/d11（原版 40701C 的两个参数）。
	var start := map.player.position
	map.handle_world_click(portal.position)
	_check(map.pending_click_entity == PORTAL_ID,
		"portal clicks use ordinary walking with the clicked portal as their trigger")
	_check(map.move_target_active, "clicking the portal starts the click walk")
	_check(map.click_walk.target == Vector2i(portal.position),
		"the click walk targets the portal's own d10/d11 (no pathfinding detour)")
	_check(map.player.position == start, "clicking does not teleport or snap the player")

	# 2/3. 逐拍推进：位移必须落在直线上，且量级与普通点击一致。
	var line_from := start
	var line_to := Vector2(portal.position)
	var max_deviation := 0.0
	var walked := 0.0
	var min_step := INF
	var max_step := 0.0
	var ticks := 0
	var entered := false
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not main.changing:
		var before := map.player.position
		ticks += 1
		map._handle_player_movement(0.06)
		var after := map.player.position
		if after != before:
			max_deviation = maxf(max_deviation, _line_distance(line_from, line_to, after))
			var step_len := after.distance_to(before)
			walked += step_len
			min_step = minf(min_step, step_len)
			max_step = maxf(max_step, step_len)
		if map._trigger_rect(portal).intersects(map._player_foot_rect()):
			entered = true
		map._update_triggers()
		# Original 4081F8 requires d50/d51 as well as the box overlap.
		# Interior doors use L2 depth 99, so the overlap alone is not enough.
		if entered and map._portal_condition_ok(portal):
			break
		if not map.move_target_active and map.pending_click_entity < 0:
			break
		await get_tree().process_frame

	_check(entered, "the player's foot enters the portal box (%d ticks, pos=%s)"
		% [ticks, str(map.player.position)])
	# 原版 407AA8 撞到地形边缘会做方向性侧移，所以允许几像素贴边偏移；
	# 真正的「绕行寻路」会体现在总路程比与转折上。
	var straight := line_from.distance_to(line_to)
	_check(walked <= straight * 1.2 + 2.0,
		"the walk keeps the straight-line distance (walked %.1fpx, straight %.1fpx)"
			% [walked, straight])
	_check(max_deviation <= 12.0,
		"the walk never leaves the straight corridor (max lateral %.2fpx)"
			% max_deviation)
	_check(min_step >= float(map.player.record.walk_step_pixels) - 0.01,
		"per-tick displacement keeps the click-walk budget (min %.2fpx)" % min_step)
	_check(max_step <= float(map.player.record.walk_step_pixels) * 1.45,
		"per-tick displacement is not doubled (max %.2fpx)" % max_step)
	_check(entered and map.player.position.distance_to(line_to) > 20.0,
		"the portal triggers at its boundary before reaching the center")

	# 4. 换图。
	var before_scene := map.scene_id
	map._update_triggers()
	_check(not map.pending_scene_change.is_empty() or main.changing,
		"entering the portal requests a scene change")
	var change_deadline := Time.get_ticks_msec() + 6000
	while main.changing and Time.get_ticks_msec() < change_deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.current_map != null and main.current_map.scene_id == TARGET_SCENE,
		"the real Main mounts the portal destination (scene %d)" % TARGET_SCENE)
	_check(before_scene == SOURCE_SCENE, "the source map was the departure map")

	await _check_plain_click_speed()
	print("MAP_PORTAL_WALK ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)


## 对照：普通点击（非门）行走的每拍位移，证明门的点击行走与它同一预算。
func _check_plain_click_speed() -> void:
	var map := (load(MapScene.scene_path_for(SOURCE_SCENE)) as PackedScene).instantiate() as MapScene
	map.set_process(false)
	add_child(map)
	map.enter(Vector2i(-1, -1), 0)
	map.set_process(false)
	map._abort_scripts_and_walks()
	map.vm_scripts.clear()
	map.input_locks.clear()
	map.input_locked = false
	map.player_act = true
	map.player.set_map_position(Vector2(SOURCE_START))
	map.game_cursor = null
	var plain_target := Vector2i(-1, -1)
	for candidate in PLAIN_TARGETS:
		if map.can_walk(Vector2(candidate), map.player):
			plain_target = candidate
			break
	_check(plain_target.x >= 0, "a walkable plain click target exists on the map")
	if plain_target.x < 0:
		map.free()
		return
	map.handle_world_click(Vector2(plain_target))
	var steps: Array[float] = []
	for _tick in 12:
		var before := map.player.position
		map._handle_player_movement(0.06)
		if map.player.position != before:
			steps.append(map.player.position.distance_to(before))
	var budget := float(map.player.record.walk_step_pixels)
	_check(not steps.is_empty(), "a plain click walk moves on the same map")
	for step in steps:
		_check(step >= budget - 0.01 and step <= budget * 1.45,
			"plain click walk keeps the same per-tick budget (%.2fpx, budget %.0f)"
				% [step, budget])
	map.free()


func _line_distance(from: Vector2, to: Vector2, point: Vector2) -> float:
	var direction := (to - from)
	if direction.length_squared() <= 0.0001:
		return point.distance_to(from)
	var normal := Vector2(-direction.y, direction.x).normalized()
	return absf((point - from).dot(normal))


var _watchdog_fired := false


func _start_watchdog(seconds: float) -> void:
	var timer := Timer.new()
	timer.wait_time = seconds
	timer.one_shot = true
	add_child(timer)
	timer.timeout.connect(func() -> void:
		_watchdog_fired = true
		print("MAP_PORTAL_WALK FAIL watchdog fired after ", seconds, "s")
		_errors += 1
		get_tree().quit(1))
