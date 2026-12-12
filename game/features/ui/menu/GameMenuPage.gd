class_name GameMenuPage
extends Control
## 原版位图菜单的页面基类；页面持有数据与会话状态，不依赖父菜单。

const STAT_LABELS := [
	["攻击", 244], ["防御", 267], ["命中", 290], ["闪避", 313],
	["速度", 336], ["幸运", 359], ["悟性", 382], ["移动", 405],
]
const STAT_KEYS := ["atk", "def", "hit", "eva", "spd", "luk", "wis", "mov"]
const SKILL_SLOT_ICONS := [58, 58, 59, 59, 60, 61]
const PORTRAIT_LAYER_SCENE := preload("res://features/ui/menu/GameMenuPortraitLayer.tscn")

var _state: GameMenuState
var _data: GameMenuData
var _sprites: GameMenuSprites
var _portrait_layer: Variant

const MENU_TEXT_SCALE := 0.8
const PAINTED_PAGE_RECT := Rect2(133, 55, 500, 403)
const ROSTER_CHAR_TOP := 118.0
const ROSTER_CHAR_STEP := 32.0
const ROSTER_PET_TOP := 333.0
const ROSTER_PET_STEP := 40.0
const SKILL_SLOT_TOP := 95.0
const SKILL_SLOT_STEP := 35.0

## 二级页签统一留 2px 缝，和顶部主菜单页签的间距一致。
const ITEM_TAB_X := 153.0
const ITEM_TAB_Y := 120.0
const ITEM_TAB_W := 51.0
const ITEM_TAB_H := 20.0
const ITEM_TAB_STEP := 53.0
const SKILL_TAB_X := 219.0
const SKILL_TAB_Y := 98.0
const SKILL_TAB_W := 40.0
const SKILL_TAB_H := 42.0
const SKILL_TAB_STEP := 42.0
const EQUIP_TAB_X := 230.0
const EQUIP_TAB_Y := 51.0
const EQUIP_TAB_W := 59.0
const EQUIP_TAB_H := 24.0
const EQUIP_TAB_STEP := 61.0
const PARTY_TAB_X := 215.0
const PARTY_TAB_Y := 56.0
const PARTY_TAB_W := 58.0
const PARTY_TAB_H := 30.0
const PARTY_TAB_STEP := 60.0
const SAVE_TAB_X := 478.0
const SAVE_TAB_Y := 15.0
const SAVE_TAB_W := 27.0
const SAVE_TAB_H := 19.0
const SAVE_TAB_STEP := 29.0

func _ready() -> void:
	_ensure_portrait_layer()

func configure(state: GameMenuState, data: GameMenuData, sprites: GameMenuSprites) -> void:
	_state = state
	_data = data
	_sprites = sprites
	_ensure_portrait_layer()
	queue_redraw()

## 分类页签几何：每格 56x24、水平间距 61（x 起点由调用方给）。
## `hovered` 只改描边颜色，不改几何：原版页签是「选中=深底亮框」，
## hover 没有独立帧，这里用更亮的描边表示指针所在格。
func _draw_category_tabs(labels: Array, selected: int, x: float, y: float,
		hovered: int = -1) -> void:
	for index in labels.size():
		var rect := Rect2(x + 61 * index, y, 56, 24)
		var active := index == selected
		draw_rect(rect, Color("#868b72") if active else Color("#ae9e7f"))
		var border := Color("#e1d0a4") if active else Color("#cdbb96")
		if not active and index == hovered:
			border = Color("#f4e9d0")
		draw_rect(rect, border, false, 1.0)
		var label: String = labels[index]
		var width := MenuFont.text_width(label, 24) * MENU_TEXT_SCALE
		draw_set_transform(Vector2(rect.position.x + (rect.size.x - width) * 0.5,
			rect.position.y + 2.5), 0.0, Vector2.ONE * MENU_TEXT_SCALE)
		MenuFont.draw(self, label, 0, 0, 24,
			Color("#adf4dc") if active else Color("#f4e9d0"))
		draw_set_transform(Vector2.ZERO)

func _member_id() -> int:
	return _data.member_id()

func _character() -> Dictionary:
	return _data.character()

func _is_pet_selected() -> bool:
	return _state != null and _state.selected_is_pet

func _selected_pet() -> Dictionary:
	return _data.selected_pet()

