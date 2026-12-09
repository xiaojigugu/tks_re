class_name MapScene
extends Node2D
## 一张地图的运行时根节点。**每张地图是一个独立场景**（`res://features/world/map/scenes/map_NNN.tscn`），
## 全部继承本文件配的基场景 `res://features/world/map/MapScene.tscn`；换地图 = 换场景实例，
## 不再有「同一个 MapScene 反复 load_scene 改内部状态」这条路径。
##
## 场景就是结构：
##   MapScene (本脚本)
##     FrameSequence   (FrameSequence.gd)  JVG 帧 → SpriteFrames，按块缓存
##     ClickWalk       (MapClickWalk.gd)   原版逐tick点击移动，固定方向/整数路径
##     BackgroundLayer/Background          HD 背景（水彩重绘优先，回落原版 GRP）
##     BackgroundLayer/BackgroundFallback  无图时的纯色底（尺寸=地图尺寸）
##     World/Entities[...]                 本图的实体（烘焙成子场景，编辑器里可见）
##     Camera                              跟随/滑镜/限位
##
## 哪些东西留在代码里、哪些放进 .tscn：
##   · 放进 .tscn：节点树、`scene_id`、`map_size`、每个实体的 `entity_id`
##   · 留在代码：L1/L2 装载、碰撞与寻路、脚本 VM、传送/遇敌判定、相机跟随
##   原因：L1/L2 是原版二进制图层，背景是 2x 水彩图，都不该塞进 206 个场景文件里
##   重复一遍；而「这张图有哪些实体、多大、编号几」正是场景该表达的东西。
##
## 保真约束（AGENTS.md）：实体、坐标、尺寸全部来自 `assets/data/tkmat.json` 与
## `assets/grp/sc/manifest.json`。.tscn 里的 `map_size` 只是编辑器预览值，
## 运行时以 manifest 为准，不一致会 push_error 报出来（生成器漂移必须可见）。

signal scene_change_requested(scene_id: int, x: int, y: int, direction: int,
	final_x: int, final_y: int)
signal game_over_requested
signal script_dispatch_ready(entity_id: int, revision: int)

const EntityScene := preload("res://features/world/map/entity/MapEntity.tscn")
const PET_FOLLOWER_SCENE: PackedScene = preload("res://features/world/map/PetFollower.tscn")
const SCRIPT_VM_SCENE: PackedScene = preload("res://features/story/script_runtime/ScriptVM.tscn")
const WEATHER_SCENE: PackedScene = preload("res://features/world/map/WeatherOverlay.tscn")
## 不显示天气的场景：片头/过场的纯脚本场景。原版 "Black" 是南华开场，
## 名字不匹配 INDOOR_KEYWORDS 会被判成"户外"，但那里没有真正的户外空间，
## 天气与预报 UI 叠上去只是噪声。以后遇到同类场景往这里加。
const NO_WEATHER_SCENES := ["Black"]
## 全屏 shader 天气舞台（常驻环境天气 + 剧情雨的实际表现层）。
const WEATHER_STAGE_SCENE: PackedScene = preload("res://features/world/map/weather/WeatherStage.tscn")
## 左下角当前天候与时辰。
const WEATHER_HUD_SCENE: PackedScene = preload("res://features/world/map/weather/WeatherForecastHud.tscn")
## 脚本 SetWeather(1, on) 在舞台上的表现：原版只有雨，对应天候 2（暴雨）。
const WEATHER_SCRIPT_RAIN := 2

## 原版主循环一拍 60ms（sub_412BE8 的 0x3C）。
const ENTITY_TICK_SECONDS := 0.06
## 原版 sub_412390 交给 sub_411BA4 的第二个参数：3 拍换一帧。
const CURSOR_FRAME_TICKS := 3

## === 悬停提示（sub_4070E0 + sub_40711C）===
## 几何与配色常量都在 HoverHintLabel（独立场景节点），MapScene 只负责
## 决定「现在该显示哪条文本、鼠标在哪」。

## === 场景参数（由每图的继承场景设置）===
## 原版场景编号（manifest 的 scene_id）。
@export var scene_id: int = -1
## 地图逻辑尺寸。运行时以 manifest 为准，这里只供编辑器预览。
@export var map_size: Vector2 = Vector2.ZERO

## === 注入的 UI（由 Main 在挂载后填写；地图不自己创建 UI）===
var dialogue
var fader
var shop_ui
var battle_ui
var minigame_ui
var ending_ui
var float_text
## 原版指针由 Main 持有一份（Cur.JVG + sub_411BA4/sub_411D18），地图只决定块号。
var game_cursor

## === 节点树（% 唯一名，改名/挪层都不会断）===
@onready var frame_sequence: FrameSequence = %FrameSequence
@onready var click_walk: MapClickWalk = %ClickWalk
@onready var background_layer: Node2D = %BackgroundLayer
@onready var background: Sprite2D = %Background
@onready var background_fallback: ColorRect = %BackgroundFallback
@onready var world: Node2D = %World
@onready var entity_layer: Node2D = %Entities
@onready var camera: Camera2D = %Camera
@onready var speech_bubbles: MapSpeechBubbles = %SpeechBubbles

## === 本图状态 ===
var scene_info: Dictionary = {}
var entities: Dictionary = {}
var player: EntityRoot
var pet_follower: PetFollower
var l1_texture: Texture2D
var l2_image: Image
var l2_bytes: PackedByteArray
var l2_width: int = 0
var l2_height: int = 0

var vm_scripts: Dictionary = {}
## 当前运行中的脚本上下文：同一实体只能有一个 VM，但触发来源可能是
## A 链自动、B 链交互或 B 链传送/事件。结束时必须按启动时的链处理，
## 不能用结束瞬间的当前 A DEFINE 反推来源。
var vm_contexts: Dictionary = {}
var input_locks: Dictionary = {}
var input_locked := false
var completed_type5: Dictionary = {}
## A 链自动脚本的诊断记账。原版真正的重入门控由 cur_A、wait/tick 和脚本 PC
## 决定；该表只保留运行记录，不能用它阻止 End(0) 的合法重入。
var completed_auto: Dictionary = {}
var trigger_armed: Dictionary = {}
var pending_portals: Dictionary = {}
var pending_scene_change: Dictionary = {}
## 自动脚本调度累加器。原版 sub_409618 以 60ms 逻辑拍推进，不能用
## 渲染帧或 0.35s 的扫描间隔代替实体自己的 wait/tick 门控。
## 原版4E7CD0跨地图/同步更新循环共用，不写入存档。
static var _logic_frame_stamp_msec: int = 0
## SANGUO_FIXED_LOGIC=1（影片录制）时改用游戏内时间累加的逻辑拍，见 claim_logic_frame。
var fixed_logic_clock := false
var _logic_accum_msec := 0.0
var _normal_script_tick_running := false
var _script_dispatch_revisions: Dictionary = {}
var _redraw_scripts: Dictionary = {}
var move_target_active := false
## StoryPilot 可在保持外部时间倍率的同时限制实体逻辑拍频率。
## 0 表示沿用 Engine.time_scale。
var logic_scale_cap := 0.0
## 玩家位移的 tick 累加器：原版一拍 60ms 走一格，位移与换帧同步。
var _move_tick_accum := 0.0
## StoryPilot 在降低地图逻辑拍频率后，用这个倍率补回自动寻路的位移速度。
## 普通玩家输入保持 1.0，避免把交互和碰撞逻辑按渲染帧放大。
var debug_walk_speed_multiplier := 1.0
var click_target := Vector2.ZERO
var pending_click_entity := -1
var camera_target: Node2D = null
## 滑镜补间器（Tween）；非空且有效期间暂停跟随。
var camera_tween: Tween = null
var camera_sliding := false
## 相机跟随的平滑速度（引擎 Camera2D.position_smoothing_speed 的参数）。
## 取 9.0 与原版逐帧 `lerp(pos, target, delta*9)` 的时间常数一致。
const CAMERA_SMOOTHING_SPEED := 9.0
var player_act := true
var state_timer := 0.0

@onready var weather_layer: CanvasLayer = %Weather
@onready var weather_stage_host: CanvasLayer = %WeatherStageHost
var weather_overlay: WeatherOverlay
## 全屏 shader 天气舞台；只有真正需要天气时才挂载。
var weather_stage: Node = null
## 左下角天候预报 UI（当前 + 后三个时辰）。
var weather_hud: Node = null
## 环境天气（0=无，1..6 对应原版天候编号），由天气时钟写入。
var ambient_weather := 0
## 剧情强制天气；非 0 时压过 ambient_weather。
var script_weather := 0
## 脚本 SetCursor 的默认块与显隐（原版 0x8242C8 / dword_4E7CF0）。
var _cursor_group := 1
var _cursor_frame := 3
var _cursor_visible := false
var _battle_cursor_suspended := false
var _battle_cursor_was_shown := false
## 悬停提示文字（原版 0x7547F0/0x7547E8/0x7547EC 与 40711C 的绘制）。
## 画布是场景节点（MapScene.tscn 的 HoverHint CanvasLayer/Label），不在脚本里 new。
var _hover_hint_text_current := ""
@onready var _hover_hint_label: HoverHintLabel = %HoverHint
@onready var ambient_layer: MapAmbient = %Ambient
var encounter_cooldowns: Dictionary = {}
var _player_moved_this_tick := false
var battle_requested := false

## 寻路网格：L2 路径线改写后只更新受影响的角色碰撞盒范围。
var _astar: AStarGrid2D = null
var _astar_scene := -1
var _astar_revision := -1
var _l2_revision := 0
var _astar_foot_size := Vector2i.ZERO
var _astar_dirty_tiles: Dictionary = {}
var _astar_full_dirty := false
var _astar_l2_snapshot := PackedByteArray()
## Only the world map is retained between visits; ownership moves to the next map.
static var _world_navigation_cache: Dictionary = {}
var _walk_edge_h := PackedByteArray()
var _walk_edge_v := PackedByteArray()
var _walk_edge_size := Vector2i.ZERO
var _walk_edge_revision := -1
var _cursor_alpha_masks: Dictionary = {}

## 显式天气范围数据：世界地图/户外/室内/无天气；未知场景 fallback 户外并告警。
const WEATHER_SCOPE_PATH := "data/scene_weather_scope.json"
var _weather_scope: Dictionary = {}
var _weather_scope_warned := false

## 保留旧关键字表仅作数据迁移/审查对照，运行时不再用它判断天气范围。
const INDOOR_KEYWORDS := [
	"住所", "住處", "民房", "王殿", "大廳", "客房", "密道", "密室", "主帳", "帳棚",
	"書房", "廂房", "牢房", "酒館", "酒樓", "茶樓", "客棧", "賭場", "天香閣",
	"書店", "藥店", "藥材店", "藥鋪", "武器店", "珠寶店", "飾品店", "馬廄",
	"村長家", "關羽家", "太史慈家", "許褚家", "張角家", "呂布宅府", "劉宅",
	"李府", "魯肅府", "馬良府", "太守府", "內城", "皇宮正殿", "道觀",
	"宗祠", "祠堂", "亭內", "破廟內", "玄穴", "羅浮穴", "括蒼穴", "石陣",
]

## 场景文件路径：每图一个继承场景。
static func scene_path_for(id: int) -> String:
	return "res://features/world/map/scenes/map_%03d.tscn" % id

static func has_scene(id: int) -> bool:
	return ResourceLoader.exists(scene_path_for(id))

func _ready() -> void:
	if not GameState.pet_roster_changed.is_connected(_sync_pet_follower):
		GameState.pet_roster_changed.connect(_sync_pet_follower)

## Main 挂载后注入 UI 依赖（构造期注入，地图不自己去 get_node 找兄弟节点）。
func setup(dialogue_box: Node, fade_node: Node, shop_node: Node = null,
		battle_node: Node = null, minigame_node: Node = null, ending_node: Node = null,
		menu_node: Node = null) -> void:
	dialogue = dialogue_box
	fader = fade_node
	shop_ui = shop_node
	battle_ui = battle_node
	minigame_ui = minigame_node
	ending_ui = ending_node
	# GameMenu/ShopUI 是原版 ShowMenu/BuyMenu 模态的复刻宿主，必须参与
	# ui_modal_open()；否则菜单打开期间 409618 等价物仍在跑实体拍。
	_game_menu = menu_node
	_shop_window = shop_node
	set_process(true)
	set_process_unhandled_input(true)

func _exit_tree() -> void:
	if scene_id == 0 and _astar != null and not _astar_l2_snapshot.is_empty():
		_world_navigation_cache = {"grid": _astar, "l2": _astar_l2_snapshot,
			"foot_size": _astar_foot_size}
		_astar = null
	# 场景实例销毁时，挂起的 VM 与 TalkB await 都不能泄漏到下一张地图。
	_abort_scripts_and_walks()
	vm_scripts.clear()
	vm_contexts.clear()
	_redraw_scripts.clear()
	input_locks.clear()
	input_locked = false
	pet_follower = null
	if speech_bubbles != null and is_instance_valid(speech_bubbles):
		speech_bubbles.clear()
	if GameState.pet_roster_changed.is_connected(_sync_pet_follower):
		GameState.pet_roster_changed.disconnect(_sync_pet_follower)
	_exit_tree_hover_hint()

static func clear_navigation_cache() -> void:
	_world_navigation_cache.clear()

## 进入本图：应用出生点、运行时覆盖、玩家归属、触发布防、相机。
## 这里**不重新装载**背景/实体结构——那些是场景自己带的。
func enter(spawn_pos: Vector2i = Vector2i(-1, -1), spawn_dir: int = 0) -> void:
	if scene_id < 0:
		push_error("MapScene: scene_id not set on %s" % name)
		return
	GameState.current_scene = scene_id
	scene_info = GameData.scene(scene_id)
	_resolve_map_size()
	input_locks.clear()
	input_locked = false
	completed_type5.clear()
	trigger_armed.clear()
	pending_portals.clear()
	pending_scene_change.clear()
	move_target_active = false
	camera_target = null
	_cancel_camera_slide()
	player_act = GameState.player_act
	fixed_logic_clock = OS.get_environment("SANGUO_FIXED_LOGIC") == "1"
	_logic_accum_msec = 0.0

	_setup_background()
	_load_collision_layers()
	_setup_ambient()

	world.y_sort_enabled = true
	entity_layer.y_sort_enabled = true

	_build_entities(spawn_pos, spawn_dir)
	if player == null:
		return
	_sync_pet_follower()

	_debug_dump_pickups()
	_arm_triggers()
	_apply_gate_lines()
	_setup_camera()
	_log_entity_budget()

## manifest 才是地图尺寸的唯一真源；.tscn 的值只用于编辑器预览。
func _resolve_map_size() -> void:
	var declared := Vector2.ZERO
	declared = map_size
	var from_manifest := Vector2(
		int(scene_info.get("width", 640)), int(scene_info.get("height", 480)))
	if declared != Vector2.ZERO and declared != from_manifest:
		push_error("MapScene %d: .tscn map_size %s != manifest %s (regenerate scenes)"
			% [scene_id, str(declared), str(from_manifest)])
	map_size = from_manifest

## 背景：优先 HD 水彩重绘（art/hd/NNN.png|webp），否则回落原版 GRP 底图。
## HD 图按贴图实际尺寸回落到逻辑地图尺寸，而不是固定 0.5：2x 图结果与原来一致，
## 非整 2 倍的水彩图也能铺满而不留黑边、不错位（L1 遮挡与实体坐标都以逻辑尺寸为准）。
func _setup_background() -> void:
	# 地图场景把高清背景直接关联到 Background 节点，编辑器可即时预览。
	# 运行时保留按 scene_id 查找的回退，兼容旧场景和外部生成的地图。
	var hd_texture: Texture2D = background.texture
	if hd_texture == null:
		hd_texture = _load_hd_background(scene_id)
	var bg_texture: Texture2D = hd_texture
	if bg_texture == null and scene_info.has("image"):
		bg_texture = Assets.load_texture("grp/sc/" + String(scene_info.image))
	if bg_texture != null:
		background.visible = true
		background.texture = bg_texture
		background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR \
			if hd_texture != null or scene_id == 0 else CanvasItem.TEXTURE_FILTER_NEAREST
		background.scale = map_size / Vector2(bg_texture.get_width(), bg_texture.get_height())
		background_fallback.visible = false
		return
	background.visible = false
	background.texture = null
	background.scale = Vector2.ONE
	background_fallback.visible = true
	background_fallback.color = Color.BLACK
	background_fallback.size = map_size

## L1 = 遮挡灰度图，L2 = 行走/深度图；两张都统一转 FORMAT_L8，
## 与原版按 `byte ptr` 逐格读取等价。
func _load_collision_layers() -> void:
	l1_texture = null
	l2_image = null
	l2_bytes = PackedByteArray()
	l2_width = 0
	l2_height = 0
	if scene_info.has("l1"):
		var l1_image: Image = Assets.load_image("grp/sc/" + String(scene_info.l1))
		if l1_image != null:
			if l1_image.get_format() != Image.FORMAT_L8:
				l1_image = l1_image.duplicate()
				l1_image.convert(Image.FORMAT_L8)
			l1_texture = ImageTexture.create_from_image(l1_image)
	if scene_info.has("l2"):
		l2_image = Assets.load_image("grp/sc/" + String(scene_info.l2))
		if l2_image != null:
			if l2_image.get_format() != Image.FORMAT_L8:
				l2_image = l2_image.duplicate()
				l2_image.convert(Image.FORMAT_L8)
			l2_width = l2_image.get_width()
			l2_height = l2_image.get_height()
			l2_bytes = l2_image.get_data()

