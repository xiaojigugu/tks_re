class_name BattleDamageText
extends Node2D
## 战斗伤害数字 / MISS 的原版飘字层。
##
## 完整复刻 `sub_433F04`（入队）+ `sub_433D44`（逐帧绘制）两条函数：
##
## ── 入队 `sub_433F04`（0x433F04，4 个 short 参数）────────────────────
##   记录 128 条上限（`CMP word[0x9E028A],0x80`），每条 12 字节：
##     [+0] 战场对象号 / [+2] 竖直基线（由 433D44 写 帧高+0x1E）
##     [+4] 单位号（433D44 把它改成 −1…−18 的帧计数）/ [+6] 伤害值
##     [+8] 调色板索引 / [+10] X 抖动(byte) / [+11] Y 抖动(byte)
##   抖动：`PUSH 0x21` → `rand()%33`，再 `ADD AL,0xF0`(−16) → ×
##         `PUSH 0x19` → `rand()%25`，再 `ADD AL,0xF4`(−12) → y
##   远离中心：`CMP 伤害,0x64` / `CMP 伤害,0x3E8` 命中（含负向 −100/−1000）
##         各 `ADD byte[+10],0xEC`(−20)，即 |伤害|≥100 与 ≥1000 各再左移 20。
##   合并：同 [+0]（对象）+ 同 [+4]（单位）+ 同 [+8]（颜色）且两值都 ≥0
##         → 伤害累加进已有记录，不新增；两条都是 −1（MISS）→ 不新增（去重）。
##
## ── 绘制 `sub_433D44`（0x433D44）───────────────────────────────────
##   帧计数 [+4] 为 −1、−2 … −18 时绘制，−19 归零回收 → **18 帧**
##   （战斗节拍 `GetTickCount()-DAT_004E7CD0 < 0x3C` = 60ms/帧）。
##   Y 曲线 = `.data` 静态字节表 `0x4EB72F`，用 `MOVSX EAX,[ECX+0x4EB72F]`
##   取 `−(帧计数)` = 1..18 项（第 0 项 −50 永远取不到）。
##   X = 对象X − 相机X + X抖动 + **队列序号** + (−12)
##   Y = 对象Y − 相机Y − `[+2]`（= 帧高 + 0x1E(30)）+ 曲线 + Y抖动
##   `[+2]` 由 `sub_454418` 返回值 + 0x1E 得出，而 `sub_454418` 返回
##   `帧高 + |帧头 y 偏移|` = 精灵顶点到脚底锚点的距离 +1，所以数字起始
##   位置在**精灵顶点上方 30px**，随后按曲线上浮最多 55px。
##   绘制：`sub_44AF7C(ctx,4,0x18,1,half,half,1)` → FONT9696 第 4 区段、
##   24px；伤害 half=0（ASCII 全宽，步进 24），MISS half=1（步进 12）；
##   颜色 `sub_44B028(ctx, 记录[+8])`，MISS 硬编码 0x1F；最后
##   `sub_44E8A8(ctx,x,y,"%d"/"miss",值)`。投影由 `sub_44CDB0` 画在
##   (x−1,y−1)，色 = ctx+0xC = 调色板 0 黑。
##
## 与原版的已知差异（都有具体原因，不是近似实现）：
##   1. 原版每帧重读对象坐标表，且 `sub_4400DC` 开头把队列计数清零会**打断**
##      正在飘的数字；重制版按记录独立存活到 18 帧结束，更接近玩家观感。
##      ——这条已按原版补上：BattleScene 在每个动作开始时调 `clear()`，
##      见下方 `clear_all()` 的录像样本说明。
##   2. 原版 X/Y 减去 `0x8242A8/0x8242AC` 相机滚动；重制版战斗固定 640×480
##      不滚动，等价于滚动量恒为 0。
##   3. 原版把一次技能的多段伤害在**同一次结算**里连续入队（0x441CBE~0x441D48
##      的循环），并按颜色合并成「27 红 + 13 品红」两个数；重制版改为**每段各显
##      一条数字**（`push(..., merge_damage=false)`），并把同单位的数字横向排开
##      避免叠字——这是按玩家可见性要求对原版合并语义的刻意偏离。合并规则本身
##      仍保留在 `push` 里供探针与原版对照使用。

