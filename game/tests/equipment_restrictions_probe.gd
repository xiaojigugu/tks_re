extends Node
## 装备页：剩余件数、当前角色自用件与其他角色已装备件，以及武器/防具权限掩码。

var _checks := 0
var _errors: Array[String] = []

func _ready() -> void:
	var root := "/tmp/sanguo_equipment_restrictions"
	OS.set_environment("SANGUO_SAVE_ROOT", root)
	DirAccess.make_dir_recursive_absolute(root)
	GameState.reset_new_game()
	GameState.add_team_member(3)
	var state := GameMenuState.new()
	var data := GameMenuData.new(state)

	var sword := 324
	var spear := 354
	_check(int(GameData.item(sword).get("equip_type", 0)) == 1, "sword mask")
	_check(int(GameData.item(spear).get("equip_type", 0)) == 32, "spear mask")
	_check(not GameState.can_equip_item(3, sword),
		"character 3 cannot equip sword-mask weapon")
	_check(GameState.can_equip_item(0, sword),
		"character 0 can equip sword-mask weapon")
	_check(GameState.can_equip_item(3, spear),
		"character 3 can equip spear-mask weapon")

	GameState.add_item(sword, 1)
	state.party_index = 1
	_check(not data.equip_candidates(2).has(sword),
		"restricted weapon is hidden for character 3")
	state.party_index = 0
	_check(data.equip_candidates(2).has(sword),
		"allowed weapon is listed for character 0")
	_check(GameState.equip_item(0, sword, 0), "character 0 equips the sword")
	_check(GameState.item_count(sword) == 0, "equipped item leaves the backpack")
	_check(data.equip_candidates(2).has(sword),
		"current character still sees the item they are wearing")

	GameState.add_item(spear, 1)
	_check(GameState.equip_item(0, spear, 0), "character 0 equips the spear")
	_check(GameState.item_count(spear) == 0, "spear leaves the backpack")
	state.party_index = 1
	_check(not data.equip_candidates(2).has(spear),
		"other character's equipped item is hidden when no copy remains")
	GameState.add_item(spear, 1)
	_check(data.equip_candidates(2).has(spear),
		"other character's equipped item appears again when a copy remains")

	var armor_light := 8097
	var armor_heavy := 4012
	_check(int(GameData.item(armor_light).get("equip_type", 0)) == 1, "light armor mask")
	_check(int(GameData.item(armor_heavy).get("equip_type", 0)) == 2, "heavy armor mask")
	_check(not GameState.can_equip_item(3, armor_light),
		"character 3 cannot equip light armor mask")
	_check(GameState.can_equip_item(3, armor_heavy),
		"character 3 can equip heavy armor mask")

	print("EQUIPMENT_RESTRICTIONS ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	get_tree().quit(0 if _errors.is_empty() else 1)

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_errors.append(label)
