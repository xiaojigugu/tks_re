extends "res://features/ui/minigames/MinigameBoard.gd"
## 旋转拼图，MG_rotate块号=图案×4+旋转。
## 原版 sub_42D3A4，MG_rotate.JVG 36块=9图案×4旋转，正向帧均为3。

const T6_SYMBOLS := ["乾", "兑", "离", "震", "巽", "坎", "艮", "坤", "中"]
const T6_ARROWS := ["↑", "→", "↓", "←"]
const T6_UPRIGHT_ROTATION := 3

var _t6_rot: Array = []
var _t6_sym: Array = []
var _t6_buttons: Array = []
var _t6_selected := -1

func initialize() -> void:
	title_text = "旋 转 拼 图"
	hint_text = "左键交换两格，右键旋转一格；令九格都转回正向。"
	if TouchControls.is_touch_enabled():
		hint_text = "点按交换两格，双指旋转一格；令九格都转回正向。"
	_t6_rot = []
	_t6_sym = []
	for i in 9:
		_t6_rot.append(0)
		_t6_sym.append(i)
	for i in 4:
		_t6_rot[randi() % 9] = randi_range(1, 3)
	if _t6_solved():
		_t6_rot[0] = 1
	var grid := get_node("GridContainer1") as GridContainer
	for i in 9:
		var tile := grid.get_node("T6Buttons%d" % i) as Control
		_tile_hit(tile).pressed.connect(_t6_left.bind(i))
		_tile_hit(tile).gui_input.connect(_t6_gui_input.bind(i))
		_t6_buttons.append(tile)
	_t6_refresh()

func _t6_gui_input(event: InputEvent, index: int) -> void:
	if _failed:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT:
			_t6_rot[index] = (int(_t6_rot[index]) + 1) % 4
			_t6_refresh()
			_check_t6()
			get_viewport().set_input_as_handled()

func _t6_left(index: int) -> void:
	if _failed:
		return
	if _t6_selected < 0:
		_t6_selected = index
		_t6_buttons[index].modulate = Color(1.3, 1.15, 0.7)
		return
	if _t6_selected == index:
		_t6_buttons[index].modulate = Color(1, 1, 1)
		_t6_selected = -1
		return
	var rot: int = _t6_rot[_t6_selected]
	_t6_rot[_t6_selected] = _t6_rot[index]
	_t6_rot[index] = rot
	var sym: int = _t6_sym[_t6_selected]
	_t6_sym[_t6_selected] = _t6_sym[index]
	_t6_sym[index] = sym
	_t6_buttons[_t6_selected].modulate = Color(1, 1, 1)
	_t6_selected = -1
	_t6_refresh()
	_check_t6()

func _t6_refresh() -> void:
	for i in 9:
		var art := _t6_buttons[i].get_node_or_null("Art") as TextureRect
		if art == null:
			continue
		var sym := int(_t6_sym[i])
		var rot := int(_t6_rot[i])
		var tex := _mg_texture("MG_rotate", sym * 4 + rot)
		if tex == null:
			tex = _mg_texture("MG_rotate", sym)
		art.texture = tex
		# 缺图时退回文字方位 + 箭头。
		_tile_label(_t6_buttons[i]).text = "" if tex != null else "%s\n%s" % [
			String(T6_SYMBOLS[sym]), String(T6_ARROWS[rot])]

func _t6_solved() -> bool:
	for value in _t6_rot:
		if int(value) != T6_UPRIGHT_ROTATION:
			return false
	return true

func _check_t6() -> void:
	if _t6_solved():
		succeed(1)
