extends Node
## 普通攻击「伤害数字 / 掉血」必须落在 TKAct 命中帧，而不是整套动作播完之后。
##
## 原版链路（录像 + 源码）：
##   · 434BC 按 TKKon.exec_flags 播动作，`param16[4..11]` 是**事件帧**表；
##   · 命中帧才进入 4400DC/433F04，飘字与掉血都发生在那一拍；
##   · 录像 395.4s「火箭」、482.2s「快速射击」都是命中瞬间出数字，之后数字按
##     18 帧曲线继续上飘（见 BattleDamageText 的注释与录像样本）。
##
## 本探针钉住三件事：
##   1. 第一次掉血与第一条伤害数字出现在 **事件帧**（本例 KON 64 → 帧 6）；
##   2. 命中帧之前不出现任何伤害数字（旧实现是整套动作播完才结算）；
##   3. 数字的起始 Y 在目标精灵顶点**之上**（原版 433D44：顶点 - 0x1E - 曲线）。
##
## 运行：godot --headless --path game tests/battle_hit_frame_probe.tscn

const MAIN := preload("res://app/main/Main.tscn")

var _checks := 0
var _errors := 0
var _battle: BattleScene

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("BATTLE_HIT_FRAME FAIL ", description)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var save_root := OS.get_environment("SANGUO_SAVE_ROOT")
	if save_root.is_empty():
		save_root = "/tmp/sanguo_hit_frame_probe"
		OS.set_environment("SANGUO_SAVE_ROOT", save_root)
	DirAccess.make_dir_recursive_absolute(save_root)
	OS.set_environment("SANGUO_SCENE", "82")
	GameState.reset_new_game()
	GameState.add_team_member(1)
	GameState.add_team_member(11)
	var main := MAIN.instantiate()
	add_child(main)
	for _frame in 8:
		await get_tree().process_frame
	main.current_map.set_process(false)
	_battle = main.battle_ui
	_check(_battle._setup_battle(9), "real Main battle fixture starts")
	_battle.show()
	_battle.black_fade.hide()
	await _run()
	await _check_multi_hit_popups()
	print("BATTLE_HIT_FRAME ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	await Audio.shutdown()
	get_tree().quit(0 if _errors == 0 else 1)

func _run() -> void:
	# 优先用我方单位（曹操 KON 64 → TKAct 事件帧 [6]），普攻动作必须带事件帧。
	var attacker: Dictionary = {}
	var action: Dictionary = {}
	var event_frames: Array = []
	var candidates: Array = _battle.allies.duplicate()
	candidates.append_array(_battle.enemies)
	for unit in candidates:
		if not bool(unit.get("alive", false)):
			continue
		var candidate: Dictionary = _battle._prepare_attack_action(unit)
		if candidate.is_empty():
			continue
		var frames := GameData.action_event_frames(candidate)
		if not frames.is_empty() and int(frames[0]) > 0:
			attacker = unit
			action = candidate
			event_frames = frames
			break
	_check(not attacker.is_empty(), "fixture has a normal attack with TKAct event frames")
	if attacker.is_empty():
		return
	var target: Dictionary = {}
	for unit in (_battle.enemies if bool(attacker.get("ally", false)) else _battle.allies):
		if bool(unit.get("alive", false)):
			target = unit
			break
	_check(not target.is_empty(), "target is a living enemy")
	if target.is_empty():
		return
	var first_event := int(event_frames[0])
	print("[hit-frame] attacker=", attacker["name"], " tkact=", int(action.get("tkact", -1)),
		" event_frames=", str(event_frames), " total=", int(action.get("total_frames", 0)))
	_battle.active = attacker

	# 命中与否由随机决定；MISS 时掉血检查不成立。最多重试 8 次直到打出一次伤害。
	var hp_before := int(target["hp"])
	var number_frame := -1
	var hp_frame := -1
	var number_records := 0
	var origin_y := 0.0
	var target_top := 0.0
	var landed := false
	for attempt in 8:
		target["hp"] = hp_before
		target["alive"] = true
		_battle._update_occupied()
		BattleDamageText.clear(_battle.hud_root)
		number_frame = -1
		hp_frame = -1
		await get_tree().process_frame
		_battle._state = "busy"
		_battle._attack(attacker, target)
		for _i in 900:
			await get_tree().process_frame
			var layer: Node2D = BattleDamageText._layer
			var records: Array = layer.records() if layer != null else []
			if number_frame < 0 and records.size() > 0:
				number_frame = int(attacker.get("action_frame", -1))
				number_records = records.size()
				var draw: Array = layer.draw_list()
				if not draw.is_empty():
					origin_y = Rect2(draw[0]["dst"]).position.y
					target_top = float(records[0]["anchor"].y) - float(records[0]["top"])
			if hp_frame < 0 and int(target["hp"]) != hp_before:
				hp_frame = int(attacker.get("action_frame", -1))
			if number_frame >= 0 and not bool(attacker.get("action_active", false)):
				break
		landed = int(target["hp"]) != hp_before
		if landed:
			break
	_check(landed, "probe landed at least one damaging normal attack (attempts)")
	_check(number_frame == first_event,
		"damage number appears on the TKAct hit frame (expected frame %d, got %d)" % [first_event, number_frame])
	_check(number_records >= 1, "damage number entered the original FONT9696 queue")
	_check(not landed or hp_frame == first_event,
		"damage applied on the TKAct hit frame (expected frame %d, got %d)" % [first_event, hp_frame])
	_check(origin_y < target_top - 20.0,
		"number starts at least 20px above the target sprite top (origin=%.1f top=%.1f)" % [origin_y, target_top])

	# 命中帧之前不得有数字：把第一帧到 first_event-1 逐帧重跑一遍。
	await _check_no_early_number(attacker, target, first_event)

	# 动作节拍由原版60ms统一时钟驱动，真实渲染负载会影响 wall-clock。
	var total := int(action.get("total_frames", 0))
	if total > 0:
		_battle._state = "busy"
		var started := Time.get_ticks_msec()
		var tick0 := int(_battle._anim_tick)
		_battle._attack(attacker, target)
		var guard := 0
		while bool(attacker.get("action_active", false)) and guard < 900:
			await get_tree().process_frame
			guard += 1
		var elapsed := float(Time.get_ticks_msec() - started) / 1000.0
		print("[hit-frame] ticks=%d frames=%d dt=%.2fms" % [int(_battle._anim_tick) - tick0, guard, elapsed * 1000.0 / maxf(1.0, float(guard))])
		var per_frame := elapsed / float(total)
		print("[hit-frame] action %d frames took %.3fs (%.1f ms/frame)" % [total, elapsed, per_frame*1000.0])
		_check(per_frame >= 0.050 and per_frame <= 0.120,
			"action playback follows the original frame clock (got %.1f ms/frame)" % (per_frame*1000.0))

func _check_multi_hit_popups() -> void:
	await get_tree().create_timer(1.2).timeout
	var caster: Dictionary = _battle.allies[0]
	var target: Dictionary = _battle.enemies[0]
	target["hp"] = 9999
	target["alive"] = true
	var action := _battle._prepare_attack_action(caster, 50)
	var skill_events: Array = []
	_battle._resolve_skill_effects(caster, target, {
		"id": 50, "name": "连击", "atk_type": 0,
		"shape": {"hp_damage": 2050, "exec_flags": 4},
	}, action, skill_events)
	_check(int(action.get("damage_segments", 0)) == 2,
		"two-hit skills carry their segment count into the damage display")
	BattleDamageText.clear(_battle.hud_root)
	var events: Array = []
	_battle._queue_damage_events(events, {"damage_segments": 2}, target, 121)
	_battle._fire_action_events(events, 0, true)
	var layer: Node2D = BattleDamageText._layer
	var records: Array = layer.records()
	_check(records.size() == 2, "two-hit damage creates two number records")
	var total := 0
	for record in records:
		total += int(record["damage"])
	_check(total == 121, "displayed damage segments sum to the resolved damage")
	var first: Dictionary = records[0]
	var second: Dictionary = records[1]
	var first_right := int(first["x_off"]) + int(first["index"]) + int(first["wide"]) \
		+ String(first["text"]).length() * BattleDamageText.GLYPH_SIZE
	var second_left := int(second["x_off"]) + int(second["index"]) + int(second["wide"])
	_check(second_left - first_right >= 8, "damage numbers have an eight-pixel gap")
	var counter := _battle._popup(target, "反击", Color.YELLOW)
	var status := _battle._popup(target, "碎甲", Color.ORANGE)
	for frame in BattleFloatText.FRAME_COUNT:
		for other_frame in BattleFloatText.FRAME_COUNT:
			_check(counter.frame_position(frame).y - status.frame_position(other_frame).y
				>= BattleFloatText.LABEL_HEIGHT + 8.0,
				"simultaneous prompts stay separated throughout their bounce")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/sanguo_battle_popup_spacing.png")
	BattleDamageText.clear(_battle.hud_root)
	_battle._popup_damage(target, 40, {"damage_segments": 4})
	_check(layer.active_count() == 4, "four-hit damage preserves four independent numbers")

## 重新起一次攻击，逐帧检查 first_event 之前飘字队列为空。
func _check_no_early_number(attacker: Dictionary, target: Dictionary, first_event: int) -> void:
	BattleDamageText.clear(_battle.hud_root)
	await get_tree().process_frame
	_battle._state = "busy"
	_battle._attack(attacker, target)
	var early := 0
	var seen_event := false
	for _i in 240:
		await get_tree().process_frame
		var frame := int(attacker.get("action_frame", -1))
		if frame >= first_event:
			seen_event = true
			break
		var layer: Node2D = BattleDamageText._layer
		if layer != null and layer.records().size() > 0:
			early += 1
	_check(seen_event, "action reached the hit frame while polling")
	_check(early == 0, "no damage number before the hit frame (early frames=%d)" % early)
	# 等这次攻击收尾，避免它的收尾把下一次计时测试的 action_active 提前清掉。
	for _i in 900:
		await get_tree().process_frame
		if not bool(attacker.get("action_active", false)):
			break
