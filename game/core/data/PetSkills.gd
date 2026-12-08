class_name PetSkills
extends RefCounted

const UNIVERSAL_SKILLS := [1001, 1002, 1003, 1004]

const EXCLUSIVE_BY_SPECIES := {
	140: 1101,
	129: 1102,
	135: 1103,
	136: 1104,
	138: 1105,
	137: 1106,
	134: 1107,
	132: 1108,
	133: 1109,
}

const EFFECT_ASSETS := {
	1001: "effects/pets/claw_rend_atlas.png",
	1002: "effects/pets/dread_roar_atlas.png",
	1003: "effects/pets/tough_hide_atlas.png",
	1004: "effects/pets/spirit_leap_atlas.png",
	1101: "effects/pets/pack_hunt_atlas.png",
	1102: "effects/pets/tiger_pounce_atlas.png",
	1103: "effects/pets/last_stand_atlas.png",
	1104: "effects/pets/gale_spiral_atlas.png",
	1105: "effects/pets/dew_blessing_atlas.png",
	1106: "effects/pets/silken_web_atlas.png",
	1107: "effects/pets/dragon_advance_atlas.png",
	1108: "effects/pets/great_wings_atlas.png",
	1109: "effects/pets/tidal_fury_atlas.png",
	344: "effects/pets/beast_affinity_atlas.png",
}

const EFFECT_SCALES := {
	1001: 1.25,
	1002: 1.0,
	1003: 1.25,
	1004: 1.0,
	1101: 1.0,
	1102: 1.15,
	1103: 1.0,
	1104: 1.0,
	1105: 1.0,
	1106: 1.2,
	1107: 1.2,
	1108: 1.15,
	1109: 1.3,
	344: 1.4,
}

const HIT_EFFECT_SCALES := {
	1001: 1.1,
	1002: 0.9,
	1101: 1.0,
	1102: 1.1,
	1103: 1.0,
	1104: 1.0,
	1105: 1.0,
	1106: 1.2,
	1107: 0.9,
	1108: 1.0,
	1109: 1.3,
	344: 1.4,
}

const SKILLS := {
	1001: {
		"id": 1001, "key": "claw_rend", "name": "裂爪", "kind": "active",
		"scope": "universal", "mp_cost": 20, "element": "无",
		"handler": "claw_rend", "effect_anchor": "target",
		"targeting": "unit", "range_source": "attack",
		"description": "对单体造成 120% 攻击伤害。",
	},
	1002: {
		"id": 1002, "key": "dread_roar", "name": "震慑咆哮", "kind": "active",
		"scope": "universal", "mp_cost": 25, "element": "无",
		"handler": "dread_roar", "effect_anchor": "target",
		"targeting": "unit", "range_source": "attack",
		"description": "使目标攻击降低 20%，持续 3 回合。",
	},
	1003: {
		"id": 1003, "key": "tough_hide", "name": "皮糙肉厚", "kind": "passive",
		"scope": "universal", "mp_cost": 0, "element": "无",
		"effect_anchor": "caster",
		"passive_stats": {"max_hp_pct": 10, "def": 3},
		"description": "最大生命提高 10%，防御提高 3。",
	},
	1004: {
		"id": 1004, "key": "spirit_leap", "name": "灵性跃动", "kind": "passive",
		"scope": "universal", "mp_cost": 0, "element": "无",
		"effect_anchor": "caster",
		"passive_stats": {"mov": 1, "spd": 5},
		"description": "移动提高 1，速度提高 5。",
	},
	1101: {
		"id": 1101, "key": "pack_hunt", "name": "成群结队", "kind": "active",
		"scope": "exclusive", "species_id": 140, "mp_cost": 60, "element": "无",
		"handler": "pack_hunt", "effect_anchor": "caster",
		"targeting": "unit", "range": 1,
		"description": "攻击后有 15% 概率以 70% 伤害追加攻击，可继续触发。",
	},
	1102: {
		"id": 1102, "key": "tiger_pounce", "name": "饿虎扑食", "kind": "active",
		"scope": "exclusive", "species_id": 129, "mp_cost": 40, "element": "无",
		"handler": "tiger_pounce", "effect_anchor": "target",
		"targeting": "unit", "range": 1,
		"description": "按普通攻击结算，本次目标防御降低 30%，命中附加碎甲 2 回合。",
	},
	1103: {
		"id": 1103, "key": "last_stand", "name": "殊死一战", "kind": "active",
		"scope": "exclusive", "species_id": 135, "mp_cost": 60, "element": "土",
		"handler": "last_stand", "effect_anchor": "caster",
		"after_action": "last_stand",
		"targeting": "unit", "range": 1,
		"description": "进入殊死战，伤害与防御提高 20%，最多持续 5 轮。",
	},
	1104: {
		"id": 1104, "key": "gale_spiral", "name": "疾风回旋", "kind": "active",
		"scope": "exclusive", "species_id": 136, "mp_cost": 35, "element": "風",
		"handler": "gale_spiral", "effect_anchor": "target",
		"targeting": "unit", "range": 1,
		"description": "对单体造成 100% 攻击伤害，攻击后立即再移动一次。",
	},
	1105: {
		"id": 1105, "key": "dew_blessing", "name": "天水朝露", "kind": "active",
		"scope": "exclusive", "species_id": 138, "mp_cost": 120, "element": "水",
		"handler": "dew_blessing", "effect_anchor": "caster",
		"after_action": "dew_blessing",
		"targeting": "automatic",
		"description": "随机恢复 1–3 名友军 30% 最大生命，并附加 3 回合持续恢复。",
	},
	1106: {
		"id": 1106, "key": "silken_web", "name": "天罗地网", "kind": "active",
		"scope": "exclusive", "species_id": 137, "mp_cost": 50, "element": "毒",
		"handler": "silken_web", "effect_anchor": "target",
		"targeting": "cell", "range": 10,
		"description": "对目标格半径 3 格内的敌人造成 80% 伤害，并施加中毒与羁绊 3 回合。",
	},
	1107: {
		"id": 1107, "key": "dragon_advance", "name": "横行天下", "kind": "active",
		"scope": "exclusive", "species_id": 134, "mp_cost": 120, "element": "光",
		"handler": "dragon_advance", "effect_anchor": "enemy_center",
		"after_action": "dragon_advance",
		"targeting": "automatic",
		"description": "全场敌人防御降低 10% 持续 3 回合，并有 10% 概率混乱 2 回合。",
	},
	1108: {
		"id": 1108, "key": "great_wings", "name": "大鹏展翅", "kind": "active",
		"scope": "exclusive", "species_id": 132, "mp_cost": 120, "element": "風",
		"handler": "great_wings", "effect_anchor": "target",
		"targeting": "unit", "range": 10,
		"description": "射程 10 格，对单体连续造成两次 150% 攻击伤害，每段消耗 60 内力。",
	},
	1109: {
		"id": 1109, "key": "tidal_fury", "name": "怒海狂澜", "kind": "active",
		"scope": "exclusive", "species_id": 133, "mp_cost": 150, "element": "水",
		"handler": "tidal_fury", "effect_anchor": "enemy_center",
		"targeting": "automatic",
		"description": "对所有敌人发动一次普通攻击，并削减 10% 当前内力。",
	},
}