## 实体：场景里已经烘焙好本图的实体节点（每个是 MapEntity.tscn 的实例，带 entity_id），
## 这里只补两件事：① 记录表里属于本图但场景没有的实体（脚本 SetScene 搬过来的）；
## ② 按 GameState 的运行时覆盖重建每个实体的状态。
func _build_entities(spawn_pos: Vector2i, spawn_dir: int) -> void:
	entities.clear()
	var baked := _baked_entity_nodes()
	var records := GameData.scene_entities(scene_id)
	var seen := {}
	for record in records:
		var entity_id := int(record.index)
		var override: Dictionary = GameState.entity_overrides.get(entity_id, {})
		# 原版 sub_40BB70 SetScene：脚本可把实体改挂到别的场景。
		if override.has("scene") and int(override["scene"]) != scene_id:
			var moved = baked.get(entity_id)
			if moved != null:
				entity_layer.remove_child(moved)
				moved.queue_free()
				baked.erase(entity_id)
			continue
		var entity = baked.get(entity_id)
		if entity == null:
			# 场景里没有这条记录（SetScene 搬进来 / 数据新增）→ 运行时补一个实例。
			entity = _spawn_entity_node(entity_id)
			if entity == null:
				continue
		entity.setup(EntityRecord.from_dict(record), self, frame_sequence)
		if entity_id != 0:
			_apply_entity_override(entity)
		else:
			_apply_hero_override(entity)
			# 40C044 changes #0's collision size and pixel budget before
			# mounting a map. An older runtime snapshot must not undo it.
			var world_map := scene_id == 0 or scene_id == 201
			entity.record.box.size = Vector2(5, 5) if world_map else Vector2(18, 16)
			entity.record.raw[20] = int(entity.record.box.size.x)
			entity.record.raw[21] = int(entity.record.box.size.y)
			entity.record.raw[50] = 10 if world_map else 8
			entity.set_map_position(entity.position)
		entities[entity_id] = entity
		seen[entity_id] = true
	# 场景里烘焙了、但记录表里不属于本图的实体（数据侧已被移走）：清掉孤儿节点。
	for entity_id in baked.keys():
		if seen.has(entity_id):
			continue
		var orphan = baked[entity_id]
		entity_layer.remove_child(orphan)
		orphan.queue_free()

	# 原版 dword_755B5C：受控实体由 SetPlayer 写入、由 41103C 读档定位，未必是 #0。
	# 化妆后大地图会 SetPlayer(448)、三王回归 SetPlayer(1758)，之后脚本再 SetPlayer(0) 切回。
	var chosen: int = GameState.controlled_entity
	player = entities.get(chosen)
	if player == null:
		# 受控实体不在本场景（脚本切场景后还没执行 SetPlayer）时回落到 #0。
		player = entities.get(0)
		chosen = 0
	if player == null:
		push_error("MapScene: scene %d has no player entity" % scene_id)
		return
	GameState.controlled_entity = chosen
	if spawn_pos.x >= 0:
		player.set_map_position(spawn_pos)
	if spawn_dir >= 1 and spawn_dir <= 8:
		player.set_direction_value(spawn_dir)

## 场景里烘焙的实体节点（entity_id >= 0 的 MapEntity 实例）。
func _baked_entity_nodes() -> Dictionary:
	var baked := {}
	for child in entity_layer.get_children():
		var id := int(child.get("entity_id"))
		if id < 0:
			continue
		if GameData.entity(id).is_empty():
			# 数据里没有这条记录：烘焙节点是脏数据，直接丢掉。
			push_warning("MapScene %d: baked entity %d has no TKMat record" % [scene_id, id])
			entity_layer.remove_child(child)
			child.queue_free()
			continue
		baked[id] = child
	return baked

func _spawn_entity_node(entity_id: int) -> EntityRoot:
	var entity: EntityRoot = EntityScene.instantiate()
	entity.name = "Entity%d" % entity_id
	entity.entity_id = entity_id
	entity_layer.add_child(entity)
	return entity

## 原版 #0 是全局实体，脚本用 SetVisible(0,*)/Disable(0)/Enable(0) 改它的可见与启用
## 状态；这些状态必须跨场景生效（开场召唤前就是隐藏的）。
func _apply_hero_override(entity: EntityRoot) -> void:
	if not GameState.entity_overrides.has(0):
		return
	var hero_override: Dictionary = GameState.entity_overrides[0]
	var restored_runtime := _apply_runtime_override(entity, hero_override, true)
	if hero_override.has("cha_pic") \
		and not _runtime_cha_pic_matches(hero_override, restored_runtime):
		entity.set_cha_pic(int(hero_override["cha_pic"]))
	if hero_override.has("visible"):
		entity.set_entity_visible(bool(hero_override["visible"]))
	if hero_override.has("enabled"):
		entity.set_entity_enabled(bool(hero_override["enabled"]))

func _apply_runtime_override(entity: EntityRoot, override: Dictionary,
		allow_other_scene: bool = false) -> bool:
	if not override.has("runtime_raw"):
		return false
	var runtime_scene := int(override.get("runtime_scene", -1))
	if not allow_other_scene and runtime_scene >= 0 and runtime_scene != scene_id:
		return false
	var values = override.get("runtime_raw", [])
	if values is Array and values.size() >= 96:
		entity.apply_runtime_raw(values)
		if override.has("script_define_id"):
			entity.record.script_define_id = int(override.script_define_id)
		entity.record.script_pc_layout = int(override.get("script_pc_layout",
			ScriptVM.PC_LAYOUT_LEGACY if override.has("script_define_id") else ScriptVM.PC_LAYOUT_ORIGINAL))
		return true
	return false

func _runtime_cha_pic_matches(override: Dictionary, restored_runtime: bool) -> bool:
	if not restored_runtime:
		return false
	var values = override.get("runtime_raw", [])
	return values is Array and values.size() > 51 \
		and int(values[51]) == int(override.get("cha_pic", -1))

func _debug_dump_pickups() -> void:
	if OS.get_environment("SANGUO_MAP_DEBUG") != "1":
		return
	for entity in entities.values():
		if entity.entity_type != 110:
			continue
		print("[map] pickup ", entity.entity_id, " pos=", entity.position,
			" visible=", entity.visible, " taken=", entity.pickup_taken,
			" glint=", entity.glint != null,
			" glint_vis=", entity.glint.visible if entity.glint != null else false,
			" glint_pos=", entity.glint.global_position if entity.glint != null else Vector2.ZERO,
			" tex=", entity.glint.texture.get_size() if entity.glint != null and entity.glint.texture != null else Vector2.ZERO)

## 出生点已经在盒子里时 armed=false：必须走出再走进才触发（原版行为）。
func _arm_triggers() -> void:
	var foot := _player_foot_rect()
	for entity in entities.values():
		if entity.entity_type == 10 or entity.entity_type == 15:
			trigger_armed[entity.entity_id] = not _trigger_rect(entity).intersects(foot)
		elif entity.entity_type == 16:
			encounter_cooldowns[entity.entity_id] = entity.record.encounter_initial_cooldown

func _setup_camera() -> void:
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(map_size.x)
	camera.limit_bottom = int(map_size.y)
	# 跟随用引擎平滑；进入地图的第一帧直接贴住玩家，不要从上一个场景的位置滑过来。
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = CAMERA_SMOOTHING_SPEED
	camera.process_callback = Camera2D.CAMERA2D_PROCESS_IDLE
	camera.global_position = player.global_position
	camera.make_current()
	camera.reset_smoothing()

func _log_entity_budget() -> void:
	if OS.get_environment("SANGUO_MAP_DEBUG") != "1":
		return
	print("[map] scene=", scene_id, " entities=", entities.size(),
		" baked=", entity_layer.get_child_count(), " size=", map_size)

func _load_hd_background(id: int) -> Texture2D:
	for ext in ["png", "webp"]:
		var path := "res://art/hd/%03d.%s" % [id, ext]
		if not ResourceLoader.exists(path):
			continue
		return load(path) as Texture2D
	return null

func _is_outdoor() -> bool:
	_ensure_weather_scope()
	var id := int(scene_id)
	if (_weather_scope.get("world_maps", []) as Array).has(id):
		return true
	if (_weather_scope.get("weatherless", []) as Array).has(id):
		return false
	if (_weather_scope.get("indoor", []) as Array).has(id):
		return false
	if (_weather_scope.get("outdoor", []) as Array).has(id):
		return true
	# 未知/新增场景：按显式 fallback（默认户外），只告警一次，不静默漏掉天气。
	if not _weather_scope_warned:
		_weather_scope_warned = true
		push_warning("MapScene: scene %d not in weather scope; fallback=%s" % [id, String(_weather_scope.get("unknown_fallback", "outdoor"))])
	return String(_weather_scope.get("unknown_fallback", "outdoor")) == "outdoor"

func _ensure_weather_scope() -> void:
	if not _weather_scope.is_empty():
		return
	var raw: Variant = Assets.load_json(WEATHER_SCOPE_PATH)
	_weather_scope = raw if raw is Dictionary else {}
	if not _weather_scope.is_empty():
		for key in ["world_maps", "outdoor", "indoor", "weatherless"]:
			var values: Array = []
			for value in _weather_scope.get(key, []):
				values.append(int(value))
			_weather_scope[key] = values
	if _weather_scope.is_empty():
		push_warning("MapScene: missing/invalid %s; fallback outdoor" % WEATHER_SCOPE_PATH)
		_weather_scope = {"unknown_fallback": "outdoor", "world_maps": [0, 201], "indoor": [], "outdoor": []}

func _setup_ambient() -> void:
	var outdoor := _is_outdoor()
	ambient_layer.configure(outdoor)
	# 天气舞台只挂在真正的户外地图：室内、以及片头/过场脚本场景都不建这层。
	if not outdoor or _is_weatherless_scene():
		ambient_weather = 0
		_refresh_weather()
		return
	_setup_weather_stage()
	_setup_weather_hud()
	ambient_weather = _clock_weather()
	_refresh_weather()
	if not Weather.weather_changed.is_connected(_on_weather_changed):
		Weather.weather_changed.connect(_on_weather_changed)

## 天气时钟的当前天气；时钟不可用时退回「无天气」。
func _setup_weather_hud() -> void:
	if weather_hud != null:
		return
	weather_hud = WEATHER_HUD_SCENE.instantiate()
	add_child(weather_hud)
	weather_hud.refresh_forecast(Weather.forecast() if Weather != null else [])

## 片头/过场场景：有场景图但没有可走的户外空间，不挂天气。
func _is_weatherless_scene() -> bool:
	return NO_WEATHER_SCENES.has(String(scene_info.get("name", "")))

func _clock_weather() -> int:
	if Weather == null:
		return 0
	return Weather.current_weather()

func _on_weather_changed(weather: int) -> void:
	# 预报 UI 始终跟随时钟，剧情强制天气只拦"环境天气上屏"这一层。
	if weather_hud != null and Weather != null:
		weather_hud.refresh_forecast(Weather.forecast())
	# 剧情强制天气期间，环境天气的推移不改屏幕上的表现。
	if script_weather > 0:
		ambient_weather = weather
		return
	set_ambient_weather(weather)

## 原版 sub_411BA4 的脚本入口：SetCursor(组, 帧, 显隐)。
## 逐条对照 0x40F422：`sub_411BA4(脚本参数2, 脚本参数3)` 写块号与换帧间隔，
## 紧接着 `sub_411C0C(脚本参数4)` 写 dword_4E7CF0 = 指针显隐。
## 所以脚本里的 1 只是「箭头块」，真正决定块号的是 sub_412390 每帧的悬停判定；
## 剧情里 SetCursor(1,3,0) 的目的是**收起指针**（过场动画不需要指针），
## 成对的 SetCursor(1,3,1) 再打开。
func set_walk_cursor(group: int, frame: int, visible: bool) -> void:
	if group >= 0:
		_cursor_group = group
	_cursor_frame = frame
	_cursor_visible = visible
	if game_cursor != null:
		game_cursor.set_shown(visible)
		if visible and group >= 0:
			game_cursor.set_block(group, maxi(1, frame))

func _process(delta: float) -> void:
	if player == null:
		return
	_debug_dump_ani()
	_update_camera(delta)
	var talk_b_waiting := speech_bubbles != null \
		and speech_bubbles.is_waiting_for_talk_b()
	if _redraw_scripts.is_empty() and claim_logic_frame():
		if _normal_script_tick_running:
			if talk_b_waiting:
				# 40AEF4 keeps calling 40944C while its owner interpreter is
				# suspended. This nested pass uses the shared clock and the
				# redraw scheduler gates, without running triggers or movement.
				await _run_talk_b_refresh_tick()
			elif _has_menu_talk_refresh_waiter():
				await _run_menu_talk_refresh_tick()
		else:
			var before_movement := player.position
			if walk_in_progress():
				_advance_debug_walk(ENTITY_TICK_SECONDS)
			else:
				_handle_player_movement(ENTITY_TICK_SECONDS)
			_player_moved_this_tick = player.position != before_movement
			if not ui_modal_open() \
					and not (dialogue != null and dialogue.visible):
				speech_bubbles.advance(ENTITY_TICK_SECONDS)
			await _run_auto_scripts(ENTITY_TICK_SECONDS)
			_update_triggers()
			_update_encounters(ENTITY_TICK_SECONDS)
	_handle_skip(delta)
	_update_walk_cursor(delta)
	state_timer += delta
	if state_timer >= 0.4:
		state_timer = 0.0
		# 存档里的玩家坐标应取自受控实体，而不是永远取 #0。
		var protagonist = player if player != null and is_instance_valid(player) else entities.get(0)
		if protagonist != null and is_instance_valid(protagonist):
			GameState.player_pos = Vector2i(roundi(protagonist.position.x), roundi(protagonist.position.y))
			GameState.player_dir = protagonist.direction

## 原版 TalkA/40A220 的非阻塞气泡入口。
## ScriptVM 只负责命令语义，节点生命周期与绘制由场景中的 SpeechBubbles 组件维护。
func show_speech_bubble(speaker: Node2D, text_id: int, style: int = 1,
		side: int = -1, life_ticks: int = 0) -> void:
	if speech_bubbles == null or not is_instance_valid(speech_bubbles):
		return
	speech_bubbles.show_bubble(speaker, text_id, style, side, life_ticks)

## TalkB/SetTalkB 使用独立的原版 pool 1（16 槽），由 DoTalkB/40AEF4 确认清池。
func show_talk_bubble(speaker: Node2D, text_id: int, style: int = 1,
		side: int = -1) -> void:
	if speech_bubbles == null or not is_instance_valid(speech_bubbles):
		return
	speech_bubbles.show_bubble(speaker, text_id, style, side, 0, 1)

func cancel_talk_b_wait() -> void:
	if speech_bubbles != null and is_instance_valid(speech_bubbles):
		speech_bubbles.cancel_talk_b()

func _debug_dump_ani() -> void:
	if OS.get_environment("SANGUO_ANI_DEBUG") != "1" or Engine.get_process_frames() % 20 != 0:
		return
	for entity in entities.values():
		if entity.entity_type == 200 and entity.use_ani:
			print("[ani] id=", entity.entity_id, " ani=", entity.ani_block, " local=", entity.ani_local,
				" frame=", entity.frame_index, " range=", entity.ani_start, "-", entity.ani_end,
				" enabled=", entity.enabled_state)

## 原版 sub_412390 的指针块选择（逐分支对照 0x412390..0x412523）：
##
##   0x4123A0  id = sub_410B74(2)            # 拾取缓冲 + bbox 兜底命中
##   0x4123AC  mask = L2[鼠标世界格]          # 同一时刻取网格值
##   0x4123D8  0x8242BC = -1 / 0x8242C0 = mask
##   0x4123F0  if (id < 0) goto 0x4124EE
##
##   命中分支：
##     0x412417 if !(flags & 1)          → 0x412511（保持块号，不动）
##     0x412438 if type == 10 && d62 > 0 → 块 0（禁止符：门是锁着的）
##     0x41246E if (flags & 8) && d23>0  → sub_4070E0 显示提示文字
##     0x41249D if d8 != 0               → 用 d8 作块号（0x4124B3）
##     0x4124C3 switch(type)：5/20/110/200 → 0x4124E2 记下命中
##                           其它        → 0x412511
##
##   未命中分支（0x4124EE）：
##     if (0x8242C0 > 0) → 请求块 1（箭头）
##     else if (0x8242C0 == 0) → 块 0（禁止符：鼠标压在不可走地面）
##
## 最后 `sub_411BA4(块号, 3)`。隐藏物品 type 110 的 d8 恒为 4 → Cur.JVG 块 4
## = 张手抓取样式，这就是原版「移到可捡的东西上会变成抓取手势」的来源。
func _update_walk_cursor(delta: float) -> void:
	if game_cursor == null or player == null:
		return
	# 结局自循环在 ui_modal_open() 里也算模态，必须排在它前面：
	# 4128C4 的结局循环仍调用 411D18 画 Cur 第10块，指针不能按菜单那套收起。
	if ending_ui != null and is_instance_valid(ending_ui) and ending_ui.visible:
		# 4128C4：结局自循环使用 Cur 第10块，间隔3。
		game_cursor.set_block(10, 3)
		game_cursor.set_shown(true)
		_clear_hover_hint()
		return
	if ui_modal_open():
		game_cursor.set_shown(false)
		_clear_hover_hint()
		return
	if dialogue != null and dialogue.visible:
		# 对话框也是原版自循环模态（40A518），它不调用 412390，提示不会再被写；
		# 指针本身由对话框自己的绘制流程画，这里只管收提示。
		_clear_hover_hint()
		return
	game_cursor.set_shown(true)
	var battle_open: bool = battle_requested or (battle_ui != null \
		and is_instance_valid(battle_ui) and battle_ui.visible)
	if battle_open:
		if not _battle_cursor_suspended:
			_battle_cursor_was_shown = game_cursor.shown
			_battle_cursor_suspended = true
		if game_cursor.shown:
			game_cursor.set_shown(false)
		_clear_hover_hint()
		return
	if _battle_cursor_suspended:
		game_cursor.set_shown(_battle_cursor_was_shown)
		_battle_cursor_suspended = false
	var screen: Vector2 = game_cursor.mouse_position()
	var mouse := _screen_to_world(screen)
	var mask := l2_at(int(mouse.x), int(mouse.y)) if not l2_bytes.is_empty() else 1
	var hit := _cursor_hit_entity(mouse)
	var block := -1
	## 只有走到原版 0x412460 提示分支的实体才允许显示提示：
	## flags&1 为 0 时 0x412417 直接跳到 0x412511，封锁中的门 0x412438 直接跳到
	## 0x4124B7，两者都在提示分支之前，原版对它们不显示提示。
	var hint_entity: EntityRoot = null
	if hit == null:
		# 0x4124EE 起：没有实体时，只有「脚下是可行走格」才用箭头，否则禁止符。
		block = 1 if mask > 0 else 0
	else:
		var entity = hit
		if (entity.record.flags & 1) == 0:
			block = -1
		elif entity.entity_type == 10 and entity.record.gate_block_mode > 0:
			block = 0
		else:
			hint_entity = entity
			var cid: int = entity.record.cursor_id
			var takeable: bool = [5, 20, 110, 200].has(entity.entity_type)
			if cid != 0:
				block = cid
			elif takeable:
				block = 1
			else:
				block = -1
	if block >= 0:
		game_cursor.set_block(block, CURSOR_FRAME_TICKS)
	if hint_entity != null:
		_hover_hint(hint_entity)
	else:
		# 0x4123D8 的 FUN_004070d8 与本帧未命中：提示立即清空。
		_clear_hover_hint()

