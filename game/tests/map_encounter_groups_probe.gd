extends Node
## Real Main coverage for the parallel ID/probability arrays in 4084E0.

const MAIN := preload("res://app/main/Main.tscn")
const TARGETS := {
	1747: [[170, 15], [171, 22], [94, 24]],
	1764: [[109, 15], [101, 22], [98, 26]],
	1768: [[202, 5], [211, 12], [95, 14]],
	# 象兵三档：低级 10%、11 级档 25%、21 级固定等级档 25%。
	1733: [[195, 10]],
	1891: [[196, 25]],
	1892: [[197, 25]],
}

class BattleReceipt extends Control:
	var calls: Array[int] = []

	func open(battle_id: int, _background: int = 0, _allow_escape: bool = false) -> int:
		calls.append(battle_id)
		return -1

var _checks := 0
var _errors := 0

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		if _errors <= 10:
			print("MAP_ENCOUNTER_GROUPS FAIL ", description)

func _ready() -> void:
	if OS.get_environment("SANGUO_SAVE_ROOT").is_empty():
		push_error("map_encounter_groups_probe requires isolated saves")
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_SCENE", "0")
	var main := MAIN.instantiate()
	add_child(main)
	for frame in 5:
		await get_tree().process_frame
	var map: MapScene = main.current_map
	map.set_process(false)
	_check(map.scene_id == 0 and map.player != null, "real Main world mounted")
	var count := 0
	for row: Dictionary in GameData.entities.values():
		if int(row.type) != 16:
			continue
		count += 1
		var record := EntityRecord.from_dict(row)
		var groups := record.encounter_groups()
		_check(groups.size() == 3, "three groups in entity %d" % record.index)
		for index in mini(3, groups.size()):
			_check(groups[index].battle_id == int(row.raw[52 + index]) \
				and groups[index].threshold == int(row.raw[55 + index]),
				"original arrays in entity %d group %d: got %d/%d" \
				% [record.index, index, groups[index].battle_id, groups[index].threshold])
	_check(count == 170, "all 170 original encounter zones checked")
	var short_record := EntityRecord.new()
	short_record.raw = [0, 0]
	_check(short_record.encounter_groups().is_empty(), "truncated record is safe")
	var battle := BattleReceipt.new()
	battle.visible = false
	add_child(battle)
	map.battle_ui = battle
	var character := GameState.character(int(GameState.party[0]))
	character.equipment = [-1, -1, -1, -1]
	for entity in map.entities.values():
		if entity.entity_type == 16:
			entity.set_entity_enabled(false)
	for zone_id: int in TARGETS:
		var zone: EntityRoot = map.entities[zone_id]
		zone.set_entity_enabled(true)
		zone.record.raw[50] = 0
		zone.record.raw[51] = 0
		map.player.set_map_position(zone.record.box.get_center())
		map.player.stop_walk()
		map.move_target_active = false
		map._walk_path.clear()
		map._player_moved_this_tick = false
		var groups := zone.record.encounter_groups()
		for index in 3:
			var target_pairs: Array = TARGETS[zone_id]
			var pair: Array = target_pairs[index] if index < target_pairs.size() else [0, 0]
			_check(groups[index].battle_id == int(pair[0]) \
				and groups[index].threshold == int(pair[1]),
				"literal beast-zone data %d group %d" % [zone_id, index])
		var seen: Dictionary = {}
		for seed_value in range(1, 129):
			battle.calls.clear()
			zone.record.raw[61] = 0
			var reference := TksRandom.new(seed_value)
			var expected := 0
			for pair: Array in TARGETS[zone_id]:
				if reference.range_int(0, 99) < int(pair[1]):
					expected = int(pair[0])
					break
			GameState.rng.reseed(seed_value)
			map._update_encounters(0.06)
			var actual := battle.calls[0] if battle.calls.size() == 1 else 0
			_check(actual == expected,
				"real encounter selection zone %d seed %d: %d != %d" \
				% [zone_id, seed_value, actual, expected])
			if actual > 0:
				seen[actual] = true
		for pair: Array in TARGETS[zone_id]:
			_check(seen.has(int(pair[0])),
				"all intended battles reachable in zone %d: %d" % [zone_id, int(pair[0])])
		print("MAP_ENCOUNTER_GROUPS zone=", zone_id, " selected=", seen.keys())
		zone.set_entity_enabled(false)
	print("MAP_ENCOUNTER_GROUPS ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)
