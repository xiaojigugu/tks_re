extends Node
## BUG-083：点击原版传送门后，玩家必须自动走入门框并触发换图。

const MAIN := preload("res://app/main/Main.tscn")
const PORTAL_ID := 2426
const SOURCE_SCENE := 0
const SOURCE_START := Vector2i(2202, 1830)
const TARGET_SCENE := 106

var _checks := 0
var _errors := 0


func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("MAP_PORTAL_CLICK FAIL ", description)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := OS.get_environment("SANGUO_SAVE_ROOT")
	if root.is_empty():
		push_error("map_portal_click_probe requires an isolated SANGUO_SAVE_ROOT")
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	OS.set_environment("SANGUO_SCENE", str(SOURCE_SCENE))
	OS.set_environment("SANGUO_X", str(SOURCE_START.x))
	OS.set_environment("SANGUO_Y", str(SOURCE_START.y))
	OS.set_environment("SANGUO_STORY_RUN", root.path_join("portal_click"))
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame

	var map: MapScene = main.current_map
	_check(map != null and map.scene_id == SOURCE_SCENE and map.player != null,
		"real Main mounts the portal source map")
	if map == null or map.scene_id != SOURCE_SCENE or map.player == null:
		get_tree().quit(1)
		return
	map.set_process(false)
	await _check_nanman_exit_trigger()

	# Freeze unrelated ambient scripts so this probe exercises only the real
	# click-walk and trigger path.
	map._abort_scripts_and_walks()
	map.vm_scripts.clear()
	map.input_locks.clear()
	map.input_locked = false
	map.player_act = true
	map.player.set_map_position(Vector2(SOURCE_START))
	map._arm_triggers()

	var portal: EntityRoot = map.entities.get(PORTAL_ID)
	_check(portal != null and portal.entity_type == 10,
		"the clicked entity is the original type-10 portal")
	if portal == null:
		get_tree().quit(1)
		return
	_check(map._portal_has_destination(portal), "the portal has a real destination")
	_check(not map._trigger_rect(portal).intersects(map._player_foot_rect()),
		"the player starts just outside the portal box")
	_check(bool(map.trigger_armed.get(PORTAL_ID, false)),
		"the portal is armed before the click")
	print("MAP_PORTAL_CLICK portal=", portal.position, " box=", map._trigger_rect(portal),
		" candidates=", map.portal_entry_candidates(PORTAL_ID, portal.position).size())

	map.player.set_map_position(portal.position)
	map._arm_triggers()
	_check(not bool(map.trigger_armed.get(PORTAL_ID, true)),
		"landing inside a portal starts disarmed until the player leaves")
	map.handle_world_click(portal.position)
	_check(bool(map.trigger_armed.get(PORTAL_ID, false)),
		"clicking the portal rearms it when the player already overlaps its area")
	map.player.set_map_position(Vector2(SOURCE_START))
	map.move_target_active = false
	map.pending_click_entity = -1
	map._arm_triggers()

	var viewport_size := main.get_viewport().get_visible_rect().size
	var clicked_position := portal.position + Vector2(0, 30)
	var cursor_screen := clicked_position - map.camera.get_screen_center_position() \
		+ viewport_size * 0.5
	main.game_cursor.set_override_screen(cursor_screen)
	map._update_walk_cursor(0.0)
	_check(map._cursor_hit_entity(clicked_position) == portal,
		"hovering the portal resolves the same entity used by the cursor")
	_check(main.game_cursor.block == portal.cursor_id,
		"hovering the portal selects the original door cursor block")

	var start := map.player.position
	var click := InputEventMouseButton.new()
	click.position = cursor_screen
	click.global_position = cursor_screen
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	main.get_viewport().push_input(click, true)
	await get_tree().process_frame
	click = click.duplicate()
	click.pressed = false
	main.get_viewport().push_input(click, true)
	_check(map.move_target_active and map.pending_click_entity == PORTAL_ID \
		and map.click_walk.target == Vector2i(clicked_position),
		"clicking any part of the portal moves toward that exact click position")
	_check(map.player.position == start, "clicking does not teleport or snap the player")

	var moved := false
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and not main.changing:
		map._handle_player_movement(0.06)
		moved = moved or map.player.position != start
		map._update_triggers()
		if main.changing:
			break
		await get_tree().process_frame

	_check(moved, "the player walks toward the clicked portal")
	var live_map: MapScene = main.current_map
	var click_walk_cleared := not is_instance_valid(map) \
		or (not map.move_target_active and map.pending_click_entity == -1)
	_check(main.changing or (main.current_map != null and main.current_map.scene_id == TARGET_SCENE),
		"entering the portal trigger requests the destination scene")
	while main.changing and Time.get_ticks_msec() < deadline + 5000:
		await get_tree().process_frame
	_check(main.current_map != null and main.current_map.scene_id == TARGET_SCENE,
		"the real Main mounts the portal destination")
	_check(click_walk_cleared,
		"portal click walk is cleared after entering the trigger")

	print("MAP_PORTAL_CLICK ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)

func _check_nanman_exit_trigger() -> void:
	var nanman := MapScene.new()
	nanman.scene_id = 2
	var portal := EntityRoot.new()
	portal.entity_id = 9
	portal.entity_type = EntityRecord.TYPE_PORTAL
	portal.position = Vector2(40, 569)
	portal.record = EntityRecord.new()
	portal.record.box = Rect2(0, 539, 80, 60)
	var rect := nanman._trigger_rect(portal)
	_check(rect.size == Vector2(32, 32),
		"Nanman exit uses a compact trigger area")
	_check(rect.get_center().is_equal_approx(portal.position),
		"Nanman exit trigger stays centered on the doorway")