## 原版 0x41246E 的提示分支：`(flags & 8) != 0 && d23 != 0` → sub_4070E0(d23)。
## flags 位与 d23 都是记录里的原始值，**不做任何兜底**。
## 实测 395 个门：flags 分布 15(371)/14(6)/13(3)/12(7)/3(2)/2(1)/0(3)/16391/65551。
## 其中 14 = 0b1110、13 = 0b1101、12 = 0b1100 **都含 bit3(0x8)**；真正没有 bit3 的
## 只有 3/2/0/16391 这 7 个，而它们的 d23 也都是 0。也就是说数据里「d23>0 但
## flags 缺 bit3」的门一个都没有（388 个有 d23 的门全部带 bit3），
## 所以两个条件在原始数据上等价；这里仍按原版两条独立判断实现，
## 脚本 SetHint(id, hint, 0) 清掉 bit3 时提示必须立刻消失。
func _hover_hint(entity: EntityRoot) -> void:
	var flags := int(entity.record.flags)
	if (flags & 8) == 0:
		_clear_hover_hint()
		return
	var hint: int = entity.record.hint_id
	if hint <= 0:
		_clear_hover_hint()
		return
	entity.set_hint(hint, true)
	var text := _hover_hint_text(hint)
	if text.is_empty():
		_clear_hover_hint()
		return
	_show_hover_hint(text, entity.cursor_id == 3)

## 4070E0 的 hint 是 TKT id，4067E8 在 TKTalk.txt 的 id 表里查表后返回字符串指针。
## 门的 d23 实测 100..288，全部能在 `assets/text/tkt_sc_by_id.json` 里查到目的地
## 场景名（d23=103 → 「左慈仙人的小屋」，d23=100 → 「大地图」）。
## 注意**不能**用 scene_id+300 反推：395 个门的 hint 与 300+target_scene 全不相等。
func _hover_hint_text(hint: int) -> String:
	# TKT 文本可能带换行/控制码；提示条只画第一行（原版 40711C 也是单行底框）。
	var text := GameData.display_text_raw(hint)
	if text.contains("\n"):
		text = text.split("\n")[0]
	return text.strip_edges()

## 4070E0 写 0x7547F0/0x7547E8/0x7547EC；40711C 再据此布局底框与文字。
## 鼠标屏幕坐标由 GameCursor 提供（与指针绘制的同一套换算），
## x 以鼠标为中心、y 取鼠标上方 0x20 像素——几何全在 HoverHintLabel 里。
func _show_hover_hint(text: String, avoid_portal_cursor: bool = false) -> void:
	if _hover_hint_label == null:
		return
	_hover_hint_label.place_at(game_cursor.mouse_position(), text, avoid_portal_cursor)
	_hover_hint_text_current = text

## 鼠标离开实体 / 打开模态 / 换图时清空（对应 4123D8 的 FUN_004070d8 写 0x7547F0=0）。
func _clear_hover_hint() -> void:
	_hover_hint_text_current = ""
	if _hover_hint_label != null:
		_hover_hint_label.clear()

## 场景销毁时只清文本：提示画布是 MapScene.tscn 的固定节点，随场景一起释放。
func _exit_tree_hover_hint() -> void:
	_hover_hint_text_current = ""
	if _hover_hint_label != null and is_instance_valid(_hover_hint_label):
		_hover_hint_label.clear()

## 原版 0x824280/0x824284 = 视口原点 + 鼠标客户区坐标（sub_406CE0 每帧重算）。
## 这里用同一个换算：屏幕点 → 世界点，命中判定与渲染用的是同一套坐标。
func _screen_to_world(screen: Vector2) -> Vector2:
	if camera == null:
		return screen
	var center: Vector2 = camera.get_screen_center_position()
	var viewport := get_viewport()
	if viewport == null:
		return screen
	var half: Vector2 = viewport.get_visible_rect().size * 0.5
	return center + (screen - half)

## 原版 sub_410B74(2) 的命中判定（逐条对照 0x410BC8..0x410E12）：
##   缓冲 id = word_78E276[640*Y + X]（sub_406864 逐像素写入的实体索引）
##   自可见列表**末位向前**遍历（末位 = 最后绘制 = 最靠前）：
##     · list[i] == 缓冲 id → 直接命中
##     · 否则若 d9(anim_set) == 0（该实体**没有**精灵，没写进拾取缓冲）
##       且 (flags & 1) && (flags & 4) 且 bbox 含鼠标世界坐标
##       且 d23(掩码帧) <= 0 或 L2[掩码] == d23 → 命中
## 也就是说：**有精灵的实体只认逐像素拾取缓冲**（透明像素点不到），
## 无精灵的实体（type 5/10/15/16/110）才用 bbox 兜底。
## 这里用同样两条路径：有精灵→按 sprite 不透明像素判定；无精灵→bbox。
func _cursor_hit_entity(mouse: Vector2) -> EntityRoot:
	var portal := _cursor_hit_portal(mouse)
	if portal != null:
		return portal
	var ordered: Array = []
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity):
			continue
		if _cursor_hits(entity, mouse):
			ordered.append(entity)
	ordered.sort_custom(_cursor_order_before)
	# 原版从末位（最前）向前找第一个命中。
	return ordered.back() if not ordered.is_empty() else null

## 原版 sub_405CBC/sub_406444 的排序键：(d29, 背景/普通/前景, pos_y)。
## 全部 TKMat 的 d29 实测恒为 0，故主键退化；这里照抄三段键保证顺序一致。
func _cursor_order_before(a: EntityRoot, b: EntityRoot) -> bool:
	var la: int = a.record.sort_layer
	var lb: int = b.record.sort_layer
	if la != lb:
		return la < lb
	var ga := _cursor_layer_group(a)
	var gb := _cursor_layer_group(b)
	if ga != gb:
		return ga < gb
	return a.position.y < b.position.y

## 0=背景层(flags&0x1000 最先画)、1=普通、2=前景层(flags&0x2000 最后画)。
func _cursor_layer_group(entity: EntityRoot) -> int:
	var flags := int(entity.record.flags)
	if (flags & 0x1000) != 0:
		return 0
	if (flags & 0x2000) != 0:
		return 2
	return 1

## 单个实体的命中判定，按原版两条路径：
##   · 有精灵（d9 != 0）→ 走拾取缓冲语义：必须是**不透明像素**
##   · 无精灵（d9 == 0）→ bbox + flags + d23 掩码
## 另外原版先把 (flags & 1) 与 (flags & 4) 两个位都置位的实体才写进拾取缓冲，
## 所以有精灵而这两位不全的实体，缓冲区里根本没有它。
func _cursor_hits(entity: EntityRoot, mouse: Vector2) -> bool:
	var flags := int(entity.record.flags)
	if (flags & 1) == 0:
		return false
	var anim_set: int = entity.record.anim_set
	if anim_set != 0:
		# 有精灵：只认不透明像素（等价于原版逐像素拾取缓冲）。
		if (flags & 4) == 0:
			return false
		return _sprite_pixel_hit(entity, mouse)
	# 无精灵：原版 bbox 兜底，同样要求 flags & 4。
	if (flags & 4) == 0:
		return false
	if _point_in_entity_box(entity, mouse):
		# 原版 0x410CD6：`d50 > 0` 时还要求 L2 掩码值 == d50（0x4E700C 里的索引是 50，
		# 不是 d23——d23 是 hover 提示 id，走的是另一条 0x412482 分支）。
		var mask_id: int = entity.record.depth_condition
		if mask_id > 0 and not l2_bytes.is_empty():
			if l2_at(int(mouse.x), int(mouse.y)) != mask_id:
				return false
		return true
	# 原版 410B74 到此为止（bbox 不含就判否）。bbox 之外只剩一条**复刻端**
	# 补偿路径：复刻端给隐藏物品新画了高光，而高光通常画在 bbox 上方，
	# 玩家点「看得见的高光」会落进这个缝隙里（BUG：#809 因此永远点不到）。
	# 详细依据见 _glint_world_rect；非高光实体在这里立即返回，原版语义不动。
	if not entity._shows_pickup_glint():
		return false
	return _glint_world_rect(entity).has_point(mouse)

## 精灵不透明像素判定：把鼠标世界坐标换算到当前帧贴图的像素坐标再取 alpha。
## AnimatedSprite2D 没有 texture 属性，要经 sprite_frames 取当前帧的纹理。
func _current_frame_texture(entity: EntityRoot) -> Texture2D:
	var spr: AnimatedSprite2D = entity.sprite
	if spr == null or spr.sprite_frames == null:
		return null
	if not spr.sprite_frames.has_animation(spr.animation):
		return null
	var count: int = spr.sprite_frames.get_frame_count(spr.animation)
	if count <= 0:
		return null
	return spr.sprite_frames.get_frame_texture(spr.animation, clampi(spr.frame, 0, count - 1))

func _sprite_pixel_hit(entity: EntityRoot, mouse: Vector2) -> bool:
	var tex: Texture2D = _current_frame_texture(entity)
	if tex == null:
		# 原版有精灵但没有绘制像素时，拾取缓冲里也没有该实体。
		return false
	# 大部分实体远离鼠标，不需要从渲染服务器读取贴图像素。
	var local := entity.sprite.to_local(mouse) - entity.sprite.offset
	var texture_size := tex.get_size()
	if entity.sprite.centered:
		local += texture_size * 0.5
	if local.x < 0.0 or local.y < 0.0 or local.x >= texture_size.x or local.y >= texture_size.y:
		return false
	# Extracted JVG frame textures are immutable; keep only one bit per pixel.
	var alpha: BitMap = _cursor_alpha_masks.get(tex)
	if alpha == null:
		var img: Image = tex.get_image()
		if img == null:
			return false
		if img.is_compressed() and img.decompress() != OK:
			return false
		alpha = BitMap.new()
		alpha.create_from_image_alpha(img, 0.0)
		_cursor_alpha_masks[tex] = alpha
	var image_size := alpha.get_size()
	# AnimatedSprite2D.offset仍是原版帧左上角偏移，节点原点是角色脚底。
	var px := int(floor(local.x * float(image_size.x) / maxf(1.0, float(tex.get_width()))))
	var py := int(floor(local.y * float(image_size.y) / maxf(1.0, float(tex.get_height()))))
	if px < 0 or py < 0 or px >= image_size.x or py >= image_size.y:
		return false
	if entity.sprite.flip_h:
		px = image_size.x - 1 - px
	if entity.sprite.flip_v:
		py = image_size.y - 1 - py
	return alpha.get_bit(px, py)

## 光标命中矩形。原版 sub_410B74 的 bbox 兜底读的就是 d18..d21（世界坐标碰撞盒），
## type 110 没有精灵可采样，统一用它，命中范围才和原版一致。
func _cursor_rect(entity: EntityRoot) -> Rect2:
	return _entity_box_rect(entity)

func _point_in_entity_box(entity: EntityRoot, point: Vector2) -> bool:
	var box := _entity_box_rect(entity)
	# 原版410B74用<=比较右/下边界；Rect2.has_point排除这两条边。
	return point.x >= box.position.x and point.y >= box.position.y and point.x <= box.end.x and point.y <= box.end.y

## 高光的世界矩形：只给「复刻端新增了高光」的实体做命中补偿。
##
## 依据（为什么原版没有可对照的矩形）：
##   · 原版 sub_410B74 的 bbox 兜底读 d18..d21，即 TKMat 的碰撞盒；#809 的盒子是
##     (545,248,40,24) → 世界坐标 x 545..585、y 248..272，实体 position=(565,260)
##     正好是盒子中心。
##   · 高光是**复刻端新增的表现**：原版 type110（408B30 无任何绘制调用，d9 恒 0）
##     和隐形脚本物品（DEFINE 只跑 GetItem/Disable）都不画东西，原版命中语义里
##     根本没有「高光」这个概念（见 EntityRoot._setup_glint 的逆向说明）。
##     所以这里不存在「原版高光矩形」可以对齐，只能按复刻端实际画出来的东西算。
##   · MapEntity.tscn 的 Glint 是 position=(0,-14)、21×21 贴图 → 世界中心
##     (565,246)、纵向 235.5..256.5，整块落在 bbox（y 248..272）**上方**；
##     点高光中心 (565,246) 时 bbox 判否，#809 永远点不到。
## 结论：对这些实体把命中区取「bbox ∪ 高光矩形」——画出来的东西必须可点；
## 其它实体（门 / NPC / 有精灵物件）完全保持原版 bbox / 逐像素语义不变。
##
## 尺寸用 Glint 的**基准贴图尺寸**（21×21）：呼吸动画只改 scale/rotation，
## 若把 scale 乘进去，命中区会随呼吸缩到 0.8（≈16.8px）；基准尺寸是
## 「看得见的那块区域」的下限。旋转（±0.12rad 摆动）仍按实际全局变换换成
## 轴对齐包围盒，保证高光转到哪边都能点。
func _glint_world_rect(entity: EntityRoot) -> Rect2:
	var glint: Sprite2D = entity.glint
	if glint == null or not is_instance_valid(glint):
		return Rect2()
	# 只认真正画出来的高光：拾取完成 / 实体被 Disable / 被设为不可见后
	# glint 会灭（见 EntityRoot.mark_pickup_taken / set_entity_enabled），
	# 这时不该再留一块看不见的命中区在原处。
	if not glint.is_visible_in_tree():
		return Rect2()
	var texture: Texture2D = glint.texture
	var half: Vector2 = (texture.get_size() if texture != null else Vector2(21.0, 21.0)) * 0.5
	# Glint 在场景里是默认 centered=true 的 Sprite2D，贴图以节点原点为中心。
	var xform := glint.get_global_transform()
	# 只取方向（normalized 掉呼吸动画的 scale），rotation 生效、scale 不生效。
	var axis_x := xform.x.normalized()
	var axis_y := xform.y.normalized()
	if axis_x == Vector2.ZERO:
		axis_x = Vector2.RIGHT
	if axis_y == Vector2.ZERO:
		axis_y = Vector2.DOWN
	var extent := Vector2(
		absf(axis_x.x) * half.x + absf(axis_y.x) * half.y,
		absf(axis_x.y) * half.x + absf(axis_y.y) * half.y)
	var center: Vector2 = glint.global_position
	return Rect2(center - extent, extent * 2.0)

func _entity_box_rect(entity: EntityRoot) -> Rect2:
	var box: Rect2 = entity.record.box
	if box.size.x <= 0 or box.size.y <= 0:
		return Rect2(entity.position - Vector2(16, 14), Vector2(32, 28))
	return box

## 相机跟随用 Camera2D 自带的平滑（`position_smoothing_enabled`），
## 不再每帧手算 `lerp(pos, target, delta*9)`。
##
## 做法：相机不是自己追坐标，而是被放在**跟随目标节点的位置**上——
## 每帧把 `camera.global_position` 设成目标的当前位置，由引擎在两次赋值之间做平滑。
## 这样「跟随玩家」与「脚本 SetCameraTarget 跟随别的实体」是同一套代码，
## 且平滑速度是引擎参数（`position_smoothing_speed`）而不是埋在业务逻辑里的魔数。
##
## 脚本 `SetCameraPos` 要瞬时定位，所以那种情况调用 `reset_smoothing()` 复位；
## `SlideCamera` 则用 Tween 显式补间，期间暂停跟随，二者互不叠加。
func _update_camera(_delta: float) -> void:
	if camera == null or camera_sliding:
		return
	var target_node: Node2D = camera_target if camera_target != null and is_instance_valid(camera_target) else player
	if target_node == null:
		return
	camera.global_position = target_node.global_position

func set_camera_target(entity_id: int) -> void:
	if entity_id <= 0:
		camera_target = null
		return
	camera_target = entities.get(entity_id)

## 原版 SetCameraPos：瞬时定位，取消正在进行的滑镜。
func set_camera_position(x: float, y: float) -> void:
	if camera == null:
		return
	_cancel_camera_slide()
	camera.global_position = Vector2(x, y)
	# 原版 SetCameraPos 是瞬时定位：不要让内置平滑把这一步变成滑动。
	camera.reset_smoothing()

