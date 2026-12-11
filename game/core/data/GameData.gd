extends Node
## 原版 TKMat / TKD / TKT / TKS 数据装载与跨域查询入口。
## 技能记录归 GameSkillCatalog，TKT 解码归 GameTextParser；公共 API 与装载顺序保持不变。

var scene_manifest: Array = []
var scenes: Dictionary = {}
var entities: Dictionary = {}
var defines: Dictionary = {}
var defunits: Dictionary = {}
var texts: Dictionary = {}
var entity_scripts: Dictionary = {}
var cha_manifest: Dictionary = {}
var ani_manifest: Dictionary = {}
var item_records: Dictionary = {}
var item_by_index: Array = []
var mu_icon_frames: Array = []
const PORTRAIT_FA_LARGE := "fa_large"
const PORTRAIT_FA_SMALL := "fa_small"
const PORTRAIT_MENU := "mu"
const PORTRAIT_MENU_FRAME_BASE := 211
const PORTRAIT_MENU_COUNT := 31
const PORTRAIT_HD_ROOT := "hd/portraits"
## 技能域持有战斗记录；以下属性保留旧接口并直接返回同一份容器。
var skill_catalog: GameSkillCatalog = GameSkillCatalog.new()

var skill_records: Dictionary:
	get:
		return skill_catalog.skill_records
	set(value):
		skill_catalog.skill_records = value

var warpc_records: Dictionary:
	get:
		return skill_catalog.warpc_records
	set(value):
		skill_catalog.warpc_records = value

var tkkon_records: Array:
	get:
		return skill_catalog.tkkon_records
	set(value):
		skill_catalog.tkkon_records = value

var tkact_records: Array:
	get:
		return skill_catalog.tkact_records
	set(value):
		skill_catalog.tkact_records = value

var battle_records: Dictionary = {}
var shop_records: Array = []
var warway_records: Dictionary = {}
var entity_to_character: Dictionary = {}
## 原版 byte_755B74[250]：场景 → BGM，取自真实存档 BlockA +0x5C
var scene_bgm_table: Array = []

var speaker_names: Dictionary = {
	0: "我",
	## 实体 20 是 type=20（Ani 特效对象，不是角色），Cha 块映射覆盖不到，只能直接命名。
	## Black 开场三仙里 21/23 是 type=200，由 SAGE_CHA_BLOCKS 按 Cha 块 33/34 自动解析。
	20: "南华老仙",
	309: "？？？",
}

func _ready() -> void:
	_load_all()

func _load_all() -> void:
	scene_manifest = Assets.load_json("grp/sc/manifest.json")
	if scene_manifest == null:
		scene_manifest = []
	for record in scene_manifest:
		if String(record.get("type", "")) == "image":
			scenes[int(record.scene_id)] = record

	var entity_list: Array = Assets.load_json("data/tkmat.json")
	if entity_list == null:
		entity_list = []
	for record in entity_list:
		entities[int(record.index)] = record

	var define_list: Array = Assets.load_json("text/tkd_defines_sc.json")
	if define_list == null:
		define_list = []
	for record in define_list:
		defines[int(record.id)] = record
	_apply_script_patches()

	texts = Assets.load_json("text/tkt_sc_by_id.json")
	if texts == null:
		texts = {}

	var defunit_list: Array = Assets.load_json("data/tkdefunit.json")
	if defunit_list == null:
		defunit_list = []
	for record in defunit_list:
		var define_id := int(record.define_id)
		defunits[int(record.index)] = record
		if define_id == 0:
			continue
		var entity_id := define_id >> 16
		if not entity_scripts.has(entity_id):
			entity_scripts[entity_id] = []
		entity_scripts[entity_id].append(define_id)
	_compute_hidden_item_pickups()

	cha_manifest = Assets.load_json("jvg/Cha/manifest.json")
	ani_manifest = Assets.load_json("jvg/Ani/manifest.json")
	if cha_manifest == null:
		cha_manifest = {"blocks": []}
	if ani_manifest == null:
		ani_manifest = {"blocks": []}

	var item_list: Array = Assets.load_json("data/tkitem.json")
	if item_list == null:
		item_list = []
	for record in item_list:
		item_records[int(record.item_id)] = record
		item_by_index.append(record)
	for pet_item_id in PetEquipment.item_ids():
		var pet_record := PetEquipment.game_item_record(pet_item_id)
		item_records[pet_item_id] = pet_record
		item_by_index.append(pet_record)
	texts.merge(PetEquipment.game_texts(), true)

	var skill_list: Array = Assets.load_json("data/tkskill.json")
	if skill_list == null:
		skill_list = []
	for record in skill_list:
		skill_records[int(record.index)] = record

	var warpc_list: Array = Assets.load_json("data/warpc.json")
	if warpc_list == null:
		warpc_list = []
	for record in warpc_list:
		warpc_records[int(record.index)] = record
		var linked := int(record.get("entity_link", 0))
		if linked > 0:
			entity_to_character[linked] = int(record.index)

	tkkon_records = Assets.load_json("data/tkkon.json")
	if tkkon_records == null:
		tkkon_records = []
	tkact_records = Assets.load_json("data/tkact.json")
	if tkact_records == null:
		tkact_records = []

	var battle_list: Array = Assets.load_json("data/wardata.json")
	if battle_list == null:
		battle_list = []
	for record in battle_list:
		battle_records[int(record.battle_id)] = record

	shop_records = Assets.load_json("data/tkshop.json")
	if shop_records == null:
		shop_records = []
	for item_id in PetEquipment.item_ids():
		if int(PetEquipment.item(item_id).get("cost", 0)) <= 0:
			continue
		var item_ref := -1
		for index in item_by_index.size():
			if int(item_by_index[index].get("item_id", -1)) == item_id:
				item_ref = index
				break
		if item_ref < 0:
			continue
		shop_records.append({
			"index": 10000 + item_id,
			"area_id": 4,
			"item_ref": item_ref,
			"condition": PetEquipment.ALWAYS_STOCK_CONDITION,
			"display": 0,
			"reserved": 0,
		})

	var warway_list: Array = Assets.load_json("data/warway.json")
	if warway_list == null:
		warway_list = []
	for record in warway_list:
		warway_records[int(record.map_id)] = record

	var bgm_list: Array = Assets.load_json("data/scene_bgm.json")
	if bgm_list != null:
		scene_bgm_table = bgm_list