func _actor_name() -> String:
	return _data.actor_name()

func _learnable_skills(category: int, focus: int = -1) -> Array:
	return _data.learnable_skills(category, focus)

func _inventory_rows(category: int) -> Array:
	return _data.inventory_rows(category)

func _inventory_item_disabled(item_id: int) -> bool:
	return _data.inventory_item_disabled(item_id)

func _equip_candidates(category: int) -> Array:
	return _data.equip_candidates(category)

func _item_stat(item_id: int, index: int) -> int:
	return _data.item_stat(item_id, index)

func _percent(value) -> int:
	return _data.percent(value)

func _collection_percent(count: int) -> int:
	return _data.collection_percent(count)

func _team_members() -> Array:
	return _data.team_members()

func _journal_entries(kind: int) -> Array:
	return _data.journal_entries(kind)

func _save_index(slot: int) -> Dictionary:
	return _data.save_index(slot)

func _native_save_index(slot: int) -> Dictionary:
	return _data.native_save_index(slot)

func _draw_item_description(item_id: int, visible_row: int, list_top: float) -> void:
	if item_id < 0 or visible_row < 0:
		return
	var base_y := list_top + 31.0 * visible_row
	var box_y := base_y + 31.0
	if box_y > 360.0:
		box_y = base_y - 139.0
	_blit(158, 252, box_y)
	MenuFont.draw_wrapped(self, GameData.item_description(item_id), 262, box_y + 8,
		350, 16, MenuFont.palette(16), box_y + 111)
	_draw_item_extra(item_id, box_y)

func _draw_item_extra(item_id: int, box_y: float) -> void:
	var extra := GameData.item_extra_description(item_id)
	if extra.strip_edges().is_empty():
		return
	var text_h := MenuFont.wrapped_line_count([{"text": extra}], 350, 16) * 16
	var panel_h := mini(113.0, 16.0 + text_h + 16.0)
	var panel_y := box_y + 113.0
	if panel_y + panel_h > 452.0:
		panel_y = maxf(38.0, box_y - panel_h)
	var texture := _mu(158)
	if texture != null:
		var offset := _mu_offset(158)
		var style := StyleBoxTexture.new()
		style.texture = texture
		style.texture_margin_left = 10
		style.texture_margin_right = 10
		style.texture_margin_top = 20
		style.texture_margin_bottom = 16
		draw_style_box(style,
			Rect2(252 + offset.x, panel_y + offset.y, texture.get_width(), panel_h))
	MenuFont.draw(self, "附加属性", 262, panel_y + 3, 16, MenuFont.palette(19))
	MenuFont.draw_wrapped(self, extra, 262, panel_y + 19, 350, 16,
		MenuFont.palette(16), panel_y + 19 + text_h + 4)

func _mu(frame: int) -> Texture2D:
	return _sprites.frame_texture(frame)

func _mu_offset(frame: int) -> Vector2:
	return _sprites.frame_offset(frame)

func _paint_asset(asset_name: String, rect: Rect2,
		modulate: Color = Color.WHITE) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_asset(self, asset_name, rect, modulate)

func _paint_center(asset_name: String, center: Vector2,
		scale: float = HandpaintedUI.ART_SCALE,
		modulate: Color = Color.WHITE) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_center(self, asset_name, center, scale, modulate)

func _paint_nine(asset_name: String, rect: Rect2,
		margin_source: int = 42) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_nine_patch(self, asset_name, rect,
		margin_source)

func _paint_text(text_value: String, position: Vector2, size: int,
		color: Color = HandpaintedUI.INK, role: String = "body",
		shadow: bool = false, bold: bool = false) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_text(self, text_value, position, size,
		color, role, shadow, bold)

func _paint_row_text(text_value: String, x: float, center_y: float,
		size: int, color: Color = HandpaintedUI.INK,
		role: String = "body", bold: bool = false) -> void:
	_paint_text(text_value, Vector2(x, center_y + float(size) * 0.35),
		size, color, role, false, bold)

func _paint_centered_text(text_value: String, center: Vector2, size: int,
		color: Color = HandpaintedUI.INK, role: String = "body") -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_centered_text(self, text_value, center, size,
		color, role)

func _paint_wrapped(text_value: String, position: Vector2, max_width: float,
		size: int, color: Color = HandpaintedUI.INK_SOFT,
		role: String = "body", max_lines: int = 8,
		loose: float = 0.0) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_wrapped(self, text_value, position, max_width,
		size, color, role, max_lines, loose)

