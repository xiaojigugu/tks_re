class_name HandpaintedUI
extends RefCounted
## Shared renderer for the confirmed hand-painted menu and shop materials.
##
## The source artwork is authored at 1920x1440. Every helper below maps it to
## the 640x480 logical viewport so the game uses individual reusable pieces.

const TEXTURES := {
	"brush_divider": preload("res://art/ui/handpainted/brush_divider.png"),
	"brush_selected_row": preload("res://art/ui/handpainted/brush_selected_row.png"),
	"brush_underline": preload("res://art/ui/handpainted/brush_underline.png"),
	"cat_tab_0": preload("res://art/ui/handpainted/cat_tab_0.png"),
	"cat_tab_1": preload("res://art/ui/handpainted/cat_tab_1.png"),
	"cat_tab_2": preload("res://art/ui/handpainted/cat_tab_2.png"),
	"cat_tab_3": preload("res://art/ui/handpainted/cat_tab_3.png"),
	"cat_tab_4": preload("res://art/ui/handpainted/cat_tab_4.png"),
	"cat_tab_5": preload("res://art/ui/handpainted/cat_tab_5.png"),
	"cat_tab_selected": preload("res://art/ui/handpainted/cat_tab_selected.png"),
	"coin": preload("res://art/ui/handpainted/coin.png"),
	"menu_detail_note": preload("res://art/ui/handpainted/menu_detail_note.png"),
	"menu_sheet": preload("res://art/ui/handpainted/menu_sheet.png"),
	"qty_1": preload("res://art/ui/handpainted/qty_1.png"),
	"qty_5": preload("res://art/ui/handpainted/qty_5.png"),
	"qty_all": preload("res://art/ui/handpainted/qty_all.png"),
	"roster_board": preload("res://art/ui/handpainted/roster_board.png"),
	"seal_buy": preload("res://art/ui/handpainted/seal_buy.png"),
	"seal_cancel": preload("res://art/ui/handpainted/seal_cancel.png"),
	"seal_confirm": preload("res://art/ui/handpainted/seal_confirm.png"),
	"seal_inventory": preload("res://art/ui/handpainted/seal_inventory.png"),
	"seal_party": preload("res://art/ui/handpainted/seal_party.png"),
	"seal_shop": preload("res://art/ui/handpainted/seal_shop.png"),
	"seal_sell": preload("res://art/ui/handpainted/seal_sell.png"),
	"seal_three": preload("res://art/ui/handpainted/seal_three.png"),
	"shop_button_dark": preload("res://art/ui/handpainted/shop_button_dark.png"),
	"shop_button_light": preload("res://art/ui/handpainted/shop_button_light.png"),
	"shop_detail_note": preload("res://art/ui/handpainted/shop_detail_note.png"),
	"shop_mode_idle": preload("res://art/ui/handpainted/shop_mode_idle.png"),
	"shop_mode_selected": preload("res://art/ui/handpainted/shop_mode_selected.png"),
	"shop_sheet": preload("res://art/ui/handpainted/shop_sheet.png"),
	"shop_title_plaque": preload("res://art/ui/handpainted/shop_title_plaque.png"),
	"tab_0": preload("res://art/ui/handpainted/tab_0.png"),
	"tab_1": preload("res://art/ui/handpainted/tab_1.png"),
	"tab_2": preload("res://art/ui/handpainted/tab_2.png"),
	"tab_3": preload("res://art/ui/handpainted/tab_3.png"),
	"tab_4": preload("res://art/ui/handpainted/tab_4.png"),
	"tab_5": preload("res://art/ui/handpainted/tab_5.png"),
	"tab_selected": preload("res://art/ui/handpainted/tab_selected.png"),
}
const ART_SCALE := 1.0 / 3.0
const INK := Color("#2B2016")
const INK_SOFT := Color("#5C4933")
const PAPER := Color("#EAD9B5")
const GOLD := Color("#D9B76D")
const GOLD_BRIGHT := Color("#F0D69A")
const CINNABAR := Color("#9D3D2F")
const JADE := Color("#48735F")
## 楷体在小字号下的字面高度偏低，正文行距比字号多 2px，
## 避免 640×480 下多行说明与记事挤成一片。
const BODY_LINE_GAP := 2

const FONT_PATH := "res://art/font/NotoSansSC-Regular.otf"
const UI_FONT := preload(FONT_PATH)
const KAI_FONT := preload("res://art/font/LXGWWenKai-Regular.ttf")
const HEADING_FONT := preload("res://art/font/MaShanZheng-Regular.ttf")
const SERIF_NUMBER_FONT := preload("res://art/font/NotoSerif-Variable.ttf")

