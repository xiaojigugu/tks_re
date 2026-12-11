class_name BattleScene
extends Control

## 一场战斗的流程编排：持有参战单位与输入状态，调用规则/决策/奖励，驱动子场景。
## BattleScene.tscn 持有固定节点树；复刻的公式、映射与播放顺序保持原样。

signal finished(result: int)
signal turn_started
signal _unit_turn_done

const BATTLE_UNIT_SCENE: PackedScene = preload("res://features/battle/BattleUnit.tscn")
const UNIT_HUD_SCENE: PackedScene = preload("res://features/battle/components/BattleUnitHud.tscn")
const PET_EFFECT_OVERLAY_SCENE: PackedScene = preload("res://features/battle/PetEffectOverlay.tscn")
const FLOAT_TEXT_SCENE: PackedScene = preload("res://features/battle/components/BattleFloatText.tscn")
const BATTLE_FONT: Font = preload("res://features/battle/BattleFont.tres")
## 原版 FONT9696 伤害数字 / MISS 飘字层（433F04 + 433D44）。
## 用 preload 而不是全局类名，避免 .godot 全局类缓存未刷新时引用不到新脚本。
const BATTLE_DAMAGE_TEXT := preload("res://features/battle/BattleDamageText.gd")
## 状态/被动图标飘层：原版 `sub_433690` 与伤害数字共用 18 帧 Y 曲线。
const BATTLE_STATUS_FLOAT := preload("res://features/battle/BattleStatusFloat.gd")

const GOLD := Color(0.95, 0.84, 0.56)
const TEXT_COLOR := Color(0.93, 0.9, 0.83)
const DIM_TEXT := Color(0.72, 0.69, 0.62)
const RED := Color(0.9, 0.45, 0.4)
const GREEN := Color(0.52, 0.85, 0.55)
const BLUE := Color(0.55, 0.72, 0.95)
const SUMMON_BY_SKILL := {
	222: [58],           # 虎威震南天 → 祝融夫人
	251: [96, 98],       # 闪闪生光 → 大鹏金翅鸟 / 五爪金龙
	224: [104], 225: [100], 226: [93], 227: [99],
	228: [102], 229: [101], 230: [98], 231: [96],
}

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const ACTION_TICK_SECONDS := 0.06
const TRAP_TKACT_BASE := 0x227
const CAMERA_SCROLL_STEP := 16.0
const CAMERA_SCROLL_SHIFT_STEP := 24.0
const ACTOR_CAMERA_SAFE_AREA := Rect2(120, 110, 400, 260)
const CAMERA_FOLLOW_SECONDS := 0.26
const RANDOM_BATTLE_EFFECT_DENSITY_MIN_PERCENT := 1
const RANDOM_BATTLE_EFFECT_DENSITY_MAX_PERCENT := 10
const MAX_BATTLEFIELD_TRIGGERS_PER_UNIT := 3
const RANDOM_BATTLE_TREASURE_ITEMS := [101, 102, 103, 107, 108, 109, 110, 115, 116, 117, 118]
const RANDOM_BATTLE_TREASURE_BUFF_BITS := [5, 6, 7, 8, 9, 12]
const RANDOM_BATTLE_TRAP_DAMAGE_KINDS := [1, 2, 3]
const RANDOM_BATTLE_TRAP_STATUS_BITS := [20, 22, 27]
## 原版战场画布就是整屏 640×480：左上信息面板是覆盖在战场之上的 HUD，
## 角色可以走到面板底下（见 refs/screens/bili1.jpg 中敌人被面板遮住上半身）。
const BOARD_AREA := Rect2(0, 0, 640, 480)
## 42F9C8 输出的是地格锚点；wm.JVG 块15 的地格帧 110×56、帧头锚点 (-54,-55)，
## 故菱形中心 = 锚点 +(-54+110/2, -55+56/2) = 锚点 +(1,-27)。
## cell_from_screen 用它当反解原点，cell_to_px 的下顶点往返也不受影响。
const TILE_CENTER_OFFSET := Vector2(1, -27)

static var _manifests: Dictionary = {}

var battle_id := -1
var battle_data: Dictionary = {}
var map_id := -1
var grid: Array = []
var _effect_terrain: Array = []
var map_width := 1280
## 只读诊断：记录 `_gui_input` 最近一次收到的鼠标坐标与反解出的格。
## 用来核对「遥控端传入的坐标」与「战斗真正看到的坐标」是否同一语义，
## 本身不参与任何战斗判定。
var last_mouse_input_position := Vector2(-1, -1)
var last_mouse_input_cell := Vector2i(-1, -1)
## 只读诊断：记录同一次点击下三条坐标链的取值，用于核对语义：
##   - event.position           （Control._gui_input 文档：相对本 Control 原点）
##   - make_canvas_position_local（CanvasItem 官方 local 转换）
##   - stage/cell 反解结果
var last_mouse_canvas_local := Vector2(-1, -1)
var last_mouse_global_canvas := Vector2(-1, -1)
var last_mouse_control_origin := Vector2(-1, -1)
var map_height := 960
var turn_limit := 0
var _encounter_average_level := false
var _random_encounter := false
var _encounter_level_basis := 0
var _encounter_leader_level := 0
var _reinforcement_count := 0
var _initial_battle_slot_count := 0
var _battle_slots: Dictionary = {}

@onready var navigation: BattleNavigation = %Navigation
@onready var stage: Node2D = %Stage
@onready var background: Sprite2D = %Background
@onready var overlay: BattleBoardOverlay = %BoardOverlay
@onready var unit_layer: Node2D = %Units
@onready var hud_root: Control = %Hud
@onready var weather_stage_host: Node2D = %WeatherStageHost
@onready var black_fade: ColorRect = %BlackFade

@onready var battle_hud: BattleHud = %BattleHud
var hint_label: Label:
	get:
		return battle_hud.hint_label
@onready var cmd_root: BattleCommandMenu = %CommandMenu
@onready var popup_panel: BattleChoicePopup = %ChoicePopup
@onready var intro: BattleIntro = %BattleIntro
@onready var result_root: BattleResultPanel = %ResultPanel
var _popup_kind: StringName = &""

var units: Array = []
var allies: Array = []
var enemies: Array = []
var active: Dictionary = {}
var _occupied: Dictionary = {}

var _font: Font = BATTLE_FONT
var _state := "idle"
var _camera_offset := Vector2.ZERO
var _camera_tick_accum := 0.0
var _camera_follow_tween: Tween = null
var _hovered_status_node_id := -1
var _turn_serial := 0
var _round := 1
var _reachable: Dictionary = {}
var _targets: Array = []
var _pending_skill: Dictionary = {}
var _pending_item := -1
var _skill_menu_category := -1
var _target_source: StringName = &""
var _selection_action_name := ""
var _movement_preview: Dictionary = {}
var _extra_move_only := false
var _input_revision := 0
var _moved := false
## 手柄/键盘的棋盘光标：方向键移动格，A 确认，B 取消。
## 鼠标一旦移动或点击就交还鼠标悬停。
var _pad_cell := Vector2i(-1, -1)
var _pad_cursor_active := false
var _fleeing := false
var _negotiated_victory := false
var _objective_result := 0
## 右键「隐藏战场所有界面元素」的开关（原版行为）。
var _ui_hidden := false
var _auto_mode := false
var _debug_auto := false
var _debug_autoplay := false
var _rng := TksRandom.new()
var _rewards := BattleRewards.new()
var _ally_anchor := Vector2.ZERO
var _enemy_anchor := Vector2.ZERO

var _battle_log: Array = []
var _battle_bgm := -1
## 全局有效天气：唯一事实源是 WeatherClock 槽 0（见 _current_weather()）。
## 战斗不再保存入场天气副本，也不再维护第二套「原版战斗天候」。
## 战场天气舞台由 _refresh_weather_visual() 统一刷新。
var weather_stage: Node = null
## 陷阱格（skill 4-9）、障碍格（skill 197）、已揭示的宝物格（skill 240）
var _trap_cells: Array = []
var _obstacle_cells: Array = []
var _obstacle_base_cells: Dictionary = {}
var _treasure_cells: Array[Dictionary] = []
var _intelligence_flags := 0
var _intelligence_turns := [0, 0, 0]
var _treasure_revealed := false
var _extra_move_pending := false
## 原版 Block B 0x163E 杀敌数：本场击杀累计
var _kills := 0
var _debug_speed := 1.0
var _speed_before_battle := 1.0
var _battle_generation := 0
var _turn_signal_serial := 0
var _battlefield_rng := TksRandom.new()
var _capture_failures: Dictionary = {}
var _pet_rare_drop_pending := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_battlefield_rng.randomize()
	_auto_mode = OS.get_environment("SANGUO_AUTO") == "1"
	_debug_auto = OS.get_environment("SANGUO_BATTLE_AUTO") == "1"
	_debug_autoplay = OS.get_environment("SANGUO_BATTLE_AUTOPLAY") == "1"
	mouse_exited.connect(_on_mouse_exited)
	var env_speed := OS.get_environment("SANGUO_BATTLE_SPEED")
	if env_speed.is_valid_float():
		_debug_speed = clampf(float(env_speed), 1.0, 500.0)
	_configure_views()
	if Weather != null and not Weather.weather_changed.is_connected(_on_global_weather_changed):
		Weather.weather_changed.connect(_on_global_weather_changed)
	hide()

func _wm_texture(block: int, frame: int) -> Texture2D:
	var manifest := _manifest("wm")
	var blocks: Array = manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return null
	var frames: Array = blocks[block].get("frames", [])
	if frame < 0 or frame >= frames.size():
		return null
	return Assets.load_texture("jvg/wm/" + String(frames[frame].get("png", "")))

## wm.JVG 的标题块是「成对」素材：偶数帧是彩色字、紧随其后的奇数帧是同一个字的投影。
## 返回 count 组 {"color", "shadow"}，供 BattleIntro（开战四字）与
## BattleResultPanel（胜负两字）共用同一套抽样/叠放规则。
func _wm_glyph_pairs(block: int, count: int) -> Array:
	var result: Array = []
	for index in count:
		result.append({
			"color": _wm_texture(block, index * 2),
			"shadow": _wm_texture(block, index * 2 + 1),
		})
	return result

func _wm_intro_glyphs(block: int, count: int) -> Array:
	return _wm_glyph_pairs(block, count)

func _configure_views() -> void:
	battle_hud.configure(_font, _wm_texture, _portrait_texture)

	cmd_root.configure(_font)
	cmd_root.command_selected.connect(_on_command_selected)

	popup_panel.configure(_font)
	popup_panel.entry_selected.connect(_on_popup_entry_selected)
	popup_panel.back_requested.connect(_back_to_menu)

	result_root.configure(_font)

func open(id: int, encounter_background: int = 0, random_encounter: bool = false) -> int:
	if visible:
		return -1
	_encounter_average_level = encounter_background != 0
	_random_encounter = random_encounter
	if not _setup_battle(id):
		print("[battle] cannot start battle ", id, " - auto win")
		_cleanup()
		return 1
	var generation := _battle_generation
	_start_speed_scale()
	black_fade.modulate.a = 1.0
	black_fade.visible = true
	show()
	_state = "busy"
	_play_battle_bgm()
	_refresh_all_ui()
	await _fade_to(0.0, 0.25)
	if generation != _battle_generation:
		return -1
	await _show_intro()
	if generation != _battle_generation:
		return -1
	_play_pet_passive_effects()
	var result: int = await _battle_loop()
	if generation != _battle_generation:
		return -1
	_record_round_flag()
	_record_battle_stats(result)
	await _show_result(result)
	if generation != _battle_generation:
		return -1
	# 原版 43CA64：WarData.flags 位 1 置位的战败改以 -2 返回（必败为 -1）。
	# -2 仍播放「战败」，但不会触发必败处理的游戏结束；剧情 War 可走 Else。
	var final_result := result
	if result == 0 and GameData.battle_allows_defeat(battle_id):
		final_result = -2
	# 战败收尾是**硬切**回大地图：0x43bfe8 末尾 0x43c324 `CMP word[EBP+0x8],0x1;
	# JNZ 0x43c32b`（非胜利直接返回，不进 43B7FC），录像 578.70s 红幕布+「战败」
	# 仍在、578.72s 直接是大地图，中间没有黑场。胜利仍保留既有整面淡出：
	# 录像里没有一场胜利收尾（全片只在 577.0~578.5 出现过一次红幕布），无法核实。
	if result == 1:
		await _fade_to(1.0, 0.3)
	if generation != _battle_generation:
		return -1
	_end_speed_scale()
	hide()
	_cleanup()
	finished.emit(final_result)
	return final_result

func cancel() -> void:
	if not visible and _state == "idle":
		return
	_end_speed_scale()
	hide()
	_cleanup()

## 原版 0x43CD89..0x43CE20：战斗收尾时把「本场经过的回合数」写进 flags[354]
## （word_756344，与存档 Block A 0x82C 的 map_timer 共址）。
## 公式：回合数 = (行动计数 0x9D6C80 + 每回合行动数 0x9D6C82/2) / 每回合行动数。
## 剧情要用它：干天鼎 DEFINE 98959360 的 CheckFlag(354,10,-2/1) 决定董卓是否变身。
func _record_round_flag() -> void:
	var actions := _turn_serial
	var per_round := maxi(1, allies.size() + enemies.size())
	var rounds := int((actions + per_round / 2) / per_round)
	# 调试用：剧情分支（干天鼎「十回合内/后」）需要另一条回合数才能验证，
	# 但本作战斗十几回合就能打完，没法自然凑到 10 回合以上。
	var override := OS.get_environment("SANGUO_ROUNDS")
	if override.is_valid_int() and int(override) > 0:
		rounds = int(override)
	GameState.set_flag(354, rounds)
	print("[battle] rounds=", rounds, " actions=", actions, " per_round=", per_round, " flag354=", GameState.get_flag(354))

## 原版 Block B 战绩字段：胜场 0x163A、败场 0x163C、杀敌 0x163E。
## 菜单「团队」页按 win/loss/kill 三项显示。
func _record_battle_stats(result: int) -> void:
	if result == 1:
		GameState.add_counter(GameState.COUNTER_WINS, 1)
	else:
		GameState.add_counter(GameState.COUNTER_LOSSES, 1)
	GameState.add_counter(GameState.COUNTER_KILLS, _kills)

func _setup_battle(id: int) -> bool:
	_cleanup()
	battle_id = id
	battle_data = GameData.battle(id)
	if battle_data.is_empty():
		return false
	map_id = int(battle_data.get("map_id", -1))
	var wd: Dictionary = GameData.warway(map_id)
	grid = wd.get("grid", []).duplicate()
	if grid.size() < 1024:
		grid = []
		for i in 1024:
			grid.append(1)
		for y in 32:
			for x in 32:
				if x < 2 or y < 2 or x > 29 or y > 29:
					grid[y * 32 + x] = 255
	_init_effect_terrain()
	turn_limit = int(battle_data.get("battle_turn_limit", 0))
	_rewards.reset()
	_trap_cells.clear()
	_obstacle_cells.clear()
	_obstacle_base_cells.clear()
	_treasure_cells.clear()
	_intelligence_flags = 0
	_intelligence_turns = [0, 0, 0]
	battle_hud.intelligence_flags = 0
	_treasure_revealed = false
	# 天气不随战斗重置：全局时钟是唯一事实源，战场只读它。
	_refresh_weather_visual()
	_kills = 0
	_camera_offset = Vector2.ZERO
	_camera_tick_accum = 0.0
	_negotiated_victory = false
	_capture_failures.clear()
	_objective_result = 0
	_reinforcement_count = 0
	_encounter_level_basis = 0
	_encounter_leader_level = 0
	_battle_log.clear()
	_round = 1
	_turn_serial = 0

	_compute_auto_anchors()
	_configure_background()
	_create_units()
	if allies.is_empty():
		print("[battle] battle ", id, " has no placeable allies")
		return false
	_initial_battle_slot_count = units.size()
	for slot in _initial_battle_slot_count:
		var unit: Dictionary = units[slot]
		unit["battle_slot"] = slot
		_battle_slots[slot] = unit
	if enemies.is_empty():
		print("[battle] battle ", id, " has no enemies")
		return false
	_initialize_battle_treasures()
	_initialize_random_battle_effects()
	_initialize_turn_timing()
	if OS.get_environment("SANGUO_BATTLE_MELEE") == "1":
		_move_enemies_to_melee()
	_layout_board()
	# 天气舞台放到站位/节点命名完成之后创建：GPUParticles2D 的实例化会消费全局
	# 随机数，不能让它改变原版战斗初始站位与基线。
	_setup_weather_stage()
	_refresh_weather_visual()
	_state = "busy"
	battle_hud.refresh_party(active, units)
	battle_hud.refresh_active(active)
	_refresh_unit_huds()
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
		for unit in units:
			print("[battle] ", "ally " if bool(unit["ally"]) else "enemy ", unit["name"], " cell=", unit["cell"])
	return true

func _configure_background() -> void:
	background.texture = null
	background.visible = false
	var info := GameData.battle_map_info(map_id)
	if info.is_empty():
		return
	map_width = int(info.get("width", 1280))
	map_height = int(info.get("height", 960))
	var image_name := String(info.get("image", ""))
	if image_name.is_empty():
		return
	var texture := Assets.load_texture("grp/wsc/" + image_name)
	if texture == null:
		return
	background.texture = texture
	background.visible = true
	background.scale = Vector2.ONE
	background.position = Vector2.ZERO

func _create_units() -> void:
	var ally_xy: Array = battle_data.get("ally_xy", [])
	var enemy_xy: Array = battle_data.get("enemy_xy", [])
	var party: Array = GameState.party
	var party_slots := BattleRules.participating_party_slots(party, battle_data.get("must_chars", []))
	var party_levels: Array[int] = []
	for i in party_slots:
		party_levels.append(int(GameState.character(int(party[i])).get("level", 1)))
	var fallback_hero_added := false
	for i in party_slots:
		var character_id := int(party[i])
		var placement_slot := allies.size()
		var cell := _resolve_place_req(ally_xy, placement_slot)
		if not _can_place(cell):
			cell = _auto_ally_cell(placement_slot)
		if not _can_place(cell):
			if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
				print("[battle] skip ally ", character_id, " with no placeable cell")
			continue
		var unit := _make_party_unit(character_id, i)
		allies.append(unit)
		units.append(unit)
		_place_unit(unit, cell, 3)
	if allies.is_empty():
		var cell := _auto_ally_cell(0)
		if _can_place(cell):
			var hero := _make_party_unit(0, 0)
			allies.append(hero)
			units.append(hero)
			_place_unit(hero, cell, 3)
			fallback_hero_added = true
	var active_pet := GameState.pet_by_uid(GameState.active_pet_uid)
	var pet_level := 0
	var pet_added := false
	if not active_pet.is_empty() and int(active_pet.get("hp", 0)) > 0:
		pet_level = int(active_pet.get("level", 1))
		var pet_slot := allies.size()
		var pet_cell := _auto_ally_cell(pet_slot)
		if _can_place(pet_cell):
			var pet_unit := _make_pet_unit(active_pet)
			allies.append(pet_unit)
			units.append(pet_unit)
			_place_unit(pet_unit, pet_cell, 3)
			pet_added = true

	var enemy_ids: Array = battle_data.get("enemy_ids", [])
	var enemy_factions: Array = battle_data.get("enemy_lv", [])
	var enemy_powers: Array = battle_data.get("enemy_power", [])
	var enemy_flags: Array = battle_data.get("enemy_flags", [])
	var level_ranges: Array = battle_data.get("enemy_lv_range", [])
	var delays: Array = battle_data.get("enemy_delay", [])
	var level_sum := 0
	for party_level in party_levels:
		level_sum += party_level
	var level_count := party_levels.size()
	var leader_level := 1
	if not party_levels.is_empty():
		leader_level = party_levels[0]
	elif fallback_hero_added and not allies.is_empty():
		leader_level = int(allies[0]["level"])
		level_sum = leader_level
		level_count = 1
	elif pet_added:
		leader_level = pet_level
	if pet_added:
		level_sum += pet_level
		level_count += 1
	var average := 0
	if _encounter_average_level and level_count > 0:
		average = level_sum / level_count
	_encounter_level_basis = average
	_encounter_leader_level = maxi(1, leader_level)
	var slot_limit := 18
	if OS.get_environment("SANGUO_BATTLE_COUNT") != "":
		slot_limit = clampi(int(OS.get_environment("SANGUO_BATTLE_COUNT")), 1, 18)
	elif (int(battle_data.get("flags", 0)) & 4) != 0:
		slot_limit = BattleRules.enemy_slot_limit(level_count, _rng)
	for i in mini(slot_limit, enemy_ids.size()):
		var enemy_id := int(enemy_ids[i])
		if enemy_id <= 0:
			continue
		var placed := enemies.size()
		var lo := int(level_ranges[i * 2]) if i * 2 < level_ranges.size() else 0
		var hi := int(level_ranges[i * 2 + 1]) if i * 2 + 1 < level_ranges.size() else 0
		var level_range := BattleRules.enemy_level_range(lo, hi, int(battle_data.get("lv_spread_lo", 0)), int(battle_data.get("lv_spread_hi", 0)), average)
		var level := level_range.x
		if level_range.x < level_range.y:
			level = _rng.randi_range(level_range.x, level_range.y)
		if _random_encounter:
			level = BattleRules.random_encounter_level(level, _encounter_leader_level)
		if OS.get_environment("SANGUO_BATTLE_LEVEL") != "":
			level = maxi(1, int(OS.get_environment("SANGUO_BATTLE_LEVEL")))
		var power := int(enemy_powers[i]) if i < enemy_powers.size() else 0
		var cell := _resolve_place_req(enemy_xy, i)
		if not _can_place(cell):
			cell = _auto_enemy_cell(placed)
		if not _can_place(cell):
			if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
				print("[battle] skip enemy ", enemy_id, " with no placeable cell")
			continue
		var unit := _make_enemy_unit(enemy_id, level, placed, int(delays[i]) if i < delays.size() else 0, power)
		# 430F02：旧导出键enemy_lv实际写入阵营9DF761，不是WarPC等级。
		unit["battle_faction"] = int(enemy_factions[i]) & 0xff if i < enemy_factions.size() else 0
		unit["ally"] = ((int(unit["battle_faction"]) + 128) & 0xff) - 128 >= 10
		unit["ai_controlled"] = int(unit["battle_faction"]) != 100
		# 4307CC copies WarData's flags using the original enemy slot.
		unit["battle_flags"] = int(enemy_flags[i]) & 0xffff if i < enemy_flags.size() else 0
		_record_enemy_story_flags(enemy_id)
		enemies.append(unit)
		units.append(unit)
		_place_unit(unit, cell, 1)

## 430FEA / 445429: raw WarData IDs 92/93 record zombie contact on entry.
## War68 takes a separate classification branch and skips this write.
func _record_enemy_story_flags(enemy_id: int) -> void:
	if battle_id != 68 and enemy_id in [92, 93]:
		GameState.set_flag(355, 1)

func _move_enemies_to_melee() -> void:
	if allies.is_empty():
		return
	var origin: Vector2i = allies[0]["cell"]
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]
	for i in enemies.size():
		var foe: Dictionary = enemies[i]
		for offset in offsets:
			var cell: Vector2i = origin + offset
			if _can_place(cell):
				_place_unit(foe, cell, 1)
				break

func _make_party_unit(character_id: int, slot: int) -> Dictionary:
	var character: Dictionary = GameState.character(character_id).duplicate(true)
	var record := GameData.warpc(character_id)
	var name := GameState.player_name if character_id == 0 else GameData.character_name(character_id)
	var level := int(character.get("level", 1))
	var block := int(character_id) + 6
	var attack_block := block
	if character_id == 0:
		# 主角的 WarPC[525] 恒为 0，原版回落到 word_9D6C84（按武器类型的 1~6 块）
		block = _hero_weapon_block(character)
		attack_block = block
	else:
		var anim := GameData.attack_anim(character_id)
		if not anim.is_empty():
			attack_block = int(anim.get("block", block))
	var unit := {
		"ally": true,
		"battle_faction": 100,
		"battle_flags": 0,
		"id": character_id,
		"warpc_id": character_id,
		"slot": slot,
		"name": name,
		"level": level,
		"enemy_power": 0,
		"hp": maxi(1, int(character.get("hp", 1))),
		"max_hp": maxi(1, int(character.get("max_hp", 1))),
		"mp": maxi(0, int(character.get("mp", 0))),
		"max_mp": maxi(0, int(character.get("max_mp", 0))),
		"atk": maxi(1, int(character.get("atk", 1))),
		"def": maxi(1, int(character.get("def", 1))),
		"wis": int(character.get("wisdom", character.get("base_wis", 0))),
		"hit": maxi(1, int(character.get("hit", 1))),
		"eva": maxi(1, int(character.get("eva", 1))),
		"spd": maxi(10, int(character.get("spd", 10))),
		"luk": maxi(1, int(character.get("luk", 1))),
		"mov": clampi(int(character.get("mov", 2)), 1, 10),
		"cell": Vector2i(-1, -1),
		# 原版 `4307CC` 在 `00430abb PUSH 0x4; CALL 0x00452ac0` 取 0..3 写进
		# 单位 +0xC（朝向）。重制版这里不能真去抽 `_rng`：`452AC0` 在原版是
		# 与战斗判定共用的同一条随机流，在建单位时多抽一次会让整场战斗的
		# 随机序列整体偏移（tests/baseline 的 TURN trace 就是锁这个序列的）。
		# 而本实现的 `_place_unit(unit, cell, facing)` 一定会用显式朝向覆盖
		# 这个初值（我方 3＝面向左上/敌方 1＝面向右下，即双方相对而立），
		# 所以这里只是占位，实际开场朝向由放置逻辑决定。
		"facing": 3,
		"anim_group": 3,
		"anim_kind": "idle",
		"action_active": false,
		"action_record": {},
		"action_frame": 0,
		"anim_frame": 0,
		"anim_timer": 0.0,
		"block_idle": block,
		"block_move": block,
		"block_attack": attack_block,
		"alive": true,
		"defending": false,
		"status": 0,
		"status_turns": {},
		"character": character,
		"battle_character_copy": true,
		"portrait": int(record.get("portrait", 0)),
		"skills": _unit_skills(character),
		"magic_def": int(character.get("magic_def", 0)),
		"physical_resist": int(character.get("physical_resist", record.get("physical_resist", 0))),
		"immunity": int(character.get("immunity", 0)),
		"status_resistances": character.get("status_resistances", []).duplicate(),
		"next_time": 0.0,
		"node": null,
		"sprite": null,
		"hud": {},
		"last_frame": -1,
		"exp_reward": 0,
		"jp_reward": 0,
		"gold_reward": 0,
		"drops": [],
	}
	unit["node"] = _make_unit_node(unit)
	return unit

func _make_pet_unit(pet_record: Dictionary) -> Dictionary:
	var pet: Dictionary = pet_record.duplicate(true)
	var species_id := int(pet.get("species_id", -1))
	var species := BeastCatalog.species(species_id)
	var warpc_id := int(species.get("warpc_id", -1))
	var record := GameData.warpc(warpc_id)
	var stats := PetRoster.stats(pet)
	var block := warpc_id + 12
	var attack_block := block
	var anim := GameData.attack_anim(warpc_id)
	if not anim.is_empty():
		attack_block = int(anim.get("block", block))
	var pet_uid := int(pet.get("pet_uid", 0))
	var equipment: Dictionary = pet.get("equipment", {})
	var unit := {
		"ally": true,
		"battle_faction": 100,
		"battle_flags": 0,
		"id": 100000 + pet_uid,
		"warpc_id": warpc_id,
		"slot": 6,
		"name": String(pet.get("display_name", species.get("name", "灵兽"))),
		"level": int(pet.get("level", 1)),
		"enemy_power": 0,
		"hp": int(pet.get("hp", stats.get("max_hp", 1))),
		"max_hp": int(stats.get("max_hp", 1)),
		"mp": int(pet.get("mp", stats.get("max_mp", 0))),
		"max_mp": int(stats.get("max_mp", 0)),
		"atk": int(stats.get("atk", 1)),
		"def": int(stats.get("def", 1)),
		"wis": int(record.get("wis_cur", record.get("wis_base", 0))),
		"hit": int(stats.get("hit", 1)),
		"eva": int(stats.get("eva", 1)),
		"spd": int(stats.get("spd", 10)),
		"luk": int(stats.get("luk", 1)),
		"mov": int(stats.get("mov", 3)),
		"atk_count": int(stats.get("atk_count", 1)),
		"mp_reduce": int(stats.get("mp_reduce", 0)),
		"cell": Vector2i(-1, -1),
		"facing": 3,
		"anim_group": 3,
		"anim_kind": "idle",
		"action_active": false,
		"action_record": {},
		"action_frame": 0,
		"anim_frame": 0,
		"anim_timer": 0.0,
		"block_idle": block,
		"block_move": block,
		"block_attack": attack_block,
		"alive": true,
		"defending": false,
		"status": 0,
		"status_turns": {},
		"character": {},
		"battle_record": record.duplicate(true),
		"reaction_group": int(stats.get("reaction_group", 0)),
		"reaction_trigger": int(stats.get("reaction_trigger", 0)),
		"portrait": int(record.get("portrait", 0)),
		"skills": pet.get("learned_skills", []).duplicate(),
		"pet_skills": pet.get("learned_skills", []).duplicate(),
		"pet_uid": pet_uid,
		"species_id": species_id,
		"is_pet": true,
		"pet_equipment": equipment.duplicate(true),
		"bracelet_double_chance": int(stats.get("bracelet_double_chance", 0)),
		"bracelet_reduced_damage_chance": int(stats.get("bracelet_reduced_damage_chance", 0)),
		"lethal_guard_once": bool(stats.get("lethal_guard_once", false)),
		"first_strike": bool(stats.get("first_strike", false)),
		"physical_resist": int(record.get("physical_resist", 0)),
		"magic_def": int(stats.get("magic_def", 0)),
		"immunity": int(stats.get("immunity", 0)),
		"status_resistances": stats.get("status_resistances", []).duplicate(),
		"next_time": 0.0,
		"node": null,
		"sprite": null,
		"hud": {},
		"last_frame": -1,
		"exp_reward": 0,
		"jp_reward": 0,
		"gold_reward": 0,
		"drops": [],
	}
	unit["node"] = _make_unit_node(unit)
	return unit

func _unit_skills(character: Dictionary) -> Array:
	var result: Array = []
	for skill_id in character.get("skills", []):
		var id := int(skill_id)
		if id == 98 or id == 99 or id == 0:
			continue
		var record := GameData.skill(id)
		if record.is_empty():
			continue
		result.append(id)
	return result

# Aa.jvg 与 Awt/Awk 的块编号体系不同，块号取自 WarPC[525] -> TKKon -> TKAct。

## 主角武器块号：原版 `004307cc:112-141`（FUN_004307cc）只把 equip_type
## 1/2/4/8/16/32 映射成 1/6/5/4/3/2；其余所有值（空手 0、戟 64、锤 128…）
## 全部合流到 `00430a2b MOV AX,[EBP-6]`，而 `[EBP-6]` 在 `00430840` 清 0 后
## 再也没有赋值 → **块号 0（空手拳架）**。
## 旧实现 `_: return 1` 会让空手主角走 KON 1（刀），
## 这正是「NPC 攻击/施法时角色变成别的角色」那类错误的同源问题。
## 该值同时写进 `word_9D6C84`，又被 `004434bc:44-56` 当普攻 KON 索引，
## 所以空手普攻会跟着落到 TKKon[0] → Aa 块 0。
func _hero_weapon_block(character: Dictionary) -> int:
	return BattleRules.hero_weapon_kon(character)

func _make_enemy_unit(enemy_id: int, level: int, slot: int, delay: int, power: int = 0) -> Dictionary:
	var warpc_id := enemy_id + 35
	var record := GameData.warpc(warpc_id)
	var stats := BattleRules.scaled_enemy_stats(record, level, power)
	var name := GameData.character_name(warpc_id)
	if name == "？？？":
		name = "敌军"
	var block := warpc_id + 12
	var attack_block := block
	if warpc_id == 36:
		attack_block = _hero_weapon_block(GameState.character(0)) + 42
	else:
		var anim := GameData.attack_anim(warpc_id)
		if not anim.is_empty():
			attack_block = int(anim.get("block", block))
	var drops: Array = []
	for key in ["drop_item0", "drop_item1", "drop_item2"]:
		drops.append(int(record.get(key, 0)))
	var unit := {
		"ally": false,
		"battle_faction": 0,
		"battle_flags": 0,
		"id": enemy_id,
		"warpc_id": warpc_id,
		"slot": slot,
		"name": name,
		"level": level,
		# 原版 4307CC：WarData+58 的原始字节，不是人物等级。
		"enemy_power": power & 0xff,
		"hp": stats["hp"],
		"max_hp": stats["max_hp"],
		"mp": stats["mp"],
		"max_mp": stats["max_mp"],
		"atk": stats["atk"],
		"def": stats["def"],
		"wis": int(record.get("wis_cur", record.get("wis_base", 0))),
		"hit": stats["hit"],
		"eva": stats["eva"],
		"spd": stats["spd"],
		"luk": stats["luk"],
		"mov": stats["mov"],
		"atk_count": stats["atk_count"],
		"mp_reduce": stats["mp_reduce"],
		"cell": Vector2i(-1, -1),
		# 同上：初值会被 `_place_unit` 覆盖，不在这里抽随机流。
		"facing": 1,
		"anim_group": 1,
		"anim_kind": "idle",
		"action_active": false,
		"action_record": {},
		"action_frame": 0,
		"anim_frame": 0,
		"anim_timer": 0.0,
		"block_idle": block,
		"block_move": block,
		"block_attack": attack_block,
		"alive": true,
		"defending": false,
		"status": 0,
		"status_turns": {},
		"character": {},
		"battle_record": record.duplicate(true),
		"reaction_group": int(stats["reaction_group"]),
		"reaction_trigger": int(stats["reaction_trigger"]),
		"portrait": int(record.get("portrait", 0)),
		"skills": GameData.unit_skills(warpc_id),
		"magic_def": stats["magic_def"],
		"exp_bonus": stats["exp_bonus"],
		"jp_bonus": stats["jp_bonus"],
		"physical_resist": int(record.get("physical_resist", 0)),
		"immunity": int(stats["immunity"]),
		"status_resistances": stats["status_resistances"].duplicate(),
		"next_time": 0.0,
		"node": null,
		"sprite": null,
		"hud": {},
		"last_frame": -1,
		"exp_reward": int(record.get("jp_reward", 0)),
		"jp_reward": int(record.get("jp_reward", 0)),
		"gold_reward": int(record.get("gold_reward", 0)),
		"drops": drops,
	}
	unit["node"] = _make_unit_node(unit)
	return unit

## 战场上的一名单位现在是**场景**（BattleUnit.tscn）：精灵与头顶 HUD 归它自己管，
## 不再由 BattleScene 现搓 Node2D + Sprite2D 再用字典键名互指。
func _make_unit_node(unit: Dictionary) -> Node2D:
	var node := BATTLE_UNIT_SCENE.instantiate() as BattleUnit
	node.name = "Unit%d_%d" % [unit["slot"], randi() % 10000]
	unit_layer.add_child(node)
	unit["node"] = node
	unit["sprite"] = node.sprite
	return node

func _place_unit(unit: Dictionary, cell: Vector2i, facing: int) -> void:
	unit["cell"] = cell
	unit["facing"] = facing
	unit["anim_group"] = facing
	unit["node"].position = cell_to_px(cell.x, cell.y)
	unit["node"].z_index = (cell.x + cell.y) * 10 + 20
	_update_occupied()
	_set_unit_frame(unit, true)
	_create_unit_hud(unit)

