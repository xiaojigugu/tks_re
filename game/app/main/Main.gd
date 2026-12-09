extends Node

const DialogueScript := preload("res://features/ui/DialogueBox.gd")
const FaderScript := preload("res://features/ui/Fader.gd")
const GameMenuScript := preload("res://features/ui/GameMenu.gd")
const ShopUIScript := preload("res://features/ui/ShopUI.gd")
const TitleScreenScript := preload("res://features/ui/TitleScreen.gd")
const MinigameUIScript := preload("res://features/ui/MinigameUI.gd")
const EndingScreenScript := preload("res://features/ui/EndingScreen.gd")
const FloatTextScript := preload("res://features/ui/FloatText.gd")
const GameCursorScript := preload("res://features/ui/GameCursor.gd")

# Main.tscn 是组合根；固定结构、绘制层序和界面意图信号由场景持有。
@onready var map_host: Node2D = %MapHost
@onready var ui_layer: CanvasLayer = %UILayer
@onready var game_cursor: GameCursorScript = %GameCursor
@onready var gamepad_controls: Node = %GamepadControls
@onready var dialogue: DialogueScript = %Dialogue
@onready var float_text: FloatTextScript = %FloatText
@onready var fader: FaderScript = %Fader
@onready var game_menu: GameMenuScript = %GameMenu
@onready var shop_ui: ShopUIScript = %ShopUI
@onready var battle_ui: BattleScene = %Battle
@onready var minigame_ui: MinigameUIScript = %Minigame
@onready var ending_ui: EndingScreenScript = %Ending
@onready var title_screen: TitleScreenScript = %Title
@onready var diagnostics: MainDiagnostics = %Diagnostics
@onready var touch_controls: TouchControls = get_node_or_null("%TouchControls")
var play_driver: PlayScript:
	get: return diagnostics.play_driver
var current_map: MapScene:
	set(value):
		if current_map != null and is_instance_valid(current_map) and current_map != value:
			GameState.capture_active_map_runtime()
		if value == null:
			GameState.set_active_map(null)
		current_map = value
		if value != null:
			GameState.set_active_map(value)
		if is_instance_valid(diagnostics):
			diagnostics.set_current_map(value)
var changing := false

## 现有 play_harness 的三个入口直接转发到诊断组件。
var _play_started: bool:
	get: return diagnostics._play_started
var play_spec: String:
	get: return diagnostics.play_spec
	set(value): diagnostics.play_spec = value

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	battle_ui.finished.connect(_on_battle_finished)
	_setup_input()
	gamepad_controls.configure(self)
	if touch_controls != null:
		touch_controls.configure(self)
	diagnostics.configure(dialogue, fader, game_menu, shop_ui, battle_ui, minigame_ui, ending_ui, float_text, game_cursor)
	diagnostics.parse_environment()
	_setup_window()
	DisplayServer.window_set_title("三国群侠传 · 重制版")
	if diagnostics.boot_requested():
		# SANGUO_NEWGAME=1 走完整新游戏（含片头/三仙开场），用于截取剧情画面；
		# 其余调试钩子默认跳过片头直接进指定场景。
		_start_new_game(OS.get_environment("SANGUO_NEWGAME") != "1")
	else:
		_show_title()

func _setup_window() -> void:
	if OS.has_feature("android") or OS.has_feature("ios"):
		return
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var max_height := usable.size.y - 56
	var max_width := usable.size.x - 24
	var height := mini(max_height, int(max_width * 3.0 / 4.0))
	var width := int(height * 4.0 / 3.0)
	var window_size := Vector2i(width, height)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(window_size)
	DisplayServer.window_set_position(usable.position + (usable.size - window_size) / 2)

func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _show_title() -> void:
	title_screen.open()

func _start_new_game(debug_spawn: bool) -> void:
	GameState.reset_new_game()
	diagnostics.apply_new_game_overrides()
	# 正常新游戏由原版 Black 场景及其剧情脚本决定后续流转。
	var location := diagnostics.initial_location(debug_spawn)
	var start_scene: int = location.scene
	var spawn: Vector2i = location.spawn
	title_screen.hide()
	if fader != null and fader.has_method("clear"):
		fader.clear()
	get_tree().paused = false
	changing = false
	# 新游戏跳过三页开场旁白，直接进入初始地图。
	if not debug_spawn and GameState.intro_stage == 0:
		GameState.intro_stage = 2
	_mount_scene(start_scene, spawn, 0)