func entity(id: int) -> Dictionary:
	return entities.get(id, {})

func scene(id: int) -> Dictionary:
	return scenes.get(id, {})

func scene_name(id: int) -> String:
	return String(scene(id).get("name", ""))

func scene_entities(scene_id: int) -> Array:
	var result: Array = []
	for record in entities.values():
		var type_id := int(record.type)
		if type_id == 0:
			continue
		var owner_scene := int(record.scene)
		var override: Dictionary = GameState.entity_overrides.get(int(record.index), {})
		var is_here := override.has("scene") and int(override["scene"]) == scene_id
		if owner_scene == -1 or owner_scene == scene_id or is_here:
			result.append(record.duplicate(true))
	result.sort_custom(func(a, b): return int(a.index) < int(b.index))
	return result

func cha_frames(block: int) -> Array:
	var blocks: Array = cha_manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return []
	return blocks[block].get("frames", [])

func ani_frames(block: int) -> Array:
	var blocks: Array = ani_manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return []
	return blocks[block].get("frames", [])

## TKMat 的 d14（帧索引）对 type=200 存的是 **Cha.JVG 全局帧号**：跨块累加计数。
## 例：南华老仙 #305 cha=32 frame=929 -> 全局第 929 帧落在块 32 的第 14 帧。
## 直接当作块内下标会让 973 个 type=200 实体全部越界。
func cha_local_frame(block: int, global_frame: int) -> int:
	var blocks: Array = cha_manifest.get("blocks", [])
	if block < 0 or block >= blocks.size() or global_frame < 0:
		return global_frame
	return global_frame - cha_block_base(block)

## 块在整张 Cha.JVG 中的全局首帧号（跨块累加），即原版 SetChaPic 写入的 d52。
func cha_block_base(block: int) -> int:
	var blocks: Array = cha_manifest.get("blocks", [])
	if block <= 0 or blocks.is_empty():
		return 0
	var base := 0
	for i in mini(block, blocks.size()):
		base += (blocks[i].get("frames", []) as Array).size()
	return base

var _cursor_manifest: Dictionary = {}

## Cur.JVG：鼠标/行走光标精灵（22 块）。SetCursor(1,3,*) 用块 1 的帧。
func cursor_frames(block: int) -> Array:
	if _cursor_manifest.is_empty():
		var manifest = Assets.load_json("jvg/Cur/manifest.json")
		_cursor_manifest = manifest if manifest != null else {"blocks": []}
	var blocks: Array = _cursor_manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return []
	return blocks[block].get("frames", [])

func script_for_entity(id: int) -> int:
	if not entity_scripts.has(id):
		return -1
	var list: Array = entity_scripts[id]
	var fallback := -1
	for define_id in list:
		var block := int(define_id) & 0xFFFF
		if block == 0:
			return int(define_id)
		if fallback == -1:
			fallback = int(define_id)
	return fallback

func entity_raw_value(id: int, index: int, fallback: int = 0) -> int:
	var record: Dictionary = entities.get(id, {})
	var raw: Array = record.get("raw", [])
	if index < 0 or index >= raw.size():
		return fallback
	return int(raw[index])

func entity_max_stage(id: int, chain: int) -> int:
	return entity_raw_value(id, 30 + chain)

func entity_chain_head(id: int, chain: int) -> int:
	return entity_raw_value(id, 39 + chain)

func chain_define_id(head_index: int, stage: int) -> int:
	var index := chain_defunit_index(head_index, stage)
	if index < 0:
		return -1
	var target: Dictionary = defunits.get(index, {})
	return int(target.get("define_id", -1))

## 原版 sub_4066F0 的 DefUnit 链定位结果，对应 TKMat.raw[44]。
## 与 DEFINE ID 分开保存，供 script_PC 恢复时检查阶段是否已经改变。
func chain_defunit_index(head_index: int, stage: int) -> int:
	if head_index <= 0 or stage <= 0 or not defunits.has(head_index):
		return -1
	var index := head_index
	var step := 1
	while step < stage:
		var record: Dictionary = defunits.get(index, {})
		var next_index := int(record.get("next", 0))
		if next_index == 0 or not defunits.has(next_index):
			return -1
		index = next_index
		step += 1
	return index

