class_name GameMenuData
extends RefCounted
## 菜单只读查询：角色、背包、记事与存档摘要。

## 装备页八项对比：物品字段名与角色属性名不同（def_/dodge/spi/vit）。
const ITEM_STAT_KEYS := ["atk", "def_", "hit", "dodge", "spd", "luk", "spi", "vit"]

var _state: GameMenuState

func _init(state: GameMenuState) -> void:
	_state = state

func member_id() -> int:
	if GameState.party.is_empty():
		return 0
	_state.party_index = clampi(_state.party_index, 0, GameState.party.size() - 1)
	return int(GameState.party[_state.party_index])

func character() -> Dictionary:
	if _state.selected_is_pet:
		var pet := selected_pet()
		if pet.is_empty():
			return {}
		var stats := PetRoster.stats(pet)
		stats.merge({
			"level": int(pet.get("level", 1)),
			"hp": int(pet.get("hp", 0)),
			"mp": int(pet.get("mp", 0)),
			"exp": 0,
			"exp_next": 1,
			"jp": GameState.get_counter(GameState.COUNTER_BEASTS),
			"def_": int(stats.get("def", 0)),
			"eva": int(stats.get("dodge", 0)),
			"wis": int(stats.get("wis", 0)),
			"luk": int(stats.get("luk", 0)),
			"mov": int(stats.get("mov", 0)),
			"equipment": [],
			"skill_slots": [],
		}, true)
		return stats
	return GameState.character(member_id())

func selected_pet() -> Dictionary:
	if _state.pet_index < 0 or _state.pet_index >= GameState.pets.size():
		return {}
	return GameState.pets[_state.pet_index]

func actor_name() -> String:
	if _state.selected_is_pet:
		return String(selected_pet().get("display_name", "灵兽"))
	return GameData.character_name(member_id())

func learnable_skills(category: int, focus: int = -1) -> Array:
	var character := character()
	var states: Dictionary = character.get("skill_states", {})
	var slot_focus := focus >= 4
	var skill_type := GameState.skill_slot_type(focus - 4) if slot_focus else category
	var minimum_state := 20 if slot_focus else 10
	var maximum_state := 40 if slot_focus else 20
	var rows: Array = []
	for skill_id in range(0, 344):
		var state := int(states.get(skill_id, 0))
		if state < minimum_state or state >= maximum_state:
			continue
		var record := GameData.skill(skill_id)
		if record.is_empty():
			continue
		# 原版 4189BC: category focus lists 10..19, slot focus lists 20..39.
		if int(record.get("type", 0)) != skill_type:
			continue
		rows.append([skill_id, state])
	if member_id() == 0 and skill_type == 0:
		var capture_state := int(states.get(344, 0))
		if capture_state >= minimum_state and capture_state < maximum_state:
			rows.append([344, capture_state])
	rows.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	return rows

func inventory_item_disabled(item_id: int) -> bool:
	if _state.selected_is_pet:
		return not GameState.pet_item_usable(item_id)
	if _state.pet_item_target_uid >= 0:
		return not GameState.pet_item_usable(item_id)
	var record := GameData.item(item_id)
	if int(record.get("tab_code", -1)) != 1:
		return false
	return not GameState.can_use_item(member_id(), item_id)

func inventory_rows(category: int) -> Array:
	var rows: Array = []
	for item_id in GameState.items.keys():
		var id := int(item_id)
		if int(GameState.items[item_id]) <= 0:
			continue
		var record := GameData.item(id)
		if record.is_empty():
			continue
		if int(record.get("tab_code", 0)) != category:
			continue
		rows.append(id)
	rows.sort()
	return rows

## 装备页右侧数量：只表示背包里还可分配给其他角色的剩余件数。
## 当前角色自己穿着的那一件会在候选列表里出现，但剩余件数为 0。
func equipment_remaining(item_id: int) -> int:
	return GameState.item_count(item_id)

func equip_candidates(category: int) -> Array:
	if _state.selected_is_pet:
		return _pet_equip_candidates(category)
	var character := character()
	var character_id := member_id()
	var rows: Array = []
	for item_id in GameState.items.keys():
		var id := int(item_id)
		if int(GameState.items[item_id]) <= 0:
			continue
		if int(GameData.item(id).get("tab_code", -1)) != category:
			continue
		if not GameState.can_equip_item(character_id, id):
			continue
		rows.append(id)
	# 已装备的物品已从背包扣除，但换装列表里仍要能看到当前穿着的这一件。
	var equipment: Array = character.get("equipment", [])
	for slot in 4:
		if int([2, 3, 4, 4][slot]) != category:
			continue
		var equipped := int(equipment[slot]) if slot < equipment.size() else -1
		if equipped > 0 and not rows.has(equipped):
			rows.append(equipped)
	rows.sort()
	return rows

