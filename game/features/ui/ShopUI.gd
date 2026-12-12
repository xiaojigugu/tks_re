class_name ShopUI
extends GameMenuPage
## 原版 4233C4..4251FC，Mu.JVG 的固定商店界面与暂存交易清单。

signal closed

const CATEGORY_TABS := {0: [0], 1: [1], 2: [2, 3], 3: [0, 1], 4: [4]}
const STOCK_MSEC := 600000
const SHOP_MONEY_CAP := 30000
const ROWS_PER_PAGE := 8
const QUANTITIES := [1, 5, 99]
const BUY_RECT := Rect2(400, 9, 110, 26)
const SELL_RECT := Rect2(520, 9, 110, 26)
const CONFIRM_RECT := Rect2(500, 384, 53, 27)
const CANCEL_RECT := Rect2(557, 384, 48, 27)
const PAINTED_BUY_RECT := Rect2(457, 57, 74, 29)
const PAINTED_SELL_RECT := Rect2(537, 57, 74, 29)
const PAINTED_CONFIRM_RECT := Rect2(494, 379, 58, 28)
const PAINTED_CANCEL_RECT := Rect2(555, 379, 58, 28)
const PAINTED_TAB_RECT_0 := Rect2(153, 96, 53, 20)
const PAINTED_TAB_RECT_1 := Rect2(206, 96, 53, 20)
const PAINTED_TAB_PREVIOUS_RECT := Rect2(267, 96, 16, 20)
const PAINTED_TAB_NEXT_RECT := Rect2(288, 96, 16, 20)
const PAINTED_PAGE_PREVIOUS_RECT := Rect2(309, 96, 16, 20)
const PAINTED_PAGE_NEXT_RECT := Rect2(329, 96, 16, 20)
const PAINTED_ROW_TOP := 135.0
const PAINTED_ROW_STEP := 27.0
const PAINTED_ROW_LEFT := 150.0
const PAINTED_ROW_RIGHT := 457.0
const PAINTED_QUANTITY_X := [387.0, 411.0, 435.0]
const SHOP_TITLES := ["百 草 堂", "杂 货 铺", "兵 器 铺", "商 铺", "饰 品 铺"]
const SHOP_TAB_LABELS := ["药 品", "杂 物", "武 器", "防 具", "饰 品"]

var _mode := 0
var _category := 0
var _shop_id := 0
var _extra := 0
var _tabs: Array = [0]
var _tab := 0
var _page := 0
var _selected_index := -1
var _selected_item := -1
var _stock_items: Array[int] = []
var _stock_cache: Dictionary = {}
var _pending: Dictionary = {}
var _total := 0
var _hover := Vector2.ZERO
var _active := false
var _revision := 0

func _ready() -> void:
	super._ready()
	_sprites = GameMenuSprites.new()
	_sprites.load_sprites()
	hide()

func open(shop_id: int, category: int, extra: int = 0) -> void:
	if _active:
		await closed
		return
	_shop_id = shop_id
	_category = category
	_extra = extra
	_tabs = CATEGORY_TABS.get(category, [0])
	_mode = 0
	_tab = 0
	_page = 0
	_pending.clear()
	_total = 0
	_refresh_stock()
	_active = true
	_rebuild()
	show()
	await closed

