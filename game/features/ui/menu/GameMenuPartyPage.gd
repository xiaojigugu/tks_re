class_name GameMenuPartyPage
extends GameMenuPage

const PET_ACTION_RECTS := [
	Rect2(162, 330, 105, 30), Rect2(278, 330, 105, 30),
	Rect2(162, 370, 105, 30), Rect2(278, 370, 105, 30),
]

static func pet_action_at(pos: Vector2) -> int:
	for index in PET_ACTION_RECTS.size():
		if PET_ACTION_RECTS[index].has_point(pos):
			return index
	return -1

func _draw() -> void:
	if _state == null:
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_party_handpainted()
	else:
		_draw_party()

func _draw_party() -> void:
	_portrait_begin()
	if _is_pet_selected():
		_draw_pet_party_legacy()
		return
	if _state.team_tab == 0:
		_panel(42, 365, 210, 15)
		_panel(39, 210, 55, 15)
		_panel(40, 220, 94, 15)
		_panel(41, 430, 97, 15)
		_blit(49, 215, 56, 10.0 / 32.0)
		for i in 4:
			_text_frame_blit(50 + i, 60 * i + 215, 56)

		var members := _team_members()
		for i in 5:
			_blit(43, 420, 35 * i + 270, 15.0 / 32.0)
			if i < members.size():
				var member_id := int(members[i])
				_text(GameData.character_name(member_id), 425, 35 * i + 273, 16)
				_text("%3d" % int(GameState.character(member_id).get("level", 1)), 522, 35 * i + 273, 16)
			_blit(44, 560, 35 * i + 270, 15.0 / 32.0)
			_text_frame_blit(54, 560, 35 * i + 270)

		var wins := GameState.get_counter(GameState.COUNTER_WINS)
		var losses := GameState.get_counter(GameState.COUNTER_LOSSES)
		var kills := GameState.get_counter(GameState.COUNTER_KILLS)
		var left_stats := [["胜场数", 100, wins], ["败场数", 130, losses], ["杀敌数", 160, kills]]
		for entry in left_stats:
			_text("%s%5d" % [String(entry[0]), int(entry[2])], 230, int(entry[1]), 16)
		var tasks := [
			["完成任务", 250, _collection_percent(GameState.get_counter(GameState.COUNTER_QUEST))],
			["特殊物品", 280, _collection_percent(GameState.get_counter(GameState.COUNTER_SPECIAL))],
			["收纳灵魂", 400, GameState.get_counter(GameState.COUNTER_SOULS)],
			["收纳兽元", 430, GameState.get_counter(GameState.COUNTER_BEASTS)],
		]
		for entry in tasks:
			_text("%s%5d" % [String(entry[0]), int(entry[2])], 230, int(entry[1]), 16)

		var totals := [0, 0, 0, 0]
		for member_id in members:
			var character := GameState.character(int(member_id))
			totals[0] += int(character.get("wisdom", 0))
			totals[1] += int(character.get("benevolence", 0))
			totals[2] += int(character.get("courage", 0))
			totals[3] += int(character.get("medicine", 0))
		totals[0] = maxi(0, totals[0])
		totals[1] = maxi(0, totals[1])
		totals[2] = maxi(0, totals[2])
		totals[3] = mini(100, totals[3])
		var attrs := [["智慧", 110, totals[0]], ["仁德", 145, totals[1]], ["勇气", 180, totals[2]], ["医术", 215, totals[3]]]
		for entry in attrs:
			_text("%s%5d" % [String(entry[0]), int(entry[2])], 440, int(entry[1]), 16)
		return

	_panel(55, 290, 140, 15)
	_panel(39, 210, 55, 15)
	_panel(56, 217, 92, 15)
	for i in 4:
		if _state.team_tab == i:
			_blit(49, 60 * i + 215, 56, 10.0 / 32.0)
		_text_frame_blit(50 + i, 60 * i + 215, 56)

	if _state.team_tab == 3:
		var record := GameData.warpc(_member_id())
		var raw: Array = record.get("_raw16", [])
		var history_id := int(raw[262]) if raw.size() > 262 else 0
		if history_id == 0:
			history_id = 9050 + _member_id()
		var segments := GameData.display_segments(history_id, 16)
		var line_count := MenuFont.wrapped_line_count(segments, 340, 16)
		var visible_lines := 21
		_state.journal_scroll = clampi(_state.journal_scroll, 0,
			maxi(0, line_count - visible_lines))
		MenuFont.draw_wrapped_segments_window(self, segments, 237, 108, 340, 16,
			MenuFont.palette(16), _state.journal_scroll, visible_lines)
		if line_count > visible_lines:
			_text("%d/%d" % [_state.journal_scroll + 1,
				line_count - visible_lines + 1], 525, 60, 16)
		return

	var entries := _journal_entries(_state.team_tab)
	var pages := maxi(1, (entries.size() + 2) / 3)
	_state.journal_scroll = 0
	_state.journal_page = clampi(_state.journal_page, 0, pages - 1)
	for slot in 3:
		var index := _state.journal_page * 3 + slot
		if index >= entries.size():
			break
		var record: Dictionary = entries[index]
		var text_id := int(record.get("text_id", 0))
		MenuFont.draw_wrapped_segments(self, GameData.display_segments(text_id, 16), 237, [108, 225, 339][slot], 340, 16, MenuFont.palette(16), [210, 325, 452][slot])
	_blit(57, 250, 210)
	_blit(57, 250, 325)
	if _state.journal_page > 0:
		_blit(21, 460, 50)
	if _state.journal_page < pages - 1:
		_blit(22, 480, 55)
	if not entries.is_empty():
		_text("%3d/%3d" % [_state.journal_page + 1, pages], 525, 60, 16)