func _paint_wrapped_window(text_value: String, position: Vector2,
		max_width: float, size: int, color: Color,
		first_line: int, visible_lines: int) -> int:
	if _sprites == null or _sprites.handpainted == null:
		return 0
	return _sprites.handpainted.draw_wrapped_window(self, text_value,
		position, max_width, size, color, first_line, visible_lines)

func _wrapped_lines(text_value: String, max_width: float,
		size: int) -> Array[String]:
	if _sprites == null or _sprites.handpainted == null:
		return []
	return _sprites.handpainted.wrapped_lines(text_value, max_width, size)

func _paint_divider(center: Vector2, width: float, alpha: float = 0.82) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_divider(self, center, width, alpha)

func _paint_arrow(center: Vector2, direction: int, enabled: bool = true) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_arrow(self, center, direction, enabled)

func _paint_meter(rect: Rect2, ratio: float,
		fill: Color = HandpaintedUI.JADE) -> void:
	if _sprites == null or _sprites.handpainted == null:
		return
	_sprites.handpainted.draw_meter(self, rect, ratio, fill)

func _paint_page(title: String, subtitle: String,
		seal_asset: String = "seal_inventory") -> void:
	_paint_nine("menu_sheet", PAINTED_PAGE_RECT, 54)
	_paint_text(title, Vector2(153, 88), 21, HandpaintedUI.INK,
		"heading", true)
	_paint_divider(Vector2(190, 95), 70, 0.9)
	_paint_text(subtitle, Vector2(153, 107), 10,
		HandpaintedUI.INK_SOFT, "body")
	_paint_center(seal_asset, Vector2(603, 79), 0.24)

func _paint_card(rect: Rect2) -> void:
	_paint_nine("menu_detail_note", rect, 38)

func _paint_section_label(label: String, position: Vector2,
		width: float = 80.0) -> void:
	_paint_text(label, position, 14, HandpaintedUI.INK, "heading")
	_paint_divider(position + Vector2(width * 0.5, 5), width, 0.7)

func _paint_paper_button(rect: Rect2, label: String, active: bool = false,
		font_size: int = 12) -> void:
	_paint_asset("shop_mode_selected" if active else "shop_mode_idle", rect)
	_paint_centered_text(label, rect.position + rect.size * 0.5, font_size,
		HandpaintedUI.GOLD_BRIGHT if active else HandpaintedUI.INK, "title")

func _paint_item_note(item_id: int, rect: Rect2,
		context: String = "") -> void:
	_paint_nine("menu_detail_note", rect, 38)
	if item_id < 0:
		_paint_text("悬停物品", rect.position + Vector2(12, 28), 13,
			HandpaintedUI.INK_SOFT, "title")
		_paint_text("查看物品说明", rect.position + Vector2(12, 45), 10,
			HandpaintedUI.INK_SOFT, "body")
		return
	_paint_text(GameData.item_name(item_id), rect.position + Vector2(12, 26),
		15, HandpaintedUI.INK, "title", true)
	var category := context
	if category.is_empty():
		category = "物品"
	_paint_text("%s  ·  持有 %d" % [category, GameState.item_count(item_id)],
		rect.position + Vector2(12, 43), 10, HandpaintedUI.CINNABAR, "body")
	var icon := int(GameData.item(item_id).get("icon", -1))
	if icon >= 0:
		_paint_mu_icon(icon + 130,
			Rect2(rect.position + Vector2(12, 58), Vector2(32, 32)))
	_paint_wrapped(GameData.item_description(item_id),
		rect.position + Vector2(12, 112), rect.size.x - 24, 11,
		HandpaintedUI.INK_SOFT, "body", 5)
	var extra := GameData.item_extra_description(item_id)
	if not extra.strip_edges().is_empty():
		_paint_text(extra, rect.position + Vector2(12, rect.size.y - 22),
			10, HandpaintedUI.CINNABAR, "body")

func _paint_portrait(frame: int, rect: Rect2,
		modulate: Color = Color.WHITE) -> void:
	var image := _mu(frame)
	if image == null:
		return
	draw_texture_rect(image, rect, false, modulate)

