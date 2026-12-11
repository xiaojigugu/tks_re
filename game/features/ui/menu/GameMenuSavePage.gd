class_name GameMenuSavePage
extends GameMenuPage
## 存档/读档页：sub_41AB94 渲染 + sub_41B08C hover 高亮 + sub_41DC5C 命中检测 +
## sub_41CE10 交互（case 1/7）。绘制与点击共用下面同一份矩形常量，
## 避免"画在这里、点在那里"。

## 每页 3 行、行高 150（sub_41AB94 的行背景 273 按 150 递增）。
const ROW_H := 150
## sub_41DC5C：Y∈[150*row+127, 150*row+155]；
## X∈[452,515] = 存档/读档按钮，X∈[519,583] = 取消按钮，
## 516..518 是原版就不触发的间隙（1:1 保留）。
const ACTION_RECT := Rect2(452, 127, 64, 28)
const CANCEL_RECT := Rect2(519, 127, 65, 28)
## sub_41B08C L16/L18：帧 86、alpha 10，分别画在 (451, yb+128) / (519, yb+128)。
const HIGHLIGHT_FRAME := 86
const HIGHLIGHT_ALPHA := 10
## sub_41B08C L21/L22 绘制帧 21/22；sub_41CE10 命中 X∈[613,632]、
## 上箭头 Y∈[191,216]、下箭头 Y∈[242,266]。
const ARROW_UP_RECT := Rect2(613, 191, 20, 26)
const ARROW_DOWN_RECT := Rect2(613, 242, 20, 25)

## 把单行矩形平移到第 row 行（row=0..2）。
static func row_rect(source: Rect2, row: int) -> Rect2:
	return Rect2(source.position + Vector2(0, ROW_H * row), source.size)

static func action_rect(row: int) -> Rect2:
	return row_rect(ACTION_RECT, row)

static func cancel_rect(row: int) -> Rect2:
	return row_rect(CANCEL_RECT, row)

## 命中结果 {"kind": action|cancel|up|down, "row": 行号}；未命中返回空字典。
## 每页只有 3 行，第 4 行以后不再有按钮，所以 row 必须限制在 0..2。
static func hit_test(pos: Vector2) -> Dictionary:
	if ARROW_UP_RECT.has_point(pos):
		return {"kind": "up", "row": -1}
	if ARROW_DOWN_RECT.has_point(pos):
		return {"kind": "down", "row": -1}
	for row in 3:
		if action_rect(row).has_point(pos):
			return {"kind": "action", "row": row}
		if cancel_rect(row).has_point(pos):
			return {"kind": "cancel", "row": row}
	return {}

func _draw() -> void:
	if _state == null:
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_save_page_handpainted()
	else:
		_draw_save_page()

func _draw_save_page() -> void:
	if _sprites.save_background != null:
		self.draw_texture_rect(_sprites.save_background, Rect2(0, 0, 640, 480), false)
	_text("第%d页 共3页" % (_state.save_page + 1), 450, 10, 16)
	for row in 3:
		var slot := 3 * _state.save_page + row + 1
		var y := ROW_H * row
		_blit(273, 9, y + 40, 10.0 / 32.0)
		if GameState.has_save(slot):
			var summary := GameState.save_summary(slot)
			var data := _save_index(slot)
			var party: Array = data.get("party", [])
			for v in mini(6, party.size()):
				var member_id := int(party[v])
				if member_id < 0:
					break
				var frame := _portrait_frame(member_id)
				if frame >= 0:
					_portrait_blit_inline(frame, 71 * v + 16, y + 46)
				var levels: Array = data.get("levels", [])
				var level := int(levels[v]) if v < levels.size() else 1
				_text("Lv%2d" % level, 71 * v + 16, y + 110, 20)
			var stamp := int(data.get("time", 0))
			var datetime := Time.get_datetime_dict_from_unix_time(stamp)
			_text("%02d年%02d月%02d日" % [datetime.get("year", 0) % 100, datetime.get("month", 1), datetime.get("day", 1)], 450, y + 50, 16)
			_text("%02d:%02d:%02d" % [datetime.get("hour", 0), datetime.get("minute", 0), datetime.get("second", 0)], 450, y + 80, 16)
			_blit(206, 300, y + 125)
			_text(str(int(data.get("gold", 0))), 390, y + 135, 16)
			_text(String(summary.get("scene", "")), 20, y + 135, 16)
		else:
			_text("0", 390, y + 135, 16)
		# 原版按钮选中态是 Mu 帧 86 的半透明块，不是自绘矩形（sub_41B08C）。
		if action_rect(row).has_point(_state.hover):
			_panel(HIGHLIGHT_FRAME, 451, y + 128, HIGHLIGHT_ALPHA)
		elif cancel_rect(row).has_point(_state.hover):
			_panel(HIGHLIGHT_FRAME, 519, y + 128, HIGHLIGHT_ALPHA)
		_text("存档" if _state.save_mode == 2 else "读档", 460, y + 130, 16)
		_text("取消", 528, y + 130, 16)
	_blit(21, 613, 190)
	_blit(22, 613, 240)