func _draw_party_handpainted() -> void:
	_portrait_begin()
	if _is_pet_selected():
		_draw_pet_party_handpainted()
		return
	_paint_page("队 伍", "同行录 · %s" % GameData.character_name(_member_id()),
		"seal_party")
	var labels := ["团 队", "记 事", "功 绩", "历 史"]
	for i in 4:
		var rect := Rect2(PARTY_TAB_X + PARTY_TAB_STEP * i, PARTY_TAB_Y,
			PARTY_TAB_W, PARTY_TAB_H)
		var selected := _state.team_tab == i
		_paint_asset("tab_selected" if selected else "tab_%d" % i, rect)
		_paint_centered_text(labels[i], rect.position + rect.size * 0.5, 11,
			HandpaintedUI.GOLD_BRIGHT if selected else HandpaintedUI.INK,
			"title")

	if _state.team_tab == 0:
		_draw_team_handpainted()
	else:
		_draw_journal_handpainted()
	_paint_text("同行录 · %s" % GameData.character_name(_member_id()),
		Vector2(153, 107), 10, HandpaintedUI.INK_SOFT, "body")

func _draw_pet_party_handpainted() -> void:
	var pet := _selected_pet()
	var stats := PetRoster.stats(pet)
	var species := BeastCatalog.species(int(pet.get("species_id", -1)))
	_paint_page("队 伍", "", "seal_party")
	_paint_card(Rect2(145, 100, 480, 340))
	_paint_text("灵兽管理", Vector2(164, 126), 15, HandpaintedUI.INK, "title", true)
	_paint_pet_portrait(int(pet.get("species_id", -1)),
		Rect2(164, 148, 84, 84))
	_paint_text(String(pet.get("display_name", "灵兽")), Vector2(270, 162), 17,
		HandpaintedUI.INK, "title", true)
	_paint_text("%s  ·  Lv.%d" % [String(species.get("name", "灵兽")), int(pet.get("level", 1))],
		Vector2(270, 184), 10, HandpaintedUI.CINNABAR, "body")
	_paint_text("生命 %d/%d" % [int(pet.get("hp", 0)), int(stats.get("max_hp", 1))],
		Vector2(270, 208), 10, HandpaintedUI.JADE, "number")
	_paint_meter(Rect2(270, 216, 175, 6), float(int(pet.get("hp", 0))) / float(maxi(1, int(stats.get("max_hp", 1)))), HandpaintedUI.JADE)
	_paint_text("内力 %d/%d" % [int(pet.get("mp", 0)), int(stats.get("max_mp", 0))],
		Vector2(270, 234), 10, Color("#668C91"), "number")
	_paint_meter(Rect2(270, 242, 175, 6), float(int(pet.get("mp", 0))) / float(maxi(1, int(stats.get("max_mp", 1)))), Color("#668C91"))
	_paint_text("攻 %d  防 %d  速 %d  移 %d" % [
		int(stats.get("atk", 0)), int(stats.get("def", 0)),
		int(stats.get("spd", 0)), int(stats.get("mov", 0))],
		Vector2(166, 282), 11, HandpaintedUI.INK_SOFT, "number")
	var upgrade_cost := GameState.pet_upgrade_cost(int(pet.get("pet_uid", -1)))
	var upgrade_label := "已满" if upgrade_cost < 0 else "升级 · %d 兽元" % upgrade_cost
	var labels_by_action := [
		"取消跟随" if int(pet.get("pet_uid", -1)) == GameState.active_pet_uid else "设为跟随",
		upgrade_label,
		"放生", "治疗",
	]
	for index in PET_ACTION_RECTS.size():
		var rect: Rect2 = PET_ACTION_RECTS[index]
		var selected := index == _state.pet_action_index
		_paint_paper_button(rect, labels_by_action[index], selected, 10)
	_paint_card(Rect2(466, 116, 145, 282))
	_paint_section_label("已收服", Vector2(480, 138), 72)
	var shown_pets := mini(GameState.pets.size(), PetRoster.MAX_PETS)
	for index in shown_pets:
		var entry: Dictionary = GameState.pets[index]
		var entry_stats := PetRoster.stats(entry)
		var y := 166.0 + 70.0 * index
		var active := int(entry.get("pet_uid", -1)) == GameState.active_pet_uid
		_paint_pet_portrait(int(entry.get("species_id", -1)),
			Rect2(480, y - 8, 26, 26))
		_paint_row_text(String(entry.get("display_name", "灵兽")), 512, y, 10,
			HandpaintedUI.CINNABAR if active else HandpaintedUI.INK, "title", index == _state.pet_index)
		_paint_row_text("Lv.%d%s" % [int(entry.get("level", 1)), " · 跟随" if active else ""],
			512, y + 14, 8, HandpaintedUI.INK_SOFT, "number")
		_paint_row_text("生命 %d/%d" % [int(entry.get("hp", 0)),
			int(entry_stats.get("max_hp", 1))], 512, y + 27, 8,
			HandpaintedUI.JADE, "number")
		_paint_row_text("内力 %d/%d" % [int(entry.get("mp", 0)),
			int(entry_stats.get("max_mp", 0))], 512, y + 39, 8,
			Color("#668C91"), "number")
	var footer_y := maxf(356.0, 166.0 + 70.0 * float(shown_pets))
	_paint_text("灵兽数 %d/%d" % [GameState.pets.size(), PetRoster.MAX_PETS],
		Vector2(480, footer_y), 9, HandpaintedUI.INK_SOFT, "body")
	# 页眉在卡片之前绘制，副标题必须最后补上，否则被卡片顶边遮住。
	_paint_text("灵兽管理 · %s" % _actor_name(), Vector2(153, 107), 10,
		HandpaintedUI.INK_SOFT, "body")

