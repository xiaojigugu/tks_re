extends Node
## 真实 Main 上核对地图右键开菜单的守卫。
##
## 城镇地图会常驻 End(0) 环境脚本，vm_scripts 永远非空；开菜单不能用它
## 判断玩家不可操作。这里在场景 125 等待环境 VM 出现，再走真实视口输入：
##   1) 玩家可操作时，右键仍应打开 GameMenu。
##   2) player_act=false 或 input_locked=true 时，右键不应打开。

const MAIN_SCENE: PackedScene = preload("res://app/main/Main.tscn")
const RIGHT_CLICK_POS := Vector2(320, 240)

var checks := 0
var errors: Array[String] = []
var _main: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _run()
	print("MENU_OPEN_GUARD ", "PASS" if errors.is_empty() else "FAIL",
		" checks=", checks, " errors=", errors.size())
	for error in errors:
		push_error(error)
	await Audio.shutdown()
	get_tree().quit(0 if errors.is_empty() else 1)

func _run() -> void:
	OS.set_environment("SANGUO_SCENE", "125")
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	var map: MapScene = await _wait_for_map()
	_check("map_loaded", map != null)
	if map == null or map.player == null:
		await _cleanup_main()
		return

	_check("ambient_vm_present", await _wait_for_ambient_vm(map))
	_check("player_controllable", map.player_act and not map.input_locked)
	_check("can_open_menu_with_ambient_vm", map.can_open_menu())

	await _right_click()
	_check("right_click_opens_menu_with_ambient_vm", _main.game_menu.visible)
	if _main.game_menu.visible:
		_main.game_menu.close()
	await get_tree().process_frame

	map.player_act = false
	_check("menu_blocked_when_player_act_off", not map.can_open_menu())
	await _right_click()
	_check("right_click_ignored_when_player_act_off", not _main.game_menu.visible)
	map.player_act = true

	map.input_locked = true
	_check("menu_blocked_when_input_locked", not map.can_open_menu())
	await _right_click()
	_check("right_click_ignored_when_input_locked", not _main.game_menu.visible)
	map.input_locked = false

	await _cleanup_main()

func _wait_for_map() -> MapScene:
	for _frame in 240:
		var map := _main.get("current_map") as MapScene
		if map != null and map.player != null:
			return map
		await get_tree().process_frame
	return null

func _wait_for_ambient_vm(map: MapScene) -> bool:
	for _step in 50:
		if not map.vm_scripts.is_empty():
			return true
		await get_tree().create_timer(0.1).timeout
	return false

func _right_click() -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = pressed
		event.position = RIGHT_CLICK_POS
		event.global_position = RIGHT_CLICK_POS
		get_viewport().push_input(event, true)
		await get_tree().process_frame
	await get_tree().process_frame

func _check(label: String, actual: Variant, expected: Variant = true) -> void:
	checks += 1
	if actual != expected:
		errors.append("%s actual=%s expected=%s" % [label, str(actual), str(expected)])

func _cleanup_main() -> void:
	if _main != null and is_instance_valid(_main):
		if _main.game_menu.visible:
			_main.game_menu.close()
		var map := _main.get("current_map") as MapScene
		if map != null and is_instance_valid(map):
			map._abort_scripts_and_walks()
		_main.queue_free()
		_main = null
	await get_tree().process_frame
