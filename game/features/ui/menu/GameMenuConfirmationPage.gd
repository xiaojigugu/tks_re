class_name GameMenuConfirmationPage
extends GameMenuPage
## 41DD98 / 41E034 / 41EFA8 的学习与使用确认。

const CONFIRM_RECT := Rect2(310, 187, 99, 43)
const CANCEL_RECT := Rect2(349, 231, 99, 43)
const PAINTED_CONFIRM_RECT := Rect2(257, 200, 196, 36)
const PAINTED_CANCEL_RECT := Rect2(257, 244, 196, 36)

static func choice_at(pos: Vector2) -> int:
	if CONFIRM_RECT.has_point(pos) or PAINTED_CONFIRM_RECT.has_point(pos):
		return 0
	if CANCEL_RECT.has_point(pos) or PAINTED_CANCEL_RECT.has_point(pos):
		return 1
	return -1

func _draw() -> void:
	if _state == null or _state.confirmation_kind == 0:
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_handpainted()
		return
	var base_frame := 123 if _state.confirmation_kind == 1 else 126
	_blit(base_frame, 300, 180)
	if _state.confirmation_choice == 0:
		_blit(base_frame + 1, 310, 188)
	else:
		_blit(125, 349, 232)

func _draw_handpainted() -> void:
	_paint_nine("menu_detail_note", Rect2(245, 150, 220, 140), 38)
	var title := "确认操作"
	var detail := "继续？"
	if _state.confirmation_kind == 1:
		title = "学习技能"
		detail = "继续？"
	elif _state.confirmation_kind == 2:
		title = "使用物品"
		detail = "继续？"
	elif _state.confirmation_kind == 6:
		title = "治疗宠物"
		var pet := GameState.pet_by_uid(_state.pet_item_target_uid)
		detail = "%s · 消耗 1 件药品" % String(pet.get("display_name", "宠物"))
	elif _state.confirmation_kind == 5:
		title = "放生宠物"
		detail = "装备返还，培养消耗不返还。"
	_paint_text(title, Vector2(264, 180), 16, HandpaintedUI.INK,
		"title", true)
	_paint_text(detail, Vector2(264, 194), 10,
		HandpaintedUI.INK_SOFT, "body")
	_paint_paper_button(PAINTED_CONFIRM_RECT, "确 定",
		_state.confirmation_choice == 0, 12)
	_paint_paper_button(PAINTED_CANCEL_RECT, "取 消",
		_state.confirmation_choice == 1, 12)