func _can_place(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= 32 or cell.y >= 32:
		return false
	if not _cell_walkable(cell):
		return false
	return not _cell_occupied(cell)

## 原版 sub_431428：WarWay 中值为 1..5 的格是“放置区”。
## WarData 的 ally_xy/enemy_xy 用 -m 表示“投放到区域类型 m 的随机空格”，
## 正值表示固定坐标，0 表示不使用该槽。
func _place_candidates(region: int = -1) -> Array:
	var result: Array = []
	for y in 32:
		for x in 32:
			var index := y * 32 + x
			if index >= grid.size():
				continue
			if region >= 0 and int(grid[index]) != region:
				continue
			var cell := Vector2i(x, y)
			if not _can_place(cell):
				continue
			result.append(cell)
	return result

func _req_cell(values: Array, slot: int) -> Vector2i:
	if slot * 2 + 1 >= values.size():
		return Vector2i(-1, -1)
	return Vector2i(int(values[slot * 2]), int(values[slot * 2 + 1]))

func _resolve_place_req(values: Array, slot: int) -> Vector2i:
	var req := _req_cell(values, slot)
	if req.x > 0 and req.y > 0 and not _cell_occupied(req) and _cell_walkable(req):
		return req
	if req.x < 0 and req.x >= -5:
		var candidates := _place_candidates(-int(req.x))
		if not candidates.is_empty():
			return candidates[randi() % candidates.size()]
	return Vector2i(-1, -1)

func _auto_ally_cell(slot: int) -> Vector2i:
	return _auto_cell_near(_ally_anchor, slot, true)

func _auto_enemy_cell(slot: int) -> Vector2i:
	return _auto_cell_near(_enemy_anchor, slot, false)

func _auto_cell_near(anchor: Vector2, slot: int, ally: bool) -> Vector2i:
	var column := slot % 3
	var row := slot / 3
	var target := anchor + Vector2(column * 62, row * 54)
	if not ally:
		target.x = anchor.x - column * 62
	var best := Vector2i(-1, -1)
	var best_dist := INF
	for require_gap in ([true, false] if not ally else [false]):
		best = Vector2i(-1, -1)
		best_dist = INF
		for y in 32:
			for x in 32:
				var cell := Vector2i(x, y)
				if not _can_place(cell):
					continue
				if require_gap and _nearest_unit_gap(cell) < 2:
					continue
				var dist := cell_to_px(x, y).distance_squared_to(target)
				if dist < best_dist:
					best_dist = dist
					best = cell
		if best.x >= 0:
			break
	if best.x >= 0:
		return best
	return Vector2i(-1, -1)

func _compute_auto_anchors() -> void:
	var min_v := Vector2(INF, INF)
	var max_v := Vector2(-INF, -INF)
	for y in 32:
		for x in 32:
			if not _cell_walkable(Vector2i(x, y)):
				continue
			var p := cell_to_px(x, y)
			min_v = Vector2(minf(min_v.x, p.x), minf(min_v.y, p.y))
			max_v = Vector2(maxf(max_v.x, p.x), maxf(max_v.y, p.y))
	if min_v.x == INF:
		min_v = Vector2(359, 365)
		max_v = Vector2(700, 620)
	var center := (min_v + max_v) * 0.5
	var half_w := (max_v.x - min_v.x) * 0.5
	var drop := (max_v.y - min_v.y) * 0.08
	_ally_anchor = Vector2(center.x - half_w * 0.42, center.y + drop)
	_enemy_anchor = Vector2(center.x + half_w * 0.42, center.y + drop)

func _cell_walkable(cell: Vector2i) -> bool:
	if cell.x < 2 or cell.y < 2 or cell.x > 29 or cell.y > 29:
		return false
	if _obstacle_cells.has(cell):
		return false
	var index := cell.y * 32 + cell.x
	if index < 0 or index >= grid.size():
		return false
	# sub_431428 将 WarWay 的 0/255 转为阻挡，仅把 1..5 的战场区域转为可走。
	var terrain := int(grid[index]) & 0xff
	return terrain > 0 and terrain < 128

func _cell_occupied(cell: Vector2i) -> bool:
	return _occupied.has(cell)

func _nearest_unit_gap(cell: Vector2i) -> int:
	var nearest := 99
	for occupied_cell in _occupied.keys():
		var other: Vector2i = occupied_cell
		nearest = mini(nearest, maxi(absi(cell.x - other.x), absi(cell.y - other.y)))
	return nearest

func _distance_field(origin: Vector2i) -> Dictionary:
	navigation.configure(grid, _obstacle_cells)
	return navigation.distance_field(origin)

func _update_occupied() -> void:
	_occupied.clear()
	for unit in units:
		if bool(unit["alive"]):
			_occupied[unit["cell"]] = unit

func _layout_board() -> void:
	# The original draws WSC pixels into a clipped 640x480 viewport. Unit
	# spacing and sprite frames therefore keep their source pixel dimensions.
	_cancel_camera_follow()
	stage.scale = Vector2.ONE
	_camera_offset.x = clampf(_camera_offset.x, 0.0, maxf(0.0, float(map_width) - BOARD_AREA.size.x))
	_camera_offset.y = clampf(_camera_offset.y, 0.0, maxf(0.0, float(map_height) - BOARD_AREA.size.y))
	stage.position = -_camera_offset
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
		print("[battle] camera=", _camera_offset, " map=", map_id)

func cell_to_px(gx: int, gy: int) -> Vector2:
	return BattleBoardOverlay.cell_to_px(gx, gy)

## 把相机偏移移到以该单位为中心的位置（受地图边界 clamp）。
## 只在场景尺寸大于视口时才有意义；小于视口时 offset 恒为 0。
func _focus_camera_on(unit: Dictionary) -> void:
	if unit.is_empty():
		return
	var cell: Vector2i = unit.get("cell", Vector2i(-1, -1))
	_focus_camera_on_cells([cell])

## 把相机移到能同时看见给定格子的位置（取其像素包围盒的中心）。
## 受地图边界 clamp 约束；只滚到让包围盒尽量落在视口内的程度。
func _focus_camera_on_cells(cells: Array) -> void:
	_cancel_camera_follow()
	var min_px := Vector2(INF, INF)
	var max_px := Vector2(-INF, -INF)
	var any := false
	for value in cells:
		var c: Vector2i = value
		if c.x < 0 or c.y < 0:
			continue
		var px := cell_to_px(c.x, c.y)
		min_px = Vector2(minf(min_px.x, px.x), minf(min_px.y, px.y))
		max_px = Vector2(maxf(max_px.x, px.x), maxf(max_px.y, px.y))
		any = true
	if not any:
		return
	var wanted := (min_px + max_px) * 0.5 - BOARD_AREA.size * 0.5
	_camera_offset.x = clampf(wanted.x, 0.0,
		maxf(0.0, float(map_width) - BOARD_AREA.size.x))
	_camera_offset.y = clampf(wanted.y, 0.0,
		maxf(0.0, float(map_height) - BOARD_AREA.size.y))
	stage.position = -_camera_offset
	_redraw_board()

## 行动者移动时只在越过安全区后平滑跟随，避免每格强制居中造成镜头抖动。
func _follow_camera_actor(unit: Dictionary, duration: float = CAMERA_FOLLOW_SECONDS) -> void:
	if unit.is_empty():
		return
	var cell: Vector2i = unit.get("cell", Vector2i(-1, -1))
	if cell.x < 0 or cell.y < 0:
		return
	var actor_px := cell_to_px(cell.x, cell.y)
	if ACTOR_CAMERA_SAFE_AREA.has_point(actor_px - _camera_offset):
		return
	var target := actor_px - BOARD_AREA.size * 0.5
	target.x = clampf(target.x, 0.0,
		maxf(0.0, float(map_width) - BOARD_AREA.size.x))
	target.y = clampf(target.y, 0.0,
		maxf(0.0, float(map_height) - BOARD_AREA.size.y))
	_tween_camera_offset(target, duration)

func _tween_camera_offset(target: Vector2, duration: float) -> void:
	_cancel_camera_follow()
	if target.is_equal_approx(_camera_offset):
		return
	_camera_follow_tween = create_tween()
	# 每个移动步的时长一致；线性补间可以跨格保持同一速度，避免每格重新
	# Ease-out 造成“走一下、停一下”的节奏。
	_camera_follow_tween.set_trans(Tween.TRANS_LINEAR)
	_camera_follow_tween.tween_method(_apply_camera_offset, _camera_offset, target,
		maxf(0.01, duration))

func _apply_camera_offset(value: Vector2) -> void:
	_camera_offset = value
	stage.position = -_camera_offset

func _cancel_camera_follow() -> void:
	if _camera_follow_tween != null and _camera_follow_tween.is_valid():
		_camera_follow_tween.kill()
	_camera_follow_tween = null

func cell_from_screen(pos: Vector2) -> Vector2i:
	# InputEvent positions are local to BattleScene. Convert to map pixels,
	# then invert the original 42F9C8 grid projection.
	#
	# 关键：42F9C8 输出的 (359,365) 是地格锚点，而 wm.JVG 块15 的地格帧是
	# 110×56、帧头锚点 (-54,-55)（frame 左上角 = 42F9C8 输出 + 该锚点），
	# 因此**菱形中心**落在 42F9C8 输出 +(1,-27)：
	#   左 359-54 .. 右 359+56 → 中心 x=360；上 365-55 .. 下 365+1 → 中心 y=338。
	# 鼠标反解必须以菱形中心为原点，否则「光标所在的格子」会被判成相邻格
	# （旧实现用 y=365，菱形内部约 70% 的点判错，选中框与指针错位）。
	# 同时 (1,-27) 也保证 42F9C8 锚点本身仍反解回本格（锚点距菱形下边只有 1px），
	# 现有「锚点 → cell_from_screen」往返探针因此继续成立。
	var map_pos := stage.get_global_transform().affine_inverse() \
		* (get_global_transform() * pos)
	var origin := cell_to_px(10, 15) + TILE_CENTER_OFFSET
	var x_delta := map_pos.x - origin.x
	var y_delta := map_pos.y - origin.y
	var x_component := x_delta / 56.0
	var y_component := y_delta / 28.0
	var gx := roundi(10.0 + (x_component + y_component) * 0.5)
	var gy := roundi(15.0 + (y_component - x_component) * 0.5)
	if gx < 0 or gy < 0 or gx >= 32 or gy >= 32:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)

func _advance_battle_camera(delta: float, mouse_pos: Vector2) -> bool:
	if TouchControls.is_touch_enabled():
		return false
	# 原版：鼠标碰到窗口四边就平移战场视角，直到地图边界为止。
	# 界面隐藏（右键看战场）时也要能滚，所以隐藏态下不受行动状态限制。
	var scrolling_state := _state in ["menu", "inspect", "select_move", "select_target",
		"select_cell"] or _ui_hidden
	# 指针落在**窗口四边**（含恰好等于 640/480 的那一列/行）都要触发平移：
	# 窗口缩放后指针贴边时反算出来的就是 x==640 / y==480，用 Rect2.has_point
	# 会把这一列排除，于是「碰到边框不动」。
	var on_border := mouse_pos.x >= 0.0 and mouse_pos.y >= 0.0 \
		and mouse_pos.x <= BOARD_AREA.end.x and mouse_pos.y <= BOARD_AREA.end.y
	if not scrolling_state or not on_border:
		_camera_tick_accum = 0.0
		return false
	var direction := Vector2.ZERO
	if mouse_pos.x <= 0.0:
		direction.x = -1.0
	elif mouse_pos.x >= BOARD_AREA.end.x - 1.0:
		direction.x = 1.0
	if mouse_pos.y <= 0.0:
		direction.y = -1.0
	elif mouse_pos.y >= BOARD_AREA.end.y - 1.0:
		direction.y = 1.0
	if direction == Vector2.ZERO:
		_camera_tick_accum = 0.0
		return false
	_cancel_camera_follow()
	_camera_tick_accum += delta
	var moved := false
	while _camera_tick_accum >= ACTION_TICK_SECONDS:
		_camera_tick_accum -= ACTION_TICK_SECONDS
		var step := CAMERA_SCROLL_SHIFT_STEP if Input.is_key_pressed(KEY_SHIFT) else CAMERA_SCROLL_STEP
		var next_offset := _camera_offset + direction * step
		next_offset.x = clampf(next_offset.x, 0.0, maxf(0.0, float(map_width) - BOARD_AREA.size.x))
		next_offset.y = clampf(next_offset.y, 0.0, maxf(0.0, float(map_height) - BOARD_AREA.size.y))
		if next_offset == _camera_offset:
			_camera_tick_accum = 0.0
			break
		_camera_offset = next_offset
		moved = true
	if moved:
		stage.position = -_camera_offset
		_update_battle_hover(mouse_pos)
	return moved

func pan_camera(relative: Vector2) -> void:
	if not visible or result_root.waiting:
		return
	_cancel_camera_follow()
	_camera_offset.x = clampf(_camera_offset.x - relative.x,
		0.0, maxf(0.0, float(map_width) - BOARD_AREA.size.x))
	_camera_offset.y = clampf(_camera_offset.y - relative.y,
		0.0, maxf(0.0, float(map_height) - BOARD_AREA.size.y))
	stage.position = -_camera_offset
	_update_battle_hover(get_viewport().get_mouse_position())

func _update_battle_hover(mouse_pos: Vector2) -> void:
	var pad_active := _pad_cursor_active and _pad_cell.x >= 0 and _pad_cell.y >= 0
	var cell := _pad_cell if pad_active else cell_from_screen(mouse_pos)
	var inside_board := pad_active or BOARD_AREA.has_point(mouse_pos)
	# 原版 `4371DC` 在战斗主循环**每帧**对状态 2/3、10/11、14/15、22/23、40~43
	# 调 `449F84(鼠标悬停格 0x82432C/0x824330)`，由它单独推进 `9D6F56` 指向单位的
	# 朝向。重制版原来只在出手瞬间与移动每步改朝向，所以鼠标扫过时角色不转身。
	# 这里在查看/菜单/选格阶段对当前行动单位逐帧跟随悬停格转向，并保持
	# 鼠标格框；菜单打开时也应在战场上看到指针矩形。
	var show_hover := _state in ["inspect", "menu", "select_move", "select_target", "select_cell"] \
		and inside_board
	# 只在**真人操作**时跟随：自动/托管模式（SANGUO_AUTO、SANGUO_BATTLE_AUTO、
	# SANGUO_BATTLE_AUTOPLAY）没有真实鼠标，若也逐帧改朝向，会把 `facing` 写进
	# 单位的快照哈希，令 tests/baseline 的 TURN trace 整体失配
	# （`UNIT_FIELDS` 包含 facing，见 tests/battle_behavior_probe.gd:7-13）。
	if show_hover and not _auto_mode and not _debug_auto and not _debug_autoplay \
			and not active.is_empty() and bool(active.get("alive", false)):
		var hover_cell := cell
		if hover_cell.x >= 0 and hover_cell.y >= 0:
			_face_unit(active, _dir_group(hover_cell - Vector2i(active["cell"])))
	var hovered := _unit_at(cell) if _state in ["inspect", "menu", "select_move", "select_target", "select_cell"] \
		and inside_board else {}
	var status_unit: Dictionary = active if hovered.is_empty() else hovered
	var status_node := status_unit.get("node") as Node2D
	var status_node_id := status_node.get_instance_id() if status_node != null else -1
	if not _selection_action_name.is_empty() and hovered.is_empty():
		status_node_id = 0
	var hover_changed := show_hover != overlay.show_hover \
		or (show_hover and cell != overlay.hover)
	overlay.hover = cell
	overlay.show_hover = show_hover
	if status_node_id != _hovered_status_node_id and not status_unit.is_empty():
		if _selection_action_name.is_empty():
			battle_hud.refresh_active(status_unit)
		else:
			battle_hud.set_selection(_selection_action_name, active, hovered)
		_hovered_status_node_id = status_node_id
	if hover_changed:
		_redraw_board()

func _on_mouse_exited() -> void:
	if _pad_cursor_active:
		return
	overlay.hover = Vector2i(-1, -1)
	overlay.show_hover = false
	if not active.is_empty():
		battle_hud.set_selection(_selection_action_name, active)
		var active_node := active.get("node") as Node2D
		_hovered_status_node_id = 0 if not _selection_action_name.is_empty() else \
			(active_node.get_instance_id() if active_node != null else -1)
	_redraw_board()

## 动画用的全局 tick 时钟。原版所有单位共享 `4099B0` 的 `4E7CD0`（60ms 一 tick），
## 这里把真实 delta 量化成整数 tick 后再驱动动画，使帧推进与帧率解耦。
## 这样待机循环里那次 `452AC0(20)` 的抽取次数在任意帧率下都一致，
## 同种子的战斗可复现（headless 下尤其重要）。
var _anim_accum := 0.0
var _anim_tick := 0
## 动作自身的 60ms 时钟。原版 `sub_4434BC` 在动作开始处会把共享节拍
## `DAT_004E7CD0` 重置为当前 GetTickCount，然后在 0x3C ms 的内层循环里推进；
## 因此**第一帧固定显示满 60ms**，不跟着场景全局 tick 的相位走。
## 旧实现直接等 `_anim_tick` 的下一个整数拍，动作若在全局拍中间开始，
## 第一帧只剩 0~60ms，整套攻击/特效会比原版提前，命中帧对不上挥剑帧。
var _action_clock := 0.0

func _process(delta: float) -> void:
	if not visible:
		return
	_action_clock += delta * 1000.0
	# 原版 `43709C`（待机动画推进）只在**战斗动作函数**里被调用
	# （`43339C`/`433690`/`433A38`/`434188`），不是从场景一加载就常驻运行。
	# 因此单位未就绪、或没有单位时不应推进动画 —— 否则待机循环里的
	# `452AC0(20)` 会在战斗正式开始前就抽走随机数，破坏同种子的可复现性。
	if units.is_empty() or _state == "":
		return
	var mouse_pos := get_local_mouse_position()
	if not _pad_cursor_active:
		_advance_battle_camera(delta, mouse_pos)
	_update_battle_hover(mouse_pos)
	_anim_accum += delta
	while _anim_accum >= ACTION_TICK_SECONDS:
		_anim_accum -= ACTION_TICK_SECONDS
		_anim_tick += 1
		if not units.any(func(unit: Dictionary) -> bool: return bool(unit.get("action_active", false))):
			_tick_hit_flash()
	_tick_death_animations(delta)
	_tick_status_icon_popups()
	for unit in units:
		if not bool(unit["alive"]):
			continue
		if bool(unit.get("action_active", false)):
			continue
		var kind := String(unit["anim_kind"])
		# 原版时序（`43709C` 待机 / `43DE90` 移动）：
		#   待机：子 tick 计数 `(sub_tick & 1) == 0` 才进帧 → **每 2 tick 一帧**
		#         播完 `frames_per_dir * 2` 后：当前行动单位停 **3 tick**，
		#         其它单位停 `452AC0(20)` = **0..19 tick**（汇编 `PUSH 0x14`）
		#   移动：`if ++word_9E095A >= 步数 then 归零` → **每 tick 一帧**
		#   攻击（Aa 主段）同为每 tick 一帧
		# 三个 tick 长度都是统一时钟的 60ms（`4099B0:35` 的 `cmp eax,0x3C`）。
		# 动画推进按**整数 tick 累加**，不直接吃 delta：
		# 原版 `43709C` 是 tick 驱动，与真实帧率无关；
		# 若按 delta 判定，不同帧率下"播完一轮"的时机不同，
		# 待机循环里那次 `452AC0(20)` 的抽取次数就会漂移，
		# 导致同种子下战斗不可复现（headless 下尤其明显）。
		if float(unit.get("anim_hold", 0.0)) > 0.0:
			unit["anim_hold"] = maxf(0.0, float(unit["anim_hold"]) - delta)
			_set_unit_frame(unit, false)
			continue
		# 用**全局 tick 编号**而不是各自累加 delta：
		# 每个单位只在 tick 号跨过自己的下一个节点时推进一帧。
		# 这样无论帧率高还是低（含 headless），同一 tick 序列只推进一次，
		# 待机循环里 `452AC0(20)` 的抽取次数才稳定。
		var ticks_per_frame := 1
		if kind == "idle":
			ticks_per_frame = 2
		var frame_index := _anim_tick / ticks_per_frame
		var last_index := int(unit.get("anim_last_tick", -1))
		if frame_index == last_index:
			_set_unit_frame(unit, false)
			continue
		unit["anim_last_tick"] = frame_index
		unit["anim_frame"] = int(unit["anim_frame"]) + 1
		if kind == "idle":
			var idle_info := _block_info("Awt", int(unit["block_idle"]))
			var idle_per := int(idle_info.get("per_dir", 4)) if not idle_info.is_empty() else 4
			if int(unit["anim_frame"]) >= idle_per:
				unit["anim_frame"] = 0
				# 原版 `43709C:21-30`：播完一轮后
				#   当前行动单位（`9D6F56 == idx`）停 **3 tick**
				#   其它单位停 `452AC0(20)` → **0..19 tick**
				# 原版此处对非行动单位调 `452AC0(20)` 抽 0..19。
				# 但该随机与战斗判定**共用同一个流**（`452AC0` → `452968`，
				# 即 a2c6a8 环），而动画推进次数依赖真实帧率 ——
				# headless / 不同帧率下抽取次数必然不同，同种子战斗无法复现。
				# 因此这里用**确定的 3 tick**，既保持视觉节奏稳定，
				# 也不污染战斗随机流。原版那种随机抖动需要实机对照才能定值。
				unit["anim_hold"] = ACTION_TICK_SECONDS * 3.0
		_set_unit_frame(unit, false)
	_refresh_unit_huds()

## Awk/Awt 每块按 4 个斜向分组：0=右上(背面) 1=右下(正面) 2=左下(正面) 3=左上(背面)。
## 依据：块内首帧与 Cha.JVG 同角色 8 方向逐像素比对（Awk0≈Cha dir2、Awk8≈dir4、
## Awk16≈dir6、Awk24≈dir8），且 f0==flip(f24)、f8==flip(f16) 证实左右互为镜像。
##
## 分组判定直接照抄原版 `00449f84`（FUN_00449f84，朝向函数）：
##   sVar1 = 自身x - 目标x   （注意是「自身减目标」，与直觉相反）
##   sVar2 = 自身y - 目标y
##   |sx| < |sy| → (sy<1)? 2 : 0
##   |sy| < |sx| → (sx<0)? 1 : 3
##   相等        → sx<1 ? (sy<1? 2 : 1) : (sy<1? 3 : 0)
## 旧实现用等距屏幕投影 (56*dx-56*dy, 28*dx+28*dy) 判断，四个正方向恰好对，
## 但两个对角线错位：(+1,-1) 应得 1 实得 0、(+1,+1) 应得 2 实得 1。
func _dir_group(delta: Vector2i) -> int:
	# 原版参数是「自身 - 目标」，这里入参是「目标 - 自身」，取反后再照抄分支。
	var sx := -delta.x
	var sy := -delta.y
	var abs_x := absi(sx)
	var abs_y := absi(sy)
	if abs_x < abs_y:
		return 2 if sy < 1 else 0
	if abs_y < abs_x:
		return 1 if sx < 0 else 3
	if sx < 1:
		return 2 if sy < 1 else 1
	return 3 if sy < 1 else 0

## 面向换算：返回 -1 表示「同格/无位移」，调用方应保留原朝向而不是退化成背面。
## 等距投影下 tile 轴是屏幕斜向：delta(0,-1)→屏幕正上、delta(0,+1)→正下、
## delta(+1,0)→右下、delta(-1,0)→左上；_dir_group 的 0/3 组出背面、1/2 组出正面，
## 与 Awt/Aa 四组帧的头发占比一致（0、3 组可见头发约为 1、2 组的 2.3 倍）。
func _facing_toward(from_cell: Vector2i, to_cell: Vector2i) -> int:
	var delta := to_cell - from_cell
	if delta == Vector2i.ZERO:
		return -1
	return _dir_group(delta)

static func _face_unit(unit: Dictionary, group: int) -> void:
	if group < 0:
		return
	unit["facing"] = group
	unit["anim_group"] = group

func _block_info(kind: String, block: int) -> Dictionary:
	var manifest := _manifest(kind)
	var blocks: Array = manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return {}
	var frames: Array = blocks[block].get("frames", [])
	if frames.is_empty():
		return {}
	return {"frames": frames, "per_dir": maxi(1, frames.size() / 4)}

static func _manifest(kind: String) -> Dictionary:
	if not _manifests.has(kind):
		_manifests[kind] = Assets.load_json("jvg/" + kind + "/manifest.json")
		if _manifests[kind] == null:
			_manifests[kind] = {"blocks": []}
	return _manifests[kind]

func _set_unit_frame(unit: Dictionary, force: bool) -> void:
	var sprite: Sprite2D = unit["sprite"]
	if sprite == null:
		return
	var kind := String(unit["anim_kind"])
	var block := int(unit["block_idle"])
	var jvg_kind := "Awt"
	if kind == "walk":
		block = int(unit["block_move"])
		jvg_kind = "Awk"
	elif kind == "attack":
		block = int(unit["block_attack"])
		jvg_kind = "Aa"
	var info := _block_info(jvg_kind, block)
	if info.is_empty() and kind != "idle":
		kind = "idle"
		jvg_kind = "Awt"
		info = _block_info(jvg_kind, int(unit["block_idle"]))
	if info.is_empty():
		return
	var frames: Array = info["frames"]
	var per_dir: int = int(info["per_dir"])
	var group := clampi(int(unit["anim_group"]), 0, 3)
	var local := int(unit["anim_frame"]) % per_dir
	var index := clampi(group * per_dir + local, 0, frames.size() - 1)
	if not force and index == int(unit["last_frame"]) and kind == String(unit.get("last_kind", kind)):
		return
	unit["last_frame"] = index
	unit["last_kind"] = kind
	var frame: Dictionary = frames[index]
	var png := String(frame.get("png", ""))
	if png.is_empty():
		return
	sprite.texture = Assets.load_texture("jvg/" + jvg_kind + "/" + png)
	sprite.position = Vector2(float(frame.get("x_off", 0)), float(frame.get("y_off", 0)))

func _action_layer_lookup(action: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for layer in action.get("layers", []):
		result[int(layer.get("slot", 0))] = layer
	return result

func _action_total_frames(action: Dictionary) -> int:
	var total := int(action.get("total_frames", 0))
	if total > 0:
		return total
	for layer in action.get("layers", []):
		var first_frame := int(layer.get("first_frame", 0))
		var last_frame := int(layer.get("last_frame", -1))
		var delay := int(layer.get("start_delay", 0))
		var interval := maxi(1, int(layer.get("tick_interval", 1)))
		total = maxi(total, delay + (absi(last_frame - first_frame) + 1) * interval)
	return maxi(1, total)

func _action_frame_times(action: Dictionary) -> Array[float]:
	var times: Array[float] = [0.0]
	var event_frames: Dictionary = {}
	for frame: int in GameData.action_event_frames(action):
		event_frames[frame] = true
	var slowdown_msec := 0
	for frame in range(1, _action_total_frames(action) + 1):
		times.append(times[-1] + ACTION_TICK_SECONDS * 1000.0 + slowdown_msec)
		if event_frames.has(frame):
			slowdown_msec = 120
		else:
			slowdown_msec = maxi(0, slowdown_msec - 30)
	return times

## 根据 TKAct 方向表生成当前帧的 Aa/Af 多层贴图。
## 原版按 4×8 方向表取槽位，type 1=角色动作、type 2/3=特效，
## type 4/5 只参与锚点/结束控制，不生成精灵。
func _action_visuals(action: Dictionary, group: int, action_frame: int) -> Array:
	var lookup := _action_layer_lookup(action)
	var dirs: Array = action.get("dirs", [])
	if group < 0 or group >= dirs.size():
		group = 0
	var row: Array = dirs[group] if group < dirs.size() else []
	var visuals: Array = []
	for slot_value in row:
		var slot := int(slot_value)
		if slot <= 0 or not lookup.has(slot):
			continue
		var layer: Dictionary = lookup[slot]
		var layer_type := int(layer.get("type", 0))
		var render_effect_layers := bool(action.get("render_effect_layers_4_5", false))
		if layer_type != 1 and layer_type != 2 and layer_type != 3 \
				and not (render_effect_layers and (layer_type == 4 or layer_type == 5)):
			continue
		var start_delay := maxi(0, int(layer.get("start_delay", 0)))
		var tick_interval := maxi(1, int(layer.get("tick_interval", 1)))
		# 4434BC 的绘制循环在 `start_delay != 0` 时**整层跳过**（00443F5F 与
		# 004442C3 都先查 `[layer+0x2C] == 0`），不是"延迟期间先画首帧"。
		# 这决定了攻击段(type2)和受击段(type3)的起播时间差：例如 TKKon6/TKAct6
		# 的 type2 delay=4、type3 delay=5，受击爆点比剑弧晚 1 tick(60ms)。
		if action_frame < start_delay:
			continue
		var local_frame := int(floor(float(action_frame - start_delay) / float(tick_interval)))
		var first_frame := int(layer.get("first_frame", 0))
		var last_frame := int(layer.get("last_frame", -1))
		var frame_direction := int(layer.get("frame_direction", 0))
		if frame_direction == 0:
			frame_direction = 1 if last_frame >= first_frame else -1
		var progressed := first_frame + local_frame * frame_direction
		if last_frame >= first_frame and progressed > last_frame:
			var loop_behavior := int(layer.get("loop_behavior", -2))
			if loop_behavior == -1:
				var span := maxi(1, last_frame - first_frame + 1)
				progressed = first_frame + posmod(progressed - first_frame, span)
			elif loop_behavior == -2:
				continue
			else:
				progressed = loop_behavior
		elif last_frame < first_frame and progressed < last_frame:
			var reverse_loop := int(layer.get("loop_behavior", -2))
			if reverse_loop == -1:
				var reverse_span := maxi(1, first_frame - last_frame + 1)
				progressed = first_frame - posmod(first_frame - progressed, reverse_span)
			elif reverse_loop == -2:
				continue
			else:
				progressed = reverse_loop
		local_frame = progressed
		var jvg_kind := "Aa" if layer_type == 1 else "Af"
		var block := int(layer.get("block", -1))
		var info := _block_info(jvg_kind, block)
		if info.is_empty():
			continue
		var frames: Array = info.get("frames", [])
		if frames.is_empty():
			continue
		var direction_mode := int(layer.get("direction_mode", 0))
		var frame_index := clampi(local_frame, 0, frames.size() - 1)
		if direction_mode == 4 and frames.size() >= 4:
			var per_dir := maxi(1, frames.size() / 4)
			var direction_stride := int(layer.get("dir_frame_offset", 0))
			if direction_stride <= 0 or direction_stride * 4 > frames.size():
				direction_stride = per_dir
			frame_index = clampi(group, 0, 3) * direction_stride + clampi(local_frame, 0, per_dir - 1)
			frame_index = clampi(frame_index, 0, frames.size() - 1)
		var frame: Dictionary = frames[frame_index]
		var png := String(frame.get("png", ""))
		if png.is_empty():
			continue
		var x_offsets: Array = layer.get("x_offsets", [])
		var y_offsets: Array = layer.get("y_offsets", [])
		var offset_index := clampi(group, 0, 3) if direction_mode == 4 else 0
		var x_offset := int(x_offsets[offset_index]) if offset_index < x_offsets.size() else 0
		var y_offset := int(y_offsets[offset_index]) if offset_index < y_offsets.size() else 0
		var move_mode := int(layer.get("move_mode", 0))
		if move_mode == 1 or move_mode == 2:
			# sub_4434BC 的动作步进发生在每个 tick_interval 边界；
			# mode 2 按方向表做斜向往返，mode 1 由上层注入位移增量。
			var advance_count := maxi(0, local_frame - int(layer.get("first_frame", 0)))
			var step_value := int(layer.get("step_value", 0))
			var step_delta := int(layer.get("step_delta", 0))
			if step_delta != 0:
				step_value = step_value * advance_count + step_delta * advance_count * maxi(0, advance_count - 1) / 2
			if move_mode == 2:
				if group == 0 or group == 1:
					x_offset += step_value * 2
				else:
					x_offset -= step_value * 2
				if group == 0 or group == 3:
					y_offset -= step_value
				else:
					y_offset += step_value
			elif move_mode == 1:
				# 原版 mode=1 使用动作级直线位移增量。这里把该增量
				# 注入到 action 运行时副本，避免移动战斗单位本身的格子位置。
				var total_frames := maxi(1, int(action.get("runtime_total_frames", 1)))
				var progress := clampf(float(action_frame) / float(total_frames), 0.0, 1.0)
				var move_delta: Vector2 = action.get("move_mode1_delta", Vector2.ZERO)
				x_offset += int(round(move_delta.x * progress))
				y_offset += int(round(move_delta.y * progress))
		# 普通攻击的打击特效分两种锚点，不能一律加到目标身上（原版 4434BC）：
		#   · type=2「Af 主段」用**施术者**坐标 + x_off/y_off（004440xx 的绘制分支）；
		#     长剑 TKAct1 的 block79 黄色剑弧 x_off=36/29… 正是从施术者挥向目标。
		#   · type=3「Af 延迟/受击段」用**目标格**坐标 + x_off/y_off
		#     （004442B3 `CMP [layer],3` → 004442E7 `ADD x, [EBP-0x12]`，
		#      [EBP-0x12] 来自 004441BF 对 9D6F7C/7E 目标格的屏幕换算）。
		# 旧实现把所有非 type1 层都加「目标−施术者」，type2 剑弧因此被多推了一个
		# 目标距离；命中帧只剩受击爆点，看不到同时叠在目标上的挥剑帧。
		if int(layer.get("type", 0)) == 3 and action.has("effect_anchor_delta"):
			var effect_delta: Vector2 = action.get("effect_anchor_delta", Vector2.ZERO)
			x_offset += int(round(effect_delta.x))
			y_offset += int(round(effect_delta.y))
		var blend_mode := int(layer.get("blend_mode", 0))
		var blend_value := int(layer.get("blend_param", 255))
		var blend_step := int(layer.get("blend_param_step", 0))
		if blend_step != 0:
			blend_value += blend_step * maxi(0, local_frame - int(layer.get("first_frame", 0)))
		blend_value = clampi(blend_value, 0, 255)
		var modulate := Color.WHITE
		if blend_mode == 4 and layer_type >= 4:
			# TKAct 552–557 的 type4 陷阱层 blend_param 为 0；原版走
			# 459168 的亮度绘制分支，不是“透明度=0”。陷阱动作按原图绘制。
			modulate = Color.WHITE
		elif blend_mode == 1 or blend_mode == 4:
			# mode=1 是普通 alpha；mode=4 是原版亮度 alpha，先保留
			# alpha 语义，避免误用乘法导致特效整体变暗。
			modulate.a = float(blend_value) / 255.0
		visuals.append({
			"texture": Assets.load_texture("jvg/%s/%s" % [jvg_kind, png]),
			"position": Vector2(float(frame.get("x_off", 0)) + x_offset, float(frame.get("y_off", 0)) + y_offset),
			"blend_mode": blend_mode,
			"modulate": modulate,
			"type": layer_type,
			"slot": slot,
		})
	return visuals

func _render_action_frame(unit: Dictionary) -> void:
	var node := unit.get("node") as BattleUnit
	if node == null:
		return
	var action: Dictionary = unit.get("action_record", {})
	if action.is_empty():
		node.clear_action_visuals()
		return
	var visuals := _action_visuals(action, int(unit.get("anim_group", 0)), int(unit.get("action_frame", 0)))
	# 动作播放时要隐藏 Awt 待机层，但「没有身体动画」的动作例外。
	# 原版 `004434bc.asm:00444136-00444147`：
	#   CMP 单位==出招单位 → TEST byte[0x9d6c4e],0x1 → JZ 跳过 Awt
	# `9D6C4E` = 该 TKKon 的 exec_flags 低字节：置位就跳过 Awt、保留待机帧。
	# 数据自洽：exec_flags&1 的 59 条 TKKon 全部没有 type=1 身体层。
	# 注意原版 Cha 本体层**始终绘制**（`00443bd9` 无条件），被抑制的是
	# Awt 待机/武器层；重制版没有 Cha 层，所以这里控制的就是单位 `sprite`。
	# 重制版的 `sprite` 就是 Awt 层（Cha 没有对应资源），因此按原版语义
	# **在动作播放期间隐藏它**；身体由动作自带的 type=1 层（Aa）提供。
	# 两个护栏避免重演「角色消失」：
	#   1) 只在真实播放时隐藏（`action_active`），单独渲染一帧的调试/探针
	#      路径不受影响（tests/bug061_cast_sprite_probe.gd）；
	#   2) 只有当 action 里存在**可解析的** type=1 层时才隐藏。
	var suppress_base := bool(unit.get("action_active", false)) \
		and (int(action.get("exec_flags", 0)) & 1) == 0 \
		and _action_has_body_layer(action)
	node.set_action_visuals(visuals, not suppress_base)

## 判断 TKAct 是否有可绘制的 type=1（身体）层。
## 有身体层时才能安全隐藏 Awt 待机帧，否则单位会整只消失。
func _action_has_body_layer(action: Dictionary) -> bool:
	for layer: Dictionary in action.get("layers", []):
		if int(layer.get("type", 0)) != 1:
			continue
		if not _block_info("Aa", int(layer.get("block", -1))).is_empty():
			return true
	return false


func _unit_hud_root(unit: Dictionary) -> Control:
	if unit["hud"].is_empty():
		return null
	return unit["hud"]["root"]

func _create_unit_hud(unit: Dictionary) -> void:
	var root: BattleUnitHud = UNIT_HUD_SCENE.instantiate()
	# hud_root(900) 内取 -50 → 850：高于单位精灵，低于信息栏与指令菜单。
	hud_root.add_child(root)
	root.configure(unit, _font)
	unit["hud"] = {"root": root}

func _refresh_unit_huds() -> void:
	for unit in units:
		var root: Control = _unit_hud_root(unit)
		if root == null:
			continue
		if not bool(unit["alive"]) or not visible or _ui_hidden:
			root.visible = false
			continue
		root.visible = true
		var foot: Vector2 = unit["node"].get_global_transform().origin
		var hud_pos := foot + Vector2(-35, -130)
		hud_pos.x = clampf(hud_pos.x, 4.0, 640.0 - 74.0)
		hud_pos.y = maxf(hud_pos.y, 34.0)
		root.position = hud_pos
		(root as BattleUnitHud).refresh(unit, unit == active and _state != "busy")

func _show_intro() -> void:
	# 原版开战标题是 wm.JVG 块11 的 8 帧成对素材：「战斗开始」4 个字，
	# 每字一层彩色帧（偶数帧 f0/f2/f4/f6）+ 一层投影帧（奇数帧 f1/f3/f5/f7）。
	# 旧实现只画 _wm_texture(11, 7)——第 4 个字的投影帧，所以标题既缺字又只剩阴影。
	# 投影的叠放偏移与四字居中规则见 BattleIntro.gd 顶部注释（实测值）。
	await intro.play(_wm_intro_glyphs(11, 4))

func _battle_loop() -> int:
	var generation := _battle_generation
	while true:
		if generation != _battle_generation:
			return -1
		if _fleeing:
			return -1
		# 最后一个敌人被击败时，先让 18 帧闪动消失播完，再判定胜负；
		# 否则结算页会盖在还在闪动的尸体上（原版 43C340 是阻塞播放的）。
		if _dying_active():
			await _delay(ACTION_TICK_SECONDS)
			continue
		if _negotiated_victory:
			return 1
		var outcome := _battle_outcome()
		if outcome != 0:
			return 1 if outcome > 0 else 0
		if turn_limit > 0 and _turn_serial > turn_limit * maxi(1, allies.size() + enemies.size()):
			return 2
		if _turn_serial > 0:
			_age_obstacles()
			_age_intelligence()
		var unit := _pick_next_unit()
		if unit.is_empty():
			return -1
		active = unit
		_start_unit_turn(unit)
		_round = 1 + int(_turn_serial / maxi(1, allies.size() + enemies.size()))
		for other in units:
			other["moved_steps"] = 0
		_turn_serial += 1
		overlay.active_cell = unit["cell"]
		_redraw_board()
		battle_hud.refresh_active(active)
		battle_hud.refresh_party(active, units)
		_begin_turn_effects(unit)
		# 原版战场以当前行动单位为中心显示（BUG-068 的既有结论）。
		# 聚焦点放在**回合开始**处而不是只放在 `_player_turn()` 入口：
		# 只有玩家回合聚焦时，AI 行动者（敌方回合、ai_controlled 队友）
		# 会落在 640x480 视口外，玩家看不到谁在行动（本轮玩家报告）。
		# 这里只调用既有 `_focus_camera_on` — 内部走
		# `_focus_camera_on_cells` 的边界 clamp，不改地图滚屏
		# （`_advance_battle_camera`）。进入目标选择时保持当前取景。
		_focus_camera_on(unit)
		turn_started.emit()
		if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
			print("[battle] turn focus ", unit["name"], " cell=", unit["cell"],
				" camera=", _camera_offset, " map=", map_width, "x", map_height)
		if bool(unit["alive"]):
			if BattleRules.skip_turn(unit):
				unit["action_time"] = 100
				_popup(unit, "无法行动", DIM_TEXT)
				await _delay(0.45)
				if generation != _battle_generation:
					return -1
			elif bool(unit["ally"]) and not bool(unit.get("ai_controlled", false)) and not _debug_auto:
				await _player_turn(unit)
				if generation != _battle_generation:
					return -1
			else:
				await _ai_turn(unit)
				if generation != _battle_generation:
					return -1
		BattleRules.tick_statuses(unit)
		_tick_pet_effects(unit)
		_end_turn_timing(unit)
		battle_hud.refresh_party(active, units)
		battle_hud.refresh_active(active)
	return -1

func _initialize_turn_timing() -> void:
	# 431E70: the luck roll occurs for each active unit before accessory effects.
	for unit: Dictionary in units:
		var speed := int(unit["spd"])
		var luck := int(unit["luk"])
		var time := 260 - speed
		if _rng.randi_range(0, 299) < luck:
			time -= luck / 3
		unit["next_time"] = BattleRules._signed_word(time)
	var flags := _rewards._party_accessory_flags()
	for unit: Dictionary in units:
		if int(unit.get("battle_faction", 0)) != 100:
			continue
		var speed := int(unit["spd"])
		if flags & 8:
			unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) - speed * _rng.randi_range(1, 3))
		elif flags & 0x20:
			unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) - speed)

