class_name EntityAnimator
extends Node
## 地图实体的帧动画组件：把「原版帧号语义」翻译成 AnimatedSprite2D 的播放指令。
##
## 设计依据（实测，见 docs/ARCH_REVIEW.md §2）：
##   JVG 解包后每帧就是普通 PNG（`assets/jvg/Cha/b147/f0000.png` 为 41×110 RGBA），
##   AnimatedSprite2D **不要求帧尺寸一致**；原版每帧的 x_off/y_off 就在 manifest 里，
##   接 frame_changed 逐帧设 offset 即 0px 还原。
##   因此不再需要「每题换 texture + 改 position」的手写循环。
##
## 本组件只负责三件事：
##   1. 把 d51/d53/d14 换算成「哪条序列、组内第几帧」（Cha 造型）；
##   2. 维护 Ani 推进语义（原版 sub_408704 的循环/停帧/随机停顿）；
##   3. 用单一逻辑时钟 + AnimatedSprite2D.frame 表达 SetAni 的区间播放。

const TICK_SECONDS := 0.06
## 原版 d2 bit16：Ani 循环位。
const FLAG_ANI_LOOP := 0x10000

var animated: AnimatedSprite2D
var record: EntityRecord
var sequence: FrameSequence

var _anim_name := "walk1"
## { anim_name: Array[Vector2] }，frame_changed 时按当前 animation 取。
var _offsets: Dictionary = {}
var _ani_start := 0
var _ani_end := 0
var _per_direction := 1
var _loop := true
var _hold_last := false
var _cycle_wait := 0
var _paused := false
var _rng := RandomNumberGenerator.new()
var _elapsed := 0.0

func setup(node: AnimatedSprite2D, seq: FrameSequence, rec: EntityRecord) -> void:
	animated = node
	sequence = seq
	record = rec
	_rng.randomize()
	if animated == null:
		return
	# 原版 x_off/y_off 是「帧左上角相对脚底原点」，centered 必须关掉。
	animated.centered = false
	if not animated.frame_changed.is_connected(_on_frame_changed):
		animated.frame_changed.connect(_on_frame_changed)

## Cha 造型：建 8/4/1 条方向序列，停在 d14 对应的姿态。
func configure_character() -> bool:
	if animated == null or record == null or sequence == null:
		return false
	if record.uses_ani():
		return configure_ani()
	var built: Dictionary = sequence.build_all_directions("Cha", record.cha_block, record.dir_mode, "walk", true)
	if built.is_empty() or (built["names"] as Array).is_empty():
		return false
	animated.sprite_frames = built["sprite_frames"]
	_offsets = built["offsets"]
	_per_direction = maxi(1, int(built["per_direction"]))
	_reset_clock()
	_anim_name = _direction_name(record.direction, record.dir_mode)
	_play(_anim_name)
	# d14 是 Cha.JVG 全局帧号：减块基址得块内下标，再减去本方向组起点。
	var local: int = sequence.local_frame("Cha", record.cha_block, record.frame_global)
	var per_dir: int = int(built["per_direction"])
	var group := _group_index(record.direction, record.dir_mode)
	var in_group := clampi(local - group * per_dir, 0, maxi(0, per_dir - 1))
	if animated.sprite_frames.get_frame_count(_anim_name) > in_group:
		animated.pause()
		animated.frame = in_group
	_sync_cha_frame_global()
	return true

## Ani 造型（type 20 / d70==1）：整块一条序列，区间取 d67..d68。
func configure_ani() -> bool:
	if animated == null or record == null or sequence == null:
		return false
	var built: Dictionary = sequence.build("Ani", record.ani_block, "ani", 0, -1, true)
	if built.is_empty():
		return false
	animated.sprite_frames = built["sprite_frames"]
	_offsets = {"ani": built["offsets"]}
	var total: int = animated.sprite_frames.get_frame_count("ani")
	_ani_start = clampi(record.ani_start, 0, maxi(0, total - 1))
	_ani_end = clampi(record.ani_end, _ani_start, maxi(0, total - 1))
	_loop = (record.flags & FLAG_ANI_LOOP) != 0
	_hold_last = record.hold_last
	_cycle_wait = record.cycle_wait
	_anim_name = "ani"
	_play("ani")
	animated.frame = clampi(record.ani_current, 0, maxi(0, total - 1))
	_sync_ani_frame()
	_reset_clock()
	return true

