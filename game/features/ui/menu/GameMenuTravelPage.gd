class_name GameMenuTravelPage
extends GameMenuPage
## 原版 41DD98 / 41E034 模式4；40D2D0 返回值2..5的传送落点。

const DESTINATIONS := [
	[12, 388, 509, 5],
	[19, 449, 415, 5],
	[26, 775, 637, 5],
	[2, 370, 470, 5],
]
const CHOICE_ORIGINS := [
	Vector2(315, 217), Vector2(448, 217),
	Vector2(315, 251), Vector2(448, 251),
]

static func choice_at(pos: Vector2) -> int:
	for index in CHOICE_ORIGINS.size():
		var origin: Vector2 = CHOICE_ORIGINS[index]
		if pos.x >= origin.x and pos.x <= origin.x + 72 \
				and pos.y >= origin.y and pos.y <= origin.y + 32:
			return index + 1
	return 0

func _draw() -> void:
	if _state == null:
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_handpainted()
		return
	_blit(158, 230, 180)
	var choice := _state.travel_choice
	if choice >= 1 and choice <= 4:
		var origin: Vector2 = CHOICE_ORIGINS[choice - 1]
		_panel(14, origin.x, origin.y + 1, 15)
	_text("傳送到哪一個都市？", 250, 190)
	_text("    鄴城       成都", 280, 220)
	_text("    建業      桃源鄉", 280, 250)

func _draw_handpainted() -> void:
	_paint_nine("menu_detail_note", Rect2(230, 170, 260, 150), 38)
	_paint_text("传 送", Vector2(250, 193), 16, HandpaintedUI.INK,
		"title", true)
	_paint_text("选择目的地", Vector2(250, 209), 10,
		HandpaintedUI.INK_SOFT, "body")
	var labels := ["邺 城", "成 都", "建 业", "桃源乡"]
	for index in CHOICE_ORIGINS.size():
		var origin: Vector2 = CHOICE_ORIGINS[index]
		_paint_paper_button(Rect2(origin, Vector2(72, 32)), labels[index],
			_state.travel_choice == index + 1, 10)
