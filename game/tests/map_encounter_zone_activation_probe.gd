extends Node
## 大地图遇敌区启停与象兵分布核查。
##
## 原版 409618 只对 flags&1 的 type=16 实体调用 4084E0；170 个遇敌区由
## 1909「總隨機戰鬥等級檢查」按 11/21/36 级切换，1797+ 的黄巾/山越等区
## 再由剧情实体 1750/4166 等启用。本探针锁定三级别段的活动区与象兵战编。

const MAIN := preload("res://app/main/Main.tscn")
const EXPECTED_ZONES := 170
const LOW_LEVEL_ACTIVE := 51

var _checks := 0
var _errors: Array[String] = []
var _map: MapScene

func _ready() -> void:
	var root := "/tmp/sanguo_encounter_zone_activation"
	OS.set_environment("SANGUO_SAVE_ROOT", root)
	DirAccess.make_dir_recursive_absolute(root)
	OS.set_environment("SANGUO_SCENE", "0")
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame
	_map = main.current_map
	_map.set_process(false)

	var zones := _zones()
	_check(zones.size() == EXPECTED_ZONES, "all 170 type=16 zones loaded")
	_check(_active().size() == LOW_LEVEL_ACTIVE,
		"level 1 activates the 51 base zones")
	_check(_enabled(1733), "level 1 keeps the low-level elephant zone 1733")
	_check(not _enabled(1891) and not _enabled(1892),
		"level 1 keeps the level-gated elephant zones off")
	_check(not _enabled(1762) and not _enabled(1878),
		"unreferenced zones 1762/1878 stay disabled in original data")

	await _set_level(11)
	_check(_enabled(1889) and _enabled(1891),
		"level 11 activates 1889 and the elephant zone 1891")
	_check(not _enabled(1890) and not _enabled(1892),
		"level 11 still keeps the level-21 elephant zone 1892 off")
	_check(not _enabled(1733), "level 11 retires the low-level elephant zone 1733")

	await _set_level(21)
	_check(_enabled(1890) and _enabled(1892),
		"level 21 activates 1890 and the fixed-level elephant zone 1892")
	_check(not _enabled(1891), "level 21 replaces the level-11 elephant zone 1891")

	await _set_level(36)
	_check(_enabled(1846), "level 36 activates the high-level zone 1846")
	_check(_enabled(1892), "level 36 keeps the fixed-level elephant zone 1892")

	var elephant_zones := _zones_for_battle(197)
	_check(elephant_zones == [1892],
		"battle 197 (Lv21-25 elephants) only belongs to zone 1892: %s"
		% str(elephant_zones))
	var young_elephants := _zones_for_battle(195)
	_check(young_elephants == [1733],
		"battle 195 (low-level elephants) only belongs to zone 1733: %s"
		% str(young_elephants))
	var mid_elephants := _zones_for_battle(196)
	_check(mid_elephants == [1891],
		"battle 196 (Lv11-20 elephants) only belongs to zone 1891: %s"
		% str(mid_elephants))
	for zone_id in [1900, 1912]:
		var record: EntityRecord = (_map.entities[zone_id] as EntityRoot).record
		_check(record.encounter_groups().all(func(group): return group.threshold == 0),
			"zone %d is probability-zero in original data" % zone_id)

	print("MAP_ENCOUNTER_ZONE_ACTIVATION ",
		"PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	await Audio.shutdown()
	get_tree().quit(0 if _errors.is_empty() else 1)

func _zones() -> Array[EntityRoot]:
	var result: Array[EntityRoot] = []
	for entity in _map.entities.values():
		if entity.entity_type == 16:
			result.append(entity)
	return result

func _active() -> Array[int]:
	var result: Array[int] = []
	for zone in _zones():
		if zone.enabled_state:
			result.append(zone.entity_id)
	result.sort()
	return result

func _enabled(zone_id: int) -> bool:
	var zone: EntityRoot = _map.entities.get(zone_id)
	return zone != null and zone.enabled_state

func _zones_for_battle(battle_id: int) -> Array[int]:
	var result: Array[int] = []
	for zone in _zones():
		for group in zone.record.encounter_groups():
			if group.battle_id == battle_id and group.threshold > 0:
				result.append(zone.entity_id)
				break
	result.sort()
	return result

func _set_level(level: int) -> void:
	var member := GameState.character(0)
	member.level = level
	GameState.characters[0] = member
	for _tick in 8:
		_map._run_auto_scripts(0.06)
		await get_tree().process_frame

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_errors.append(label)