func _add_action_time(unit: Dictionary, amount: int) -> void:
	unit["action_time"] = BattleRules._signed_word(int(unit.get("action_time", 0)) + amount)

func _start_unit_turn(unit: Dictionary) -> void:
	# 43292C clears the selected unit's defense flag before its next action.
	unit["battle_flags"] = int(unit.get("battle_flags", 0)) & ~0x1000
	unit["defending"] = false
	unit["action_time"] = 0
	unit["last_skill"] = -1

func _pick_next_unit() -> Dictionary:
	var best: Dictionary = {}
	for unit in units:
		if not bool(unit["alive"]):
			continue
		if best.is_empty() or BattleRules.acts_before(unit, best):
			best = unit
	if best.is_empty():
		return {}
	var elapsed := int(best["next_time"])
	for unit in units:
		if bool(unit["alive"]):
			unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) - elapsed)
	return best

func _init_effect_terrain() -> void:
	_effect_terrain = grid.duplicate()
	for i in _effect_terrain.size():
		var value := int(_effect_terrain[i]) & 0xff
		_effect_terrain[i] = -1 if value == 0 else (0 if value < 128 else value - 256)

func _set_obstacle(cell: Vector2i, level: int) -> void:
	var low_byte := level & 0xff
	var signed_level := low_byte if low_byte < 128 else low_byte - 256
	var value := (-12 - signed_level) & 0xff
	if not _obstacle_cells.has(cell):
		_obstacle_base_cells[cell] = int(grid[cell.y * 32 + cell.x])
	grid[cell.y * 32 + cell.x] = value
	_effect_terrain[cell.y * 32 + cell.x] = value if value < 128 else value - 256
	_obstacle_cells.erase(cell)
	if value >= 128 and value < 255:
		_obstacle_cells.append(cell)

func _age_obstacles() -> void:
	for cell: Vector2i in _obstacle_cells.duplicate():
		var index := cell.y * 32 + cell.x
		var value := int(grid[index])
		if value == 254:
			var base_value := int(_obstacle_base_cells.get(cell, 0))
			grid[index] = base_value
			_effect_terrain[index] = -1 if base_value == 0 \
				else (0 if base_value < 128 else base_value - 256)
			_obstacle_cells.erase(cell)
			_obstacle_base_cells.erase(cell)
		else:
			grid[index] = value + 1
			_effect_terrain[index] = value + 1 - 256

func _set_intelligence(skill_id: int, level: int) -> void:
	var index := skill_id - 234
	_intelligence_flags |= 1 << index
	_intelligence_turns[index] = (level * 5) & 0xff
	battle_hud.intelligence_flags = _intelligence_flags

func _age_intelligence() -> void:
	for index in 3:
		var remaining := int(_intelligence_turns[index])
		if remaining != 0:
			remaining -= 1
			_intelligence_turns[index] = remaining
			if remaining == 0:
				_intelligence_flags &= ~(1 << index)
	battle_hud.intelligence_flags = _intelligence_flags

func _end_turn_timing(unit: Dictionary) -> void:
	if bool(unit["alive"]):
		var delta := BattleRules.original_turn_delta(int(unit["spd"]), int(unit.get("action_time", 0)), int(unit.get("last_skill", -1)))
		unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) + delta)
	unit["last_skill"] = -1
	overlay.reachable = []
	overlay.targets = []
	overlay.active_cell = Vector2i(-1, -1)
	_redraw_board()
	_clear_commands()
	_close_popup_panel()
	hint_label.text = ""

func _tick_pet_effects(unit: Dictionary) -> void:
	for key in ["pet_attack_down_turns", "pet_defense_down_turns"]:
		var remaining := int(unit.get(key, 0))
		if remaining > 0:
			unit[key] = remaining - 1
	if int(unit.get("pet_regen_turns", 0)) <= 0:
		return
	var amount := int(unit.get("pet_regen_amount", 0))
	if bool(unit.get("alive", false)) and amount > 0:
		var restored := mini(amount, int(unit.get("max_hp", 0)) - int(unit.get("hp", 0)))
		if restored > 0:
			unit["hp"] = int(unit["hp"]) + restored
			_popup(unit, "+%d" % restored, GREEN)
	unit["pet_regen_turns"] = int(unit["pet_regen_turns"]) - 1
	if int(unit["pet_regen_turns"]) <= 0:
		unit.erase("pet_regen_amount")

func _player_turn(unit: Dictionary) -> void:
	var generation := _battle_generation
	_moved = false
	_extra_move_only = false
	_movement_preview = {}
	# 战场地图（如 800x600）大于 640x480 视口时，相机若停在 (0,0)，
	# 当前行动单位会落在视口外：玩家既看不到也点不到它的格子，
	# 表现为“战场格子点击全部无效”（BUG-068）。
	# 原版战场以当前行动单位为中心显示，这里在每回合开始时把相机
	# 聚焦到该单位，仍受下方 clamp 的边界约束，不改变边缘滚屏逻辑。
	# 回合开始的统一聚焦点在 `_battle_loop()` 里（同时覆盖 AI 行动者）；
	# 这里保留一次，供直接调用 `_player_turn` 的探针/道具链也能正确取景。
	_focus_camera_on(unit)
	_open_action_menu(unit)
	_refresh_all_ui()
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
		print("[battle] turn ", unit["name"], " cell=", unit["cell"], " mov=", BattleRules.stat(unit, "mov"))
	if _debug_autoplay:
		_debug_play_turn(unit)
	var turn_signal_serial := _turn_signal_serial
	await _wait_for_unit_turn(turn_signal_serial, generation)
	if generation != _battle_generation:
		return
	await _commit_player_movement(unit)
	# 原版 4355C4:73-82：飘击/移动射击施放后附加一次移动；移动技能 335 飙行同样多一次移动
	if (_extra_move_pending or BattleRules.has_passive(unit, "extra_move")) and bool(unit["alive"]):
		_extra_move_pending = false
		_extra_move_only = true
		_moved = false
		_clear_pad_cursor()
		_state = "select_move"
		_reachable = _compute_reachable(unit)
		overlay.reachable = _reachable.keys()
		overlay.targets = []
		overlay.active_cell = Vector2i(-1, -1)
		_redraw_board()
		_clear_commands()
		_show_action_name("飙 行")
		hint_label.text = "可再移动一次"
		turn_signal_serial = _turn_signal_serial
		await _wait_for_unit_turn(turn_signal_serial, generation)
		if generation != _battle_generation:
			return
		await _commit_player_movement(unit)
		_extra_move_only = false
		_show_action_name("")

func _wait_for_unit_turn(previous_serial: int, generation: int) -> void:
	while generation == _battle_generation and previous_serial == _turn_signal_serial:
		await get_tree().process_frame

func _emit_unit_turn_done(expected_generation: int = -1) -> void:
	if expected_generation >= 0 and expected_generation != _battle_generation:
		return
	_turn_signal_serial += 1
	_unit_turn_done.emit()

func _debug_play_turn(unit: Dictionary) -> void:
	await _delay(0.4)
	if _state != "menu":
		return
	var foe := BattleAI.nearest_foe(unit, units)
	if foe.is_empty():
		_on_wait_pressed()
		return
	if _grid_dist(unit["cell"], foe["cell"]) > _attack_range(unit):
		_on_move_pressed()
		var field := _distance_field(foe["cell"])
		var best_cell := Vector2i(-1, -1)
		var best_path: Array = []
		var best_dist := 99999
		var current_dist := int(field.get(unit["cell"], 99999))
		for cell in _reachable.keys():
			var path: Array = _reachable[cell]
			var dist := int(field.get(cell, 99999))
			if dist < best_dist or (dist == best_dist and path.size() < best_path.size()):
				best_cell = cell
				best_path = path
				best_dist = dist
		if best_cell != Vector2i(-1, -1):
			await _on_board_click(best_cell)
			await _delay(0.25)
	var targets := _foes_in_range(unit, _attack_range(unit))
	if not targets.is_empty():
		_on_attack_pressed()
		await _delay(0.15)
		await _on_board_click(targets[0]["cell"])
	elif _state == "menu" or _state == "select_move":
		_on_wait_pressed()

func _build_move_commands(unit: Dictionary) -> void:
	_clear_commands()
	_show_action_name("移 動")

func _open_action_menu(unit: Dictionary) -> void:
	_input_revision += 1
	_clear_pad_cursor()
	_state = "menu"
	_pending_item = -1
	_pending_skill = {}
	_target_source = &""
	_reachable = {}
	_targets = []
	overlay.reachable = []
	overlay.targets = []
	overlay.active_cell = unit.get("cell", Vector2i(-1, -1))
	_redraw_board()
	_clear_commands()
	_show_action_name("")
	# 原版命令菜单矩形 sub_452658(&dword_9D6DE8, 434, 129, 136, 28*n)
	# 菜单项**由角色拥有的技能动态决定**（用户确认 + 447DAC 验证）：
	#   技能 99「使用物品」→ 出现「物品」项（447DAC:106 走 9D6D4A 效果列表）
	#   技能 98「脱离战场」→ 出现「脱离」项（447DAC:88 概率判定 + 951940=0xFFFE）
	cmd_root.show_commands(_battle_command_rows(unit))
	hint_label.text = "选择行动"

## 按角色**技能槽**生成动作菜单（用户实机确认的顺序）。
##
## 原版顺序（用户确认）：移動 → 攻擊 → 指令技能1 → 指令技能2 → 防禦 → 休息；
## 「脫離战场」排在「防禦」**前面**（它装在指令槽 0/1 时按槽位出现）。
## 即：菜单项顺序 = 指令槽槽位顺序，槽里装的是什么，菜单就显示什么顺序，不做归类重排。
##
## 槽位类型（CharacterSkills.skill_slot_type）：0/1=指令技能(type 0)、2/3=主动技能(type 1)、
## 4/5=被动(type 2/3)。**主动技能与被动都不进战斗指令菜单**（用户 2026-11-26 更正：
## 之前把主动技能列进菜单是写错了），菜单只读两个指令槽。
##   · 指令槽装「组头」（TKSkill.type==0 且 sub_count>0，如武术技能/射击技能）→
##     显示类别项，选中后展开该类已学会的子技能（4466F0 的类别层）。
##   · 指令槽装「独立技能」（type 0 且 sub_count==0，含 98 脫離战场 / 99 使用物品，
##     以及 112–117 等武将绝技）→ 直接显示为可选项。
##   · 主动槽装 type 1 技能 → 直接显示为可选项。
## 组头必须至少学会一个子技能才显示（否则是空菜单项）。
func _battle_command_rows(unit: Dictionary) -> Array:
	if bool(unit.get("is_pet", false)):
		return [
			[&"move", "移 動", _moved],
			[&"attack", "攻 擊"],
			[&"pet_skills", "万兽击", _pet_active_skill_ids(unit).is_empty()],
			[&"defend", "防 禦"],
			[&"wait", "休 息"],
		]
	var character: Dictionary = unit.get("character", {})
	var slots: Array = character.get("skill_slots", [])
	var owned: Dictionary = {}
	for skill_id in unit.get("skills", []):
		owned[int(skill_id)] = true
	# 原版 447DAC：移动后「移動」不会从菜单消失，只是调用 43961C 的
	# `44B028(0x01)` 禁用色把它画灰；此时右键仍是「撤回移动」，也可以直接选
	# 攻擊/技能/防禦/休息。旧实现在 `_moved` 时把整项删掉，菜单会少一行，
	# 和原版几何（136, 28*n）也对不上。
	var rows: Array = []
	rows.append([&"move", "移 動", _moved])
	rows.append([&"attack", "攻 擊"])
	# 只有两个指令槽（0/1）进菜单，严格按槽位顺序；主动技能槽 2/3 不显示。
	for slot_index in mini(2, slots.size()):
		var skill_id := int(slots[slot_index])
		if skill_id < 0:
			continue
		if skill_id == 98:
			rows.append([&"escape", GameData.skill_name(98)])
			continue
		if skill_id == 99:
			rows.append([&"item", GameData.skill_name(99)])
			continue
		var record := GameData.skill(skill_id)
		if record.is_empty():
			continue
		if int(record.get("type", -1)) != GameState.skill_slot_type(slot_index):
			continue
		var sub_count := int(record.get("sub_count", 0))
		if sub_count > 0:
			var members: Array = []
			for offset in range(1, sub_count + 1):
				if owned.has(skill_id + offset):
					members.append(skill_id + offset)
			if members.is_empty():
				continue
		var disabled := skill_id == 344 and GameState.pets.size() >= PetRoster.MAX_PETS
		rows.append([StringName("skill:%d" % skill_id), GameData.skill_display_name(skill_id), disabled])
	rows.append([&"defend", "防 禦"])
	rows.append([&"wait", "休 息"])
	return rows

func _pet_active_skill_ids(unit: Dictionary) -> Array[int]:
	var result: Array[int] = []
	for skill_id in unit.get("pet_skills", []):
		var skill := PetSkills.get_skill(int(skill_id))
		if String(skill.get("kind", "")) == "active":
			result.append(int(skill_id))
	return result

func _play_pet_passive_effects() -> void:
	for unit: Dictionary in allies:
		if not bool(unit.get("is_pet", false)):
			continue
		for skill_id_value in unit.get("pet_skills", []):
			var skill_id := int(skill_id_value)
			var skill := PetSkills.get_skill(skill_id)
			if String(skill.get("kind", "")) != "passive":
				continue
			_play_pet_cast_effect(skill_id, unit, unit)

func _pet_skill_effect_cell(skill_id: int, caster: Dictionary,
		target: Dictionary) -> Vector2i:
	var enemy_cells: Array[Vector2i] = []
	for foe: Dictionary in _living_enemies():
		enemy_cells.append(Vector2i(foe.get("cell", Vector2i(-1, -1))))
	return PetSkillResolver.effect_cell(
		skill_id,
		Vector2i(caster.get("cell", Vector2i(-1, -1))),
		Vector2i(target.get("cell", caster.get("cell", Vector2i(-1, -1)))),
		enemy_cells
	)

func _play_pet_skill_effect(skill_id: int, cell: Vector2i,
		scale_multiplier: float = 1.0,
		phase: StringName = &"attack") -> PetEffectOverlay:
	if cell.x < 0 or cell.y < 0:
		return null
	var asset := PetSkills.effect_asset(skill_id, phase)
	if asset.is_empty():
		return null
	var texture := Assets.load_texture(asset)
	if texture == null:
		return null
	var back_texture := Assets.load_texture(PetSkills.effect_back_asset(skill_id, phase))
	var effect := PET_EFFECT_OVERLAY_SCENE.instantiate() as PetEffectOverlay
	unit_layer.add_child(effect)
	effect.set_meta(&"pet_skill_id", skill_id)
	effect.set_meta(&"pet_effect_phase", phase)
	var anchor := cell_to_px(cell.x, cell.y)
	var unit := _unit_at(cell)
	var sprite := unit.get("sprite") as Sprite2D
	if sprite != null and sprite.texture != null:
		anchor.y += sprite.position.y + sprite.texture.get_height()
	effect.configure(texture, anchor,
		PetSkills.effect_scale(skill_id, phase) * scale_multiplier,
		(cell.x + cell.y) * 10 + 20, back_texture)
	return effect

func _play_pet_cast_effect(skill_id: int, caster: Dictionary,
		target: Dictionary, action: Dictionary = {}) -> PetEffectOverlay:
	if not bool(caster.get("alive", false)):
		return null
	var cell: Vector2i = caster.get("cell", Vector2i(-1, -1))
	var effect := _play_pet_skill_effect(skill_id, cell)
	if effect != null:
		var target_cell: Vector2i = target.get("cell", cell)
		effect.face_direction(cell_to_px(cell.x, cell.y),
			cell_to_px(target_cell.x, target_cell.y))
		effect.follow_unit(caster.get("node") as Node2D)
		if not action.is_empty():
			var frame_times := _action_frame_times(action)
			var release_frame := _hit_trigger_frame(GameData.action_event_frames(action), 0)
			if PetSkills.get_skill(skill_id).has("after_action"):
				release_frame = frame_times.size() - 1
			var release_seconds := float(
				frame_times[clampi(release_frame, 0, frame_times.size() - 1)]) / 1000.0
			var duration := PetEffectOverlay.FRAME_COUNT * PetEffectOverlay.FRAME_SECONDS
			effect.playback_speed = minf(1.0, duration / (release_seconds + 0.2))
	return effect

func _play_pet_receive_effect(skill_id: int, caster: Dictionary,
		target: Dictionary) -> PetEffectOverlay:
	if not bool(target.get("alive", false)):
		return null
	var cell: Vector2i = target.get("cell", Vector2i(-1, -1))
	var effect := _play_pet_skill_effect(skill_id, cell, 1.0, &"hit")
	if effect != null:
		var caster_cell: Vector2i = caster.get("cell", cell)
		effect.face_direction(cell_to_px(caster_cell.x, caster_cell.y),
			cell_to_px(cell.x, cell.y))
		effect.follow_unit(target.get("node") as Node2D)
	return effect

func _queue_pet_skill_effect(action_events: Array, skill_id: int,
		cell: Vector2i, trigger: int, scale_multiplier: float = 1.0,
		phase: StringName = &"attack") -> void:
	var generation := _battle_generation
	var callback := func() -> void:
		if generation == _battle_generation:
			_play_pet_skill_effect(skill_id, cell, scale_multiplier, phase)
	action_events.append({
		"trigger_frame": trigger,
		"callable": callback,
		"fired": false,
	})

func _queue_pet_receive_effect(action_events: Array, skill_id: int,
		caster: Dictionary, target: Dictionary, trigger: int) -> void:
	var generation := _battle_generation
	var callback := func() -> void:
		if generation == _battle_generation:
			_play_pet_receive_effect(skill_id, caster, target)
	action_events.append({
		"trigger_frame": trigger,
		"callable": callback,
		"fired": false,
	})

func _on_move_pressed() -> void:
	if _state != "menu" and _state != "select_move":
		return
	_input_revision += 1
	_clear_pad_cursor()
	_state = "select_move"
	_reachable = _compute_reachable(active)
	overlay.reachable = _reachable.keys()
	overlay.targets = []
	overlay.active_cell = Vector2i(-1, -1)
	_redraw_board()
	_build_move_commands(active)
	hint_label.text = "点击黄色格子移动"

func _clear_commands() -> void:
	cmd_root.clear()

func _show_action_name(text: String) -> void:
	_selection_action_name = text
	_hovered_status_node_id = -1
	battle_hud.set_selection(text, active)

func _on_attack_pressed() -> void:
	if _state != "select_move" and _state != "menu":
		return
	var unit := active
	if unit.is_empty():
		return
	_clear_pad_cursor()
	# BUG-080：射程取自 WarPC[525] → TKKon.exec_mode，而不是固定 1。
	var attack_range := _attack_range(unit)
	_targets = _foes_in_range(unit, attack_range)
	_pending_skill = {}
	_pending_item = -1
	_target_source = &""
	_state = "select_target"
	overlay.targets = _target_cells(_targets)
	overlay.reachable = []
	overlay.active_cell = Vector2i(-1, -1)
	_clear_commands()
	_show_action_name("攻 擊")
	_redraw_board()
	hint_label.text = "攻击范围内没有敌人" if _targets.is_empty() else "点击敌人发动攻击"

func _on_skill_pressed() -> void:
	if _state != "menu" and _state != "select_move":
		return
	# 原版 438AFC:58：禁制(18) 清空指令类技能；封印(21) 封禁仙/方/异三系法术。
	if BattleRules.has_status(active, 18) and BattleRules.has_status(active, 21):
		hint_label.text = "受禁制与封印影响，无法使用技能"
		return
	# 原版 4458B0:78：破咒(94) 不受诅咒的 50% 失败率影响
	if BattleRules.has_status(active, 20) and not active.get("skills", []).has(94) and _rng.randi_range(1, 100) <= 50:
		hint_label.text = "诅咒发作，施展失败"
		_end_player_turn()
		return
	var skills: Array = BattleRules.usable_skills(active)
	if skills.is_empty():
		hint_label.text = "尚未习得武功" if active.get("skills", []).is_empty() else "当前状态无法施展任何技能"
		return
	_open_skill_menu()
	_state = "menu"

## 原版 TKSkill 78-82：技能除内力外还可消耗金钱/兽元/灵魂，不足时不可施展。
## 原版 TKSkill 78-82：技能除内力外还可消耗金钱/兽元/灵魂，不足时不可施展。
##
## **内力也在检查范围内** —— 实机 A17 证实：`438F28:66-70` 与 `438AFC:73-78`
## 都用 `9D7086[unit] < FUN_00438A40()` 判断，内力不足时把
## `9D6D32[index] = 0`（菜单项禁用、不显示）。
## 实测：吕布 MP=60 时兵法组只显示 skill 4..9（各 40），
## MP 提到 999 后 mp_cost=80 的七星阵才出现。
func _resources_available(skill_id: int) -> bool:
	var cost := GameData.skill_cost(0, skill_id)
	return _resources_available_for(active, skill_id, cost)

## 带施法者参数的版本（默认用 `active`）；`mp` 由 TKSkill.mp_cost 提供。
func _resources_available_for(unit: Dictionary, skill_id: int, cost: Dictionary = {}) -> bool:
	if cost.is_empty():
		cost = GameData.skill_cost(0, skill_id)
	# 内力门槛：与 438F28 / 438AFC 一致
	if int(cost["mp"]) > int(unit.get("mp", 0)):
		return false
	if int(cost["gold"]) > GameState.money:
		return false
	if int(cost["res2"]) > GameState.get_counter(GameState.COUNTER_BEASTS):
		return false
	if int(cost["res3"]) > GameState.get_counter(GameState.COUNTER_SOULS):
		return false
	return true

## category_head >= 0 时只列出该类别（组头及其 sub_count 个成员）内的技能；
## -1 表示不限类别（兼容"技 能"总入口）。
func _open_skill_menu(category_head: int = -1) -> void:
	_input_revision += 1
	_clear_pad_cursor()
	_state = "menu"
	_pending_skill = {}
	_pending_item = -1
	_targets = []
	_skill_menu_category = category_head
	overlay.targets = []
	overlay.reachable = []
	overlay.active_cell = active.get("cell", Vector2i(-1, -1))
	_show_action_name("")
	_redraw_board()
	_clear_commands()
	_popup_kind = &"skill"
	var allowed: Dictionary = {}
	if category_head >= 0:
		var head := GameData.skill(category_head)
		var count := int(head.get("sub_count", 0))
		for offset in range(0, count + 1):
			allowed[int(category_head) + offset] = true
	var entries: Array[Dictionary] = []
	for skill_id in BattleRules.usable_skills(active):
		if category_head >= 0 and not allowed.has(int(skill_id)):
			continue
		var cost := _skill_cost_for(int(skill_id))
		var disabled := not _resources_available_for(active, int(skill_id), cost)
		var description := GameData.skill_description(int(skill_id))
		description += _skill_weather_hint(int(skill_id))
		entries.append({
			"id": int(skill_id),
			"name": GameData.skill_name(int(skill_id)),
			"disabled": disabled,
			"description": description,
		})
	popup_panel.begin(GameData.skill_name(category_head) if category_head >= 0 else "技 能")
	for entry: Dictionary in entries:
		popup_panel.add_entry(int(entry.id), String(entry.name),
			bool(entry.disabled), String(entry.description))

func _open_pet_skill_menu() -> void:
	if not bool(active.get("is_pet", false)):
		return
	_input_revision += 1
	_clear_pad_cursor()
	_state = "menu"
	_pending_skill = {}
	_pending_item = -1
	_targets = []
	overlay.targets = []
	overlay.reachable = []
	overlay.active_cell = active.get("cell", Vector2i(-1, -1))
	_show_action_name("")
	_redraw_board()
	_clear_commands()
	_popup_kind = &"pet_skill"
	popup_panel.begin("万兽击")
	for skill_id in _pet_active_skill_ids(active):
		var skill := PetSkills.get_skill(skill_id)
		var cost := int(skill.get("mp_cost", 0))
		var description := String(skill.get("description", ""))
		description += "\n内力 %d" % cost
		popup_panel.add_entry(skill_id, String(skill.get("name", "灵兽技能")),
			int(active.get("mp", 0)) < cost, description)

func _choose_pet_skill(skill_id: int) -> void:
	if not bool(active.get("is_pet", false)) \
			or not _pet_active_skill_ids(active).has(skill_id):
		return
	var skill := PetSkills.get_skill(skill_id)
	var cost := int(skill.get("mp_cost", 0))
	if int(active.get("mp", 0)) < cost:
		return
	_pending_skill = {
		"id": skill_id,
		"name": String(skill.get("name", "灵兽技能")),
		"cost": cost,
		"pet_skill": true,
		"pet_data": skill,
	}
	_pending_item = -1
	_target_source = &"pet_skill"
	_close_popup_panel()
	_clear_commands()
	_show_action_name(String(skill.get("name", "灵兽技能")))
	overlay.active_cell = Vector2i(-1, -1)
	var targeting := String(skill.get("targeting", "unit"))
	if targeting == "automatic":
		await _execute_pet_skill(active)
		return
	if targeting == "cell":
		var cell_range := int(skill.get("range", 0))
		var cells: Array[Vector2i] = []
		for y in range(2, 30):
			for x in range(2, 30):
				var cell := Vector2i(x, y)
				if _grid_dist(active["cell"], cell) <= cell_range and _cell_walkable(cell):
					cells.append(cell)
		_state = "select_cell"
		_targets = []
		overlay.targets = cells
		overlay.reachable = []
		_redraw_board()
		hint_label.text = "选择天罗地网的中心位置"
		return
	var skill_range := int(skill.get("range", 1))
	if String(skill.get("range_source", "")) == "attack":
		skill_range = _attack_range(active)
	_targets = _foes_in_range(active, skill_range)
	_state = "select_target"
	overlay.targets = _target_cells(_targets)
	overlay.reachable = []
	_redraw_board()
	hint_label.text = "没有可选目标" if _targets.is_empty() else "选择目标施展「%s」" % String(skill["name"])

func _skill_weather_hint(skill_id: int) -> String:
	var weather := _current_weather()
	if weather <= 0:
		return "\n\n当前无天气属性修正"
	var lines := WeatherBalance.effect_lines(weather)
	var weather_detail := "、".join(lines)
	var skill_detail := "本技能无元素伤害天气修正"
	if SkillElements.has_weather_damage(skill_id):
		var element := SkillElements.element(skill_id)
		var percent := int(round((WeatherBalance.damage_scale(element, weather) - 1.0) * 100.0))
		if percent == 0:
			skill_detail = "本技能%s系伤害：当前天候无修正" % element
		else:
			var sign := "+" if percent > 0 else "−"
			skill_detail = "本技能%s系伤害：%s%d%%" % [element, sign, absi(percent)]
	return "\n\n当前天候：%s\n天气属性：%s\n%s" % [
		WeatherBalance.display_name(weather), weather_detail, skill_detail]

func _on_popup_entry_selected(entry_id: int) -> void:
	if _popup_kind == &"skill":
		_choose_skill(entry_id)
	elif _popup_kind == &"item":
		_choose_battle_item(entry_id)
	elif _popup_kind == &"pet_skill":
		_choose_pet_skill(entry_id)

func _choose_skill(skill_id: int) -> void:
	if skill_id == 344:
		_choose_capture_skill()
		return
	var record := GameData.skill(skill_id)
	var cost := _skill_cost_for(skill_id)
	if int(active["mp"]) < int(cost["mp"]):
		return
	if not _resources_available(skill_id):
		return
	_target_source = &"skill" if popup_panel.visible and _popup_kind == &"skill" else &""
	_pending_item = -1
	var desc := GameData.skill_description(skill_id)
	var name := GameData.skill_name(skill_id)
	var shape := GameData.skill_kon_shape(int(active.get("warpc_id", active["id"])), skill_id)
	var heal := skill_id == 13 or int(shape.get("hp_restore", 0)) > 0 \
		or int(shape.get("mp_restore", 0)) > 0
	if shape.is_empty():
		heal = skill_id == 13 or (
			BattleRules.desc_has_any(desc, ["恢复", "治疗", "回复"])
			and not BattleRules.desc_has_any(desc, ["恢复体力", "恢复内力"]))
	var aoe := int(shape.get("aoe_radius", 0)) > 0 or bool(shape.get("whole_field", false))
	if shape.is_empty():
		aoe = BattleRules.desc_has_any(desc, ["全体", "全部", "我方全员", "敌方全体"])
	var range_value := 1
	if not shape.is_empty():
		range_value = maxi(1, int(shape.get("range", 0)))
	else:
		range_value = 1 if BattleRules.desc_has_any(desc, ["近身", "邻近", "自身"]) else 3
	var damage := not heal and not BattleRules.desc_has_any(desc, ["提升", "增加", "上升"])
	var status_bits := int(shape.get("inflict", 0))
	if status_bits == 0:
		status_bits = BattleRules.skill_status_bits(desc)
	_pending_skill = {
		"id": skill_id,
		"name": name,
		"cost": int(cost["mp"]),
		"heal": heal,
		"damage": damage,
		"aoe": aoe,
		"range": range_value,
		"status": status_bits,
		"shape": shape,
		"atk_type": int(record.get("atk_type", 0)),
	}
	_close_popup_panel()
	_clear_commands()
	_show_action_name(name)
	overlay.active_cell = Vector2i(-1, -1)
	# 447DAC: negative range, or zero range with zero effect radius,
	# executes immediately at the caster's cell even when no unit is affected.
	if not shape.is_empty() and (int(shape.get("range", 0)) < 0 \
			or (int(shape.get("range", 0)) == 0 and int(shape.get("aoe_radius", 0)) == 0)):
		await _execute_skill(active)
		return
	var summon_empty_cell := _summon_skill_id(skill_id) and not shape.is_empty() \
			and int(shape.get("cell_type", -1)) == 2 \
			and bool(shape.get("diamond", false)) and int(shape.get("range", 0)) > 0
	if (skill_id == 197 and not shape.is_empty()) or summon_empty_cell:
		var cells: Array = []
		for y in 32:
			for x in 32:
				var cell := Vector2i(x, y)
				if _grid_dist(active["cell"], cell) <= range_value and _unit_at(cell).is_empty():
					cells.append(cell)
		if cells.is_empty():
			hint_label.text = "武功范围内没有可选位置"
			_open_action_menu(active)
			return
		_clear_pad_cursor()
		_state = "select_cell"
		overlay.targets = cells
		overlay.reachable = []
		_redraw_board()
		hint_label.text = "选择召唤的位置" if summon_empty_cell else "选择设置障碍的位置"
		return
	var targets: Array = []
	var target_cells: Array = []
	if skill_id == 13:
		var revive_range := range_value
		if not shape.is_empty():
			revive_range = int(shape.get("range", revive_range))
			if revive_range < 0:
				revive_range = 32
		for candidate: Dictionary in units:
			if bool(candidate.get("alive", false)) or not bool(candidate.get("ally", false)):
				continue
			if _grid_dist(active["cell"], candidate["cell"]) <= revive_range:
				targets.append(candidate)
	elif skill_id == 196:
		for unit: Dictionary in units:
			if bool(unit.get("alive", false)) and _grid_dist(active["cell"], unit["cell"]) <= range_value:
				targets.append(unit)
	elif not shape.is_empty() and int(shape.get("range", 0)) > 0 and bool(shape.get("diamond", false)):
		targets = _skill_selectable_units(active, shape)
		target_cells = _skill_selectable_empty_cells(active, shape)
	elif bool(shape.get("whole_field", false)):
		targets = _skill_effect_targets(active, active, shape, heal, skill_id)
	elif not shape.is_empty() and int(shape.get("aoe_radius", 0)) > 0:
		# 43D53C 的零距离分支只将施法者格标为可选中心。
		# 43D8B0 随后从此格计算效果区，受击者不属于可选中心列表。
		targets = [active]
	elif heal:
		targets = _allies_in_range(active, range_value, true)
	else:
		targets = _foes_in_range(active, range_value)
	_targets = targets
	_clear_pad_cursor()
	_state = "select_target"
	overlay.targets = _target_cells(targets) + target_cells
	overlay.reachable = []
	_redraw_board()
	hint_label.text = "选择目标施展「%s」" % name