static func get_skill(skill_id: int) -> Dictionary:
	return SKILLS.get(skill_id, {})

static func effect_asset(skill_id: int, phase: StringName = &"attack") -> String:
	var asset := String(EFFECT_ASSETS.get(skill_id, ""))
	match phase:
		&"attack":
			return asset
		&"hit":
			if HIT_EFFECT_SCALES.has(skill_id):
				return asset.replace("_atlas.png", "_hit_atlas.png")
	return ""

static func effect_back_asset(skill_id: int, phase: StringName = &"attack") -> String:
	return effect_asset(skill_id, phase).replace("_atlas.png", "_back_atlas.png")

static func effect_scale(skill_id: int, phase: StringName = &"attack") -> float:
	if phase == &"hit":
		return float(HIT_EFFECT_SCALES.get(skill_id, 1.0))
	return float(EFFECT_SCALES.get(skill_id, 1.0))

static func effect_anchor(skill_id: int) -> String:
	if skill_id == 344:
		return "target"
	var skill := get_skill(skill_id)
	return String(skill.get("effect_anchor", "caster"))

static func all_skills() -> Array:
	return SKILLS.values()

static func universal_skill_ids() -> Array[int]:
	var result: Array[int] = []
	for skill_id in UNIVERSAL_SKILLS:
		result.append(int(skill_id))
	return result

static func options_for_species(species_id: int) -> Array[int]:
	var options := universal_skill_ids()
	var exclusive_skill := exclusive_skill_for_species(species_id)
	if exclusive_skill >= 0:
		options.append(exclusive_skill)
	return options

static func exclusive_skill_for_species(species_id: int) -> int:
	return int(EXCLUSIVE_BY_SPECIES.get(species_id, -1))

static func is_universal_skill(skill_id: int) -> bool:
	return UNIVERSAL_SKILLS.has(skill_id)

static func is_exclusive_skill(skill_id: int) -> bool:
	var skill := get_skill(skill_id)
	return String(skill.get("scope", "")) == "exclusive"

static func is_valid_for_species(skill_id: int, species_id: int) -> bool:
	if is_universal_skill(skill_id):
		return true
	return exclusive_skill_for_species(species_id) == skill_id

static func normalize_learned_skills(species_id: int, raw_skills: Variant) -> Array[int]:
	var result: Array[int] = []
	if not raw_skills is Array:
		return result
	# JSON 将技能编号读为浮点数，成员检查前统一为整数。
	var skill_ids: Array[int] = []
	for raw_id in raw_skills:
		skill_ids.append(int(raw_id))
	for skill_id in skill_ids:
		if not UNIVERSAL_SKILLS.has(skill_id) or result.has(skill_id):
			continue
		result.append(skill_id)
		if result.size() >= 2:
			break
	if result.size() == 2 and skill_ids.has(exclusive_skill_for_species(species_id)):
		result.append(exclusive_skill_for_species(species_id))
	return result

static func learn_cost(learned_skills: Array, species_id: int, skill_id: int) -> int:
	if learned_skills.size() >= 3 or learned_skills.has(skill_id):
		return -1
	var universal_count := 0
	for learned_id in learned_skills:
		if is_universal_skill(int(learned_id)):
			universal_count += 1
	if is_universal_skill(skill_id):
		return 60 if universal_count == 0 else 120 if universal_count == 1 else -1
	if exclusive_skill_for_species(species_id) == skill_id and universal_count == 2:
		return 240
	return -1
