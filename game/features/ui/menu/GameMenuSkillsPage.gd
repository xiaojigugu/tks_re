class_name GameMenuSkillsPage
extends GameMenuPage

const SKILL_ELEMENTS := preload("res://features/world/weather/SkillElements.gd")
const WEATHER_ELEMENT_COLORS: Dictionary = {
	"火": Color("#f28c55"),
	"水": Color("#71b9eb"),
	"冰": Color("#8ce4ed"),
	"雷": Color("#f3d66d"),
	"風": Color("#92d7a8"),
	"毒": Color("#bc91dc"),
	"土": Color("#c7a16c"),
	"光": Color("#f5e6a1"),
	"暗": Color("#aa9bd7"),
}

func _draw() -> void:
	if _state == null:
		return
	if _is_pet_selected():
		_draw_pet_skills()
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_skills_handpainted()
	else:
		_draw_skills()

func _draw_pet_skills() -> void:
	_portrait_begin()
	var pet := _selected_pet()
	var options := PetSkills.options_for_species(int(pet.get("species_id", -1)))
	var learned: Array = pet.get("learned_skills", [])
	_state.skill_row = clampi(_state.skill_row, 0, maxi(0, options.size() - 1))
	_state.skill_scroll = 0
	if _sprites != null and _sprites.handpainted != null:
		_paint_page("技 能", "灵兽 · %s" % _actor_name(), "seal_party")
		_paint_text("兽元 %d" % GameState.get_counter(GameState.COUNTER_BEASTS),
			Vector2(360, 83), 11, HandpaintedUI.CINNABAR, "number")
		_paint_card(Rect2(151, 142, 280, 306))
		for row in options.size():
			var skill_id := int(options[row])
			var skill: Dictionary = PetSkills.get_skill(skill_id)
			var cost := GameState.pet_skill_learn_cost(int(pet.get("pet_uid", -1)), skill_id)
			var selected := row == _state.skill_row
			var row_y := 157.0 + 31.0 * row
			if selected:
				_paint_asset("brush_selected_row", Rect2(152, row_y - 13, 268, 26), Color(1, 1, 1, 0.82))
			_paint_row_text(String(skill.get("name", "")), 170, row_y, 12, HandpaintedUI.INK, "title", selected)
			_paint_row_text("已学" if learned.has(skill_id) else ("%d 兽元" % maxi(0, cost)),
				330, row_y, 10, HandpaintedUI.JADE if learned.has(skill_id) else HandpaintedUI.CINNABAR, "number", selected)
		_paint_card(Rect2(438, 58, 188, 390))
		_paint_section_label("灵兽技能", Vector2(451, 78), 86)
		if options.is_empty():
			_paint_text("尚无可学技能", Vector2(451, 112), 11, HandpaintedUI.INK_SOFT, "body")
		else:
			var skill_id := int(options[_state.skill_row])
			var skill := PetSkills.get_skill(skill_id)
			_paint_text(String(skill.get("name", "")), Vector2(451, 112), 14, HandpaintedUI.INK, "title", true)
			_paint_wrapped(String(skill.get("description", "选择技能可学习")), Vector2(451, 140), 160, 10, HandpaintedUI.INK_SOFT, "body", 8)
			_paint_text("已学技能", Vector2(451, 286), 10, HandpaintedUI.CINNABAR, "title")
			var learned_names: PackedStringArray = []
			for learned_id in learned:
				learned_names.append(String(PetSkills.get_skill(int(learned_id)).get("name", "")))
			_paint_wrapped("、".join(learned_names), Vector2(451, 306), 160, 10, HandpaintedUI.INK_SOFT, "body", 5)
		return
	_panel(12, 220, 139, 15)
	_panel(13, 452, 303, 15)
	_text("技能 · %s" % _actor_name(), 153, 80, 16, 18)
	for row in options.size():
		var skill_id := int(options[row])
		var skill: Dictionary = PetSkills.get_skill(skill_id)
		var cost := GameState.pet_skill_learn_cost(int(pet.get("pet_uid", -1)), skill_id)
		var y := 145.0 + 31.0 * row
		if row == _state.skill_row:
			_blit(80, 228, y - 2, 15.0 / 32.0)
		_text(String(skill.get("name", "")), 240, y, 2 if row == _state.skill_row else 16)
		_text("已学" if learned.has(skill_id) else "%d 兽元" % maxi(0, cost), 390, y, 16, 12)

