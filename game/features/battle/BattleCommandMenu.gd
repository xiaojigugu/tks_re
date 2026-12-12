class_name BattleCommandMenu
extends Control
## 原版 sub_452658 命令矩形 (434,129,136,28*n)；只呈现指令并向上发送选择。
signal command_selected(command: StringName)

## 战斗指令文字的原版位图字体（FONT9696 + 1px 黑投影）。
const BATTLE_FONT := preload("res://features/ui/BattleBitmapFont.gd")

## 原版 sub_452658 的硬编码矩形：x=434、y=129、w=136、行高 28。
const MENU_POSITION := Vector2(434, 129)
const MENU_WIDTH := 136.0
const ROW_HEIGHT := 28
## 原版 43989B/439C4A 的顶/底边各 10px；手绘木牌保留同样的上沿，
## 底部再留出 28px 让木牌边缘和行底之间有完整收口。
const PANEL_TOP_PADDING := 10.0
const PANEL_BOTTOM_PADDING := 28.0
const LABEL_COLUMN_WIDTH := 52.0
## 行内两列的**局部**左上角（相对按钮，按钮 = 整条行矩形）。
## 绝对落点 = 面板原点 434,129 + 按钮(0,28i) + 这里 → 文字盒 (448,130) / (499,130)，
## 即原版 439411 的 `44E49C(x+8, row_y+2)` 再按 52px 列居中；录像 0655 实测
## 「移」ink 起 x_game 469.4、「動」517.7，对应盒中心 474 / 525。
const LABEL_COLUMN_POSITIONS := [Vector2(14, 1), Vector2(65, 1)]
## 439601 `44B028(0x1F=31)` = 调色板白（FCOLOR32 0xFFFF）；悬停 4394DD
## `44B028(0x15=21)` = 调色板青（FCOLOR22 0x07FF）。原版只用这两档
## （43961C 的 0x01 是禁用项灰，重制版没有禁用指令）。
const LABEL_NORMAL := Color(1, 1, 1, 1)
const LABEL_HOVER := Color(0, 1, 1, 1)
## 43961C `44B028(0x01)`：移动后「移動」仍留在菜单里，只换成 0 基色板 1 的灰色；
## 439601 的白色/青色只用于可用项。禁用项不响应悬停青色、点击也不派发命令。
const LABEL_DISABLED := Color(0.52, 0.52, 0.52, 1)
const COMMAND_BUTTON_SCENE: PackedScene = preload("res://features/battle/components/BattleCommandButton.tscn")
const COMMAND_ICONS := {
	"move": [
		preload("res://art/ui/battle_handpainted/icon_move_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_move_attack.png"),
	],
	"sword": [
		preload("res://art/ui/battle_handpainted/icon_sword_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_sword_attack.png"),
	],
	"skill": [
		preload("res://art/ui/battle_handpainted/icon_skill_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_skill_attack.png"),
	],
	"item": [
		preload("res://art/ui/battle_handpainted/icon_item_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_item_attack.png"),
	],
	"defend": [
		preload("res://art/ui/battle_handpainted/icon_defend_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_defend_attack.png"),
	],
	"retreat": [
		preload("res://art/ui/battle_handpainted/icon_retreat_cream.png"),
		preload("res://art/ui/battle_handpainted/icon_retreat_attack.png"),
	],
}

var _font: Font

@onready var _panel: Panel = $Panel
@onready var _inner: Panel = $Inner
@onready var _commands: Control = $Commands
@onready var _backdrop: Control = $Panel/Backdrop
@onready var _painted_board: TextureRect = $Panel/PaintedBoard
@onready var _painted_selection: TextureRect = $Panel/PaintedSelection
@onready var _description: Label = $Description

func configure(font: Font) -> void:
	_font = font
	# 439549：悬停说明是 FTYPE0@16（desc16），调色板 0x10=16 → FCOLOR17 米白。
	BATTLE_FONT.apply(_description, &"desc16", BATTLE_FONT.palette(16))

func show_commands(commands: Array) -> void:
	clear()
	_draw_panel(Rect2(434, 129, 136, commands.size() * ROW_HEIGHT))
	for row in commands.size():
		var command := StringName(commands[row][0])
		var description := ""
		var disabled: bool = commands[row].size() > 2 and bool(commands[row][2])
		if String(command).begins_with("skill:"):
			description = GameData.skill_description(int(String(command).trim_prefix("skill:")))
		elif command == &"item" or command == &"escape":
			description = GameData.skill_description(99 if command == &"item" else 98)
		_add_command(String(commands[row][1]), row,
			_on_command_selected.bind(command), description, disabled,
			_icon_kind(command))
	_wire_focus_neighbors()
	for child in _commands.get_children():
		var button := child as Button
		if button != null and not button.disabled:
			button.grab_focus()
			_set_hover_row(button.get_index())
			break

func clear() -> void:
	_panel.visible = false
	_inner.visible = false
	_painted_board.visible = false
	_painted_selection.visible = false
	_description.text = ""
	for child in _commands.get_children():
		_commands.remove_child(child)
		child.queue_free()

func _on_command_selected(command: StringName) -> void:
	command_selected.emit(command)

