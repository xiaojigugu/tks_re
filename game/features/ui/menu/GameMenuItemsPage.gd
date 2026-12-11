class_name GameMenuItemsPage
extends GameMenuPage

func _draw() -> void:
	if _state == null:
		return
	if _is_pet_selected():
		_draw_items_for_pet()
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_items_handpainted()
	else:
		_draw_items_legacy()

func _draw_items_for_pet() -> void:
	if _sprites != null and _sprites.handpainted != null:
		_draw_items_handpainted()
		return
	_draw_items_legacy()
	_text("治疗对象：%s" % _actor_name(), 478, 88, 2)

func _draw_items_legacy() -> void:
	_blit(25, 221, 48)
	_blit(33, 216, 85)
	_panel(26, 246, 428, 10)
	_blit(206, 450, 430)
	_draw_category_tabs(["藥品", "道具", "武器", "防具", "飾品", "特殊"],
		_state.item_category, 229, 53)
	if _is_pet_selected() or _state.pet_item_target_uid >= 0:
		var target_pet := _selected_pet() if _is_pet_selected() \
			else GameState.pet_by_uid(_state.pet_item_target_uid)
		if not target_pet.is_empty():
			_text("治療對象：%s" % String(target_pet.get("display_name", "宠物")),
				478, 88, 2)

	var rows := _inventory_rows(_state.item_category)
	_state.item_row = clampi(_state.item_row, 0, maxi(0, rows.size() - 1))
	_state.item_scroll = clampi(_state.item_scroll, 0, maxi(0, rows.size() - 10))
	if _state.item_row < _state.item_scroll:
		_state.item_scroll = _state.item_row
	if _state.item_row >= _state.item_scroll + 10:
		_state.item_scroll = _state.item_row - 9

	for row in mini(10, maxi(0, rows.size() - _state.item_scroll)):
		var item_id := int(rows[_state.item_scroll + row])
		var selected := _state.item_scroll + row == _state.item_row
		var icon := int(GameData.item(item_id).get("icon", -1))
		if icon >= 0:
			_blit(icon + 130, 235, 31 * row + 105)
		if selected:
			_blit(81, 281, 31 * row + 103, 15.0 / 32.0)
		var color := 1 if _inventory_item_disabled(item_id) else (2 if selected else 16)
		_text(GameData.item_name(item_id), 285, 31 * row + 105, color)
		# 419458 的 "%-24.24s%3d" 数量段位于 285 + 24*12。
		_text("%3d" % int(GameState.item_count(item_id)), 573, 31 * row + 105, color)

	if _state.item_scroll > 0:
		_blit(21, 598, 48)
	if _state.item_scroll + 10 < rows.size():
		_blit(22, 618, 53)

	_text(str(GameState.money), 528, 440, 19)
	if _state.detail_item >= 0 and rows.has(_state.detail_item):
		var row_index := rows.find(_state.detail_item) - _state.item_scroll
		# 说明框只在悬停目标行确实可见时画，避免滚动后将 Mu 158 面板
		# 锚定到列表外的行。
		if row_index >= 0 and row_index < mini(10, rows.size()):
			_draw_item_description(_state.detail_item, row_index, 103)