func _draw_pet_party_legacy() -> void:
	var pet := _selected_pet()
	var stats := PetRoster.stats(pet)
	var species := BeastCatalog.species(int(pet.get("species_id", -1)))
	_text("灵兽管理 · %s" % _actor_name(), 230, 100, 16)
	_text("%s  Lv.%d" % [String(species.get("name", "灵兽")), int(pet.get("level", 1))], 230, 132, 16)
	_text("生命 %d/%d" % [int(pet.get("hp", 0)), int(stats.get("max_hp", 1))], 230, 162, 16)
	_text("内力 %d/%d" % [int(pet.get("mp", 0)), int(stats.get("max_mp", 0))], 230, 190, 16)
	_text("攻 %d  防 %d  速 %d  移 %d" % [int(stats.get("atk", 0)), int(stats.get("def", 0)), int(stats.get("spd", 0)), int(stats.get("mov", 0))], 230, 220, 16)
	var labels := ["取消跟随" if int(pet.get("pet_uid", -1)) == GameState.active_pet_uid else "设为跟随", "升级", "放生", "治疗"]
	for index in PET_ACTION_RECTS.size():
		var rect: Rect2 = PET_ACTION_RECTS[index]
		draw_rect(rect, Color("#637869") if index == _state.pet_action_index else Color("#c9b99b"))
		draw_rect(rect, Color("#655b4c"), false, 1.0)
		_text(labels[index], rect.position.x + 12, rect.position.y + 7, 16, 10)