## 原版 SlideCamera(x, y, frames)：按原版帧数补间到目标点。
## 用 Tween（引擎补间器）代替手写 weight 累加。
func slide_camera(x: float, y: float, frames: int) -> void:
	if camera == null:
		return
	_cancel_camera_slide()
	var duration := maxf(0.05, float(maxi(1, frames)) / 60.0)
	camera_sliding = true
	camera_tween = create_tween()
	camera_tween.tween_property(camera, "global_position", Vector2(x, y), duration)
	await camera_tween.finished
	camera_sliding = false
	# 补间把相机带到了目标点；复位平滑，避免下一帧跟随又从头插值一次。
	camera.reset_smoothing()

func _cancel_camera_slide() -> void:
	camera_sliding = false
	if camera_tween != null and camera_tween.is_valid():
		camera_tween.kill()
	camera_tween = null

## 原版 sub_40C7CC：实参必须 < 6000 且该实体 type==200，否则报 Species error 直接返回。
## 写入 dword_755B5C 后在场景切换/存档间保持，直到脚本再 SetPlayer 回去。
func set_player_entity(entity_id: int) -> void:
	if entity_id < 0 or entity_id >= 6000:
		return
	var entity: EntityRoot = entities.get(entity_id)
	if entity == null:
		# 实体不在本场景时原版同样拿不到表项，按 Species error 处理。
		return
	if entity.entity_type != 200:
		return
	player = entity
	GameState.controlled_entity = entity_id
	move_target_active = false
	_sync_pet_follower()
	if camera_target == null:
		camera.global_position = player.global_position
		camera.reset_smoothing()

func _sync_pet_follower() -> void:
	if player == null or not is_instance_valid(player):
		return
	var pet := GameState.pet_by_uid(GameState.active_pet_uid)
	var hidden_by_scene := bool(scene_info.get("pet_follow_hidden", false))
	if pet.is_empty() or hidden_by_scene:
		if pet_follower != null and is_instance_valid(pet_follower):
			pet_follower.queue_free()
		pet_follower = null
		return
	if pet_follower == null or not is_instance_valid(pet_follower):
		pet_follower = PET_FOLLOWER_SCENE.instantiate() as PetFollower
		pet_follower.name = "ActivePetFollower"
		entity_layer.add_child(pet_follower)
	pet_follower.configure(pet, frame_sequence)
	pet_follower.bind_player(player)

## 原版 sub_40D2A0 SetWeather(type, on)。
##
## 共享 WeatherStage 使用远景 shader 与 WeatherOverlay 雨粒子呈现剧情雨和环境天气。
## weather_overlay 单独记录原版 sub_405744 的配置，供旧参数基线核对。
## 粒子节点构造会消费全局随机数，舞台在首次启用时挂载。
func set_weather(kind: int, enabled: bool) -> void:
	var active_kind := kind if enabled else 0
	if active_kind > 0 and weather_overlay == null:
		weather_overlay = WEATHER_SCENE.instantiate()
		weather_layer.add_child(weather_overlay)
	if weather_overlay != null:
		weather_overlay.configure(active_kind)
		# 原版粒子层不再上屏，只保留其状态供基线核对。
		weather_layer.visible = false
	# 脚本里的 SetWeather 只有 kind=1（雨），映射到天候 2（暴雨）的表现。
	script_weather = WEATHER_SCRIPT_RAIN if (active_kind == 1) else 0
	_setup_weather_stage()
	_refresh_weather()

## 环境天气（后续由天气时钟写入）。0 表示不显示环境天气。
## 与剧情强制天气同时存在时，剧情优先。
func set_ambient_weather(weather: int) -> void:
	ambient_weather = weather
	_setup_weather_stage()
	_refresh_weather()

func _setup_weather_stage() -> void:
	if weather_stage != null:
		return
	weather_stage = WEATHER_STAGE_SCENE.instantiate()
	# 舞台挂在独立 CanvasLayer(5)：高于地图世界、低于预报(7)/HoverHint(8)。
	weather_stage_host.add_child(weather_stage)
	weather_stage.set_parallax_camera(camera)
	visibility_changed.connect(_refresh_weather_host_activity)
	if is_instance_valid(battle_ui) and battle_ui.has_signal("visibility_changed"):
		battle_ui.visibility_changed.connect(_refresh_weather_host_activity)
	_refresh_weather_host_activity()
	# 原版粒子层只保留状态供基线核对，不再上屏。
	weather_layer.visible = false

func _refresh_weather_host_activity() -> void:
	if not is_instance_valid(weather_stage):
		return
	var active: bool = is_visible_in_tree() and not (is_instance_valid(battle_ui) and battle_ui.visible)
	weather_stage_host.visible = active
	weather_stage.set_host_active(active)

func _refresh_weather() -> void:
	if weather_stage == null:
		return
	weather_stage.apply(script_weather if script_weather > 0 else ambient_weather)

func set_entity_block(entity_id: int, blocked: bool) -> void:
	GameState.set_entity_state(entity_id, "block", blocked)
	var entity: EntityRoot = entities.get(entity_id)
	if entity != null:
		entity.blocked = blocked
	if entity == null or entity.entity_type != 10:
		return
	_draw_gate_lines(entity, blocked)

func is_entity_blocked(entity_id: int) -> bool:
	var override: Dictionary = GameState.entity_overrides.get(entity_id, {})
	if override.has("block"):
		return bool(override.block)
	var entity: EntityRoot = entities.get(entity_id)
	return entity != null and entity.entity_type == EntityRecord.TYPE_PORTAL and entity.blocked

func _apply_gate_lines() -> void:
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity) or entity.entity_type != 10:
			continue
		# 原版 405CBC 在场景初始化时按封锁写入路径线；若存档里记录过
		# SetBlock(x,0) 造成的开放状态，则按开放恢复。
		var override: Dictionary = GameState.entity_overrides.get(entity.entity_id, {})
		var blocked: bool = bool(override.get("block", entity.record.gate_block_mode > 0))
		entity.blocked = blocked
		var line_blocked: bool = entity.record.gate_block_mode > 0
		if override.has("block"):
			line_blocked = blocked
		if not entity.record.has_gate_lines or entity.record.gate_block_mode <= 0:
			continue
		_draw_gate_lines(entity, line_blocked)

func _draw_gate_lines(entity: EntityRoot, blocked: bool) -> void:
	if l2_bytes.is_empty():
		return
	for line in entity.record.gate_lines():
		if line.marker == 0:
			continue
		_l2_draw_line(line.start.x, line.start.y, line.end.x, line.end.y,
			0 if blocked else line.marker)

func _l2_draw_line(x1: int, y1: int, x2: int, y2: int, value: int) -> void:
	var dx := absi(x2 - x1)
	var dy := -absi(y2 - y1)
	var sx := 1 if x1 < x2 else -1
	var sy := 1 if y1 < y2 else -1
	var err := dx + dy
	var x := x1
	var y := y1
	while true:
		_l2_write(x, y, value)
		if x == x2 and y == y2:
			return
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy

func _l2_write(x: int, y: int, value: int) -> void:
	if l2_bytes.is_empty() or x < 0 or y < 0 or x >= l2_width or y >= l2_height:
		return
	var index := y * l2_width + x
	var old_value := int(l2_bytes[index])
	if old_value == value:
		return
	l2_bytes[index] = value
	_l2_revision += 1
	if _astar != null and (old_value == 0) != (value == 0):
		_astar_dirty_tiles[Vector2i(x >> 5, y >> 5)] = true

## 对外契约：是否有 Main 持有的模态 UI 抢占输入。
var _game_menu
var _shop_window

func ui_modal_open() -> bool:
	if battle_ui != null and is_instance_valid(battle_ui) and battle_ui.visible:
		return true
	if ending_ui != null and is_instance_valid(ending_ui) and ending_ui.visible:
		return true
	if minigame_ui != null and is_instance_valid(minigame_ui) and minigame_ui.visible:
		return true
	# 原版 40D2D0(ShowMenu)/40D804(BuyMenu)/40B710(MenuTalk) 都是自循环模态，
	# 循环体内不调用 409618，因此菜单打开期间实体脚本拍必须停止。
	# 复刻端 GameMenu/ShopUI 由 Main 单独持有，不在本场景的 ui_* 引用里，
	# 故按节点引用直接问可见性，避免把这两个模态漏出 409618 等价判断。
	if _game_menu != null and is_instance_valid(_game_menu) and _game_menu.visible:
		return true
	if _shop_window != null and is_instance_valid(_shop_window) and _shop_window.visible:
		return true
	return false

func _handle_player_movement(delta: float) -> void:
	# SetWalk的busy位由实体逻辑拍推进，手动输入不能抢写位置或站立帧。
	if player.record.busy:
		_move_tick_accum = 0.0
		return
	if input_locked or not player_act or ui_modal_open() or (dialogue != null and dialogue.visible):
		player.set_manual_motion(Vector2.ZERO)
		_move_tick_accum = 0.0
		return
	# 原版 sub_412BE8 主循环一拍 60ms，一拍内位移与换帧同时发生一次。
	# 若按渲染帧连续插值位移、却只每 60ms 换一次精灵帧，画面上就是「人滑行、腿抽搐」；
	# 这里把位移同样量化到 tick，恢复原版逐格移动的手感。
	_move_tick_accum += delta
	var tick := ENTITY_TICK_SECONDS
	if _move_tick_accum < tick:
		return
	_move_tick_accum = fmod(_move_tick_accum, tick)

	var input_vec := Input.get_vector("move_left", "move_right", "move_up", "move_down", 0.35)
	if input_vec.length_squared() > 0.001:
		move_target_active = false
		pending_click_entity = -1
		var main_axis := maxf(absf(input_vec.x), absf(input_vec.y))
		var step := input_vec * (float(player.record.walk_step_pixels) / main_axis)
		_move_player(step)
		player.set_manual_motion(input_vec, tick)
		return

	if move_target_active:
		# 原版4099B0每拍在推进后检查40818C：进入目标d15范围即停止接近，
		# 不要求走到目标实体脚底（物品常在水面/墙内）。
		if _pending_click_in_range():
			_stop_click_walk()
			return
		var result := click_walk.advance(Vector2i(player.position), player.record.walk_step_pixels,
			Rect2i(Vector2i.ZERO, Vector2i(map_size)), _click_walk_edges)
		player.set_map_position(Vector2(result.position))
		if _pending_click_in_range() or not bool(result.moving):
			_stop_click_walk()
		else:
			player.set_manual_motion(click_walk.facing_vector(), tick)
		return

	player.set_manual_motion(Vector2.ZERO)

func _click_walk_edges(point: Vector2i) -> int:
	return _walk_edge_flags_at(Vector2(point), player.get_box_size())

func _begin_click_walk(destination: Vector2) -> void:
	click_target = Vector2(Vector2i(destination))
	click_walk.begin(Vector2i(player.position), Vector2i(click_target), player.record.dir_mode)
	player.set_direction_value(click_walk.direction)
	move_target_active = true

func _pending_click_in_range() -> bool:
	var target: EntityRoot = entities.get(pending_click_entity)
	if not is_instance_valid(target) or not target.enabled_state or not target.visible_state \
			or target.pickup_taken:
		return false
	if _is_clickable_portal(target):
		return _trigger_rect(target).intersects(_player_foot_rect()) \
			and _portal_condition_ok(target)
	return within_interact_range(target)

func _stop_click_walk() -> void:
	move_target_active = false
	player.set_manual_motion(Vector2.ZERO)
	_finish_click_walk()

func _finish_click_walk() -> void:
	var target = entities.get(pending_click_entity)
	pending_click_entity = -1
	if target == null or not is_instance_valid(target):
		return
	if target.pickup_taken or not target.visible_state or not target.enabled_state:
		return
	if _is_clickable_portal(target):
		return
	if not within_interact_range(target):
		return
	player.set_direction_value(dir_from_vector(target.position - player.position))
	_interact_with(target)

## 诊断用：若主角脚底中心在 cell，d22 深度会是多少（与 compute_entity_depth 同算法）。
## 传送点的 d50 通过条件比的就是这个值，验收寻路时需要在「不真的走过去」的前提下预判。
func debug_depth_at(cell: Vector2i) -> int:
	var size := Vector2(16, 10)
	if player != null:
		size = player.get_box_size()
	var corner := Vector2(cell.x - (int(size.x) >> 1), cell.y - (int(size.y) >> 1))
	return _depth_in_box(Rect2(corner, size), 1)

func _move_player(step: Vector2) -> void:
	var facing := dir_from_vector(step)
	var moved := _move_player_axis(Vector2(step.x, 0.0), facing)
	moved = _move_player_axis(Vector2(0.0, step.y), facing) or moved
	# 原版 sub_4075C0：按住方向键就先转向，位移被地形挡住也一样。
	if step.length_squared() > 0.0001:
		player.set_direction_value(dir_from_vector(Vector2(step)))

func _move_player_axis(axis_step: Vector2, facing: int) -> bool:
	var distance := maxf(absf(axis_step.x), absf(axis_step.y))
	if distance <= 0.0001:
		return false
	var destination := _sweep_walk_axis(player.position, axis_step, facing, player.get_box_size())
	if destination.distance_squared_to(player.position) <= 0.000001:
		return false
	player.set_map_position(destination)
	return true

## Walk a subpixel player step in at most one-pixel samples. On contact, use the
## same direction-specific edge response as original 407AA8, then recheck all
## four edges before committing the corrected sample.
func _sweep_walk_axis(start: Vector2, axis_step: Vector2, facing: int, foot_size: Vector2) -> Vector2:
	if l2_bytes.is_empty():
		return start + axis_step
	var distance := maxf(absf(axis_step.x), absf(axis_step.y))
	if distance <= 0.0001:
		return start
	var direction := axis_step / distance
	var position := start
	for i in ceili(distance):
		var delta := direction * minf(1.0, distance - float(i))
		var candidate := position + delta
		if not _walk_center_in_bounds(candidate):
			break
		var edges := _walk_edge_flags_at(candidate, foot_size)
		if edges != 0:
			var correction: Variant = _original_walk_slide_offset(facing, edges)
			if correction == null:
				break
			candidate += correction
			if not _walk_center_in_bounds(candidate) or _walk_edge_flags_at(candidate, foot_size) != 0:
				break
		position = candidate
	return position

func _walk_center_in_bounds(pos: Vector2) -> bool:
	return pos.x >= 0.0 and pos.y >= 0.0 and pos.x < map_size.x and pos.y < map_size.y

## Exact 407AA8 switch on entity direction (1=up ... 8=up-left). A null result
## means the original branch aborts; otherwise the returned offset is checked by
## 40723C before the point is accepted.
func _original_walk_slide_offset(direction: int, edges: int) -> Variant:
	var offset: Variant = MapClickWalk.slide_offset(direction, edges)
	return Vector2(offset) if offset != null else null

func _unhandled_input(event: InputEvent) -> void:
	if player == null:
		return
	if speech_bubbles != null and speech_bubbles.consume_talk_b_input(event):
		get_viewport().set_input_as_handled()
		return
	if dialogue != null and dialogue.visible:
		return
	if input_locked or not player_act or ui_modal_open():
		return
	if event.is_action_pressed("ui_accept"):
		# 手柄 A / 键盘 Enter 在地图上作为「面前交互」：与鼠标点击走同一套
		# 交给实体脚本的流程，只是目标由面朝方向决定。
		_interact_front()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			# 点击与悬停都消费同一套屏幕到世界坐标换算。直接读取
			# get_global_mouse_position() 会在注入事件或鼠标刚移动的一帧
			# 仍返回旧位置，导致门指针已经切换但点击落到旧格。
			handle_world_click(_screen_to_world(mouse.position))
			get_viewport().set_input_as_handled()

## 手柄/键盘确认键的地图交互：取面朝半平面内最近的实体，进入交互距离就直接触发，
## 否则复用点击行走接近。传送门保持「走上去」的原版语义，不做原地传送。
const INTERACT_SCAN_RANGE := 96.0

func _interact_front() -> void:
	if player.record == null or player.record.busy:
		return
	var facing := _direction_unit(player.direction)
	var best: EntityRoot = null
	var best_score := INF
	for entity: EntityRoot in entities.values():
		if entity == null or not is_instance_valid(entity) or entity == player:
			continue
		if not entity.enabled_state or not entity.visible_state:
			continue
		if entity.entity_type == 110 and entity.pickup_taken:
			continue
		if not _entity_accepts_front_interaction(entity):
			continue
		var delta: Vector2 = entity.position - player.position
		var distance := delta.length()
		if distance < 0.001 or distance > INTERACT_SCAN_RANGE:
			continue
		var forward := delta.normalized().dot(facing)
		if forward < 0.1:
			continue
		var score := distance + (1.0 - forward) * 18.0
		if score < best_score:
			best_score = score
			best = entity
	if best == null:
		return
	move_target_active = false
	pending_click_entity = -1
	if _is_clickable_portal(best):
		trigger_armed[best.entity_id] = true
		pending_click_entity = best.entity_id
		_begin_click_walk(best.position)
		return
	if within_interact_range(best):
		player.set_manual_motion(Vector2.ZERO)
		player.set_direction_value(dir_from_vector(Vector2(best.position) - Vector2(player.position)))
		_interact_with(best)
		return
	pending_click_entity = best.entity_id
	_begin_click_walk(best.position)

func _entity_accepts_front_interaction(entity: EntityRoot) -> bool:
	if entity.entity_type == 10:
		return _is_clickable_portal(entity)
	if entity.entity_type in [110, 200]:
		return true
	return int(interaction_script_for(entity.entity_id).get("define_id", -1)) > 0