var _fonts: Dictionary = {}
var _bold_fonts: Dictionary = {}

func texture(asset_name: String) -> Texture2D:
	return TEXTURES.get(asset_name) as Texture2D

func font(role: String = "body") -> Font:
	if not _fonts.has(role):
		if role == "number":
			# 数字用思源/Noto Serif；中文标签（如“生 55”）回退到楷体，
			# 不依赖目标设备是否预装宋体。
			var number_font := FontVariation.new()
			number_font.base_font = SERIF_NUMBER_FONT
			number_font.fallbacks = [KAI_FONT, UI_FONT]
			_fonts[role] = number_font
		elif role == "heading":
			var heading_font := FontVariation.new()
			heading_font.base_font = HEADING_FONT
			heading_font.fallbacks = [KAI_FONT, UI_FONT]
			_fonts[role] = heading_font
		else:
			var kai_font := FontVariation.new()
			kai_font.base_font = KAI_FONT
			kai_font.fallbacks = [UI_FONT]
			_fonts[role] = kai_font
	return _fonts[role]

func bold_font(role: String = "body") -> Font:
	if not _bold_fonts.has(role):
		var bold_font := FontVariation.new()
		bold_font.base_font = font(role)
		bold_font.variation_embolden = 0.35
		_bold_fonts[role] = bold_font
	return _bold_fonts[role]

func draw_asset(canvas: CanvasItem, asset_name: String, rect: Rect2,
		modulate: Color = Color.WHITE) -> void:
	var image := texture(asset_name)
	if image == null:
		return
	canvas.draw_texture_rect(image, rect, false, modulate)

func draw_center(canvas: CanvasItem, asset_name: String, center: Vector2,
		scale: float = ART_SCALE, modulate: Color = Color.WHITE) -> void:
	var image := texture(asset_name)
	if image == null:
		return
	var size := Vector2(image.get_size()) * scale
	draw_asset(canvas, asset_name, Rect2(center - size * 0.5, size), modulate)

func draw_nine_patch(canvas: CanvasItem, asset_name: String, rect: Rect2,
		margin_source: int = 42) -> void:
	var image := texture(asset_name)
	if image == null:
		return
	var style := StyleBoxTexture.new()
	style.texture = image
	var margin := float(margin_source)
	style.texture_margin_left = margin
	style.texture_margin_top = margin
	style.texture_margin_right = margin
	style.texture_margin_bottom = margin
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ART_SCALE)
	canvas.draw_style_box(style, Rect2(rect.position / ART_SCALE, rect.size / ART_SCALE))
	canvas.draw_set_transform(Vector2.ZERO)