func _draw_save_page_handpainted() -> void:
	_portrait_begin()
	_paint_nine("menu_sheet", Rect2(0, 0, 640, 480), 54)
	_paint_text("存 档" if _state.save_mode == 2 else "读 档",
		Vector2(30, 34), 21, HandpaintedUI.INK, "heading", true)
	_paint_divider(Vector2(119, 35), 118, 0.76)
	_paint_text("行旅手记", Vector2(184, 33), 11,
		HandpaintedUI.INK_SOFT, "body")
	_draw_page_tabs()
	for row in 3:
		var slot := 3 * _state.save_page + row + 1
		var top := 52.0 + 150.0 * row
		var card_rect := Rect2(24, top, 588, 126)
		_paint_card(card_rect)
		_draw_slot_header(slot, top)
		draw_line(Vector2(38, top + 27), Vector2(598, top + 27),
			Color("#755D3E", 0.28), 1.0)
		if GameState.has_save(slot):
			_draw_populated_slot(slot, top)
		else:
			_draw_empty_slot(top)
		var action_active := action_rect(row).has_point(_state.hover)
		var cancel_active := cancel_rect(row).has_point(_state.hover)
		_draw_slot_button(action_rect(row),
			"存档" if _state.save_mode == 2 else "读档",
			"seal_confirm", action_active)
		_draw_slot_button(cancel_rect(row), "取消", "seal_cancel",
			cancel_active)

	_paint_asset("shop_button_light", Rect2(608, 190, 26, 28))
	_paint_asset("shop_button_light", Rect2(608, 241, 26, 28))
	_paint_arrow(ARROW_UP_RECT.get_center(), -1, _state.save_page > 0)
	_paint_arrow(ARROW_DOWN_RECT.get_center(), 1, _state.save_page < 2)

func _draw_page_tabs() -> void:
	for page in 3:
		var tab_rect := Rect2(SAVE_TAB_X + page * SAVE_TAB_STEP, SAVE_TAB_Y,
			SAVE_TAB_W, SAVE_TAB_H)
		_paint_asset("tab_selected" if page == _state.save_page else "tab_0",
			tab_rect)
		_paint_centered_text(str(page + 1), tab_rect.position + tab_rect.size * 0.5,
			10, HandpaintedUI.CINNABAR if page == _state.save_page
			else HandpaintedUI.INK_SOFT, "number")
	_paint_text("页", Vector2(570, 29), 10, HandpaintedUI.INK_SOFT, "body")

func _draw_slot_header(slot: int, top: float) -> void:
	_paint_asset("tab_0", Rect2(35, top + 5, 55, 20))
	_paint_centered_text("第%02d格" % slot, Vector2(62.5, top + 15),
		10, HandpaintedUI.INK, "body")
	if GameState.has_save(slot):
		_paint_asset("seal_confirm", Rect2(557, top + 7, 15, 15))
		_paint_text("已存", Vector2(578, top + 19), 10,
			HandpaintedUI.CINNABAR, "body")
	else:
		_paint_text("空槽", Vector2(573, top + 19), 10,
			HandpaintedUI.INK_SOFT, "body")