## 原版方向值：1=上 2=右上 3=右 4=右下 5=下 6=左下 7=左 8=左上。
func _direction_unit(dir: int) -> Vector2:
	match dir:
		1: return Vector2(0.0, -1.0)
		2: return Vector2(1.0, -1.0).normalized()
		3: return Vector2(1.0, 0.0)
		4: return Vector2(1.0, 1.0).normalized()
		5: return Vector2(0.0, 1.0)
		6: return Vector2(-1.0, 1.0).normalized()
		7: return Vector2(-1.0, 0.0)
		8: return Vector2(-1.0, -1.0).normalized()
	return Vector2(0.0, 1.0)

func handle_world_click(click_world: Vector2) -> void:
	if player == null:
		return
	var target_entity := _cursor_hit_entity(click_world)
	if target_entity != null and target_entity != player:
		if _is_clickable_portal(target_entity):
			# Clicking a visible portal is an explicit attempt to enter it. This
			# also rearms the portal under the spawn point so the ordinary click
			# walk and foot-box trigger work when the player already stands inside.
			trigger_armed[target_entity.entity_id] = true
			pending_click_entity = target_entity.entity_id
			_begin_click_walk(click_world)
			return
		if within_interact_range(target_entity):
			move_target_active = false
			pending_click_entity = -1
			player.set_manual_motion(Vector2.ZERO)
			player.set_direction_value(dir_from_vector(Vector2(target_entity.position) - Vector2(player.position)))
			_interact_with(target_entity)
			return
		pending_click_entity = target_entity.entity_id
		# 原版4099B0→40701C直接传目标d10/d11，没有额外脚底偏移；传送门同样
		# 走这条直线点击行走（407AA8），不做 A* 绕行，速度与普通移动一致。
		_begin_click_walk(target_entity.position)
		return
	pending_click_entity = -1
	_begin_click_walk(click_world)

func _is_clickable_portal(entity: EntityRoot) -> bool:
	return entity != null and entity.entity_type == 10 and _portal_has_destination(entity)

func _cursor_hit_portal(mouse: Vector2) -> EntityRoot:
	var ordered: Array[EntityRoot] = []
	for entity: EntityRoot in entities.values():
		if not _is_clickable_portal(entity) or not entity.enabled_state or not entity.visible_state:
			continue
		if _trigger_rect(entity).has_point(mouse):
			ordered.append(entity)
	ordered.sort_custom(func(first: EntityRoot, second: EntityRoot) -> bool:
		var first_distance := first.position.distance_squared_to(mouse)
		var second_distance := second.position.distance_squared_to(mouse)
		return _cursor_order_before(first, second) if first_distance == second_distance \
			else first_distance > second_distance)
	return ordered.back() if not ordered.is_empty() else null

## 调试用：按玩家方向键的方式逐帧走向目标（Godot AStarGrid2D 求格路径，再逐格 _move_player）。
## 不瞬移、不绕过 can_walk，所以卡住的位置照样会卡住，能真实反映可玩性。
var _walk_path: Array = []
var _walk_path_index := 0
var _walk_stall := 0.0
var _walk_allowed_portal := -1
var _walk_start_portal := -1
var _walk_escape_step := Vector2.ZERO
var _walk_escape_destination := Vector2.ZERO
var debug_walk_error := ""
var _last_walk_error_key := ""
var _last_walk_error_ms := -1000
const WALK_ERROR_LOG_INTERVAL_MS := 1000
const PORTAL_PATH_MAX_ATTEMPTS := 8
const PORTAL_PATH_BUDGET_MS := 1500

func debug_walk_towards(target: Vector2) -> Vector2i:
	debug_walk_error = ""
	_walk_path.clear()
	_walk_path_index = 0
	_walk_escape_step = Vector2.ZERO
	if player == null or l2_bytes.is_empty():
		debug_walk_error = "map or player is unavailable"
		return Vector2i(-1, -1)
	var start := Vector2i(player.position.round())
	var requested_goal := Vector2i(int(target.x), int(target.y))
	var goal_candidates: Array = [requested_goal]
	var portal_cells: Dictionary = {}
	var requested_portal := _portal_at(requested_goal)
	if requested_portal >= 0 and not _is_valid_portal_id(requested_portal):
		debug_walk_error = "requested portal is invalid"
		_log_walk_error(start, requested_goal, 0, 0)
		return Vector2i(-1, -1)
	# 玩家已经站在这个门的重叠区里时，门的入口候选会被解析回起点自身，
	# _find_grid_path(from==to) 返回空路径，_walk_to 随即判定「已到达」而
	# 完全不产生位移——于是原地卡死、也无法走出门盒重新布防。
	# 原版的「从盒外进入」语义并不要求这种情况下还去收敛到门口，
	# 所以此时退化为普通寻路，让角色能正常离开。
	if requested_portal >= 0 and _portal_at(start) == requested_portal:
		requested_portal = -1
	if requested_portal >= 0:
		# Trigger overlap permits the foot center to remain outside the box.
		var portal_entries := portal_entry_candidates(requested_portal, Vector2(requested_goal))
		goal_candidates.clear()
		for row in portal_entries:
			portal_cells[row[1]] = true
		if not portal_entries.is_empty():
			goal_candidates.append(portal_entries[0][1])
		# Nearby center pixels have almost identical failed searches. Cover
		# different edges before spending the bounded native-search budget.
		for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN,
				Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			var edge := Vector2i(-1, -1)
			var edge_score := -INF
			for row in portal_entries:
				var score := Vector2(row[1]).dot(direction)
				if score > edge_score:
					edge_score = score
					edge = row[1]
			if edge.x >= 0 and not goal_candidates.has(edge):
				goal_candidates.append(edge)
	else:
		# 普通点击目标落在不可走格时，就近取最近的可走格。
		var goal := requested_goal
		if l2_at(goal.x, goal.y) == 0:
		# 目标落在不可走格（如传送区中心的墙）时，就近取最近的可走格。
			var best := goal
			var best_d := INF
			for dy in range(-24, 25, 2):
				for dx in range(-24, 25, 2):
					var c := goal + Vector2i(dx, dy)
					if l2_at(c.x, c.y) == 0:
						continue
					var d := Vector2(c - goal).length()
					if d < best_d:
						best_d = d
						best = c
			goal_candidates = [best]
	var goal := requested_goal
	var path: Array = []
	# Build once outside the search budget; never exhaust thousands of goals
	# synchronously before the driver can inspect its own timeout.
	_ensure_astar()
	var planning_start := start
	var escape_step := Vector2.ZERO
	if not can_walk(Vector2(start), player):
		var escape := _debug_walk_escape(start, requested_goal, requested_portal)
		if escape.is_empty():
			debug_walk_error = "no legal movement can leave the obstructed start"
			print("[walkto] ", debug_walk_error, " from=", start)
			return Vector2i(-1, -1)
		planning_start = Vector2i(escape.position)
		escape_step = escape.step
	var search_started := Time.get_ticks_msec()
	var attempts := 0
	var found := false
	for candidate in goal_candidates:
		if requested_portal >= 0 and (attempts >= PORTAL_PATH_MAX_ATTEMPTS \
				or Time.get_ticks_msec() - search_started >= PORTAL_PATH_BUDGET_MS):
			break
		attempts += 1
		var candidate_cell: Vector2i = candidate
		var candidate_path := _find_walk_path(planning_start, candidate_cell, requested_portal)
		var endpoint := candidate_cell if candidate_path.is_empty() else Vector2i(candidate_path[-1])
		if requested_portal >= 0 and not portal_cells.has(endpoint):
			continue
		if not candidate_path.is_empty() or candidate_cell == planning_start:
			goal = endpoint
			path = candidate_path
			found = true
			break
	if not found:
		debug_walk_error = "no valid path found within portal search budget" \
			if requested_portal >= 0 else "no path to requested goal"
		_log_walk_error(start, requested_goal, attempts,
			Time.get_ticks_msec() - search_started)
		return Vector2i(-1, -1)
	_walk_allowed_portal = _portal_at(goal)
	_walk_start_portal = _portal_at(start)
	_walk_path = path
	if path.is_empty() and not escape_step.is_zero_approx():
		_walk_path.append(planning_start)
	_walk_escape_step = escape_step
	_walk_escape_destination = Vector2(planning_start)
	_walk_path_index = 0
	_walk_stall = 0.0
	if _walk_path.is_empty():
		return goal
	print("[walkto] path cells=", _walk_path.size(), " ", start, " -> ", goal,
		" start_portal=", _walk_start_portal, " goal_portal=", _walk_allowed_portal)
	if OS.get_environment("SANGUO_WALK_DEBUG") == "1":
		var bad := 0
		for c in _walk_path:
			var pid := _portal_at(c)
			if pid >= 0 and pid != _walk_allowed_portal and pid != _walk_start_portal:
				bad += 1
		print("[walkto] cells inside forbidden portals: ", bad, "/", _walk_path.size())
	return goal

func _find_walk_path(from: Vector2i, to: Vector2i, destination_portal: int) -> Array:
	var path := _find_grid_path(from, to, destination_portal >= 0)
	var origin_portal := _portal_at(from)
	var forbidden: Array[Rect2] = []
	for entity: EntityRoot in entities.values():
		if not is_instance_valid(entity):
			continue
		if entity.entity_id == origin_portal or entity.entity_id == destination_portal \
				or not _is_valid_portal_id(entity.entity_id) or is_entity_blocked(entity.entity_id):
			continue
		forbidden.append(_trigger_rect(entity))
	var crosses_portal := false
	for cell: Vector2i in path:
		var foot := Rect2(Vector2(cell) - Vector2(10, 8), Vector2(20, 16))
		for rect in forbidden:
			if rect.intersects(foot):
				crosses_portal = true
				break
		if crosses_portal:
			break
	if not crosses_portal:
		return path
	# Only this synchronous query excludes foreign triggers. Restore the shared
	# terrain grid before returning so normal movement and later queries agree.
	var restored: Array[Vector2i] = []
	var bounds := Rect2i(Vector2i.ZERO, Vector2i(map_size))
	for rect in forbidden:
		var minimum := Vector2i(floori(rect.position.x - 10) + 1, floori(rect.position.y - 8) + 1)
		var maximum := Vector2i(ceili(rect.end.x + 10), ceili(rect.end.y + 8))
		var region := Rect2i(minimum, maximum - minimum).intersection(bounds)
		for y in range(region.position.y, region.end.y):
			for x in range(region.position.x, region.end.x):
				var cell := Vector2i(x, y)
				if not _astar.is_point_solid(cell):
					restored.append(cell)
					_astar.set_point_solid(cell, true)
	path = _find_grid_path(from, to, destination_portal >= 0)
	for cell in restored:
		_astar.set_point_solid(cell, false)
	return path

func _log_walk_error(start: Vector2i, requested_goal: Vector2i,
		attempts: int, elapsed_ms: int) -> void:
	var now := Time.get_ticks_msec()
	var key := "%s|%s|%s" % [debug_walk_error, start, requested_goal]
	if key == _last_walk_error_key and now - _last_walk_error_ms < WALK_ERROR_LOG_INTERVAL_MS:
		return
	_last_walk_error_key = key
	_last_walk_error_ms = now
	print("[walkto] ", debug_walk_error, " from=", start, " to=", requested_goal,
		" attempts=", attempts, " ms=", elapsed_ms)

## Some original portal landings overlap a wall edge. Predict one ordinary
## directional input, then execute it through _move_player before following AStar.
func _debug_walk_escape(start: Vector2i, target: Vector2i, allowed_portal: int) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	var start_portal := _portal_at(start)
	var foot_size := player.get_box_size()
	for step in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT,
			Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
		if step.length() > float(player.record.walk_step_pixels):
			continue
		var direction: int = dir_from_vector(step)
		var destination := _sweep_walk_axis(Vector2(start), Vector2(step.x, 0),
			direction, foot_size)
		destination = _sweep_walk_axis(destination, Vector2(0, step.y), direction, foot_size)
		if destination == Vector2(start) or not can_walk(destination, player):
			continue
		var portal := _portal_at(Vector2i(destination))
		if portal >= 0 and portal != start_portal and portal != allowed_portal:
			continue
		var distance := destination.distance_squared_to(Vector2(target))
		if distance < best_distance:
			best_distance = distance
			best = {"position": destination, "step": step}
	return best

## 返回脚底与传送盒相交、满足原版脚底碰撞与深度条件的候选入口。
## 每项为 [距 preferred 的距离, Vector2i]，按距离升序排列；不使用 BFS。
func portal_entry_candidates(portal_id: int, preferred: Vector2) -> Array:
	var portal: EntityRoot = entities.get(portal_id)
	if portal == null or not is_instance_valid(portal) or portal.entity_type != 10:
		return []
	if not portal.enabled_state or not _portal_has_destination(portal):
		return []
	var rect := _trigger_rect(portal)
	var center := preferred
	if not is_finite(center.x) or not is_finite(center.y):
		center = rect.position + rect.size * 0.5
	var foot_size := Vector2(16, 10)
	if player != null:
		foot_size = player.get_box_size()
	var condition := int(portal.record.depth_condition)
	var result: Array = []
	var min_x := maxi(0, int(rect.position.x) - 9)
	var max_x := mini(int(map_size.x) - 1, int(rect.end.x) + 9)
	var min_y := maxi(0, int(rect.position.y) - 7)
	var max_y := mini(int(map_size.y) - 1, int(rect.end.y) + 7)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var cell := Vector2i(x, y)
			if _portal_at(cell) != portal_id:
				continue
			if _walk_edge_flags_at(Vector2(cell), foot_size) != 0:
				continue
			if condition > 0 and debug_depth_at(cell) != condition:
				continue
			result.append([Vector2(cell).distance_to(center), cell])
	result.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0])
	)
	return result

## 诊断用：某格作为脚底中心时，会踩进哪个传送盒（-1 表示不会踩到）。
## 判定用脚底矩形（20×16），必须与 _update_triggers 里的 intersects 一致：
## 只判单点会漏掉「中心在盒外、脚底边缘已探进盒子」的情况（实测被于吉住处抓走）。
func _portal_at(cell: Vector2i) -> int:
	var foot := Rect2(Vector2(cell) - Vector2(10, 8), Vector2(20, 16))
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity) or entity.entity_type != 10:
			continue
		if not entity.enabled_state or not _portal_has_destination(entity):
			continue
		if _trigger_rect(entity).intersects(foot):
			return entity.entity_id
	return -1

func _is_valid_portal_id(portal_id: int) -> bool:
	var portal: EntityRoot = entities.get(portal_id)
	return portal != null and is_instance_valid(portal) \
		and portal.entity_type == EntityRecord.TYPE_PORTAL \
		and portal.enabled_state and _portal_has_destination(portal)

## 原版 sub_4081F8：目标场景/坐标缺失（如 scene 0 → (0,0) 的空门）不会传送，
## 数据里这三块是「区域分隔」标记，不是门。
func _portal_has_destination(entity: EntityRoot) -> bool:
	var record: EntityRecord = entity.record
	if not record.has_portal_destination:
		return false
	var target_scene: int = record.portal_scene
	var target_x: int = record.portal_position.x
	var target_y: int = record.portal_position.y
	if target_scene < 0:
		return false
	# 目标是同一场景的 (0,0)：原版 ChangeScene 到自身原点也不会在任何地方落脚，
	# 数据里这三种实体（1937/1939/1941）在场景 0 就是纯占位。
	if target_scene == scene_id and target_x <= 0 and target_y <= 0:
		return false
	return true

func walk_in_progress() -> bool:
	return _walk_path_index < _walk_path.size()

func _advance_debug_walk(delta: float) -> void:
	if _walk_path.is_empty() or _walk_path_index >= _walk_path.size():
		return
	if player == null or input_locked or not player_act or ui_modal_open() \
			or (dialogue != null and dialogue.visible):
		return
	var before := player.position
	# Match ordinary click walking's 407AA8 per-tick budget. Reaching one A*
	# pixel consumes only that pixel, with the rest spent on adjacent cells.
	var budget := float(maxi(0, player.record.walk_step_pixels)) \
		* maxf(1.0, debug_walk_speed_multiplier)
	if not _walk_escape_step.is_zero_approx() and budget >= _walk_escape_step.length():
		var escape_cost := _walk_escape_step.length()
		_move_player(_walk_escape_step)
		_walk_escape_step = Vector2.ZERO
		budget -= escape_cost
		if player.position != _walk_escape_destination:
			debug_walk_error = "the planned start escape was blocked"
			_walk_path.clear()
			return
	while _walk_path_index < _walk_path.size():
		var cell: Vector2i = _walk_path[_walk_path_index]
		if player.position.distance_squared_to(Vector2(cell)) <= 0.0001:
			_walk_path_index += 1
			continue
		if budget <= 0.0001:
			break
		var delta_pos := Vector2(cell) - player.position
		var step := delta_pos.limit_length(budget)
		var previous := player.position
		_move_player(step)
		budget -= step.length()
		if player.position.distance_to(previous) < 0.01:
			break
	player.set_manual_motion(player.position - before, delta)
	if _walk_path_index >= _walk_path.size():
		print("[walkto] arrived at ", player.position)
		_walk_path.clear()
		_walk_stall = 0.0
		return
	if player.position.distance_to(before) < 0.01:
		_walk_stall += delta
		if _walk_stall > 1.5:
			var cell: Vector2i = _walk_path[_walk_path_index]
			print("[walkto] STUCK at ", player.position, " heading cell ", cell,
				" l2=", l2_at(cell.x, cell.y))
			_walk_path.clear()
	else:
		_walk_stall = 0.0

