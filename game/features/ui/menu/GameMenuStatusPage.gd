class_name GameMenuStatusPage
extends GameMenuPage

func _draw() -> void:
	if _state == null:
		return
	if _is_pet_selected():
		_draw_pet_status()
		return
	if _sprites != null and _sprites.handpainted != null:
		_draw_status_handpainted()
	else:
		_draw_status()

func _draw_pet_status() -> void:
	_portrait_begin()
	var pet := _selected_pet()
	var stats := PetRoster.stats(pet)
	var species := BeastCatalog.species(int(pet.get("species_id", -1)))
	if _sprites != null and _sprites.handpainted != null:
		_paint_page("状 态", "灵兽 · %s" % String(pet.get("display_name", "灵兽")), "seal_party")
		_paint_card(Rect2(150, 116, 474, 112))
		_paint_pet_portrait(int(pet.get("species_id", -1)),
			Rect2(158, 124, 62, 62))
		_paint_text(String(pet.get("display_name", "灵兽")), Vector2(250, 145), 18,
			HandpaintedUI.INK, "title", true)
		_paint_text("%s  ·  Lv.%d" % [String(species.get("name", "灵兽")), int(pet.get("level", 1))],
			Vector2(250, 163), 10, HandpaintedUI.CINNABAR, "body")
		_paint_text("生命 %d/%d" % [int(pet.get("hp", 0)), int(stats.get("max_hp", 1))],
			Vector2(250, 182), 10, HandpaintedUI.JADE, "number")
		_paint_meter(Rect2(250, 190, 210, 6), float(int(pet.get("hp", 0))) / float(maxi(1, int(stats.get("max_hp", 1)))), HandpaintedUI.JADE)
		_paint_text("内力 %d/%d" % [int(pet.get("mp", 0)), int(stats.get("max_mp", 0))],
			Vector2(250, 210), 10, Color("#668C91"), "number")
		_paint_meter(Rect2(250, 218, 210, 6), float(int(pet.get("mp", 0))) /
			float(maxi(1, int(stats.get("max_mp", 1)))), Color("#78999D"))
		_paint_card(Rect2(150, 240, 474, 208))
		_paint_section_label("战斗属性", Vector2(166, 260), 85)
		var rows := [["攻击", "atk"], ["防御", "def"], ["命中", "hit"], ["速度", "spd"], ["移动", "mov"]]
		for i in rows.size():
			var column := i % 2
			var row := int(i / 2)
			var x := 170.0 + 210.0 * column
			var y := 291.0 + 36.0 * row
			_paint_text(String(rows[i][0]), Vector2(x, y), 12, HandpaintedUI.INK_SOFT, "body")
			_paint_text("%d" % int(stats.get(rows[i][1], 0)), Vector2(x + 106, y), 13, HandpaintedUI.INK, "number")
		return
	_paint_page("状态", "灵兽 · %s" % String(pet.get("display_name", "灵兽")), "seal_party")
	_text("等级 %d" % int(pet.get("level", 1)), 220, 80, 16)
	_text("生命 %d/%d" % [int(pet.get("hp", 0)), int(stats.get("max_hp", 1))], 220, 110, 16)
	_text("内力 %d/%d" % [int(pet.get("mp", 0)), int(stats.get("max_mp", 0))], 220, 135, 16)
	_text("攻 %d  防 %d  命中 %d  速 %d  移 %d" % [int(stats.get("atk", 0)), int(stats.get("def", 0)), int(stats.get("hit", 0)), int(stats.get("spd", 0)), int(stats.get("mov", 0))], 220, 180, 16)

func _draw_status() -> void:
	_portrait_begin()
	var character := _character()
	_panel(10, 460, 61, 15)
	_panel(8, 209, 45, 10)
	_panel(9, 214, 55, 13)
	_blit(7, 210, 50)

	var equipment: Array = character.get("equipment", [])
	for i in 4:
		_portrait_blit([62, 64, 66, 66][i], 450, 80 + 35 * i)
		var item_id := int(equipment[i]) if i < equipment.size() else -1
		if item_id > 0:
			_text(GameData.item_name(item_id), 480, 80 + 35 * i, 16)

	var slots: Array = character.get("skill_slots", [])
	for i in 6:
		_portrait_blit(SKILL_SLOT_ICONS[i], 450, 240 + 36 * i)
		var skill_id := int(slots[i]) if i < slots.size() else -1
		if skill_id >= 0:
			_text(GameData.skill_name(skill_id), 490, 36 * i + 247, 16)

	var hp := int(character.get("hp", 0))
	var max_hp := maxi(1, int(character.get("max_hp", 1)))
	var mp := int(character.get("mp", 0))
	var max_mp := maxi(1, int(character.get("max_mp", 1)))
	var rows := [
		["等级:", 60, str(int(character.get("level", 1)))],
		["生命:", 83, "%d/%d" % [hp, max_hp]],
		["内力:", 106, "%d/%d" % [mp, max_mp]],
		["经验:", 129, str(int(character.get("exp", 0)))],
		["升级:", 152, str(int(character.get("exp_next", 1)))],
	]
	for entry in rows:
		_text(String(entry[0]), 220, int(entry[1]), 21)
		_text(String(entry[2]), 280, int(entry[1]), 16)

	for i in 8:
		_text(String(STAT_LABELS[i][0]) + ":", 220, int(STAT_LABELS[i][1]), 20)
		_text(str(int(character.get(STAT_KEYS[i], 0))), 280, int(STAT_LABELS[i][1]), 16)
	_text("技能点数", 220, 428, 20)
	_text("%6d" % int(character.get("jp", 0)), 316, 428, 16)

	var raw: Array = GameData.warpc(_member_id()).get("_raw16", [])
	var shown := 0
	if raw.size() >= 51:
		for k in 8:
			var packed := int(raw[43 + k]) & 0xFFFF
			var icon_id := packed & 0xFF
			var flag := (packed >> 8) & 0xFF
			if icon_id == 0 or flag == 0:
				continue
			if shown < 4:
				_blit(icon_id + 241, 40 * shown + 280, 175)
			else:
				_blit(icon_id + 241, 40 * shown + 120, 210)
			shown += 1