func _draw_team_handpainted() -> void:
	var members := _team_members()
	_paint_card(Rect2(145, 100, 260, 340))
	_paint_section_label("战绩", Vector2(160, 122), 60)
	_paint_text("胜场数", Vector2(160, 150), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.get_counter(GameState.COUNTER_WINS),
		Vector2(235, 150), 12, HandpaintedUI.INK, "number")
	_paint_text("败场数", Vector2(160, 176), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.get_counter(GameState.COUNTER_LOSSES),
		Vector2(235, 176), 12, HandpaintedUI.INK, "number")
	_paint_text("杀敌数", Vector2(160, 202), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.get_counter(GameState.COUNTER_KILLS),
		Vector2(235, 202), 12, HandpaintedUI.INK, "number")

	var totals := [0, 0, 0, 0]
	for member_id in members:
		var character := GameState.character(int(member_id))
		totals[0] += int(character.get("wisdom", 0))
		totals[1] += int(character.get("benevolence", 0))
		totals[2] += int(character.get("courage", 0))
		totals[3] += int(character.get("medicine", 0))
	totals[0] = maxi(0, totals[0])
	totals[1] = maxi(0, totals[1])
	totals[2] = maxi(0, totals[2])
	totals[3] = mini(100, totals[3])
	_paint_section_label("心性", Vector2(292, 122), 60)
	_paint_text("智慧", Vector2(292, 150), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % totals[0], Vector2(370, 150), 12,
		HandpaintedUI.INK, "number")
	_paint_text("仁德", Vector2(292, 176), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % totals[1], Vector2(370, 176), 12,
		HandpaintedUI.INK, "number")
	_paint_text("勇气", Vector2(292, 202), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % totals[2], Vector2(370, 202), 12,
		HandpaintedUI.INK, "number")
	_paint_text("医术", Vector2(292, 228), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % totals[3], Vector2(370, 228), 12,
		HandpaintedUI.INK, "number")
	_paint_divider(Vector2(270, 252), 220, 0.7)
	_paint_text("完成任务", Vector2(160, 290), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d%%" % _collection_percent(
		GameState.get_counter(GameState.COUNTER_QUEST)),
		Vector2(235, 290), 12, HandpaintedUI.CINNABAR, "number")
	_paint_text("特殊物品", Vector2(160, 316), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d%%" % _collection_percent(
		GameState.get_counter(GameState.COUNTER_SPECIAL)),
		Vector2(235, 316), 12, HandpaintedUI.CINNABAR, "number")
	_paint_text("收纳灵魂", Vector2(160, 350), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.get_counter(GameState.COUNTER_SOULS),
		Vector2(235, 350), 12, HandpaintedUI.INK, "number")
	_paint_text("收纳兽元", Vector2(160, 376), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % GameState.get_counter(GameState.COUNTER_BEASTS),
		Vector2(235, 376), 12, HandpaintedUI.INK, "number")

	_paint_card(Rect2(425, 100, 199, 158))
	var selected_member := _member_id()
	var selected_character := GameState.character(selected_member)
	_paint_section_label("当前角色", Vector2(438, 120), 90)
	_paint_portrait(_portrait_frame(selected_member),
		Rect2(438, 136, 48, 48))
	_paint_text(GameData.character_name(selected_member),
		Vector2(496, 146), 14, HandpaintedUI.INK, "title", true)
	_paint_text("等级 %d  ·  生命 %d" % [
		int(selected_character.get("level", 1)),
		int(selected_character.get("hp", 0))],
		Vector2(496, 163), 9, HandpaintedUI.INK_SOFT, "body")
	_paint_text("内力 %d" % int(selected_character.get("mp", 0)),
		Vector2(496, 178), 9, Color("#668C91"), "body")
	_paint_text("同行 %d 人" % GameState.party.size(),
		Vector2(496, 196), 9, HandpaintedUI.CINNABAR, "body")
	_paint_center("seal_three", Vector2(603, 128), 0.18)

	_paint_card(Rect2(425, 264, 199, 184))
	for i in 5:
		var y := 272.0 + 35.0 * i
		var row_center_y := y + 6.5
		if i >= members.size():
			break
		var member_id := int(members[i])
		_paint_row_text(GameData.character_name(member_id), 438,
			row_center_y, 11, HandpaintedUI.INK, "body")
		_paint_row_text("%d" % int(GameState.character(member_id).get("level", 1)),
			522, row_center_y, 11, HandpaintedUI.INK_SOFT, "number")
		if member_id != 0:
			var button := Rect2(558, y - 7, 60, 27)
			_paint_asset("shop_button_light", button)
			_paint_row_text("解散", 570, row_center_y, 9,
				HandpaintedUI.INK, "title")
		if i < members.size() - 1:
			_paint_divider(Vector2(510, y + 22), 150, 0.45)