## 0x433E2B/0x433E89 `PUSH 0x18`：FSIZE = 24。
const GLYPH_SIZE := 24
## 0x433ECF `DEC word ptr [EAX+0x4]`，从 −1 递减；0x433ED6 `CMP …,−0x13` 归零。
const FRAME_COUNT := 18
## 战斗逐帧节拍 0x3C ms（`GetTickCount() - DAT_004E7CD0 < 0x3c`，如 0x433A38）。
const FRAME_MS := 60.0
## .data 静态表 0x4EB72F[1..18]（含符号字节），0x433DFF 处 `MOVSX EAX,[ECX+0x4EB72F]`。
const Y_CURVE: Array[int] = [-10, -30, -55, -35, -20, 0, -13, -22, -30, -25, -15, 0,
	-8, 0, -4, 0, -2, 0]
## 0x433DD4 `ADD AX,-0xc`：单字符居中偏移。
const CENTER_X := 12
## 0x433D9D `ADD AX,0x1e`：精灵顶点之上 30px。
const BASE_Y := 30
## 0x433FFB `PUSH 0x21` + 0x43400A `ADD AL,0xf0`；0x434058/0x434067 同理 0x19/−0xC。
const X_JITTER := 33
const X_JITTER_BIAS := -16
const Y_JITTER := 25
const Y_JITTER_BIAS := -12
## 0x43402E/0x434050 `ADD byte ptr […+0x9dfc94],0xec`（−20）。
const WIDE_SHIFT := -20

## 调色板索引（`dword_A2C528[n]`，见 0x451FA0 静态初始化）：
##   18 = (255,0,0) 红 / 23 = (255,0,255) 品红 / 31 = (255,255,255) 白。
## 0x441CF1 `TEST byte[EBP-0x8],1`：分段序号偶数取 0x12(18)、奇数取 0x17(23)。
const PALETTE_DAMAGE_EVEN := 18
const PALETTE_DAMAGE_ODD := 23
## 0x433E99 `PUSH 0x1f`：MISS 固定调色板 31。
const PALETTE_MISS := 31

const ATLAS_BASE := "res://art/font/battle_num24"
static var _damage_text_scene: PackedScene

## 用 Node2D 而不是自身类名做静态类型：本脚本可能还没被 .godot 全局类缓存收录，
## 自引用 BattleDamageText 会解析失败（见 tests/battle_damage_text_probe.gd 的 preload 用法）。
static var _layer: Node2D = null

var _records: Array = []
## 队列序号：原版 `ADD AX,[EBP-0x4]`（记录在队列里的下标）参与 X 偏移，
## `sub_4400DC` 每次结算前把计数清零，故一串伤害的序号从 0 重新开始。
var _burst_index := 0
var _atlas: Texture2D = null
var _glyphs: Dictionary = {}
var _shadows: Dictionary = {}
var _rng := RandomNumberGenerator.new()

static var _metrics_cache: Dictionary = {}


## 取得（必要时创建）挂在战斗 HUD 层下的飘字层。
static func ensure(hud: CanvasItem) -> Node2D:
	if is_instance_valid(_layer) and _layer.get_parent() == hud:
		return _layer
	# 用场景实例化而不是 `Script.new()`：架构守卫禁止在 app|core|features 里
	# 运行期 new 出 Node（tests/scene_architecture_check.gd）。本场景只含一个
	# 挂着本脚本的 Node2D，等价于原来的 new()。
	if _damage_text_scene == null:
		_damage_text_scene = load("res://features/battle/BattleDamageText.tscn") as PackedScene
	_layer = _damage_text_scene.instantiate()
	_layer.name = "BattleDamageText"
	_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# hud_root 是 z_index 900 的全屏 Control，单位精灵在更低层。
	_layer.z_index = 0
	hud.add_child(_layer)
	return _layer


## 入队一条飘字（`sub_433F04`）。
## damage ≥ 0 走 `"%d"` 伤害路径；damage < 0 走 "miss" 路径（原版任何负值都显示 miss）。
## color_index 为原版调色板索引；< 0 时按分段序号奇偶取 18/23（0x441CF1）。
static func popup(hud: CanvasItem, unit_node: Node2D, sprite: Sprite2D, damage: int,
		color_index: int = -1) -> int:
	if hud == null or unit_node == null:
		return -1
	return ensure(hud).push(unit_node, sprite, damage, color_index, false)