## 原版40C1A4：第六参数写d69「停末帧」，速度由SetTick/d4控制。
func set_ani(block: int, start: int, end: int, current: int,
		hold_last_value: int = -1, loop: int = -1) -> void:
	if animated == null or sequence == null or record == null:
		return
	var changed := block > 0 and block != record.ani_block
	if changed:
		record.ani_block = block
	if changed or not _is_ani_mode():
		var rebuilt := sequence.build("Ani", record.ani_block, "ani", 0, -1, true)
		if rebuilt.is_empty():
			return
		animated.sprite_frames = rebuilt["sprite_frames"]
		_offsets = {"ani": rebuilt["offsets"]}
		_anim_name = "ani"
		if changed:
			record.ani_start = 0
			record.ani_end = animated.sprite_frames.get_frame_count("ani") - 1
			record.ani_current = 0
			if record.raw.size() > 64:
				record.raw[64] = record.ani_block
	var total := animated.sprite_frames.get_frame_count("ani")
	if total <= 0:
		return
	if start >= 0:
		record.ani_start = clampi(start, 0, total - 1)
	if end >= 0:
		record.ani_end = clampi(end, record.ani_start, total - 1)
	if current >= 0:
		record.ani_current = clampi(current, 0, total - 1)
	if hold_last_value >= 0:
		record.hold_last = hold_last_value != 0
	if loop >= 0:
		record.flags = (record.flags | FLAG_ANI_LOOP) if loop != 0 else (record.flags & ~FLAG_ANI_LOOP)
	if record.raw.size() > 9:
		record.raw[9] = 4
	if record.raw.size() > 70:
		record.raw[2] = record.flags
		record.raw[17] = record.ani_current
		record.raw[67] = record.ani_start
		record.raw[68] = record.ani_end
		record.raw[69] = 1 if record.hold_last else 0
	_ani_start = record.ani_start
	_ani_end = record.ani_end
	_loop = (record.flags & FLAG_ANI_LOOP) != 0
	_hold_last = record.hold_last
	_cycle_wait = record.cycle_wait
	_play("ani")
	animated.frame = record.ani_current
	_sync_ani_frame()

## 4077E4：转向只重算方向组，保留d17行走相位。
func face(direction: int) -> void:
	if animated == null or record == null or sequence == null or record.uses_ani():
		return
	var phase := record.ani_current
	record.direction = direction
	if record.raw.size() > 13:
		record.raw[13] = direction
	var name := _direction_name(direction, record.dir_mode)
	if name != _anim_name:
		_anim_name = name
		_play(name)
	animated.frame = clampi(phase, 0,
		maxi(0, animated.sprite_frames.get_frame_count(_anim_name) - 1))
	_sync_cha_frame_global()

## 行走：按方向切序列并推进 ticks 拍（原版一拍一帧）。
func advance_walk(direction: int, ticks: int = 1) -> void:
	if animated == null or record == null or sequence == null or record.uses_ani() or _paused:
		return
	face(direction)
	var total: int = maxi(1, animated.sprite_frames.get_frame_count(_anim_name))
	var advance := maxi(0, ticks)
	# 407AA8：d17到d16时回1；0仅用于4078FC停止/转向。
	# 不能每圈插入一帧站立，否则连续行走会周期性顿脚。
	if advance > 0 and total > 1:
		animated.frame = 1 + posmod(animated.frame + advance - 1, total - 1)
	_sync_cha_frame_global()

