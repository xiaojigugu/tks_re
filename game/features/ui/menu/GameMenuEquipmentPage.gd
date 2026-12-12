class_name GameMenuEquipmentPage
extends GameMenuPage

func _draw() -> void:
	if _state == null:
		return
	if _is_pet_selected():
		_draw_pet_equipment()
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_equip_handpainted()
	else:
		_draw_equip()

func _draw_pet_equipment() -> void:
	_portrait_begin()
	var pet := _selected_pet()
	var equipment: Dictionary = pet.get("equipment", {})
	_state.equip_slot = clampi(_state.equip_slot, 0, 2)
	var rows := _equip_candidates([2, 3, 4][_state.equip_slot])
	_state.equip_row = clampi(_state.equip_row, 0, maxi(0, rows.size() - 1))
	_state.equip_scroll = 0
	if _sprites != null and _sprites.handpainted != null:
		_paint_page("装 备", "灵兽 · %s" % _actor_name(), "seal_party")
		for i in 3:
			var rect := Rect2(EQUIP_TAB_X + EQUIP_TAB_STEP * i,
				EQUIP_TAB_Y, EQUIP_TAB_W, EQUIP_TAB_H)
			_paint_asset("cat_tab_selected" if _state.equip_slot == i else "cat_tab_%d" % i, rect)
			_paint_centered_text(["护 腕", "护 甲", "项 圈"][i], rect.position + rect.size * 0.5, 10,
				HandpaintedUI.GOLD_BRIGHT if _state.equip_slot == i else HandpaintedUI.INK, "body")
		_paint_card(Rect2(218, 83, 247, 365))
		for row in mini(12, rows.size()):
			var item_id := int(rows[row])
			var row_y := 90.0 + row * 31.0
			var selected := row == _state.equip_row
			if selected:
				_paint_asset("brush_selected_row", Rect2(221, row_y - 12, 240, 26), Color(1, 1, 1, 0.82))
			_paint_row_text(String(PetEquipment.item(item_id).get("name", GameData.item_name(item_id))), 264, row_y + 1, 11, HandpaintedUI.INK, "title", selected)
		_paint_card(Rect2(468, 83, 158, 365))
		_paint_section_label("当前装备", Vector2(480, 104), 72)
		for i in 3:
			var y := 133.0 + 39.0 * i
			var item_id := int(equipment.get(String(PetEquipment.SLOTS[i]), -1))
			_paint_row_text(["护腕", "护甲", "项圈"][i], 480, y, 10, HandpaintedUI.CINNABAR, "title")
			_paint_row_text(String(PetEquipment.item(item_id).get("name", "未装备")), 530, y, 10, HandpaintedUI.INK_SOFT, "body")
		if _state.detail_item >= 0:
			var detail := PetEquipment.item(_state.detail_item)
			if not detail.is_empty():
				_paint_text(String(detail.get("name", "")), Vector2(480, 280), 13, HandpaintedUI.INK, "title", true)
				_paint_wrapped(PetEquipment.description_text(_state.detail_item), Vector2(480, 304), 136, 10, HandpaintedUI.INK_SOFT, "body", 8)
		return
	_panel(38, 465, 64, 15)
	_panel(35, 478, 55, 12)
	_text("装备 · %s" % _actor_name(), 153, 80, 16, 18)
	_draw_category_tabs(["护腕", "护甲", "项圈"], _state.equip_slot, 230, 51,
		_state.hover_equip_tab)
	for i in 3:
		var item_id := int(equipment.get(String(PetEquipment.SLOTS[i]), -1))
		_blit(62 + i * 2, 483, 60 + 39 * i)
		_text(String(PetEquipment.item(item_id).get("name", "空")), 512, 60 + 39 * i, 16, 14)
	for row in mini(12, rows.size()):
		var item_id := int(rows[row])
		var selected := row == _state.equip_row
		var y := 85.0 + 31.0 * row
		if selected:
			_blit(82, 261, y - 2, 15.0 / 32.0)
		_text(String(PetEquipment.item(item_id).get("name", GameData.item_name(item_id))), 265, y, 2 if selected else 16)
	if _state.detail_item >= 0:
		_text(String(PetEquipment.item(_state.detail_item).get("name", "")), 486, 236, 16, 14)
		MenuFont.draw_wrapped(self, PetEquipment.description_text(_state.detail_item), 486, 260, 140, 16,
			MenuFont.palette(16), 420)

