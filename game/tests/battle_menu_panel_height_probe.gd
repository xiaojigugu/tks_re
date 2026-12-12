extends Node
## 战斗菜单/技能说明面板的底板必须比行高多出 28px。
##
## 运行：godot --headless --path game tests/battle_menu_panel_height_probe.tscn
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
	_battle.cmd_root.show_commands([[&"move", "移 動"]])
	_expect("command painted board has full top and bottom edges",
		_battle.cmd_root.get_node("Panel/PaintedBoard").size.y == 66.0)
	var popup: Node = _battle.popup_panel
	popup.begin("武术技能")
	popup.add_entry(44, "合击", false, "《合击》\n武术类技能\n耗费内力：20\n" \
		+ "联合目标敌人身边的己方队员，向敌人同时进行攻击。")
	_expect("skill description card has enough vertical room for wrapped lines",
		BattleChoicePopup.SKILL_DESC_SIZE.y == 200.0)
	_expect("skill popup painted board has full bottom edge",
		BattleChoicePopup.PANEL_BOTTOM_PADDING == 32.0)
	_battle.queue_free()
	print("BATTLE_MENU_PANEL_HEIGHT ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	get_tree().quit(0 if _errors.is_empty() else 1)

func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_errors.append(label)