func _choose_capture_skill() -> void:
	if GameState.pets.size() >= PetRoster.MAX_PETS:
		hint_label.text = "宠物栏已满，无法捕获"
		return
	if BattleRules.has_status(active, 18):
		hint_label.text = "受禁制影响，无法使用技能"
		return
	_targets = _capture_targets(active)
	if _targets.is_empty():
		_open_action_menu(active)
		hint_label.text = "普通攻击范围内没有可捕获的动物"
		return
	var attack_shape := BattleRules.basic_attack_shape(active)
	var range_value := _attack_range(active)
	_pending_skill = {
		"id": 344,
		"name": GameData.skill_name(344),
		"cost": 0,
		"heal": false,
		"damage": false,
		"aoe": false,
		"range": range_value,
		"status": 0,
		"shape": {
			"range": range_value,
			"diamond": true,
			"aoe_radius": 0,
			"cell_type": 1,
			"faction": 0,
			"accuracy": int(attack_shape.get("accuracy", 0)),
			"exec_flags": int(attack_shape.get("exec_flags", 4)),
		},
		"atk_type": 0,
	}
	_pending_item = -1
	_target_source = &"skill"
	_close_popup_panel()
	_clear_commands()
	_show_action_name(GameData.skill_name(344))
	overlay.active_cell = Vector2i(-1, -1)
	_state = "select_target"
	overlay.targets = _target_cells(_targets)
	overlay.reachable = []
	_redraw_board()
	hint_label.text = "选择目标尝试捕获"

func _capture_targets(caster: Dictionary) -> Array:
	if GameState.pets.size() >= PetRoster.MAX_PETS:
		return []
	var candidates := _foes_in_range(caster, _attack_range(caster))
	var targets: Array = []
	for target: Dictionary in candidates:
		if PetCapture.is_eligible_target(target):
			targets.append(target)
	return targets

func _skill_selectable_units(caster: Dictionary, shape: Dictionary) -> Array:
	return BattleRules.skill_selectable_units(caster, shape, units)

func _skill_selectable_empty_cells(caster: Dictionary, shape: Dictionary) -> Array:
	return BattleRules.skill_selectable_empty_cells(caster, shape, units)

func _skill_cost_for(skill_id: int) -> Dictionary:
	var base := GameData.skill_cost(0, skill_id)
	var reduce := 0
	if bool(active["ally"]):
		reduce = clampi(int(active.get("character", {}).get("mp_reduce", 0)), 0, 100)
	var mp := int(base["mp"])
	if mp > 0:
		mp = maxi(1, mp * (100 - reduce) / 100)
	base["mp"] = mp
	return base

func _on_item_pressed() -> void:
	if _state != "menu" and _state != "select_move":
		return
	_clear_pad_cursor()
	var entries: Array = []
	for item_id in GameState.items.keys():
		if GameState.item_count(int(item_id)) <= 0:
			continue
		var record := GameData.item(int(item_id))
		var inflicts_status := int(record.get("cause_mask1", 0)) != 0 or int(record.get("cause_mask2", 0)) != 0
		if record.is_empty() or (not GameState.item_usable(int(item_id)) and not inflicts_status and int(record.get("tkkon_index", 0)) not in [549, 550, 551, 643]):
			continue
		# 原版 42485C 按角色与道具的权限掩码交集筛选。
		if not GameState.can_use_item(int(active["id"]), int(item_id), true):
			continue
		entries.append(int(item_id))
	if entries.is_empty():
		hint_label.text = "没有可用的物品"
		return
	_input_revision += 1
	_clear_commands()
	_pending_skill = {}
	_pending_item = -1
	_targets = []
	overlay.targets = []
	overlay.reachable = []
	overlay.active_cell = active.get("cell", Vector2i(-1, -1))
	_show_action_name("")
	_redraw_board()
	_popup_kind = &"item"
	popup_panel.begin(GameData.skill_name(99))
	for item_id in entries:
		var item_name := GameData.item_name(item_id)
		var record := GameData.item(item_id)
		var kon_index := int(record.get("tkkon_index", 0))
		var disabled := kon_index not in [549, 550, 551, 643] and _battle_item_targets(item_id).is_empty()
		var icon := GameData.item_icon_texture(int(record.get("icon", -1)))
		popup_panel.add_entry(item_id, item_name, disabled,
			GameData.item_description(item_id), icon, GameState.item_count(item_id))

func _battle_item_targets(item_id: int) -> Array:
	var record := GameData.item(item_id)
	# 恢复类药品（hp_heal/mp_heal>0）是「对自己或近身友军」使用，不是施法型 AOE。
	# 早前实现无条件套用 TKKon 形状（如 539 续命丹 range=2、faction=同阵营），
	# 当友军都超出 2 格时目标列表为空 → 条目被判 disabled，战斗中完全不能回血
	# （实测：库存 102 续命丹×34，战斗内物品列表里却根本不出现）。
	# 这里让恢复类优先返回「自身 + kon 形状合法范围内的友军」，自身永远可用。
	var heals_hp := int(record.get("hp_heal", 0)) > 0 or int(record.get("hp_inc", 0)) > 0
	var heals_mp := int(record.get("mp_heal", 0)) > 0 or int(record.get("mp_inc", 0)) > 0
	if heals_hp or heals_mp:
		var healed: Array = []
		if not active.is_empty() and bool(active.get("alive", false)):
			healed.append(active)
		var kon_index := int(record.get("tkkon_index", 0))
		if kon_index > 0 and kon_index < GameData.tkkon_records.size():
			var heal_shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
			if int(heal_shape.get("range", 0)) > 0 and bool(heal_shape.get("diamond", false)):
				for ally in _skill_selectable_units(active, heal_shape):
					if not healed.has(ally):
						healed.append(ally)
		return healed
	var kon_index := int(record.get("tkkon_index", 0))
	if kon_index > 0 and kon_index < GameData.tkkon_records.size():
		var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
		if int(shape.get("range", 0)) > 0 and bool(shape.get("diamond", false)):
			return _skill_selectable_units(active, shape)
	if int(record.get("hp_heal", 0)) < 0 or int(record.get("hp_inc", 0)) < 0:
		return _foes_in_range(active, 3)
	return _living_allies()

## 原版物品使用是 state 20→22：先选物品，再选目标（447DAC）。
func _choose_battle_item(item_id: int) -> void:
	var record := GameData.item(item_id)
	if record.is_empty():
		return
	var kon_index := int(record.get("tkkon_index", 0))
	if kon_index in [549, 550, 643]:
		_close_popup_panel()
		_use_battle_item(item_id)
		return
	_pending_item = item_id
	_pending_skill = {}
	_target_source = &"item"
	var targets := _battle_item_targets(item_id)
	var empty_cells: Array = []
	if kon_index == 551:
		var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
		empty_cells = _skill_selectable_empty_cells(active, shape)
	if targets.is_empty() and empty_cells.is_empty():
		_pending_item = -1
		hint_label.text = "没有可选目标"
		_restore_command_selection()
		return
	_clear_pad_cursor()
	_state = "select_target"
	_targets = targets
	_close_popup_panel()
	_clear_commands()
	_show_action_name(GameData.item_name(item_id))
	overlay.targets = _target_cells(targets) + empty_cells
	overlay.reachable = []
	overlay.active_cell = Vector2i(-1, -1)
	_redraw_board()
	hint_label.text = "选择使用目标"

func _back_to_menu() -> void:
	popup_panel.visible = false
	_pending_item = -1
	_open_action_menu(active)

func _restore_command_selection() -> void:
	_open_action_menu(active)

func _use_battle_item(item_id: int) -> void:
	if GameState.item_count(item_id) <= 0:
		return
	_clear_pad_cursor()
	var generation := _battle_generation
	_state = "busy"
	_clear_commands()
	overlay.targets = []
	overlay.reachable = []
	_redraw_board()
	await _use_battle_item_on(item_id, active)
	if generation == _battle_generation:
		_emit_unit_turn_done(generation)

func _use_battle_item_on(item_id: int, unit: Dictionary) -> void:
	if GameState.item_count(item_id) <= 0:
		return
	var record := GameData.item(item_id)
	if record.is_empty():
		return
	_add_action_time(active, int(GameData.skill(99).get("timing", 80)))
	active["last_skill"] = 99
	var kon_index := int(record.get("tkkon_index", 0))
	if kon_index in [550, 551]:
		var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
		var targets := _skill_effect_targets(active, unit, shape, false)
		_resolve_special_damage_item(item_id, targets, shape)
		GameState.add_item(item_id, -1)
		_close_popup_panel()
		var generation := _battle_generation
		if not targets.is_empty() and _can_start_death_match(active, targets[0]):
			await _death_match(active, targets[0])
		if generation == _battle_generation:
			_end_player_turn()
		return
	if kon_index in [549, 643]:
		var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
		var targets := _skill_effect_targets(active, active, shape, true)
		var action_events: Array = []
		_resolve_skill_effects(active, active, {
			"id": -1, "item_id": item_id, "name": GameData.item_name(item_id),
			"heal": true, "shape": shape, "status": int(shape.get("inflict", 0)),
		}, {}, action_events)
		_fire_action_events(action_events, 0, true)
		GameState.add_item(item_id, -1)
		_close_popup_panel()
		var generation := _battle_generation
		if not targets.is_empty() and _can_start_death_match(active, targets[0]):
			await _death_match(active, targets[0])
		if generation == _battle_generation:
			_end_player_turn()
		return
	var healed_hp := 0
	var healed_mp := 0
	var hp_heal := int(record.get("hp_heal", 0))
	var mp_heal := int(record.get("mp_heal", 0))
	# 4400DC reads positive TKItem recovery values as fixed amounts, not TKKon percentages.
	if hp_heal > 0:
		var heal_amount := _weather_heal_amount(hp_heal)
		var before := int(unit["hp"])
		if before < int(unit["max_hp"]):
			unit["hp"] = mini(int(unit["max_hp"]), before + heal_amount)
		healed_hp = int(unit["hp"]) - before
		if healed_hp > 0:
			_popup(unit, "+%d" % healed_hp, GREEN)
		_share_resource_restore(unit, "hp", heal_amount)
	if mp_heal > 0:
		var before_mp := int(unit["mp"])
		if before_mp < int(unit["max_mp"]):
			unit["mp"] = mini(int(unit["max_mp"]), before_mp + mp_heal)
		healed_mp = int(unit["mp"]) - before_mp
		if healed_mp > 0:
			_popup(unit, "+%d 内力" % healed_mp, BLUE)
		_share_resource_restore(unit, "mp", mp_heal)
	var cure := (int(record.get("cure_mask1", 0)) & 0xFFFF) | ((int(record.get("cure_mask2", 0)) & 0xFFFF) << 16)
	var cause := (int(record.get("cause_mask1", 0)) & 0xFFFF) | ((int(record.get("cause_mask2", 0)) & 0xFFFF) << 16)
	var mask_sum := BattleRules._signed_word(cause & 0xffff) + BattleRules._signed_word((cause >> 16) & 0xffff) + BattleRules._signed_word(cure & 0xffff) + BattleRules._signed_word((cure >> 16) & 0xffff)
	if mask_sum != 0:
		_rng.randi_range(0, 32)
		_rng.randi_range(0, 24)
		var applied := BattleRules.apply_skill_status(unit, cause, _rng, units.find(active), item_id)
		if applied != 0:
			_popup(unit, BattleRules.status_label(applied), Color(0.78, 0.55, 0.95))
		if cure != 0 and (item_id == 115 or not BattleRules.has_status(unit, 29)):
			BattleRules.remove_status(unit, cure)
	GameState.add_item(item_id, -1)
	_close_popup_panel()
	hint_label.text = "对%s使用了%s" % [String(unit["name"]), GameData.item_name(item_id)]
	var generation := _battle_generation
	if _can_start_death_match(active, unit):
		await _death_match(active, unit)
	if generation != _battle_generation:
		return
	_end_player_turn()

func _resolve_special_damage_item(item_id: int, targets: Array, shape: Dictionary) -> void:
	var queue: Array = []
	var killed: Array = []
	for unit: Dictionary in targets:
		var before := int(unit["hp"])
		var damage := BattleRules.special_item_damage(active, unit, item_id, _rng)
		if damage < before:
			unit["hp"] = BattleRules._signed_word(before - damage)
			_rewards.hit_exp(active, unit, damage)
			if BattleRules.has_status(unit, 26) and queue.size() < 32:
				_rng.randi_range(0, 32)
				_rng.randi_range(0, 24)
				queue.append({"unit": unit, "cure": 1 << 26})
		else:
			unit["hp"] = 0
			unit["_hp_before_death"] = before
			_rewards.accumulate_enemy_reward(unit, active, _rng)
			killed.append(unit)
		_popup_damage(unit, damage, {})
		_flash_unit(unit, Color(1, 0.4, 0.35))
	var bits := int(shape.get("inflict", 0))
	var cure := int(shape.get("cure", 0))
	var mask_sum := BattleRules._signed_word(bits & 0xffff) + BattleRules._signed_word((bits >> 16) & 0xffff) + BattleRules._signed_word(cure & 0xffff) + BattleRules._signed_word((cure >> 16) & 0xffff)
	for unit: Dictionary in targets:
		if item_id == 8098 and (int(unit.get("battle_flags", 0)) & 0x4000) == 0:
			continue
		if mask_sum != 0 and queue.size() < 32:
			_rng.randi_range(0, 32)
			_rng.randi_range(0, 24)
			queue.append({"unit": unit, "bits": bits, "cure": cure})
	for entry: Dictionary in queue:
		var unit: Dictionary = entry.unit
		var applied := BattleRules.apply_skill_status(unit, int(entry.get("bits", 0)), _rng, units.find(active), item_id)
		if applied != 0:
			_popup(unit, BattleRules.status_label(applied), Color(0.78, 0.55, 0.95))
		if int(entry.get("cure", 0)) != 0 and not BattleRules.has_status(unit, 29):
			BattleRules.remove_status(unit, int(entry.cure))
	for unit: Dictionary in killed:
		_remove_unit(unit)

func _on_defend_pressed() -> void:
	if _state not in ["menu", "select_move"] or active.is_empty():
		return
	var generation := _battle_generation
	_state = "busy"
	_clear_commands()
	_close_popup_panel()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	_set_anim(active, "idle")
	_add_action_time(active, 20)
	active["defending"] = true
	active["battle_flags"] = int(active.get("battle_flags", 0)) | 0x1000
	var popup := _popup(active, "防御", BLUE, 0.0, false, true, true)
	await _wait_for_popup(popup, generation)
	if generation != _battle_generation:
		return
	_emit_unit_turn_done(generation)

func _on_wait_pressed() -> void:
	_add_action_time(active, -50)
	_end_player_turn()

## 原版00410578剧情War清零9DF894，004086A6随机遇敌置1。
## 00448110/0044887E仅在随机遇敌且掷骰小于幸运时允许脱离。
func _on_flee_pressed() -> void:
	var threshold := int(active.get("luk", 0))
	if _random_encounter and _rng.randi_range(0, 99) < threshold:
		_fleeing = true
		hint_label.text = "脱离战场成功……"
	else:
		hint_label.text = "脱离失败……"
		_popup(active, "脱离失败", DIM_TEXT)
	_end_player_turn()

func _end_player_turn() -> void:
	if _state == "busy":
		return
	_clear_pad_cursor()
	_state = "busy"
	_clear_commands()
	_close_popup_panel()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	if not active.is_empty():
		_set_anim(active, "idle")
	_emit_unit_turn_done()

func _close_popup_panel() -> void:
	popup_panel.visible = false
	# 列表按钮隐藏后若仍保留焦点，手柄的 A/方向键会先被隐藏弹窗吃掉，
	# 表现成「刚选完技能，棋盘光标不动」。离开弹窗时主动交还焦点。
	var viewport := get_viewport()
	if viewport != null:
		viewport.gui_release_focus()
	if _state == "menu" or _state == "select_move":
		pass

func _on_board_click(cell: Vector2i) -> void:
	if cell.x < 0:
		return
	match _state:
		"inspect":
			if cell == active.get("cell", Vector2i(-1, -1)):
				_open_action_menu(active)
		"select_cell":
			if overlay.targets.has(cell) and (
					_pending_skill.has("pet_skill") or _unit_at(cell).is_empty()):
				if _pending_skill.has("pet_skill"):
					await _execute_pet_skill({"cell": cell})
					return
				await _execute_skill({"cell": cell})
		"select_move":
			if _reachable.has(cell) and cell != active["cell"]:
				var generation := _battle_generation
				await _move_active_to(_reachable[cell])
				if generation != _battle_generation or _state == "busy":
					return
				_moved = true
				if _extra_move_only:
					_end_player_turn()
				else:
					_open_action_menu(active)
		"select_target":
			var target := _unit_at(cell)
			if target.is_empty() and int(_pending_skill.get("id", -1)) == 13:
				target = _unit_at_any(cell)
			if target.is_empty():
				if _pending_item >= 0 and overlay.targets.has(cell):
					await _execute_selected_item({"cell": cell})
				elif not _pending_skill.is_empty() and overlay.targets.has(cell):
					await _execute_skill({"cell": cell})
				return
			# 目标合法性按**稳定键**判定，不依赖字典引用：
			# `_targets` 与 `units` 里的字典若在不同时机被复制/重建，
			# `Array.has(Dictionary)` 的引用比较会静默失败，表现为
			# "点击敌人完全没反应"（BUG-069）。战斗中同一格至多一个单位，
			# 因此用 cell 作为身份键既唯一又稳定；敌我阵营、射程与遮挡
			# 在生成 `_targets` 时已经过滤，这里只做身份确认。
			if not _is_pending_target(target):
				return
			if int(_pending_skill.get("id", -1)) == 196 and not _pending_skill.has("swap_first"):
				_pending_skill["swap_first"] = target
				_remove_pending_target(target)
				overlay.targets = _target_cells(_targets)
				_redraw_board()
				hint_label.text = "选择第二个目标"
				return
			if _pending_item >= 0:
				await _execute_selected_item(target)
			elif _pending_skill.is_empty():
				await _execute_attack(target)
			elif _pending_skill.has("pet_skill"):
				await _execute_pet_skill(target)
			else:
				await _execute_skill(target)

func _clear_pad_cursor() -> void:
	_pad_cursor_active = false
	_pad_cell = Vector2i(-1, -1)

## 第一次按方向/确认时把光标放到当前状态的默认格：
## 移动从行动者脚下开始，目标选择从第一个可选目标开始。
func _pad_begin_cursor() -> void:
	if _pad_cursor_active:
		return
	_pad_cursor_active = true
	var start: Vector2i = active.get("cell", Vector2i(-1, -1))
	if _state in ["select_target", "select_cell"]:
		if not _targets.is_empty():
			start = _targets[0].get("cell", start)
		elif not overlay.targets.is_empty():
			start = overlay.targets[0]
	if start.x < 0:
		start = Vector2i(10, 15)
	_pad_cell = start
	_sync_pad_cursor()

func _pad_move_cursor(direction: Vector2i) -> void:
	_pad_begin_cursor()
	# 等距投影下屏幕方向对应地格轴的对角：
	# 上=(-1,-1)、下=(+1,+1)、左=(-1,+1)、右=(+1,-1)。
	var delta := Vector2i.ZERO
	if direction == Vector2i.UP:
		delta = Vector2i(-1, -1)
	elif direction == Vector2i.DOWN:
		delta = Vector2i(1, 1)
	elif direction == Vector2i.LEFT:
		delta = Vector2i(-1, 1)
	elif direction == Vector2i.RIGHT:
		delta = Vector2i(1, -1)
	_pad_cell = Vector2i(
		clampi(_pad_cell.x + delta.x, 2, 29),
		clampi(_pad_cell.y + delta.y, 2, 29))
	_sync_pad_cursor()

func _sync_pad_cursor() -> void:
	if _pad_cell.x < 0:
		return
	overlay.hover = _pad_cell
	overlay.show_hover = true
	_focus_camera_on_cells([_pad_cell])
	_update_battle_hover(get_local_mouse_position())
	_redraw_board()

func _handle_pad_board_input(event: InputEvent) -> bool:
	if not event is InputEventKey:
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	if _state == "inspect":
		if key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			if _ui_hidden:
				_set_battle_ui_hidden(false)
			else:
				_open_action_menu(active)
			return true
		return false
	if _state not in ["select_move", "select_target", "select_cell"]:
		return false
	var direction := Vector2i.ZERO
	match key.keycode:
		KEY_UP, KEY_W:
			direction = Vector2i.UP
		KEY_DOWN, KEY_S:
			direction = Vector2i.DOWN
		KEY_LEFT, KEY_A:
			direction = Vector2i.LEFT
		KEY_RIGHT, KEY_D:
			direction = Vector2i.RIGHT
	if direction != Vector2i.ZERO:
		_pad_move_cursor(direction)
		return true
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_pad_begin_cursor()
		_on_board_click(_pad_cell)
		return true
	return false

func _handle_pad_ui_toggle(event: InputEvent) -> bool:
	if not event is InputEventKey:
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_QUOTELEFT:
		return false
	if popup_panel.visible or _state in ["select_move", "select_target", "select_cell", "menu"]:
		return true
	if _ui_hidden:
		_set_battle_ui_hidden(false)
	else:
		_set_battle_ui_hidden(true)
	return true

func _execute_selected_item(target: Dictionary) -> void:
	_clear_pad_cursor()
	var item_id := _pending_item
	# 新动作开始：原版 4400DC 会清空尚未飘完的伤害数字。
	_clear_damage_numbers()
	var generation := _battle_generation
	_pending_item = -1
	_state = "busy"
	_clear_commands()
	overlay.targets = []
	overlay.reachable = []
	_redraw_board()
	_show_action_name(String(GameData.item_name(item_id)))
	await _delay(0.25)
	if generation != _battle_generation:
		return
	await _use_battle_item_on(item_id, target)
	if generation != _battle_generation:
		return
	await _delay(0.35)
	if generation == _battle_generation:
		_emit_unit_turn_done(generation)

func _execute_attack(target: Dictionary) -> void:
	_clear_pad_cursor()
	var generation := _battle_generation
	_pending_skill = {}
	_pending_item = -1
	# 新动作开始：原版 4400DC 会清空尚未飘完的伤害数字。
	_clear_damage_numbers()
	_state = "busy"
	_clear_commands()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	hint_label.text = ""
	_add_action_time(active, 80)
	active["last_skill"] = -1
	await _attack(active, target)
	if generation != _battle_generation:
		return
	await _delay(0.15)
	if generation != _battle_generation:
		return
	_emit_unit_turn_done(generation)

func _execute_pet_skill(target: Dictionary) -> void:
	if _pending_skill.is_empty() or not _pending_skill.has("pet_skill"):
		return
	var generation := _battle_generation
	var skill: Dictionary = _pending_skill.get("pet_data", {})
	var skill_id := int(_pending_skill.get("id", -1))
	var caster := active
	_pending_skill = {}
	_pending_item = -1
	_state = "busy"
	_clear_commands()
	_close_popup_panel()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	caster["mp"] = maxi(0, int(caster.get("mp", 0)) - int(skill.get("mp_cost", 0)))
	_add_action_time(caster, 80)
	caster["last_skill"] = skill_id
	_log_battle("%s 施展 %s" % [String(caster["name"]), String(skill.get("name", ""))])
	var action := _prepare_attack_action(caster)
	var event_frames := GameData.action_event_frames(action)
	var action_events: Array = []
	var element := String(skill.get("element", "physical"))
	var plan := PetSkillResolver.resolve(
		skill,
		caster,
		target,
		_living_enemies(),
		element,
		_attack_range(caster),
		Callable(self, "_roll_pet_skill_damage"),
		Callable(self, "_pet_skill_normal_attack_lands"),
		Callable(_rng, "randi_range")
	)
	var damage_targets: Array = plan["damage_targets"]
	var animation_target: Dictionary = plan["animation_target"]
	var animation_cell: Vector2i = plan["animation_cell"]
	if animation_cell.x >= 0 and animation_cell.y >= 0:
		animation_target = _unit_at(animation_cell)
		if animation_target.is_empty():
			animation_target = {"cell": animation_cell}
	if bool(plan["extra_move"]):
		_extra_move_pending = true
	for hit_index in damage_targets.size():
		var hit: Dictionary = damage_targets[hit_index]
		var victim: Dictionary = hit["unit"]
		var trigger := _hit_trigger_frame(event_frames, hit_index)
		if int(hit.get("damage", 0)) < 0:
			_queue_popup_event(action_events, action, victim, "MISS", DIM_TEXT, false, trigger)
		elif int(hit.get("damage", 0)) > 0:
			_queue_pet_skill_hit(action_events, action, caster, victim,
				int(hit["damage"]), trigger, int(hit.get("status", 0)),
				int(hit.get("turns", 0)), bool(hit.get("attack_down", false)),
				int(hit.get("mp_loss", 0)), skill_id)
		elif bool(hit.get("attack_down", false)):
			_queue_pet_attack_down(action_events, victim, trigger, skill_id, caster)
		else:
			_queue_pet_receive_effect(action_events, skill_id, caster, victim, trigger)
	var cast_effect := func(_action: Dictionary) -> void:
		if generation == _battle_generation:
			_play_pet_cast_effect(skill_id, caster, animation_target, _action)
	await _play_attack_anim(caster, animation_target, -1, cast_effect, action_events, action)
	if generation != _battle_generation:
		return
	match String(plan.get("after_action", "")):
		"last_stand":
			if bool(caster.get("alive", false)) and bool(target.get("alive", false)):
				await _death_match(caster, target, 5, skill_id)
			caster["pet_last_stand_active"] = false
		"dew_blessing":
			_apply_pet_dew_blessing(caster)
		"dragon_advance":
			_apply_pet_dragon_advance(caster)
	await _delay(0.2)
	if generation == _battle_generation:
		_emit_unit_turn_done(generation)

func _queue_pet_skill_hit(action_events: Array, action: Dictionary, caster: Dictionary,
		target: Dictionary, damage: int, trigger: int, status_bits: int,
		status_turns: int, attack_down: bool, mp_loss: int = 0,
		skill_id: int = -1) -> void:
	var generation := _battle_generation
	var callback := func() -> void:
		if generation != _battle_generation or damage < 0 \
				or not bool(target.get("alive", false)):
			return
		_play_pet_receive_effect(skill_id, caster, target)
		if damage == 0:
			return
		_apply_damage(target, damage, caster, action)
		if not bool(target.get("alive", false)):
			return
		if status_bits != 0:
			BattleRules.add_status(target, status_bits, status_turns)
		if attack_down:
			target["pet_attack_down_turns"] = 3
			_popup(target, "攻击降低", Color(0.82, 0.72, 0.55))
		if mp_loss > 0:
			var drained := mini(mp_loss, int(target.get("mp", 0)))
			target["mp"] = maxi(0, int(target.get("mp", 0)) - drained)
			if drained > 0:
				_popup(target, "-%d 内力" % drained, BLUE)
	action_events.append({
		"trigger_frame": trigger,
		"callable": callback,
		"fired": false,
	})

func _queue_pet_attack_down(action_events: Array, target: Dictionary, trigger: int,
		skill_id: int = -1, caster: Dictionary = {}) -> void:
	var generation := _battle_generation
	var callback := func() -> void:
		if generation == _battle_generation and bool(target.get("alive", false)):
			_play_pet_receive_effect(skill_id, caster, target)
			target["pet_attack_down_turns"] = 3
			_popup(target, "攻击降低", Color(0.82, 0.72, 0.55))
	action_events.append({
		"trigger_frame": trigger,
		"callable": callback,
		"fired": false,
	})

func _apply_pet_dew_blessing(caster: Dictionary) -> void:
	var candidates := _living_allies()
	if candidates.is_empty():
		return
	var count := _rng.randi_range(1, mini(3, candidates.size()))
	for index in count:
		var chosen_index := _rng.randi_range(0, candidates.size() - 1)
		var target: Dictionary = candidates.pop_at(chosen_index)
		_play_pet_receive_effect(1105, caster, target)
		var base_heal := maxi(1, int(target.get("max_hp", 1)) * 30 / 100)
		var heal := _weather_heal_amount(base_heal)
		var restored := mini(heal, int(target.get("max_hp", 1)) - int(target.get("hp", 0)))
		if restored > 0:
			target["hp"] = int(target["hp"]) + restored
			_popup(target, "+%d" % restored, GREEN)
		target["pet_regen_turns"] = 3
		target["pet_regen_amount"] = maxi(1,
			_weather_heal_amount(int(target.get("max_hp", 1)) / 10))
		_popup(target, "天水朝露", Color(0.55, 0.82, 1.0))

func _apply_pet_dragon_advance(caster: Dictionary = {}) -> void:
	for foe: Dictionary in _living_enemies():
		_play_pet_receive_effect(1107, caster, foe)
		foe["pet_defense_down_turns"] = 3
		if _rng.randi_range(1, 100) <= 10:
			BattleRules.add_status(foe, 1 << 17, 2)
		_popup(foe, "防御降低", Color(0.95, 0.72, 0.45))

func _revive_unit(unit: Dictionary, hp_ratio: float) -> void:
	if unit.is_empty() or bool(unit.get("alive", false)):
		return
	unit["alive"] = true
	unit["dying"] = false
	unit["death_frame"] = 0
	unit["death_accum"] = 0.0
	unit["hp"] = maxi(1, roundi(float(unit.get("max_hp", 1)) * hp_ratio))
	unit["status"] = 0
	unit["status_turns"] = {}
	unit["status_slots"] = [-1, -1, -1, -1, -1, -1, -1, -1]
	var node: BattleUnit = unit.get("node") as BattleUnit
	if node != null:
		node.visible = true
		node.modulate = Color.WHITE
		node.clear_hit_overlay()
		node.clear_action_visuals()
	_update_occupied()
	_create_unit_hud(unit)
	_refresh_unit_huds()
	_popup(unit, "复活", Color(0.72, 0.95, 1.0))

func _execute_skill(target: Dictionary) -> void:
	_clear_pad_cursor()
	var generation := _battle_generation
	if int(_pending_skill.get("id", -1)) == 344:
		await _execute_capture(target, generation)
		return
	# 新动作开始：原版 4400DC 会清空尚未飘完的伤害数字。
	_clear_damage_numbers()
	var selected_cell := Vector2i(-1, -1)
	if _state == "select_cell":
		selected_cell = target.get("cell", selected_cell)
	var skill := _pending_skill
	_pending_skill = {}
	_state = "busy"
	_clear_commands()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	# 原版 4355C4:73-82：飘击(52)/移动射击(82) 施放后仍可再移动一次
	_extra_move_pending = int(skill.get("id", -1)) in [52, 82]
	var caster := active
	var shape: Dictionary = skill.get("shape", {})
	# AI 也经由此入口施法，须统一动作朝向与效果结算使用的中心。
	if not shape.is_empty() and int(shape.get("range", 0)) == 0:
		target = caster
	var cost := int(skill.get("cost", 0))
	caster["mp"] = maxi(0, int(caster["mp"]) - cost)
	var extra_cost := GameData.skill_cost(0, int(skill.get("id", -1)))
	# 原版 4458B0:70：修罗刀额外扣 50 气血
	if int(extra_cost["hp"]) > 0:
		caster["hp"] = maxi(0, int(caster["hp"]) - int(extra_cost["hp"]))
		# 代价提示不走伤害数字通道（无原版依据），用通用浮字。
		_popup(caster, "-%d" % int(extra_cost["hp"]), RED, 0.0, false, false)
		if int(caster["hp"]) <= 0:
			_kill_unit(caster)
	# 原版 4458B0: 消耗金钱/兽元/灵魂（sub_40CE30 10000=金钱）
	if not caster.get("character", {}).is_empty():
		if int(extra_cost["gold"]) > 0:
			GameState.add_item(10000, -int(extra_cost["gold"]))
		if int(extra_cost["res2"]) > 0:
			GameState.add_counter(GameState.COUNTER_BEASTS, -int(extra_cost["res2"]))
		if int(extra_cost["res3"]) > 0:
			GameState.add_counter(GameState.COUNTER_SOULS, -int(extra_cost["res3"]))
	_log_battle("%s 施展 %s" % [String(caster["name"]), String(skill.get("name", ""))])
	var skill_id_now := int(skill.get("id", -1))
	skill["attack_power_bonus"] = BattleRules.skill_attack_power_bonus(caster, target, skill_id_now)
	_add_action_time(caster, int(GameData.skill(skill_id_now).get("timing", 0)))
	active["last_skill"] = skill_id_now
	_apply_weather_skill(skill_id_now)
	if skill_id_now == 13:
		await _play_attack_anim(caster, target, skill_id_now)
		if generation != _battle_generation:
			return
		_revive_unit(target, 0.2)
		await _delay(0.2)
		if generation == _battle_generation:
			_emit_unit_turn_done(generation)
		return
	if _summon_skill_id(skill_id_now):
		await _play_attack_anim(caster, target, skill_id_now)
		if generation != _battle_generation:
			return
		_summon_units(caster, skill_id_now, selected_cell)
		await _delay(0.3)
		if generation != _battle_generation:
			return
		_emit_unit_turn_done(generation)
		return
	var special := await _special_skill(caster, target, skill_id_now, skill.get("swap_first", {}))
	if generation != _battle_generation:
		return
	if special:
		await _play_attack_anim(caster, target, skill_id_now)
		if generation != _battle_generation:
			return
		await _delay(0.3)
		if generation != _battle_generation:
			return
		_emit_unit_turn_done(generation)
		return
	var action_events: Array = []
	var apply_effects := func(resolved_action: Dictionary) -> void:
		_resolve_skill_effects(caster, target, skill, resolved_action, action_events)
	await _play_attack_anim(caster, target, skill_id_now, apply_effects, action_events)
	if generation != _battle_generation:
		return
	if skill_id_now == 130 and bool(caster.get("alive", false)) \
			and bool(target.get("alive", false)) and not BattleRules.has_status(caster, 17):
		await _death_match(caster, target)
		if generation != _battle_generation:
			return
	await _delay(0.2)
	if generation == _battle_generation:
		_emit_unit_turn_done(generation)

## 42F86C reads weapon attack through the cached TKItem index.
func _weapon_attack(unit: Dictionary) -> int:
	var character: Dictionary = unit.get("character", {})
	if not character.is_empty():
		var equipment: Array = character.get("equipment", [])
		if equipment.is_empty() or int(equipment[0]) <= 0:
			return 0
		return int(GameData.item(int(equipment[0])).get("atk", 0))
	var record: Dictionary = unit.get("battle_record", {})
	return int(GameData.item_at_index(int(record.get("equip_idx0", -1))).get("atk", 0))

## 4458B0 清除目标 WarPC 的 +AC/+AE，然后调用 42234C 重算。
func _clear_battle_passive_slots(unit: Dictionary) -> void:
	var character: Dictionary = unit.get("character", {})
	var record: Dictionary = unit.get("battle_record", {})
	if character.is_empty():
		if record.is_empty():
			return
		var stats := BattleRules.scaled_enemy_stats(record, int(unit["level"]), int(unit.get("enemy_power", 0)))
		var base: Dictionary = stats.base_stats
		character = {"equipment": [], "skill_slots": [], "base_wis": int(record.get("wis_base", 0)),
			"reaction_trigger": int(unit.get("reaction_trigger", record.get("reaction_trigger", 0)))}
		for key in ["hp", "mp", "atk", "def", "hit", "eva", "spd", "luk", "mov"]:
			character["base_" + key] = int(base[key])
		# 42234C reads cached TKItem indices at +8A..+90, not item IDs at +92.
		for slot in 4:
			var equipment := GameData.item_at_index(int(record.get("equip_idx%d" % slot, -1)))
			character.equipment.append(int(equipment.get("item_id", -1)))
		for key in ["equip_skill0", "equip_skill1", "equip_skill2", "equip_skill3", "passive1", "passive2"]:
			character.skill_slots.append(int(record.get(key, -1)))
	var slots: Array = character.get("skill_slots", []).duplicate()
	while slots.size() < 6:
		slots.append(-1)
	slots[4] = -1
	slots[5] = -1
	character["skill_slots"] = slots
	character["passives"] = [-1, -1]
	character["hp"] = int(unit["hp"])
	character["mp"] = int(unit["mp"])
	GameState.apply_battle_character_stats(character)
	for key in ["hp", "mp", "max_hp", "max_mp", "atk", "def", "hit", "eva", "spd", "luk", "mov",
			"magic_def", "immunity", "status_resistances", "reaction_group", "reaction_trigger", "reaction_skill",
			"mp_reduce", "move_flags", "heal_move", "mp_move"]:
		unit[key] = character[key]
	if not record.is_empty():
		record["passive1"] = -1
		record["passive2"] = -1
		record["atk_count"] = 1 + int(character.passive_atk_count)
		for key in ["reaction_group", "reaction_trigger", "magic_def", "mp_reduce", "move_flags", "heal_move", "mp_move"]:
			record[key] = character[key]

