class_name GameMenuChromePage
extends GameMenuPage

const TAB_X := 192.0
const TAB_Y := 6.0
const TAB_STEP := 64.0
const TAB_WIDTH := 62.0
const TAB_HEIGHT := 32.0

func _draw() -> void:
	if _state == null:
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_handpainted_tabs()
		_draw_handpainted_roster(_state.pet_index if _state.selected_is_pet else _state.party_index,
			Callable(), _state.selected_is_pet)
	else:
		_draw_tabs()
		_draw_roster()

func _draw_handpainted_tabs() -> void:
	var labels := ["状 态", "技 能", "物 品", "装 备", "队 伍", "系 统"]
	for index in labels.size():
		var selected := _state.page == index
		var rect := Rect2(TAB_X + TAB_STEP * index, TAB_Y,
			TAB_WIDTH, TAB_HEIGHT)
		_paint_nine("tab_selected" if selected else "tab_%d" % mini(index, 5),
			rect, 18)
		_paint_centered_text(labels[index],
			rect.position + Vector2(rect.size.x * 0.5, 17),
			12, HandpaintedUI.GOLD_BRIGHT if selected else HandpaintedUI.INK,
			"title")

func _draw_tabs() -> void:
	var labels := ["狀態", "技能", "物品", "裝備", "隊伍", "系統"]
	for j in labels.size():
		var selected := _state.page == j
		var rect := Rect2(TAB_X + TAB_STEP * j, TAB_Y, TAB_WIDTH, TAB_HEIGHT)
		var tab_frame := mini(j, 5)
		var texture := _mu(74 + tab_frame if selected else 68 + tab_frame)
		if texture != null:
			draw_texture_rect_region(texture, rect, Rect2(2, 2, 4, 30))
		draw_rect(rect, Color("#7894a3") if selected else Color("#aaa9a2"), false, 1.0)
		var label: String = labels[j]
		var width := MenuFont.text_width(label, 24) * MENU_TEXT_SCALE
		_text(label, rect.position.x + (rect.size.x - width) * 0.5,
			rect.position.y + 5, 16)

func _draw_roster() -> void:
	_portrait_begin()
	var party := GameState.party
	for row in mini(party.size(), 6):
		var member_id := int(party[row])
		var character := GameState.character(member_id)
		var name := GameData.character_name(member_id)
		var hp := int(character.get("hp", 0))
		var mp := int(character.get("mp", 0))
		var selected := not _state.selected_is_pet and row == _state.party_index
		var y := 40.0 + 52.0 * row
		var portrait := _mu(_portrait_frame(member_id))
		if selected:
			draw_rect(Rect2(3, y - 2, 129, 48), Color("#d9c78f", 0.48))
		if portrait != null:
			draw_texture_rect(portrait, Rect2(7, y, 38, 38), false,
				Color.WHITE if selected else Color(0.72, 0.72, 0.72, 1.0))
		_text(name, 50, y + 1, 19 if selected else 16, 14)
		_text("生 %d  内 %d" % [hp, mp], 50, y + 22,
			16 if selected else 1, 11)

	_text("灵 兽", 8, 357, 19, 14)
	for row in mini(GameState.pets.size(), PetRoster.MAX_PETS):
		var pet: Dictionary = GameState.pets[row]
		var y := 378.0 + 27.0 * row
		var selected := _state.selected_is_pet and row == _state.pet_index
		if selected:
			draw_rect(Rect2(3, y - 1, 129, 25), Color("#d9c78f", 0.48))
		var species := BeastCatalog.species(int(pet.get("species_id", -1)))
		var portrait := _mu(_portrait_frame(int(species.get("warpc_id", -1))))
		if portrait != null:
			draw_texture_rect(portrait, Rect2(8, y, 22, 22), false,
				Color.WHITE if selected else Color(0.72, 0.72, 0.72, 1.0))
		var active := int(pet.get("pet_uid", -1)) == GameState.active_pet_uid
		_text(String(pet.get("display_name", "灵兽")), 36, y + 2,
			19 if selected else 16, 11)
		_text("跟随" if active else "Lv.%d" % int(pet.get("level", 1)),
			94, y + 3, 2 if active else 16, 9)