## 丢弃所有还没飘完的数字（`sub_4400DC` 0x4400F6 `MOV word[0x009E028A],0`）。
## 原版 4400DC 由 4434BC 在**每个新动作开始时**调用一次，所以伤害数字的实际可见
## 寿命是「min(18 帧, 到下一个动作开始)」，不是固定 18 帧。录像三例：
##   狮子吼 533.28~533.83 只看到 6 帧（第 7 帧整屏变化＝下一动作开始）；
##   快速射击 482.18~483.13 看到 13 帧；
##   火 箭 395.4~396.27 走满 18 帧（Y 与曲线第 5~18 项逐项吻合）。
static func clear(hud: CanvasItem) -> void:
	if is_instance_valid(_layer) and _layer.get_parent() == hud:
		_layer.clear_all()


func clear_all() -> void:
	_records.clear()
	_burst_index = 0
	set_process(false)
	queue_redraw()


func push(unit_node: Node2D, sprite: Sprite2D, damage: int, color_index: int,
		merge_damage: bool = true) -> int:
	var is_miss := damage < 0
	if is_miss:
		color_index = PALETTE_MISS
	elif color_index < 0:
		color_index = PALETTE_DAMAGE_EVEN if _burst_index % 2 == 0 else PALETTE_DAMAGE_ODD
	# 0x433F18..0x433F6B 的合并/去重：同对象 + 同 [+4] + 同 [+8]（颜色）时
	#   两条都是 −1（MISS）→ 不再新增（去重，多段 MISS 只显示一次）；
	#   两条都 ≥0 → 伤害累加进已有记录（不新增），原版每帧重新 sprintf "%d"，
	#   所以累加后显示的位数会实时变化。
	for record in _records:
		if record["node"] != unit_node or int(record["color_index"]) != color_index:
			continue
		var existing := int(record["damage"])
		if existing == -1 and damage == -1:
			return int(record["index"])
		if merge_damage and existing >= 0 and damage >= 0:
			record["damage"] = existing + damage
			record["text"] = str(existing + damage)
			record["wide"] = _wide_shift(existing + damage)
			queue_redraw()
			return int(record["index"])
	var x_offset := _rng.randi_range(0, X_JITTER - 1) + X_JITTER_BIAS
	for record in _records:
		if record["node"] != unit_node:
			continue
		var glyph_width := GLYPH_SIZE / 2 if bool(record["miss"]) else GLYPH_SIZE
		var right := int(record["x_off"]) + int(record["index"]) + int(record["wide"]) \
			+ String(record["text"]).length() * glyph_width
		x_offset = maxi(x_offset, right + 8 - _burst_index - _wide_shift(damage))
	_records.append({
		"node": unit_node,
		"anchor": unit_node.global_position,
		"top": _top_distance(unit_node, sprite),
		"damage": damage,
		"text": "miss" if is_miss else str(damage),
		"miss": is_miss,
		"color_index": color_index,
		"color": _palette_color(color_index),
		# rand()%33 − 16 / rand()%25 − 12（sub_433F04 的 PUSH 0x21 / PUSH 0x19）
		"x_off": x_offset,
		"y_off": _rng.randi_range(0, Y_JITTER - 1) + Y_JITTER_BIAS,
		"index": _burst_index,
		"wide": _wide_shift(damage),
		"frame": 1,
		"elapsed": 0.0,
	})
	_burst_index += 1
	set_process(true)
	queue_redraw()
	return _burst_index - 1


## 0x434016/0x434036：|伤害| ≥ 100 各加 −20，≥ 1000 再加 −20（把长数字左移居中）。
static func _wide_shift(damage: int) -> int:
	var magnitude := absi(damage)
	var shift := 0
	if magnitude >= 100:
		shift += WIDE_SHIFT
	if magnitude >= 1000:
		shift += WIDE_SHIFT
	return shift


## 精灵顶点到脚底锚点的距离（`sub_454418` 的返回值 +1 语义）。
## 原版取 JVG 帧头的 高 + |y 偏移|；重制版直接量精灵实际顶点，
## 动画换帧时同样会变（这里在入队瞬间取一次，与原版写入 [+2] 的时机一致）。
func _top_distance(unit_node: Node2D, sprite: Sprite2D) -> float:
	if sprite == null or not is_instance_valid(sprite):
		return 0.0
	var anchor: Vector2 = unit_node.global_position
	# BattleUnit.tscn 的 Sprite 是 centered=false（position 即顶点）；若将来改成居中
	# 画法，这里要补半个高度，否则数字会整体下移半个精灵。
	var top: float = sprite.global_position.y
	if sprite.centered and sprite.texture != null:
		top -= sprite.texture.get_height() * 0.5
	return anchor.y - top