func _draw_skills() -> void:
	_portrait_begin()
	var character := _character()
	var rows := _learnable_skills(_state.skill_category, _state.skill_focus)
	_state.skill_row = clampi(_state.skill_row, 0, maxi(0, rows.size() - 1))
	_state.skill_scroll = clampi(_state.skill_scroll, 0, maxi(0, rows.size() - 10))
	_state.skill_scroll = mini(_state.skill_scroll, _state.skill_row)
	if _state.skill_row >= _state.skill_scroll + 10:
		_state.skill_scroll = _state.skill_row - 9

	_panel(16, 247, 67, 15)
	_panel(8, 209, 45, 10)
	_blit(7, 210, 50)
	_panel(11, 214, 55, 13)
	_panel(12, 220, 139, 15)
	_panel(13, 452, 303, 15)
	_panel(14, 335, 59, 15)

	for i in 4:
		if _state.skill_focus == i:
			_blit(20, 42 * i + 219, 98)
			_portrait_blit(58 + i, 42 * i + 220, 99)
		else:
			_portrait_blit(58 + i, 42 * i + 220, 99)
			_portrait_blit(17, 42 * i + 220, 99, 15.0 / 32.0)

	var slots: Array = character.get("skill_slots", [])
	for i in 6:
		if _state.skill_focus == i + 4:
			_blit(20, 443, 35 * i + 65)
		_portrait_blit(SKILL_SLOT_ICONS[i], 445, 35 * i + 65)
		var skill_id := int(slots[i]) if i < slots.size() else -1
		if skill_id >= 0:
			var slot_skill_type := int(GameData.skill(skill_id).get("type", 0))
			var color := 1 if slot_skill_type != GameState.skill_slot_type(i) else 16
			_panel(15, 485, 35 * i + 69, 10)
			_text(GameData.skill_name(skill_id), 486, 35 * i + 70, color)

	_text("技能点数", 235, 60, 16)
	_text("%6d" % int(character.get("jp", 0)), 331, 60, 16)

	var visible_rows := mini(10, maxi(0, rows.size() - _state.skill_scroll))
	for row in visible_rows:
		var entry: Array = rows[_state.skill_scroll + row]
		var skill_id := int(entry[0])
		var state := int(entry[1])
		var selected := _state.skill_scroll + row == _state.skill_row
		if selected:
			_blit(80, 228, 31 * row + 143, 15.0 / 32.0)
		var disabled := state == 30
		if _state.skill_focus < 4:
			disabled = int(_character().get("jp", 0)) \
				< GameState.learn_skill_cost(_member_id(), skill_id)
		var color := 2 if selected else 16
		# 组头（sub_count>0，如「武术技能」）在原版列表里固定用红色标题行
		if int(GameData.skill(skill_id).get("sub_count", -1)) > 0:
			color = 2
		if disabled:
			color = 1
		if SKILL_ELEMENTS.has_weather_damage(skill_id):
			_draw_weather_marker(SKILL_ELEMENTS.element(skill_id),
				Vector2(233, 31 * row + 153))
		var name := GameData.skill_display_name(skill_id)
		if _state.skill_focus < 4:
			var cost := GameState.learn_skill_cost(_member_id(), skill_id)
			_text(_skill_name_field(name), 240, 31 * row + 145, color)
			_text_right(str(cost), 408, 31 * row + 145, color)
		else:
			_text(name, 240, 31 * row + 145, color)

	if _state.skill_scroll > 0:
		_blit(21, 390, 98)
	if _state.skill_scroll + 10 < rows.size():
		_blit(22, 410, 103)

	var desc_id := -1
	if _state.skill_row >= 0 and _state.skill_row < rows.size():
		desc_id = int(rows[_state.skill_row][0])
	if desc_id >= 0:
		var record := GameData.skill(desc_id)
		if not record.is_empty():
			var description := GameData.skill_description(desc_id)
			if SKILL_ELEMENTS.has_weather_damage(desc_id):
				description = "天气适性 · %s系\n%s" % [
					SKILL_ELEMENTS.element(desc_id), description]
			MenuFont.draw_wrapped(self, description, 453, 305, 150, 16,
				MenuFont.palette(16), 452)

func _draw_weather_marker(element: String, center: Vector2) -> void:
	var element_color: Color = WEATHER_ELEMENT_COLORS.get(element, Color("#b8d9cb"))
	draw_circle(center, 4.0, Color("#e8d9b8"))
	draw_circle(center, 2.5, element_color)