## === 隐形脚本物品（复刻端高光范围）===
## 原版除 50 条 type110 外，还有一批**完全不可见**的脚本对象：type 5/20、d9
## (anim_set)=0 因此 406864 拿不到 JVG 句柄、什么都不画，它们自身的 DEFINE 只做
## 「走位 + GetItem + Disable」——这就是原作里靠瞎点找到的隐藏物品。
## 实例：左慈住所 #1794（DEFINE 117571840 → GetItem(101,2) 麒麟魂×2）、
##       于吉住處 #1795（DEFINE 117637376 → GetItem(104,1) 金鹏魂×1）。
## 复刻端的可发现性高光只认 type110 时，这两间屋子的隐藏物品永远不亮。
## 判定只看原始数据与脚本文本，不按场景/实体编号硬编码。
const HIDDEN_PICKUP_TYPES := [5, 20]
## DEFINE 正文里允许出现的命令：只做走位、发放、收尾，没有任何对话/战斗/
## 条件分支。出现别的命令就说明它同时承担剧情，不算「拿东西的无形物件」。
const HIDDEN_PICKUP_COMMANDS := {
	"SetWalk": true, "SetPos": true, "WaitWalk": true, "GetItem": true,
	"Disable": true, "End": true, "Nop": true, "SetWait": true,
	"SetCursor": true, "PlayerAct": true, "SetAni": true, "PlaySound": true,
	"StopSound": true, "FadeOut": true, "FadeIn": true, "StopWalk": true,
	"SetVisible": true, "Enable": true, "SetEnabled": true, "SetFlag": true,
	"AddFlag": true, "SetTick": true,
}
var hidden_item_pickups: Dictionary = {}

## 重制版对原版脚本的数值补丁（资产文件本身不改，只改内存里的脚本文本）。
## 94109954 = 司礼监交回蜀国回信的结算段：原版仅 GetItem(10000,300)。
const SCRIPT_PATCHES := {
	94109954: [
		["GetItem(10000,300)", "GetItem(10000,600)\n  AddTeamJP(50)"],
	],
}

func _apply_script_patches() -> void:
	for define_id in SCRIPT_PATCHES:
		var record: Dictionary = defines.get(define_id, {})
		if record.is_empty():
			continue
		var body := String(record.get("body", ""))
		var original := body
		for patch in SCRIPT_PATCHES[define_id]:
			body = body.replace(String(patch[0]), String(patch[1]))
		if body != original:
			record["body"] = body

## 该实体是否是「隐形脚本物品」：不画任何东西、DEFINE 只拿东西。
func is_hidden_item_pickup(id: int) -> bool:
	return hidden_item_pickups.has(id)

func _compute_hidden_item_pickups() -> void:
	hidden_item_pickups.clear()
	for entity_id in entity_scripts:
		var record: Dictionary = entities.get(entity_id, {})
		if record.is_empty():
			continue
		if not HIDDEN_PICKUP_TYPES.has(int(record.get("type", 0))):
			continue
		# d9 != 0 的实体本来就会画 Ani/Cha 精灵，是有形物件，不在这里处理。
		var raw: Array = record.get("raw", [])
		if raw.size() > 9 and int(raw[9]) != 0:
			continue
		var got_item := false
		var pickup_only := true
		for define_id in entity_scripts[entity_id]:
			var body := define_body(int(define_id))
			if body.contains("GetItem("):
				got_item = true
			if not _pickup_only_define(body):
				pickup_only = false
				break
		if pickup_only and got_item:
			hidden_item_pickups[entity_id] = true

func _pickup_only_define(body: String) -> bool:
	if body.strip_edges().is_empty():
		return false
	for line in body.split("\n"):
		var text := line.strip_edges()
		if text.is_empty() or text.begins_with(";") or text.begins_with("//"):
			continue
		var paren := text.find("(")
		if paren <= 0:
			return false
		if not HIDDEN_PICKUP_COMMANDS.has(text.substr(0, paren)):
			return false
	return true

func entity_stage_define(id: int, chain: int, stage: int) -> int:
	var head := entity_chain_head(id, chain)
	if head <= 0:
		return -1
	return chain_define_id(head, stage)

func entity_stage_defunit_index(id: int, chain: int, stage: int) -> int:
	return chain_defunit_index(entity_chain_head(id, chain), stage)

func define_body(define_id: int) -> String:
	var record: Dictionary = defines.get(define_id, {})
	return String(record.get("body", ""))

func display_text(text_id: int) -> String:
	return GameTextParser.display_text(texts, text_id)

## 原版 dword_A2C524[32]（RGB565）：FCOLOR 控制码与 SysTalk 的 color 参数都查这张表。
## 只收录数据里实际出现的索引，其余按调色板原值补全。
const FCOLOR_TABLE = GameTextParser.FCOLOR_TABLE

static func fcolor(index: int) -> Color:
	return GameTextParser.fcolor(index)

## 原版 sub_409C60 + sub_44E49C：把 TKT 文本流按控制码展开成「文字 + 颜色」分段，
## 供对话框/提示条按原版配色渲染。返回 [{ "text": String, "color": int }]，
## color 为 FCOLOR 调色板索引（17=米白, 19=纯红, 20=纯黄, 23=纯蓝, 26=玫红）。
func display_segments(text_id: int, default_color: int = 17) -> Array:
	return GameTextParser.display_segments(texts, text_id, default_color, _ctrl_value, _text_player_name)