func _on_title_load(slot: int) -> void:
	title_screen.hide()
	if not GameState.load_game(slot):
		_show_title()
		return
	if fader != null and fader.has_method("clear"):
		fader.clear()
	get_tree().paused = false
	changing = false
	_mount_scene(GameState.current_scene, GameState.player_pos, GameState.player_dir)

func _on_title_continue() -> void:
	game_menu.open("load")

func _on_title_load_cancelled() -> void:
	_show_title()

func _on_title_quit() -> void:
	await Audio.shutdown()
	get_tree().quit()

func _on_menu_load_requested() -> void:
	if fader != null and fader.has_method("clear"):
		fader.clear()
	changing = false
	_mount_scene(GameState.current_scene, GameState.player_pos, GameState.player_dir)

func _on_menu_member_dismissed(member_id: int) -> void:
	if current_map == null or not is_instance_valid(current_map):
		return
	var linked := int(GameData.warpc(member_id).get("entity_link", 0))
	if linked > 0:
		current_map.restore_entity_at_origin(linked)

func _on_menu_travel_denied() -> void:
	float_text.push(8, 18, 60, true, true)

## 地图 = 独立场景（`res://features/world/map/scenes/map_NNN.tscn`，全部继承 MapScene.tscn）。
## 换地图就是换场景实例：不再对同一个 MapScene 反复 load_scene 改内部状态。
func _mount_scene(scene_id: int, spawn: Vector2i, direction: int) -> void:
	# 原版切场景会停掉旧地图留下的长音效，避免拖入新场景。
	Audio.stop_all_sfx()
	if battle_ui != null:
		battle_ui.cancel()
	if current_map != null and is_instance_valid(current_map):
		map_host.remove_child(current_map)
		current_map.queue_free()
		current_map = null
	if TouchControls.is_touch_enabled():
		Assets.clear_visual_cache()
	var scene_path := MapScene.scene_path_for(scene_id)
	if not ResourceLoader.exists(scene_path):
		push_error("Main: no map scene for scene %d (%s)" % [scene_id, scene_path])
		return
	var map_scene: PackedScene = load(scene_path)
	var map = map_scene.instantiate()
	map.name = "Map"
	map.setup(dialogue, fader, shop_ui, battle_ui, minigame_ui, ending_ui, game_menu)
	map.float_text = float_text
	# 原版指针在 Main 里只有一份（0x8242C8 等全局），地图只负责决定块号。
	map.game_cursor = game_cursor
	if game_cursor != null:
		# 进入地图才接管指针（Cur.JVG）；标题/菜单仍用系统指针。
		game_cursor.set_active(true)
	map_host.add_child(map)
	map.scene_change_requested.connect(_on_scene_change_requested)
	map.game_over_requested.connect(_on_game_over)
	current_map = map
	map.enter(spawn, direction)
	diagnostics._log_hero_cha("after-mount")
	var music := GameState.music_for_scene(scene_id)
	if music < 0:
		music = GameData.scene_default_music(scene_id)
	if music >= 0:
		Audio.play_bgm(music)
	else:
		Audio.stop_bgm()

func _on_battle_finished(result: int) -> void:
	# -2 是 WarData 允许的战败，由剧本继续；只有 0（必败）退回标题。
	if result == 0:
		_on_game_over()

func _on_game_over() -> void:
	if changing:
		return
	changing = true
	if is_instance_valid(current_map):
		current_map._abort_scripts_and_walks()
	await _return_to_title()
	changing = false

func _on_scene_change_requested(scene_id: int, x: int, y: int, direction: int,
	final_x: int = -1, final_y: int = -1) -> void:
	if changing:
		return
	changing = true
	call_deferred("_apply_scene_change", scene_id, x, y, direction, final_x, final_y)