func _apply_public_dice_effect(caster: Dictionary, center: Dictionary, skill_id: int, effect: Dictionary) -> bool:
	var targets: Array = _side_of_caster(caster, true)
	var status_queue: Array = []
	var killed: Array = []
	var received: Array[int] = []
	received.resize(units.size())
	received.fill(0)
	var shape := GameData.skill_kon_shape(int(caster.get("warpc_id", caster.get("id", -1))), skill_id)
	if not shape.is_empty():
		if skill_id == 242:
			shape = shape.duplicate()
			shape["faction"] = 1
		targets = _skill_effect_targets(caster, center, shape, false, skill_id)
	for unit in targets:
		if not bool(unit.get("alive", false)):
			continue
		var hp_damage := int(effect.get("hp_damage", 0))
		if hp_damage > 0:
			var resolved := BattleRules.dice_damage(caster, unit, hp_damage, _rng)
			if int(BattleRules.reaction_profile(unit).group) == 10:
				_popup(unit, "抵抗", DIM_TEXT)
			else:
				var before := int(unit["hp"])
				if resolved < before:
					unit["hp"] = BattleRules._signed_word(before - resolved)
					_rewards.hit_exp(caster, unit, resolved)
					# 4458B0 only accumulates signed WORD result markers greater than 1000.
					var marker := BattleRules._signed_word(resolved + 1000)
					var slot := units.find(unit)
					if marker > 1000 and slot >= 0:
						received[slot] = BattleRules._signed_word(received[slot] + marker - 1000)
					if BattleRules.has_status(unit, 26) and status_queue.size() < 32:
						_rng.randi_range(0, 32)
						_rng.randi_range(0, 24)
						status_queue.append({"unit": unit, "cure": 1 << 26})
				else:
					unit["hp"] = 0
					unit["_hp_before_death"] = before
					_rewards.accumulate_enemy_reward(unit, caster, _rng)
					killed.append(unit)
				_popup_damage(unit, resolved, {})
				_flash_unit(unit, Color(1, 0.4, 0.35))
	# 4400DC completes all damage before the HP, MP and status passes.
	for unit: Dictionary in targets:
		var hp_restore := int(effect.get("hp_restore", 0))
		if hp_restore > 0:
			var amount := _weather_heal_amount(BattleRules.kon_resource_amount(hp_restore, int(unit["max_hp"])))
			var before := int(unit["hp"])
			if before < int(unit["max_hp"]):
				unit["hp"] = mini(int(unit["max_hp"]), before + amount)
			if int(unit["hp"]) > before:
				var restored := int(unit["hp"]) - before
				_popup(unit, "+%d" % restored, GREEN)
				_rewards.restore_exp(caster, amount)
			_share_resource_restore(unit, "hp", amount)
	for unit: Dictionary in targets:
		var mp_restore := int(effect.get("mp_restore", 0))
		if mp_restore > 0:
			var amount := BattleRules.kon_resource_amount(mp_restore, int(unit["max_mp"]))
			var before := int(unit["mp"])
			if before < int(unit["max_mp"]):
				unit["mp"] = mini(int(unit["max_mp"]), before + amount)
			if int(unit["mp"]) > before:
				var restored := int(unit["mp"]) - before
				_popup(unit, "+%d 内力" % restored, BLUE)
				_rewards.restore_exp(caster, amount)
			_share_resource_restore(unit, "mp", amount)
	for unit: Dictionary in targets:
		var status_bits := int(effect.get("status_lo", 0)) | (int(effect.get("status_hi", 0)) << 16)
		if status_bits != 0 and status_queue.size() < 32:
			_rng.randi_range(0, 32)
			_rng.randi_range(0, 24)
			status_queue.append({"unit": unit, "bits": status_bits})
	for entry in status_queue:
		var unit: Dictionary = entry.unit
		var applied := BattleRules.apply_skill_status(unit, int(entry.get("bits", 0)), _rng, units.find(caster))
		if applied != 0:
			_popup(unit, BattleRules.status_label(applied), Color(0.78, 0.55, 0.95))
		if int(entry.get("cure", 0)) != 0 and not BattleRules.has_status(unit, 29):
			BattleRules.remove_status(unit, int(entry.cure))
	for unit: Dictionary in killed:
		_remove_unit(unit)
	# 4458B0 returns when this action killed every effect target, even with other enemies alive.
	if (not killed.is_empty() and killed.size() >= targets.size()) or _battle_finished():
		return false
	_apply_dice_reactions(caster, received)
	return not _battle_finished()

## 4400DC shares the theoretical restoration with the four adjacent allies, without recursion or XP.
func _share_resource_restore(unit: Dictionary, resource: String, amount: int) -> void:
	if int(BattleRules.reaction_profile(unit).group) != 9:
		return
	var shared := amount * (BattleRules.first_passive_slot(unit) * 15 - 4885) / 100
	if shared <= 0:
		return
	var faction := int(unit.get("battle_faction", 100 if bool(unit.get("ally", false)) else 0))
	var own_side := ((faction + 128) & 0xff) - 128 >= 10
	var maximum := "max_" + resource
	for neighbor: Dictionary in units:
		if not bool(neighbor.get("alive", false)) or _grid_dist(unit["cell"], neighbor["cell"]) != 1:
			continue
		faction = int(neighbor.get("battle_faction", 100 if bool(neighbor.get("ally", false)) else 0))
		var other_side := ((faction + 128) & 0xff) - 128 >= 10
		var before := int(neighbor[resource])
		if own_side != other_side or before >= int(neighbor[maximum]):
			continue
		neighbor[resource] = mini(int(neighbor[maximum]), before + shared)
		var restored := int(neighbor[resource]) - before
		_popup(neighbor, "+%d%s" % [restored, " 内力" if resource == "mp" else ""], BLUE if resource == "mp" else GREEN)

## 4458B0 traverses the active roster after public effects and death cleanup.
func _apply_dice_reactions(caster: Dictionary, received: Array[int]) -> void:
	for slot in units.size():
		var unit: Dictionary = units[slot]
		if not bool(unit.get("alive", false)) or received[slot] == 0:
			continue
		var reaction := BattleRules.reaction_profile(unit)
		if _rng.randi_range(0, 99) >= int(reaction.chance):
			continue
		match int(reaction.group):
			3:
				var damage := received[slot] / 2
				var before := int(caster["hp"])
				caster["hp"] = BattleRules._signed_word(before - damage) if damage < before else 0
				_popup(caster, "反弹 -%d" % damage, RED)
				_flash_unit(caster, Color(1, 0.4, 0.35))
				if int(caster["hp"]) == 0:
					_remove_unit(caster)
					return
			5:
				unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) - int(unit["spd"]))
				_popup(unit, "时序+", Color(0.75, 0.95, 0.7))
			6:
				_rewards.damage_compensation(unit, battle_id)
			8:
				var applied := BattleRules.apply_skill_status(caster, 1 << 28, _rng, slot, -1, 100)
				if applied != 0:
					_popup(caster, BattleRules.status_label(applied), Color(0.78, 0.55, 0.95))

## 原版 4434BC 在进入 TKAct 帧循环前先调用 4400DC；这里同步完成一次技能事务，
## 视觉浮字/闪烁再由同一动作的事件帧队列触发，避免重复结算或改变 RNG 顺序。
func _resolve_skill_effects(caster: Dictionary, target: Dictionary, skill: Dictionary, action: Dictionary, action_events: Array) -> void:
	var targets: Array = []
	var dragon_damaged: Array = []
	var status_queue: Array = []
	var skill_attack_context := caster.duplicate(false)
	skill_attack_context["attack_count_override"] = 1
	var shape: Dictionary = skill.get("shape", {})
	if bool(skill.get("aoe", false)) and not bool(shape.get("whole_field", false)) and int(shape.get("aoe_radius", 0)) <= 0:
		if bool(skill.get("heal", false)):
			targets = _side_of_caster(caster, true)
		else:
			targets = _side_of_caster(caster, false)
	else:
		targets = _skill_effect_targets(caster, target, shape, bool(skill.get("heal", false)), int(skill.get("id", -1)))
	for unit in targets:
		if bool(skill.get("heal", false)):
			var amount := BattleRules.kon_resource_amount(int(shape.get("hp_restore", 0)), int(unit["max_hp"]))
			if shape.is_empty():
				amount = 30 + int(caster["level"]) * 4 + int(caster["atk"]) / 2
			amount = _weather_heal_amount(amount)
			var before := int(unit["hp"])
			if before < int(unit["max_hp"]):
				unit["hp"] = mini(int(unit["max_hp"]), before + amount)
			if int(unit["hp"]) > before:
				_queue_popup_event(action_events, action, unit, "+%d" % (int(unit["hp"]) - before), GREEN)
				if not caster.get("character", {}).is_empty():
					_rewards.restore_exp(caster, amount)
			if int(shape.get("hp_restore", 0)) != 0 or shape.is_empty():
				_share_resource_restore(unit, "hp", amount)
			var mp_amount := BattleRules.kon_resource_amount(int(shape.get("mp_restore", 0)), int(unit["max_mp"]))
			if mp_amount > 0:
				var before_mp := int(unit["mp"])
				if before_mp < int(unit["max_mp"]):
					unit["mp"] = mini(int(unit["max_mp"]), before_mp + mp_amount)
				if int(unit["mp"]) > before_mp:
					_queue_popup_event(action_events, action, unit, "+%d 内力" % (int(unit["mp"]) - before_mp), BLUE)
					if not caster.get("character", {}).is_empty():
						_rewards.restore_exp(caster, mp_amount)
				_share_resource_restore(unit, "mp", mp_amount)
		else:
			var skill_level := 1
			if not caster.get("character", {}).is_empty():
				skill_level = GameState.skill_level(int(caster["id"]), int(skill.get("id", -1)))
			var skill_id := int(skill.get("id", -1))
			var rainbow_effect := skill_id >= 101 and skill_id <= 106 and int(skill.get("atk_type", 0)) == 0 and int(shape.get("hp_damage", 0)) == -1 and int(shape.get("exec_flags", -1)) == (0 if skill_id == 106 else 4)
			var hp_damage := int(shape.get("hp_damage", 0))
			var physical_percentage_effect := int(skill.get("atk_type", 0)) == 0 \
				and hp_damage > 1000 and hp_damage <= 2000 \
				and (int(shape.get("exec_flags", 0)) & 4) != 0
			var precise_shot_effect := skill_id == 76 \
				and int(shape.get("hp_damage", 0)) == -1 \
				and int(shape.get("exec_flags", 0)) == 0
			var tenglong_effect := skill_id == 118 and int(skill.get("atk_type", 0)) == 1 \
				and (hp_damage == -1 or (hp_damage > 0 and hp_damage <= 1000)) \
				and int(shape.get("exec_flags", 0)) == 0
			var original_physical_effect := (
				physical_percentage_effect or rainbow_effect or precise_shot_effect or tenglong_effect
				or (skill_id == 70 and hp_damage in [20, 1005] and int(shape.get("exec_flags", 0)) == 0)
				or (skill_id == 50 and hp_damage == 2050 and int(shape.get("exec_flags", 0)) == 4)
				or (skill_id == 112 and hp_damage == 2130 and int(shape.get("exec_flags", 0)) == 0)
			)
			var is_damaging := int(shape.get("hp_damage", 0)) != 0
			var multiplier := (1.55 + float(caster["atk"]) / 600.0) * (1.0 + 0.08 * float(skill_level - 1))
			multiplier *= BattleRules.skill_scale(skill_id)
			var flat_bonus := BattleRules.skill_flat_damage(caster, unit, skill_id)
			var kon_multiplier := BattleRules.kon_hp_damage_multiplier(int(shape.get("hp_damage", 0)), caster, unit, skill_id)
			# 多段技能：`local_3e` 是**独立命中判定次数**，不是伤害倍数。
			#
			# 实机实测（2026-11-16）：
			#   突击(48) local_3e=1 → 伤害 49（击杀 u7）
			#   连击(50) local_3e=2 → 伤害 50 / 53（打 u2 / u3）
			# 单段与两段几乎相同，**不是两倍**。
			#
			# 原因在 `4458B0`：`9D7006` 只在 `0x9537D6` 非零时才累加，
			# 而该标志由 `9D6C30` 驱动、`9D6C30` 又被 `9DFA93` 表相乘
			# （`434C0C:19`）。普通技能该表项为 0，累积关闭。
			#
			# 所以循环里**每段都跑一次独立的命中/闪避判定**（可各自触发状态），
			# 但**只有最后一段的伤害落地**。
			var extra_hits := int(BattleRules.SKILL_EXTRA_HITS.get(skill_id, 1)) if is_damaging else 0
			if extra_hits > 1:
				action["damage_segments"] = extra_hits
			var pending_damage := 0
			var pending_hit := false
			var pending_reflect := false
			for hit_index in extra_hits:
				if not bool(unit["alive"]):
					break
				var damage: int
				if tenglong_effect:
					damage = BattleRules.tenglong_damage(skill_attack_context, unit, 3000 if hp_damage == -1 else hp_damage, _rng)
				elif rainbow_effect:
					damage = BattleRules.rainbow_damage(skill_attack_context, unit, skill_id, _weapon_attack(caster), int(shape.get("accuracy", 0)), int(shape.get("range", 0)), _rng, _weather_hit_bonus())
				elif skill_id == 70 and int(shape.get("hp_damage", 0)) in [20, 1005] and int(shape.get("exec_flags", 0)) == 0:
					damage = BattleRules.rocket_damage(skill_attack_context, unit, int(shape["hp_damage"]), _rng)
				elif physical_percentage_effect:
					damage = BattleRules.physical_percentage_damage(skill_attack_context, unit, hp_damage, int(shape.get("accuracy", 0)), int(shape.get("range", 0)), _rng, _weather_hit_bonus())
				elif skill_id == 50 and int(shape.get("hp_damage", 0)) == 2050 and int(shape.get("exec_flags", 0)) == 4:
					damage = BattleRules.combo_damage(skill_attack_context, unit, int(shape.get("accuracy", 0)), int(shape.get("range", 0)), _rng, _weather_hit_bonus())
				elif skill_id == 112 and int(shape.get("hp_damage", 0)) == 2130 and int(shape.get("exec_flags", 0)) == 0:
					damage = BattleRules.dragon_charge_damage(skill_attack_context, unit, _rng)
				elif precise_shot_effect:
					damage = BattleRules.precise_shot_damage(skill_attack_context, unit, _rng)
				else:
					damage = BattleRules.roll_damage(skill_attack_context, unit,
						multiplier * kon_multiplier, _rng, _weather_hit_bonus(),
						int(shape.get("exec_flags", 0)), int(shape.get("accuracy", 0)),
						int(shape.get("range", 0)), int(skill.get("attack_power_bonus", 0)))
				if damage >= 0:
					if not (skill_id == 50 and original_physical_effect):
						damage += flat_bonus
					if int(skill.get("atk_type", 0)) >= 10:
						damage = BattleRules.reduce_magic_damage(unit, damage)
				# 环境天气乘区（非原版扩展）：只乘最终伤害，不参与原版公式。
				var env_scale := _weather_damage_scale(skill_id)
				if damage > 0 and not is_equal_approx(env_scale, 1.0):
					damage = maxi(1, int(round(float(damage) * env_scale)))
				if damage < 0:
					if damage == -2 and int(BattleRules.reaction_profile(unit).group) == 10:
						_queue_popup_event(action_events, action, unit, "抵抗", DIM_TEXT)
					elif damage == -1 and hit_index == 0:
						_queue_popup_event(action_events, action, unit, "MISS", DIM_TEXT)
				else:
					var reflect_chance := 0 if original_physical_effect else BattleRules.passive_chance(unit, "spell_reflect")
					if reflect_chance > 0 and _rng.randi_range(1, 100) <= reflect_chance:
						_queue_popup_event(action_events, action, unit, "反弹", Color(0.75, 0.85, 1.0))
						_log_battle("  %s 将法术反弹" % String(unit["name"]))
						pending_damage = damage
						pending_hit = true
						pending_reflect = true
					else:
						# 每段覆盖前一段（不累积），与 `9D7006` 覆盖语义一致。
						pending_damage = damage
						pending_hit = true
						pending_reflect = false
						if skill_id == 112 and original_physical_effect and damage > 0:
							dragon_damaged.append(unit)
			# 循环外统一结算一次：多段只落地最后一段的伤害。
			if pending_hit and pending_damage >= 0:
				if pending_reflect:
					# **原版 `4458B0:441-450`：法术反弹只返回一半伤害**
					#   `iVar10 = (short)(&DAT_009d7006)[sVar8] >> 1;`
					#   施法者 HP -= iVar10（不足则归零并记一次击杀）
					# 全额反射是错的 —— 实测反编译明确有 `>> 1`。
					_apply_damage(caster, pending_damage / 2, unit, action, false, action_events)
				else:
					_apply_damage(unit, pending_damage, caster, action, false, action_events, original_physical_effect)
		# 4429E8 adds the TKKon timing word to each effect target's queue.
		var timing_mod := int(shape.get("timing_mod", 0))
		if timing_mod != 0:
			unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) + timing_mod)
		# 状态掩码来自 TKKon 的 inflict/remove 字段（GameSkillCatalog 合成为
		# shape.inflict / shape.cure 两个 32 位值）。
		# 旧代码取的是 `skill.status`，而 TKSkill **没有 status 字段**，
		# 恒为 0 —— 导致所有技能的状态施加全部丢失。
		# 例：B04 实测 TKKon#42(skill103) inflict=0x4 → 昏眩，
		#     TKKon#44(skill105) inflict=0x3 → 破兵+碎甲，都会被这条静默吞掉。
		var bits := int(shape.get("inflict", 0))
		var cure := int(shape.get("cure", 0))
		var mask_sum := BattleRules._signed_word(bits & 0xffff) + BattleRules._signed_word((bits >> 16) & 0xffff) + BattleRules._signed_word(cure & 0xffff) + BattleRules._signed_word((cure >> 16) & 0xffff)
		if mask_sum != 0 and status_queue.size() < 32:
			_rng.randi_range(0, 32)
			_rng.randi_range(0, 24)
			status_queue.append({"unit": unit, "bits": bits, "cure": cure})
	for entry in status_queue:
		var unit: Dictionary = entry.unit
		var applied := BattleRules.apply_skill_status(unit, int(entry.bits), _rng, units.find(caster), int(skill.get("item_id", -1)))
		if applied != 0:
			_queue_popup_event(action_events, action, unit, BattleRules.status_label(applied), Color(0.78, 0.55, 0.95))
		if int(entry.cure) != 0 and not BattleRules.has_status(unit, 29):
			BattleRules.remove_status(unit, int(entry.cure))
			_queue_popup_event(action_events, action, unit, "解除", Color(0.6, 0.9, 1.0))
	var skill_id := int(skill.get("id", -1))
	# 4458B0:53 在扣完内力后，若本次技能是修罗刀(136)，施术者额外失去 50 点
	# 当前生命；原版此处不设下限，随后统一把负值钳到 0。TKT 9237 说明
	# 「损伤自身50点生命值」与此一致。
	if skill_id == 136 and not _battle_finished():
		var caster_hp := int(caster["hp"]) - 50
		caster["hp"] = maxi(0, caster_hp)
		_popup(caster, "-50", RED)
		_log_battle("  修罗刀自损 50，施术者剩余 %d" % int(caster["hp"]))
	# 4458B0 clears slots after 4434BC, retaining their effects for the current hit.
	if skill_id == 140 and not _battle_finished() \
			and targets.any(func(unit: Dictionary) -> bool: return bool(unit.get("alive", false))):
		for unit in targets:
			_clear_battle_passive_slots(unit)
	# 4458B0 applies the shift to surviving active units with recorded damage.
	if skill_id == 112:
		for unit: Dictionary in dragon_damaged:
			if bool(unit["alive"]):
				unit["next_time"] = BattleRules._signed_word(int(unit["next_time"]) + 260 - int(unit["spd"]))
	if skill_id == 194 or skill_id == 195:
		var flag := 0x100 if skill_id == 194 else 0x200
		for unit in targets:
			unit["battle_flags"] = int(unit.get("battle_flags", 0)) | flag
	hint_label.text = "施展「%s」" % String(skill.get("name", ""))
	_show_action_name(String(skill.get("name", "")))

## 原版 sub_43D8B0：效果区 = 目标格向四周按 aoe_radius 扩散的菱形，
## 并受 target_filter 的格子类型/阵营过滤；radius<0 表示全场。
func _skill_effect_targets(caster: Dictionary, center: Dictionary, shape: Dictionary, heal: bool, skill_id: int = -1) -> Array:
	# 被动 330 国士无双：装备者被敌人「指令技能」（type=0）指定为目标时，
	# 该技能对其自动失效 —— 从效果目标表里剔除。
	# 技能类型定义见 `item_skill_shop_condition_data.md`：0=指令/母技能。
	var computed := _compute_skill_effect_targets(caster, center, shape, heal, skill_id)
	if skill_id > 0 and int(GameData.skill(skill_id).get("type", -1)) == 0:
		var filtered: Array = []
		for unit: Dictionary in computed:
			if BattleRules.has_passive(unit, "nullify_command"):
				_popup(unit, "无效", Color(0.7, 0.9, 0.8))
				_log_battle("  国士无双：%s 免疫指令技能" % String(unit["name"]))
				continue
			filtered.append(unit)
		return filtered
	return computed

func _compute_skill_effect_targets(
		caster: Dictionary, center: Dictionary, shape: Dictionary, heal: bool,
		skill_id: int = -1) -> Array:
	return BattleRules.skill_effect_targets(caster, center, shape, heal, units, _effect_terrain, skill_id)

func _skill_shape_for(skill_id: int) -> Dictionary:
	if not bool(active["ally"]):
		return {}
	return GameData.skill_kon_shape(int(active["id"]), skill_id)

## 解出本次出手使用的 TKAct 动作（普攻 = WarPC[525] → TKKon → TKAct；
## 技能 = WarPC[273+id]）。返回深拷贝，调用方可以自由写入运行时字段。
## 普攻路径直接用 TKKon 记录构造 action，必须把 exec_flags 一起带上，
## 否则 _render_action_frame 的 Awt 抑制位永远读不到值（见该函数注释）。
func _prepare_attack_action(attacker: Dictionary, skill_id: int = -1) -> Dictionary:
	var action: Dictionary = {}
	if skill_id >= 0:
		var character_id := int(attacker.get("warpc_id", attacker["id"]))
		var skill_kon := GameData.skill_kon(character_id, skill_id)
		if int(skill_kon.get("tkact_id", -1)) < 0:
			# Skills with no dedicated TKAct inherit the live weapon attack.
			# The catalog's WarPC lookup has the default protagonist weapon only.
			action = _prepare_attack_action(attacker)
		else:
			action = GameData.skill_anim(character_id, skill_id)
	else:
		var kon_index := _attack_kon_index(attacker)
		if kon_index >= 0 and kon_index < GameData.tkkon_records.size():
			var kon_record: Dictionary = GameData.tkkon_records[kon_index]
			var tkact_id := int(kon_record.get("tkact_id", -1))
			action = GameData.tkact_action(tkact_id)
			if not action.is_empty():
				action["exec_flags"] = int(kon_record.get("exec_flags", 0))
	if not action.is_empty():
		# GameData 返回的是数据目录中的字典，运行时字段必须写入深拷贝，
		# 否则同一个 TKAct 被下一次出手复用时会残留位移状态。
		action = action.duplicate(true)
	return action

func _play_attack_anim(
		attacker: Dictionary,
		target: Dictionary,
		skill_id: int = -1,
		on_started: Callable = Callable(),
		action_events: Array = [],
		action_override: Dictionary = {}
	) -> Dictionary:
	var generation := _battle_generation
	# 原版 sub_449F84：出手前按 target-current 的 delta 定朝向；同格（治疗自己等）保持原朝向。
	_face_unit(attacker, _facing_toward(attacker["cell"], target["cell"]))
	# 被攻击者在出手瞬间就转向攻击者，而不是等受伤动画播完才转。
	var target_node: Node2D = target.get("node")
	if is_instance_valid(target_node):
		_face_unit(target, _facing_toward(target["cell"], attacker["cell"]))
	# 调用方可以预先把 action 解出来（普攻需要在起手前拿到事件帧来安排命中时点），
	# 但运行时字段仍要写进深拷贝，避免复用数据目录里的同一份 TKAct。
	var action: Dictionary = _prepare_attack_action(attacker, skill_id) \
		if action_override.is_empty() else action_override.duplicate(true)
	var duration := 0.0
	if not action.is_empty():
		var total_frames := _action_total_frames(action)
		action["runtime_total_frames"] = total_frames
		var target_position := target_node.position if is_instance_valid(target_node) else cell_to_px(target["cell"].x, target["cell"].y)
		action["move_mode1_delta"] = target_position - attacker["node"].position
		# type3「Af 延迟/受击段」在 4434BC 里始终锚目标格，type2 锚施术者；
		# 两种动作（普攻/技能）都要把「目标−施术者」交给渲染层，由它只给 type3 使用。
		action["effect_anchor_delta"] = target_position - attacker["node"].position
		duration = _action_frame_times(action)[-1] / 1000.0
		attacker["action_active"] = true
		attacker["action_record"] = action
		attacker["action_frame"] = 0
		_render_action_frame(attacker)
		if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
			print("[battle] action anim ", attacker["name"], " tkact=", int(action.get("tkact", -1)), " layers=", action.get("layers", []).size(), " frames=", total_frames)
	else:
		# 没有 TKAct 时不再把 Aa 当基图播（那会让没有身体动画的动作也换掉待机帧）。
		# 按 action 语义：空动作 = 本次没有身体动画，保留 Awt 待机帧，
		# 只把 duration 给出去让特效/飘字照常推进。
		duration = clampf(4.0 * 0.065, 0.18, 0.65)
	_play_anim_sounds(attacker, duration, skill_id,
		int(action.get("total_frames", 0)) if not action.is_empty() else 0, action)
	if is_instance_valid(target_node):
		_set_unit_frame(target, true)
	if on_started.is_valid():
		on_started.call(action)
	_fire_action_events(action_events, 0)
	if not action.is_empty():
		var total := _action_total_frames(action)
		var frame_times := _action_frame_times(action)
		var start_ms := _action_clock
		for frame_index in range(1, total):
			var deadline := start_ms + frame_times[frame_index]
			var stall := 0
			while _action_clock < deadline and stall < 600:
				await get_tree().process_frame
				stall += 1
				if generation != _battle_generation:
					return action
				if not bool(attacker.get("alive", false)):
					break
			if not bool(attacker.get("alive", false)):
				break
			_tick_hit_flash()
			attacker["action_frame"] = frame_index
			_render_action_frame(attacker)
			_fire_action_events(action_events, frame_index)
		var flush_deadline := start_ms + frame_times[total]
		var flush_stall := 0
		while _action_clock < flush_deadline and flush_stall < 600:
			await get_tree().process_frame
			flush_stall += 1
			if generation != _battle_generation:
				return action
			if not bool(attacker.get("alive", false)):
				break
		if generation != _battle_generation:
			return action
		_fire_action_events(action_events, total, true)
		attacker["action_active"] = false
		attacker["action_record"] = {}
		attacker["action_frame"] = 0
		attacker["node"].clear_action_visuals()
		_set_anim(attacker, "idle")
	else:
		await _delay(duration)
		if generation != _battle_generation:
			return action
		_fire_action_events(action_events, 1, true)
		_set_anim(attacker, "idle")
	return action

func _queue_popup_event(
		action_events: Array,
		action: Dictionary,
		unit: Dictionary,
		text: String,
		color: Color,
		allow_dead: bool = false,
		frame_hint: int = -1
	) -> void:
	var event_frames := GameData.action_event_frames(action)
	var trigger_frame := 0
	if frame_hint >= 0:
		trigger_frame = frame_hint
	elif not event_frames.is_empty():
		trigger_frame = int(event_frames[action_events.size() % event_frames.size()])
	action_events.append({
		"trigger_frame": trigger_frame,
		"unit": unit,
		"text": text,
		"color": color,
		"allow_dead": allow_dead,
		"fired": false,
	})

func _fire_action_events(action_events: Array, frame: int, flush: bool = false) -> void:
	# 事件回调可能继续往队列里追加分段飘字，遍历快照避免边迭代边扩容。
	for event in action_events.duplicate():
		if bool(event.get("fired", false)):
			continue
		if not flush and int(event.get("trigger_frame", 0)) > frame:
			continue
		event["fired"] = true
		var callback: Variant = event.get("callable", null)
		if callback is Callable and (callback as Callable).is_valid():
			# 命中结算（掉血/闪烁/击破）必须发生在动作的命中帧，而不是整套动作播完之后。
			(callback as Callable).call()
			continue
		_popup(
			event.get("unit", {}),
			String(event.get("text", "")),
			event.get("color", Color.WHITE),
			0.0,
			bool(event.get("allow_dead", false))
		)

## 原版 TKAct 末尾事件队列：按触发帧播放 SWS 战斗音效（敌我皆播放）。
func _play_anim_sounds(attacker: Dictionary, duration: float, skill_id: int = -1,
		frame_count: int = 0, action: Dictionary = {}) -> void:
	var events: Array = []
	if skill_id >= 0:
		events = GameData.skill_sound_events(int(attacker["id"]), skill_id)
	elif not action.is_empty():
		events = GameData.skill_catalog.tkact_sound_events(int(action.get("tkact", -1)))
	if events.is_empty():
		events = GameData.attack_sound_events(int(attacker["id"]))
	if events.is_empty():
		return
	var timeline := maxi(1, frame_count)
	var frame_times := _action_frame_times(action) if not action.is_empty() else []
	for event in events:
		var delay_time := duration * clampf(float(event["frame"]) / float(timeline), 0.0, 1.0)
		if not frame_times.is_empty():
			delay_time = float(frame_times[clampi(int(event["frame"]), 0, frame_times.size() - 1)]) / 1000.0
		_play_sfx_delayed(int(event["sound"]), delay_time)

func _play_sfx_delayed(sound_id: int, delay_seconds: float) -> void:
	if delay_seconds <= 0.0:
		Audio.play_sfx(sound_id)
		return
	var timer := get_tree().create_timer(delay_seconds)
	timer.timeout.connect(func(): Audio.play_sfx(sound_id))

func _attack(attacker: Dictionary, target: Dictionary) -> void:
	var generation := _battle_generation
	_log_battle("%s 攻击 %s" % [String(attacker["name"]), String(target["name"])])
	_show_action_name("攻 擊")
	# 被动 314 先发制人：被近身攻击前抢攻一次（反应组 4）。
	if (BattleRules.has_passive(target, "first_strike")
			or (bool(target.get("is_pet", false)) and bool(target.get("first_strike", false)))) \
			and _grid_dist(attacker["cell"], target["cell"]) \
				<= BattleRules.passive_value(target, "first_strike", "range", 6):
		var preempt := _roll_attack_damage(target, attacker, 0.8, -1, 1)
		if preempt > 0:
			_popup(target, "先发制人", Color(1.0, 0.9, 0.55))
			_log_battle("  %s 先发制人" % String(target["name"]))
			await _play_reaction_attack(target, attacker, preempt, generation)
			if generation != _battle_generation:
				return
			if not bool(attacker["alive"]):
				return
	# 原版普攻的伤害在**动作的命中帧**结算并刷出飘字（434BC/43D53C），
	# 不是整套动作播完后再统一结算。先把 action 解出来拿到 TKAct 事件帧
	# （param16[4..11]），再把「掉血 + 飘字」挂到命中帧上，由
	# _fire_action_events 在那一拍执行。动画播放期间不消耗 a2c6a8 随机流，
	# 所以提前掷骰与原版随机顺序一致。
	var action: Dictionary = _prepare_attack_action(attacker)
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1" and not action.is_empty():
		var layer_brief: Array = []
		for layer: Dictionary in action.get("layers", []):
			layer_brief.append("t%d/d%d/f%d-%d" % [int(layer.get("type", 0)),
				int(layer.get("start_delay", 0)), int(layer.get("first_frame", 0)),
				int(layer.get("last_frame", 0))])
		print("[battle] normal attack kon=", _attack_kon_index(attacker),
			" tkact=", int(action.get("tkact", -1)), " layers=", layer_brief,
			" events=", GameData.action_event_frames(action))
	var event_frames: Array = GameData.action_event_frames(action)
	var distance := _grid_dist(attacker["cell"], target["cell"])
	var hits := maxi(1, BattleRules.attack_count(attacker))
	if hits > 1:
		_popup(attacker, "%d 连击" % hits, Color(1.0, 0.86, 0.5))
		_log_battle("  %d 连击" % hits)
	for hit_index in hits:
		if not bool(attacker["alive"]) or not bool(target["alive"]):
			break
		var damage := _roll_attack_damage(attacker, target)
		var trigger := _hit_trigger_frame(event_frames, 0)
		var events: Array = []
		if damage < 0:
			_queue_popup_event(events, action, target, "MISS", DIM_TEXT, false, trigger)
			_log_battle("  %s 闪避了攻击" % String(target["name"]))
			if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
				print("[battle] ", attacker["name"], " -> ", target["name"], " MISS")
		else:
			events.append({
				"trigger_frame": trigger,
				"callable": _make_hit_callback(target, damage, attacker, action, events),
				"fired": false,
			})
			_log_battle("  %s 受到 %d 点伤害" % [String(target["name"]), damage])
		await _play_attack_anim(attacker, target, -1, Callable(), events, action)
		if generation != _battle_generation:
			return
		if damage < 0 or not bool(attacker["alive"]) or not bool(target["alive"]):
			continue
		var charm := BattleRules.passive_chance(target, "charm_attacker")
		if charm > 0 and bool(attacker["alive"]) and _rng.randi_range(1, 100) <= charm:
			BattleRules.add_original_status(attacker, 1 << 28)
			_popup(attacker, "迷恋", Color(0.9, 0.7, 1.0))
			_log_battle("  国色天香：%s 陷入迷恋" % String(attacker["name"]))
		if bool(target["alive"]) and not _can_start_death_match(attacker, target) \
				and _grid_dist(attacker["cell"], target["cell"]) <= 1:
			var chance := BattleRules.passive_chance(target, "melee_counter")
			if chance > 0 and _rng.randi_range(1, 100) <= chance:
				var counter := _roll_attack_damage(target, attacker, 0.8, -1, 1)
				if counter > 0:
					_popup(target, "反击", Color(1.0, 0.85, 0.4))
					_log_battle("  %s 近战反击" % String(target["name"]))
					await _play_reaction_attack(target, attacker, counter, generation)
					if generation != _battle_generation:
						return
		elif distance > 1 and bool(target["alive"]):
			# 被动 307/308 远程反击（反应组 2）：每次命中后结算，
			# 并等反击动作完成后再进入下一次连击。
			var ranged_chance := BattleRules.passive_chance(target, "ranged_counter")
			if ranged_chance > 0 and _rng.randi_range(1, 100) <= ranged_chance:
				var shot := _roll_attack_damage(target, attacker, 0.8, -1, 1)
				if shot > 0:
					_popup(target, "远程反击", Color(1.0, 0.85, 0.4))
					_log_battle("  %s 远程反击" % String(target["name"]))
					await _play_reaction_attack(target, attacker, shot, generation)
					if generation != _battle_generation:
						return
		if hit_index + 1 < hits and bool(attacker["alive"]) and bool(target["alive"]):
			await _delay(0.12)
	if generation == _battle_generation and _can_start_death_match(attacker, target):
		await _death_match(attacker, target)

func _play_reaction_attack(attacker: Dictionary, target: Dictionary, damage: int,
		generation: int) -> void:
	var action := _prepare_attack_action(attacker)
	var trigger := _hit_trigger_frame(GameData.action_event_frames(action), 0)
	var events: Array = [{
		"trigger_frame": trigger,
		"callable": func() -> void:
			if generation == _battle_generation and bool(attacker.get("alive", false)) \
					and bool(target.get("alive", false)):
				_apply_damage(target, damage, attacker, action, true, []),
		"fired": false,
	}]
	await _play_attack_anim(attacker, target, -1, Callable(), events, action)

## 第 hit 段伤害落在哪个动作帧：优先取 TKAct 事件帧表，没有事件帧时落在起手帧。
func _hit_trigger_frame(event_frames: Array, hit: int) -> int:
	if event_frames.is_empty():
		return 0
	return int(event_frames[mini(hit, event_frames.size() - 1)])