func _draw_populated_slot(slot: int, top: float) -> void:
	var data := _save_index(slot)
	var summary := GameState.save_summary(slot)
	var party: Array = data.get("party", [])
	var levels: Array = data.get("levels", [])
	var saved_names: Array = summary.get("party", [])
	var member_count := mini(6, party.size())
	var member_step := 46.0
	if member_count > 1:
		member_step = minf(98.0,
			(270.0 - 42.0 * member_count) / (member_count - 1) + 42.0)
	for member_index in member_count:
		var member_id := int(party[member_index])
		if member_id < 0:
			break
		var portrait_rect := Rect2(40 + member_step * member_index,
			top + 31, 30, 30)
		draw_rect(Rect2(portrait_rect.position - Vector2.ONE,
			portrait_rect.size + Vector2.ONE * 2), Color("#8B7351", 0.48), false, 1.0)
		_paint_portrait(_portrait_frame(member_id), portrait_rect)
		var member_name := String(saved_names[member_index]) \
			if member_index < saved_names.size() else GameData.character_name(member_id)
		var level := int(levels[member_index]) if member_index < levels.size() else 1
		var member_center_x := portrait_rect.position.x + portrait_rect.size.x * 0.5
		_paint_centered_text(member_name,
			Vector2(member_center_x, top + 67), 10,
			HandpaintedUI.INK_SOFT, "body")
		_paint_centered_text("Lv%d" % level,
			Vector2(member_center_x, top + 78), 10,
			HandpaintedUI.CINNABAR, "number")

	draw_line(Vector2(322, top + 32), Vector2(322, top + 72),
		Color("#755D3E", 0.32), 1.0)
	var scene_name := String(summary.get("scene", "未知地点"))
	if scene_name.is_empty():
		scene_name = "未知地点"
	_paint_text(scene_name, Vector2(336, top + 41), 12,
		HandpaintedUI.INK, "heading")
	var stamp := int(data.get("time", 0))
	var datetime := Time.get_datetime_dict_from_unix_time(stamp)
	_paint_text("%02d年%02d月%02d日" % [
		datetime.get("year", 0) % 100,
		datetime.get("month", 1), datetime.get("day", 1)],
		Vector2(336, top + 56), 10, HandpaintedUI.INK_SOFT, "body")
	_paint_text("%02d:%02d:%02d" % [
		datetime.get("hour", 0), datetime.get("minute", 0),
		datetime.get("second", 0)],
		Vector2(336, top + 68), 10, HandpaintedUI.INK_SOFT, "number")
	_paint_asset("coin", Rect2(336, top + 73, 14, 14))
	_paint_text(str(int(data.get("gold", 0))),
		Vector2(354, top + 84), 10, HandpaintedUI.CINNABAR, "number")

func _draw_empty_slot(top: float) -> void:
	var emblem_center := Vector2(58, top + 51)
	draw_circle(emblem_center, 15, Color("#D9C7A3", 0.75))
	draw_arc(emblem_center, 14, 0.0, TAU, 32,
		Color("#8F7958", 0.6), 1.0)
	draw_line(emblem_center + Vector2(-5, 0), emblem_center + Vector2(5, 0),
		Color("#8F7958", 0.72), 1.5)
	draw_line(emblem_center + Vector2(0, -5), emblem_center + Vector2(0, 5),
		Color("#8F7958", 0.72), 1.5)
	_paint_text("尚无记录", Vector2(84, top + 48), 13,
		Color("#8F7958"), "heading")
	var hint := "选“存档”写入新旅程" if _state.save_mode == 2 \
		else "此槽暂无可读取记录"
	_paint_text(hint, Vector2(84, top + 67), 10,
		HandpaintedUI.INK_SOFT, "body")
	draw_line(Vector2(322, top + 32), Vector2(322, top + 72),
		Color("#755D3E", 0.32), 1.0)
	_paint_text("等待落笔", Vector2(336, top + 46), 12,
		HandpaintedUI.INK, "heading")
	var empty_hint := "空白书签 · 可供新记录" if _state.save_mode == 2 \
		else "空白书签 · 暂无可读记录"
	_paint_text(empty_hint, Vector2(336, top + 66), 10,
		HandpaintedUI.INK_SOFT, "body")

func _draw_slot_button(rect: Rect2, label: String, seal: String,
		active: bool) -> void:
	var button_size := Vector2(60, 23)
	var button_rect := Rect2(rect.position + (rect.size - button_size) * 0.5,
		button_size)
	_paint_asset("shop_button_dark" if active else "shop_button_light",
		button_rect)
	_paint_asset(seal, Rect2(button_rect.position + Vector2(5, 4), Vector2(15, 15)))
	_paint_centered_text(label,
		Vector2(button_rect.position.x + 41, button_rect.position.y + 11.5),
		10, HandpaintedUI.GOLD_BRIGHT if active else HandpaintedUI.INK,
		"body")
