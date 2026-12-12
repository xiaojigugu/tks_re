extends Node
## 大地图遭遇战弓兵（WarPC 123 / TKKon 506 / TKAct 506）攻击动作回归。
## 验证 Aa 块 141 的方向帧与 Af 箭矢/受击层真实进入绘制列表。

const MAIN := preload("res://app/main/Main.tscn")

var _checks := 0
var _errors: Array[String] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := "/tmp/sanguo_archer_attack_anim"
	OS.set_environment("SANGUO_SAVE_ROOT", root)
	DirAccess.make_dir_recursive_absolute(root)
	OS.set_environment("SANGUO_SCENE", "82")
	GameState.reset_new_game()
	GameState.add_team_member(1)
	GameState.add_team_member(11)
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame
	var battle: BattleScene = main.battle_ui
	battle._setup_battle(117)
	battle.show()
	battle.black_fade.hide()
	await get_tree().process_frame

	var archer: Dictionary = {}
	for unit in battle.enemies:
		if int(unit.get("warpc_id", -1)) == 123:
			archer = unit
			break
	_check(not archer.is_empty(), "world-map archer exists in battle 117")
	if archer.is_empty():
		_finish()
		return
	var anim := GameData.attack_anim(123)
	_check(int(anim.get("tkact", -1)) == 506, "archer normal attack resolves TKAct 506")
	_check(int(anim.get("block", -1)) == 141, "archer Aa body block is 141")
	var action := battle._prepare_attack_action(archer)
	var frame_zero := battle._action_visuals(action, int(archer["anim_group"]), 0)
	_check(frame_zero.size() == 1 and int(frame_zero[0]["type"]) == 1,
		"frame 0 draws the archer body layer")
	_check(frame_zero[0].get("texture") != null, "archer body texture loads")
	var frame_ten := battle._action_visuals(action, int(archer["anim_group"]), 10)
	var types := frame_ten.map(func(visual): return int(visual["type"]))
	_check(types == [1, 2, 3, 3],
		"frame 10 draws body, arrow and two hit layers: %s" % str(types))

	battle._play_attack_anim(archer, battle.allies[0])
	for _frame in 3:
		await get_tree().process_frame
	var node: BattleUnit = archer["node"]
	_check(bool(archer.get("action_active", false)), "attack action enters playback")
	_check(not node.sprite.visible, "idle base frame is hidden during archer attack")
	var visible_layers := 0
	for layer in node.action_sprites:
		if layer.visible:
			visible_layers += 1
	_check(visible_layers >= 1, "action layer is visible during archer attack")
	_finish()

func _finish() -> void:
	print("BATTLE_ARCHER_ATTACK_ANIM ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	await Audio.shutdown()
	get_tree().quit(0 if _errors.is_empty() else 1)

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_errors.append(label)