## 槽 255 是 word_75607E（最近获得的物品 TKT ID / 金钱数量），其余走事件变量表。
static func _ctrl_value(slot: int) -> int:
	if slot == 255:
		return GameState.last_acquired
	return GameState.get_var(slot)

## 分段转 BBCode（RichTextLabel 用）；纯文本场景仍走 display_text。
func segments_to_bbcode(segments: Array) -> String:
	return GameTextParser.segments_to_bbcode(segments)

static func segments_plain_text(segments: Array) -> String:
	return GameTextParser.segments_plain_text(segments)

## 原版 sub_418C90 用 "%-10.10s%4d" 直接打印 TKT 原始字节，
## 292/350 个技能名带前导 ASCII 空格，必须原样保留（只去换行与控制符）。
func display_text_raw(text_id: int) -> String:
	return GameTextParser.display_text_raw(texts, text_id)

func skill_display_name(skill_id: int) -> String:
	if skill_id == 344:
		return "万兽亲和"
	var record := skill(skill_id)
	if record.is_empty():
		return "未知技能"
	var raw := display_text_raw(int(record.skill_text_id))
	var line := raw.split("\n")[0] if raw.contains("\n") else raw
	return line.strip_edges(true, false)

func speaker_name(id: int) -> String:
	if speaker_names.has(id):
		return String(speaker_names[id])
	var character_id := character_for_entity(id)
	if character_id >= 0:
		return character_name(character_id)
	# 原版 TalkA/TalkB 的说话人名取自实体造型：type=200 查 Cha.JVG 块对应的角色。
	var sage := sage_name_for_entity(id)
	if not sage.is_empty():
		return sage
	var by_cha := character_for_cha_block(id)
	if by_cha >= 0:
		return character_name(by_cha)
	return "？？？"

## Cha.JVG 块 -> 角色 id。块 1..30 与 WarPC 1..30 一一对应（用 30 条 entity_link
## 交叉验证）；32/33/34 是南华老仙/左慈/于吉，全游戏有 23 个实体复用这三块
## （场景 1/2/3/4/5/7/180/209），三位散仙不在 WarPC 内，用 speaker_names 兜底。
## 块 0 与 147 是“通用/玩家默认造型”，上百个角色共用，不能据此判定身份。
func character_for_cha_block(entity_id: int) -> int:
	var record := entity(entity_id)
	if record.is_empty():
		return -1
	if int(record.get("type", 0)) != 200:
		return -1
	var raw: Array = record.get("raw", [])
	if raw.size() <= 51:
		return -1
	var cha_block := int(raw[51])
	if cha_block < 1 or cha_block > 30:
		return -1
	return cha_block - 1

## 三仙的 Cha 块是固定的三块，散仙身份只由造型决定，与具体实体编号无关。
const SAGE_CHA_BLOCKS := {32: "南华老仙", 33: "左慈", 34: "于吉"}
## 三仙的 Ani 块（type=20 特效体，场景 2 召唤时是 38/39/40）：
## 27=南华老仙、26=左慈、25=于吉（逐帧看图确认）。
const SAGE_ANI_BLOCKS := {27: "南华老仙", 26: "左慈", 25: "于吉"}

func sage_name_for_entity(entity_id: int) -> String:
	var record := entity(entity_id)
	if record.is_empty():
		return ""
	var raw: Array = record.get("raw", [])
	if raw.size() <= 64:
		return ""
	if int(record.get("type", 0)) == 200:
		return String(SAGE_CHA_BLOCKS.get(int(raw[51]), ""))
	# type=20 的实体没有 Cha 造型，只能按 Ani 块判定（三仙施法体）。
	return String(SAGE_ANI_BLOCKS.get(int(raw[64]), ""))

func item_icon_texture(icon_value: int) -> Texture2D:
	return mu_frame_texture(icon_value + 130)

## 原版 sub_4188D4：状态图标精灵索引 = 状态 ID + 241（Mu.jvg 帧号）。
func status_icon_texture(status_id: int) -> Texture2D:
	return mu_frame_texture(status_id + 242)

## 头像统一入口：优先读取 4× 无损 WebP，缺失时回退到原版 JVG 帧。
## Fa 大头像/小头像是两套独立裁切，不能把 70×70 直接缩成 35×35。
func portrait_texture(portrait_id: int, kind: String = PORTRAIT_FA_LARGE) -> Texture2D:
	if portrait_id < 0:
		return null
	var hd := _portrait_hd_texture(kind, portrait_id)
	if hd != null:
		return hd
	match kind:
		PORTRAIT_FA_LARGE:
			return _fa_portrait_texture(portrait_id, false)
		PORTRAIT_FA_SMALL:
			return _fa_portrait_texture(portrait_id, true)
		PORTRAIT_MENU:
			return _mu_source_texture(PORTRAIT_MENU_FRAME_BASE + portrait_id)
	return null

func _portrait_hd_texture(kind: String, portrait_id: int) -> Texture2D:
	var rel := "%s/%s/%03d.webp" % [PORTRAIT_HD_ROOT, kind, portrait_id]
	if not Assets.exists(rel):
		return null
	return Assets.load_texture(rel)