func _refresh_stock() -> void:
	var now := Time.get_ticks_msec()
	var stock_attribute := _stock_attribute()
	var cached: Dictionary = _stock_cache.get(_category, {})
	if int(cached.get("shop_id", -1)) == _shop_id \
			and int(cached.get("stock_attribute", -1)) == stock_attribute \
			and now - int(cached.get("time", 0)) <= STOCK_MSEC:
		_stock_items.assign(cached.get("items", []))
		return
	# 4244CC 的 stock_attribute 来自队伍：药品店按医术合计，其余店按最高幸运。
	# 缓存必须把该值算进键里，否则换上幸运装备后十分钟内仍会复用旧货单。
	_stock_items.clear()
	var lottery: Array[Dictionary] = []
	var available: Dictionary = {}
	# 4244CC 给 condition=1 的记录各投一次 0..49999，保留最小五项。
	for record in GameData.shop_records:
		if int(record.get("area_id", -1)) != _category:
			continue
		var item := GameData.item_at_index(int(record.get("item_ref", -1)))
		if item.is_empty():
			continue
		var item_id := int(item.get("item_id", -1))
		var condition := int(record.get("condition", 0))
		if condition <= PetEquipment.ALWAYS_STOCK_CONDITION:
			# 数据层追加的常驻货品（宠物装备）不参与原版随机投点。
			available[item_id] = true
			continue
		var roll := GameState.rng.next_mod(50000)
		if condition == 1:
			if lottery.size() < 5:
				lottery.append({"id": item_id, "roll": roll})
			else:
				var highest := 0
				for index in range(1, lottery.size()):
					if int(lottery[index].roll) > int(lottery[highest].roll):
						highest = index
				if roll < int(lottery[highest].roll):
					lottery[highest] = {"id": item_id, "roll": roll}
		elif roll / 500 < maxi(0, stock_attribute - condition):
			available[item_id] = true
	for entry in lottery:
		available[int(entry.id)] = true
	for record in GameData.shop_records:
		if int(record.get("area_id", -1)) != _category:
			continue
		var item := GameData.item_at_index(int(record.get("item_ref", -1)))
		var item_id := int(item.get("item_id", -1))
		if available.has(item_id) and not _stock_items.has(item_id):
			_stock_items.append(item_id)
	_stock_cache[_category] = {
		"shop_id": _shop_id,
		"time": now,
		"stock_attribute": stock_attribute,
		"items": _stock_items.duplicate(),
	}

func _stock_attribute() -> int:
	var stock_attribute := 0
	for party_id in GameState.party:
		var member := GameState.character(int(party_id))
		if _category == 0:
			stock_attribute += int(member.get("medicine", 0))
		else:
			stock_attribute = maxi(stock_attribute, int(member.get("luk", 0)))
	if _category == 0:
		stock_attribute = mini(stock_attribute, 100)
	return stock_attribute

func _current_items() -> Array[int]:
	var tab_code := int(_tabs[_tab])
	var result: Array[int] = []
	var inventory: Array = _stock_items if _mode == 0 else GameState.items.keys()
	for value in inventory:
		var item_id := int(value)
		if _mode == 1 and GameState.item_count(item_id) <= 0:
			continue
		if int(GameData.item(item_id).get("tab_code", -1)) == tab_code:
			result.append(item_id)
	return result

func _visible_items() -> Array[int]:
	return _current_items().slice(_page * ROWS_PER_PAGE, (_page + 1) * ROWS_PER_PAGE)

func _rebuild() -> void:
	var items := _current_items()
	_page = clampi(_page, 0, maxi(0, (items.size() - 1) / ROWS_PER_PAGE))
	var rows := _visible_items()
	_selected_index = 0 if not rows.is_empty() else -1
	_selected_item = rows[0] if not rows.is_empty() else -1
	_changed()

func _changed() -> void:
	_revision += 1
	queue_redraw()

func _set_mode(mode: int) -> void:
	if _mode == mode:
		return
	_mode = mode
	_tab = 0
	_page = 0
	_pending.clear()
	_total = 0
	_rebuild()

func _select_tab(index: int) -> void:
	if index < 0 or index >= _tabs.size() or index == _tab:
		return
	_tab = index
	_page = 0
	_rebuild()

func _change_page(delta: int) -> void:
	var target := clampi(_page + delta, 0,
		maxi(0, (_current_items().size() - 1) / ROWS_PER_PAGE))
	if target == _page:
		return
	_page = target
	_rebuild()

func _select_index(index: int) -> void:
	var rows := _visible_items()
	if rows.is_empty():
		return
	_selected_index = clampi(index, 0, rows.size() - 1)
	_selected_item = rows[_selected_index]
	_changed()

func _unit_price(item_id: int) -> int:
	var price := int(GameData.item(item_id).get("price", 0))
	return price if _mode == 0 else price / 2

