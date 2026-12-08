extends Node
## 手柄输入回归：真实 Main + 真实 GameMenu/Dialogue/Battle，
## 用手柄事件走完整链路，覆盖 InputMap、按键桥、菜单导航、对话选项和战斗棋盘光标。

const MAIN := preload("res://app/main/Main.tscn")

var _checks := 0
var _errors := 0
var _main: Node
var _pad: Node
var _battle: BattleScene

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var save_root := OS.get_environment("SANGUO_SAVE_ROOT")
	if save_root.is_empty():
		save_root = OS.get_temp_dir().path_join("sanguo_gamepad_probe")
		OS.set_environment("SANGUO_SAVE_ROOT", save_root)
	DirAccess.make_dir_recursive_absolute(save_root)
	OS.set_environment("SANGUO_SCENE", "82")
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	OS.set_environment("SANGUO_TOUCH", "0")
	_main = MAIN.instantiate()
	add_child(_main)
	for _frame in 8:
		await get_tree().process_frame
	_main.current_map._abort_scripts_and_walks()
	_main.current_map.set_process(false)
	_pad = _main.gamepad_controls
	_battle = _main.battle_ui
	GameState.add_team_member(1)
	GameState.add_team_member(11)
	_test_bindings()
	await _test_map_axis()
	await _test_game_menu()
	await _test_menu_pages()
	await _test_save_and_system_nav()
	await _test_shop_nav()
	await _test_dialogue_choice()
	await _test_battle()
	await _test_minigame_pointer()
	for error in _errors:
		push_error(error)
	print("GAMEPAD_INPUT ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("GAMEPAD_INPUT FAIL ", description)

func _has_button(action: StringName, button: JoyButton) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadButton and event.button_index == button:
			return true
	return false

func _has_axis(action: StringName, axis: JoyAxis, value: float) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion and event.axis == axis \
				and is_equal_approx(event.axis_value, value):
			return true
	return false

func _test_bindings() -> void:
	_check(_has_button(&"move_left", JOY_BUTTON_DPAD_LEFT), "move_left has D-pad left")
	_check(_has_button(&"move_right", JOY_BUTTON_DPAD_RIGHT), "move_right has D-pad right")
	_check(_has_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0), "move_up has left-stick up")
	_check(_has_axis(&"move_down", JOY_AXIS_LEFT_Y, 1.0), "move_down has left-stick down")
	_check(_has_button(&"skip_cutscene", JOY_BUTTON_B), "skip_cutscene has B/back")
	_check(_has_button(&"open_menu", JOY_BUTTON_START), "open_menu has Start")
	_check(_pad != null, "GamepadControls is present in the real Main scene")

func _test_map_axis() -> void:
	await _joy_axis(JOY_AXIS_LEFT_X, 1.0)
	var vector := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	_check(vector.x > 0.5, "left stick drives the map move vector even though the bridge consumes it")
	await _joy_axis(JOY_AXIS_LEFT_X, 0.0)
	vector = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	_check(vector.length() < 0.01, "centering the stick stops map movement")

func _test_game_menu() -> void:
	var menu: GameMenu = _main.game_menu
	menu._party_index = 0
	await _tap_button(JOY_BUTTON_START)
	_check(menu.visible, "Start opens the game menu")
	_check(get_tree().paused, "opening the menu through the gamepad pauses the tree")
	var before := int(menu._party_index)
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(int(menu._party_index) == mini(before + 1, GameState.party.size() - 1),
		"D-pad down moves the menu selection")
	await _tap_button(JOY_BUTTON_B)
	_check(not menu.visible and not get_tree().paused, "B closes the game menu")
	menu.open("items")
	await get_tree().process_frame
	menu._item_category = 0
	await _tap_button(JOY_BUTTON_X)
	_check(menu._item_category == 1, "X switches the item category")
	await _tap_button(JOY_BUTTON_B)

func _test_menu_pages() -> void:
	var menu: GameMenu = _main.game_menu
	menu.open("skills")
	await get_tree().process_frame
	for _index in 4:
		await _tap_button(JOY_BUTTON_DPAD_RIGHT)
	_check(menu._skill_focus == 4, "D-pad right reaches the first skill slot")
	menu.close()
	menu.open("equip")
	await get_tree().process_frame
	menu._equip_slot = 0
	await _tap_button(JOY_BUTTON_DPAD_RIGHT)
	_check(menu._equip_slot == 1, "D-pad right switches the equipment slot")
	menu.close()

func _test_save_and_system_nav() -> void:
	var menu: GameMenu = _main.game_menu
	menu.open("save")
	await get_tree().process_frame
	_check(menu._save_mode == 2, "save page opens from code")
	_check(menu._state.hover == GameMenuSavePage.action_rect(0).get_center(),
		"save page starts on the first slot action")
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(menu._save_row == 1, "D-pad down moves to the next save slot")
	await _tap_button(JOY_BUTTON_DPAD_RIGHT)
	_check(menu._save_focus == 1 and menu._state.hover == GameMenuSavePage.cancel_rect(1).get_center(),
		"D-pad right selects the cancel button")
	await _tap_button(JOY_BUTTON_B)
	_check(menu.visible and menu._save_mode == 0 and menu._page == 5,
		"B leaves the save page back to the system page")
	await _tap_button(JOY_BUTTON_B)
	_check(not menu.visible, "a second B closes the menu")
	menu.open("system")
	await get_tree().process_frame
	_check(menu._page == 5 and menu._system_row == 0, "system page opens on the BGM row")
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(menu._system_row == 1, "D-pad down moves to the SFX row")
	var volume := int(GameState.get_var(2))
	await _tap_button(JOY_BUTTON_DPAD_RIGHT)
	_check(int(GameState.get_var(2)) == clampi(volume + 1, 1, 5),
		"D-pad right raises the focused audio volume")
	await _tap_button(JOY_BUTTON_B)
	_check(not menu.visible, "B closes the system page")