## 生成「命中帧结算」回调：扣血 / 受击闪烁 / 击破判定 / 分段飘字。
## 分段规则与原版 4400DC 一致（split_action_damage），第一段在命中帧立刻显示，
## 其余分段按事件帧排队；HP 总量在命中帧一次扣除（原版也是一次结算）。
func _make_hit_callback(target: Dictionary, damage: int, attacker: Dictionary,
		action: Dictionary, events: Array) -> Callable:
	return func() -> void:
		if int(target.get("hp", 0)) <= 0:
			return
		# 原版 `sub_4400DC` 在命中帧把本次伤害的分段值**同批**连续送入
		# `sub_433F04`；队列序号参与 X 偏移，所以多段数字会横向递进错开，
		# 而不是各帧独立入队后全部叠在同一点。`_popup_damage` 已是同批入队。
		_apply_damage(target, damage, attacker, action, true, [])
		if bool(attacker.get("is_pet", false)) \
				and int(attacker.get("species_id", -1)) == 129 \
				and bool(target.get("alive", false)) \
				and _rng.randi_range(1, 100) <= 30:
			BattleRules.add_status(target, 1 << 1, 2)
			_popup(target, "碎甲", Color(0.9, 0.72, 0.48))

## 天变入口：152-157。全局天气是唯一事实源，施法动作内立即切换。
## 152/153/156 的状态效果**不在这里手写**：它们来自 TKKon 的 remove_status/inflict
## 字段（GameSkillCatalog.skill_kon_shape），由 _resolve_skill_effects 的统一
## status_queue 走 apply_skill_status/remove_status，目标过滤、免疫、概率、RNG
## 都沿用原规则。这里只处理「场地一次性动作」154 清陷阱；
## 154 的 40 点龙卷风与 157 的 200 点天雷仍由 TKKon 形状在通用伤害路径结算。
## 151 天變 不带天候编号（weather_state_for_skill 返回 0），保持不改天气。
func _apply_weather_skill(skill_id: int) -> void:
	var state := GameData.weather_state_for_skill(skill_id)
	if state <= 0:
		return
	hint_label.text = "天候改变"
	# 先切换全局天气：后续同一次动作里的伤害/状态结算读到的就是新天气。
	if Weather != null:
		Weather.force_weather(state)
	if skill_id == 154:
		_clear_all_traps()
		_log_battle("  風雲變清除全场陷阱")
	_refresh_weather_visual()

func _clear_all_traps() -> void:
	if _trap_cells.is_empty():
		return
	_trap_cells.clear()
	_redraw_board()

func _apply_damage(
		target: Dictionary,
		damage: int,
		attacker: Dictionary = {},
		action: Dictionary = {},
		emit_visual: bool = true,
		action_events: Array = [],
		respect_clear_immunity: bool = false
	) -> void:
	var hp_before := int(target["hp"])
	if bool(target.get("is_pet", false)) and bool(target.get("lethal_guard_once", false)) \
			and not bool(target.get("lethal_guard_used", false)) and damage >= hp_before:
		damage = maxi(0, hp_before - 1)
		target["lethal_guard_used"] = true
		_popup(target, "灵甲护命", Color(0.75, 0.9, 1.0))
	target["hp"] = maxi(0, int(target["hp"]) - damage)
	if emit_visual:
		_popup_damage(target, damage, action)
	else:
		_queue_damage_events(action_events, action, target, damage)
	_flash_unit(target, Color(1, 0.4, 0.35))
	# 沈睡：受伤害即解除
	if BattleRules.has_status(target, 26) and (not respect_clear_immunity or not BattleRules.has_status(target, 29)):
		BattleRules.remove_status(target, 1 << 26)
	# 被动 316 时序回馈：受伤时按几率获得额外行动时序
	var timing_chance := BattleRules.passive_chance(target, "timing_gain")
	if damage > 0 and int(target["hp"]) > 0 and timing_chance > 0 and _rng.randi_range(1, 100) <= timing_chance:
		target["next_time"] = BattleRules._signed_word(int(target["next_time"]) - int(target["spd"]))
		_popup(target, "时序+", Color(0.75, 0.95, 0.7))
	if int(target["hp"]) <= 0:
		target["_hp_before_death"] = hp_before
		_kill_unit(target, attacker)
	elif not attacker.is_empty():
		_rewards.hit_exp(attacker, target, damage)

## 事件帧分段只影响飘字数量；HP、状态、击杀和奖励仍由上面的单次结算完成。
## 伤害是在动作结束后的既有结算点确定，避免预滚动改变原版 RNG 顺序；
## 后续再把同一事件表接到受击/状态动作的逐帧时序。
func _popup_damage(target: Dictionary, damage: int, action: Dictionary) -> void:
	var segment_count := maxi(int(action.get("damage_segments", 1)), GameData.action_event_frames(action).size())
	var parts: Array = GameData.split_action_damage(damage, segment_count)
	# 分段值全部走原版飘字队列：同一次结算内连续入队，
	# 队列序号参与 X 偏移（0x433DD0 `ADD AX,word ptr [EBP-0x4]`）自然错开，
	# 不再需要旧实现 `-16*index` 的竖向硬错位。
	for index in parts.size():
		_popup(target, "-%d" % int(parts[index]), RED)

func _queue_damage_events(action_events: Array, action: Dictionary, target: Dictionary, damage: int) -> void:
	var event_frames := GameData.action_event_frames(action)
	var segment_count := maxi(int(action.get("damage_segments", 1)), event_frames.size())
	var parts: Array = GameData.split_action_damage(damage, segment_count)
	# 原版 4400DC 在一次结算里连续入队所有分段（0x441CBE~0x441D48 的循环），
	# 队列序号 0,1,2… 直接加到 X 上（433DD0 `ADD AX,[EBP-4]`），形成横向递进；
	# 不是每个事件帧各自入队、各自由序号 0 开始。这里把同一批 parts 全部挂在
	# **命中帧**（事件帧表第一项）上，由 _fire_action_events 依次入队。
	var trigger := int(event_frames[0]) if not event_frames.is_empty() else 0
	for part in parts:
		_queue_popup_event(action_events, action, target, "-%d" % int(part), RED, true, trigger)

func _battle_finished() -> bool:
	return _negotiated_victory or _battle_outcome() != 0

func _battle_outcome() -> int:
	if _objective_result != 0:
		return _objective_result
	if _living_enemies().is_empty():
		return 1
	return 0 if _party_alive() else -1

func _party_alive() -> bool:
	for unit: Dictionary in units:
		if bool(unit["alive"]) and int(unit.get("battle_faction", 0)) == 100:
			return true
	return false

## 43C734: flag1 is any designated target; flag2 is the last target in its group.
func _record_objective_removal(unit: Dictionary) -> void:
	var flags := int(unit.get("battle_flags", 0))
	var same_side := bool(unit["ally"])
	var group_removed := (flags & 2) != 0
	if group_removed:
		for other: Dictionary in units:
			if bool(other["alive"]) and bool(other["ally"]) == same_side \
					and (int(other.get("battle_flags", 0)) & 2) != 0:
				group_removed = false
				break
	if same_side:
		if (flags & 1) != 0 or group_removed or not _party_alive():
			_objective_result = -1
	elif _objective_result == 0:
		if (flags & 1) != 0 or group_removed or _living_enemies().is_empty():
			_objective_result = 1

## 十八啦反噬（4458B0: skill243）：独立于公共伤害函数，不触发睡眠解除、时序回馈或命中奖励。
func _apply_eighteen_recoil(caster: Dictionary) -> void:
	if not bool(caster.get("alive", false)):
		return
	var hp := int(caster.get("hp", 0))
	if hp > 60:
		caster["hp"] = hp - 60
		_popup(caster, "-60", RED)
		_log_battle("  十八啦反噬 %s -60" % String(caster["name"]))
		return
	caster["hp"] = 0
	_popup(caster, "-%d" % hp, RED)
	_log_battle("  十八啦反噬击破 %s" % String(caster["name"]))
	_kill_unit(caster)

func _log_battle(text: String) -> void:
	_battle_log.append(text)
	if _battle_log.size() > 40:
		_battle_log.pop_front()

## 受击反馈：原版没有受击动作/帧块，而是在**当前 Awt 待机帧**上重复叠画。
## `004434bc.asm:00443f57-004440b8`：`9D6FC6[unit] > 0 且 != 10` 时
##   正常 1 次 + alpha=20 原位 1 次 + alpha=12 偏移 1 次 + alpha=0 反向偏移 1 次，
##   偏移量随 `h`（0..14，每帧 +1）以 `(8-h)/2`、`(8-h)/4` 递减，动作结束即停。
## `9D6FC6` 在每个动作开始时清零，伤害写 `damage+1000`、0 伤写 `2`、
## 特殊写 `0xFFFF`、**治疗写 10（不闪）**。
## 旧实现是 0.25 秒的整只 sprite 染色 tween：武器一起变红、治疗也闪、无抖动。
##
## 状态存在**单位字典自身**的 `_hit_flash` 字段上（不另建以 Dictionary 为键的表）：
## 用字典当键时，单位被 `_cleanup()` 释放后键仍留在表里，
## `_tick_hit_flash` 再去 `unit["node"] as BattleUnit` 就会
## 「Trying to cast a freed object」（story_pilot 实测刷屏）。存回单位字典后，
## 状态随单位本身一起消失。
func _flash_unit(unit: Dictionary, _color: Color = Color(1, 0.4, 0.35), heal: bool = false) -> void:
	if unit.is_empty():
		return
	if heal:
		# 原版治疗写 10（`9D6FC6 == 10`）→ 不闪。
		unit.erase("_hit_flash")
		unit.erase("_hit_ref")
		return
	# h 从 0 开始，幅度 (8-h)；h 到 8 之后幅度为 0（原版 h 上限 15，但
	# (8-h) 在 h>=8 时已无位移，再往后只是把同一帧叠画）。
	unit["_hit_flash"] = 15
	unit["_hit_ref"] = weakref(unit.get("node"))
	_apply_hit_flash(unit)

## 按当前 h 重画受击叠加层。h=0 时幅度最大。
## 单位节点用 WeakRef 持有：直接对 `unit["node"]` 做 is_instance_valid / 类型转换
## 在节点已被释放时会抛 "Trying to cast a freed object"，WeakRef.get_ref() 对
## 已释放对象安全返回 null。
func _hit_overlay_node(unit: Dictionary) -> BattleUnit:
	var ref = unit.get("_hit_ref")
	if ref == null:
		return null
	return ref.get_ref() as BattleUnit

func _apply_hit_flash(unit: Dictionary) -> void:
	var node := _hit_overlay_node(unit)
	if node == null or node.hit_overlay == null:
		unit.erase("_hit_flash")
		unit.erase("_hit_ref")
		return
	if not bool(unit.get("alive", true)):
		node.clear_hit_overlay()
		return
	var remaining := int(unit.get("_hit_flash", 0))
	if remaining <= 0:
		node.clear_hit_overlay()
		return
	var h := clampi(15 - remaining, 0, 15)
	# 三层叠画全部由 BattleUnit 按 h 计算（见 show_hit_overlay 的地址注释），
	# 这里只把当前待机帧与基础偏移交出去。
	var offset: Vector2 = node.sprite.position if node.sprite != null else Vector2.ZERO
	node.show_hit_overlay(node.sprite.texture if node.sprite != null else null, offset, h)

## 每 tick 推进一步受击抖动。原版 `9D7048[]` 每帧 +1、上限 15（60ms/帧），
## 幅度 `(8-h)` 随之衰减；h 到 15 或无伤害标记后不再叠画。
func _tick_hit_flash() -> void:
	for unit: Dictionary in units:
		if not unit.has("_hit_flash"):
			continue
		var node := _hit_overlay_node(unit)
		if node == null:
			unit.erase("_hit_flash")
			unit.erase("_hit_ref")
			continue
		if not bool(unit.get("alive", false)):
			node.clear_hit_overlay()
			unit.erase("_hit_flash")
			unit.erase("_hit_ref")
			continue
		var remaining := int(unit["_hit_flash"]) - 1
		if remaining <= 0:
			node.clear_hit_overlay()
			unit.erase("_hit_flash")
			unit.erase("_hit_ref")
			continue
		unit["_hit_flash"] = remaining
		_apply_hit_flash(unit)

func _kill_unit(unit: Dictionary, killer: Dictionary = {}) -> void:
	if not bool(unit["alive"]):
		return
	_rewards.accumulate_enemy_reward(unit, killer, _rng)
	_award_beast_currency(unit, killer)
	_award_pet_equipment_drop(unit, killer)
	_remove_unit(unit)

func _award_pet_equipment_drop(enemy: Dictionary, killer: Dictionary) -> void:
	if int(killer.get("battle_faction", -1)) != 100:
		return
	var species := BeastCatalog.from_enemy_id(int(enemy.get("id", -1)))
	if species.is_empty():
		return
	var rare := BeastCatalog.is_rare(int(species["species_id"]))
	var first_rare_guarantee := rare \
		and not bool(GameState.notes.get("pet_rare_drop_seen", false)) \
		and not _pet_rare_drop_pending
	var candidates: Array[int] = []
	if first_rare_guarantee:
		candidates = _unowned_pet_equipment_by_tier(3)
	elif rare and _rng.randi_range(1, 100) <= 10:
		candidates = _unowned_pet_equipment_by_tier(3)
	if candidates.is_empty() and rare and _rng.randi_range(1, 100) <= 10:
		candidates = _unowned_pet_equipment_by_tier(2)
	if candidates.is_empty() and not rare and _rng.randi_range(1, 100) <= 10:
		candidates = _unowned_pet_equipment_by_tier(1)
	if candidates.is_empty() and not rare and _rng.randi_range(1, 100) <= 2:
		candidates = _unowned_pet_equipment_by_tier(2)
	if candidates.is_empty():
		return
	var item_id := candidates[_rng.randi_range(0, candidates.size() - 1)]
	_rewards.queue_drop(item_id, 1)
	if first_rare_guarantee and int(PetEquipment.item(item_id).get("tier", 0)) == 3:
		_pet_rare_drop_pending = true
	_log_battle("  获得宠物装备 %s" % PetEquipment.item(item_id).get("name", ""))

func _unowned_pet_equipment_by_tier(tier: int) -> Array[int]:
	var result: Array[int] = []
	for item_id in PetEquipment.item_ids():
		var record := PetEquipment.item(item_id)
		if int(record.get("tier", 0)) != tier or _pet_equipment_owned(item_id):
			continue
		result.append(int(item_id))
	return result

func _pet_equipment_owned(item_id: int) -> bool:
	if GameState.item_count(item_id) > 0:
		return true
	for pet in GameState.pets:
		var equipment: Dictionary = pet.get("equipment", {})
		for slot in PetEquipment.SLOTS:
			if int(equipment.get(slot, -1)) == item_id:
				return true
	return false

func _execute_capture(target: Dictionary, generation: int) -> void:
	_pending_skill = {}
	_pending_item = -1
	_state = "busy"
	_clear_commands()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	hint_label.text = ""
	if GameState.pets.size() >= PetRoster.MAX_PETS \
			or not PetCapture.is_eligible_target(target):
		await _delay(0.15)
		if generation == _battle_generation:
			_emit_unit_turn_done(generation)
		return
	var attacker := active
	_add_action_time(attacker, 80)
	attacker["last_skill"] = 344
	_log_battle("%s 使用万兽亲和" % String(attacker.get("name", "")))
	var attack_shape := BattleRules.basic_attack_shape(attacker)
	var action := _prepare_attack_action(attacker)
	var landed := BattleRules.normal_attack_lands(
		_single_attack_context(attacker),
		target,
		_rng,
		int(attack_shape.get("accuracy", 0)),
		int(attack_shape.get("range", 1)),
		_weather_hit_bonus(),
		int(attack_shape.get("exec_flags", 4))
	)
	var events: Array = []
	var event_frames := GameData.action_event_frames(action)
	if landed:
		_queue_pet_receive_effect(events, 344, attacker, target,
			_hit_trigger_frame(event_frames, 0))
	else:
		_queue_popup_event(events, action, target, "MISS", DIM_TEXT, false,
			_hit_trigger_frame(event_frames, 0))
		_log_battle("  %s 闪避了捕获" % String(target.get("name", "目标")))
	var cast_effect := func(_action: Dictionary) -> void:
		if generation == _battle_generation:
			_play_pet_cast_effect(344, attacker, target, _action)
	await _play_attack_anim(attacker, target, -1, cast_effect, events, action)
	if generation != _battle_generation:
		return
	if landed:
		_resolve_capture_hit(attacker, target)
	else:
		_capture_miss_counter(attacker, target)
	_refresh_all_ui()
	await _delay(0.2)
	if generation == _battle_generation:
		_emit_unit_turn_done(generation)

func _resolve_capture_hit(attacker: Dictionary, target: Dictionary) -> void:
	var rate := PetCapture.capture_rate(int(target.get("hp", 0)), int(target.get("max_hp", 0)))
	if _rng.randi_range(0, 99) < rate:
		var species := BeastCatalog.from_enemy_id(int(target.get("id", -1)))
		var pet := GameState.add_pet(
			int(species.get("species_id", -1)),
			battle_id,
			int(target.get("level", 1))
		)
		if pet.is_empty():
			_log_battle("  宠物栏已满，捕获未完成")
			return
		_popup(target, "捕获成功", GOLD)
		_log_battle("  成功捕获 %s" % String(pet["display_name"]))
		_kill_unit(target, attacker)
		return
	var target_key := int(target.get("slot", -1))
	var failures := int(_capture_failures.get(target_key, 0)) + 1
	_capture_failures[target_key] = failures
	var escape_rate := PetCapture.escape_rate(failures)
	if _rng.randi_range(0, 99) < escape_rate:
		_popup(target, "逃跑", DIM_TEXT)
		_log_battle("  %s 逃离战场" % String(target.get("name", "目标")))
		_remove_unit(target, false, false)
		return
	_popup(target, "捕获失败", DIM_TEXT)
	_log_battle("  捕获失败，目标逃跑率 %d%%" % escape_rate)

func _capture_miss_counter(attacker: Dictionary, target: Dictionary) -> void:
	var distance := _grid_dist(attacker["cell"], target["cell"])
	if distance > 1:
		var ranged_chance := BattleRules.passive_chance(target, "ranged_counter")
		if ranged_chance <= 0 or _rng.randi_range(1, 100) > ranged_chance:
			return
		_popup(target, "远程反击", Color(1.0, 0.85, 0.4))
		_log_battle("  %s 远程反击" % String(target["name"]))
	else:
		var melee_chance := BattleRules.passive_chance(target, "melee_counter")
		if melee_chance <= 0 or _rng.randi_range(1, 100) > melee_chance:
			return
		_popup(target, "反击", Color(1.0, 0.85, 0.4))
		_log_battle("  %s 近战反击" % String(target["name"]))
	var damage := _roll_attack_damage(target, attacker, 0.8)
	if damage > 0:
		_apply_damage(attacker, damage, target)

func _award_beast_currency(enemy: Dictionary, killer: Dictionary) -> void:
	var species := BeastCatalog.from_enemy_id(int(enemy.get("id", -1)))
	if species.is_empty() or int(killer.get("battle_faction", -1)) != 100:
		return
	var doubled := int(killer.get("last_skill", -1)) == 232
	var reward := BeastCatalog.beast_currency_reward(int(species["species_id"]), doubled)
	GameState.add_counter_clamped(GameState.COUNTER_BEASTS, reward, 0, 65535)

## 原版 43C988/43C734：死亡清理与杀敌计数，不负责普通攻击的奖励累积。
## 击败表现是 `43C340` 的 **18 帧闪动消失**（0x12 帧 × 60ms）：
##   每帧把该单位当前 Awt 帧以 `(frame & 3)` 的抖动量向两侧偏移、同时把
##   alpha 从 0x24（36）逐帧减到 0，最后不再绘制——没有「击破」文字。
## 旧实现直接显示金色“击破”并在 0.55s 线性淡出，既多了一个原版没有的飘字，
## 也不是原版的帧动画。这里保留节点、只标记 `dying`，由 `_tick_death_animations`
## 按 60ms 帧推进；战斗主循环在动画结束前不会结算胜负。
func _remove_unit(unit: Dictionary, count_kill: bool = true,
		record_objective: bool = true) -> void:
	if not bool(unit["alive"]):
		return
	unit["alive"] = false
	unit["hp"] = 0
	unit["dying"] = true
	unit["death_frame"] = 0
	unit["death_accum"] = 0.0
	var node: BattleUnit = unit.get("node") as BattleUnit
	if node != null:
		node.clear_hit_overlay()
		node.clear_action_visuals()
		unit["_death_base_position"] = node.position
	_update_occupied()
	var hud: Control = _unit_hud_root(unit)
	if hud != null:
		hud.visible = false
	_log_battle("  %s 被击败" % String(unit["name"]))
	if not bool(unit["ally"]) and count_kill:
		_kills += 1
	if record_objective:
		_record_objective_removal(unit)


## 43C340 的逐帧死亡表现：18 帧、60ms/帧。
##   e = frame & 3（0..3），左右/上下交替抖动；
##   alpha = clamp(1 - frame/18, 0, 1)，叠一层轻微闪白。
## 结束后把节点从战场移除（原版在 43C734 里清槽位，但视觉上最后一帧 alpha=0）。
func _tick_death_animations(delta: float) -> void:
	for unit: Dictionary in units:
		if not bool(unit.get("dying", false)):
			continue
		var node: BattleUnit = unit.get("node") as BattleUnit
		if node == null:
			unit["dying"] = false
			continue
		unit["death_accum"] = float(unit.get("death_accum", 0.0)) + delta * 1000.0
		while float(unit["death_accum"]) >= ACTION_TICK_SECONDS * 1000.0:
			unit["death_accum"] = float(unit["death_accum"]) - ACTION_TICK_SECONDS * 1000.0
			unit["death_frame"] = int(unit.get("death_frame", 0)) + 1
		var frame := int(unit.get("death_frame", 0))
		if frame >= 18:
			unit["dying"] = false
			node.visible = false
			node.modulate = Color.WHITE
			continue
		var base: Vector2 = unit.get("_death_base_position", node.position)
		var wobble := frame & 3
		var wobble_dir := 1.0 if (frame & 4) == 0 else -1.0
		node.position = base + Vector2(wobble * wobble_dir, wobble * wobble_dir * 0.5)
		var alpha := clampf(1.0 - float(frame) / 18.0, 0.0, 1.0)
		# 闪动：原版 43C340 每帧用 (frame & 3) 的抖动叠画，并让混合度 0x24-2*frame
		# 递减；视觉上是「亮一下、暗一下」的残影而不是平滑淡出。这里用 2 帧通/2 帧断
		# 的闪烁乘到 alpha 上，保留 18 帧总时长。
		var blink := 1.0 if (frame & 2) == 0 else 0.28
		node.modulate = Color(1, 1, 1, alpha * blink)


func _dying_active() -> bool:
	for unit: Dictionary in units:
		if bool(unit.get("dying", false)):
			return true
	return false


## 原版 `sub_442D44` 每次写入状态槽后调 `sub_433690(unit, status, draw=1, 0, 0)`：
## 把**本次新增**的状态图标放到单位头顶，按 18 帧 Y 曲线浮起。
## 重制版在 `_process` 里比较上一帧的 status 位，只对新增位生成一次飘图标；
## 已存在的状态不会每帧重复弹。`_status_seen` 存回单位字典，随单位一起清理。
func _tick_status_icon_popups() -> void:
	if hud_root == null:
		return
	for unit: Dictionary in units:
		var bits := int(unit.get("status", 0))
		var seen := int(unit.get("_status_seen", 0))
		var added := bits & ~seen
		unit["_status_seen"] = bits
		if added == 0:
			continue
		var node: Node2D = unit.get("node")
		var sprite: Sprite2D = unit.get("sprite")
		if node == null or not is_instance_valid(node):
			continue
		for bit in 32:
			if added & (1 << bit) == 0:
				continue
			var texture := GameData.status_icon_texture(bit)
			if texture != null:
				BATTLE_STATUS_FLOAT.popup(hud_root, node, sprite, texture)

func _ai_turn(unit: Dictionary) -> void:
	var generation := _battle_generation
	_extra_move_pending = false
	_state = "busy"
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
		print("[battle] AI turn ", unit["name"], " cell=", unit["cell"])
	await _delay(0.25)
	if generation != _battle_generation:
		return
	if not bool(unit["alive"]):
		_emit_unit_turn_done(generation)
		return
	if int(unit.get("battle_faction", 0)) == 10:
		_end_ai_turn(generation)
		return
	var reachable := _compute_reachable(unit)
	var empty_target_cells: Array[Vector2i] = []
	for row in range(2, 30):
		for column in range(2, 30):
			var cell := Vector2i(column, row)
			if not _cell_walkable(cell):
				continue
			var occupant := _unit_at(cell)
			if occupant.is_empty() or occupant == unit:
				empty_target_cells.append(cell)
	var decision := BattleAI.choose_action(unit, units, reachable,
		BattleRules.basic_attack_shape(unit), _rng, _effect_terrain, _current_weather(),
		empty_target_cells)
	if not decision.is_empty():
		var path: Array = decision["path"]
		if path.size() > 1:
			await _move_unit_along(unit, path)
			if generation != _battle_generation:
				return
		var victim: Dictionary = decision["victim"]
		if decision["kind"] == "skill":
			active = unit
			_pending_skill = decision["skill"]
			await _execute_skill(victim)
			if generation != _battle_generation:
				return
			await _ai_extra_movement(unit, generation)
			if generation != _battle_generation:
				return
			# _execute_skill 已经在其正常/特殊/召唤分支发出一次回合完成
			# 信号；这里不能再调用 _end_ai_turn，否则 AI 施法会完成两次。
			return
		_add_action_time(unit, 80)
		unit["last_skill"] = -1
		await _attack(unit, victim)
		if generation != _battle_generation:
			return
		await _ai_extra_movement(unit, generation)
		if generation != _battle_generation:
			return
		_end_ai_turn(generation)
		return
	var target := BattleAI.nearest_foe(unit, units)
	if target.is_empty():
		_end_ai_turn(generation)
		return
	var field := _distance_field(target["cell"])
	var best_path := BattleAI.movement_path(reachable, field)
	if best_path.size() > 1:
		if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
			print("[battle] ", unit["name"], " target=", target["cell"], " move to=", best_path.back(), " steps=", best_path.size() - 1)
		await _move_unit_along(unit, best_path)
		if generation != _battle_generation:
			return
	else:
		# 原版 AI_decision_analysis.md §7：无有效行动且移动不了时，
		# 50% 待机 / 50% 防御（`452AC0(1000) < 0x1F4` 之类二分）。
		# 旧实现一律直接结束回合，AI 少了一次可能生效的防御。
		if _rng.randi_range(0, 1) == 0:
			_add_action_time(unit, -50)          # 待机：行动时间 -50
			_popup(unit, "待机", DIM_TEXT)
		else:
			_add_action_time(unit, 20)           # 防御：+20 并挂 0x1000
			unit["defending"] = true
			unit["battle_flags"] = int(unit.get("battle_flags", 0)) | 0x1000
			var popup := _popup(unit, "防御", BLUE, 0.0, false, true, true)
			await _wait_for_popup(popup, generation)
			if generation != _battle_generation:
				return
	await _ai_extra_movement(unit, generation)
	if generation != _battle_generation:
		return
	_end_ai_turn(generation)

func _ai_extra_movement(unit: Dictionary, generation: int) -> void:
	var can_move_again := _extra_move_pending or BattleRules.has_passive(unit, "extra_move")
	_extra_move_pending = false
	if not can_move_again or not bool(unit.get("alive", false)) or _battle_finished():
		return
	var target := BattleAI.nearest_foe(unit, units)
	if target.is_empty():
		return
	var reachable := _compute_reachable(unit)
	var field := _distance_field(target["cell"])
	var path := BattleAI.movement_path(reachable, field)
	if path.size() <= 1:
		return
	_show_action_name("飙 行")
	hint_label.text = "可再移动一次"
	await _move_unit_along(unit, path)
	if generation != _battle_generation:
		return
	_show_action_name("")
	hint_label.text = ""

## sub_4458B0 / 43E980 中按技能索引硬编码的独特机制。
## 返回 true 表示该技能已完全处理，不再走通用伤害流程。
## ===== 精算（荀彧 180..192）=====
## 原版 447DAC:136 选中技能 180 后把状态推到 0x1E，再调 447BA8：
##   `sVar4 = param_1 * 4 + 0xB5` → 段 0 取 181..184、段 1 取 185..188、段 2 取 189..192
## 三段各自四选一，选满三段才结算。
## 命中判定在 442B48：目标值 ÷ 基数，**整除才算命中**。

var _jingsuan_active := false
var _jingsuan_target_skill := 0
var _jingsuan_base_value := 0

func _jingsuan_begin(caster: Dictionary) -> void:
	_jingsuan_active = true
	_jingsuan_target_skill = 0
	_jingsuan_base_value = 0
	_popup(caster, "精算", Color(0.75, 0.85, 1.0))
	_log_battle("  进入精算：请选择精算目标")

func _jingsuan_pick_target(caster: Dictionary, skill_id: int) -> bool:
	if not _jingsuan_active:
		_popup(caster, "需先施展精算", DIM_TEXT)
		return true
	_jingsuan_target_skill = skill_id
	_popup(caster, "精算目标已定", Color(0.75, 0.85, 1.0))
	_log_battle("  精算目标：%s" % String(GameData.skill(skill_id).get("name", skill_id)))
	return true

func _jingsuan_pick_base(caster: Dictionary, skill_id: int) -> bool:
	if not _jingsuan_active or _jingsuan_target_skill <= 0:
		_popup(caster, "需先选精算目标", DIM_TEXT)
		return true
	_jingsuan_base_value = BattleRules.jingsuan_base_value(skill_id)
	_popup(caster, "基数 %d" % _jingsuan_base_value, Color(0.75, 0.85, 1.0))
	_log_battle("  精算基数：%d" % _jingsuan_base_value)
	return true

## 最后一段「精算结果」：按命中名单施加效果并结束精算。
func _jingsuan_apply(caster: Dictionary, skill_id: int) -> bool:
	if not _jingsuan_active or _jingsuan_target_skill <= 0 or _jingsuan_base_value <= 0:
		_popup(caster, "精算未完成", DIM_TEXT)
		return true
	var caster_cell: Vector2i = caster.get("cell", Vector2i.ZERO)
	var hit_units: Array = []
	for unit: Dictionary in units:
		if not bool(unit.get("alive", false)):
			continue
		var result := BattleRules.jingsuan_matches(
			unit, caster_cell, _jingsuan_target_skill, _jingsuan_base_value)
		if bool(result.get("hit", false)):
			hit_units.append(unit)
	if hit_units.is_empty():
		_popup(caster, "无命中目标", DIM_TEXT)
		_log_battle("  精算无命中")
	else:
		_log_battle("  精算命中 %d 个目标" % hit_units.size())
		# 189 冰冻 / 190 燃烧 施加状态；191 治愈 / 192 解除状态
		var status_bits := int(BattleRules.JINGSUAN_RESULT_STATUS.get(skill_id, 0))
		for unit: Dictionary in hit_units:
			if status_bits != 0:
				BattleRules.add_original_status(unit, status_bits)
				_popup(unit, BattleRules.status_label(status_bits), Color(0.78, 0.55, 0.95))
			elif skill_id == 191:
				# 治愈：恢复 30% 生命（天气只缩放理论量一次）
				var healed := _weather_heal_amount(maxi(1, int(int(unit.get("max_hp", 1)) * 30 / 100)))
				unit["hp"] = mini(int(unit.get("max_hp", 0)), int(unit.get("hp", 0)) + healed)
				_popup(unit, "+%d" % healed, GREEN)
			elif skill_id == 192:
				# 解除状态：清空全部状态位
				BattleRules.remove_status(unit, int(unit.get("status", 0)))
				_popup(unit, "解除", Color(0.8, 0.9, 0.8))
	_jingsuan_active = false
	_jingsuan_target_skill = 0
	_jingsuan_base_value = 0
	return true

func _special_skill(caster: Dictionary, target: Dictionary, skill_id: int, swap_first: Dictionary = {}) -> bool:
	match skill_id:
		196:
			# 异位：交换两个单位的位置
			var first := swap_first if not swap_first.is_empty() else caster
			if not bool(target["alive"]) or not bool(first["alive"]) or first == target:
				return false
			var a_cell: Vector2i = first["cell"]
			var b_cell: Vector2i = target["cell"]
			_move_unit_to_cell(first, b_cell)
			_move_unit_to_cell(target, a_cell)
			_popup(caster, "异位", Color(0.8, 0.75, 1.0))
			_log_battle("  %s与%s交换了位置" % [String(first["name"]), String(target["name"])])
			return true
		167:
			# 当前发行样本 4458B0：按活跃参战顺序选最低 HP；强化阶级>2只减半。
			var lowest := BattleRules.lowest_hp_unit(units)
			if lowest.is_empty():
				return true
			_popup(lowest, "陌上桑", Color(0.95, 0.62, 0.9))
			var power := int(lowest.get("enemy_power", 0)) & 0xff
			# 447122 使用 MOVSX byte；128..255 按负数比较。
			if power > 2 and power < 128:
				var lost_hp := int(lowest["hp"]) / 2
				lowest["hp"] = int(lowest["hp"]) - lost_hp
				_popup(lowest, "-%d" % lost_hp, RED)
				_log_battle("  陌上桑使 %s 的生命减半" % String(lowest["name"]))
			else:
				_log_battle("  陌上桑抹去了 %s" % String(lowest["name"]))
				_remove_unit(lowest)
			return true
		200, 219:
			# 必杀一击 / 刺客豫让：伤害 = 目标当前 HP + 1
			if not bool(target["alive"]):
				return false
			_popup(target, "必杀", Color(1.0, 0.3, 0.25))
			_log_battle("  必杀一击命中 %s" % String(target["name"]))
			_apply_damage(target, int(target["hp"]) + 1)
			return true
		44:
			# 合击：联合相邻队友，每人一次
			await _joint_attack(caster, target, true)
			return true
		75:
			# 引导射击：联合全场弓手齐射
			await _joint_attack(caster, target, false)
			return true
		238:
			# 打点：收买全部敌人（转为中立撤离）
			var bought := 0
			for unit in _living_enemies() if bool(caster["ally"]) else _living_allies():
				if _rng.randi_range(1, 100) <= 60:
					unit["alive"] = false
					unit["hp"] = 0
					_update_occupied()
					var hud: Control = _unit_hud_root(unit)
					if hud != null:
						hud.visible = false
					var tween := create_tween()
					tween.tween_property(unit["node"], "modulate:a", 0.0, 0.5)
					bought += 1
			_popup(caster, "收买 %d 人" % bought, GOLD)
			_log_battle("  打点收买了 %d 名敌人" % bought)
			if bought == 0:
				return false
			return true
		239:
			# 4458B0: 对首个效果目标按 drop2/drop1/drop0 顺序抽取战利品。
			await _treasure_dig(caster, target)
			return true
		4, 5, 6, 7, 8, 9:
			# 陷阱：陷阱类型 = skill - 3，落在目标格。
			# 同时保存稳定 skill_id：触发时要按元素表/当前天气取倍率，
			# 不能只靠 kind 反推（kind 1..6，skill 9 对应 kind 6）。
			_trap_cells.append({
				"cell": target["cell"],
				"kind": skill_id - 3,
				"skill_id": skill_id,
				"ally": bool(caster["ally"]),
			})
			_popup(target, "设伏", Color(0.8, 0.78, 0.5))
			_log_battle("  在 (%d,%d) 布下陷阱" % [target["cell"].x, target["cell"].y])
			return true
		146:
			# 间谍：显示全场陷阱
			_reveal_traps()
			_popup(caster, "谍报", Color(0.7, 0.85, 1.0))
			return true
		240:
			# 直觉：显示全场宝物
			_reveal_treasures()
			_popup(caster, "寻宝", GOLD)
			return true
		234, 235, 236:
			# 4458B0：全局标志和按字节存储的持续行动数。
			_set_intelligence(skill_id, int(caster.get("level", 0)))
			_popup(caster, "情报", Color(0.8, 0.9, 0.85))
			return true
		125:
			# 4458B0:608-615：
			#   for (i = 0; i < DAT_009df882; i++)
			#     DAT_009df6ba[active[i]] = -DAT_009df6ba[active[i]];
			# 遍历的是**活跃参战列表**（`9D705A` 前 `9DF882` 项），
			# 且**没有存活过滤**——死亡单位仍留在该列表里（`43C734` 只读不删），
			# 所以原版对它们同样取反。复刻端原先多加了 `alive` 判断，属于偏差。
			for unit: Dictionary in units:
				unit["next_time"] = BattleRules._signed_word(-int(unit["next_time"]))
			_popup(caster, "逆势", Color(0.7, 0.9, 1.0))
			return true
		197:
			# 设置障碍：在目标格生成阻挡
			_set_obstacle(target["cell"], int(caster.get("level", 0)))
			_update_occupied()
			_popup(caster, "落石", Color(0.7, 0.7, 0.62))
			_log_battle("  在 (%d,%d) 设置了障碍" % [target["cell"].x, target["cell"].y])
			return true
		242:
			var parity := BattleRules.odd_even_transaction(_rng)
			_popup(caster, "单数" if bool(parity["odd"]) else "双数", GOLD)
			_apply_public_dice_effect(caster, target, 242, parity)
			return true
		244, 245, 246, 247:
			var dice := BattleRules.dice_transaction(skill_id, _rng)
			_popup(caster, "骰%d" % int(dice["roll"]), GOLD)
			_apply_public_dice_effect(caster, target, skill_id, dice)
			return true
		243:
			# 原版 4400DC:case 0xf3：抽取0..8，生成0或40..110临时基础伤害；
			# 事务结束时恢复原始 hp_damage，再由4458B0独立处理反噬。
			var shape := GameData.skill_kon_shape(int(caster.get("warpc_id", caster["id"])), skill_id)
			var restored_hp_damage := int(shape.get("hp_damage", 0))
			var transaction := BattleRules.eighteen_transaction(_rng, restored_hp_damage)
			var base_damage := int(transaction["temporary_hp_damage"])
			var roll := int(transaction["roll"])
			_popup(caster, "十八啦 %d" % roll, GOLD)
			var completed := _apply_public_dice_effect(caster, target, skill_id, {"hp_damage": base_damage})
			_log_battle("  十八啦 %d 点，基础伤害 %d" % [roll, base_damage])
			# 4458B0 在4400DC恢复原始字段后比较 hp_damage；原鲁肃TKKon#629为0，
			# 施术者生命>60扣60，否则归零。该自伤不走普通伤害事务。
			if completed and restored_hp_damage == 0:
				_apply_eighteen_recoil(caster)
			return true
		180:
			# 精算三段式选择器（447DAC:136 → 447BA8）。
			# 这里只处理"施放 180"这个动作本身：记录进入精算流程，
			# 具体三段选择由 _jingsuan_step 推进，最终一段由 _jingsuan_apply 结算。
			_jingsuan_begin(caster)
			return true
		181, 182, 183, 184:
			return _jingsuan_pick_target(caster, skill_id)
		185, 186, 187, 188:
			return _jingsuan_pick_base(caster, skill_id)
		189, 190, 191, 192:
			return _jingsuan_apply(caster, skill_id)
		172, 173, 174, 175:
			# 4458B0: 0..449 与等级阈值比较；普通战斗阈值为零。
			var roll := _rng.randi_range(0, 449)
			if not BattleRules.debate_succeeds(skill_id, int(caster["level"]), _random_encounter, roll):
				_popup(target, "抵抗", DIM_TEXT)
				_log_battle("  辩才被抵抗")
				return true
			match skill_id:
				172:
					_remove_unit(target)
				173:
					target["battle_faction"] = 20
					target["ally"] = true
					target["ai_controlled"] = true
					enemies.erase(target)
					if not allies.has(target):
						allies.append(target)
					_log_battle("  %s 倒戈" % String(target["name"]))
				174:
					_rewards.reset()
					_negotiated_victory = true
					_log_battle("  双方和解")
				175:
					if not _add_reinforcement():
						_popup(caster, "囔嚷失败", DIM_TEXT)
						_log_battle("  囔嚷未能引来敌军")
			return true
	return false

