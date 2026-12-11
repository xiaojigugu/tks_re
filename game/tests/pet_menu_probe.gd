extends Node

const MENU_SCENE := preload("res://features/ui/GameMenu.tscn")

var checks := 0
var errors: Array[String] = []
var menu: GameMenu

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_environment("SANGUO_SAVE_ROOT").is_empty():
		push_error("pet_menu_probe requires isolated saves")
		get_tree().quit(2)
		return
	GameState.reset_new_game()
	GameState.counters[GameState.COUNTER_BEASTS] = 500
	var pet := GameState.add_pet(140, 167, 6, "青岚")
	menu = MENU_SCENE.instantiate()
	add_child(menu)
	for frame in 5:
		await get_tree().process_frame
	menu.open("status")
	await get_tree().process_frame
	var pet_species := BeastCatalog.species(140)
	var pet_portrait_id := int(GameData.warpc(int(pet_species.get("warpc_id", -1))).get(
		"portrait", -1))
	_check("pet_portrait_texture", GameData.portrait_texture(pet_portrait_id,
		GameData.PORTRAIT_FA_SMALL) != null, true)
	if menu._sprites.handpainted != null:
		var chrome_layer = menu._chrome._portrait_layer
		_check("pet_roster_portrait_layer", chrome_layer != null, true)
		if chrome_layer != null:
			var portrait_count: int = chrome_layer._entries.size()
			_check("pet_roster_portrait_count", portrait_count, 1)
			menu._chrome.queue_redraw()
			await get_tree().process_frame
			_check("pet_roster_portrait_no_accumulation",
				chrome_layer._entries.size(), portrait_count)
	var pet_roster_y := GameMenuPage.ROSTER_PET_TOP \
		if menu._sprites.handpainted != null else 378.0
	_check("six_menu_pages", GameMenu.PAGE_KEYS, ["status", "skills", "items", "equip", "party", "system"])
	_check("system_tab_is_last", menu._tab_at(Vector2(512, 20)), 5)
	_check("no_pet_page_node", menu._pages.get_child_count(), 6)
	_check("pet_roster_hit", menu._pet_roster_at(Vector2(40, pet_roster_y + 2)), 0)
	menu._on_click(Vector2(40, pet_roster_y + 2))
	_check("pet_selection_shared", menu._state.selected_is_pet, true)
	_check("pet_selection_index", menu._state.pet_index, 0)
	_check("status_uses_pet", menu._actor_name(), "青岚")
	menu._page = 1
	menu._refresh_pages()
	menu._on_skill_click(Vector2(240, 145))
	_check("pet_skill_learned", pet.get("learned_skills", []).size(), 1)
	menu._page = 3
	GameState.add_item(9001, 1)
	menu._on_equip_click(Vector2(280, 85))
	_check("pet_equipment_equipped", int(pet["equipment"][PetEquipment.BRACELET]), 9001)
	GameState.add_item(9002, 1)
	var pet_equipment_rows := menu._equip_candidates(2)
	var detail_row_y := 90.0 + 31.0 * pet_equipment_rows.find(9002) \
		if menu._sprites.handpainted != null else 83.0 + 31.0 * pet_equipment_rows.find(9002)
	menu._handle_right_click(Vector2(280, detail_row_y))
	_check("pet_equipment_right_click_opens_detail", menu._detail_item, 9002)
	_check("pet_equipment_right_click_holds_detail", menu._equip_detail_held, true)
	menu._page = 2
	GameState.add_item(101, 1)
	pet["hp"] = 1
	var item_y := 155.0 if menu._sprites.handpainted != null else 105.0
	menu._on_item_click(Vector2(285, item_y))
	_check("pet_item_uses_shared_page", menu._state.confirmation_kind, 6)
	menu._confirm_pending_action(true)
	_check("pet_item_restores_hp", int(pet["hp"]) > 1)
	menu._page = 4
	menu._state.team_tab = 2
	menu._refresh_pages()
	menu._on_party_click(GameMenuPartyPage.PET_ACTION_RECTS[0].get_center())
	_check("party_page_sets_active_pet", GameState.active_pet_uid, int(pet["pet_uid"]))
	_check("pet_team_actions_ignore_character_tabs", menu._state.team_tab, 2)
	menu._on_party_click(GameMenuPartyPage.PET_ACTION_RECTS[2].get_center())
	_check("party_page_release_opens_confirmation", menu._state.confirmation_kind, 5)
	menu._confirm_pending_action(true)
	_check("party_page_release_removes_pet", GameState.pets.size(), 0)
	_check("party_page_release_clears_pet_selection", menu._state.selected_is_pet, false)
	menu.queue_free()
	await get_tree().process_frame
	print("PET_MENU ", "PASS" if errors.is_empty() else "FAIL", " checks=", checks, " errors=", errors.size())
	for error in errors:
		push_error(error)
	get_tree().quit(0 if errors.is_empty() else 1)

func _check(label: String, actual: Variant, expected: Variant = true) -> void:
	checks += 1
	if actual != expected:
		errors.append("%s actual=%s expected=%s" % [label, str(actual), str(expected)])
