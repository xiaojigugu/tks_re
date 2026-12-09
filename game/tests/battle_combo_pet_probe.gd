extends Node
## 合击(44) 必须把战斗中的出战宠物算进联合单位。
##
## 运行：godot --headless --path game tests/battle_combo_pet_probe.tscn
const BATTLE_SCENE := preload("res://features/battle/BattleScene.tscn")

var _checks := 0
var _errors: Array[String] = []
var _battle: Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	_battle = BATTLE_SCENE.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	var caster := _unit(1, true, Vector2i(5, 5))
	caster["character"] = {"id": 0, "skill_slots": [43, -1, -1, -1, -1, -1]}
	var near := _unit(2, true, Vector2i(6, 5))
	var pet := _unit(3, true, Vector2i(9, 9))
	pet["is_pet"] = true
	pet["name"] = "合击兽"
	var target := _unit(4, false, Vector2i(7, 5))
	_battle.units = [caster, near, pet, target]
	_battle.allies = [caster, near, pet]
	_battle.enemies = [target]
	_battle._rng.reseed(_seed_for_roll(99))
	await _battle._joint_attack(caster, target, true)
	_expect("near ally still joins", int(target["hp"]) < 1000)
	_expect("non-adjacent pet still joins combo", _battle_log_contains("合击兽 合击"))
	_battle.queue_free()
	print("BATTLE_COMBO_PET ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	get_tree().quit(0 if _errors.is_empty() else 1)

func _battle_log_contains(needle: String) -> bool:
	var log: Array = _battle.get("_battle_log") if _battle.get("_battle_log") is Array else []
	for entry in log:
		if String(entry).contains(needle):
			return true
	return false

func _seed_for_roll(want: int) -> int:
	var rng := TksRandom.new()
	for candidate in range(1, 2000):
		rng.reseed(candidate)
		if rng.randi_range(0, 99) == want:
			return candidate
	return -1

func _unit(id: int, ally: bool, cell: Vector2i) -> Dictionary:
	var node := Node2D.new()
	_battle.add_child(node)
	return {
		"id": id, "name": "u%d" % id, "alive": true,
		"hp": 1000, "max_hp": 1000, "mp": 100, "max_mp": 100,
		"atk": 100, "def": 10, "hit": 100, "eva": 0,
		"spd": 10, "level": 10, "status": 0, "status_turns": {},
		"cell": cell, "ally": ally, "battle_faction": 100 if ally else 0,
		"character": {}, "battle_record": {}, "node": node,
	}

func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_errors.append(label)