## 逐格寻路：用 Godot 原生 AStarGrid2D。
## 大地图的 1050 万格跨场景复用；门线只刷新局部碰撞格，不重新分配整张网格。
##
## 碰撞来源只有一处：**L2 碰撞图本身**（原版 sub_410B74 也只读这一张图）。
## 不要把「传送盒」外扩成障碍：门盒常常大半压在墙里（例 #2429 夏侯惇军营门
## box[2736,1150,80,80] 只有中间 40×40 是通道），外扩会把入口整个封死。
## 门的通行/封锁本来就在 L2 里：
##   · raw[62]=1 的门在切场景时按 raw[63..87] 的五段路径线写 L2，
##     d62>0 是**封锁模式（写 0）**，d62<=0 是开放模式（写路径编号）；
##   · 剧情再用 SetBlock(id,1/0) 改写同一批路径线（1=封锁，0=开放）。
## 例：夏侯惇军营门 #2429 初始封锁，要大草原第四次遇张飞置 flag122=1、
## 再在邺城王殿与司马懿对话才 SetBlock(2429,0) 打开——这是设计好的剧情门，
## 不是走不通的地形 bug。
func _build_astar() -> void:
	var w := int(map_size.x)
	var h := int(map_size.y)
	if w <= 0 or h <= 0 or l2_bytes.is_empty():
		_astar = null
		return
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, w, h)
	grid.cell_size = Vector2(1, 1)
	# 原版 sub_410B74 只看 4 邻域单格地形，不允许斜穿，这里保持一致。
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	var foot_size := Vector2i(16, 10)
	if player != null:
		var box_size := player.get_box_size()
		foot_size = Vector2i(int(box_size.x), int(box_size.y))
	var masks := _walk_masks_for(foot_size)
	var horizontal: PackedByteArray = masks.horizontal
	var vertical: PackedByteArray = masks.vertical
	for y in h:
		for x in w:
			var edges := _walk_edge_flags_from_masks(Vector2i(x, y), foot_size, horizontal, vertical)
			if edges != 0:
				grid.set_point_solid(Vector2i(x, y), true)
	_astar = grid
	_astar_scene = scene_id
	_astar_revision = _l2_revision
	_astar_foot_size = foot_size
	_astar_l2_snapshot = l2_bytes
	_astar_dirty_tiles.clear()
	_astar_full_dirty = false
	if (OS.get_environment("SANGUO_NAV_DEBUG") == "1" or OS.get_environment("SANGUO_BFS_DEBUG") == "1"):
		print("[astar] built scene=", scene_id, " region=", grid.region, " rev=", _l2_revision,
			" footprint=", foot_size)

func _invalidate_astar() -> void:
	_l2_revision += 1
	_astar_full_dirty = true

func _ensure_astar() -> bool:
	var foot_size := Vector2i(16, 10)
	if player != null:
		foot_size = Vector2i(player.get_box_size())
	if _astar == null and scene_id == 0 and not _world_navigation_cache.is_empty():
		var cached: Dictionary = _world_navigation_cache
		_world_navigation_cache = {}
		var grid: AStarGrid2D = cached.grid
		var previous: PackedByteArray = cached.l2
		if grid.region == Rect2i(Vector2i.ZERO, Vector2i(map_size)) \
				and cached.foot_size == foot_size and previous.size() == l2_bytes.size():
			_astar = grid
			_astar_scene = scene_id
			_astar_foot_size = foot_size
			_astar_full_dirty = false
			_astar_dirty_tiles.clear()
			if previous != l2_bytes:
				# Quantize edits into small regions so distant gates never refresh the whole map.
				var tiles: Dictionary = {}
				for index in l2_bytes.size():
					if (previous[index] == 0) != (l2_bytes[index] == 0):
						var point := Vector2i(index % l2_width, index / l2_width)
						tiles[point / 32] = true
				for tile: Vector2i in tiles:
					_refresh_astar_rect(Rect2i(tile * 32, Vector2i(32, 32)), foot_size)
			_astar_revision = _l2_revision
			_astar_l2_snapshot = l2_bytes
	if _astar == null or _astar_scene != scene_id or _astar_full_dirty \
			or _astar_foot_size != foot_size:
		_build_astar()
	elif _astar_revision != _l2_revision:
		for tile: Vector2i in _astar_dirty_tiles:
			_refresh_astar_rect(Rect2i(tile * 32, Vector2i(32, 32)), foot_size)
		_astar_dirty_tiles.clear()
		_astar_revision = _l2_revision
		_astar_l2_snapshot = l2_bytes
	return _astar != null

func _refresh_astar_rect(changed: Rect2i, foot_size: Vector2i) -> void:
	var affected := changed.grow_individual(
		foot_size.x + 1, foot_size.y + 1, foot_size.x + 1, foot_size.y + 1)
	affected = affected.intersection(Rect2i(Vector2i.ZERO, Vector2i(map_size)))
	for y in range(affected.position.y, affected.end.y):
		for x in range(affected.position.x, affected.end.x):
			var point := Vector2i(x, y)
			_astar.set_point_solid(point,
				_walk_edge_flags_at(Vector2(point), Vector2(foot_size)) != 0)

func _find_grid_path(from: Vector2i, to: Vector2i, allow_partial: bool = false) -> Array:
	var debug := (OS.get_environment("SANGUO_NAV_DEBUG") == "1" or OS.get_environment("SANGUO_BFS_DEBUG") == "1")
	if not _ensure_astar():
		if debug:
			print("[astar] ensure failed: l2 empty=", l2_bytes.is_empty())
		return []
	var w := int(map_size.x)
	var h := int(map_size.y)
	if from.x < 0 or from.y < 0 or from.x >= w or from.y >= h:
		return []
	if to.x < 0 or to.y < 0 or to.x >= w or to.y >= h:
		return []
	if from == to:
		return []
	var solid_from := _astar.is_point_solid(from)
	var solid_to := _astar.is_point_solid(to)
	var path := _astar.get_id_path(from, to, allow_partial)
	if debug:
		print("[astar] ", from, " -> ", to, " solid=", solid_from, "/", solid_to,
			" len=", path.size())
	var cells: Array = []
	for point in path:
		cells.append(Vector2i(point))
	return cells

func interact_distance(entity: EntityRoot) -> int:
	return entity.record.interact_distance

func within_interact_range(entity: EntityRoot) -> bool:
	var limit := interact_distance(entity)
	if limit <= 0:
		return true
	var delta: Vector2 = entity.position - player.position
	return absf(delta.x) + absf(delta.y) <= float(limit)

func entity_at(world_pos: Vector2) -> EntityRoot:
	# 原版412390和点击均消费410B74的同一个命中结果。
	return _cursor_hit_entity(world_pos)

func debug_interact(entity_id: int) -> void:
	var entity: EntityRoot = entities.get(entity_id)
	print("[debug] interact entity ", entity_id, " found=", entity != null)
	if entity != null:
		_interact_with(entity)

func _interact_with(entity: EntityRoot) -> void:
	if entity.entity_type == 110:
		await _pickup_entity(entity)
		return
	var script_ref := interaction_script_for(entity.entity_id)
	print("[interact] entity=", entity.entity_id, " define=", script_ref.define_id,
		" chain=", script_ref.chain, " stage=", _current_stage(entity.entity_id, 0))
	if int(script_ref.define_id) > 0:
		_start_script(int(script_ref.define_id), entity.entity_id, int(script_ref.chain))
	elif entity.entity_type == 200:
		if dialogue != null:
			lock_input(self)
			dialogue.show_line(GameData.speaker_name(entity.entity_id), "……")
			await dialogue.advanced
			unlock_input(self)

func _pickup_entity(entity: EntityRoot) -> void:
	if entity.pickup_taken:
		return
	var gained: Array = []
	var total_qty := 0
	for group in entity.record.pickup_groups():
		var item_min: int = group.item_min
		var item_max: int = group.item_max
		var qty_min: int = group.quantity_min
		var qty_max: int = group.quantity_max
		if item_min <= 0:
			continue
		var item_id := item_min
		if item_max > item_min:
			item_id = GameState.rng.range_int(item_min, item_max)
		var qty := qty_min
		if qty_max > qty_min:
			qty = GameState.rng.range_int(qty_min, qty_max)
		if qty <= 0:
			continue
		if OS.get_environment("SANGUO_MAP_DEBUG") == "1":
			print("[pickup] entity=", entity.entity_id, " item=", item_id, " qty=", qty)
		GameState.add_item(item_id, qty)
		print("[pickup] granted item=", item_id, " qty=", qty,
			" bag=", GameState.item_count(item_id), " name=", GameData.item_name(item_id))
		gained.append([item_id, qty])
		total_qty += qty
		# 原版 408B30 每组物品各自调用 sub_40CE30(show_msg=1)，所以是逐条提示。
		if float_text != null and float_text.has_method("push"):
			float_text.push(9 if item_id == 10000 else 10)
	if total_qty > 0:
		var script_ref := interaction_script_for(entity.entity_id)
		if int(script_ref.define_id) > 0:
			_start_script(int(script_ref.define_id), entity.entity_id, int(script_ref.chain))
		else:
			GameState.add_counter(GameState.COUNTER_SPECIAL, total_qty)
	var mode: int = entity.record.pickup_mode
	entity.pickup_taken = true
	entity.mark_pickup_taken()
	if mode == 1:
		entity.set_entity_enabled(false)
		entity.set_entity_visible(false)
	GameState.set_entity_state(entity.entity_id, "taken", true)
	GameState.set_entity_state(entity.entity_id, "visible", false)
	if mode != 2:
		GameState.set_entity_state(entity.entity_id, "enabled", false)
	if gained.is_empty():
		return
	lock_input(self)
	await get_tree().create_timer(0.9).timeout
	unlock_input(self)


func interaction_script_for(entity_id: int) -> Dictionary:
	for chain in [1, 0, 2]:
		if GameData.entity_max_stage(entity_id, chain) <= 0:
			continue
		var define_id := _current_define_for_chain(entity_id, chain)
		if define_id > 0:
			return {"define_id": define_id, "chain": chain}
	return {"define_id": -1, "chain": -1}

func interaction_define_for(entity_id: int) -> int:
	return int(interaction_script_for(entity_id).define_id)

func _current_stage(entity_id: int, chain: int) -> int:
	var fallback := _base_stage(entity_id, chain)
	return GameState.get_entity_stage(entity_id, chain, fallback)

## 原版 4081F8 在 d34=0 时跳过门的 B 链。链头存在也可以尚未激活，
## 例如 #751 由终局战后、#2075 由貂蝉对话中的 SetNowDef 激活。
func _base_stage(entity_id: int, chain: int) -> int:
	return GameData.entity_raw_value(entity_id, 33 + chain)

func _current_define_for_chain(entity_id: int, chain: int) -> int:
	var stage := _current_stage(entity_id, chain)
	if stage <= 0:
		return -1
	return GameData.entity_stage_define(entity_id, chain, stage)

## 原版 SetWait 写入实体记录 d[3]，而不是只在脚本局部等待。
## ScriptVM 仍保持异步续行，但把同一等待值镜像到实体运行态，供
## sub_409618 等价的逻辑拍门控、调试日志和后续重入共同使用。
func set_script_wait(entity_id: int, ticks: int) -> void:
	var entity: EntityRoot = entities.get(entity_id)
	if entity == null or entity.record == null:
		return
	entity.record.script_wait_ticks = ticks

## 返回原版 d[3] 等待计数；-1 表示目标实体已不存在。
## ScriptVM 以此作为 SetWait 的完成条件，避免用渲染墙钟越过输入锁或模态暂停。
func script_wait_remaining(entity_id: int) -> int:
	var entity: EntityRoot = entities.get(entity_id)
	if entity == null or entity.record == null:
		return -1
	return maxi(0, entity.record.script_wait_ticks)

## 标记原版实体完成 wait/tick/busy 门控、可以再次进入脚本解释器的拍。
func script_dispatch_revision(entity_id: int) -> int:
	return int(_script_dispatch_revisions.get(entity_id, 0))

func wait_for_script_dispatch(entity_id: int, after_revision: int,
		waiting_vm: ScriptVM = null) -> int:
	var revision := script_dispatch_revision(entity_id)
	if revision <= after_revision and waiting_vm != null \
			and is_instance_valid(waiting_vm) and not waiting_vm.is_aborted():
		# 同一实体拍内恢复解释器，让End的返回码在遍历下个实体前生效。
		var wake := func(id: int, ready_revision: int) -> void:
			if id == entity_id and ready_revision > after_revision:
				waiting_vm.dispatch_resumed.emit()
		script_dispatch_ready.connect(wake)
		await waiting_vm.dispatch_resumed
		script_dispatch_ready.disconnect(wake)
		return script_dispatch_revision(entity_id)
	while revision <= after_revision and is_inside_tree():
		if waiting_vm != null and is_instance_valid(waiting_vm) and waiting_vm.is_aborted():
			break
		await get_tree().process_frame
		revision = script_dispatch_revision(entity_id)
	return revision

## 原版 raw[42]/raw[43] 是脚本 PC 与 saved PC（WORD 偏移）。
## 复刻端运行时字段与 raw 镜像同步，便于读档/诊断沿用同一份实体状态；
## wait/tick由同一EntityRecord维护，PC写入不额外消费实体计数。
func set_script_pc(entity_id: int, pc: int, saved_pc: int = -2) -> void:
	var entity: EntityRoot = entities.get(entity_id)
	if entity == null or entity.record == null:
		return
	entity.record.script_pc = pc
	if entity.record.raw.size() > 42:
		entity.record.raw[42] = pc
	if saved_pc != -2:
		entity.record.script_saved_pc = saved_pc
		if entity.record.raw.size() > 43:
			entity.record.raw[43] = saved_pc

## 原版 sub_409618：以 60ms 逻辑拍遍历实体，并先执行每个实体自己的
## wait/tick/PC 门控，再进入类型分支和 A 链脚本。
## Ani/移动和脚本共用EntityRecord的d3/d4/d5门控。
func _run_auto_scripts(_delta: float) -> void:
	# Redraw drives 40944C passes itself; do not also run normal 409618 ticks.
	if not _redraw_scripts.is_empty():
		return
	# 原版 sub_409618 在交互/模态处理返回非零时直接结束本次主循环，
	# 不会把墙钟时间折算成实体 tick。TalkB 的刷新循环由
	# _run_talk_b_refresh_tick() 单独驱动。
	if ui_modal_open() or (dialogue != null and dialogue.visible):
		return
	var allow_new_scripts := not input_locked
	if not allow_new_scripts and vm_scripts.is_empty():
		return
	await _run_auto_script_tick(allow_new_scripts)

func _run_talk_b_refresh_tick() -> void:
	if not _normal_script_tick_running and _redraw_scripts.is_empty():
		return
	await _dispatch_entity_tick(true, true)

func _has_menu_talk_refresh_waiter() -> bool:
	for value in vm_scripts.values():
		var vm := value as ScriptVM
		if is_instance_valid(vm) and vm.is_waiting_for_menu_talk_refresh():
			return true
	return false

func _run_menu_talk_refresh_tick() -> void:
	if not _normal_script_tick_running or not _redraw_scripts.is_empty():
		return
	await _dispatch_entity_tick(true, true)
	if speech_bubbles != null and not speech_bubbles.is_waiting_for_talk_b():
		speech_bubbles.advance(ENTITY_TICK_SECONDS)

## 412BE8/40C6EC/409B30均先等待共享DWORD差值>=60，再写当前时间。
## 每次只认领一拍；卡顿和模态结束后不按经过时间补跑。
##
## Movie Maker 录制（--write-movie）时引擎以固定 1/fps 推进游戏时间、却按最快
## 速度跑渲染，墙钟比游戏时间快数倍。这时仍用墙钟门控会让剧本 tick 在成片里被
## 拉长（动作照常、等待变慢）。SANGUO_FIXED_LOGIC=1 把逻辑拍改成按游戏内时间
## 累加，成片节奏与真人游玩一致。
func claim_logic_frame(now_msec: int = -1) -> bool:
	if now_msec < 0 and fixed_logic_clock:
		var step := float(ScriptVM.REDRAW_FRAME_MSEC)
		_logic_accum_msec += get_process_delta_time() * 1000.0
		if _logic_accum_msec < step:
			return false
		_logic_accum_msec -= step
		# 只认领一拍：掉帧后不补跑，与原版语义一致。
		if _logic_accum_msec > step:
			_logic_accum_msec = step
		return true
	if now_msec < 0:
		now_msec = Time.get_ticks_msec()
	now_msec &= 0xffffffff
	var interval := float(ScriptVM.REDRAW_FRAME_MSEC)
	if not OS.get_environment("SANGUO_STORY_RUN").is_empty():
		var logic_scale := Engine.time_scale
		if logic_scale_cap > 0.0:
			logic_scale = minf(logic_scale, logic_scale_cap)
		interval /= maxf(1.0, logic_scale)
	if ((now_msec - _logic_frame_stamp_msec) & 0xffffffff) < interval:
		return false
	_logic_frame_stamp_msec = now_msec
	return true

func begin_script_redraw(source: ScriptVM) -> void:
	_redraw_scripts[source] = true

func end_script_redraw(source: ScriptVM) -> void:
	_redraw_scripts.erase(source)

func script_redraw_tick(source: ScriptVM) -> void:
	if _redraw_scripts.has(source):
		_run_auto_script_tick(true, true)
		if speech_bubbles != null and not speech_bubbles.is_waiting_for_talk_b():
			speech_bubbles.advance(ENTITY_TICK_SECONDS)

func _run_auto_script_tick(allow_new_scripts: bool = true, redraw: bool = false) -> void:
	if not redraw:
		if _normal_script_tick_running or not _redraw_scripts.is_empty():
			return
		_normal_script_tick_running = true
	await _dispatch_entity_tick(allow_new_scripts, redraw)
	if not redraw:
		_normal_script_tick_running = false

func _wait_for_synchronous_dispatch(vm: ScriptVM) -> int:
	if is_instance_valid(vm) and _redraw_scripts.has(vm):
		# 409618's 755278 cursor survives 40944C's separate 755258 cursor.
		# Resume its remaining entities after the interpreter returns or yields.
		await vm.dispatch_returned
	return vm.dispatch_result if is_instance_valid(vm) else 0