func _draw_skills_handpainted() -> void:
	_portrait_begin()
	var character := _character()
	var rows := _learnable_skills(_state.skill_category, _state.skill_focus)
	_state.skill_row = clampi(_state.skill_row, 0, maxi(0, rows.size() - 1))
	_state.skill_scroll = clampi(_state.skill_scroll, 0,
		maxi(0, rows.size() - 10))
	_state.skill_scroll = mini(_state.skill_scroll, _state.skill_row)
	if _state.skill_row >= _state.skill_scroll + 10:
		_state.skill_scroll = _state.skill_row - 9

	_paint_page("技 能", "技能 · %s" % _actor_name(),
		"seal_party")
	_paint_text("技能点", Vector2(360, 76), 10,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % int(character.get("jp", 0)), Vector2(410, 76),
		13, HandpaintedUI.CINNABAR, "number")

	for i in 4:
		var rect := Rect2(SKILL_TAB_X + SKILL_TAB_STEP * i, SKILL_TAB_Y,
			SKILL_TAB_W, SKILL_TAB_H)
		_paint_asset("cat_tab_selected" if _state.skill_focus == i
			else "cat_tab_%d" % i, rect)
		_paint_mu_icon(58 + i, Rect2(rect.position + Vector2(7, 8),
			Vector2(26, 26)))

	_paint_card(Rect2(151, 142, 280, 306))
	var visible_rows := mini(10, maxi(0, rows.size() - _state.skill_scroll))
	for row in visible_rows:
		var entry: Array = rows[_state.skill_scroll + row]
		var skill_id := int(entry[0])
		var state := int(entry[1])
		var selected := _state.skill_scroll + row == _state.skill_row
		var row_y := 157.0 + 31.0 * row
		var row_center_y := row_y
		if selected:
			_paint_asset("brush_selected_row",
				Rect2(152, row_y - 13, 268, 26), Color(1, 1, 1, 0.82))
		var disabled := state == 30
		if _state.skill_focus < 4:
			disabled = int(character.get("jp", 0)) \
				< GameState.learn_skill_cost(_member_id(), skill_id)
		var color := HandpaintedUI.INK
		if int(GameData.skill(skill_id).get("sub_count", -1)) > 0:
			color = HandpaintedUI.CINNABAR
		if disabled:
			color = Color("#A58C70")
		if SKILL_ELEMENTS.has_weather_damage(skill_id):
			_draw_weather_marker(SKILL_ELEMENTS.element(skill_id),
				Vector2(166, row_center_y))
		else:
			draw_circle(Vector2(166, row_center_y), 2.3,
				Color("#8E7658") if not disabled else Color("#B8A88B"))
		var name := GameData.skill_display_name(skill_id)
		_paint_row_text(name, 181, row_center_y, 12, color, "title", selected)
		if _state.skill_focus < 4:
			_paint_row_text("%d" % GameState.learn_skill_cost(
				_member_id(), skill_id), 398, row_center_y, 11, color,
				"number", selected)

	if _state.skill_scroll > 0:
		_paint_arrow(Vector2(416, 153), -1)
	if _state.skill_scroll + 10 < rows.size():
		_paint_arrow(Vector2(416, 434), 1)

	_paint_card(Rect2(438, 58, 188, 244))
	_paint_section_label("技能槽", Vector2(451, 76), 70)
	var slots: Array = character.get("skill_slots", [])
	for i in 6:
		var row_center_y := SKILL_SLOT_TOP + SKILL_SLOT_STEP * i
		if _state.skill_focus == i + 4:
			_paint_asset("brush_selected_row",
				Rect2(445, row_center_y - 13, 173, 27),
				Color(1, 1, 1, 0.72))
		_paint_mu_icon(SKILL_SLOT_ICONS[i],
			Rect2(446, row_center_y - 10, 20, 20))
		var skill_id := int(slots[i]) if i < slots.size() else -1
		if skill_id >= 0:
			var slot_skill_type := int(GameData.skill(skill_id).get("type", 0))
			var color := HandpaintedUI.INK_SOFT \
				if slot_skill_type == GameState.skill_slot_type(i) \
				else HandpaintedUI.CINNABAR
			_paint_row_text(GameData.skill_name(skill_id), 474,
				row_center_y, 10, color, "body")
		else:
			_paint_row_text("—", 474, row_center_y, 10,
				Color("#B8A88B"), "body")

	_paint_card(Rect2(438, 306, 188, 142))
	var desc_id := -1
	if _state.skill_row >= 0 and _state.skill_row < rows.size():
		desc_id = int(rows[_state.skill_row][0])
	if desc_id < 0:
		_paint_text("选择技能", Vector2(451, 330), 13,
			HandpaintedUI.INK_SOFT, "title")
		_paint_text("查看说明与消耗", Vector2(451, 348), 10,
			HandpaintedUI.INK_SOFT, "body")
		return
	var description := GameData.skill_description(desc_id)
	if SKILL_ELEMENTS.has_weather_damage(desc_id):
		description = "天气适性 · %s系\n%s" % [
			SKILL_ELEMENTS.element(desc_id), description]
	_paint_text(GameData.skill_name(desc_id), Vector2(451, 327), 13,
		HandpaintedUI.INK, "title", true)
	_paint_text("技能说明", Vector2(451, 344), 9,
		HandpaintedUI.CINNABAR, "body")
	_paint_wrapped(description, Vector2(451, 370), 163, 10,
		HandpaintedUI.INK_SOFT, "body", 6)

## 原版 sub_418C90：`wvsprintfA("%-10.10s%4d")` —— 名字按字节补空格到 10 字节，
## 消耗占 4 位紧跟其后（名字全/半角不同→消耗列随字节数浮动）。这里按字符近似补齐。
func _skill_name_field(name: String) -> String:
	var used := 0
	var out := ""
	for ch in name:
		var width := 1 if ch.unicode_at(0) < 0x80 else 2
		if used + width > 10:
			break
		out += ch
		used += width
	while used < 10:
		out += " "
		used += 1
	return out + " "
