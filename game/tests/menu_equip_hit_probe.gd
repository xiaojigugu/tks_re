extends Control
## BUG-077：装备页右侧属性面板 `(556,250)` 的 hover/click 不得穿透到候选列表。
##
## 真实 `GameMenu.tscn` + 真实 autoload + 隔离存档。事件按 Canvas 的真实输入入口
## 投递：先断言 Canvas 全屏可命中且 `gui_input` 确实连到 `_on_canvas_input`
## （即鼠标落点会被路由到该函数），再把事件直接交给该函数。
## 事件直接交给已核对的信号目标；视口级输入另由菜单输入探针覆盖。
##
## 同时在修复后钉住不能被破坏的行为：候选列表 hover/click、装备槽选择、
## 滚动、右键说明按下/拖动/松开。
##
## 运行：SANGUO_SAVE_ROOT=/tmp/... godot --headless --path game tests/menu_equip_hit_probe.tscn

var checks := 0
var errors: Array[String] = []
var menu: GameMenu

func _ready() -> void:
	var save_root := OS.get_environment("SANGUO_SAVE_ROOT")
	if save_root.is_empty():
		# 没有显式隔离根时退回系统临时目录：仍与玩家默认存档目录隔离，
		# 便于用 godot_run_headless（不传环境变量）直接跑。
		save_root = OS.get_temp_dir().path_join("sanguo_menu_equip_probe")
		print("[probe] SANGUO_SAVE_ROOT unset; using ", save_root)
	GameState.save_root = save_root.path_join("menu_equip_hit_probe")
	if DirAccess.make_dir_recursive_absolute(GameState.save_root) != OK:
		_fail("无法创建临时存档目录 " + GameState.save_root)
		_finish()
		return
	menu = $GameMenu
	GameState.reset_new_game()
	GameState.add_character(1)
	GameState.add_character(11)
	GameState.party.assign([0, 1, 11])
	GameState.money = 100000
	for category in 6:
		var picked := 0
		for item_id in GameData.item_records.keys():
			if int(GameData.item(int(item_id)).get("tab_code", -1)) == category:
				GameState.add_item(int(item_id), 10)
				picked += 1
				if picked >= 15:
					break
	menu.open("equip")
	await get_tree().process_frame
	await get_tree().process_frame
	print("[probe] viewport=", get_viewport().get_visible_rect().size,
		" canvas_rect=", menu.get_node("%Canvas").get_global_rect(), " menu_visible=", menu.visible)
	await _run()
	await _finish()