func _test_shop_nav() -> void:
	var shop: ShopUI = _main.shop_ui
	GameState.money = 1000000
	shop.open(0, 0)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(shop._active and shop.visible, "shop fixture opens")
	var before := int(shop._selected_index)
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(int(shop._selected_index) != before, "D-pad down moves the shop selection")
	for index in shop._visible_items().size():
		var item_id := int(shop._visible_items()[index])
		if GameData.item(item_id).get("price", 0) and GameState.item_count(item_id) < 80:
			shop._select_index(index)
			break
	await _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await _joy_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_check(shop._total > 0, "LT adds one unit to the shop order")
	var total_after_one := shop._total
	await _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_check(shop._total > total_after_one, "RT adds five units to the shop order")
	var total_after_five := shop._total
	await _tap_button(JOY_BUTTON_RIGHT_STICK)
	_check(shop._total > total_after_five, "R3 adds the 99-unit shortcut")
	await _tap_button(JOY_BUTTON_B)
	_check(not shop._active and not shop.visible, "B closes the shop")

func _test_dialogue_choice() -> void:
	var dialogue: DialogueBox = _main.dialogue
	var picked := [-1]
	var callback := func(index: int) -> void:
		picked[0] = index
	dialogue.choice_selected.connect(callback)
	dialogue.show_choice("手柄选项", ["第一项", "第二项"])
	await get_tree().process_frame
	_check(dialogue._choice_active and dialogue._choice_index == 0,
		"dialogue choices focus the first option")
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(dialogue._choice_index == 1, "D-pad down moves dialogue choice focus")
	await _tap_button(JOY_BUTTON_A)
	await get_tree().process_frame
	_check(int(picked[0]) == 1, "A confirms the focused dialogue choice")
	if dialogue.choice_selected.is_connected(callback):
		dialogue.choice_selected.disconnect(callback)

func _test_battle() -> void:
	_check(_battle._setup_battle(9), "battle fixture starts")
	_battle.show()
	_battle.black_fade.hide()
	_battle._state = "inspect"
	_battle.active = _battle.allies[0]
	_battle._refresh_all_ui()
	await get_tree().process_frame
	await _tap_button(JOY_BUTTON_A)
	await get_tree().process_frame
	_check(_battle._state == "menu", "A opens the battle command menu from inspect")
	var first := _focused_command()
	_check(first >= 0, "command menu focuses its first enabled command")
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	var second := _focused_command()
	_check(second >= 0 and second != first, "D-pad down moves command-menu focus")
	await _tap_button(JOY_BUTTON_B)
	_check(_battle._state == "inspect", "B cancels the command menu")
	await _tap_button(JOY_BUTTON_Y)
	_check(_battle._ui_hidden, "Y hides the battle interface")
	await _tap_button(JOY_BUTTON_Y)
	_check(not _battle._ui_hidden, "Y restores the battle interface")
	_battle._state = "menu"
	_battle._on_attack_pressed()
	_check(_battle._state == "select_target", "attack opens target selection")
	await _tap_button(JOY_BUTTON_DPAD_RIGHT)
	_check(_battle._pad_cursor_active and _battle.overlay.show_hover,
		"D-pad activates the battle board cursor")
	var cursor_before: Vector2i = _battle._pad_cell
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(_battle._pad_cell != cursor_before, "D-pad moves the battle board cursor")
	await _tap_button(JOY_BUTTON_B)
	_check(not _battle._pad_cursor_active, "B clears the battle board cursor")
	_battle._clear_commands()
	_battle.popup_panel.begin("测试列表")
	_battle.popup_panel.add_entry(1, "第一项", false, "说明一")
	_battle.popup_panel.add_entry(2, "第二项", false, "说明二")
	await get_tree().process_frame
	var popup_focus := get_viewport().gui_get_focus_owner()
	_check(popup_focus != null and _battle.popup_panel.is_ancestor_of(popup_focus),
		"battle choice popup focuses its first entry")
	await _tap_button(JOY_BUTTON_DPAD_DOWN)
	_check(get_viewport().gui_get_focus_owner() != popup_focus,
		"D-pad down moves battle popup focus")
	await _tap_button(JOY_BUTTON_B)
	_check(not _battle.popup_panel.visible, "B closes the battle popup")
	_check(_focused_command() >= 0, "closing the popup restores command-menu focus")
	_battle.cancel()

func _focused_command() -> int:
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or not focus.is_inside_tree():
		return -1
	return _battle.cmd_root._commands.get_children().find(focus)

func _test_minigame_pointer() -> void:
	_main.minigame_ui.show()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_pad.is_pointer_mode(), "minigame opens gamepad pointer mode")
	var before: Vector2 = _pad.pointer_position()
	await _joy_axis(JOY_AXIS_RIGHT_X, 1.0)
	await get_tree().create_timer(0.18).timeout
	await _joy_axis(JOY_AXIS_RIGHT_X, 0.0)
	_check(_pad.pointer_position().x > before.x, "right stick moves the virtual pointer")
	_main.minigame_ui.hide()
	await get_tree().process_frame
	_check(not _pad.is_pointer_mode(), "closing the minigame leaves pointer mode")

func _tap_button(button: JoyButton) -> void:
	await _joy_button(button, true)
	await _joy_button(button, false)
	await get_tree().process_frame

func _joy_button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	await get_tree().process_frame

func _joy_axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	await get_tree().process_frame