func _fa_portrait_texture(portrait_id: int, small: bool) -> Texture2D:
	var block := portrait_id * 2 + (1 if small else 0)
	var manifest: Variant = Assets.load_json("jvg/Fa/manifest.json")
	if manifest == null:
		return null
	var blocks: Array = manifest.get("blocks", [])
	if block < 0 or block >= blocks.size():
		return null
	var frames: Array = blocks[block].get("frames", [])
	if frames.is_empty():
		return null
	var png := String(frames[0].get("png", ""))
	if png.is_empty():
		return null
	return Assets.load_texture("jvg/Fa/" + png)

func mu_frame_texture(index: int) -> Texture2D:
	if index >= PORTRAIT_MENU_FRAME_BASE \
			and index < PORTRAIT_MENU_FRAME_BASE + PORTRAIT_MENU_COUNT:
		var hd := _portrait_hd_texture(PORTRAIT_MENU, index - PORTRAIT_MENU_FRAME_BASE)
		if hd != null:
			return hd
	return _mu_source_texture(index)

func _mu_source_texture(index: int) -> Texture2D:
	if mu_icon_frames.is_empty():
		var manifest = Assets.load_json("jvg/Mu/manifest.json")
		if manifest == null:
			return null
		for block in manifest.get("blocks", []):
			for frame in block.get("frames", []):
				mu_icon_frames.append(String(frame.get("png", "")))
	if index < 0 or index >= mu_icon_frames.size():
		return null
	var png := String(mu_icon_frames[index])
	if png.is_empty():
		return null
	return Assets.load_texture("jvg/Mu/" + png)

func item(item_id: int) -> Dictionary:
	return item_records.get(item_id, {})

func item_at_index(index: int) -> Dictionary:
	if index < 0 or index >= item_by_index.size():
		return {}
	return item_by_index[index]

func item_name(item_id: int) -> String:
	if item_id == 10000:
		return "银两"
	var record := item(item_id)
	if record.is_empty():
		return "未知物品"
	return display_text(int(record.name_id))

## 原版发行文本里有两处装备说明与数据不符，属于发行时的文案错误。
## 复刻版**不照搬**，在展示层修正文案（数据本身不动，仍与原版一致）。
##
## | 物品 | 原版文案 | 实际字段 | 修正为 | 依据 |
## |---|---|---|---|---|
## | 烽火石(536) | 攻击＋5、**闪避**＋5 | `atk=5 hit=5` | 攻击＋5、**命中**＋5 | `hit` 在全表 106 处文案里都写作「命中」，无一处写作「闪避」 |
## | 无道戒(547) | **闪避**＋50 | `vit=5` | **移动**＋5 | `vit` 即移动；「闪避+50」实际属于无心戒(548) |
## | 无心戒(548) | **移动**＋5 | `dodge=50` | **闪避**＋50 | `dodge` 即闪避；「移动+5」实际属于无道戒(547) |
##
## 后两条是三枚「上古仙人戒指」的说明**互相串行**：454 与 455 的属性段被写反了。
const ITEM_DESCRIPTION_FIXES := {
	536: ["装备：攻击＋5、闪避＋5", "装备：攻击＋5、命中＋5"],
	547: ["装备：闪避＋50", "装备：移动＋5"],
	548: ["装备：移动＋5", "装备：闪避＋50"],
}

func item_description(item_id: int) -> String:
	var record := item(item_id)
	if record.is_empty():
		return ""
	var text := display_text(int(record.desc_id))
	# 只在**该物品自己的**文案上替换，避免误伤其它物品的相同字样。
	if ITEM_DESCRIPTION_FIXES.has(item_id):
		var fix: Array = ITEM_DESCRIPTION_FIXES[item_id]
		text = text.replace(String(fix[0]), String(fix[1]))
	var learn_names := _item_learn_names(record)
	if not learn_names.is_empty():
		text += "\n可开启学习：" + "、".join(learn_names)
	return text