func _draw_status_handpainted() -> void:
	_portrait_begin()
	var character := _character()
	var name := GameData.character_name(_member_id())
	_paint_page("状 态", "人物 · %s" % name, "seal_party")

	_paint_card(Rect2(150, 116, 262, 94))
	_paint_portrait(_portrait_frame(_member_id()),
		Rect2(158, 123, 58, 58))
	_paint_text(name, Vector2(224, 142), 17, HandpaintedUI.INK,
		"title", true)
	var level := int(character.get("level", 1))
	var exp := int(character.get("exp", 0))
	var exp_next := int(character.get("exp_next", 1))
	_paint_text("等级 %d  ·  经验 %d/%d" % [level, exp, exp_next],
		Vector2(224, 158), 9, HandpaintedUI.INK_SOFT, "body")
	var hp := int(character.get("hp", 0))
	var max_hp := maxi(1, int(character.get("max_hp", 1)))
	var mp := int(character.get("mp", 0))
	var max_mp := maxi(1, int(character.get("max_mp", 1)))
	_paint_text("生命  %d/%d" % [hp, max_hp], Vector2(224, 169), 9,
		HandpaintedUI.JADE, "number")
	_paint_meter(Rect2(224, 176, 172, 6), float(hp) / float(max_hp),
		HandpaintedUI.JADE)
	_paint_text("内力  %d/%d" % [mp, max_mp], Vector2(224, 192), 9,
		Color("#668C91"), "number")
	_paint_meter(Rect2(224, 199, 172, 6), float(mp) / float(max_mp),
		Color("#78999D"))

	_paint_card(Rect2(150, 216, 262, 222))
	_paint_section_label("属性", Vector2(164, 234), 60)
	for i in 8:
		var column := i % 2
		var row := int(i / 2)
		var x := 164.0 + 128.0 * column
		var y := 260.0 + 38.0 * row
		_paint_text("%s" % STAT_LABELS[i][0], Vector2(x, y), 12,
			HandpaintedUI.INK_SOFT, "body")
		_paint_text("%d" % int(character.get(STAT_KEYS[i], 0)),
			Vector2(x + 88, y), 13, HandpaintedUI.INK, "number")
	_paint_text("技能点数", Vector2(164, 410), 11,
		HandpaintedUI.INK_SOFT, "body")
	_paint_text("%d" % int(character.get("jp", 0)), Vector2(236, 410),
		13, HandpaintedUI.CINNABAR, "number")
	_draw_status_icons(character)

	_paint_card(Rect2(420, 116, 204, 150))
	_paint_section_label("装备", Vector2(434, 136), 62)
	var equipment: Array = character.get("equipment", [])
	for i in 4:
		var y := 154.0 + 27.0 * i
		var row_center_y := y - 2.0
		_paint_mu_icon([62, 64, 66, 66][i],
			Rect2(436, row_center_y - 10, 20, 20))
		var item_id := int(equipment[i]) if i < equipment.size() else -1
		_paint_row_text("空" if item_id <= 0 else GameData.item_name(item_id),
			464, row_center_y, 11,
			HandpaintedUI.INK_SOFT if item_id <= 0 else HandpaintedUI.INK,
			"body")

	_paint_card(Rect2(420, 274, 204, 174))
	_paint_section_label("技能", Vector2(434, 294), 62)
	var slots: Array = character.get("skill_slots", [])
	for i in 6:
		var y := 311.0 + 22.0 * i
		var row_center_y := y - 1.0
		_paint_mu_icon(SKILL_SLOT_ICONS[i],
			Rect2(436, row_center_y - 9, 18, 18))
		var skill_id := int(slots[i]) if i < slots.size() else -1
		_paint_row_text("—" if skill_id < 0 else GameData.skill_name(skill_id),
			462, row_center_y, 10,
			HandpaintedUI.INK_SOFT if skill_id < 0 else HandpaintedUI.INK,
			"body")

func _draw_status_icons(character: Dictionary) -> void:
	var raw: Array = GameData.warpc(_member_id()).get("_raw16", [])
	if raw.size() < 51:
		return
	var shown := 0
	for k in 8:
		var packed := int(raw[43 + k]) & 0xFFFF
		var icon_id := packed & 0xFF
		var flag := (packed >> 8) & 0xFF
		if icon_id == 0 or flag == 0:
			continue
		if shown >= 8:
			break
		_paint_mu_icon(icon_id + 241,
			Rect2(164 + 26 * shown, 418, 20, 20))
		shown += 1