func _palette_color(index: int) -> Color:
	# 原版 `sub_44B028(ctx, index)` 用 0 基调色板；TKT 的 FCOLOR 控制码 1 基，差 1。
	return GameTextParser.fcolor(index + 1)


func _process(delta: float) -> void:
	if _records.is_empty():
		set_process(false)
		return
	var alive: Array = []
	for record in _records:
		var node: Node2D = record["node"]
		if is_instance_valid(node):
			record["anchor"] = node.global_position
		record["elapsed"] = float(record["elapsed"]) + delta * 1000.0
		while float(record["elapsed"]) >= FRAME_MS:
			record["elapsed"] = float(record["elapsed"]) - FRAME_MS
			record["frame"] = int(record["frame"]) + 1
		if int(record["frame"]) <= FRAME_COUNT:
			alive.append(record)
	_records = alive
	if _records.is_empty():
		# 队列清空 → 下次重新从序号 0 开始（等同 sub_4400DC 的清零）。
		_burst_index = 0
		set_process(false)
	queue_redraw()


func active_count() -> int:
	return _records.size()


## 供探针读取记录状态（只读用途）。
func records() -> Array:
	return _records


## 一帧要画的四元组清单。`_draw` 与探针共用，避免探针验证的不是真正绘制路径。
## 每条记录按字符产出「投影 + 字身」两张贴图（原版 `sub_44CDB0` + `sub_44D524`）。
func draw_list() -> Array:
	_load_atlas()
	var out: Array = []
	for record in _records:
		var glyphs: Dictionary = _glyphs
		var anchor: Vector2 = record["anchor"]
		if is_instance_valid(record["node"]):
			anchor = to_local((record["node"] as Node2D).global_position)
		var frame := clampi(int(record["frame"]), 1, FRAME_COUNT)
		var origin := Vector2(
			round(anchor.x - CENTER_X + float(record["x_off"]) + int(record["index"]) + int(record["wide"])),
			round(anchor.y - float(record["top"]) - BASE_Y + float(Y_CURVE[frame - 1]) + float(record["y_off"])))
		var color: Color = record["color"]
		var pen := origin
		for ch in String(record["text"]):
			var entry: Array = glyphs.get(ch, [])
			if entry.is_empty():
				# 缺字：按全宽步进（原版 sub_44E49C 对非法码也是只步进不画）。
				pen.x += GLYPH_SIZE
				continue
			var shadow: Array = _shadows.get(ch, [])
			if not shadow.is_empty():
				out.append({
					"src": Rect2(float(shadow[0]), float(shadow[1]), float(shadow[2]), float(shadow[3])),
					# 投影画在 (x−1, y−1)，投影格内字身在 (1,1)，故左上角再 −1 仍对齐。
					"dst": Rect2(pen + Vector2(-1, -1), Vector2(float(shadow[2]), float(shadow[3]))),
					"color": Color(0, 0, 0, 1),
					"shadow": true,
					"ch": ch,
				})
			out.append({
				"src": Rect2(float(entry[0]), float(entry[1]), float(entry[2]), float(entry[3])),
				"dst": Rect2(pen, Vector2(float(entry[2]), float(entry[3]))),
				"color": color,
				"shadow": false,
				"ch": ch,
			})
			pen.x += int(entry[4])
	return out


func _draw() -> void:
	_load_atlas()
	if _atlas == null:
		return
	for quad in draw_list():
		draw_texture_rect_region(_atlas, quad["dst"], quad["src"], quad["color"])


func _load_atlas() -> void:
	if _atlas != null:
		return
	var metrics := metrics()
	_glyphs = metrics.get("glyphs", {})
	_shadows = metrics.get("shadows", {})
	_atlas = load(ATLAS_BASE + ".png") as Texture2D


static func metrics() -> Dictionary:
	if _metrics_cache.is_empty():
		var file := FileAccess.open(ATLAS_BASE + ".json", FileAccess.READ)
		_metrics_cache = JSON.parse_string(file.get_as_text()) if file != null else {}
	return _metrics_cache