func _add_quantity(item_id: int, wanted: int) -> void:
	var price := _unit_price(item_id)
	if price <= 0 or not _visible_items().has(item_id):
		return
	var held := GameState.item_count(item_id)
	var pending := int(_pending.get(item_id, 0))
	var capacity := 99 - held if _mode == 0 else held
	var funds := GameState.money if _mode == 0 else SHOP_MONEY_CAP - GameState.money
	var amount := mini(wanted, mini(capacity - pending, (funds - _total) / price))
	if amount <= 0:
		return
	_pending[item_id] = pending + amount
	_total += amount * price
	_changed()

func _cancel_order() -> void:
	_pending.clear()
	_total = 0
	_changed()

func _execute_action() -> void:
	if _total <= 0:
		return
	var funds := GameState.money if _mode == 0 else SHOP_MONEY_CAP - GameState.money
	if _total > funds:
		_cancel_order()
		return
	for item_id in _pending:
		var held := GameState.item_count(int(item_id))
		var capacity := 99 - held if _mode == 0 else held
		if int(_pending[item_id]) > capacity:
			_cancel_order()
			return
	# 校验整个清单后同步提交，避免库存改变时只完成部分交易。
	for item_id in _pending:
		var count := int(_pending[item_id])
		GameState.add_item(int(item_id), count if _mode == 0 else -count)
	GameState.add_item(10000, -_total if _mode == 0 else _total)
	_pending.clear()
	_total = 0
	_rebuild()

func _close() -> void:
	if not _active:
		return
	_active = false
	_pending.clear()
	_total = 0
	hide()
	closed.emit()

func _row_at(point: Vector2) -> int:
	if point.x >= PAINTED_ROW_LEFT and point.x <= PAINTED_ROW_RIGHT \
			and point.y >= PAINTED_ROW_TOP \
			and point.y < PAINTED_ROW_TOP + PAINTED_ROW_STEP * ROWS_PER_PAGE:
		var painted_row := int((point.y - PAINTED_ROW_TOP) / PAINTED_ROW_STEP)
		return painted_row if painted_row < _visible_items().size() else -1
	if point.x < 230 or point.x > 612 or point.y < 102:
		return -1
	var row := int((point.y - 102) / 31)
	return row if row < _visible_items().size() else -1

func _gui_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventMouseMotion:
		_hover = event.position
		var row := _row_at(_hover)
		if row >= 0 and row != _selected_index:
			# 说明窗跟着悬停走：选中行就是说明窗里的那一件。
			_select_index(row)
		accept_event()
	elif event is InputEventMouseButton:
		_hover = event.position
		var row := _row_at(_hover)
		if row >= 0 and row != _selected_index:
			_select_index(row)
		if event.button_index == MOUSE_BUTTON_RIGHT:
			# 货品说明已经随悬停常驻，右键只保留原版在货单外「离开商店」的含义。
			if event.pressed and row < 0:
				_close()
		elif event.pressed:
			match event.button_index:
				MOUSE_BUTTON_LEFT:
					_left_click(_hover, row)
				MOUSE_BUTTON_WHEEL_UP:
					_change_page(-1)
				MOUSE_BUTTON_WHEEL_DOWN:
					_change_page(1)
		accept_event()

func _left_click(point: Vector2, row: int) -> void:
	if BUY_RECT.has_point(point) or PAINTED_BUY_RECT.has_point(point):
		_set_mode(0)
	elif SELL_RECT.has_point(point) or PAINTED_SELL_RECT.has_point(point):
		_set_mode(1)
	elif PAINTED_TAB_RECT_0.has_point(point) \
			or Rect2(229, 54, 56, 23).has_point(point):
		_select_tab(0)
	elif PAINTED_TAB_RECT_1.has_point(point) \
			or Rect2(290, 54, 56, 23).has_point(point):
		_select_tab(1)
	elif PAINTED_TAB_PREVIOUS_RECT.has_point(point):
		_select_tab(0)
	elif PAINTED_TAB_NEXT_RECT.has_point(point):
		_select_tab(1)
	elif Rect2(360, 54, 20, 23).has_point(point) \
			or PAINTED_PAGE_PREVIOUS_RECT.has_point(point):
		_change_page(-1)
	elif Rect2(380, 54, 20, 23).has_point(point) \
			or PAINTED_PAGE_NEXT_RECT.has_point(point):
		_change_page(1)
	elif CONFIRM_RECT.has_point(point) or PAINTED_CONFIRM_RECT.has_point(point):
		_execute_action()
	elif CANCEL_RECT.has_point(point) or PAINTED_CANCEL_RECT.has_point(point):
		_cancel_order()
	elif row >= 0 and (
			(point.y >= 111 + 31 * row and point.y <= 125 + 31 * row)
			or (point.y >= PAINTED_ROW_TOP + 2 + PAINTED_ROW_STEP * row
			and point.y < PAINTED_ROW_TOP + 24 + PAINTED_ROW_STEP * row)):
		for index in QUANTITIES.size():
			var old_rect := Rect2(575 + 12 * index, 111 + 31 * row, 12, 15)
			var painted_rect := Rect2(PAINTED_QUANTITY_X[index],
				PAINTED_ROW_TOP + 2 + PAINTED_ROW_STEP * row, 22, 22)
			if old_rect.has_point(point) or painted_rect.has_point(point):
				_add_quantity(_selected_item, QUANTITIES[index])
				return

