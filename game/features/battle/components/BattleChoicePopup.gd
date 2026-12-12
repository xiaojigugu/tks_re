class_name BattleChoicePopup
extends Panel
## 武功/物品列表的固定视图。上层负责可用性规则；视图仅发送条目编号。

signal entry_selected(entry_id: int)
signal back_requested

const CHOICE_BUTTON_SCENE: PackedScene = preload("res://features/battle/components/BattleChoiceButton.tscn")
const COMMAND_BOARD := preload("res://art/ui/battle_handpainted/command_board.png")
const BRUSH_SELECTED := preload("res://art/ui/battle_handpainted/brush_attack_smear.png")
const MENU_POSITION := Vector2(434, 169)
const MENU_WIDTH := 136.0
const ROW_HEIGHT := 28.0
const MAX_VISIBLE_ROWS := 10
## 数量标签与 32px 图标同宽，水平居中对齐到同一中心线。
const ITEM_DESC_POS := Vector2(-368, 233)
const ITEM_DESC_SIZE := Vector2(280, 72)
const ITEM_CARD_POS := Vector2(-426, 199)
const ITEM_TITLE_POS := Vector2(-368, 220)
const ITEM_ICON_POS := Vector2(-414, 227)
const COUNT_OFFSET := Vector2(-414, 269)
const SKILL_DESC_POS := Vector2(-408, -23)
const SKILL_DESC_SIZE := Vector2(300, 200)
const SKILL_CARD_POS := Vector2(-422, -65)
const SKILL_TITLE_POS := Vector2(-408, -45)
const PANEL_BOTTOM_PADDING := 32.0

var _font: Font
var _painted := HandpaintedUI.new()
var _hovered_row := -1
var _description_is_item := false
var _hovered_name := ""

@onready var _scroll: ScrollContainer = %Scroll
@onready var _list: VBoxContainer = %List
@onready var _backdrop: Control = $Backdrop
@onready var _title: Label = $Title
@onready var _description: Label = $Description
@onready var _icon: TextureRect = $ItemIcon
@onready var _count: Label = $ItemCount

func configure(font: Font) -> void:
	_font = font
	_backdrop.visible = false
	_title.add_theme_font_override("font", _painted.font("heading"))
	_title.add_theme_font_size_override("font_size", 16)
	_title.add_theme_color_override("font_color", HandpaintedUI.INK)
	_title.add_theme_constant_override("outline_size", 0)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_description.add_theme_font_override("font", _painted.font("body"))
	_description.add_theme_font_size_override("font_size", 11)
	_description.add_theme_color_override("font_color", HandpaintedUI.INK_SOFT)
	_description.add_theme_constant_override("outline_size", 0)
	_description.add_theme_constant_override("line_spacing", 2)
	_count.add_theme_font_override("font", _painted.font("number"))
	_count.add_theme_font_size_override("font_size", 12)
	_count.add_theme_color_override("font_color", HandpaintedUI.CINNABAR)
	_count.add_theme_constant_override("outline_size", 0)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	queue_redraw()

func begin(title: String = "") -> void:
	clear()
	_title.text = title
	_title.visible = not title.is_empty()
	position = MENU_POSITION
	size = Vector2(MENU_WIDTH, ROW_HEIGHT)
	_scroll.scroll_horizontal = 0
	_scroll.scroll_vertical = 0
	_resize_to_rows()
	visible = true
	queue_redraw()