## 原版书籍/魂石只写了背景文案，没有把 use_learn1/2 指向的技能写进说明。
## 展示层补出实际功效，原始文本与字段保持不变。
func _item_learn_names(record: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var seen: Dictionary = {}
	for key in ["use_learn1", "use_learn2"]:
		var skill_id := int(record.get(key, 0))
		if skill_id <= 0 or seen.has(skill_id):
			continue
		seen[skill_id] = true
		# 原版技能名带排版空格（如“土 崩 术”），说明里按正常词形显示。
		var name := String(skill_display_name(skill_id)).replace(" ", "")
		if name.is_empty() or name == "未知技能":
			continue
		names.append(name)
	return names

## 物品附加属性（「隐藏属性」）的展示文本：只保留原版描述里没写到的项，
## 由菜单在独立的「附加属性」格里显示，不挤占原版描述框。
func item_extra_description(item_id: int) -> String:
	var record := item(item_id)
	if record.is_empty():
		return ""
	var base := display_text(int(record.desc_id))
	var merged: Array = []
	for line in item_bonus_lines(item_id):
		var parts: String = _bonus_items_covered(base, String(line))
		if parts.is_empty():
			continue
		merged.append(parts)
	return "\n".join(merged)

## 把一条加成文案（「属性：防御+8　闪避+8　体质+1」）逐项和原版描述比对，
## 只返回描述里没写到的那些项（保持原格式）；全部写过则返回空串。
func _bonus_items_covered(desc: String, line: String) -> String:
	var normalized := desc.replace("＋", "+").replace("％", "%").replace("　", " ").replace("、", " ").replace("，", " ")
	var start := line.find("：")
	if start < 0:
		return line
	var prefix := line.substr(0, start + 1)
	var body := line.substr(start + 1)
	var items := body.split("　", false)
	var missing: Array = []
	for raw_item in items:
		var token := String(raw_item).strip_edges()
		var digits := ""
		for i in range(token.length() - 1, -1, -1):
			var ch := token[i]
			if ch == "+" or ch == "-" or ch == "%" or (ch >= "0" and ch <= "9"):
				digits = ch + digits
			else:
				break
		var label := token.substr(0, token.length() - digits.length()).strip_edges()
		if label.is_empty() or digits.is_empty() or not normalized.contains(label + digits):
			missing.append(token)
	if missing.is_empty():
		return ""
	return prefix + "　".join(missing)

## 物品的「隐藏属性加成」文本：TKItem 的直加字段 + attach_skill 指向的被动技能加成。
## 原版菜单不展示这些数字（只在装备/战斗内部生效），重制版把它们写成文字附在描述后。
func item_bonus_lines(item_id: int) -> Array:
	var record := item(item_id)
	if record.is_empty():
		return []
	var lines: Array = []
	var pairs := [
		["hp_inc", "生命上限"],
		["mp_inc", "内力上限"],
		["atk", "攻击"],
		["def_", "防御"],
		["hit", "命中"],
		["dodge", "闪避"],
		["spd", "速度"],
		["luk", "幸运"],
		# spi/vit 在原版 42234C 里分别加到 wis_base 与 mov_base，不是「精神/体质」。
		["spi", "悟性"],
		["vit", "移动"],
		["medicine", "医术"],
	]
	var flat: Array = []
	for pair in pairs:
		var value := int(record.get(String(pair[0]), 0))
		if value != 0:
			flat.append("%s%+d" % [String(pair[1]), value])
	if not flat.is_empty():
		lines.append("属性：" + "　".join(flat))
	var jp := int(record.get("jp_bonus", 0))
	if jp != 0:
		lines.append("修练加成：技点%+d%%" % jp)
	var skill_id := int(record.get("attach_skill", 0))
	if skill_id > 0:
		var skill_lines := _passive_bonus_lines(skill_id)
		if not skill_lines.is_empty():
			lines.append("特效：" + "　".join(skill_lines))
	var combat := int(record.get("combat_flag", 0))
	if combat != 0:
		lines.append("战斗结算效果：0x%X" % combat)
	return lines

func _passive_bonus_lines(skill_id: int) -> Array:
	var bonus := skill_passive_bonus(skill_id)
	if bonus.is_empty():
		return []
	var lines: Array = []
	var percents := [
		["hp_pct", "生命"], ["mp_pct", "内力"], ["atk_pct", "攻击"],
		["def_pct", "防御"], ["hit_pct", "命中"], ["eva_pct", "闪避"], ["spd_pct", "速度"],
	]
	for pair in percents:
		var value := int(bonus.get(String(pair[0]), 0))
		if value != 0:
			lines.append("%s%+d%%" % [String(pair[1]), value])
	var move := int(bonus.get("move_up", 0))
	if move != 0:
		lines.append("移动%+d" % move)
	var extra := int(bonus.get("atk_count", 0))
	if extra != 0:
		lines.append("攻击次数%+d" % extra)
	var reduce := int(bonus.get("mp_reduce", 0))
	if reduce != 0:
		lines.append("耗气-%d%%" % reduce)
	var magic := int(bonus.get("magic_def", 0))
	if magic != 0:
		lines.append("法防%+d" % magic)
	var exp := int(bonus.get("exp_bonus", 0))
	if exp != 0:
		lines.append("经验%+d%%" % exp)
	var jp_bonus := int(bonus.get("jp_bonus", 0))
	if jp_bonus != 0:
		lines.append("技点%+d%%" % jp_bonus)
	return lines

func skill(skill_id: int) -> Dictionary:
	return skill_catalog.skill(skill_id)

func skill_name(skill_id: int) -> String:
	if skill_id == 344:
		return "万兽亲和"
	var record := skill(skill_id)
	if record.is_empty():
		return "未知技能"
	return display_text(int(record.skill_text_id))

## 原版技能说明里「耗费内力／耗费兽元」的声明与实际参数不符共 5 处，
## 全部经 `TKSkill.dat` 原始字节复核（`mp_cost` = word 43、`cost_res2` = word 40，
## 全表 350 条零误差）—— 是**发行文案写错**，不是数据错。
## 复刻版不照搬，展示层按真实参数改写。
##
## | skill | 名称 | 文案 | 实际 |
## |---|---|---|---|
## | 49 | 背击 | 内力 15 | **10** |
## | 56 | 重锤 | 内力 25 | **30** |
## | 97 | 战令 | 内力 40 | **30** |
## | 166 | 佳人歌 | 内力 80 | **85** |
## | 231 | 召唤金翅鸟 | 兽元 10 | **20** |
## 另有一处状态名写错（台账 A14 已记录数据侧）：
## 战令(97) 的 `TKKon#582.inflict_status_lo = 8192 = 0x2000` 是 **bit13 死战**，
## 文案却写「明镜」(bit29)。且 `exec_mode = 0` 表示全场、不是「2 格之内」。
const SKILL_DESCRIPTION_FIXES := {
	49:  ["耗费内力：15", "耗费内力：10"],
	56:  ["耗费内力：25", "耗费内力：30"],
	97:  ["耗费内力：40", "耗费内力：30"],
	166: ["耗费内力：80", "耗费内力：85"],
	231: ["耗费兽元：10", "耗费兽元：20"],
}

## 状态名写错的两处（`TKKon.inflict_status` 已逐位核对）：
##   战令(97)  `inflict = 8192 = bit13` → **死战**，文案写「明镜」(bit29)；
##             且 `exec_mode = 0` 是全场，不是「2 格之内」。
##   专注(96)  `inflict = 768 = 0x0300` → **bit8 云身 + bit9 神行**，
##             文案写「集中(bit7)＋云身(bit8)」。
## 这两处需要整句改写，逐片段替换不干净。
const SKILL_DESCRIPTION_OVERRIDES := {
	96: "《专注》辅助类技能\n耗费内力：20\n使自身得到『云身』与『神行』状态。",
	97: "《战令》辅助类技能\n耗费内力：30\n使全场所有己方人物获得『死战』状态。",
}

func skill_description(skill_id: int) -> String:
	if skill_id == 344:
		return "《万兽亲和》独立指令\n固定学习费用：300 技能点\n命中动物目标后尝试捕获，不造成伤害。"
	var record := skill(skill_id)
	if record.is_empty():
		return ""
	var text := display_text(int(record.skill_desc_id))
	# 整句改写优先（状态名/范围等多处不一致时用）。
	if SKILL_DESCRIPTION_OVERRIDES.has(skill_id):
		return String(SKILL_DESCRIPTION_OVERRIDES[skill_id])
	# 只改该技能自己的说明文本，避免误伤其它技能的相同字样。
	if SKILL_DESCRIPTION_FIXES.has(skill_id):
		var fix: Array = SKILL_DESCRIPTION_FIXES[skill_id]
		text = text.replace(String(fix[0]), String(fix[1]))
	return text

func warpc(character_id: int) -> Dictionary:
	return skill_catalog.warpc(character_id)

## 原版 WarPC[273 + skill_id] 存该角色使用该技能时的 TKKon 索引；
## 敌方记录用它决定会哪些技能（sub_435D68 的 AI 技能选择）。
func unit_skills(character_id: int) -> Array:
	return skill_catalog.unit_skills(character_id)

func skill_record(skill_id: int) -> Dictionary:
	return skill_catalog.skill_record(skill_id)

## 完整 TKAct 动作记录，供战斗节点按方向表创建多层精灵。
func tkact_action(tkact_id: int) -> Dictionary:
	return skill_catalog.tkact_action(tkact_id)

## 当前 TKAct 的原版有效事件帧（用于伤害/状态视觉分段）。
func action_event_frames(action: Dictionary) -> Array:
	return skill_catalog.action_event_frames(action)

## 当前一次实际结算值按原版规则拆成视觉分段；不改变结算本身。
func split_action_damage(total_damage: int, segment_count: int) -> Array:
	return skill_catalog.split_action_damage(total_damage, segment_count)

## 原版普通攻击动作：WarPC[525] -> TKKon[tkact_id] -> TKAct。
func attack_anim(character_id: int) -> Dictionary:
	return skill_catalog.attack_anim(character_id)

## 原版技能动作：WarPC[273 + skill_id] -> TKKon -> TKAct。
func skill_anim(character_id: int, skill_id: int) -> Dictionary:
	return skill_catalog.skill_anim(character_id, skill_id)

func character_name(character_id: int) -> String:
	if character_id == 0:
		return GameState.player_name
	var record := warpc(character_id)
	if record.is_empty():
		return "？？？"
	var name := display_text(int(record.name_id))
	return "？？？" if name.is_empty() else name

func character_record(character_id: int) -> Dictionary:
	return warpc(character_id)

func character_for_entity(entity_id: int) -> int:
	return int(entity_to_character.get(entity_id, -1))

## 原版 byte_755B74[250]（存档 BlockA +0x5C）。
## sub_40C044 直接把这个字节当曲目号传给 sub_44AC50 加载 Sound/%04d.mp3，不减一；
## 0xFF(255) 表示该场景无 BGM（sub_44ACE8 停播）。
func scene_default_music(scene_id: int) -> int:
	if scene_id < 0:
		return -1
	if GameState.music_for_scene(scene_id) >= 0:
		return GameState.music_for_scene(scene_id)
	if scene_id < scene_bgm_table.size():
		var music := int(scene_bgm_table[scene_id])
		return music if music >= 0 and music < 255 else -1
	return -1

## 原版 WarPC[527*i + 273 + skill] -> TKKon 记录索引。
func skill_kon(character_id: int, skill_id: int) -> Dictionary:
	return skill_catalog.skill_kon(character_id, skill_id)

## TKKon[0..5] 拆解（TKKon_字段语义逆向分析报告 §1-3）：
##   exec_mode 高字节 = 攻击距离（<0 自身、0 单格、1-3 近战、>=6 远程），低字节 0=菱形扩散
##   target_param 高字节 = 效果半径（<0 全场、-1 全场、-2 排除中心），低字节 0=扩散
##   target_filter 高字节 = 格子类型（0 全部/1 仅角色/2 仅空地），低字节 = 阵营（0 敌/1 同/2 任意）
func skill_kon_shape(character_id: int, skill_id: int) -> Dictionary:
	return skill_catalog.skill_kon_shape(character_id, skill_id)

## 技能消耗（金钱/兽元/灵魂/内力）与额外血气代价，原版 TKSkill 78-86 + 136 特判。
func skill_cost(character_id: int, skill_id: int) -> Dictionary:
	return skill_catalog.skill_cost(character_id, skill_id)

## 原版 sub_43E980 的天候归一：TKSkill 152-157 依次对应天候 1..6。
## byte_95294D 的可用取值 1=烈阳 2=暴雨 3=风云 4=天阴 5=皓月 6=雷霆；
## 只有 1/2/4 参与元素伤害翻倍（43E980 §3.3）。
func weather_state_for_skill(skill_id: int) -> int:
	return skill_catalog.weather_state_for_skill(skill_id)

## 被动/移动技能按技能编号的硬编码行为（TKSkill 303-343，语义见 TKT 说明文本）。
## 303-305 近战反击、307-308 远程反击、310 法术反弹、314 先发制人、
## 316 时序回馈、329 有福同享；334 飘浮、335 飙行、337 解除陷阱、
## 338-340 自愈、341-342 回气。
func skill_passive_effect(skill_id: int) -> Dictionary:
	return skill_catalog.skill_passive_effect(skill_id)

## 角色已装备/已学会的所有被动效果（合并 chance 等字段）。
func character_passives(character: Dictionary) -> Array:
	return skill_catalog.character_passives(character)

func character_passive_value(character: Dictionary, kind: String, field: String, fallback: int = 0) -> int:
	return skill_catalog.character_passive_value(character, kind, field, fallback)

func character_has_passive(character: Dictionary, kind: String) -> bool:
	return skill_catalog.character_has_passive(character, kind)

## 0 兵法 / 10 仙术 / 21 方术 / 32 异术，其余组头归到最近的页签。
const SKILL_GROUP_HEADS = GameSkillCatalog.SKILL_GROUP_HEADS
const SKILL_PAGE_BY_HEAD = GameSkillCatalog.SKILL_PAGE_BY_HEAD

## 返回技能所属页签 0..3。组头自身归其 group；组员归所属组头；其余归最近的前一个组头。
func skill_page(skill_id: int) -> int:
	return skill_catalog.skill_page(skill_id)

func skill_group_head(skill_id: int) -> int:
	return skill_catalog.skill_group_head(skill_id)

## 原版 sub_41E248 学习树：8 组 (ref_skill, ref_type)。
func skill_tree_refs(skill_id: int) -> Array:
	return skill_catalog.skill_tree_refs(skill_id)

## 返回该技能当前是否满足学习条件；learnable 用状态表计算。
func skill_tree_ready(character: Dictionary, skill_id: int) -> bool:
	return skill_catalog.skill_tree_ready(character, skill_id)

## 原版 sub_422BBC：被动/移动技能对属性的加成。type 1=主动(装备加成) 2=被动 3=移动。
## 返回 {atk_pct, def_pct, hit_pct, eva_pct, spd_pct, move_up, atk_count,
##        hp_pct, mp_pct, mp_reduce, special_flags, immunity, magic_def, exp_bonus, jp_bonus}
func skill_passive_bonus(skill_id: int) -> Dictionary:
	return skill_catalog.skill_passive_bonus(skill_id)

## TKAct 末尾 0x2D0 起 16 组 (sound_id, trigger_frame)。见 tkact_record_structure.md §5。
func tkact_sound_events(tkact_id: int) -> Array:
	return skill_catalog.tkact_sound_events(tkact_id)

## 某角色普通攻击动作（WarPC[525] → TKKon → TKAct）的音效事件。
func attack_sound_events(character_id: int) -> Array:
	return skill_catalog.attack_sound_events(character_id)

## 某角色使用某技能时的音效事件（WarPC[273+skill] → TKKon → TKAct）。
func skill_sound_events(character_id: int, skill_id: int) -> Array:
	return skill_catalog.skill_sound_events(character_id, skill_id)

func warway(map_id: int) -> Dictionary:
	return warway_records.get(map_id, {})

func battle(battle_id: int) -> Dictionary:
	return battle_records.get(battle_id, {})

## WarData 的 flags 位 1（值 2）表示该战允许战败。原版 43CA64 把必败结果
## 记为 -1、可败结果记为 -2；剧情 War 对 -2 仍走 Else/后续语句。
## 例：战编 57「长沙黄忠」与 65「孙尚香」均可败。
func battle_allows_defeat(battle_id: int) -> bool:
	return (int(battle(battle_id).get("flags", 0)) & 2) != 0

func battle_map_info(map_id: int) -> Dictionary:
	var manifest: Array = Assets.load_json("grp/wsc/manifest.json")
	if manifest == null:
		return {}
	if map_id < 0 or map_id >= manifest.size():
		return {}
	return manifest[map_id]

func item_is_equipment(item_id: int) -> bool:
	var record := item(item_id)
	if record.is_empty():
		return false
	var tab := int(record.get("tab_code", -1))
	return tab >= 2 and tab <= 4

func item_is_pet_equipment(item_id: int) -> bool:
	return bool(item(item_id).get("pet_equipment", false))

func item_equip_slot(item_id: int) -> int:
	var record := item(item_id)
	if record.is_empty():
		return -1
	match int(record.get("tab_code", -1)):
		2:
			return 0
		3:
			return 1
		4:
			return 2
	return -1
func _text_player_name() -> String:
	return GameState.player_name
