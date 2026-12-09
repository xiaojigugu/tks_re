extends Node

const MAIN := preload("res://app/main/Main.tscn")
var _checks := 0
var _errors: Array[String] = []
var _main: Node
var _battle: BattleScene

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	OS.set_environment("SANGUO_SCENE", "82")
	OS.set_environment("SANGUO_NO_ENCOUNTER", "1")
	_main = MAIN.instantiate()
	add_child(_main)
	for frame in 5:
		await get_tree().process_frame
	_main.current_map._abort_scripts_and_walks()
	_main.current_map.set_process(false)
	_battle = _main.battle_ui
	var character := GameState.character(0)
	character["equipment"][0] = -1
	_check(_battle._setup_battle(9), "the real battle fixture opens")
	_battle.show()
	_battle.black_fade.hide()
	await _test_unarmed_and_defense()
	_test_hit_animation_speed()
	await _test_ai_execution()
	await _test_allowed_defeat()
	await _test_defeat()
	for error in _errors:
		push_error(error)
	print("BATTLE_REPORTED_FIXES ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	await Audio.shutdown()
	get_tree().quit(0 if _errors.is_empty() else 1)

func _test_unarmed_and_defense() -> void:
	var hero: Dictionary = _battle.allies[0]
	var action := _battle._prepare_attack_action(hero)
	_check(_battle._attack_kon_index(hero) == 0 and int(action.get("tkact", -1)) == 0,
		"unarmed attacks resolve TKKon zero and TKAct zero")
	_check(GameData.attack_anim(0).get("tkact", -1) == 0,
		"the data catalog exposes the unarmed action")
	var first := _battle._action_visuals(action, 0, 0)
	var attack := _battle._action_visuals(action, 0, 2)
	var hit := _battle._action_visuals(action, 0, 8)
	_check(_has_type(first, 1), "unarmed attacks have a character frame layer")
	_check(_has_type(attack, 2), "unarmed attacks have an attack effect")
	_check(_has_type(hit, 3), "unarmed attacks have a delayed hit effect")
	_check(not _has_type(_battle._action_visuals(action, 0, 11), 3),
		"completed hit effects disappear at their original last frame")
	_battle.active = hero
	_battle._open_action_menu(hero)
	var serial := _battle._turn_signal_serial
	_battle._on_defend_pressed()
	_check(_battle._state == "busy" and _battle._turn_signal_serial == serial,
		"defending locks input while the popup plays")
	_battle._on_command_selected(&"wait")
	_check(_battle._turn_signal_serial == serial, "queued commands cannot skip the defense animation")
	var label: BattleFloatText
	for child in _battle.hud_root.get_children():
		if child is BattleFloatText and child.text == "防御":
			label = child
			break
	_check(label != null, "defending creates the jumping popup")
	if label != null:
		var sprite: Sprite2D = hero["sprite"]
		var top := sprite.get_global_transform() * Vector2(0, sprite.get_rect().position.y)
		top = _battle.hud_root.get_global_transform().affine_inverse() * top
		var position := label.frame_position(0)
		_check(absf(position.x + 24.0 - top.x) < 0.1, "the defense text is centered over the sprite")
		_check(position.y + 26.0 < top.y, "the defense popup stays above the sprite's head")
	await get_tree().create_timer(0.3).timeout
	_check(_battle._turn_signal_serial == serial, "defending keeps its turn during the jump")
	var deadline := Time.get_ticks_msec() + 2500
	while _battle._turn_signal_serial == serial and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_battle._turn_signal_serial == serial + 1, "defending ends its turn exactly once after playback")

func _test_hit_animation_speed() -> void:
	var target: Dictionary = _battle.enemies[0]
	_battle.set_process(false)
	_battle._anim_accum = 0.0
	_battle._flash_unit(target, Color.WHITE)
	for frame in 10:
		_battle._process(0.001)
	_check(int(target.get("_hit_flash", 0)) == 15, "hit feedback does not advance once per rendered frame")
	_battle._process(0.051)
	_check(int(target.get("_hit_flash", 0)) == 14, "hit feedback advances on the sixty-millisecond tick")
	_battle.set_process(true)

func _test_ai_execution() -> void:
	var caster: Dictionary = _battle.enemies[0]
	var target: Dictionary = _battle.allies[0]
	for unit: Dictionary in _battle.units:
		unit["alive"] = unit == caster or unit == target
	_battle.grid.fill(1)
	_battle._effect_terrain.fill(0)
	_battle._obstacle_cells.clear()
	_battle._move_unit_to_cell(caster, Vector2i(5, 5))
	_battle._move_unit_to_cell(target, Vector2i(10, 5))
	caster["warpc_id"] = 36
	caster["skills"] = [33]
	caster["character"] = {"skill_slots": [32, -1]}
	caster["mp"] = 1000
	caster["level"] = 20
	caster["mov"] = 2
	target["hp"] = 10000
	target["max_hp"] = 10000
	target["status"] = 0
	_battle._update_occupied()
	Weather.set_fixed_weather(0)
	_battle.active = caster
	var serial := _battle._turn_signal_serial
	await _battle._ai_turn(caster)
	_check(caster["cell"] == Vector2i(7, 5), "the AI executes its selected movement path")
	_check(int(caster["last_skill"]) == 33 and int(target["hp"]) < 10000,
		"the AI executes its selected skill through the normal effect entry")
	_check(_battle._turn_signal_serial == serial + 1, "the AI action completes exactly one turn")
	_battle.cancel()

func _test_defeat() -> void:
	_check(not GameData.battle_allows_defeat(1), "battle 1 retains a fatal defeat")
	var results: Array = []
	_open_losing_battle(results)
	_battle._objective_result = -1
	var saw_result := false
	var deadline := Time.get_ticks_msec() + 10000
	while results.is_empty() and Time.get_ticks_msec() < deadline:
		saw_result = saw_result or _battle.result_root.visible
		await get_tree().process_frame
	_check(saw_result, "the defeat title appears before leaving battle")
	_check(results == [0], "defeat returns automatically without a confirmation click")
	_check(_main.current_map == null and _main.title_screen.visible,
		"a mandatory battle defeat returns Main directly to its home screen")

func _test_allowed_defeat() -> void:
	var results: Array = []
	_open_battle(57, results)
	_battle._objective_result = -1
	var saw_result := false
	var deadline := Time.get_ticks_msec() + 10000
	while results.is_empty() and Time.get_ticks_msec() < deadline:
		saw_result = saw_result or _battle.result_root.visible
		await get_tree().process_frame
	_check(saw_result, "an allowed defeat still shows the defeat title")
	_check(results == [-2], "a WarData defeat-allowed battle returns the nonfatal code")
	_check(is_instance_valid(_main.current_map) and not _main.title_screen.visible,
		"an allowed story defeat leaves Main on the current map")

func _open_battle(battle_id: int, results: Array) -> void:
	results.append(await _battle.open(battle_id))

func _open_losing_battle(results: Array) -> void:
	results.append(await _battle.open(1))

func _has_type(visuals: Array, layer_type: int) -> bool:
	return visuals.any(func(visual: Dictionary) -> bool: return int(visual.get("type", 0)) == layer_type)

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors.append(description)