func _pet_equip_candidates(category: int) -> Array:
	var slot_index := [2, 3, 4].find(category)
	if slot_index < 0:
		return []
	var pet := selected_pet()
	if pet.is_empty():
		return []
	var slot := String(PetEquipment.SLOTS[slot_index])
	var equipped: Dictionary = pet.get("equipment", {})
	var equipped_id := int(equipped.get(slot, -1))
	var rows: Array = []
	for item_id in PetEquipment.item_ids():
		if String(PetEquipment.item(item_id).get("slot", "")) != slot:
			continue
		if GameState.item_count(item_id) > 0 or item_id == equipped_id:
			rows.append(item_id)
	rows.sort()
	return rows

func item_stat(item_id: int, index: int) -> int:
	if item_id <= 0:
		return 0
	return int(GameData.item(item_id).get(ITEM_STAT_KEYS[clampi(index, 0, 7)], 0))

func percent(value) -> int:
	return clampi(int(value), 0, 100)

## 原版 sub_41A080:65：特殊物品收集度 = 100 × 计数 / 84；任务完成度按 100 项口径。

func collection_percent(count: int) -> int:
	return clampi(int(float(count) * 100.0 / 84.0), 0, 100)

func team_members() -> Array:
	var result: Array = []
	var party := GameState.party
	if party.is_empty():
		return result
	var center := clampi(_state.party_index, 0, party.size() - 1)
	var start := clampi(center - 2, 0, maxi(0, party.size() - 1))
	var end := mini(party.size(), start + 5)
	start = maxi(0, end - 5)
	for i in range(start, end):
		result.append(int(party[i]))
	return result

## 原版 sub_41A7A8：Note 数组 1000 项，值 1=记事、2=功绩；
## 记事从 TKT 11201 起、功绩从 11401 起，因此两种类型都以 11201 为基址：
## Note(i,1) 对应 11201+i（i=0..），Note(i,2) 对应 11201+i（i>=200）。
## 原版不会把功绩再叠加一次 11401，否则会读到 11601 之后的错误文本。

func journal_entries(kind: int) -> Array:
	var records: Array = []
	var mapping: Dictionary = GameState.notes
	for key in mapping.keys():
		if not str(key).is_valid_int():
			continue
		if int(mapping[key]) != kind:
			continue
		records.append({"id": int(key), "text_id": 11201 + int(key)})
	records.sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
	return records

func save_index(slot: int) -> Dictionary:
	# 轻量 meta 足够渲染槽位；旧存档缺失时再回退整份 JSON 解析。
	var meta := GameState.save_meta(slot)
	if not meta.is_empty():
		return {
			"party": meta.get("party", []),
			"levels": meta.get("levels", []),
			"gold": int(meta.get("money", 0)),
			"time": int(meta.get("saved_at", 0)),
			"scene_id": int(meta.get("scene_id", 2)),
		}
	var file := FileAccess.open(GameState.save_path(slot), FileAccess.READ)
	if file == null:
		return native_save_index(slot)
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return {}
	var party: Array = []
	for character_id in parsed.get("party", []):
		party.append(int(character_id))
	var levels: Array = []
	var characters: Dictionary = parsed.get("characters", {})
	for character_id in party:
		var character: Dictionary = characters.get(str(character_id), {})
		levels.append(int(character.get("level", 1)))
	var path := GameState.save_path(slot)
	var modified := int(FileAccess.get_modified_time(path))
	return {
		"party": party,
		"levels": levels,
		"gold": int(parsed.get("money", 0)),
		"time": modified,
		"scene_id": int(parsed.get("current_scene", 2)),
	}

## 仅存在原版 sav.N 时的槽位摘要（存档页头像/等级/金钱/时间）。

func native_save_index(slot: int) -> Dictionary:
	var segments := TKSSaveCodec.load_sav(GameState.native_save_path(slot))
	if segments.is_empty():
		return {}
	var block_b: PackedByteArray = segments["block_b"]
	var warpc: PackedByteArray = segments["warpc"]
	var party: Array = []
	var levels: Array = []
	for i in 6:
		var member := TKSSaveCodec.read_i16(block_b, TKSSaveCodec.B_TEAM + i * 2)
		if member < 0:
			continue
		party.append(member)
		levels.append(maxi(1, TKSSaveCodec.read_i16(warpc, member * TKSSaveCodec.WARPC_REC + 4)))
	return {
		"party": party,
		"levels": levels,
		"gold": TKSSaveCodec.read_u16(block_b, TKSSaveCodec.B_GOLD),
		"time": int(FileAccess.get_modified_time(GameState.native_save_path(slot))),
		"scene_id": TKSSaveCodec.read_u32(segments["block_a"], TKSSaveCodec.A_MAP_ID),
	}