## 灵兽头像来自 Fa 图集（WarPC.portrait），不能用肖像编号 +211 当 Mu 帧号。
func _paint_pet_portrait(species_id: int, rect: Rect2,
		modulate: Color = Color.WHITE) -> void:
	var species := BeastCatalog.species(species_id)
	if species.is_empty():
		return
	var portrait_id := int(GameData.warpc(int(species.get("warpc_id", -1))).get(
		"portrait", -1))
	if portrait_id < 0:
		return
	var texture := GameData.portrait_texture(portrait_id,
		GameData.PORTRAIT_FA_SMALL)
	if texture == null:
		return
	_ensure_portrait_layer().add_entry(texture, rect, modulate)

func _draw_handpainted_roster(selected_index: int,
		allowed: Callable = Callable(), selected_is_pet: bool = false) -> void:
	_portrait_begin()
	_paint_nine("roster_board", Rect2(8, 53, 119, 387), 80)
	_paint_text("同 行", Vector2(18, 78), 18, HandpaintedUI.GOLD_BRIGHT,
		"title", true)
	_paint_center("seal_party", Vector2(102, 75), 0.28)
	_paint_divider(Vector2(66, 91), 92, 0.68)
	_paint_text("武 将", Vector2(16, 102), 9, HandpaintedUI.CINNABAR,
		"title")
	for row in mini(GameState.party.size(), 6):
		var member_id := int(GameState.party[row])
		var member := GameState.character(member_id)
		var enabled := true
		if allowed.is_valid():
			enabled = bool(allowed.call(member_id))
		var selected := enabled and not selected_is_pet and row == selected_index
		var row_y := ROSTER_CHAR_TOP + row * ROSTER_CHAR_STEP
		var portrait_frame := _portrait_frame(member_id)
		var portrait_size := 29.0 if selected else 26.0
		var portrait_pos := Vector2(12, row_y - 4)
		var tint := Color.WHITE if enabled else Color(0.55, 0.50, 0.42, 0.8)
		_paint_portrait(portrait_frame,
			Rect2(portrait_pos, Vector2.ONE * portrait_size), tint)
		if selected:
			_paint_asset("brush_underline",
				Rect2(11, row_y + 25, 108, 3), Color(1, 1, 1, 0.9))
		var name_color := HandpaintedUI.GOLD_BRIGHT \
			if selected else (HandpaintedUI.PAPER if enabled else Color("#8F8067"))
		_paint_text(GameData.character_name(member_id), Vector2(43, row_y + 1),
			11 if selected else 10, name_color, "title", false, selected)
		_paint_text("生 %d  内 %d" % [int(member.get("hp", 0)),
			int(member.get("mp", 0))], Vector2(43, row_y + 16), 8,
			HandpaintedUI.INK_SOFT if enabled else Color("#7F7969"), "number")

	_paint_divider(Vector2(66, 309), 92, 0.52)
	_paint_text("灵 兽", Vector2(16, 320), 9, HandpaintedUI.CINNABAR,
		"title")
	for row in mini(GameState.pets.size(), PetRoster.MAX_PETS):
		var pet: Dictionary = GameState.pets[row]
		var selected := selected_is_pet and row == selected_index
		var row_y := ROSTER_PET_TOP + row * ROSTER_PET_STEP
		if selected:
			_paint_asset("brush_selected_row",
				Rect2(10, row_y - 3, 114, 27), Color(1, 1, 1, 0.7))
		_paint_pet_portrait(int(pet.get("species_id", -1)),
			Rect2(12, row_y - 1, 22, 22))
		var name_color := HandpaintedUI.GOLD_BRIGHT \
			if selected else HandpaintedUI.PAPER
		_paint_text(String(pet.get("display_name", "灵兽")),
			Vector2(39, row_y - 1), 9, name_color, "title", false, selected)
		var active := int(pet.get("pet_uid", -1)) == GameState.active_pet_uid
		var meta_color := HandpaintedUI.PAPER if selected else Color("#C9B99B")
		_paint_text("Lv.%d" % int(pet.get("level", 1)),
			Vector2(39, row_y + 10), 7,
			meta_color, "number")
		if active:
			_paint_text("跟随", Vector2(72, row_y + 10), 7,
				HandpaintedUI.GOLD_BRIGHT, "number")
		_paint_text("生 %d  内 %d" % [int(pet.get("hp", 0)),
			int(pet.get("mp", 0))], Vector2(39, row_y + 19), 7,
			meta_color, "number")