func draw_text(canvas: CanvasItem, text_value: String, position: Vector2,
		size: int, color: Color = INK, role: String = "body",
		shadow: bool = false, bold: bool = false) -> void:
	var active_font := bold_font(role) if bold else font(role)
	if active_font == null:
		return
	if shadow:
		canvas.draw_string(active_font, position + Vector2(1, 1), text_value,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.08, 0.05, 0.03, 0.72))
	canvas.draw_string(active_font, position, text_value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func draw_centered_text(canvas: CanvasItem, text_value: String, center: Vector2,
		size: int, color: Color = INK, role: String = "body") -> void:
	var active_font := font(role)
	if active_font == null:
		return
	var width := active_font.get_string_size(text_value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_text(canvas, text_value, Vector2(center.x - width * 0.5,
		center.y + size * 0.35), size, color, role)

func draw_wrapped(canvas: CanvasItem, text_value: String, position: Vector2,
		max_width: float, size: int, color: Color = INK_SOFT,
		role: String = "body", max_lines: int = 8,
		loose: float = 0.0) -> void:
	var active_font := font(role)
	if active_font == null:
		return
	var lines := wrapped_lines(text_value, max_width, size, loose)
	var visible_lines := mini(max_lines, lines.size())
	for index in visible_lines:
		draw_text(canvas, lines[index],
			position + Vector2(0, line_height(size) * index),
			size, color, role)

## 行首禁则字符：句读、右引号、右括号不能出现在行首（「，铸造者不明」这种断行很难看）。
const NO_LINE_START := "，。、；：？！）』」】》〉…·%,.;:?!)]}"

## 可以在其后断行的分隔符：数字串要整段挪行时，退到这些字符后面再断。
const LINE_SEPARATORS := "，、；：。！？,;:"

## 原版说明文字是固定宽度折好的：一行约 24 字，句读经常被折到下一行开头
## （如「，乃三阴奇毒之一。」「』，而被命名为…」）。这是排版机折行的残留，
## 不是作者写的分段。在自己的宽度里重排时把它接回上一段，避免行首标点。
##
## 另外六无玄冥石(549)的属性段被折成「…命中＋20」+「　　　闪避＋20、…」：
## 缩进的那行是同一段属性列表的续行，原版换行时省掉了「、」。
func _reflow_paragraphs(text_value: String) -> Array[String]:
	var paragraphs: Array[String] = []
	for paragraph in text_value.split("\n"):
		var text_line := paragraph
		var indented := false
		if not text_line.is_empty() and (text_line.substr(0, 1) == "　"
				or text_line.substr(0, 1) == " "):
			indented = true
			text_line = text_line.lstrip("　 ")
		if text_line.is_empty():
			continue
		if not paragraphs.is_empty():
			var previous := paragraphs[paragraphs.size() - 1]
			if indented:
				var joiner := "、" if _ends_with_digit(previous) else ""
				paragraphs[paragraphs.size() - 1] = previous + joiner + text_line
				continue
			if NO_LINE_START.contains(text_line.substr(0, 1)):
				paragraphs[paragraphs.size() - 1] = previous + text_line
				continue
			# 半角数字/字母起头的行也是折行残留（青囊书「…各增加」+「5点。」），接回去。
			if _starts_with_halfwidth(text_line):
				paragraphs[paragraphs.size() - 1] = previous + text_line
				continue
		paragraphs.append(text_line)
	return paragraphs

func _ends_with_digit(value: String) -> bool:
	if value.is_empty():
		return false
	var code := value.unicode_at(value.length() - 1)
	return code >= 0x30 and code <= 0x39

func _starts_with_halfwidth(value: String) -> bool:
	if value.is_empty():
		return false
	var code := value.unicode_at(0)
	return code >= 0x21 and code <= 0x7E

func _is_word_char(code: int) -> bool:
	return (code >= 0x30 and code <= 0x39) or (code >= 0x41 and code <= 0x5A) \
		or (code >= 0x61 and code <= 0x7A)

## 全角加号、斜杠、百分号这类连接符，要和后面的数字粘在一起走。
func _is_number_joiner(code: int) -> bool:
	return code == 0xFF0B or code == 0x002D or code == 0x005F or code == 0x002F \
		or code == 0x002E or code == 0x0025

## 断行时要整体挪到下一行的尾巴：数字串连着前面的「＋」（「防御＋20」不能
## 拆成「防御＋2」/「0、命中＋20」）。没有数字串就只带走最后一个字。
func _carry_tail(line_text: String) -> String:
	var index := line_text.length()
	var tail := ""
	while index > 0 and _is_word_char(line_text.unicode_at(index - 1)):
		index -= 1
		tail = line_text.substr(index, 1) + tail
	if not tail.is_empty() and index > 0 \
			and _is_number_joiner(line_text.unicode_at(index - 1)):
		index -= 1
		tail = line_text.substr(index, 1) + tail
	if tail.is_empty() and index > 0:
		tail = line_text.substr(index - 1, 1)
	return tail

## loose：允许超出 max_width 的像素数（排版时给「差 1px 就换行」留余量）。
func wrapped_lines(text_value: String, max_width: float,
		size: int, loose: float = 0.0) -> Array[String]:
	var active_font := font("body")
	if active_font == null:
		return []
	var lines: Array[String] = []
	for paragraph in _reflow_paragraphs(text_value):
		var line := ""
		var count := paragraph.length()
		for index in count:
			var character := paragraph.substr(index, 1)
			var candidate := line + character
			var width := active_font.get_string_size(candidate,
				HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if width > max_width + loose and not line.is_empty():
				# 行首禁则：标点不能起头，把上一行末字连同它后面已经排着的
				# 行末标点一起带到下一行（「…命薄』，」这类连续标点要整串带走）。
				# 数字/加号同样不能起头（「防御＋20」不能拆成「防御＋2」/「0、」）。
				var next := paragraph.substr(index + 1, 1) if index + 1 < count else ""
				var bad_start := NO_LINE_START.contains(character) \
					or _is_word_char(character.unicode_at(0)) \
					or _is_number_joiner(character.unicode_at(0))
				# 「闪避＋20」里的「避」被折走会让词断成两截：后面紧跟＋数字时
				# 退到最近的分隔符后面冲断，整条「闪避＋20、」一起走。
				if not bad_start and not next.is_empty() \
						and _is_number_joiner(next.unicode_at(0)):
					var cut := _last_separator(line)
					if cut >= 0 and cut + 1 < line.length():
						lines.append(line.substr(0, cut + 1))
						line = line.substr(cut + 1) + character
						continue
				if bad_start and line.length() > 1:
					var carried := character
					while line.length() > 1 and NO_LINE_START.contains(
							line.substr(line.length() - 1, 1)):
						carried = line.substr(line.length() - 1, 1) + carried
						line = line.substr(0, line.length() - 1)
					var tail := _number_tail(line) if _is_number_joiner(
						character.unicode_at(0)) or _is_word_char(
						character.unicode_at(0)) else _break_tail(line)
					carried = tail + carried
					line = line.substr(0, line.length() - tail.length())
					if not line.is_empty():
						lines.append(line)
					line = carried
				else:
					lines.append(line)
					line = character
			else:
				line = candidate
		lines.append(line)
	return lines

## 行内最后一个分隔符的位置（用于「退到标点后面断行」），没有就返回 -1。
func _last_separator(line_text: String) -> int:
	for index in range(line_text.length() - 1, -1, -1):
		if LINE_SEPARATORS.contains(line_text.substr(index, 1)):
			return index
	return -1

## 数字/加号落到行首时整段归位的尾巴：退到最近的分隔符后面，让
## 「防御＋20、」这种属性项整体挪到下一行，而不是从中间拆开。
func _number_tail(line_text: String) -> String:
	var cut := _last_separator(line_text)
	if cut >= 0 and cut + 1 < line_text.length():
		return line_text.substr(cut + 1)
	return _carry_tail(line_text)

## 断行时整段挪到下一行的尾巴。数字串（含前面的「＋」）连成一个单位，
## 挪动时退到最近的分隔符后面，让「防御＋20」整段一起走。
func _break_tail(line_text: String) -> String:
	var tail := _carry_tail(line_text)
	if not _ends_with_digit(tail) and not (not tail.is_empty()
			and _is_number_joiner(tail.unicode_at(0))):
		return tail
	var cut := -1
	for index in line_text.length():
		if LINE_SEPARATORS.contains(line_text.substr(index, 1)):
			cut = index
	if cut >= 0 and cut + 1 < line_text.length():
		return line_text.substr(cut + 1)
	return tail

func draw_wrapped_window(canvas: CanvasItem, text_value: String,
		position: Vector2, max_width: float, size: int, color: Color,
		first_line: int, visible_lines: int) -> int:
	var lines := wrapped_lines(text_value, max_width, size)
	var start := clampi(first_line, 0, maxi(0, lines.size() - 1))
	var end := mini(lines.size(), start + visible_lines)
	for index in range(start, end):
		draw_text(canvas, lines[index],
			position + Vector2(0, line_height(size) * (index - start)),
			size, color, "body")
	return lines.size()

func line_height(size: int) -> int:
	return size + BODY_LINE_GAP

func draw_divider(canvas: CanvasItem, center: Vector2, width: float,
		alpha: float = 0.82) -> void:
	var image := texture("brush_divider")
	if image == null:
		return
	var height := width * float(image.get_height()) / float(image.get_width())
	draw_asset(canvas, "brush_divider",
		Rect2(center - Vector2(width, height) * 0.5, Vector2(width, height)),
		Color(1, 1, 1, alpha))

func draw_arrow(canvas: CanvasItem, center: Vector2, direction: int,
		enabled: bool = true) -> void:
	var color := CINNABAR if enabled else Color("#B8A98A")
	var points := PackedVector2Array()
	if direction < 0:
		points = PackedVector2Array([
			center + Vector2(5, -7),
			center + Vector2(-5, 0),
			center + Vector2(5, 7),
		])
	else:
		points = PackedVector2Array([
			center + Vector2(-5, -7),
			center + Vector2(5, 0),
			center + Vector2(-5, 7),
		])
	canvas.draw_colored_polygon(points, color)

func draw_meter(canvas: CanvasItem, rect: Rect2, ratio: float,
		fill: Color = JADE) -> void:
	var amount := clampf(ratio, 0.0, 1.0)
	canvas.draw_rect(rect, Color("#D8C6A2"))
	if amount > 0.0:
		var inner := Rect2(rect.position + Vector2(1, 1),
			Vector2((rect.size.x - 2) * amount, rect.size.y - 2))
		canvas.draw_rect(inner, fill)
	canvas.draw_rect(rect, Color("#5C4933"), false, 1.0)