## 合击(44) / 引导射击(75)：联合队友对同一目标出手。
func _joint_attack(caster: Dictionary, target: Dictionary, adjacent_only: bool) -> void:
	var partners: Array = [caster]
	var side: Array = _living_allies() if bool(caster["ally"]) else _living_enemies()
	for unit in side:
		if unit == caster:
			continue
		if adjacent_only and _grid_dist(caster["cell"], unit["cell"]) > 1:
			continue
		partners.append(unit)
	if adjacent_only and not partners.any(func(unit: Dictionary) -> bool:
			return bool(unit.get("is_pet", false))):
		for unit in side:
			if unit == caster or not bool(unit.get("is_pet", false)):
				continue
			if not partners.has(unit):
				partners.append(unit)
	_popup(caster, "%d 人合击" % partners.size(), GOLD)
	for partner in partners:
		if not bool(target["alive"]):
			break
		var damage := _roll_attack_damage(partner, target)
		if damage > 0:
			_apply_damage(target, damage)
			_log_battle("  %s 合击 %d" % [String(partner["name"]), damage])
		await _delay(0.12)

func _can_start_death_match(caster: Dictionary, target: Dictionary) -> bool:
	return not caster.is_empty() and bool(caster.get("alive", false)) \
		and bool(target.get("alive", false)) and BattleRules.has_status(caster, 13) \
		and not BattleRules.has_status(caster, 17)

## 浴血奋战(130)和死战状态：双方轮流攻击直到一方倒下。
func _death_match(caster: Dictionary, target: Dictionary, max_rounds: int = 0,
		pet_skill_id: int = -1) -> void:
	var generation := _battle_generation
	_popup(caster, "殊死战", Color(1.0, 0.5, 0.4))
	var round_index := 0
	while generation == _battle_generation and bool(caster["alive"]) and bool(target["alive"]) \
			and (max_rounds <= 0 or round_index < max_rounds):
		round_index += 1
		var damage := _roll_attack_damage(target, caster)
		if damage > 0:
			_apply_damage(caster, damage, target)
		await _delay(0.15)
		if generation != _battle_generation:
			return
		if not bool(caster["alive"]):
			break
		var back := _roll_attack_damage(caster, target)
		if back > 0:
			if pet_skill_id >= 0:
				_play_pet_receive_effect(pet_skill_id, caster, target)
			_apply_damage(target, back, caster)
		await _delay(0.15)
	if generation != _battle_generation:
		return
	_log_battle("  殊死战结束")

## 探宝(239)：原版先抽 0..999，再按目标的稀有、中级、普通战利品槽依次判断。
func _treasure_dig(caster: Dictionary, target: Dictionary) -> void:
	var roll := _rng.randi_range(0, 999)
	var drops: Array = target.get("drops", [])
	var drop_index := -1
	if drops.size() > 2 and int(drops[2]) > 0 and roll <= 49:
		drop_index = 2
	elif drops.size() > 1 and int(drops[1]) > 0 and roll <= 199:
		drop_index = 1
	elif not drops.is_empty() and int(drops[0]) > 0:
		drop_index = 0
	if drop_index < 0:
		_popup(caster, "空手而回", GOLD)
		_log_battle("  探宝未找到战利品")
		return
	var item_id := int(drops[drop_index])
	drops[drop_index] = 0
	target["drops"] = drops
	_rewards.add_drop(item_id, 1)
	_popup(caster, "得 " + GameData.item_name(item_id), GOLD)
	await _delay(0.2)
	_log_battle("  探宝取得 %s" % GameData.item_name(item_id))
	# 被动 321-323 环境探索：取得宝藏时获得个人经验与技能点。
	_award_exploration_reward(caster)

func _initialize_battle_treasures() -> void:
	_trap_cells.clear()
	_treasure_cells.clear()
	var item_ids: Array = battle_data.get("trea_sub", [])
	var item_quantities: Array = battle_data.get("trea_quant", [])
	var positions: Array = battle_data.get("trap_xy", [])
	var trap_types: Array = battle_data.get("trap_type", [])
	var resolved_cells: Array[Vector2i] = []
	var reserved_cells: Dictionary = {}

	for slot in 28:
		var requested := _req_cell(positions, slot)
		var cell := Vector2i(-1, -1)
		if requested.x > 0 and requested.y > 0 and requested.x < 32 and requested.y < 32:
			cell = requested
		resolved_cells.append(cell)
		var has_treasure := slot < item_ids.size() and int(item_ids[slot]) > 0
		var has_trap := slot < trap_types.size() and int(trap_types[slot]) > 0
		if (has_treasure or has_trap) and cell.x >= 0:
			reserved_cells[cell] = true

	for region in range(1, 6):
		var candidates: Array[Vector2i] = []
		for y in 32:
			for x in 32:
				var grid_index := y * 32 + x
				if grid_index >= grid.size() or int(grid[grid_index]) != region:
					continue
				var cell := Vector2i(x, y)
				if not reserved_cells.has(cell):
					candidates.append(cell)
		for slot in 28:
			var requested := _req_cell(positions, slot)
			if requested.x != -region or candidates.is_empty():
				continue
			var selected_index := _rng.randi_range(0, candidates.size() - 1)
			resolved_cells[slot] = candidates[selected_index]
			candidates.remove_at(selected_index)

	var treasure_cells: Dictionary = {}
	for slot in range(mini(10, item_ids.size())):
		var item_id := int(item_ids[slot])
		var cell: Vector2i = resolved_cells[slot]
		if item_id <= 0 or cell.x < 0:
			continue
		var quantity_min := int(item_quantities[slot * 2]) \
			if slot * 2 < item_quantities.size() else 1
		var quantity_max := int(item_quantities[slot * 2 + 1]) \
			if slot * 2 + 1 < item_quantities.size() else quantity_min
		var quantity := quantity_min
		if quantity_max > quantity_min:
			quantity += _rng.randi_range(0, quantity_max - quantity_min)
		_treasure_cells.append({
			"cell": cell,
			"item_id": item_id,
			"count": maxi(1, quantity),
			"reward_type": "item",
			"source": "fixed",
		})
		treasure_cells[cell] = true

	for slot in range(mini(28, trap_types.size())):
		var trap_kind := int(trap_types[slot])
		var cell: Vector2i = resolved_cells[slot]
		if trap_kind < 1 or trap_kind > 6 or cell.x < 0:
			continue
		if treasure_cells.has(cell):
			continue
		_trap_cells.append({
			"cell": cell,
			"kind": trap_kind,
			"skill_id": trap_kind + 3,
			"neutral": true,
			"effect_type": "damage",
			"source": "fixed",
		})

func _initialize_random_battle_effects() -> void:
	var candidates := _random_battle_effect_candidates()
	var base_count := candidates.size()
	if base_count <= 0:
		return

	var trap_density := _battlefield_rng.randi_range(
		RANDOM_BATTLE_EFFECT_DENSITY_MIN_PERCENT,
		RANDOM_BATTLE_EFFECT_DENSITY_MAX_PERCENT)
	var trap_count := _random_battle_effect_count(base_count, trap_density)
	for _index in trap_count:
		if candidates.is_empty():
			break
		var trap_index := _battlefield_rng.randi_range(0, candidates.size() - 1)
		var trap_cell: Vector2i = candidates[trap_index]
		candidates.remove_at(trap_index)
		_trap_cells.append(_random_battle_trap(trap_cell))

	var treasure_density := _battlefield_rng.randi_range(
		RANDOM_BATTLE_EFFECT_DENSITY_MIN_PERCENT,
		RANDOM_BATTLE_EFFECT_DENSITY_MAX_PERCENT)
	var treasure_count := _random_battle_effect_count(base_count, treasure_density)
	for _index in treasure_count:
		if candidates.is_empty():
			break
		var treasure_index := _battlefield_rng.randi_range(0, candidates.size() - 1)
		var treasure_cell: Vector2i = candidates[treasure_index]
		candidates.remove_at(treasure_index)
		_treasure_cells.append(_random_battle_treasure(treasure_cell))

func _random_battle_effect_count(base_count: int, density_percent: int) -> int:
	if base_count <= 0 or density_percent <= 0:
		return 0
	return clampi(int(floor(float(base_count * density_percent) / 100.0)), 1, base_count)

func _random_battle_effect_candidates() -> Array:
	var candidates: Array = _place_candidates()
	for trap: Dictionary in _trap_cells:
		candidates.erase(trap["cell"])
	for treasure: Dictionary in _treasure_cells:
		candidates.erase(treasure["cell"])
	return candidates

func _random_battle_trap(cell: Vector2i) -> Dictionary:
	var use_damage := _battlefield_rng.randi_range(0, 99) < 50
	if use_damage:
		var kind: int = RANDOM_BATTLE_TRAP_DAMAGE_KINDS[
			_battlefield_rng.randi_range(0, RANDOM_BATTLE_TRAP_DAMAGE_KINDS.size() - 1)]
		return {
			"cell": cell,
			"kind": kind,
			"skill_id": kind + 3,
			"neutral": true,
			"effect_type": "damage",
			"source": "random",
		}
	var status_bit: int = RANDOM_BATTLE_TRAP_STATUS_BITS[
		_battlefield_rng.randi_range(0, RANDOM_BATTLE_TRAP_STATUS_BITS.size() - 1)]
	return {
		"cell": cell,
		"kind": 0,
		"skill_id": -1,
		"neutral": true,
		"effect_type": "status",
		"status_bit": status_bit,
		"source": "random",
	}

func _random_battle_treasure(cell: Vector2i) -> Dictionary:
	if _battlefield_rng.randi_range(0, 99) < 70:
		var item_id: int = RANDOM_BATTLE_TREASURE_ITEMS[
			_battlefield_rng.randi_range(0, RANDOM_BATTLE_TREASURE_ITEMS.size() - 1)]
		return {
			"cell": cell,
			"item_id": item_id,
			"count": 1,
			"reward_type": "item",
			"source": "random",
		}
	var buff_bit: int = RANDOM_BATTLE_TREASURE_BUFF_BITS[
		_battlefield_rng.randi_range(0, RANDOM_BATTLE_TREASURE_BUFF_BITS.size() - 1)]
	return {
		"cell": cell,
		"reward_type": "buff",
		"buff_bit": buff_bit,
		"source": "random",
	}

func _reveal_traps() -> void:
	_redraw_board()

func _reveal_treasures() -> void:
	_treasure_revealed = true
	_redraw_board()

## 单位走到陷阱格时触发：基础伤害 = 陷阱类型 × 固定基数，
## 再按**触发时**的全局天气对该陷阱技能的元素乘一次（布置时天气不参与）。
## skill_id 是布置时保存的稳定 ID；kind=skill_id-3（1..6），skill 9=kind 6。
## 随机陷阱可改为诅咒、燃烧或中毒状态，状态陷阱不再追加 HP 伤害。
## 移动技能 334 飘浮免疫陷阱，337 解除陷阱会直接拆除。
## 原版 434D7C：移动路径全部走完后按路径顺序结算陷阱；命中后播放
## TKAct 552–557 的 Af 特效，再继续下一个陷阱。播放不占用移动路径。
func _check_trap(unit: Dictionary, cell: Vector2i = Vector2i(-1, -1),
		play_animation: bool = true) -> void:
	var generation := _battle_generation
	if cell.x < 0:
		cell = unit["cell"]
	for i in range(_trap_cells.size() - 1, -1, -1):
		var trap: Dictionary = _trap_cells[i]
		if trap["cell"] != cell:
			continue
		if not bool(trap.get("neutral", false)) \
				and bool(trap.get("ally", false)) == bool(unit.get("ally", false)):
			continue
		if BattleRules.has_passive(unit, "float_move"):
			_log_battle("  %s 飘浮避开陷阱" % String(unit["name"]))
			continue
		if BattleRules.has_passive(unit, "disarm_trap"):
			_trap_cells.remove_at(i)
			_popup(unit, "解陷", Color(0.7, 0.95, 0.75))
			_log_battle("  %s 解除了陷阱" % String(unit["name"]))
			_redraw_board()
			continue
		if BattleRules.has_status(unit, 12):
			_log_battle("  %s 御风避开陷阱" % String(unit["name"]))
			_trap_cells.remove_at(i)
			continue
		if not _can_trigger_battlefield_effect(unit, "trap"):
			_log_battle("  %s 已达到陷阱触发上限" % String(unit["name"]))
			continue
		var trap_skill_id := int(trap.get("skill_id", int(trap["kind"]) + 3))
		var effect_type := String(trap.get("effect_type", "damage"))
		var applied := false
		var apply_effect := func() -> void:
			if applied:
				return
			applied = true
			if effect_type == "status":
				var status_bit := int(trap.get("status_bit", 20))
				var status_applied := BattleRules.apply_skill_status(
					unit, 1 << status_bit, _rng, -1, -1, 100)
				if status_applied != 0:
					_popup(unit, BattleRules.status_label(status_applied), Color(0.78, 0.55, 0.95))
					_log_battle("  %s 触发%s陷阱" % [
						String(unit["name"]), BattleRules.status_label(status_applied)])
				else:
					_log_battle("  %s 抵抗了状态陷阱" % String(unit["name"]))
			else:
				var damage := maxi(1, 30 * int(trap["kind"]))
				var scale := _weather_damage_scale(trap_skill_id)
				if not is_equal_approx(scale, 1.0):
					damage = maxi(1, int(round(float(damage) * scale)))
				_apply_damage(unit, damage)
				_popup(unit, "陷阱 %d" % damage, Color(0.9, 0.5, 0.4))
				_log_battle("  %s 触发伤害陷阱 %d" % [String(unit["name"]), damage])
			_record_battlefield_effect_trigger(unit, "trap")
			_award_exploration_reward(unit)

		if play_animation:
			var action := _trap_action(trap)
			if action.is_empty():
				apply_effect.call()
			else:
				var event_frames := GameData.action_event_frames(action)
				var trigger_frame := int(event_frames[0]) if not event_frames.is_empty() else 0
				var events := [{
					"trigger_frame": trigger_frame,
					"callable": apply_effect,
					"fired": false,
				}]
				await _play_attack_anim(unit, unit, -1, Callable(), events, action)
				if generation != _battle_generation:
					return
		else:
			apply_effect.call()
		_trap_cells.remove_at(i)
		_redraw_board()
		return

## 原版陷阱动作按 0x227 + 陷阱类型选取，即 1..6 → TKAct 552..557。
## 这些记录的可见层是 type4 Af 层；普通技能动作只渲染 1/2/3，因此给该
## 动作副本加标记，仅陷阱路径允许绘制 4/5 层。
func _trap_action(trap: Dictionary) -> Dictionary:
	var kind := int(trap.get("kind", 1))
	if kind < 1 or kind > 6:
		var skill_id := int(trap.get("skill_id", -1))
		kind = skill_id - 3 if skill_id >= 4 and skill_id <= 9 else 1
	var action := GameData.tkact_action(TRAP_TKACT_BASE + kind)
	if action.is_empty():
		return {}
	action = action.duplicate(true)
	action["render_effect_layers_4_5"] = true
	return action

func _award_exploration_reward(unit: Dictionary) -> void:
	if not bool(unit.get("ally", false)) or unit.get("character", {}).is_empty():
		return
	var experience := BattleRules.passive_value(unit, "explore_exp", "exp", 0)
	var skill_points := BattleRules.passive_value(unit, "explore_exp", "jp", 0)
	if experience <= 0 and skill_points <= 0:
		return
	_rewards.add_exploration_reward(unit, experience, skill_points)
	if experience > 0:
		_popup(unit, "+%d 经验" % experience, GREEN)
	if skill_points > 0:
		_popup(unit, "+%d 技能点" % skill_points, BLUE)
	_log_battle("  环境探索 +%d 经验 +%d 技能点" % [experience, skill_points])

## 移动技能 338-340 自愈 / 341-343 回气：每移动 1 格恢复上限的百分比。
func _apply_move_regen(unit: Dictionary, distance: int = 1) -> void:
	var heal_pct := BattleRules.passive_value(unit, "move_heal", "pct", 0)
	if heal_pct > 0 and int(unit["hp"]) < int(unit["max_hp"]):
		var amount := _weather_heal_amount(int(int(unit["max_hp"]) * heal_pct * distance / 100.0))
		unit["hp"] = mini(int(unit["max_hp"]), int(unit["hp"]) + amount)
	var mp_pct := BattleRules.passive_value(unit, "move_mp", "pct", 0)
	if mp_pct > 0 and int(unit["mp"]) < int(unit["max_mp"]):
		var mp_amount := int(int(unit["max_mp"]) * mp_pct * distance / 100.0)
		unit["mp"] = mini(int(unit["max_mp"]), int(unit["mp"]) + mp_amount)

func _move_unit_to_cell(unit: Dictionary, cell: Vector2i) -> void:
	unit["cell"] = cell
	unit["node"].position = cell_to_px(cell.x, cell.y)
	unit["node"].z_index = (cell.x + cell.y) * 10 + 20
	_update_occupied()

## 原版 sub_444BB0 召唤分发（映射见 SUMMON_BY_SKILL）。
func _summon_skill_id(skill_id: int) -> bool:
	return SUMMON_BY_SKILL.has(skill_id)

## 445564 / 444FD4：囔嚷从原始敌方槽中抽取普通兵模板，可重复选中。
func _add_reinforcement() -> bool:
	var battle_slot := _initial_battle_slot_count + _reinforcement_count + 2
	if _reinforcement_count >= 6 or battle_slot >= 32:
		return false
	var ids: Array = battle_data.get("enemy_ids", [])
	var factions: Array = battle_data.get("enemy_lv", [])
	var powers: Array = battle_data.get("enemy_power", [])
	var flags: Array = battle_data.get("enemy_flags", [])
	var ranges: Array = battle_data.get("enemy_lv_range", [])
	var delays: Array = battle_data.get("enemy_delay", [])
	var candidates: Array[int] = []
	for i in mini(18, ids.size()):
		var faction := int(factions[i]) & 0xff if i < factions.size() else 0
		var power := int(powers[i]) & 0xff if i < powers.size() else 0
		if int(ids[i]) > 0 and faction < 10 and power == 0:
			candidates.append(i)
	if candidates.is_empty():
		return false
	var cells := _place_candidates()
	if cells.is_empty():
		return false
	var source_slot: int = candidates[_rng.randi_range(0, candidates.size() - 1)]
	var lo := int(ranges[source_slot * 2]) if source_slot * 2 < ranges.size() else 0
	var hi := int(ranges[source_slot * 2 + 1]) if source_slot * 2 + 1 < ranges.size() else 0
	var level_range := BattleRules.enemy_level_range(lo, hi, int(battle_data.get("lv_spread_lo", 0)), int(battle_data.get("lv_spread_hi", 0)), _encounter_level_basis)
	var level := level_range.x
	if level_range.x < level_range.y:
		level = _rng.randi_range(level_range.x, level_range.y)
	if _random_encounter:
		level = BattleRules.random_encounter_level(level, maxi(1, _encounter_leader_level))
	var enemy_id := int(ids[source_slot])
	var unit := _make_enemy_unit(enemy_id, level, enemies.size(), 0, 0)
	unit["battle_faction"] = int(factions[source_slot]) & 0xff if source_slot < factions.size() else 0
	unit["battle_flags"] = int(flags[source_slot]) & 0xffff if source_slot < flags.size() else 0
	unit["source_enemy_slot"] = source_slot
	if battle_id == 68 or enemy_id in [35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 92, 93, 104]:
		unit["battle_flags"] |= 0x4000
	elif enemy_id in [94, 97, 98, 99, 100, 101, 102, 103, 105]:
		unit["battle_flags"] |= 0x2000
	elif enemy_id in [32, 34]:
		unit["battle_flags"] |= 0x8000
	_record_enemy_story_flags(enemy_id)
	var delay := int(delays[source_slot]) if source_slot < delays.size() else 0
	var facing := delay - 1 if delay > 0 else _rng.randi_range(0, 3)
	var cell: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
	# 444FD4 reads the speed from the selected raw enemy-slot index in the battle array.
	unit["battle_slot"] = battle_slot
	_battle_slots[battle_slot] = unit
	var source_unit: Dictionary = _battle_slots.get(source_slot, {})
	var source_speed := int(source_unit.get("spd", 0))
	unit["next_time"] = BattleRules._signed_word(310 - source_speed)
	enemies.append(unit)
	units.append(unit)
	_place_unit(unit, cell, facing)
	_reinforcement_count += 1
	_log_battle("  %s 被引入战场" % String(unit["name"]))
	return true

func _summon_units(caster: Dictionary, skill_id: int, selected_cell: Vector2i = Vector2i(-1, -1)) -> void:
	var picks: Array = SUMMON_BY_SKILL.get(skill_id, [])
	if picks.is_empty():
		return
	var battle_slot := -1
	for slot in range(_initial_battle_slot_count, _initial_battle_slot_count + 2):
		var occupant: Dictionary = _battle_slots.get(slot, {})
		if occupant.is_empty() or not bool(occupant.get("alive", false)):
			battle_slot = slot
			break
	if battle_slot < 0:
		return
	var summon_index := int(picks[0])
	if picks.size() > 1:
		summon_index = int(picks[_rng.randi_range(0, picks.size() - 1)])
	var level := int(caster["level"])
	if skill_id != 222:
		level = maxi(1, level + _rng.randi_range(0, 3) - 4)
	var cell := selected_cell if selected_cell.x >= 0 else _summon_cell(caster["cell"])
	if cell.x < 0:
		hint_label.text = "战场已满，召唤失败"
		return
	# 原版 `444BB0` 的召唤动画：`do { ... } while (local_6 < 0x16)` ——
	# **22 帧**，每帧等一个统一时钟 tick（`cmp eax,0x3C` = 60ms），
	# 合计约 1.32 秒。前 15 帧（`local_6 < 0xf`）单位尚未显现，
	# 之后随动画一起绘出。复刻端按其 tick 数换算成等待时间。
	# 复刻端此前直接放单位、无显现过程。原版是 22 帧渐现，
	# 但那里的循环是**同步阻塞**（自己 GetTickCount 忙等 + 渲染），
	# 不改变召唤结果的先后。复刻端若用 `await` 会打乱同一次调用的
	# 同步语义（单位会晚一拍才加入，战斗槽/速度读取随之错位），
	# 因此这里只记录帧数、用 popup 表达，不插入异步等待。
	const SUMMON_ANIM_TICKS := 0x16          # 22 帧 × 60ms ≈ 1.32s（原版时长）
	const SUMMON_REVEAL_TICKS := 0xf         # 前 15 帧单位尚未显现
	_popup(caster, "召唤", Color(0.72, 0.86, 1.0))
	var warpc_id := summon_index + 36
	var unit := _make_summon_unit(warpc_id, level)
	unit["battle_slot"] = battle_slot
	_battle_slots[battle_slot] = unit
	allies.append(unit)
	units.append(unit)
	_place_unit(unit, cell, 3)
	unit["next_time"] = BattleRules._signed_word(380 - int(unit["spd"]))
	_popup(unit, "召唤", Color(0.72, 0.86, 1.0))
	_log_battle("  召唤出 %s" % String(unit["name"]))

func _summon_cell(origin: Vector2i) -> Vector2i:
	for radius in range(1, 5):
		for offset in DIRS:
			var cell: Vector2i = origin + offset * radius
			if _can_place(cell):
				return cell
	return Vector2i(-1, -1)

func _make_summon_unit(warpc_id: int, level: int) -> Dictionary:
	var record := GameData.warpc(warpc_id)
	var stats := BattleRules.scaled_enemy_stats(record, level)
	var name := GameData.character_name(warpc_id)
	if name == "？？？":
		name = "召唤兽"
	var block := warpc_id + 12
	var attack_block := block
	var anim := GameData.attack_anim(warpc_id)
	if not anim.is_empty():
		attack_block = int(anim.get("block", block))
	var unit := {
		"ally": true,
		"id": -100 - warpc_id,
		"warpc_id": warpc_id,
		"is_summon": true,
		# 431094：召唤物与队伍同侧，但阵营字节为20，不能生成普通奖励。
		"battle_faction": 20,
		"battle_flags": 0,
		"slot": allies.size(),
		"name": name,
		"level": level,
		"enemy_power": 0,
		"hp": stats["hp"],
		"max_hp": stats["max_hp"],
		"mp": stats["mp"],
		"max_mp": stats["max_mp"],
		"atk": stats["atk"],
		"def": stats["def"],
		"hit": stats["hit"],
		"eva": stats["eva"],
		"spd": stats["spd"],
		"luk": stats["luk"],
		"mov": stats["mov"],
		"cell": Vector2i(-1, -1),
		"facing": 3,
		"anim_group": 3,
		"anim_kind": "idle",
		"action_active": false,
		"action_record": {},
		"action_frame": 0,
		"anim_frame": 0,
		"anim_timer": 0.0,
		"block_idle": block,
		"block_move": block,
		"block_attack": attack_block,
		"alive": true,
		"defending": false,
		"status": 0,
		"status_turns": {},
		"character": {},
		"battle_record": record.duplicate(true),
		"reaction_group": int(stats["reaction_group"]),
		"reaction_trigger": int(stats["reaction_trigger"]),
		"portrait": int(record.get("portrait", 0)),
		"skills": GameData.unit_skills(warpc_id),
		"magic_def": int(record.get("magic_def", 0)),
		"physical_resist": int(record.get("physical_resist", 0)),
		"immunity": int(stats["immunity"]),
		"status_resistances": stats["status_resistances"].duplicate(),
		"next_time": 0.0,
		"node": null,
		"sprite": null,
		"hud": {},
		"last_frame": -1,
		"exp_reward": 0,
		"jp_reward": 0,
		"gold_reward": 0,
		"drops": [],
		"summon": true,
	}
	unit["node"] = _make_unit_node(unit)
	return unit

func _compute_reachable(unit: Dictionary) -> Dictionary:
	navigation.configure(grid, _obstacle_cells)
	return navigation.reachable(unit["cell"], _weather_move_budget(unit), _occupied)

## 环境天气的元素伤害乘数。1.0 表示不生效；未归类元素同样是 1.0。
const WeatherBalance := preload("res://features/world/weather/WeatherBalance.gd")
const SkillElements := preload("res://features/world/weather/SkillElements.gd")

## 全局有效天气：唯一事实源。0 表示无天气（时钟不可用时也不崩）。
func _current_weather() -> int:
	if Weather == null:
		return 0
	return Weather.current_weather()

## 战场天气画面统一刷新入口：只换表现，不触发任何一次性战斗动作。
func _refresh_weather_visual() -> void:
	if weather_stage != null and is_instance_valid(weather_stage):
		var outdoor := _weather_visual_allowed()
		weather_stage_host.visible = outdoor
		weather_stage.apply(_current_weather() if outdoor else 0)

func _on_global_weather_changed(_weather: int) -> void:
	_refresh_weather_visual()

## 战场与地图共用同一份 WeatherStage.tscn；这里只负责挂载与刷新。
func _setup_weather_stage() -> void:
	if weather_stage != null or not _weather_visual_allowed():
		return
	weather_stage = preload("res://features/world/map/weather/WeatherStage.tscn").instantiate()
	weather_stage_host.add_child(weather_stage)
	weather_stage.apply(0)

func _weather_visual_allowed() -> bool:
	var scope := Assets.load_json("data/scene_weather_scope.json")
	var scene := GameState.current_scene
	return not (scope.get("indoor", []) as Array).has(scene) \
		and not (scope.get("weatherless", []) as Array).has(scene)

func _weather_damage_scale(skill_id: int) -> float:
	var weather := _current_weather()
	if weather <= 0:
		return 1.0
	return WeatherBalance.damage_scale(SkillElements.element(skill_id), weather)

## 环境天气的命中修正（百分点）；0 表示无影响。
func _weather_hit_bonus() -> int:
	var weather := _current_weather()
	if weather <= 0:
		return 0
	return WeatherBalance.hit_delta(weather)

## 环境天气的治疗量修正：只对**理论 HP 恢复量**乘一次，0 仍返回 0
## （不得用 max(1) 把 0 变成 1）。接收单位随后自行 clamp 到最大 HP。
func _weather_heal_amount(amount: int) -> int:
	var weather := _current_weather()
	if weather <= 0 or amount <= 0:
		return amount
	return int(round(float(amount) * WeatherBalance.heal_scale(weather)))

## 环境天气下的移动力预算（下限 1），原版 mov 只作基数。
func _weather_move_budget(unit: Dictionary) -> int:
	var budget := BattleRules.stat(unit, "mov")
	var weather := _current_weather()
	if weather > 0:
		budget = maxi(1, budget + WeatherBalance.move_delta(weather))
	return budget

func _move_active_to(path: Array) -> void:
	var generation := _battle_generation
	var unit := active
	_movement_preview = {
		"cell": unit["cell"],
		"facing": unit["facing"],
		"action_time": int(unit.get("action_time", 0)),
		"moved_steps": int(unit.get("moved_steps", 0)),
		"path": path.duplicate(),
	}
	_state = "busy"
	_clear_commands()
	_close_popup_panel()
	overlay.reachable = []
	overlay.targets = []
	_redraw_board()
	hint_label.text = ""
	await _move_unit_along(unit, path, true)
	if generation != _battle_generation:
		return
	_state = "menu"

func _undo_player_movement() -> void:
	if _movement_preview.is_empty():
		_open_action_menu(active)
		return
	var preview := _movement_preview
	_movement_preview = {}
	active["action_time"] = int(preview.action_time)
	active["moved_steps"] = int(preview.moved_steps)
	_face_unit(active, int(preview.facing))
	_move_unit_to_cell(active, preview.cell)
	_follow_camera_actor(active, 0.18)
	_moved = false
	_on_move_pressed()

func _commit_player_movement(unit: Dictionary) -> void:
	if _movement_preview.is_empty():
		return
	var preview := _movement_preview
	_movement_preview = {}
	if not bool(unit.get("alive", false)):
		return
	# 435240 先按净位移结算回复，再由 434D7C 检查沿途陷阱。
	var destination: Vector2i = unit["cell"]
	await _settle_movement(unit, preview.path, _grid_dist(preview.cell, destination))
	_refresh_all_ui()

func _settle_movement(unit: Dictionary, path: Array, distance: int,
		play_trap_animation: bool = true) -> void:
	_apply_move_regen(unit, distance)
	for cell: Vector2i in path.slice(1):
		await _check_trap(unit, cell, play_trap_animation)
		if not bool(unit.get("alive", false)):
			break
		_collect_battle_treasure(unit, cell)

func _collect_battle_treasure(unit: Dictionary, cell: Vector2i) -> void:
	if not BattleRules.has_passive(unit, "search_treasure"):
		return
	for treasure_index in _treasure_cells.size():
		var treasure: Dictionary = _treasure_cells[treasure_index]
		if treasure["cell"] != cell:
			continue
		if not _can_trigger_battlefield_effect(unit, "treasure"):
			_log_battle("  %s 已达到宝物触发上限" % String(unit["name"]))
			return
		var reward_type := String(treasure.get("reward_type", "item"))
		if reward_type == "buff":
			var buff_bit := int(treasure.get("buff_bit", 7))
			var applied := BattleRules.add_original_status(unit, 1 << buff_bit)
			if applied != 0:
				_popup(unit, "获得" + BattleRules.status_label(applied), GREEN)
				_log_battle("  %s 获得%s强化" % [
					String(unit["name"]), BattleRules.status_label(applied)])
			else:
				_log_battle("  %s 未能获得宝物强化" % String(unit["name"]))
		else:
			var item_id := int(treasure.get("item_id", 0))
			var count := int(treasure.get("count", 1))
			_rewards.add_drop(item_id, count)
			_popup(unit, "得 %s ×%d" % [GameData.item_name(item_id), count], GOLD)
			_log_battle("  %s自动取得 %s ×%d" % [
				String(unit["name"]), GameData.item_name(item_id), count])
		_record_battlefield_effect_trigger(unit, "treasure")
		_award_exploration_reward(unit)
		_treasure_cells.remove_at(treasure_index)
		_redraw_board()
		return

func _can_trigger_battlefield_effect(unit: Dictionary, kind: String) -> bool:
	var key := "battlefield_%s_triggers" % kind
	return int(unit.get(key, 0)) < MAX_BATTLEFIELD_TRIGGERS_PER_UNIT

func _record_battlefield_effect_trigger(unit: Dictionary, kind: String) -> void:
	var key := "battlefield_%s_triggers" % kind
	unit[key] = int(unit.get(key, 0)) + 1

func _move_unit_along(unit: Dictionary, path: Array, preview_only: bool = false) -> void:
	if path.size() <= 1:
		return
	var generation := _battle_generation
	_add_action_time(unit, 10)
	_set_anim(unit, "walk")
	unit["moved_steps"] = path.size() - 1
	for i in range(1, path.size()):
		var next: Vector2i = path[i]
		unit["anim_group"] = _dir_group(next - unit["cell"])
		unit["facing"] = unit["anim_group"]
		var target_pos := cell_to_px(next.x, next.y)
		var tween := create_tween()
		tween.tween_property(unit["node"], "position", target_pos, 0.26)
		await tween.finished
		if generation != _battle_generation:
			return
		unit["cell"] = next
		unit["node"].z_index = (next.x + next.y) * 10 + 20
		_update_occupied()
		if unit == active:
			overlay.active_cell = next
		# 越过镜头的安全区后才平滑跟随，避免逐格硬居中造成晃动和错位感。
		_follow_camera_actor(unit)
	if not preview_only and bool(unit["alive"]):
		await _settle_movement(unit, path, _grid_dist(path[0], unit["cell"]))
	_set_anim(unit, "idle")