func _run() -> void:
	_check("open_on_equip_page", menu._page, 3)
	var canvas: Control = menu.get_node("%Canvas")
	_check("canvas_covers_property_point", canvas.get_global_rect().has_point(Vector2(556, 250)))
	_check("canvas_covers_list_point", canvas.get_global_rect().has_point(Vector2(300, 250)))
	_check("canvas_accepts_mouse", canvas.mouse_filter != Control.MOUSE_FILTER_IGNORE)
	var routed := false
	for connection in canvas.gui_input.get_connections():
		if connection["callable"].get_method() == "_on_canvas_input":
			routed = true
	_check("gui_input_routes_to_handler", routed)
	menu._equip_slot = 0
	menu._equip_row = 0
	menu._equip_scroll = 0
	menu._detail_item = -1
	menu._refresh_pages()
	await get_tree().process_frame

	var rows: Array = menu._equip_candidates([2, 3, 4, 4][clampi(menu._equip_slot, 0, 3)])
	_check("has_candidates_7plus", rows.size() >= 7, true)

	# ---- 1. 属性面板不参与行命中 ----
	_check("row_at_property_is_none", menu._row_at(Vector2(556, 250)), -1)
	_check("row_at_slot_column_is_none", menu._row_at(Vector2(500, 250)), -1)

	# ---- 2. 真实 hover：属性区不动选中行 ----
	var hover_before := menu._equip_row
	_push_motion(Vector2(556, 250))
	await get_tree().process_frame
	_check("hover_property_keeps_row", menu._equip_row, hover_before)

	# ---- 3. 真实 click：属性区不换装、不选行 ----
	var slot := clampi(menu._equip_slot, 0, 3)
	var equip_before: Array = GameState.character(menu._member_id()).get("equipment", []).duplicate()
	var inv_before := GameState.items.duplicate(true)
	_push_click(Vector2(556, 250))
	await get_tree().process_frame
	_check("click_property_keeps_equipment",
		GameState.character(menu._member_id()).get("equipment", []), equip_before)
	_check("click_property_keeps_inventory", GameState.items, inv_before)
	_check("click_property_keeps_row", menu._equip_row, hover_before)

	# ---- 4. 候选列表仍可用：hover 选行 ----
	_push_motion(Vector2(300, 250))
	await get_tree().process_frame
	_check("hover_list_selects_row5", menu._equip_row, clampi(5 + menu._equip_scroll, 0, rows.size() - 1))
	_check("hover_keeps_attribute_panel_visible", menu._detail_item, -1)
	_check("shadow_sword_name", GameData.item_name(306), "杀影剑")
	_check("shadow_sword_attack_stat", menu._item_stat(306, 0), 4)
	_check("shadow_sword_hit_stat", menu._item_stat(306, 2), 18)

	# ---- 5. 候选列表仍可用：click 换装（选一个与当前不同的候选）----
	var target_row := 2
	var target_item := int(rows[target_row + menu._equip_scroll])
	if target_item == int(equip_before[slot]):
		target_row = 3
		target_item = int(rows[target_row + menu._equip_scroll])
	_push_click(Vector2(300, 85 + 31 * target_row))
	await get_tree().process_frame
	_check("click_list_equips_target",
		int(GameState.character(menu._member_id()).get("equipment", [])[slot]), target_item)
	_check("click_list_sets_row", menu._equip_row, target_row + menu._equip_scroll)

	# ---- 6. 装备槽选择仍可用 ----
	for slot_index in 4:
		_push_click(Vector2(500, 39 * slot_index + 70))
		await get_tree().process_frame
		_check("slot_click_%d" % slot_index, menu._equip_slot, slot_index)

	# ---- 7. 滚动仍可用 ----
	var row_before_scroll := menu._equip_row
	menu._scroll(1)
	await get_tree().process_frame
	_check("scroll_moves_row", menu._equip_row >= row_before_scroll, true)
	menu._equip_row = 0
	menu._equip_scroll = 0
	menu._refresh_pages()

	# ---- 8. 右键说明：按住显示、hover 换行跟随、松手/移出立即消失 ----
	menu._equip_slot = 0
	menu._refresh_pages()
	menu._detail_item = -1
	menu._equip_detail_held = false
	_push_button(Vector2(300, 250), MOUSE_BUTTON_RIGHT, true)
	await get_tree().process_frame
	var pressed_row := menu._row_at(Vector2(300, 250))
	var pressed_item := menu._row_item(pressed_row)
	_check("detail_pressed_sets_item", menu._detail_item, pressed_item)
	_check("detail_pressed_holds", menu._equip_detail_held)
	_push_motion(Vector2(300, 281))
	await get_tree().process_frame
	var dragged_item := menu._row_item(menu._row_at(Vector2(300, 281)))
	_check("detail_drag_follows_row", menu._detail_item, dragged_item)
	# 原版：松开右键立即消失。
	_push_button(Vector2(300, 281), MOUSE_BUTTON_RIGHT, false)
	await get_tree().process_frame
	_check("detail_release_hides", menu._detail_item, -1)
	_check("detail_release_stops_hold", menu._equip_detail_held, false)
	# 按住期间把指针移出列表行：说明立即消失，不停留在上一行。
	_push_button(Vector2(300, 250), MOUSE_BUTTON_RIGHT, true)
	await get_tree().process_frame
	_check("detail_second_row_shows", menu._detail_item, pressed_item)
	_push_motion(Vector2(556, 250))
	await get_tree().process_frame
	_check("detail_motion_outside_hides", menu._detail_item, -1)
	_push_button(Vector2(556, 250), MOUSE_BUTTON_RIGHT, false)
	# 左键仍可清除按住中的说明。
	_push_button(Vector2(300, 250), MOUSE_BUTTON_RIGHT, true)
	await get_tree().process_frame
	_check("detail_before_left_click", menu._detail_item, pressed_item)
	_push_click(Vector2(300, 250))
	await get_tree().process_frame
	_check("detail_left_click_clears", menu._detail_item, -1)
	_check("detail_left_click_ends_hold", menu._equip_detail_held, false)

	# ---- 9. 属性区右键不产生说明项（也不崩）----
	_push_button(Vector2(556, 250), MOUSE_BUTTON_RIGHT, true)
	await get_tree().process_frame
	_check("detail_property_click_has_no_item", menu._detail_item, -1)
	_check("detail_property_click_closes_menu", not menu.visible)
	_push_button(Vector2(556, 250), MOUSE_BUTTON_RIGHT, false)
	menu.open("equip")

	# ---- 10. 装备页三个分类页签可点击（BUG：命中表里原先没有它们）----
	# 手绘页签几何 = (230 + 61*i, 51, 59, 24)，与 GameMenuPage 的共享常量同源。
	menu._detail_item = -1
	menu._equip_detail_held = false
	menu._equip_slot = 0
	menu._refresh_pages()
	_check("equip_tab_hit_armor", menu._equip_tab_at(Vector2(296, 60)), 1)
	_check("equip_tab_hit_accessory", menu._equip_tab_at(Vector2(380, 60)), 2)
	_check("equip_tab_hit_weapon", menu._equip_tab_at(Vector2(240, 60)), 0)
	_check("equip_tab_hit_miss", menu._equip_tab_at(Vector2(420, 60)), -1)

	_push_click(Vector2(296, 60))          # 防具
	await get_tree().process_frame
	_check("equip_tab_click_selects_armor", menu._equip_slot, 1)
	_push_click(Vector2(380, 60))          # 飾品
	await get_tree().process_frame
	_check("equip_tab_click_selects_accessory", menu._equip_slot, 2)
	# 饰品占两个装备槽（[2,3,4,4]）：当前在第 3 槽时点饰品页签不能把槽挪回 2。
	menu._equip_slot = 3
	_push_click(Vector2(380, 60))
	await get_tree().process_frame
	_check("equip_tab_accessory_keeps_slot3", menu._equip_slot, 3)
	_push_click(Vector2(240, 60))          # 武器
	await get_tree().process_frame
	_check("equip_tab_click_selects_weapon", menu._equip_slot, 0)
	_check("equip_tab_click_resets_row", menu._equip_row, 0)

	# 页签点击不得换装、不得改动背包。
	var equip_after_tabs: Array = GameState.character(menu._member_id()).get("equipment", []).duplicate()
	_push_click(Vector2(296, 60))
	await get_tree().process_frame
	_check("equip_tab_click_keeps_equipment",
		GameState.character(menu._member_id()).get("equipment", []), equip_after_tabs)

	# hover：指针落在页签上要写入 hover 状态并重绘，移开要复位。
	_push_motion(Vector2(296, 60))
	await get_tree().process_frame
	_check("equip_tab_hover_sets_state", menu._state.hover_equip_tab, 1)
	_push_motion(Vector2(300, 250))
	await get_tree().process_frame
	_check("equip_tab_hover_clears", menu._state.hover_equip_tab, -1)

	# 原版音效 id 常量（证据见 tests/menu_equip_sfx_probe.gd）。
	_check("equip_confirm_sfx_id", GameMenu.EQUIP_CONFIRM_SFX, 5)
	_check("equip_tab_sfx_ids", str(GameMenu.EQUIP_TAB_SFX), str([23, 7]))

func _push_motion(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	menu._on_canvas_input(motion)

func _push_click(position: Vector2) -> void:
	_push_button(position, MOUSE_BUTTON_LEFT, true)
	_push_button(position, MOUSE_BUTTON_LEFT, false)

func _push_button(position: Vector2, button: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.global_position = position
	event.button_index = button
	event.pressed = pressed
	menu._on_canvas_input(event)

func _check(label: String, actual: Variant, expected: Variant = true) -> void:
	checks += 1
	if str(actual) != str(expected):
		errors.append("%s actual=%s expected=%s" % [label, str(actual), str(expected)])

func _fail(message: String) -> void:
	errors.append(message)

func _finish() -> void:
	Input.flush_buffered_events()
	await get_tree().process_frame
	await get_tree().process_frame
	if menu != null and is_instance_valid(menu):
		menu.close()
		menu.queue_free()
	await get_tree().process_frame
	await Audio.shutdown()
	if errors.is_empty():
		print("MENU_EQUIP_HIT PASS checks=", checks)
	else:
		print("MENU_EQUIP_HIT FAIL checks=", checks, " errors=", errors.size())
		for error in errors:
			print("  - ", error)
	get_tree().quit(0 if errors.is_empty() else 1)