func _unhandled_input(event: InputEvent) -> void:
	if not _active or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			_close()
		KEY_UP:
			_select_index(_selected_index - 1)
		KEY_DOWN:
			_select_index(_selected_index + 1)
		KEY_LEFT, KEY_RIGHT:
			_select_tab(1 - _tab if _tabs.size() == 2 else 0)
		KEY_PAGEUP:
			_change_page(-1)
		KEY_PAGEDOWN:
			_change_page(1)
		KEY_BACKSPACE:
			_cancel_order()
		# GamepadControls 把 LT / RT / R3 映射成 [ / ] / ;，用于数量快捷。
		KEY_BRACKETLEFT:
			_add_quantity(_selected_item, 1)
		KEY_BRACKETRIGHT:
			_add_quantity(_selected_item, 5)
		KEY_SEMICOLON:
			_add_quantity(_selected_item, 99)
		KEY_ENTER, KEY_KP_ENTER:
			_execute_action()
		KEY_QUOTELEFT:
			_set_mode(1 - _mode)
		_:
			return
	get_viewport().set_input_as_handled()

func _draw() -> void:
	if _sprites == null:
		return
	if _sprites.handpainted != null:
		_draw_handpainted()
		return
	_draw_legacy()

func _draw_legacy() -> void:
	if _sprites.background != null:
		draw_texture(_sprites.background, Vector2.ZERO)
	_blit(103 if _mode == 0 else 101, 400, 10)
	_blit(102 if _mode == 0 else 104, 520, 10)
	_blit(110 if _tabs.size() == 1 else 111, 221, 48)
	for index in _tabs.size():
		_blit(105 + int(_tabs[index]), 228 + 61 * index, 53)
	_blit(27 + int(_tabs[_tab]), 229 + 61 * _tab, 54)
	_blit(33, 216, 85)
	_panel(26, 246, 428, 10)
	_blit(112, 500, 350)
	_blit(113, 500, 385)
	_blit(114, 560, 385)
	_blit(206, 450, 430)
	if _page > 0:
		_blit(21, 360, 48)
	if (_page + 1) * ROWS_PER_PAGE < _current_items().size():
		_blit(22, 380, 53)
	_draw_rows()
	_draw_roster()
	var note_item := _selected_item
	if note_item >= 0:
		var box_y := _hover.y + 31
		if box_y > 360:
			box_y -= 170
		_blit(158, 252, box_y)
		MenuFont.draw_wrapped(self, GameData.item_description(note_item),
			262, box_y + 8, 350, 16, MenuFont.palette(16), box_y + 111)