func _set_anim(unit: Dictionary, kind: String) -> void:
	if String(unit["anim_kind"]) != kind:
		unit["anim_kind"] = kind
		unit["anim_frame"] = 0
		unit["anim_timer"] = 0.0
		unit["anim_hold"] = 0.0
		_set_unit_frame(unit, true)

func _unit_at(cell: Vector2i) -> Dictionary:
	for unit in units:
		if bool(unit["alive"]) and unit["cell"] == cell:
			return unit
	return {}

func _unit_at_any(cell: Vector2i) -> Dictionary:
	for unit in units:
		if unit["cell"] == cell:
			return unit
	return {}

## 用稳定的 cell 键确认 `unit` 是否在当前待选目标集合中。
## 避免 `Array.has(Dictionary)` 的引用比较在字典被复制后静默失效。
func _is_pending_target(unit: Dictionary) -> bool:
	if unit.is_empty():
		return false
	var cell: Vector2i = unit.get("cell", Vector2i(-1, -1))
	for candidate in _targets:
		if candidate is Dictionary \
				and Vector2i(candidate.get("cell", Vector2i(-2, -2))) == cell:
			return true
	return false

## 按稳定 cell 键从 `_targets` 中移除该单位（供需要连续选两个目标的技能使用）。
func _remove_pending_target(unit: Dictionary) -> void:
	if unit.is_empty():
		return
	var cell: Vector2i = unit.get("cell", Vector2i(-1, -1))
	for i in range(_targets.size() - 1, -1, -1):
		var candidate = _targets[i]
		if candidate is Dictionary \
				and Vector2i(candidate.get("cell", Vector2i(-2, -2))) == cell:
			_targets.remove_at(i)

## 普通攻击的射程（BUG-080）。
## 原版 `447DAC` case 2000 走 `word_9D6C7A`：普通攻击取 **WarPC[525] 的 TKKon**
## （主角 WarPC[525]=0 → 由 4307CC 按武器 `equip_type` 回落到 TKKon 1/6/5/4/3/2），
## 该 TKKon 的 `exec_mode` 高字节就是攻击距离。此前重制版把普通攻击硬编码成 1，
## 于是刀/剑/枪/弓的攻击距离全部退化为近战单格。
## 返回 1..6；查不到数据时保守回落到 1（保持单体近战行为）。
func _attack_kon_index(unit: Dictionary) -> int:
	return BattleRules.basic_attack_kon_index(unit)

func _attack_range(unit: Dictionary) -> int:
	var kon_index := _attack_kon_index(unit)
	if kon_index < 0 or kon_index >= GameData.tkkon_records.size():
		return 1
	var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
	var range_value := int(shape.get("range", 1))
	if bool(shape.get("self_only", false)) or range_value < 1:
		return 1
	return mini(range_value, 6)

func _roll_attack_damage(attacker: Dictionary, target: Dictionary, multiplier: float = 1.0,
		attack_range_override: int = -1, attack_count_override: int = -1) -> int:
	var shape := BattleRules.basic_attack_shape(attacker)
	var damage_attacker := attacker
	if attack_count_override > 0:
		damage_attacker = attacker.duplicate(false)
		damage_attacker["attack_count_override"] = attack_count_override
	var damage := BattleRules.roll_damage(
		damage_attacker,
		target,
		multiplier,
		_rng,
		_weather_hit_bonus(),
		int(shape.get("exec_flags", 4)),
		int(shape.get("accuracy", 0)),
		int(shape.get("range", 1)) if attack_range_override < 0 else attack_range_override
	)
	return _apply_pet_bracelet_damage(attacker, damage)

func _roll_pet_skill_damage(caster: Dictionary, target: Dictionary, multiplier: float,
		element: String, attack_range: int, defense_reduction: float = 0.0) -> int:
	var damage_target := target
	if defense_reduction > 0.0:
		damage_target = target.duplicate(true)
		damage_target["def"] = maxi(0,
			int(damage_target.get("def", 0)) - int(float(damage_target.get("def", 0)) * defense_reduction))
	var damage := _roll_attack_damage(caster, damage_target, multiplier, attack_range, 1)
	if damage <= 0:
		return damage
	var weather := _current_weather()
	if weather > 0:
		damage = maxi(1, roundi(float(damage) * WeatherBalance.damage_scale(element, weather)))
	return damage

func _pet_skill_normal_attack_lands(caster: Dictionary, target: Dictionary) -> bool:
	return BattleRules.normal_attack_lands(
		_single_attack_context(caster),
		target,
		_rng,
		0,
		_attack_range(caster),
		_weather_hit_bonus(),
		4
	)

func _single_attack_context(unit: Dictionary) -> Dictionary:
	var context := unit.duplicate(false)
	context["attack_count_override"] = 1
	return context

func _apply_pet_bracelet_damage(attacker: Dictionary, damage: int) -> int:
	if damage <= 0 or not bool(attacker.get("is_pet", false)):
		return damage
	var double_chance := int(attacker.get("bracelet_double_chance", 0))
	var reduced_chance := int(attacker.get("bracelet_reduced_damage_chance", 0))
	if double_chance <= 0 and reduced_chance <= 0:
		return damage
	if double_chance > 0 and _rng.randi_range(1, 100) <= double_chance:
		_popup(attacker, "护腕·重击", GOLD)
		return damage * 2
	if reduced_chance > 0 and _rng.randi_range(1, 100) <= reduced_chance:
		_popup(attacker, "护腕·卸力", DIM_TEXT)
		return maxi(1, damage * 80 / 100)
	return damage

func _foes_in_range(unit: Dictionary, range_value: int) -> Array:
	var result: Array = []
	for other in units:
		if not bool(other["alive"]):
			continue
		if bool(other["ally"]) == bool(unit["ally"]):
			continue
		if _grid_dist(unit["cell"], other["cell"]) <= range_value:
			result.append(other)
	return result

func _attack_range_cells(unit: Dictionary, range_value: int) -> Array:
	var cells: Array = []
	var origin: Vector2i = unit["cell"]
	for y in range(maxi(0, origin.y - range_value), mini(32, origin.y + range_value + 1)):
		for x in range(maxi(0, origin.x - range_value), mini(32, origin.x + range_value + 1)):
			var cell := Vector2i(x, y)
			var distance := _grid_dist(origin, cell)
			if distance > 0 and distance <= range_value:
				cells.append(cell)
	return cells

func _allies_in_range(unit: Dictionary, range_value: int, include_self: bool) -> Array:
	var result: Array = []
	for other in units:
		if not bool(other["alive"]) or not bool(other["ally"]):
			continue
		if other == unit and not include_self:
			continue
		if _grid_dist(unit["cell"], other["cell"]) <= range_value:
			result.append(other)
	return result

func _living_allies() -> Array:
	var result: Array = []
	for unit in units:
		if bool(unit["alive"]) and bool(unit["ally"]):
			result.append(unit)
	return result

func _living_enemies() -> Array:
	var result: Array = []
	for unit in units:
		if bool(unit["alive"]) and not bool(unit["ally"]):
			result.append(unit)
	return result

## 原版 sub_43D53C:134-158 / sub_43D8B0:162-195 的阵营判定以**施法者**为基准
## （byte_9DF761 按 10 分组比较），不是以玩家视角。敌方施法时其“同阵营”是其它敌人，
## “对立阵营”才是我方；因此所有效果区池都必须相对施法者求，不能写死 _living_allies。
func _side_of_caster(caster: Dictionary, same: bool) -> Array:
	var result: Array = []
	for unit in units:
		if not bool(unit["alive"]):
			continue
		if (bool(unit["ally"]) == bool(caster["ally"])) != same:
			continue
		result.append(unit)
	return result

func _target_cells(targets: Array) -> Array:
	var cells: Array = []
	for unit in targets:
		cells.append(unit["cell"])
	return cells

func _grid_dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _begin_turn_effects(unit: Dictionary) -> void:
	if not bool(unit["alive"]):
		return
	# 中毒：生命与内力各 -15%
	if BattleRules.has_status(unit, 27):
		var poison_hp := maxi(1, int(int(unit["max_hp"]) * 0.15))
		var poison_mp := maxi(1, int(int(unit["max_mp"]) * 0.15))
		unit["hp"] = maxi(0, int(unit["hp"]) - poison_hp)
		unit["mp"] = maxi(0, int(unit["mp"]) - poison_mp)
		_popup(unit, "毒 -%d" % poison_hp, Color(0.6, 0.5, 0.9))
		if int(unit["hp"]) <= 0:
			_kill_unit(unit)
			return
	# 燃烧：生命 -15%（期间受到伤害加倍在 _roll_damage 中处理）
	if BattleRules.has_status(unit, 22):
		var burn := maxi(1, int(int(unit["max_hp"]) * 0.15))
		unit["hp"] = maxi(0, int(unit["hp"]) - burn)
		_popup(unit, "燃 -%d" % burn, Color(0.95, 0.55, 0.3))
		if int(unit["hp"]) <= 0:
			_kill_unit(unit)
			return
	# 封印 / 冰冻：流失内力与生命
	if BattleRules.has_status(unit, 21):
		var seal_hp := maxi(1, int(int(unit["max_hp"]) * 0.10))
		var seal_mp := maxi(1, int(int(unit["max_mp"]) * 0.10))
		unit["hp"] = maxi(0, int(unit["hp"]) - seal_hp)
		unit["mp"] = maxi(0, int(unit["mp"]) - seal_mp)
		_popup(unit, "封 -%d" % seal_hp, Color(0.7, 0.6, 0.95))
		if int(unit["hp"]) <= 0:
			_kill_unit(unit)
			return
	if BattleRules.has_status(unit, 23):
		var ice_mp := maxi(1, int(int(unit["max_mp"]) * 0.25))
		unit["mp"] = maxi(0, int(unit["mp"]) - ice_mp)
		_popup(unit, "冰 -%d" % ice_mp, Color(0.6, 0.8, 1.0))
	# 针灸：每次行动回复已失去生命/内力的 50%
	if BattleRules.has_status(unit, 30):
		var lost_hp := int(unit["max_hp"]) - int(unit["hp"])
		var lost_mp := int(unit["max_mp"]) - int(unit["mp"])
		if lost_hp > 0:
			var recovered := _weather_heal_amount(int(lost_hp * 0.5))
			unit["hp"] = mini(int(unit["max_hp"]), int(unit["hp"]) + recovered)
			if recovered > 0:
				_popup(unit, "+%d" % recovered, GREEN)
		if lost_mp > 0:
			unit["mp"] = mini(int(unit["max_mp"]), int(unit["mp"]) + int(lost_mp * 0.5))

func _refresh_all_ui() -> void:
	# 上一场收尾把 HUD 整体藏起来过（43BFE8 只画战场），新开局一律复原；
	# 右键「隐藏战场界面」的状态也在这里归零，并把滑出的节点放回原位。
	_ui_hidden = false
	if _ui_tween != null and _ui_tween.is_valid():
		_ui_tween.kill()
	for node in _ui_slide_base.keys():
		if is_instance_valid(node):
			(node as Control).position = _ui_slide_base[node]
	_ui_slide_base.clear()
	battle_hud.visible = true
	cmd_root.visible = true
	overlay.visible = true
	battle_hud.refresh_party(active, units)
	battle_hud.set_selection(_selection_action_name, active)
	_hovered_status_node_id = -1
	_refresh_unit_huds()

func _portrait_texture(portrait_id: int) -> Texture2D:
	# 原版 Fa.JVG 每角色两块：2*id = 70×70 大头像、2*id+1 = 35×35 小头像。
	# portrait_id=0 是主角；GameData 优先返回 4× HD，缺失时回退原版帧。
	if portrait_id < 0:
		return null
	return GameData.portrait_texture(portrait_id, GameData.PORTRAIT_FA_LARGE)

func _popup(
		unit: Dictionary,
		text: String,
		color: Color,
		vertical_offset: float = 0.0,
		allow_dead: bool = false,
		as_damage_number: bool = true,
		anchor_to_head: bool = false
	) -> BattleFloatText:
	# 伤害数字与 MISS 在原版是**独立**的 FONT9696 飘字通道
	# （`sub_433F04` 入队 + `sub_433D44` 逐帧绘制），不是通用浮字；
	# 这里按文本分流，其余浮字（+生命 / 状态 / 连击段数…）仍走通用 Label。
	# `as_damage_number = false` 供「技能扣气血」这类**代价**提示使用：
	# 原版只有 `sub_433F04` 的伤害记录走位图数字通道，扣代价没有对应依据，
	# 所以保守地留在通用浮字（未经原版核实的扩展点，改这里即可切换）。
	if as_damage_number and _popup_battle_number(unit, text):
		return null
	if unit.is_empty() or (not allow_dead and not bool(unit.get("alive", false))):
		return null
	var label: BattleFloatText = FLOAT_TEXT_SCENE.instantiate()
	hud_root.add_child(label)
	var foot: Vector2 = unit["node"].get_global_transform().origin
	var origin := foot + Vector2(-40, -132 + vertical_offset)
	if anchor_to_head:
		var sprite: Sprite2D = unit.get("sprite")
		if sprite != null and is_instance_valid(sprite):
			var top := sprite.get_global_transform() * Vector2(0, sprite.get_rect().position.y)
			top = hud_root.get_global_transform().affine_inverse() * top
			origin = top + Vector2(
				BattleFloatText.LEFT_SHIFT - BattleFloatText.ORIGIN_TO_UNIT_X
				- float(text.length()) * 12.0, -30.0 + vertical_offset)
	var lane := 0
	for child in hud_root.get_children():
		if child is BattleFloatText and child != label and not child.is_queued_for_deletion() \
				and child.get_meta("popup_unit", 0) == unit["node"].get_instance_id():
			lane = maxi(lane, int(child.get_meta("popup_lane", 0)) + 1)
	label.set_meta("popup_unit", unit["node"].get_instance_id())
	label.set_meta("popup_lane", lane)
	origin.y -= float(lane) * (BattleFloatText.LABEL_HEIGHT + 55.0 + 8.0)
	label.play(_font, text, color, origin)
	return label

func _wait_for_popup(popup: BattleFloatText, generation: int) -> void:
	while generation == _battle_generation and is_instance_valid(popup):
		await get_tree().process_frame

## 原版伤害数字通道的分流口：`sub_433F04`（0x433F04）入队，`sub_433D44`（0x433D44）绘制。
## 只接管两种原版确实走该通道的文本：
##   `MISS`  → 小写 `miss`，调色板 31 白（0x433E99 `PUSH 0x1f`）；
##   `-数字` → `"%d"` 伤害，调色板 18/23（0x441CF1 按分段序号奇偶取 0x12/0x17）。
## 注意原版只要伤害值为负就画 `miss`，因此这里用 "<0" 而非 "闪避" 之类的文案判断。
func _popup_battle_number(unit: Dictionary, text: String) -> bool:
	if unit.is_empty() or hud_root == null:
		return false
	var node: Node2D = unit.get("node")
	if node == null:
		return false
	var sprite: Sprite2D = unit.get("sprite")
	if text == "MISS":
		BATTLE_DAMAGE_TEXT.popup(hud_root, node, sprite, -1)
		return true
	if text.length() < 2 or not text.begins_with("-") or not text.substr(1).is_valid_int():
		return false
	BATTLE_DAMAGE_TEXT.popup(hud_root, node, sprite, int(text.substr(1)))
	return true

## 原版 `sub_4400DC`（0x4400F6 `MOV word[0x009E028A],0`）在每个新动作开始时把
## 飘字队列计数清零，上一动作还没飘完的伤害数字立即消失；所以数字可见寿命是
## 「min(18 帧, 到下一个动作开始)」。录像三例实测：狮子吼 6 帧、快速射击 13 帧、
## 火 箭 18 帧（详见 BattleDamageText.clear_all 注释）。
func _clear_damage_numbers() -> void:
	BATTLE_DAMAGE_TEXT.clear(hud_root)

## 收尾画面（43BFE8）只画战场：信息栏、队伍栏、指令菜单、单位血条全部不画。
## 录像 576.08s 起（幕布开始收拢的那一刻）状态栏/队伍栏已经消失。
## 开新局由 `_refresh_all_ui()` 复原。
func _battle_hud_visible(showing: bool) -> void:
	_ui_hidden = not showing
	battle_hud.visible = showing
	cmd_root.visible = showing
	# 地格高亮（可达格/目标格/选中框）也是战场界面元素，隐藏时一并收起。
	overlay.visible = showing
	hint_label.text = ""
	for unit in units:
		var root: Control = _unit_hud_root(unit)
		if root != null:
			root.visible = showing and bool(unit.get("alive", false))
	if showing:
		_refresh_all_ui()

## 战斗界面整体显隐（右键切换）。原版是**滑出/滑入**的 translate 过渡，
## 不是淡出：上排信息栏与行动名牌向上滑出，底部提示向下滑，右侧队伍栏与
## 指令菜单向右滑出；再按一次沿原路滑回。单位血条与地格高亮随界面一起收起。
const UI_SLIDE_SECONDS := 0.18
var _ui_tween: Tween
## 滑出前各节点的位置，用于滑回时复位（节点 → Vector2）。
var _ui_slide_base: Dictionary = {}

func _battle_ui_slide_parts() -> Array:
	var parts: Array = battle_hud.ui_slide_parts()
	# 指令菜单在最右侧（面板 x=434..570），整体向右滑出屏幕。
	parts.append({"node": cmd_root, "offset": Vector2(220.0, 0.0)})
	return parts

func _set_battle_ui_hidden(hidden: bool) -> void:
	if _ui_hidden == hidden:
		return
	_ui_hidden = hidden
	if _ui_tween != null and _ui_tween.is_valid():
		_ui_tween.kill()
	var parts := _battle_ui_slide_parts()
	if hidden:
		_ui_slide_base.clear()
		for part in parts:
			var node: Control = part["node"]
			if node == null:
				continue
			_ui_slide_base[node] = node.position
		battle_hud.visible = true
		cmd_root.visible = true
		_ui_tween = create_tween()
		_ui_tween.set_parallel(true)
		for part in parts:
			var node: Control = part["node"]
			if node != null:
				_ui_tween.tween_property(node, "position", node.position + part["offset"],
					UI_SLIDE_SECONDS)
		_ui_tween.chain().tween_callback(_finish_battle_ui_slide.bind(true))
		# 单位血条很小，跟着界面一起立即收起；地格高亮同理。
		for unit in units:
			var root: Control = _unit_hud_root(unit)
			if root != null:
				root.visible = false
		overlay.visible = false
	else:
		battle_hud.visible = true
		cmd_root.visible = true
		overlay.visible = true
		for part in parts:
			var node: Control = part["node"]
			if node == null:
				continue
			var base: Vector2 = _ui_slide_base.get(node, node.position - part["offset"])
			node.position = base + part["offset"]
		_ui_tween = create_tween()
		_ui_tween.set_parallel(true)
		for part in parts:
			var node: Control = part["node"]
			if node != null:
				var base: Vector2 = _ui_slide_base.get(node, node.position - part["offset"])
				_ui_tween.tween_property(node, "position", base, UI_SLIDE_SECONDS)
		_ui_tween.chain().tween_callback(_finish_battle_ui_slide.bind(false))

func _finish_battle_ui_slide(hidden: bool) -> void:
	if hidden:
		battle_hud.visible = false
		cmd_root.visible = false
		return
	# 滑回后按原位复位（期间 HUD 数值可能已经变化，顺便整屏刷新一次）。
	_refresh_all_ui()

## 原版战后流程（43BFE8 → 43B7FC）：
##   ① 在**战场画面之上**滑入 wm 块12「获胜」/ 块13「战败」标题（43BFE8，
##      11 帧 × 60ms、每帧 28px，落点 x=134 / 372、y=159），同一帧 f 把上下两条
##      纯色幕布带收拢到 6f / 12f（f>=7 固定 42 / 84，见 BattleResultPanel 顶部）；
##   ② 只有胜利才进入 lm.gxp 结算页（43BFE8 里是
##      `if (param_1 == 1) FUN_0043b7fc();`，失败/逃跑没有结算页）；
##   ③ 页面内容 = 43B2D4（队伍头像 + 每人 Exp/JP 数字 + 金钱）
##      + 43B648（物品列表 7 行/页、页码）。
func _show_result(result: int) -> void:
	var generation := _battle_generation
	var result_sprite := 13
	var rows: Array = []
	var drops: Array = []
	var money := 0
	# 43BFE8 的标题/幕布在 11 帧滑入后进入按键循环，直到收到确认键
	# （`DAT_0078e24e` 为 1/7）才返回；胜利时再进入 43B7FC，结算页本身
	# 仍要再等一次确认。这里保留同一语义：标题阶段和结算页分别等待。
	# headless/自动托管没有真人输入，继续使用有界等待。
	var human_can_click := result != 0 and DisplayServer.get_name() != "headless" \
		and not _auto_mode and not _debug_auto and not _debug_autoplay
	var wait_limit := -1.0 if human_can_click else 1.2
	if OS.get_environment("SANGUO_BATTLE_HOLD_RESULT") == "1":
		wait_limit = 60.0 if human_can_click else 1.2
	if result == 1:
		result_sprite = 12
		var living := _living_allies()
		_rewards.grant_rewards(living, _rng)
		_commit_first_rare_pet_drop()
		rows = _result_rows(living)
		drops = _rewards.granted_drops
		money = _rewards.granted_gold
	# 收尾画面只保留战场：43BFE8 每帧只调 43A050（战场）+ 标题 + 幕布，
	# 不再画信息栏/队伍栏/指令菜单/说明文字。录像 576.08s（幕布起长）到 578.70s
	# 的画面上没有 Lv/HP/MP 状态栏与右侧队伍栏，只有战场、红幕布带和「战败」。
	_clear_commands()
	_battle_hud_visible(false)
	await result_root.play_title_intro(result_sprite)
	# 43BFE8 的标题阶段不能直接 `enter_page`：原版会停在「获胜/战败」标题
	# 和幕布上，等待玩家按键/点击后才继续。旧的实现让胜利标题只显示
	# 0.66 秒就切到结算页，视觉上就是「提示停留太短」。
	await result_root.wait_for_confirmation(wait_limit, false)
	if generation != _battle_generation:
		return
	if result == 1:
		await result_root.enter_page(rows, money, drops)
		if generation != _battle_generation:
			return
	_rewards.write_back_party(allies)
	_rewards.write_back_pets(allies)
	if generation != _battle_generation:
		return
	if OS.get_environment("SANGUO_BATTLE_DEBUG") == "1":
		print("[battle] result=", result, " exp=", _rewards.exp_pool, " jp=", _rewards.jp_pool, " gold=", _rewards.gold_pool, " drops=", _rewards.drop_lines)
	var result_shot := OS.get_environment("SANGUO_RESULT_SHOT")
	if not result_shot.is_empty():
		await _delay(1.4)
		if generation != _battle_generation:
			return
		await RenderingServer.frame_post_draw
		if generation != _battle_generation:
			return
		var image := get_viewport().get_texture().get_image()
		var shot_err := image.save_png(result_shot)
		print("[battle] result shot=", result_shot, " err=", shot_err)
	if result == 1:
		# 43B7FC 的 lm.gxp 结算页仍由玩家按键/点击关闭。
		await result_root.wait_for_confirmation(wait_limit)
	else:
		# 失败/逃跑没有结算页；标题阶段已确认，直接收起。
		result_root.cancel_wait()

func _commit_first_rare_pet_drop() -> bool:
	if not _pet_rare_drop_pending:
		return false
	var granted_tier_three := _rewards.granted_drops.any(
		func(entry: Dictionary) -> bool:
			return int(PetEquipment.item(int(entry.get("item_id", -1))).get("tier", 0)) == 3)
	if not granted_tier_three:
		return false
	GameState.notes["pet_rare_drop_seen"] = true
	_pet_rare_drop_pending = false
	return true

## 43B2D4 的结算行：行号用原版单位数组下标（= 队伍槽位），不压缩空位。
## 原版把「存活单位」逐个画在 y=79+42*i，阵亡/空槽位留空。
func _result_rows(living: Array) -> Array:
	var rows: Array = []
	for unit in living:
		if bool(unit.get("is_pet", false)) or unit.get("character", {}).is_empty():
			continue
		var character_id := int(unit["id"])
		rows.append({
			"slot": int(unit.get("slot", 0)),
			"portrait": int(unit.get("portrait", 0)),
			"exp": int(_rewards.granted_exp.get(character_id, 0)),
			"jp": int(_rewards.granted_jp.get(character_id, 0)),
			"leveled": _rewards.leveled_ids.has(character_id),
		})
	return rows

func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if result_root.waiting:
		if event is InputEventMouseButton and event.pressed:
			result_root.confirmed = true
			accept_event()
		return
	if event is InputEventMouseMotion:
		_pad_cursor_active = false
		# 只读诊断：悬停不消耗行动，用它就能拿到 _gui_input 真正收到的
		# event.position，与遥控端 push 进去的坐标直接对比。
		last_mouse_input_position = event.position
		last_mouse_input_cell = cell_from_screen(event.position)
		_update_battle_hover(event.position)
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed:
			_pad_cursor_active = false
		if mouse.button_index == MOUSE_BUTTON_RIGHT and mouse.pressed:
			# 原版战斗右键的优先级（用户 2026-11-26 实测）：
			#   1) 界面已隐藏 → 恢复界面；
			#   2) 正在做任何选项动作（选目标/选移动格/指令菜单/弹窗）→ **取消该动作**：
			#      撤回移动、退出攻击/施法目标选择、关闭弹窗；
			#   3) 没有任何操作（inspect/idle/busy）→ 隐藏战场所有界面元素。
			# 旧实现只在 select_target/select_cell 时取消，移动后按右键会直接把
			# 整个界面藏起来，而不是撤回移动。
			if _ui_hidden:
				_set_battle_ui_hidden(false)
			elif _state in ["select_target", "select_cell", "select_move", "menu"] \
					or popup_panel.visible:
				_on_cancel()
			else:
				_set_battle_ui_hidden(true)
			accept_event()
			return
		if mouse.button_index != MOUSE_BUTTON_LEFT or not mouse.pressed:
			return
		# 界面隐藏期间不接受作战点击（右键恢复后才继续）。
		if _ui_hidden:
			return
		if _state in ["inspect", "select_move", "select_target", "select_cell"]:
			var cell := cell_from_screen(mouse.position)
			last_mouse_input_position = mouse.position
			last_mouse_input_cell = cell
			# 官方 API 交叉核对：`Control._gui_input` 的 event.position 相对本 Control；
			# `CanvasItem.make_canvas_position_local` 把 canvas(viewport) 坐标转成本节点局部。
			# 两者数值与实际反解格并列记录，才能确定差在哪一段。
			last_mouse_canvas_local = make_canvas_position_local(
				get_viewport().get_mouse_position())
			last_mouse_global_canvas = get_global_transform_with_canvas().origin
			last_mouse_control_origin = global_position
			if cell.x >= 0:
				await _on_board_click(cell)
				accept_event()
		return

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if result_root.waiting:
		# 43B7FC 的翻页键（PgUp/PgDn）先交给面板消费，其余任意键仍算确认。
		if result_root.handle_page_key(event):
			return
		# 原版结算页是「按键/点击继续」。这里把任意键盘键、任意手柄键
		# 都当作确认，不再只认 Enter/Space/Esc。
		var accepted := false
		if event is InputEventKey and event.pressed and not event.echo:
			accepted = true
		elif event is InputEventJoypadButton and event.pressed:
			accepted = true
		elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
			accepted = true
		if accepted:
			result_root.confirmed = true
			get_viewport().set_input_as_handled()
		return
	if _handle_pad_board_input(event):
		get_viewport().set_input_as_handled()
		return
	if _handle_pad_ui_toggle(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		if _ui_hidden:
			_set_battle_ui_hidden(false)
		else:
			_on_cancel()
		get_viewport().set_input_as_handled()

func _on_cancel() -> void:
	_clear_pad_cursor()
	if _state in ["select_target", "select_cell"]:
		if int(_pending_skill.get("id", -1)) == 196 and _pending_skill.has("swap_first"):
			_targets.append(_pending_skill["swap_first"])
			_pending_skill.erase("swap_first")
			overlay.targets = _target_cells(_targets)
			_redraw_board()
			hint_label.text = "选择第一个目标"
			return
		var source := _target_source
		_targets = []
		_pending_skill = {}
		_pending_item = -1
		_target_source = &""
		_state = "menu"
		overlay.targets = []
		if source == &"skill":
			_open_skill_menu(_skill_menu_category)
		elif source == &"item":
			_on_item_pressed()
		else:
			_open_action_menu(active)
	elif popup_panel.visible:
		_close_popup_panel()
		_restore_command_selection()
	elif _state == "select_move":
		if _extra_move_only:
			_end_player_turn()
		else:
			_open_action_menu(active)
	elif _state == "menu" and _moved:
		_undo_player_movement()
	elif _state == "menu":
		_state = "inspect"
		_clear_commands()
		overlay.targets = []
		overlay.reachable = []
		_redraw_board()
	elif _state == "inspect":
		_open_action_menu(active)

func _fade_to(alpha: float, duration: float) -> void:
	black_fade.visible = true
	var tween := create_tween()
	tween.tween_property(black_fade, "modulate:a", alpha, maxf(0.01, duration))
	await tween.finished
	if alpha <= 0.01:
		black_fade.visible = false

## 调试用时间倍速：战斗期间把 Engine.time_scale 抬到 N（默认 1 = 原速）。
## 只压缩播放时长，不改变回合顺序、伤害、命中与奖励。一局 5 回合的普通战斗原速
## 约 2 分钟，整条主线几十场战斗无法在验收里跑完。
func _start_speed_scale() -> void:
	_speed_before_battle = Engine.time_scale
	if _debug_speed > 1.0:
		Engine.time_scale = _debug_speed

func _end_speed_scale() -> void:
	Engine.time_scale = _speed_before_battle

func _delay(seconds: float) -> void:
	var remaining := maxf(0.0, seconds)
	while remaining > 0.0:
		await get_tree().process_frame
		remaining -= get_process_delta_time()

func _play_battle_bgm() -> void:
	# 原版 sub_43CA64 按玩家平均等级挑 23/24/25 号曲目。
	var total := 0
	var count := 0
	for unit in allies:
		total += int(unit.get("level", 1))
		count += 1
	var avg := 1 if count == 0 else int(float(total) / float(count))
	var track := 23
	if avg >= 30:
		track = 25
	elif avg >= 15:
		track = 24
	_battle_bgm = track
	Audio.play_bgm(track, true)

func _restore_scene_bgm() -> void:
	if _battle_bgm < 0:
		return
	_battle_bgm = -1
	var scene_id := GameState.current_scene
	if scene_id >= 0:
		var music := GameState.music_for_scene(scene_id)
		if music >= 0:
			Audio.play_bgm(music, true)
			return
	var fallback := GameData.scene_default_music(scene_id)
	if fallback >= 0:
		Audio.play_bgm(fallback, true)
	else:
		Audio.stop_bgm()

func _cleanup() -> void:
	_battle_generation += 1
	_cancel_camera_follow()
	BATTLE_STATUS_FLOAT.clear(hud_root)
	for child in unit_layer.get_children():
		if child is PetEffectOverlay:
			child.queue_free()
	for unit in units:
		var node: Node = unit.get("node")
		if node != null and is_instance_valid(node):
			node.queue_free()
	units.clear()
	allies.clear()
	enemies.clear()
	_trap_cells.clear()
	_obstacle_cells.clear()
	_obstacle_base_cells.clear()
	_treasure_cells.clear()
	_treasure_revealed = false
	_battle_slots.clear()
	_initial_battle_slot_count = 0
	active = {}
	_occupied.clear()
	_reachable.clear()
	_targets.clear()
	_clear_pad_cursor()
	_pending_skill = {}
	_pending_item = -1
	_skill_menu_category = -1
	_target_source = &""
	_capture_failures.clear()
	_pet_rare_drop_pending = false
	_movement_preview = {}
	_extra_move_only = false
	background.texture = null
	background.visible = false
	if overlay != null:
		overlay.reachable = []
		overlay.targets = []
		overlay.active_cell = Vector2i(-1, -1)
		_redraw_board()
	if hud_root != null:
		for child in hud_root.get_children():
			child.queue_free()
	if cmd_root != null:
		cmd_root.clear()
	popup_panel.clear()
	popup_panel.visible = false
	_popup_kind = &""
	result_root.visible = false
	black_fade.visible = false
	# 行动名框在战斗结束路径上不会回到 _open_action_menu，必须显式复位，
	# 否则下一场开局会带着上一场的「移 動」框且信息栏保持收起。
	_show_action_name("")
	_restore_scene_bgm()
	_state = "idle"
	_fleeing = false
	result_root.reset()
	battle_hud.clear()

func _ai_try_skill(unit: Dictionary, target: Dictionary) -> bool:
	var generation := _battle_generation
	var decision := BattleAI.choose_skill(unit, target, units, _rng)
	if decision.is_empty():
		return false
	_pending_skill = decision["skill"]
	var victim: Dictionary = decision["victim"]
	if victim.is_empty():
		return false
	var old_active := active
	active = unit
	await _execute_skill(victim)
	if generation != _battle_generation:
		return true
	active = old_active
	return true

func _on_command_selected(command: StringName) -> void:
	if _state == "busy":
		return
	match command:
		&"move": _on_move_pressed()
		&"attack": _on_attack_pressed()
		&"skill": _on_skill_pressed()
		&"pet_skills": _open_pet_skill_menu()
		&"item": _on_item_pressed()
		&"defend": _on_defend_pressed()
		&"wait": _on_wait_pressed()
		&"flee": _on_flee_pressed()
		&"escape": _on_flee_pressed()
		_:
			# 技能类别项形如 skill:<组头id>，按该类成员过滤技能列表。
			var cmd := String(command)
			if cmd.begins_with("skill:"):
				var skill_id := int(cmd.substr(6))
				if int(GameData.skill(skill_id).get("sub_count", 0)) == 0:
					_close_popup_panel()
					_choose_skill(skill_id)
				else:
					_open_skill_menu(skill_id)

func _redraw_board() -> void:
	overlay.range_cells = []
	overlay.effect_cells = []
	overlay.effect_targets = []
	if _state in ["select_target", "select_cell"] and not active.is_empty():
		var shape: Dictionary = _pending_skill.get("shape", {})
		if _pending_item >= 0:
			var record := GameData.item(_pending_item)
			var kon_index := int(record.get("tkkon_index", 0))
			if kon_index > 0 and kon_index < GameData.tkkon_records.size():
				shape = GameData.skill_catalog.kon_shape(GameData.tkkon_records[kon_index])
		if shape.is_empty():
			overlay.range_cells = _attack_range_cells(active, _attack_range(active))
		else:
			var radius := maxi(0, int(shape.get("range", 0)))
			if bool(shape.get("diamond", false)):
				overlay.range_cells = _attack_range_cells(active, radius)
				overlay.range_cells.append(active["cell"])
			else:
				overlay.range_cells = overlay.targets.duplicate()
		if overlay.show_hover and overlay.targets.has(overlay.hover):
			var center := _unit_at(overlay.hover)
			if center.is_empty():
				center = {"cell": overlay.hover}
			if shape.is_empty():
				overlay.effect_cells = [overlay.hover]
				overlay.effect_targets = [overlay.hover] if center.has("node") else []
			else:
				var effect_radius := maxi(0, int(shape.get("aoe_radius", 0)))
				var whole := bool(shape.get("whole_field", false)) or bool(shape.get("exclude_center", false))
				for y in 32:
					for x in 32:
						var cell := Vector2i(x, y)
						if cell == overlay.hover or (whole or _grid_dist(overlay.hover, cell) <= effect_radius) \
								and y * 32 + x < _effect_terrain.size() and int(_effect_terrain[y * 32 + x]) == 0:
							overlay.effect_cells.append(cell)
				if bool(shape.get("exclude_center", false)) or int(_pending_skill.get("id", -1)) in [60, 178]:
					overlay.effect_cells.erase(overlay.hover)
				var affected := _compute_skill_effect_targets(active, center, shape,
					bool(_pending_skill.get("heal", false)), int(_pending_skill.get("id", -1)))
				if _pending_item >= 0:
					var record := GameData.item(_pending_item)
					if int(record.get("hp_heal", 0)) > 0 or int(record.get("mp_heal", 0)) > 0:
						affected = [center] if center.has("node") else []
				overlay.effect_targets = _target_cells(affected)
	var treasure_cells: Array[Vector2i] = []
	for treasure: Dictionary in _treasure_cells:
		treasure_cells.append(treasure["cell"])
	overlay.update_markers(_trap_cells, _obstacle_cells, treasure_cells, _treasure_revealed)
	overlay.queue_redraw()

func _end_ai_turn(expected_generation: int = -1) -> void:
	if expected_generation >= 0 and expected_generation != _battle_generation:
		return
	_state = "busy"
	_set_anim(active, "idle")
	_emit_unit_turn_done(expected_generation)