func _draw_journal_handpainted() -> void:
	_paint_card(Rect2(145, 100, 480, 340))
	if _state.team_tab == 3:
		var record := GameData.warpc(_member_id())
		var raw: Array = record.get("_raw16", [])
		var history_id := int(raw[262]) if raw.size() > 262 else 0
		if history_id == 0:
			history_id = 9050 + _member_id()
		var plain := GameData.segments_plain_text(
			GameData.display_segments(history_id, 16))
		var lines := _wrapped_lines(plain, 440, 11)
		var visible_lines := 21
		_state.journal_scroll = clampi(_state.journal_scroll, 0,
			maxi(0, lines.size() - visible_lines))
		_paint_text("人物历史", Vector2(160, 122), 13,
			HandpaintedUI.INK, "title")
		_paint_wrapped_window(plain, Vector2(160, 146), 440, 11,
			HandpaintedUI.INK_SOFT, _state.journal_scroll, visible_lines)
		if lines.size() > visible_lines:
			_paint_text("%d/%d" % [_state.journal_scroll + 1,
				lines.size() - visible_lines + 1],
				Vector2(525, 63), 10, HandpaintedUI.INK_SOFT, "number")
		return

	var entries := _journal_entries(_state.team_tab)
	var pages := maxi(1, (entries.size() + 2) / 3)
	_state.journal_page = clampi(_state.journal_page, 0, pages - 1)
	_paint_text("记事" if _state.team_tab == 1 else "功绩",
		Vector2(160, 122), 13, HandpaintedUI.INK, "title")
	for slot in 3:
		var index := _state.journal_page * 3 + slot
		if index >= entries.size():
			break
		var record: Dictionary = entries[index]
		var plain := GameData.segments_plain_text(
			GameData.display_segments(int(record.get("text_id", 0)), 16))
		_paint_wrapped(plain, Vector2(160, 150 + slot * 92),
			440, 11, HandpaintedUI.INK_SOFT, "body", 5)
		if slot < 2:
			_paint_divider(Vector2(365, 232 + slot * 92), 420, 0.45)
	if entries.is_empty():
		_paint_text("暂无记录", Vector2(160, 160), 12,
			HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d/%d" % [_state.journal_page + 1, pages],
		Vector2(525, 63), 10, HandpaintedUI.INK_SOFT, "number")
	if _state.journal_page > 0:
		_paint_arrow(Vector2(466, 64), -1)
	if _state.journal_page < pages - 1:
		_paint_arrow(Vector2(488, 69), 1)