func add_entry(entry_id: int, text: String, disabled: bool = false,
		description: String = "", icon: Texture2D = null, count: int = -1) -> void:
	var button: Button = CHOICE_BUTTON_SCENE.instantiate()
	button.set_meta("entry_id", entry_id)
	button.text = text
	button.add_theme_font_override("font", _painted.font("body"))
	button.add_theme_font_size_override("font_size", 13)
	for color_name in [
		"font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
	]:
		button.add_theme_color_override(color_name, HandpaintedUI.PAPER)
	button.custom_minimum_size = Vector2(MENU_WIDTH, ROW_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.disabled = disabled
	button.focus_mode = Control.FOCUS_NONE if disabled else Control.FOCUS_ALL
	if disabled:
		button.add_theme_color_override("font_disabled_color", Color("#8C7A62"))
	button.set_meta("description", description)
	button.set_meta("icon", icon)
	button.set_meta("count", count)
	var background: TextureRect = button.get_node("RowBackground")
	background.texture = Assets.load_texture("jvg/wm/b008/f0004.png")
	background.modulate = Color(1, 1, 1, 0)
	button.mouse_entered.connect(_on_entry_hovered.bind(button, true))
	button.mouse_exited.connect(_on_entry_hovered.bind(button, false))
	button.focus_entered.connect(_on_entry_hovered.bind(button, true))
	button.focus_exited.connect(_on_entry_hovered.bind(button, false))
	button.focus_entered.connect(_scroll.ensure_control_visible.bind(button))
	button.pressed.connect(_on_entry_pressed.bind(entry_id))
	_list.add_child(button)
	_resize_to_rows()
	_wire_focus_neighbors()
	if not disabled and get_viewport().gui_get_focus_owner() == null:
		button.grab_focus()

func clear() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_description.text = ""
	_icon.texture = null
	_hovered_row = -1
	_description_is_item = false
	_hovered_name = ""
	_place_count(-1)
	queue_redraw()

func _wire_focus_neighbors() -> void:
	var enabled: Array[Button] = []
	for child in _list.get_children():
		var button := child as Button
		if button != null and not button.disabled:
			enabled.append(button)
	if enabled.is_empty():
		return
	for i in enabled.size():
		var previous := enabled[(i - 1 + enabled.size()) % enabled.size()]
		var next := enabled[(i + 1) % enabled.size()]
		enabled[i].focus_neighbor_top = previous.get_path()
		enabled[i].focus_neighbor_bottom = next.get_path()

func _resize_to_rows() -> void:
	var visible_rows := clampi(_list.get_child_count(), 1, MAX_VISIBLE_ROWS)
	size = Vector2(MENU_WIDTH, ROW_HEIGHT * visible_rows)
	_scroll.custom_minimum_size = size
	_backdrop.draw_rows = false
	_backdrop.update_layout(visible_rows, -1, not _title.text.is_empty())
	queue_redraw()

func _on_entry_hovered(button: Button, hovered: bool) -> void:
	if not hovered and button.has_focus():
		return
	var background: TextureRect = button.get_node("RowBackground")
	background.texture = Assets.load_texture(
		"jvg/wm/b008/f0006.png" if hovered else "jvg/wm/b008/f0004.png")
	background.modulate = Color(1, 1, 1, 0)
	button.add_theme_color_override("font_color",
		HandpaintedUI.GOLD_BRIGHT if hovered else HandpaintedUI.PAPER)
	if not hovered:
		_hovered_row = -1
		_description.text = ""
		_icon.texture = null
		_description_is_item = false
		_hovered_name = ""
		_place_count(-1)
		queue_redraw()
		return
	_hovered_row = button.get_index()
	_hovered_name = button.text
	_description.text = String(button.get_meta("description", ""))
	var count := int(button.get_meta("count", -1))
	var item := count >= 0
	_description_is_item = item
	_description.position = ITEM_DESC_POS if item else SKILL_DESC_POS
	_description.size = ITEM_DESC_SIZE if item else SKILL_DESC_SIZE
	_icon.texture = button.get_meta("icon") if button.has_meta("icon") else null
	_place_count(count if item else -1)
	queue_redraw()

func _place_count(count: int) -> void:
	if count < 0:
		_count.text = ""
		_count.position = COUNT_OFFSET
		return
	_count.text = str(count)
	_count.position = COUNT_OFFSET
	queue_redraw()

func _draw() -> void:
	if not visible:
		return
	var board := Rect2(Vector2.ZERO, size + Vector2(0, PANEL_BOTTOM_PADDING))
	draw_texture_rect(COMMAND_BOARD, board, false, Color(1, 1, 1, 0.98))
	if _title.visible and not _title.text.is_empty():
		_painted.draw_nine_patch(self, "menu_detail_note",
			Rect2(2, -47, 132, 40), 34)
	_painted.draw_asset(self, "brush_underline",
		Rect2(8, size.y - 5, size.x - 16, 4), Color(1, 1, 1, 0.55))

	for row in _list.get_child_count():
		if row == _hovered_row:
			draw_texture_rect(BRUSH_SELECTED,
				Rect2(2, row * ROW_HEIGHT + 1, size.x - 4, ROW_HEIGHT - 2),
				false, Color(1, 1, 1, 0.9))
		elif row > 0:
			draw_line(Vector2(9, row * ROW_HEIGHT),
				Vector2(size.x - 9, row * ROW_HEIGHT),
				Color(0.84, 0.76, 0.62, 0.18), 1.0)

	if _description.text.is_empty():
		return
	if _description_is_item:
		var item_text_width := ITEM_DESC_SIZE.x
		var body_step := _body_line_step()
		var item_lines := maxi(1,
			_painted.wrapped_lines(_description.text, item_text_width, 11).size())
		var item_height := clampf(68.0 + body_step * item_lines, 118.0, 154.0)
		var item_title_width := _painted.font("heading").get_string_size(
			_hovered_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var item_width := clampf(72.0 + maxf(item_title_width,
			_max_line_width(_description.text, item_text_width, 11)),
			236.0, 366.0)
		_painted.draw_nine_patch(self, "menu_detail_note",
			Rect2(ITEM_CARD_POS, Vector2(item_width, item_height)), 36)
		_painted.draw_nine_patch(self, "menu_detail_note",
			Rect2(ITEM_ICON_POS - Vector2(4, 4), Vector2(40, 40)), 18)
		_painted.draw_text(self, _hovered_name, ITEM_TITLE_POS, 14,
			HandpaintedUI.INK, "heading", true)
		if not _count.text.is_empty():
			_painted.draw_asset(self, "brush_underline",
				Rect2(ITEM_ICON_POS.x + 4, COUNT_OFFSET.y - 6, 24, 3),
				Color(1, 1, 1, 0.68))
	else:
		var skill_text_width := SKILL_DESC_SIZE.x
		var body_step := _body_line_step()
		var skill_lines := maxi(1,
			_painted.wrapped_lines(_description.text, skill_text_width, 11).size())
		var skill_height := clampf(78.0 + body_step * skill_lines,
			122.0, 236.0)
		var skill_title_width := _painted.font("heading").get_string_size(
			_hovered_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var skill_width := clampf(28.0 + maxf(skill_title_width,
			_max_line_width(_description.text, skill_text_width, 11)),
			180.0, 340.0)
		_painted.draw_nine_patch(self, "menu_detail_note",
			Rect2(SKILL_CARD_POS, Vector2(skill_width, skill_height)), 38)
		_painted.draw_text(self, _hovered_name, SKILL_TITLE_POS, 15,
			HandpaintedUI.INK, "heading", true)

func _max_line_width(text_value: String, max_width: float, size: int) -> float:
	var widest := 0.0
	var font := _painted.font("body")
	for line in _painted.wrapped_lines(text_value, max_width, size):
		widest = maxf(widest,
			font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	return widest

func _body_line_step() -> float:
	return _painted.font("body").get_height(11) + 2.0

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT:
			back_requested.emit()
			accept_event()

func _on_entry_pressed(entry_id: int) -> void:
	entry_selected.emit(entry_id)