func _draw_handpainted() -> void:
	if _sprites.background != null:
		draw_texture(_sprites.background, Vector2.ZERO)
	_draw_handpainted_shop_roster()

	_paint_nine("shop_sheet", Rect2(128, 52, 510, 410), 56)
	_paint_nine("shop_title_plaque", Rect2(142, 48, 167, 36), 28)
	_paint_text(SHOP_TITLES[clampi(_category, 0, SHOP_TITLES.size() - 1)],
		Vector2(164, 73), 16,
		HandpaintedUI.GOLD_BRIGHT, "heading", true)
	_paint_center("seal_shop", Vector2(286, 66), 0.29)
	_paint_asset("shop_mode_selected" if _mode == 0 else "shop_mode_idle",
		Rect2(457, 57, 74, 29))
	_paint_asset("shop_mode_selected" if _mode == 1 else "shop_mode_idle",
		Rect2(537, 57, 74, 29))
	_paint_text("购 买", Vector2(469, 76), 12,
		HandpaintedUI.GOLD_BRIGHT if _mode == 0 else HandpaintedUI.INK,
		"title")
	_paint_text("贩 卖", Vector2(549, 76), 12,
		HandpaintedUI.GOLD_BRIGHT if _mode == 1 else HandpaintedUI.INK,
		"title")
	_paint_center("seal_buy" if _mode == 0 else "seal_sell",
		Vector2(522 if _mode == 0 else 602, 69), 0.30)

	for index in _tabs.size():
		var tab_code := int(_tabs[index])
		var selected := index == _tab
		var rect := Rect2(153 + index * 53.0, 96, 53, 20)
		_paint_asset("cat_tab_selected" if selected else "cat_tab_%d" % tab_code,
			rect)
		var label: String = SHOP_TAB_LABELS[clampi(tab_code, 0,
			SHOP_TAB_LABELS.size() - 1)]
		_paint_centered_text(label, rect.position + rect.size * 0.5, 10,
			HandpaintedUI.GOLD_BRIGHT if selected else HandpaintedUI.INK,
			"body")
	if _tabs.size() > 1:
		_paint_arrow(Vector2(275, 106), -1, _tab > 0)
		_paint_arrow(Vector2(296, 106), 1, _tab + 1 < _tabs.size())

	_paint_text("货 品", Vector2(159, 127), 10, HandpaintedUI.INK_SOFT, "body")
	_paint_text("单 价", Vector2(328, 127), 10, HandpaintedUI.INK_SOFT, "body")
	# 原版商店不列库存：这一列是「这件货已经选了多少」，与下方一/五/全数量章对应。
	# 页眉与数字同为右对齐（右缘 385），别让「数 量」压在数量章上。
	var qty_header := "数 量"
	var qty_header_x := 378.0
	var body_font: Font = _sprites.handpainted.font("body")
	if body_font != null:
		qty_header_x = 385.0 - body_font.get_string_size(qty_header,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	_paint_text(qty_header, Vector2(qty_header_x, 127), 10,
		HandpaintedUI.INK_SOFT, "body")
	_draw_handpainted_rows()
	_draw_handpainted_shop_note()

	_paint_divider(Vector2(361, 352), 226, 0.7)
	var selected_name := ""
	if _selected_item >= 0:
		selected_name = GameData.item_name(_selected_item)
	var pending_count := int(_pending.get(_selected_item, 0))
	_paint_text("已选  %s × %d" % [selected_name, pending_count],
		Vector2(159, 371), 10, HandpaintedUI.INK_SOFT, "body")
	_paint_text("合计  %d 文" % _total, Vector2(159, 396), 16,
		HandpaintedUI.CINNABAR, "title")
	_paint_center("coin", Vector2(310, 393), 0.2)
	_paint_text("银两  %d" % GameState.money, Vector2(326, 396), 10,
		HandpaintedUI.INK, "number")
	_paint_asset("shop_button_dark", Rect2(494, 379, 58, 28))
	_paint_text("确 认", Vector2(502, 397), 10, HandpaintedUI.GOLD_BRIGHT,
		"title")
	_paint_center("seal_confirm", Vector2(550, 393), 0.30)
	_paint_asset("shop_button_light", Rect2(555, 379, 58, 28))
	_paint_text("离 开", Vector2(563, 397), 10, HandpaintedUI.INK, "title")
	_paint_center("seal_cancel", Vector2(611, 393), 0.30)

func _draw_handpainted_rows() -> void:
	var rows := _visible_items()
	for row in rows.size():
		var item_id := rows[row]
		var row_y := PAINTED_ROW_TOP + PAINTED_ROW_STEP * row
		var row_center_y := row_y + 4.0
		var selected := row == _selected_index
		if selected:
			_paint_asset("brush_selected_row",
				Rect2(151, row_y - 7, 294, 22), Color(1, 1, 1, 0.82))
		var icon := int(GameData.item(item_id).get("icon", -1))
		if icon >= 0:
			_paint_mu_icon(icon + 130,
				Rect2(159, row_center_y - 9, 18, 18))
		var color := HandpaintedUI.INK
		_paint_row_text(GameData.item_name(item_id), 184, row_center_y,
			12, color, "title", selected)
		_paint_row_text("%d" % _unit_price(item_id), 328, row_center_y,
			10, HandpaintedUI.INK_SOFT, "number", selected)
		# 已选数量右对齐到 385，两位数（最多 99）也不会压到一/五/全三枚数量章。
		var count := int(_pending.get(item_id, 0))
		var count_text := "%d" % count
		var count_x := 378.0
		var number_font: Font = _sprites.handpainted.font("number")
		if number_font != null:
			count_x = 385.0 - number_font.get_string_size(count_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_paint_row_text(count_text, count_x, row_center_y, 10,
			HandpaintedUI.CINNABAR if count > 0 else HandpaintedUI.INK_SOFT,
			"number", selected)
		for index in QUANTITIES.size():
			_paint_asset(["qty_1", "qty_5", "qty_all"][index],
				Rect2(PAINTED_QUANTITY_X[index], row_center_y - 11, 22, 22),
				Color(1, 1, 1, 0.95))
	if _page > 0:
		_paint_arrow(Vector2(317, 106), -1)
	if (_page + 1) * ROWS_PER_PAGE < _current_items().size():
		_paint_arrow(Vector2(337, 106), 1)

func _draw_handpainted_shop_note() -> void:
	_paint_nine("shop_detail_note", Rect2(461, 120, 143, 252), 38)
	var item_id := _selected_item
	if item_id < 0:
		_paint_text("此栏暂无货品", Vector2(472, 145), 13,
			HandpaintedUI.INK_SOFT, "title")
		return
	_paint_text(GameData.item_name(item_id), Vector2(472, 145), 14,
		HandpaintedUI.INK, "title", true)
	var tab_code := int(_tabs[_tab])
	_paint_text("%s  ·  %s" % [
			String(SHOP_TAB_LABELS[clampi(tab_code, 0,
				SHOP_TAB_LABELS.size() - 1)]).replace(" ", ""),
			"购入" if _mode == 0 else "贩卖"],
		Vector2(472, 161), 10, HandpaintedUI.CINNABAR, "body")
	# 单价原来压在说明下缘，说明一放全就会被挡；挪到页眉第三行，信息不丢。
	_paint_text("单价 %d 文" % _unit_price(item_id), Vector2(472, 177), 10,
		HandpaintedUI.INK_SOFT, "body")
	var icon := int(GameData.item(item_id).get("icon", -1))
	if icon >= 0:
		_paint_mu_icon(icon + 130, Rect2(556, 143, 32, 32))
	_paint_divider(Vector2(532, 188), 108, 0.7)
	# 说明常驻，正文要放得下整段文字：10 号字 124 宽最多 12 行（上古仙人戒指），
	# 「装备：攻击＋16、命中＋14」这类尾巴正好一行 124，不会被拆成两截。
	# 末位参数 2.0：允许 2px 松排，「…各增加5点。」正好 125px，差 1px 不该换行。
	_paint_wrapped(GameData.item_description(item_id), Vector2(472, 200),
		124, 10, HandpaintedUI.INK_SOFT, "body", 12, 2.0)
	_paint_text("点数量章加入清单", Vector2(472, 352), 10,
		HandpaintedUI.CINNABAR, "title")

func _draw_handpainted_shop_roster() -> void:
	var selected_member := -1
	for index in GameState.party.size():
		if _member_can_use(int(GameState.party[index])):
			selected_member = index
			break
	_draw_handpainted_roster(selected_member, Callable(self, "_member_can_use"))

func _draw_rows() -> void:
	var rows := _visible_items()
	for row in rows.size():
		var item_id := rows[row]
		var color := 2 if row == _selected_index else 16
		var icon := int(GameData.item(item_id).get("icon", -1))
		if row == _selected_index:
			_panel(81, 281, 103 + 31 * row, 15)
		if icon >= 0:
			_blit(130 + icon, 235, 105 + 31 * row)
		_text(GameData.item_name(item_id), 285, 105 + 31 * row, color)
		# 424A2C 的 "%-16.16s%5dX%2d"，每个 ASCII 字节宽 12。
		_text("%5dX%2d" % [_unit_price(item_id), int(_pending.get(item_id, 0))],
			477, 105 + 31 * row, color)
		for index in QUANTITIES.size():
			_blit(117 + index, 575 + 12 * index, 112 + 31 * row)
	MenuFont.draw(self, "%5d" % _total, 553, 353, 24, GameData.fcolor(13))
	if _mode == 1 and _selected_item >= 0:
		_text("此物品共有%d個" % GameState.item_count(_selected_item), 287, 386, 19)
	_text("      %d" % GameState.money, 450, 440)

func _member_can_use(member_id: int) -> bool:
	if _selected_item < 0:
		return true
	var tab_code := int(_tabs[_tab])
	if tab_code == 0 or tab_code == 4:
		return true
	var key: String = {1: "use_right_item", 2: "use_right_weapon",
		3: "use_right_armor"}.get(tab_code, "")
	var allowed := int(GameData.warpc(member_id).get(key, 0))
	return (allowed & int(GameData.item(_selected_item).get("equip_type", 0))) != 0

func _draw_roster() -> void:
	_portrait_begin()
	for row in mini(GameState.party.size(), 6):
		var member_id := int(GameState.party[row])
		var member := GameState.character(member_id)
		var enabled := _member_can_use(member_id)
		var y := 79 * row
		var hp := int(member.get("hp", 0))
		var mp := int(member.get("mp", 0))
		if enabled:
			_blit(0, 7, y + 3)
			_blit(row + 1, 208, 42)
		_text(GameData.character_name(member_id), 80 if enabled else 76,
			y + (4 if enabled else 8), 19 if enabled else 16, 24, enabled)
		_text("生命", 80, y + 27, 20 if enabled else 16, 24, enabled)
		_text("內力", 80, y + 50, 21 if enabled else 16, 24, enabled)
		_text(str(hp), 128, y + 27, _hpmp_color(hp, int(member.get("max_hp", 1))), 24, enabled)
		_text(str(mp), 128, y + 50, _hpmp_color(mp, int(member.get("max_mp", 1))), 24, enabled)
		if not enabled:
			_blit(0, 3, y + 7, 10.0 / 32.0)
		_portrait_blit(_portrait_frame(member_id), 7 if enabled else 3, y + (4 if enabled else 8),
			1.0 if enabled else 15.0 / 32.0)

func inspect_state(detail: bool) -> Dictionary:
	var result := {"visible": visible, "id": _shop_id, "category": _category,
		"mode": _mode, "tab": _tab, "page": _page, "selected_item": _selected_item,
		"pending": _pending.duplicate(), "total": _total, "revision": _revision,
		"detail_item": _selected_item}
	if not detail:
		return result
	var rows: Array = []
	var items := _visible_items()
	for row in items.size():
		var quantities: Array = []
		for index in QUANTITIES.size():
			quantities.append({"amount": QUANTITIES[index],
				"input_position": [581 + 12 * index, 118 + 31 * row]})
		rows.append({"item_id": items[row], "index": row,
			"input_position": [400, 117 + 31 * row],
			"quantity": int(_pending.get(items[row], 0)), "quantities": quantities})
	result["items"] = rows
	result["tabs"] = []
	for index in _tabs.size():
		result.tabs.append({"tab_code": int(_tabs[index]),
			"input_position": [257 + 61 * index, 65]})
	result["modes"] = [{"mode": 0, "input_position": [455, 22]},
		{"mode": 1, "input_position": [575, 22]}]
	result["action"] = {"input_position": [526, 397], "disabled": _total == 0}
	result["cancel"] = {"input_position": [581, 397]}
	result["close"] = {"input_position": [200, 455], "button": "right"}
	result["previous"] = {"input_position": [370, 65], "disabled": _page == 0}
	result["next"] = {"input_position": [390, 65],
		"disabled": (_page + 1) * ROWS_PER_PAGE >= _current_items().size()}
	return result