func _draw_items_handpainted() -> void:
	_paint_nine("menu_sheet", Rect2(133, 55, 500, 403), 54)
	_paint_text("行 囊", Vector2(153, 88), 21, HandpaintedUI.INK,
		"title", true)
	_paint_divider(Vector2(190, 95), 70, 0.9)
	_paint_text("随 身 物 品  ·  %s" % [
			["药 品", "道 具", "武 器", "防 具", "饰 品", "特 殊"][
				clampi(_state.item_category, 0, 5)]],
		Vector2(153, 107), 10, HandpaintedUI.INK_SOFT, "body")
	_paint_center("seal_inventory", Vector2(603, 79), 0.24)

	var categories := ["药 品", "道 具", "武 器", "防 具", "饰 品", "特 殊"]
	for index in categories.size():
		var selected := index == _state.item_category
		var rect := Rect2(ITEM_TAB_X + index * ITEM_TAB_STEP, ITEM_TAB_Y,
			ITEM_TAB_W, ITEM_TAB_H)
		_paint_asset("cat_tab_selected" if selected else "cat_tab_%d" % index, rect)
		_paint_centered_text(categories[index], rect.position + rect.size * 0.5,
			10, HandpaintedUI.GOLD_BRIGHT if selected else HandpaintedUI.INK,
			"body")

	var rows := _inventory_rows(_state.item_category)
	_state.item_row = clampi(_state.item_row, 0, maxi(0, rows.size() - 1))
	_state.item_scroll = clampi(_state.item_scroll, 0, maxi(0, rows.size() - 10))
	if _state.item_row < _state.item_scroll:
		_state.item_scroll = _state.item_row
	if _state.item_row >= _state.item_scroll + 10:
		_state.item_scroll = _state.item_row - 9

	var list_top := 155.0
	var row_step := 27.0
	for row in mini(10, maxi(0, rows.size() - _state.item_scroll)):
		var item_id := int(rows[_state.item_scroll + row])
		var selected := _state.item_scroll + row == _state.item_row
		var row_y := list_top + row_step * row
		var row_center_y := row_y + 2.5
		if selected:
			_paint_asset("brush_selected_row",
				Rect2(151, row_y - 10, 294, 25), Color(1, 1, 1, 0.82))
		var icon := int(GameData.item(item_id).get("icon", -1))
		if icon >= 0:
			_paint_mu_icon(icon + 130,
				Rect2(159, row_center_y - 9, 18, 18))
		var disabled := _inventory_item_disabled(item_id)
		var color := Color("#A58C70") if disabled else HandpaintedUI.INK
		_paint_row_text(GameData.item_name(item_id), 184, row_center_y,
			12, color, "title", selected)
		_paint_row_text("%d" % int(GameState.item_count(item_id)),
			421, row_center_y, 12, HandpaintedUI.INK_SOFT,
			"number", selected)

	if _state.item_scroll > 0:
		_paint_arrow(Vector2(452, 144), -1)
	if _state.item_scroll + 10 < rows.size():
		_paint_arrow(Vector2(452, 411), 1)

	_draw_handpainted_item_note(_state.detail_item)
	_paint_center("coin", Vector2(149, 438), 0.22)
	_paint_text("银 两", Vector2(164, 435), 10, HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.money, Vector2(164, 449), 13,
		HandpaintedUI.INK, "number")
	_paint_text("悬停物品查看说明    ESC：返回", Vector2(463, 449), 10,
		HandpaintedUI.INK_SOFT, "body")

func _draw_handpainted_item_note(item_id: int) -> void:
	_paint_nine("menu_detail_note", Rect2(479, 117, 147, 257), 38)
	if item_id < 0:
		if _is_pet_selected() or _state.pet_item_target_uid >= 0:
			var target_pet := _selected_pet() if _is_pet_selected() \
				else GameState.pet_by_uid(_state.pet_item_target_uid)
			if not target_pet.is_empty():
				_paint_text("治疗对象", Vector2(491, 145), 13,
					HandpaintedUI.CINNABAR, "title")
				_paint_text(String(target_pet.get("display_name", "宠物")),
					Vector2(491, 164), 11, HandpaintedUI.INK, "body")
				_paint_text("选择治疗物品", Vector2(491, 185), 10,
					HandpaintedUI.INK_SOFT, "body")
				return
		_paint_text("悬停物品", Vector2(491, 145), 13, HandpaintedUI.INK_SOFT,
			"title")
		_paint_text("查看物品说明", Vector2(491, 163), 10,
			HandpaintedUI.INK_SOFT, "body")
		return
	_paint_text(GameData.item_name(item_id), Vector2(491, 142), 15,
		HandpaintedUI.INK, "title", true)
	var item := GameData.item(item_id)
	var category: String = ["药品", "道具", "武器", "防具", "饰品", "特殊"][
		clampi(_state.item_category, 0, 5)]
	_paint_text("%s  ·  持有 %d" % [category, GameState.item_count(item_id)],
		Vector2(491, 158), 10, HandpaintedUI.CINNABAR, "body")
	var icon := int(item.get("icon", -1))
	if icon >= 0:
		_paint_mu_icon(icon + 130, Rect2(490, 170, 38, 38))
	_paint_wrapped(GameData.item_description(item_id), Vector2(491, 225),
		124, 11, HandpaintedUI.INK_SOFT, "body", 6)
	var extra := GameData.item_extra_description(item_id)
	if not extra.strip_edges().is_empty():
		_paint_text(extra, Vector2(491, 300), 10, HandpaintedUI.CINNABAR,
			"body")
	_paint_divider(Vector2(552, 320), 110, 0.7)
