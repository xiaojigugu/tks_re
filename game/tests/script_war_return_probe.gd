extends Node
## Exercise the interpreter return boundary in Main; formal combat is replayed separately.

const MAIN := preload("res://app/main/Main.tscn")
const DEFINE_ID := 655294466
var _checks := 0
var _errors := 0
var _game_over_requests := 0
var _main: Node

class BattleReturnFixture extends Node:
	var visible := false
	var result := 0
	var opened_id := -1
	var locked_during_open := false
	var map: MapScene

	func open(id: int) -> int:
		opened_id = id
		locked_during_open = map.input_locked
		await get_tree().process_frame
		return result

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("SCRIPT_WAR_RETURN FAIL ", description)

func _record_game_over() -> void:
	_game_over_requests += 1

func _case(result: int, has_else: bool, battle_id: int = 57) -> void:
	_main.fader.clear()
	_main.changing = false
	_main.title_screen.hide()
	_main._mount_scene(82, Vector2i(563, 409), 1)
	var map: MapScene = _main.current_map
	map.set_process(false)
	map.game_over_requested.connect(_record_game_over)
	var fixture := BattleReturnFixture.new()
	fixture.result = result
	fixture.map = map
	add_child(fixture)
	map.battle_ui = fixture
	GameState.set_flag(400, 0)
	GameState.set_flag(401, 0)
	var body := "War(%d){SetFlag(400,1)}" % battle_id
	if has_else:
		body += "Else{SetFlag(400,2)}"
	body += "\nSetFlag(401,1)\nPlayerAct(1)\nEnd(0)\n"
	GameData.defines[DEFINE_ID] = {"body": body}
	ScriptVM._ast_cache.erase(DEFINE_ID)
	var previous_requests := _game_over_requests
	map._start_script(DEFINE_ID, 2357, 1)
	await get_tree().create_timer(0.65, true, false, true).timeout
	var label := "battle=%d result=%d else=%s " % [battle_id, result, has_else]
	var fatal := result == 0 and (int(GameData.battle(battle_id).get("flags", 0)) & 2) == 0
	_check(fixture.opened_id == battle_id and fixture.locked_during_open,
		label + "opens the battle with normal input locking")
	var expected := 0 if fatal else (1 if result == 1 else (2 if has_else else 0))
	_check(GameState.get_flag(400) == expected, label + "takes the correct script branch")
	_check(GameState.get_flag(401) == (0 if fatal else 1),
		label + "only continuing games execute subsequent commands")
	_check(_game_over_requests == previous_requests + int(fatal),
		label + "ends the game only for defeats the battle does not permit")
	_check((_main.current_map == null and _main.title_screen.visible) if fatal else \
		(is_instance_valid(map) and _main.current_map == map \
		and not _main.title_screen.visible), label + "mounts the expected map or title")
	var pilot = _main.diagnostics.get_node("StoryPilot")
	_check(not pilot._safe_to_save() if fatal else (is_instance_valid(map) \
		and not map.input_locked and pilot._safe_to_save()),
		label + "permits saves only after nonfatal returns")
	if is_instance_valid(map):
		map.battle_ui = _main.battle_ui
	fixture.queue_free()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := OS.get_environment("SANGUO_SAVE_ROOT")
	if root.is_empty():
		push_error("script_war_return_probe requires isolated saves")
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_SCENE", "82")
	OS.set_environment("SANGUO_STORY_RUN", root.path_join("pilot"))
	_main = MAIN.instantiate()
	add_child(_main)
	for frame in 8:
		await get_tree().process_frame
	_check(int(GameData.battle(57).get("flags", -1)) == 2,
		"original Huang Zhong battle explicitly permits defeat")
	_check(int(GameData.battle(0).get("flags", -1)) == 0,
		"original mandatory battle retains fatal defeat")
	await _case(1, true)
	await _case(-1, true)
	await _case(0, false)
	await _case(0, true)
	await _case(0, true, 0)
	# 豆兵练功 War(9)：允许战败且没有 Else，输了接着执行 War 块后的指令。
	await _case(0, false, 9)
	GameData.defines.erase(DEFINE_ID)
	ScriptVM._ast_cache.erase(DEFINE_ID)
	# 真实 BattleScene 收尾会发出 finished(0)；Main 不能抢在剧本 Else 分支之前回标题。
	if _main.current_map == null:
		_main._mount_scene(82, Vector2i(563, 409), 1)
	_main.changing = false
	_main.current_map.set_process(false)
	var mounted: MapScene = _main.current_map
	_main.battle_ui.finished.emit(0)
	await get_tree().create_timer(0.65, true, false, true).timeout
	_check(is_instance_valid(mounted) and _main.current_map == mounted \
		and not _main.title_screen.visible,
		"battle finished(0) alone does not send Main to the title")
	# The explicit game-over signal retains its existing Main lifecycle.
	_main.changing = false
	_main.current_map.set_process(false)
	_main.current_map.request_game_over()
	await get_tree().create_timer(0.65, true, false, true).timeout
	_check(_main.current_map == null and _main.title_screen.visible,
		"explicit game over still returns Main to the title")
	print("SCRIPT_WAR_RETURN ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)