func _dispatch_entity_tick(allow_new_scripts: bool, redraw: bool) -> void:
	for entity in entities.values():
		if not redraw and not _redraw_scripts.is_empty():
			return
		if entity == null or not is_instance_valid(entity):
			continue
		var record: EntityRecord = entity.record
		if record == null or record.type == 0 or not entity.enabled_state:
			continue
		if not record.advance_tick():
			continue
		# 40944C checks 0x20 after consuming the tick, before busy/movement.
		if redraw and (record.flags & 0x20) != 0:
			continue
		# 原版在 wait/tick 门控完成后才分流 busy 位到 407AA8；
		# busy 实体本拍不进入脚本 VM，但仍然消耗自己的逻辑拍。
		if record.busy:
			if entity is EntityRoot:
				entity.advance_walk_tick()
			continue
		# 408704先更新Ani（可写入d3），本拍仍继续进入脚本判断。
		if entity is EntityRoot and record.uses_ani() and entity.animator != null:
			entity.animator.advance_ani_tick()
		# byte(entity+0x0b)&0x10 is d2 bit28, not the drawing-layer bit12.
		# Redraw admits an existing PC even without a current A-chain stage.
		if redraw and ((record.flags & 0x10000000) == 0 \
				or (record.script_pc < 0 and _current_stage(entity.entity_id, 0) == 0)):
			continue
		# 输入锁只禁止启动新的自动脚本；已经存在的 VM 仍继续获得
		# 自己的 wait/tick/dispatch 拍，避免对话结束后 WaitWalk/SetWait
		# 与全局输入锁互相等待。
		if not allow_new_scripts and not vm_scripts.has(entity.entity_id):
			continue
		var running_vm: ScriptVM = vm_scripts.get(entity.entity_id)
		# TalkB and MenuTalk re-enter 40944C while their owner VM is suspended.
		# Keep its live interpreter state intact while the rest of the pass proceeds.
		if is_instance_valid(running_vm) and (running_vm.is_waiting_for_talk_b()
				or running_vm.is_waiting_for_menu_talk_refresh()):
			continue
		var dispatch_revision := script_dispatch_revision(entity.entity_id) + 1
		_script_dispatch_revisions[entity.entity_id] = dispatch_revision
		script_dispatch_ready.emit(entity.entity_id, dispatch_revision)
		if is_instance_valid(running_vm):
			var result := running_vm.dispatch_result
			if not redraw:
				result = await _wait_for_synchronous_dispatch(running_vm)
			if result < 0:
				return
			continue
		# 原版 script_PC == -1 时初始化 PC；非 -1 则由 VM 从保存的 WORD 游标续播。
		# 当前 VM 以稳定 AST 游标承接这一语义；条件分支的路径由游标所在范围
		# 选择，避免从根节点重新产生已经执行过的副作用。
		var define_id := _current_define_for_chain(entity.entity_id, 0)
		# 40944C允许没有A阶段的活跃PC；40EBD4直接以d44选择DefUnit，
		# 不再从A链解析。原生存档没有复刻端script_define_id，必须保留d44。
		var resume_context := redraw and record.script_pc >= 0 \
			and record.script_defunit_idx >= 0
		if resume_context:
			var stored: Dictionary = GameData.defunits.get(record.script_defunit_idx, {})
			define_id = int(stored.get("define_id", -1))
		if OS.get_environment("SANGUO_WALK_DEBUG") == "1":
			print("[auto] check entity=", entity.entity_id, " type=", entity.entity_type,
				" enabled=", entity.enabled_state, " curA=", _current_stage(entity.entity_id, 0),
				" define=", define_id, " wait=", record.script_wait_ticks,
				" tick=", record.script_tick_count, " tick_max=", record.tick_frames,
				" pc=", record.script_pc,
				" done=", completed_auto.has("%d:%d" % [entity.entity_id, define_id]))
		# 原版 End(0) 不推进 cur_A，A 链会在后续 tick 重新执行；只有
		# End(1)/End(4) 等脚本自身改变阶段时才会切换 DEFINE。不能用一个
		# completed_auto 表把 End(0) 当作一次性剧情，否则巡逻、循环待机
		# 和背景自动动作都会只执行一轮。
		if define_id <= 0:
			continue
		if _start_script(define_id, entity.entity_id, -1 if resume_context else 0,
				resume_context) < 0:
			return
		if not redraw and await _wait_for_synchronous_dispatch(
				vm_scripts.get(entity.entity_id)) < 0:
			return

func _start_script(define_id: int, entity_id: int, chain: int = 0,
		resume_context: bool = false) -> int:
	var owner: EntityRoot = entities.get(entity_id)
	var start_pc := -1
	var saved_pc := -1
	var pc_layout := ScriptVM.PC_LAYOUT_ORIGINAL
	if owner != null and owner.record != null:
		if owner.record.script_pc >= 0 or owner.record.script_saved_pc >= 0:
			pc_layout = owner.record.script_pc_layout
		var current_stage := _current_stage(entity_id, chain) if chain >= 0 else 0
		var current_defunit_idx := GameData.entity_stage_defunit_index(entity_id, chain, current_stage) \
			if chain >= 0 else -1
		if resume_context:
			start_pc = owner.record.script_pc
			saved_pc = owner.record.script_saved_pc
			current_defunit_idx = owner.record.script_defunit_idx
		elif chain > 0:
			# 原版 B/C 链启动前先把当前链的 PC 放进 d43，再从新链
			# 的 0 号 WORD 开始。这里不能套用 A 链 DEFINE/DefUnit
			# 校验，否则旧 A 链上下文会把合法的门/事件脚本拒绝掉。
			start_pc = 0
			saved_pc = owner.record.script_pc
		else:
			start_pc = owner.record.script_pc
			saved_pc = owner.record.script_saved_pc
			# PC 属于启动时的 DEFINE；阶段切换后不能把旧 AST 游标套到新脚本。
			# script_define_id 是复刻端运行时校验字段，不改变原版 raw[44] 的语义。
			if start_pc >= 0 and owner.record.script_define_id > 0 \
				and owner.record.script_define_id != define_id:
				start_pc = -1
				saved_pc = -1
			# 读档后 script_define_id 这个复刻端运行时字段可能尚未恢复，
			# 因而再用原版 d44/DefUnit 索引做一次持久状态校验。
			if start_pc >= 0 and owner.record.script_defunit_idx >= 0 \
				and current_defunit_idx >= 0 \
				and owner.record.script_defunit_idx != current_defunit_idx:
				start_pc = -1
				saved_pc = -1
			if start_pc < 0:
				start_pc = 0
				saved_pc = -1
				pc_layout = ScriptVM.PC_LAYOUT_ORIGINAL
		owner.record.script_define_id = define_id
		owner.record.script_pc_layout = pc_layout
		owner.record.script_defunit_idx = current_defunit_idx
		if owner.record.raw.size() > 44:
			owner.record.raw[44] = current_defunit_idx
		set_script_pc(entity_id, start_pc, saved_pc)
	var vm: ScriptVM = SCRIPT_VM_SCENE.instantiate()
	vm.name = "Script%d" % entity_id
	add_child(vm)
	vm.setup(self, dialogue, fader, shop_ui, battle_ui, minigame_ui, ending_ui)
	vm.float_text = float_text
	vm_scripts[entity_id] = vm
	vm_contexts[entity_id] = {
		"define_id": define_id,
		"chain": chain,
		"start_pc": start_pc,
		"saved_pc": saved_pc,
		"resume_context": resume_context,
		"defunit_idx": owner.record.script_defunit_idx if owner != null else -1,
	}
	if OS.get_environment("SANGUO_SCRIPT_CONTEXT_DEBUG") == "1":
		print("[script-context] start entity=", entity_id, " chain=", chain,
			" define=", define_id, " stage=", _current_stage(entity_id, chain),
			" pc=", start_pc, " saved_pc=", saved_pc,
			" auto_done=", completed_auto.has("%d:%d" % [entity_id, define_id]))
	vm.finished.connect(_on_script_finished.bind(entity_id))
	vm.run(define_id, entity_id, start_pc, saved_pc, pc_layout)
	return vm.dispatch_result

func _on_script_finished(mode: int, entity_id: int) -> void:
	var vm = vm_scripts.get(entity_id)
	vm_scripts.erase(entity_id)
	var context: Dictionary = vm_contexts.get(entity_id, {})
	vm_contexts.erase(entity_id)
	var entity: EntityRoot = entities.get(entity_id)
	var preserve_resume: bool = false
	if is_instance_valid(vm):
		preserve_resume = vm.is_aborted() or vm.invalid_end or vm.preserve_dispatch_context
		if preserve_resume and entity != null and entity.record != null:
			var chain := int(context.get("chain", -1))
			var current_define := _current_define_for_chain(entity_id, chain) \
				if chain >= 0 else -1
			if bool(context.get("resume_context", false)):
				var stored: Dictionary = GameData.defunits.get(
					entity.record.script_defunit_idx, {})
				current_define = int(stored.get("define_id", -1))
			if current_define != int(context.get("define_id", -1)):
				preserve_resume = false
	if is_instance_valid(vm):
		vm.queue_free()
	if entity != null and entity.record != null and not preserve_resume:
		if entity.record.script_pc >= 0:
			# End(0) 已把 d43 恢复到 d42。B/C 链返回时必须保留这个
			# A/B 上下文，不能像普通结束一样清掉 PC；阶段推进后再按
			# 当前 A 链重算复刻端的 DEFINE/DefUnit 运行态。
			set_script_pc(entity_id, entity.record.script_pc, -1)
		else:
			set_script_pc(entity_id, -1, -1)
			entity.record.script_define_id = -1
			entity.record.script_defunit_idx = -1
			if entity.record.raw.size() > 44:
				entity.record.raw[44] = -1
	if entity != null and entity.record != null and preserve_resume:
		# Interpreter error returns preserve both current and saved WORD PCs.
		# End alone restores d43 to d42 and clears d43.
		set_script_pc(entity_id, entity.record.script_pc, entity.record.script_saved_pc)
	# 只把启动时确实来自 A 链的上下文用于诊断；A 链 End(0) 不消费阶段，
	# 因而不写“一次性完成”标记。B/C 链也绝不能污染 A 链记账。
	if int(context.get("chain", -1)) == 0 and mode != 0:
		var played := int(context.get("define_id", -1))
		if played > 0 and entity != null and entity.entity_type != 5:
			completed_auto["%d:%d" % [entity_id, played]] = true
	if OS.get_environment("SANGUO_SCRIPT_CONTEXT_DEBUG") == "1":
		print("[script-context] finish entity=", entity_id, " chain=", context.get("chain", -1),
			" define=", context.get("define_id", -1), " mode=", mode,
			" pc=", entity.record.script_pc if entity != null and entity.record != null else -1,
			" stageA=", _current_stage(entity_id, 0), " stageB=", _current_stage(entity_id, 1),
			" completed=", completed_auto.has("%d:%d" % [entity_id, int(context.get("define_id", -1))]))
	_advance_script_stage(entity, entity_id, mode)
	if entity != null and entity.record != null and not preserve_resume \
		and entity.record.script_pc >= 0:
		# B/C 返回 A 链后，SetNowDef/End(mode) 可能已经改变阶段；
		# 恢复态必须指向结束后的当前 A 链，而不是启动 B/C 时的旧值。
		var resume_stage := _current_stage(entity_id, 0)
		var resume_define := _current_define_for_chain(entity_id, 0)
		var resume_defunit := GameData.entity_stage_defunit_index(entity_id, 0, resume_stage)
		entity.record.script_define_id = resume_define
		entity.record.script_defunit_idx = resume_defunit
		if entity.record.raw.size() > 44:
			entity.record.raw[44] = resume_defunit
	if pending_portals.erase(entity_id) and entity != null:
		_request_portal_change(entity)
	if player != null:
		input_locked = not input_locks.is_empty()
	if not pending_scene_change.is_empty() \
		and int(pending_scene_change.get("owner", -1)) == entity_id:
		_emit_scene_change()

func _advance_script_stage(entity: EntityRoot, entity_id: int, mode: int) -> void:
	var chain := -1
	var clear := false
	match mode:
		1, 2, 3:
			chain = mode - 1
		4, 5, 6:
			chain = mode - 4
			clear = true
	if chain < 0:
		return
	if clear:
		GameState.set_entity_stage(entity_id, chain, 0)
		if entity != null and entity.entity_type == 5:
			completed_type5[entity_id] = true
		return
	var max_stage := GameData.entity_max_stage(entity_id, chain)
	var base_stage := GameData.entity_raw_value(entity_id, 33 + chain)
	var current := GameState.advance_entity_stage(entity_id, chain, max_stage, base_stage)
	if entity != null and entity.entity_type == 5 and (mode != 1 or current == 0):
		completed_type5[entity_id] = true

func _update_triggers() -> void:
	# 4081F8/408E5C在入口检查Act；剧情的SetWalk仍可经过触发区域。
	if player == null or not player_act or input_locked or ui_modal_open():
		return
	var foot := _player_foot_rect()
	var portal_candidate: EntityRoot
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity):
			continue
		if entity.entity_type != 10 and entity.entity_type != 15 and entity.entity_type != 16:
			continue
		if not entity.enabled_state:
			continue
		# 4081F8 rejects the original d62 lock before checking portal collision.
		if entity.entity_type == 10 and is_entity_blocked(entity.entity_id):
			continue
		var inside := _trigger_rect(entity).intersects(foot)
		if OS.get_environment("SANGUO_WALK_DEBUG") == "1" and entity.entity_type == 10:
			print("[trig] id=", entity.entity_id, " inside=", inside,
				" armed=", trigger_armed.get(entity.entity_id, false),
				" cond_ok=", _portal_condition_ok(entity),
				" depth=", player_priority(), " dir=", player.direction,
				" pos=", player.position, " box=", _trigger_rect(entity))
		if not inside:
			trigger_armed[entity.entity_id] = true
			continue
		if entity.entity_type == 16:
			continue
		if entity.entity_type == 10:
			# 传送点：槽位初始为「已消费」。这样从别的场景传送落在门盒正中心时
			# （场景 3 → 场景 2 的落点 (504,155) 就是门盒中心）不会立刻被弹回去，
			# 玩家走出门盒后再进来才生效。
			if not bool(trigger_armed.get(entity.entity_id, false)):
				if OS.get_environment("SANGUO_WALK_DEBUG") == "1" and entity.entity_id == 9:
					print("[portal] id=9 inside but NOT armed")
				continue
			# 4081F8 的 d50/d51 也参与触发；只在诊断里算会让门盒边缘提前换图。
			if not _portal_condition_ok(entity):
				continue
			if portal_candidate == null or entity.position.distance_squared_to(player.position) \
					< portal_candidate.position.distance_squared_to(player.position):
				portal_candidate = entity
			continue
		# 事件区（type=15）：进区触发一次，离开后重新布防。
		if not bool(trigger_armed.get(entity.entity_id, true)):
			continue
		if portal_candidate != null:
			continue
		trigger_armed[entity.entity_id] = false
		_trigger_event_zone(entity)
		return
	if portal_candidate != null:
		trigger_armed[portal_candidate.entity_id] = false
		_trigger_portal(portal_candidate)

func _trigger_portal(entity: EntityRoot) -> void:
	# 触发已经由 _update_triggers 判定：点击行走的状态到此结束，剩下的换图/B 链
	# 由下面统一处理。必须连 move_target_active / pending_click_entity 一起清，
	# 否则换图后这张地图的「点击行走」状态还留在 true。
	move_target_active = false
	pending_click_entity = -1
	if player != null and is_instance_valid(player):
		player.set_manual_motion(Vector2.ZERO)
	if OS.get_environment("SANGUO_WALK_DEBUG") == "1":
		var record: EntityRecord = entity.record
		print("[portal] TRIGGER id=", entity.entity_id, " cond=", record.depth_condition,
			" dirmask=", record.direction_mask,
			" -> scene ", record.portal_scene,
			" player=", player.position if player != null else Vector2.ZERO,
			" dir=", player.direction if player != null else -1)
	var define_id := _current_define_for_chain(entity.entity_id, 1)
	if define_id > 0 and not GameData.define_body(define_id).contains("ChangeScene"):
		pending_portals[entity.entity_id] = true
		_start_script(define_id, entity.entity_id, 1)
		return
	_request_portal_change(entity)

## 原版 sub_4081F8：d50>0 时必须等于玩家实时 d22（sub_406E50 从 L2 求的深度），
## d51 是方向掩码，只认玩家当前朝向对应的那一位。
func _portal_condition_ok(entity: EntityRoot) -> bool:
	var record: EntityRecord = entity.record
	if not record.has_trigger_conditions:
		return true
	var cond: int = record.depth_condition
	if cond > 0 and cond != player_priority():
		return false
	var dir_mask: int = entity.record.direction_mask
	if dir_mask != 0 and player != null:
		var d := player.direction
		if d < 1 or d > 8:
			return false
		if (dir_mask & (1 << (d - 1))) == 0:
			return false
	return true

## 玩家实时 d22（sub_406E50）：脚下 L2 网格里 >1 的最小值。无值时为 1。
## 对外契约：玩家实时 d22（sub_406E50），传送点的 d50 条件与它比较。
func player_priority() -> int:
	if player == null:
		return 1
	return compute_entity_depth(player)

func _request_portal_change(entity: EntityRoot) -> void:
	var record: EntityRecord = entity.record
	if not record.has_portal_destination:
		return
	var target_scene: int = record.portal_scene
	var target_x: int = record.portal_position.x
	var target_y: int = record.portal_position.y
	var target_dir: int = record.portal_direction
	if target_scene < 0 or target_x < 0 or target_y < 0:
		return
	# 原版 4081F8 先以 d52-d54 切图，再在 d60/d61 任一非零时
	# 用 40701C 把玩家落点改到备用坐标；这不是寻路修正，而是门记录的最终落点。
	var final_x := -1
	var final_y := -1
	if record.raw.size() > 61 and (int(record.raw[60]) != 0 or int(record.raw[61]) != 0):
		final_x = int(record.raw[60])
		final_y = int(record.raw[61])
	request_scene_change(target_scene, target_x, target_y, target_dir, final_x, final_y)