func _draw_panel(rect: Rect2) -> void:
	_panel.position = rect.position
	_panel.size = rect.size
	_panel.visible = true
	_painted_board.visible = true
	_painted_board.position = Vector2(0, -PANEL_TOP_PADDING)
	_painted_board.size = rect.size + Vector2(
		0, PANEL_TOP_PADDING + PANEL_BOTTOM_PADDING)
	_painted_selection.visible = false
	_backdrop.visible = false
	_backdrop.update_layout(int(rect.size.y / ROW_HEIGHT))

func _add_command(text: String, row: int, callback: Callable, description: String = "",
		disabled: bool = false, icon_kind: String = "sword") -> void:
	var button: Button = COMMAND_BUTTON_SCENE.instantiate()
	button.text = text
	button.set_meta("description", description)
	button.set_meta("disabled_row", disabled)
	# 原版 4393A8 的每行是整条 (434, 129+28i, 136, 28)：命中矩形与绘制矩形相同，
	# 指针落在行内任意位置都亮黄条（4394A5 选中的行画 wm b8 f6）。旧实现把按钮
	# 缩到 (440,132,124,26)，行内 3~6px 的边带不触发高亮，与录像手感不同。
	button.size = Vector2(MENU_WIDTH, ROW_HEIGHT)
	button.position = MENU_POSITION + Vector2(0, row * ROW_HEIGHT)
	button.disabled = disabled
	button.focus_mode = Control.FOCUS_NONE if disabled else Control.FOCUS_ALL
	button.add_theme_font_override("font", _font)
	var transparent_text := Color(0, 0, 0, 0)
	button.add_theme_color_override("font_color", transparent_text)
	button.add_theme_color_override("font_hover_color", transparent_text)
	button.add_theme_color_override("font_hover_pressed_color", transparent_text)
	button.add_theme_color_override("font_pressed_color", transparent_text)
	button.add_theme_color_override("font_focus_color", transparent_text)
	button.add_theme_color_override("font_disabled_color", transparent_text)
	var compact_text := text.replace(" ", "")
	button.set_meta("icon_kind", icon_kind)
	var icon := button.get_node_or_null("Icon") as TextureRect
	if icon != null:
		icon.texture = COMMAND_ICONS[icon_kind][0]
	var left_count := (compact_text.length() + 1) / 2
	var labels: Array[Label] = []
	for entry in [
		["LeftText", compact_text.substr(0, left_count)],
		["RightText", compact_text.substr(left_count)],
	]:
		var label := button.get_node_or_null(String(entry[0])) as Label
		if label == null:
			continue
		label.text = String(entry[1])
		# 439411：指令名是 FTYPE2@24（menu24 同一区段），投影开；两列均在完整行高内居中。
		BATTLE_FONT.apply(label, &"text24", LABEL_DISABLED if disabled else LABEL_NORMAL)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		labels.append(label)
	if not disabled:
		button.mouse_entered.connect(_set_command_label_color.bind(labels, LABEL_HOVER))
		button.mouse_entered.connect(_set_hover_row.bind(row))
		button.mouse_exited.connect(_on_command_mouse_exited.bind(button, labels, row))
		button.focus_entered.connect(_set_command_label_color.bind(labels, LABEL_HOVER))
		button.focus_exited.connect(_set_command_label_color.bind(labels, LABEL_NORMAL))
		button.focus_entered.connect(_set_hover_row.bind(row))
		button.pressed.connect(callback)
	_commands.add_child(button)

func _on_command_mouse_exited(button: Button, labels: Array[Label], row: int) -> void:
	if button.has_focus():
		return
	_set_command_label_color(labels, LABEL_NORMAL)
	_set_hover_row(-1)

func _wire_focus_neighbors() -> void:
	var enabled: Array[Button] = []
	for child in _commands.get_children():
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

func _set_command_label_color(labels: Array[Label], color: Color) -> void:
	for label in labels:
		label.add_theme_color_override("font_color", color)

func _set_hover_row(row: int) -> void:
	if row >= 0 and row < _commands.get_child_count():
		var button := _commands.get_child(row) as Button
		if button != null and bool(button.get_meta("disabled_row", false)):
			row = -1
	if row >= 0 and _panel.visible:
		_painted_selection.visible = true
		_painted_selection.position = Vector2(0, row * ROW_HEIGHT)
		_painted_selection.size = Vector2(_panel.size.x, ROW_HEIGHT)
	else:
		_painted_selection.visible = false
	for index in _commands.get_child_count():
		var button := _commands.get_child(index) as Button
		if button == null:
			continue
		var icon := button.get_node_or_null("Icon") as TextureRect
		if icon == null:
			continue
		var kind := String(button.get_meta("icon_kind", "sword"))
		icon.texture = COMMAND_ICONS[kind][1 if index == row else 0]
	_backdrop.update_layout(_commands.get_child_count(), row)
	_description.text = String(_commands.get_child(row).get_meta("description", "")) \
		if row >= 0 else ""

func _icon_kind(command: StringName) -> String:
	var value := String(command)
	if value.begins_with("skill:") or value == "pet_skills":
		return "skill"
	if value == "item":
		return "item"
	if value == "defend":
		return "defend"
	if value == "escape" or value == "retreat":
		return "retreat"
	if value == "move":
		return "move"
	return "sword"