func _draw_equip() -> void:
	_portrait_begin()
	var character := _character()
	_panel(38, 465, 64, 15)
	_blit(34, 215, 48)
	_panel(35, 478, 55, 12)

	var equipment: Array = character.get("equipment", [])
	for i in 4:
		var frame: int = 2 * [0, 1, 2, 2][i] + 62
		if _state.equip_slot == i:
			_blit(83, 480, 39 * i + 58, 15.0 / 32.0)
		_portrait_blit(frame, 483, 39 * i + 60)
		var item_id := int(equipment[i]) if i < equipment.size() else -1
		_text("空" if item_id <= 0 else GameData.item_name(item_id), 512, 39 * i + 60, 1 if item_id <= 0 else 16)

	var category: int = [2, 3, 4, 4][clampi(_state.equip_slot, 0, 3)]
	var slot_index: int = _state.equip_slot if _state.equip_slot != 3 else 2
	_draw_category_tabs(["武器", "防具", "飾品"], slot_index, 230, 51,
		_state.hover_equip_tab)

	var rows := _equip_candidates(category)
	_state.equip_row = clampi(_state.equip_row, 0, maxi(0, rows.size() - 1))
	_state.equip_scroll = clampi(_state.equip_scroll, 0, maxi(0, rows.size() - 12))
	if _state.equip_row < _state.equip_scroll:
		_state.equip_scroll = _state.equip_row
	if _state.equip_row >= _state.equip_scroll + 12:
		_state.equip_scroll = _state.equip_row - 11

	for row in mini(12, maxi(0, rows.size() - _state.equip_scroll)):
		var item_id := int(rows[_state.equip_scroll + row])
		var selected := _state.equip_scroll + row == _state.equip_row
		var icon := int(GameData.item(item_id).get("icon", -1))
		if icon >= 0:
			_blit(icon + 130, 225, 31 * row + 85)
		if selected:
			_blit(82, 261, 31 * row + 83, 15.0 / 32.0)
		_text(GameData.item_name(item_id), 265, 31 * row + 85, 2 if selected else 16)
		var remaining := _data.equipment_remaining(item_id)
		_text("装备中" if remaining <= 0 else "×%d" % remaining,
			414, 31 * row + 85, 16, 12)

	if _state.equip_scroll > 0:
		_blit(21, 426, 42)
	if _state.equip_scroll + 12 < rows.size():
		_blit(22, 446, 47)

	var selected_index := _state.equip_row
	var selected_item := int(rows[selected_index]) \
		if selected_index >= 0 and selected_index < rows.size() else -1
	var current_id := int(equipment[clampi(_state.equip_slot, 0, 3)])
	for i in 8:
		# 422268：同件装备差值为零，无候选时也显示零。
		var delta := _item_stat(selected_item, i) - _item_stat(current_id, i) \
			if selected_item > 0 else 0
		_text(String(STAT_LABELS[i][0]) + ":", 486, 240 + 28 * i, 16)
		_text("%+d" % delta if delta != 0 else "0", 556, 240 + 28 * i, 16)
		if delta > 0:
			_blit(36, 610, 28 * i + 246)
		elif delta < 0:
			_blit(37, 610, 28 * i + 246)

	if _state.detail_item >= 0 and rows.has(_state.detail_item):
		var row_index := rows.find(_state.detail_item) - _state.equip_scroll
		# 按住右键查看说明时列表可能滚走，越界行不画 Mu 158 面板。
		if row_index >= 0 and row_index < mini(12, rows.size()):
			_draw_item_description(_state.detail_item, row_index, 83)