## 静止：停在当前方向组首帧。
func rest(direction: int) -> void:
	if animated == null or record == null or sequence == null or record.uses_ani():
		return
	face(direction)
	animated.pause()
	animated.frame = 0
	_sync_cha_frame_global()

## 无地图宿主的工具入口；正式地图由409618/40944C统一消费实体计数。
func tick_ani(delta: float) -> void:
	if animated == null or not _is_ani_mode() or _paused:
		return
	_elapsed += delta
	while _elapsed + 0.0000001 >= TICK_SECONDS:
		_elapsed = maxf(0.0, _elapsed - TICK_SECONDS)
		if record.enabled and record.advance_tick():
			advance_ani_tick()

## wait/tick已经由地图门控消费，本方法只执行408704的帧/循环停顿。
func advance_ani_tick() -> void:
	if animated == null or not _is_ani_mode() or _paused:
		return
	_fire_frame_sounds(animated.frame)
	_advance_ani_frame()

func _advance_ani_frame() -> void:
	var next := animated.frame + 1
	if next > _ani_end:
		if _loop or _cycle_wait < 0:
			next = _ani_end if not _loop and _hold_last else _ani_start
			record.script_wait_ticks = _cycle_wait if _cycle_wait <= 0 \
				else _rng.randi_range(0, _cycle_wait - 1)
		else:
			next = _ani_end
	animated.frame = next
	_sync_ani_frame()

## 原版 sub_408704 在推进帧之前检查当前帧音效槽。
func _fire_frame_sounds(frame: int) -> void:
	if record == null:
		return
	for event: Dictionary in record.animation_sound_events():
		if int(event.get("frame", -1)) == frame:
			Audio.play_story_sfx(int(event.get("sound", -1)))

func set_paused(on: bool) -> void:
	_paused = on
	if animated != null:
		animated.pause()

func _reset_clock() -> void:
	_elapsed = 0.0

func current_offsets() -> Array:
	return _offsets.get(_anim_name, [])

# ── 内部 ──────────────────────────────────────────────────────

func _is_ani_mode() -> bool:
	return _anim_name == "ani"

func _play(anim_name: String) -> void:
	if animated == null or not animated.sprite_frames.has_animation(anim_name):
		return
	# 原版逻辑时钟独占推进；AnimatedSprite2D负责帧资源和offset信号。
	animated.play(anim_name)
	animated.pause()
	_on_frame_changed()

func _direction_name(direction: int, dir_mode: int) -> String:
	var groups := 1
	if dir_mode == 8:
		groups = 8
	elif dir_mode == 4:
		groups = 4
	if groups <= 1:
		return "walk1"
	return "walk%d" % (_group_index(direction, dir_mode) + 1)

func _group_index(direction: int, dir_mode: int) -> int:
	if dir_mode == 8:
		return clampi(direction - 1, 0, 7)
	if dir_mode == 4:
		return clampi((direction - 1) >> 1, 0, 3)
	return 0

func _on_frame_changed() -> void:
	if animated == null:
		return
	var list: Array = _offsets.get(animated.animation, [])
	if list.is_empty():
		return
	animated.offset = list[clampi(animated.frame, 0, list.size() - 1)]

func _sync_cha_frame_global() -> void:
	if animated == null or record == null or record.uses_ani() or record.raw.size() <= 14:
		return
	var group := _group_index(record.direction, record.dir_mode)
	var base := GameData.cha_block_base(record.cha_block)
	record.frame_global = base + group * _per_direction + animated.frame
	record.ani_current = animated.frame
	record.raw[14] = record.frame_global
	record.raw[16] = _per_direction
	record.raw[17] = animated.frame
	record.raw[52] = base

func _sync_ani_frame() -> void:
	var base := sequence.block_base("Ani", record.ani_block)
	record.ani_current = animated.frame
	record.frame_global = base + animated.frame
	if record.raw.size() > 17:
		record.raw[14] = record.frame_global
		record.raw[17] = record.ani_current
	if record.raw.size() > 65:
		record.raw[65] = base
