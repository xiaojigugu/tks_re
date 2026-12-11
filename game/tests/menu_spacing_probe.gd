extends Node
## 菜单各级页面的间距回归：页签缝、宠物栏行距、传送按钮行距与
## 物品页键盘/手柄确认几何。运行：
##   godot --headless --path game tests/menu_spacing_probe.tscn

const MENU_SCENE := preload("res://features/ui/GameMenu.tscn")
const TAB_GAP := 2.0

var _checks := 0
var _errors: Array[String] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := OS.get_environment("SANGUO_SAVE_ROOT")
	if root.is_empty():
		root = OS.get_temp_dir().path_join("sanguo_menu_spacing_probe")
	GameState.save_root = root.path_join("menu_spacing_probe")
	if DirAccess.make_dir_recursive_absolute(GameState.save_root) != OK:
		_fail("无法创建隔离存档目录")
		return
	GameState.reset_new_game()
	GameState.add_character(1)
	GameState.add_character(11)
	GameState.party.assign([0, 1, 11])
	GameState.add_item(8073, 1)
	GameState.add_pet(140, 167, 6, "青岚")
	GameState.add_pet(138, 456, 8, "朝露")

	var menu: GameMenu = MENU_SCENE.instantiate()
	add_child(menu)
	for frame in 4:
		await get_tree().process_frame

	_check("top_tab_gap",
		is_equal_approx(GameMenu.TOP_TAB_STEP - GameMenu.TOP_TAB_WIDTH, TAB_GAP))
	_check("item_tab_gap",
		is_equal_approx(GameMenuPage.ITEM_TAB_STEP - GameMenuPage.ITEM_TAB_W,
			TAB_GAP))
	_check("skill_tab_gap",
		is_equal_approx(GameMenuPage.SKILL_TAB_STEP - GameMenuPage.SKILL_TAB_W,
			TAB_GAP))
	_check("equip_tab_gap",
		is_equal_approx(GameMenuPage.EQUIP_TAB_STEP - GameMenuPage.EQUIP_TAB_W,
			TAB_GAP))
	_check("party_tab_gap",
		is_equal_approx(GameMenuPage.PARTY_TAB_STEP - GameMenuPage.PARTY_TAB_W,
			TAB_GAP))
	_check("save_tab_gap",
		is_equal_approx(GameMenuPage.SAVE_TAB_STEP - GameMenuPage.SAVE_TAB_W,
			TAB_GAP))

	var travel_first_bottom := GameMenuTravelPage.CHOICE_ORIGINS[0].y + 32.0
	var travel_second_top := GameMenuTravelPage.CHOICE_ORIGINS[2].y
	_check("travel_row_gap",
		is_equal_approx(travel_second_top - travel_first_bottom, TAB_GAP))
	_check("pet_roster_has_breathing_room",
		GameMenuPage.ROSTER_PET_STEP >= 40.0)

	var second_pet_point := Vector2(40,
		GameMenuPage.ROSTER_PET_TOP + GameMenuPage.ROSTER_PET_STEP + 4.0)
	_check("pet_roster_second_row_hit",
		menu._pet_roster_at(second_pet_point) == 1)

	var item_category := int(GameData.item(8073).get("tab_code", 0))
	menu.open("items")
	menu._item_category = item_category
	var rows := menu._inventory_rows(item_category)
	var row := rows.find(8073)
	_check("travel_item_is_visible_in_inventory", row >= 0)
	menu._item_row = maxi(0, row)
	menu._item_scroll = maxi(0, row)
	menu._activate()
	await get_tree().process_frame
	_check("item_activate_opens_confirmation",
		menu._confirmation_view.visible
			and menu._state.confirmation_kind == 2)
	menu._confirm_pending_action(false)
	menu.close()

	print("MENU_SPACING ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error("MENU_SPACING " + error)
	menu.queue_free()
	await get_tree().process_frame
	await Audio.shutdown()
	get_tree().quit(0 if _errors.is_empty() else 1)

func _check(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_errors.append(label)

func _fail(message: String) -> void:
	push_error("MENU_SPACING " + message)
	get_tree().quit(2)