func _paint_mu_icon(frame: int, rect: Rect2,
		modulate: Color = Color.WHITE) -> void:
	var texture := _mu(frame)
	if texture == null:
		return
	draw_texture_rect(texture, rect, false, modulate)

func _blit(frame: int, x: float, y: float, alpha: float = 1.0) -> void:
	var texture := _mu(frame)
	if texture == null:
		return
	var rect := Rect2(x + _mu_offset(frame).x, y + _mu_offset(frame).y, texture.get_width(), texture.get_height())
	self.draw_texture_rect(texture, rect, false, Color(1, 1, 1, alpha))

func _ensure_portrait_layer():
	if _portrait_layer == null:
		_portrait_layer = PORTRAIT_LAYER_SCENE.instantiate()
		_portrait_layer.name = "PortraitLayer"
		add_child(_portrait_layer)
	return _portrait_layer

func _portrait_begin() -> void:
	_ensure_portrait_layer().clear_entries()

## 原版位图文字的高清字模同样走独立线性过滤层，按 manifest 的逻辑矩形绘制。
func _text_frame_blit(frame: int, x: float, y: float, alpha: float = 1.0) -> void:
	var texture := _sprites.text_frame_texture(frame)
	if texture == null:
		return
	var size := _sprites.frame_size(frame)
	if size == Vector2.ZERO:
		size = texture.get_size()
	var offset := _mu_offset(frame)
	_ensure_portrait_layer().add_entry(texture,
		Rect2(x + offset.x, y + offset.y, size.x, size.y),
		Color(1, 1, 1, alpha))

## 头像走独立 CanvasItem：纹理保持 4×，但按原版 70×70 逻辑矩形绘制，
## 并单独启用线性过滤；其余菜单像素图仍使用原来的最近邻过滤。
func _portrait_blit(frame: int, x: float, y: float, alpha: float = 1.0) -> void:
	var texture := _mu(frame)
	if texture == null:
		return
	var size := _sprites.frame_size(frame)
	if size == Vector2.ZERO:
		size = texture.get_size()
	var offset := _mu_offset(frame)
	_ensure_portrait_layer().add_entry(texture,
		Rect2(x + offset.x, y + offset.y, size.x, size.y),
		Color(1, 1, 1, alpha))

## 存档页头像与等级文字有局部重叠，必须留在父 CanvasItem 的原绘制顺序里。
func _portrait_blit_inline(frame: int, x: float, y: float,
		alpha: float = 1.0) -> void:
	var texture := _mu(frame)
	if texture == null:
		return
	var size := _sprites.frame_size(frame)
	if size == Vector2.ZERO:
		size = texture.get_size()
	var offset := _mu_offset(frame)
	draw_texture_rect(texture, Rect2(x + offset.x, y + offset.y, size.x, size.y),
		false, Color(1, 1, 1, alpha))

func _panel(frame: int, x: float, y: float, alpha32: int = 32) -> void:
	_blit(frame, x, y, alpha32 / 32.0)

func _text(text_value: String, x: float, y: float, color_index: int = 16, size: int = 24, shadow := false) -> void:
	var scale_factor := MENU_TEXT_SCALE if size == 24 else 1.0
	draw_set_transform(Vector2(x, y + (size - size * scale_factor) * 0.5),
		0.0, Vector2.ONE * scale_factor)
	MenuFont.draw(self, text_value, 0, 0, size, MenuFont.palette(color_index), shadow)
	draw_set_transform(Vector2.ZERO)

func _text_right(text_value: String, right_x: float, y: float, color_index: int = 16, size: int = 24) -> void:
	var scale_factor := MENU_TEXT_SCALE if size == 24 else 1.0
	_text(text_value, right_x - MenuFont.text_width(text_value, size) * scale_factor,
		y, color_index, size)

func _hpmp_color(current: int, maximum: int) -> int:
	if current * 2 < maximum:
		return 18
	if current >= maximum:
		return 16
	return 19

func _portrait_frame(member_id: int) -> int:
	var record := GameData.warpc(member_id)
	if record.is_empty():
		return -1
	var raw: Array = record.get("_raw16", [])
	var override := int(raw[261]) if raw.size() > 261 else 0
	if override > 0:
		return override
	return int(record.get("portrait", 0)) + 211