func _trigger_event_zone(entity: EntityRoot) -> void:
	var define_id := _current_define_for_chain(entity.entity_id, 1)
	if define_id > 0:
		_start_script(define_id, entity.entity_id, 1)

func _update_encounters(_delta: float) -> void:
	# Legacy isolated probes can suppress random battles. Continuous story runs
	# keep this unset so encounters, losses and rewards remain part of the run.
	if OS.get_environment("SANGUO_NO_ENCOUNTER") == "1":
		return
	if battle_requested or battle_ui == null or player == null:
		return
	if input_locked or not player_act or ui_modal_open() or not vm_scripts.is_empty():
		return
	var evasion := _encounter_evasion_flags()
	if evasion & 4:
		return
	var roll_range := 100
	if evasion & 2:
		roll_range = 200
	elif evasion & 1:
		roll_range = 140
	var foot := _player_foot_rect()
	var moving := player.record.busy or player.manual_moving \
		or move_target_active or walk_in_progress() or _player_moved_this_tick
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity):
			continue
		if entity.entity_type != 16 or not entity.enabled_state:
			continue
		if not entity.record.has_encounter_data:
			continue
		if not _trigger_rect(entity).intersects(foot):
			continue
		# 4084E0: only an overlapping, moving player's logical tick consumes
		# raw61. Even the decrement to zero returns without rolling this tick.
		var remaining: int = entity.record.encounter_initial_cooldown
		if remaining > 0:
			if moving:
				remaining -= 1
				entity.record.raw[61] = remaining
			encounter_cooldowns[entity.entity_id] = remaining
			continue
		var cond: int = entity.record.depth_condition
		if cond > 0 and cond != player_priority():
			continue
		var dir_mask: int = entity.record.direction_mask
		if dir_mask != 0 and (dir_mask & (1 << (player.direction - 1))) == 0:
			continue
		var chosen := 0
		for group in entity.record.encounter_groups():
			var battle_id: int = group.battle_id
			var threshold: int = group.threshold
			if battle_id <= 0 or threshold <= 0:
				continue
			if GameState.rng.range_int(0, roll_range - 1) < threshold:
				chosen = battle_id
				break
		var cooldown_frames: int = entity.record.encounter_interval
		if evasion & 2:
			cooldown_frames += cooldown_frames / 2
		elif evasion & 1:
			cooldown_frames += cooldown_frames * 3 / 10
		entity.record.raw[61] = cooldown_frames
		encounter_cooldowns[entity.entity_id] = cooldown_frames
		if chosen > 0:
			_start_encounter(chosen, entity.record.encounter_background)
			return

func debug_encounter(entity_id: int) -> void:
	var entity: EntityRoot = entities.get(entity_id)
	if entity == null or entity.entity_type != 16:
		print("[debug] encounter entity ", entity_id, " invalid")
		return
	for group in entity.record.encounter_groups():
		var battle_id: int = group.battle_id
		if battle_id > 0:
			print("[debug] encounter zone ", entity_id, " battle=", battle_id, " terrain=", entity.record.encounter_background)
			_start_encounter(battle_id, entity.record.encounter_background)
			return
	print("[debug] encounter zone ", entity_id, " has no battle")

func _encounter_evasion_flags() -> int:
	var flags := 0
	for character_id in GameState.party:
		var character := GameState.character(int(character_id))
		for item_id in character.get("equipment", []):
			if int(item_id) <= 0:
				continue
			flags |= int(GameData.item(int(item_id)).get("extra_flags", 0))
	return flags

func _start_encounter(battle_id: int, encounter_background: int = 0) -> void:
	if battle_ui == null or not battle_ui.has_method("open"):
		return
	battle_requested = true
	_update_walk_cursor(0.0)
	lock_input(self)
	cancel_all_walks()
	var result: int = await battle_ui.open(battle_id, encounter_background, true)
	unlock_input(self)
	battle_requested = false
	_update_walk_cursor(0.0)
	print("[encounter] battle ", battle_id, " result=", result)
	# BattleScene's -1 is normal escape and -2 is a WarData-allowed defeat.
	# Original 4084E0 resumes the map after 40EB10 for both; only 0 is fatal.
	if result == 0:
		request_game_over()

func _trigger_rect(entity: EntityRoot) -> Rect2:
	var box: Rect2 = entity.record.box
	if box.size.x > 0 and box.size.y > 0:
		if scene_id == 2 and entity.entity_id == 9:
			return Rect2(entity.position - Vector2(16, 16), Vector2(32, 32))
		# 世界地图门同样用 TKMat 原盒，不能外扩：南蛮村北窄路紧贴门盒，
		# 扩大后会吞掉这条唯一的出谷路线。
		return box
	return Rect2(entity.position - Vector2(20, 16), Vector2(40, 32))

func _player_foot_rect() -> Rect2:
	return Rect2(player.position - Vector2(10, 8), Vector2(20, 16))

func _apply_entity_override(entity: EntityRoot) -> void:
	var override: Dictionary = GameState.entity_overrides.get(entity.entity_id, {})
	if override.is_empty():
		return
	var restored_runtime := _apply_runtime_override(entity, override)
	if override.has("enabled"):
		entity.set_entity_enabled(bool(override.enabled))
	if override.has("visible"):
		entity.set_entity_visible(bool(override.visible))
	if override.has("x") and override.has("y"):
		entity.set_map_position(Vector2(float(override.x), float(override.y)))
	if override.has("dir"):
		entity.set_direction_value(int(override.dir))
	if override.has("cha_pic") and not _runtime_cha_pic_matches(override, restored_runtime):
		# 原版 SetChaPic 是永久改 TKMat 表项，切场景后造型仍然保留。
		entity.set_cha_pic(int(override["cha_pic"]))
	if override.has("block"):
		entity.blocked = bool(override.block)
	if override.has("taken") and entity.entity_type == 110:
		entity.pickup_taken = true
		entity.mark_pickup_taken()
	entity.depth_dirty = true

func get_runtime_entities() -> Array:
	return entities.values()

func _handle_skip(_delta: float) -> void:
	# Modal UIs also use Escape; polling Input ignores their handled-event state.
	if ui_modal_open():
		return
	if Input.is_action_just_pressed("skip_cutscene") and not vm_scripts.is_empty():
		_abort_scripts_and_walks()
		if fader != null and fader.has_method("clear"):
			fader.clear()

func _abort_scripts_and_walks() -> void:
	var running: Array = vm_scripts.values()
	for vm in running:
		if vm != null and is_instance_valid(vm) and vm.has_method("prepare_abort"):
			vm.prepare_abort()
	if not running.is_empty():
		cancel_all_walks()
	for vm in running:
		if vm != null and is_instance_valid(vm) and vm.has_method("abort"):
			vm.abort()

func lock_input(source: Object) -> void:
	input_locks[source] = true
	input_locked = true

func unlock_input(source: Object) -> void:
	input_locks.erase(source)
	input_locked = not input_locks.is_empty()

func enable_entity(id: int) -> void:
	GameState.set_entity_state(id, "enabled", true)
	GameState.set_entity_state(id, "visible", true)
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_entity_enabled(true)
		entity.set_entity_visible(true)

func disable_entity(id: int) -> void:
	GameState.set_entity_state(id, "enabled", false)
	GameState.set_entity_state(id, "visible", false)
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_entity_enabled(false)
		entity.set_entity_visible(false)

func restore_entity_at_origin(id: int) -> void:
	var record := GameData.entity(id)
	if record.is_empty():
		return
	var x := float(record.get("x", 0))
	var y := float(record.get("y", 0))
	var dir := int(record.get("dir", 1))
	GameState.set_entity_state(id, "enabled", true)
	GameState.set_entity_state(id, "visible", true)
	GameState.set_entity_state(id, "x", x)
	GameState.set_entity_state(id, "y", y)
	GameState.set_entity_state(id, "dir", dir)
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_entity_enabled(true)
		entity.set_entity_visible(true)
		entity.set_pos(x, y, dir)

func set_entity_enabled_state(id: int, on: bool) -> void:
	GameState.set_entity_state(id, "enabled", on)
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_entity_enabled(on)

func set_entity_visible_state(id: int, on: bool) -> void:
	GameState.set_entity_state(id, "visible", on)
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_entity_visible(on)

func set_entity_position(id: int, x: float, y: float, direction: int) -> void:
	var entity: EntityRoot = entities.get(id)
	if entity != null:
		entity.set_pos(x, y, direction)
		GameState.set_entity_state(id, "x", x)
		GameState.set_entity_state(id, "y", y)
		if direction >= 1 and direction <= 8:
			GameState.set_entity_state(id, "dir", direction)

func cancel_all_walks() -> void:
	for entity in entities.values():
		if entity == null or not is_instance_valid(entity):
			continue
		if entity.has_method("stop_walk") and entity.get("moving") == true:
			entity.stop_walk()

func get_l1_texture() -> Texture2D:
	return l1_texture

func l2_at(x: int, y: int) -> int:
	if l2_bytes.is_empty() or x < 0 or y < 0 or x >= l2_width or y >= l2_height:
		return 1
	return l2_bytes[y * l2_width + x]

## 原版 sub_4075C0：1=上 2=右上 3=右 4=右下 5=下 6=左下 7=左 8=左上。
func dir_from_vector(v: Vector2) -> int:
	return EntityRoot.dir_from_vector(v)

func can_walk(pos: Vector2, exclude) -> bool:
	if l2_bytes.is_empty():
		return true
	# 不能用固定边距卡住：脚本 ChangeScene(0,1692,2995) 的出生点距地图底边仅 5px，
	# 旧实现用 map_size-6 判定，导致开局后任何一步都不可走（单击主角不移动的根因）。
	if pos.x < 0.0 or pos.y < 0.0 or pos.x >= map_size.x or pos.y >= map_size.y:
		if OS.get_environment("SANGUO_WALK_DEBUG") == "1":
			print("[can_walk] OUT OF BOUNDS pos=", pos, " map=", map_size)
		return false
	var size := Vector2(16, 10)
	if exclude is EntityRoot:
		size = exclude.get_box_size()
	var edges := _walk_edge_flags_at(pos, size)
	if edges != 0:
		if OS.get_environment("SANGUO_WALK_DEBUG") == "1":
			print("[can_walk] BLOCKED pos=", pos, " edges=0x", String.num_int64(edges, 16))
		return false
	# NPC 不阻挡玩家：原版判定只看地形网格。
	return true

## 原版40723C：逐像素扫描碰撞盒四条边，含右/下边界；bit位用于407AA8避障。
func _walk_edge_flags_at(pos: Vector2, size: Vector2) -> int:
	if l2_bytes.is_empty():
		return 0
	var bounds := _footprint_bounds(pos, size)
	var left: int = bounds.left
	var top: int = bounds.top
	var right: int = bounds.right
	var bottom: int = bounds.bottom
	var flags := 0
	for x in range(left, right + 1):
		if l2_at(x, top) == 0:
			flags |= 1
		if l2_at(x, bottom) == 0:
			flags |= 0x100
	for y in range(top, bottom + 1):
		if l2_at(left, y) == 0:
			flags |= 0x10
		if l2_at(right, y) == 0:
			flags |= 0x1000
	return flags

func _footprint_bounds(pos: Vector2, size: Vector2) -> Dictionary:
	var left := int(pos.x) - (int(size.x) >> 1)
	var top := int(pos.y) - (int(size.y) >> 1)
	var right := left + int(size.x)
	var bottom := top + int(size.y)
	if left < 1:
		right = int(size.x) + left
		left = 0
	else:
		right = mini(right, l2_width - 1)
	if top < 1:
		bottom = int(size.y) + top
		top = 0
	else:
		bottom = mini(bottom, l2_height - 1)
	return {"left": left, "top": top, "right": right, "bottom": bottom}

func _build_walk_edge_masks(size: Vector2i) -> Dictionary:
	var count := l2_width * l2_height
	var horizontal := PackedByteArray()
	var vertical := PackedByteArray()
	horizontal.resize(count)
	vertical.resize(count)
	var prefix := PackedInt32Array()
	var half_x := size.x >> 1
	prefix.resize(l2_width + 1)
	for y in l2_height:
		var row := y * l2_width
		prefix[0] = 0
		for x in l2_width:
			prefix[x + 1] = prefix[x] + (1 if l2_bytes[row + x] == 0 else 0)
		for x in l2_width:
			var left := x - half_x
			var right := left + size.x
			if left < 1:
				right = size.x + left
				left = 0
			else:
				right = mini(right, l2_width - 1)
			if right >= left and prefix[right + 1] > prefix[left]:
				horizontal[row + x] = 1
	var half_y := size.y >> 1
	prefix.resize(l2_height + 1)
	for x in l2_width:
		prefix[0] = 0
		for y in l2_height:
			prefix[y + 1] = prefix[y] + (1 if l2_bytes[y * l2_width + x] == 0 else 0)
		for y in l2_height:
			var top := y - half_y
			var bottom := top + size.y
			if top < 1:
				bottom = size.y + top
				top = 0
			else:
				bottom = mini(bottom, l2_height - 1)
			if bottom >= top and prefix[bottom + 1] > prefix[top]:
				vertical[y * l2_width + x] = 1
	return {"horizontal": horizontal, "vertical": vertical}

func _walk_masks_for(size: Vector2i) -> Dictionary:
	if _walk_edge_revision != _l2_revision or _walk_edge_size != size \
			or _walk_edge_h.is_empty() or _walk_edge_v.is_empty():
		var masks := _build_walk_edge_masks(size)
		_walk_edge_h = masks.horizontal
		_walk_edge_v = masks.vertical
		_walk_edge_size = size
		_walk_edge_revision = _l2_revision
	return {"horizontal": _walk_edge_h, "vertical": _walk_edge_v}

func _walk_edge_flags_from_masks(pos: Vector2i, size: Vector2i,
		horizontal: PackedByteArray, vertical: PackedByteArray) -> int:
	var left := pos.x - (size.x >> 1)
	var top := pos.y - (size.y >> 1)
	var right := left + size.x
	var bottom := top + size.y
	if left < 1:
		right = size.x + left
		left = 0
	else:
		right = mini(right, l2_width - 1)
	if top < 1:
		bottom = size.y + top
		top = 0
	else:
		bottom = mini(bottom, l2_height - 1)
	var flags := 0
	var row_top := top * l2_width
	var row_bottom := bottom * l2_width
	if horizontal[row_top + pos.x] != 0:
		flags |= 1
	if horizontal[row_bottom + pos.x] != 0:
		flags |= 0x100
	if vertical[pos.y * l2_width + left] != 0:
		flags |= 0x10
	if vertical[pos.y * l2_width + right] != 0:
		flags |= 0x1000
	return flags

## 原版 406E50 扫描 d18..d21（碰撞盒左上/宽高）取最小非 0/1/255 值作 d22 深度。
## d18/d19 由 407AA8 行走更新与 407070 移动同步维护（见 EntityRecord.move_to），
## 因此这里直接沿用 record.box，与原本行为一致；不另做实时推导。
func compute_entity_depth(entity: EntityRoot) -> int:
	if entity.record == null:
		return 1
	if entity.record.skip_occlusion:
		return int(entity.entity_depth)
	return _depth_in_box(entity.record.box, int(entity.entity_depth))

## 原版406E50：逐字节扫描d18..21，1/0/255不参与最小值。
## 循环不含右/下端点；越界端点先夹到width-1/height-1，再作排他边界。
## 完全不相交时原函数不写d22，保留已有深度。
func _depth_in_box(box: Rect2, previous: int) -> int:
	if l2_bytes.is_empty():
		return previous
	if box.position.x >= l2_width or box.end.x <= 0 or box.position.y >= l2_height or box.end.y <= 0:
		return previous
	var left := maxi(0, int(box.position.x))
	var top := maxi(0, int(box.position.y))
	var right := mini(l2_width - 1, int(box.end.x))
	var bottom := mini(l2_height - 1, int(box.end.y))
	var minimum := 255
	for y in range(top, bottom):
		var row := y * l2_width
		for x in range(left, right):
			var value := l2_bytes[row + x]
			if value > 1 and value < minimum:
				minimum = value
	return 1 if minimum == 255 else minimum

func request_scene_change(target_scene: int, x: int, y: int, direction: int,
	final_x: int = -1, final_y: int = -1, script_owner: int = -1) -> void:
	if OS.get_environment("SANGUO_SCRIPT_CONTEXT_DEBUG") == "1":
		print("[scene-change] request=", [target_scene, x, y, direction],
			" player=", player.position, " contexts=", vm_contexts,
			" pending_portals=", pending_portals, " stack=", get_stack())
	pending_scene_change = {
		"scene": target_scene,
		"x": x,
		"y": y,
		"dir": direction,
		"final_x": final_x,
		"final_y": final_y,
		"owner": script_owner,
	}
	# Ambient End(0) loops never collectively become idle. Only the requesting
	# interpreter may defer its own transition until its remaining commands finish.
	if script_owner < 0 or not vm_scripts.has(script_owner):
		_emit_scene_change()

func request_game_over() -> void:
	game_over_requested.emit()

func _emit_scene_change() -> void:
	if pending_scene_change.is_empty():
		return
	var change := pending_scene_change.duplicate()
	pending_scene_change.clear()
	# Main applies the transition deferred. Retire this map's input immediately
	# so the rest of this tick cannot start a random battle on a departing map.
	lock_input(self)
	scene_change_requested.emit(int(change.scene), int(change.x), int(change.y), int(change.dir),
		int(change.final_x), int(change.final_y))