func _apply_scene_change(scene_id: int, x: int, y: int, direction: int,
	final_x: int = -1, final_y: int = -1) -> void:
	var spawn_x := final_x if final_x >= 0 else x
	var spawn_y := final_y if final_y >= 0 else y
	print("ChangeScene -> ", scene_id, " primary=(", x, ",", y, ") spawn=(",
		spawn_x, ",", spawn_y, ") dir=", direction)
	if fader != null and fader.has_method("fade_out"):
		await fader.fade_out(Color.BLACK, 0.16)
	_mount_scene(scene_id, Vector2i(spawn_x, spawn_y), direction)
	if fader != null and fader.has_method("fade_in"):
		await fader.fade_in(Color.BLACK, 0.2)
	changing = false

func _on_ending_closed() -> void:
	if current_map != null and is_instance_valid(current_map):
		map_host.remove_child(current_map)
		current_map.queue_free()
		current_map = null
	MapScene.clear_navigation_cache()
	Audio.stop_all_sfx()
	if game_cursor != null:
		game_cursor.set_active(false)
	Audio.stop_bgm()
	if fader != null and fader.has_method("clear"):
		fader.clear()
	get_tree().paused = false
	_show_title()

func _return_to_title() -> void:
	if battle_ui != null:
		battle_ui.cancel()
	if current_map != null and is_instance_valid(current_map):
		map_host.remove_child(current_map)
		current_map.queue_free()
		current_map = null
	MapScene.clear_navigation_cache()
	Audio.stop_all_sfx()
	# 回到标题就交还系统指针（Cur.JVG 只在有地图时接管）。
	if game_cursor != null:
		game_cursor.set_active(false)
	Audio.stop_bgm()
	if fader != null and fader.has_method("clear"):
		fader.clear()
	get_tree().paused = false
	_show_title()

func _setup_input() -> void:
	# 方向动作用手柄原生轴/十字键驱动 Input.get_vector，保证摇杆推住时能连续走；
	# 其余界面统一走 GamepadControls 的按键桥。
	_add_action("move_up", [KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add_action("move_down", [KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add_action("move_left", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_add_action("move_right", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	# B 同时是取消；剧情播放时才轮询 skip_cutscene，对话框/菜单打开时不会误触。
	_add_action("skip_cutscene", [KEY_ESCAPE], [JOY_BUTTON_B], [])
	_add_action("open_menu", [KEY_TAB], [JOY_BUTTON_START], [])

func _add_action(action: StringName, keys: Array, buttons: Array = [], axes: Array = []) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		_add_action_event(action, event)
	for button in buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		_add_action_event(action, event)
	for axis in axes:
		var event := InputEventJoypadMotion.new()
		event.axis = int(axis[0])
		event.axis_value = float(axis[1])
		_add_action_event(action, event)
	if action.begins_with("move_"):
		InputMap.action_set_deadzone(action, 0.35)

func _add_action_event(action: StringName, candidate: InputEvent) -> void:
	for event in InputMap.action_get_events(action):
		if event.is_match(candidate, true):
			return
	InputMap.action_add_event(action, candidate)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_F11:
			get_viewport().set_input_as_handled()
			_toggle_fullscreen()
			return
	if title_screen != null and title_screen.visible:
		return
	if ending_ui != null and ending_ui.visible:
		return
	if minigame_ui != null and minigame_ui.visible:
		return
	if shop_ui != null and shop_ui.visible:
		return
	if game_menu == null or game_menu.visible or changing:
		return
	if battle_ui != null and battle_ui.visible:
		return
	if dialogue != null and dialogue.visible:
		return
	if current_map == null or not is_instance_valid(current_map):
		return
	if not current_map.vm_scripts.is_empty():
		return
	var wants_menu := false
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		wants_menu = mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT
	elif event.is_action_pressed("open_menu"):
		wants_menu = true
	if wants_menu:
		get_viewport().set_input_as_handled()
		game_menu.open()

func _process(delta: float) -> void:
	# 保留 Main 先于地图的调试顺序；Diagnostics 本身不注册第二个 _process。
	diagnostics.tick(delta)

func _on_unpaused_frame(delta: float) -> void:
	# 此同步信号对应原主循环内的同一时点，开菜单/读档帧也保持原计时。
	if title_screen == null or not title_screen.visible:
		GameState.play_seconds += delta