func _draw_equip_handpainted() -> void:
	_portrait_begin()
	var character := _character()
	_paint_page("装 备", "装备 · %s" % GameData.character_name(_member_id()),
		"seal_party")

	var slot_index: int = _state.equip_slot if _state.equip_slot != 3 else 2
	var categories := ["武 器", "防 具", "饰 品"]
	for i in 3:
		var rect := Rect2(EQUIP_TAB_X + EQUIP_TAB_STEP * i, EQUIP_TAB_Y,
			EQUIP_TAB_W, EQUIP_TAB_H)
		_paint_asset("cat_tab_selected" if slot_index == i
			else "cat_tab_%d" % i, rect)
		_paint_centered_text(categories[i],
			rect.position + rect.size * 0.5, 10,
			HandpaintedUI.GOLD_BRIGHT if slot_index == i
			else HandpaintedUI.INK, "body")

	_paint_card(Rect2(468, 64, 158, 158))
	var equipment: Array = character.get("equipment", [])
	for i in 4:
		var y := 78.0 + 39.0 * i
		var row_center_y := y + 1.0
		if _state.equip_slot == i:
			_paint_asset("brush_selected_row",
				Rect2(473, y - 12, 147, 27), Color(1, 1, 1, 0.68))
		var frame: int = [62, 64, 66, 66][i]
		_paint_mu_icon(frame, Rect2(477, row_center_y - 11, 22, 22))
		var item_id := int(equipment[i]) if i < equipment.size() else -1
		_paint_row_text("空" if item_id <= 0 else GameData.item_name(item_id),
			505, row_center_y, 10,
			HandpaintedUI.INK_SOFT if item_id <= 0 else HandpaintedUI.INK,
			"body")

	var category: int = [2, 3, 4, 4][clampi(_state.equip_slot, 0, 3)]
	var rows := _equip_candidates(category)
	_state.equip_row = clampi(_state.equip_row, 0, maxi(0, rows.size() - 1))
	_state.equip_scroll = clampi(_state.equip_scroll, 0,
		maxi(0, rows.size() - 12))
	if _state.equip_row < _state.equip_scroll:
		_state.equip_scroll = _state.equip_row
	if _state.equip_row >= _state.equip_scroll + 12:
		_state.equip_scroll = _state.equip_row - 11

	_paint_card(Rect2(218, 83, 247, 365))
	for row in mini(12, maxi(0, rows.size() - _state.equip_scroll)):
		var item_id := int(rows[_state.equip_scroll + row])
		var row_y := 90.0 + 31.0 * row
		var row_center_y := row_y + 1.0
		var selected := _state.equip_scroll + row == _state.equip_row
		if selected:
			_paint_asset("brush_selected_row",
				Rect2(221, row_y - 12, 240, 26), Color(1, 1, 1, 0.82))
		var icon := int(GameData.item(item_id).get("icon", -1))
		if icon >= 0:
			_paint_mu_icon(icon + 130,
				Rect2(225, row_center_y - 10, 20, 20))
		_paint_row_text(GameData.item_name(item_id), 264, row_center_y,
			12, HandpaintedUI.INK, "title", selected)
		var remaining := _data.equipment_remaining(item_id)
		_paint_row_text("装备中" if remaining <= 0 else "×%d" % remaining,
			424, row_center_y, 9, HandpaintedUI.INK_SOFT, "number")

	if _state.equip_scroll > 0:
		_paint_arrow(Vector2(452, 101), -1)
	if _state.equip_scroll + 12 < rows.size():
		_paint_arrow(Vector2(452, 438), 1)

	_paint_card(Rect2(468, 230, 158, 218))
	_paint_section_label("属性", Vector2(480, 250), 72)
	var selected_item := -1
	if _state.equip_row >= 0 and _state.equip_row < rows.size():
		selected_item = int(rows[_state.equip_row])
	var current_id := int(equipment[clampi(_state.equip_slot, 0, 3)])
	for i in 8:
		var delta := _item_stat(selected_item, i) - _item_stat(current_id, i) \
			if selected_item > 0 else 0
		var y := 270.0 + 22.0 * i
		var row_center_y := y - 4.0
		_paint_row_text("%s" % STAT_LABELS[i][0], 480, row_center_y, 10,
			HandpaintedUI.INK_SOFT, "body")
		_paint_row_text("%+d" % delta if delta != 0 else "0",
			540, row_center_y, 11,
			HandpaintedUI.CINNABAR if delta < 0 else HandpaintedUI.INK,
			"number")
		if delta > 0:
			draw_circle(Vector2(602, row_center_y), 3.0, HandpaintedUI.JADE)
		elif delta < 0:
			draw_circle(Vector2(602, row_center_y), 3.0, HandpaintedUI.CINNABAR)
	if _state.detail_item >= 0 and rows.has(_state.detail_item):
		_paint_nine("menu_detail_note", Rect2(468, 230, 158, 218), 38)
		_paint_text(GameData.item_name(_state.detail_item), Vector2(480, 252), 13,
			HandpaintedUI.INK, "title", true)
		_paint_wrapped(GameData.item_description(_state.detail_item),
			Vector2(480, 280), 134, 10, HandpaintedUI.INK_SOFT, "body", 10)
		var extra := GameData.item_extra_description(_state.detail_item)
		if not extra.strip_edges().is_empty():
			_paint_text(extra, Vector2(480, 420), 9, HandpaintedUI.CINNABAR, "body")
