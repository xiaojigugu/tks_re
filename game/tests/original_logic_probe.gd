extends Node
## Checks replica behavior against archived original data and restored code; does not execute the original.

const BATTLE_SCENE: PackedScene = preload("res://features/battle/BattleScene.tscn")
const LegacyEvidence := preload("res://features/world/weather/LegacyWeatherEvidence.gd")
const FIXED_SEED := 426
const TIMEOUT_MS := 240000

var _cases: Array[Dictionary] = []
var _failures: Array[String] = []
var _started_at := 0
var _finished := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_started_at = Time.get_ticks_msec()
	call_deferred("_run")


func _process(_delta: float) -> void:
	if not _finished and Time.get_ticks_msec() - _started_at > TIMEOUT_MS:
		_report("probe_timeout", false, "original logic cases did not finish in %d seconds" % (TIMEOUT_MS / 1000))
		_finish()


func _run() -> void:
	# 探针必须跑在隔离存档根：有 SANGUO_SAVE_ROOT 就沿用，没有就自己指到
	# user:// 下的专用目录（不写玩家 user://saves）。这样也能用 godot_run_headless
	# 直接跑，不必依赖宿主注入环境变量。
	var save_root := OS.get_environment("SANGUO_SAVE_ROOT")
	if save_root.is_empty():
		save_root = "user://original_logic_probe_saves"
		GameState.save_root = save_root
		DirAccess.make_dir_recursive_absolute(save_root)
	if Weather != null:
		Weather.save_dir = "user://original_logic_probe_weather"
		if Weather.fixed_weather < 0:
			Weather.set_fixed_weather(0)
	seed(FIXED_SEED)
	# 原版逻辑探针必须在「无天气」下逐位核对；天气接线由 weather_* 探针负责。
	if Weather != null:
		Weather.set_fixed_weather(0)
	_test_original_text()
	_test_original_item_descriptions()
	_test_original_item_fields()
	_test_original_skill_data_edges()
	_test_original_weather_damage_branches()
	_test_rocket_percent_rules()
	_test_five_peaks_rules()
	_test_physical_percentage_rules()
	_test_combo_rules()
	_test_back_attack_rules()
	_test_dragon_charge_rules()
	_test_tenglong_rules()
	_test_original_turn_delta()
	_test_enemy_initialization()
	_test_a22_equip_slot_guards()
	_test_original_rewards()
	_test_reward_accumulation()
	_test_set_now_def_semantics()
	_test_treasure_marker_source()
	GameState.reset_new_game()
	GameState.add_team_member(1)
	GameState.add_team_member(11)
	_test_reaction_profiles()
	_test_player_stat_derivation()
	_test_status_resistance_stats()
	_test_skill_status_probability()
	var battle: BattleScene = BATTLE_SCENE.instantiate()
	add_child(battle)
	# 动作时钟由可见战斗的 _process 推进，异步施法夹具需使用可见宿主。
	battle.show()
	OS.set_environment("SANGUO_BATTLE_COUNT", "18")
	if battle._setup_battle(101):
		_test_normal_attack_does_not_apply_command_skill_bonus()
		await _test_treasure_skill(battle)
		await _test_battle_treasure_skills(battle)
		_test_effect_target_filter(battle)
		_test_skill_selectable_units(battle)
		_check("reward_party_faction_100", battle.allies.map(func(unit: Dictionary) -> int: return int(unit.battle_faction)), [100, 100, 100])
		_check("reward_battle_101_original_factions", battle.enemies.map(func(unit: Dictionary) -> int: return int(unit.battle_faction)), [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
		await _test_mulberry(battle)
		await _test_odd_even(battle)
		_test_dice_reactions(battle)
		await _test_dice_remaining_reactions(battle)
		await _test_eighteen(battle)
		_test_battle_reward_gate(battle)
		_test_pofengdao(battle)
		_test_rocket_percent_battle(battle)
		_test_five_peaks_battle(battle)
		_test_physical_percentage_battle(battle)
		_test_combo_battle(battle)
		_test_dragon_charge_battle(battle)
		_test_rainbow_battle(battle)
		_test_tenglong_battle(battle)
		_test_seven_stars_timing(battle)
		_test_turn_order(battle)
		_test_integrated_timing(battle)
		await _test_intelligence_lifecycle(battle)
		await _test_reverse_timing(battle)
		battle._cleanup()
		if battle._setup_battle(2):
			_check("a11_intelligence_reset_flags", battle._intelligence_flags, 0)
			_check("a11_intelligence_reset_durations", battle._intelligence_turns, [0, 0, 0])
			_check("reward_battle_2_original_factions", battle.enemies.map(func(unit: Dictionary) -> int: return int(unit.battle_faction)), [20, 0, 0, 0, 0])
			_check("a23_battle_2_fixed_level_not_faction", int(battle.enemies[0].level), 5)
			_check("a23_battle_2_level_range_1_to_3", int(battle.enemies[1].level) in [1, 2, 3], true)
			_check("a23_battle_2_power_applied", int(battle.enemies[1].max_hp) >= 60, true)
			battle._cleanup()
		else:
			_report("reward_battle_2_fixture", false, "cannot set up battle 2")
	else:
		_report("battle_scene_fixture", false, "cannot set up battle 101")
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if battle._setup_battle(20):
		_check("a23_battle_20_restricts_party", battle.allies.map(
			func(unit: Dictionary) -> int: return int(unit.id)), [0])
		battle._cleanup()
	else:
		_report("a23_battle_20_fixture", false, "cannot set up battle 20")
	_test_random_enemy_slots(battle)
	_test_filtered_party_placement(battle)
	_test_enemy_slot_hole(battle)
	_test_battle_placement_safety(battle)
	await _test_death_match(battle)
	await _test_death_match_item_and_cleanup(battle)
	await _test_death_match_attack_and_skill(battle)
	await _test_broken_weapon_attack(battle)
	await _test_movement_skills(battle)
	await _test_empty_skill_center(battle)
	await _test_automatic_skill_center(battle)
	_test_original_healing(battle)
	await _test_swap_selection(battle)
	await _test_obstacle_selection(battle)
	await _test_summon_selection(battle)
	await _test_obstacle_turn_loop(battle)
	await _test_debate_skills(battle)
	await _test_debate_reinforcement(battle)
	_test_dynamic_battle_slots(battle)
	_test_battle_item_targeting(battle)
	_test_special_item_damage()
	await _test_battle_item_fixed_recovery(battle)
	await _test_battle_item_status(battle)
	await _test_whole_field_item(battle)
	await _test_sleep_field_item(battle)
	await _test_special_damage_items(battle)
	await _test_auto_item_duel_input(battle)
	await _test_skill_cleanup_guards(battle)
	battle.queue_free()
	await get_tree().process_frame
	await Audio.shutdown()
	_finish()


func _test_reaction_profiles() -> void:
	var character := GameState.character(0).duplicate(true)
	character.equipment = [-1, -1, -1, -1]
	character.skill_slots = [-1, -1, -1, -1, -1, -1]
	character.passives = [-1, -1]
	character.skills = [310, 316]
	GameState.apply_battle_character_stats(character)
	_check("reaction_learned_unequipped_inactive",
		[GameData.character_has_passive(character, "spell_reflect"),
		GameData.character_has_passive(character, "timing_gain")], [false, false])
	_check("reaction_empty_profile", int(character.get("reaction_group", -1)), 0)
	character.skill_slots = [310, 316, 309, 311, 316, 334]
	character.passives = [316, 334]
	GameState.apply_battle_character_stats(character)
	_check("reaction_slots_last_type2_wins",
		[int(character.get("reaction_group", -1)), int(character.get("reaction_trigger", -1)),
		GameData.character_has_passive(character, "spell_reflect"),
		GameData.character_passive_value(character, "timing_gain", "chance")], [5, 35, false, 35])
	character.skill_slots[4] = 311
	character.passives[0] = 311
	GameState.apply_battle_character_stats(character)
	_check("reaction_spell_tier_three",
		[int(character.get("reaction_group", -1)), int(character.get("reaction_trigger", -1)),
		GameData.character_passive_value(character, "spell_reflect", "chance"),
		GameData.character_has_passive(character, "timing_gain")], [3, 70, 70, false])
	# A real equipment record supplies the attachment path; restore it before returning.
	var weapon := GameData.item(301)
	var attachment_before: int = weapon.attach_skill
	weapon.attach_skill = 310
	character.equipment[0] = 301
	character.skill_slots = [-1, -1, -1, -1, -1, -1]
	character.passives = [-1, -1]
	GameState.apply_battle_character_stats(character)
	_check("reaction_equipment_attachment",
		[int(character.get("reaction_group", -1)), int(character.get("reaction_trigger", -1))], [3, 50])
	character.skill_slots[2] = 315
	GameState.apply_battle_character_stats(character)
	_check("reaction_slot_overrides_equipment",
		[int(character.get("reaction_group", -1)), int(character.get("reaction_trigger", -1))], [5, 20])
	character.equipment[0] = -1
	character.skill_slots[2] = -1
	GameState.apply_battle_character_stats(character)
	_check("reaction_removed_preserves_inactive_trigger",
		[int(character.reaction_group), int(character.reaction_trigger)], [0, 20])
	weapon.attach_skill = attachment_before
	_check("first_strike_skill_312_range",
		int(GameData.skill_passive_effect(312).get("range", 0)), 12)
	_check("first_strike_skill_313_range",
		int(GameData.skill_passive_effect(313).get("range", 0)), 9)
	_check("first_strike_skill_314_range",
		int(GameData.skill_passive_effect(314).get("range", 0)), 6)
	_check("explore_skill_321_reward",
		[GameData.skill_passive_effect(321).get("exp", 0),
		GameData.skill_passive_effect(321).get("jp", 0)], [50, 0])
	_check("explore_skill_322_reward",
		[GameData.skill_passive_effect(322).get("exp", 0),
		GameData.skill_passive_effect(322).get("jp", 0)], [100, 5])
	_check("explore_skill_323_reward",
		[GameData.skill_passive_effect(323).get("exp", 0),
		GameData.skill_passive_effect(323).get("jp", 0)], [150, 10])

func _test_player_stat_derivation() -> void:
	var character := GameState.character(0).duplicate(true)
	for key in ["atk", "def", "hit", "eva", "spd", "luk", "wis"]:
		character["base_" + key] = 51
	character.base_hp = 51
	character.base_mp = 51
	character.base_mov = 2
	character.hp = 51
	character.mp = 51
	character.equipment = [301, -1, -1, -1]
	character.skill_slots = [258, 259, 264, 264, -1, 334]
	character.passives = [-1, 334]
	GameState.apply_battle_character_stats(character)
	_check("player_stat_skill_pct_uses_base_per_slot", [character.atk, character.hit], [75, 63])
	_check("player_float_adds_ten_percent_evasion", character.eva, 56)
	_check("player_move_flags_are_not_reward_flags",
		[int(character.get("move_flags", 0)), character.special_flags], [1, 0])
	# 蝎尾矛的附加259与两个槽中的259分别应用，不合并或去重。
	character.equipment[0] = 345
	character.skill_slots = [-1, -1, 259, 259, -1, -1]
	character.passives = [-1, -1]
	GameState.apply_battle_character_stats(character)
	_check("player_duplicate_equipment_and_slot_bonuses", character.hit, 101)
	character.equipment[0] = -1
	character.base_eva = 9
	character.skill_slots = [-1, -1, 261, 262, -1, -1]
	GameState.apply_battle_character_stats(character)
	_check("player_each_skill_pct_truncates_separately", character.eva, 10)
	character.base_hp = 9999
	character.base_spd = 120
	character.skill_slots = [-1, -1, 254, 270, -1, -1]
	GameState.apply_battle_character_stats(character)
	_check("player_derived_hp_is_not_base_growth_cap", character.max_hp, 15998)
	_check("player_speed_caps_base_before_derivation",
		[character.base_spd, character.spd], [100, 110])
	character.base_luk = 130
	character.base_wis = 140
	GameState.apply_battle_character_stats(character)
	_check("player_luck_wisdom_base_and_derived_caps",
		[character.base_luk, character.luk, character.base_wis, character.wis], [100, 100, 100, 100])


func _test_skill_status_probability() -> void:
	var seeds := {}
	var sampler := TksRandom.new()
	for candidate in 2000:
		sampler.reseed(candidate)
		var roll := sampler.randi_range(0, 99)
		if roll in [5, 6, 15, 16, 20, 21, 25, 26, 40, 41, 50, 51, 85, 86, 99] and not seeds.has(roll):
			seeds[roll] = candidate
	_check("status_probability_boundary_seeds", seeds.size(), 15)
	var rng := TksRandom.new()
	for test_case in [[50, 50, true], [50, 51, false], [75, 25, true], [75, 26, false], [0, 99, true]]:
		var resistances: Array = []
		resistances.resize(32)
		resistances.fill(0)
		resistances[0] = test_case[0]
		var unit := {"hp": 100, "status": 0, "status_turns": {}, "status_resistances": resistances}
		rng.reseed(int(seeds[int(test_case[1])]))
		var applied := BattleRules.apply_skill_status(unit, 1, rng, 0)
		_check("status_probability_%s_%s" % [test_case[0], test_case[1]], applied != 0, test_case[2])
	for test_case in [[75, 20, true], [75, 21, false], [50, 40, true], [50, 41, false], [0, 85, true], [0, 86, false]]:
		var resistances: Array = []
		resistances.resize(32)
		resistances.fill(0)
		resistances[0] = test_case[0]
		var unit := {"hp": 100, "status": 0, "status_turns": {}, "status_resistances": resistances}
		rng.reseed(int(seeds[int(test_case[1])]))
		var applied := BattleRules.apply_skill_status(unit, 1, rng, 0, 115)
		_check("item_status_probability_%s_%s" % [test_case[0], test_case[1]], applied != 0, test_case[2])
	for item_id in [8071, 8089, 8037]:
		var unit := {"hp": 100, "status": 0, "status_turns": {}}
		rng.reseed(int(seeds[99]))
		_check("item_special_or_index_zero_%d" % item_id, BattleRules.apply_skill_status(unit, 1, rng, 0, item_id), 1)
	for test_case in [[2, 15, true], [2, 16, false], [3, 5, true], [3, 6, false], [4, 5, false]]:
		var unit := {"hp": 100, "status": 0, "status_turns": {}, "enemy_power": test_case[0]}
		rng.reseed(int(seeds[int(test_case[1])]))
		var applied := BattleRules.apply_skill_status(unit, 1 << 13, rng, 0)
		_check("status_power_%s_%s" % [test_case[0], test_case[1]], applied != 0, test_case[2])
	var immune := {"hp": 100, "status": 0, "status_turns": {}, "immunity": 1}
	rng.reseed(42)
	var before := rng.state_value()
	_check("status_immunity_no_roll", [BattleRules.apply_skill_status(immune, 1, rng, 0), rng.state_value()], [0, before])
	var mirror := {"hp": 100, "status": 1 << 29, "status_turns": {29: 3}}
	_check("status_mirror_no_roll", [BattleRules.apply_skill_status(mirror, 1, rng, 0), rng.state_value()], [0, before])
	var marked := {"hp": 100, "status": 0, "status_turns": {}, "status_source_slot": -3}
	_check("status_source_guard_no_roll", [BattleRules.apply_skill_status(marked, 1 << 16, rng, 0), rng.state_value()], [0, before])
	marked.status_source_slot = -2
	_check("status_source_minus_two_no_roll", [BattleRules.apply_skill_status(marked, 1 << 16, rng, 0), rng.state_value()], [0, before])
	var charm := {"hp": 100, "alive": true, "status": 1 << 28, "status_turns": {28: 1}, "status_source_slot": 4}
	BattleRules.tick_statuses(charm)
	_check("status_charm_expiry_sets_marker", [charm.status, charm.status_source_slot], [0, -3])
	charm.status = 1 << 16
	charm.status_turns = {16: 2}
	charm.status_source_slot = 4
	BattleRules.remove_status(charm, 1 << 16)
	_check("status_source_clear_on_remove", charm.status_source_slot, -1)


func _test_status_resistance_stats() -> void:
	var character: Dictionary = GameState.character(1).duplicate(true)
	character.equipment = [-1, -1, -1, -1]
	character.skill_slots = [-1, -1, 297, -1, -1, -1]
	GameState.apply_battle_character_stats(character)
	_check("resistance_skill_297", [character.status_resistances.slice(0, 2), character.immunity & 3], [[50, 50], 0])
	character.skill_slots[2] = 298
	GameState.apply_battle_character_stats(character)
	_check("resistance_skill_298", [character.status_resistances.slice(0, 2), character.immunity & 3], [[75, 75], 0])
	character.skill_slots[2] = 299
	GameState.apply_battle_character_stats(character)
	_check("resistance_skill_299", [character.status_resistances.slice(0, 2), character.immunity & 3], [[100, 100], 3])
	character.equipment[0] = 323
	character.skill_slots = [299, -1, 298, 297, -1, -1]
	GameState.apply_battle_character_stats(character)
	_check("resistance_later_slot_overwrites_equipment", [character.status_resistances.slice(0, 2), character.immunity & 3], [[50, 50], 0])
	character.skill_slots = [297, -1, -1, -1, -1, -1]
	GameState.apply_battle_character_stats(character)
	_check("resistance_first_two_slots_not_recomputed", [character.status_resistances.slice(0, 2), character.immunity & 3], [[100, 100], 3])


func _test_intelligence_lifecycle(battle: BattleScene) -> void:
	var attribute_geometry: Array = []
	var expected_geometry: Array = []
	var hud := battle.battle_hud
	var panel_inverse := hud.info_panel_root.get_global_transform().affine_inverse()
	for index in 6:
		for entry in 2:
			var label: Label = hud._intelligence_labels[index] if entry == 0 else hud._intelligence_values[index]
			attribute_geometry.append([
				panel_inverse * label.get_global_transform().origin, label.size,
				label.get_theme_font_size("font_size"),
			])
			# 2026-11-25：六维标题/数值改为原版位图字（437F68 的 ctx 是
			# FTYPE1@24，438100.. 的数值用同一 ctx 的 "%3d"）。字号因此从旧版
			# 系统字体的 13 改为 24，Label 高度随字体行高 25（24px 字格 + 1）。
			# 位置（254/307/354/407/454/507, 12/44）不变。
			expected_geometry.append([
				Vector2(254 + index % 3 * 100 + entry * 53, 12 if index < 3 else 44),
				Vector2(96 if entry == 0 else 43, 25), 24,
			])
	_check("a11_static_attribute_geometry", attribute_geometry, expected_geometry)
	var icon_geometry: Array = []
	expected_geometry.clear()
	for index in 8:
		var icon: TextureRect = hud._status_icons[index]
		icon_geometry.append([panel_inverse * icon.get_global_transform().origin, icon.size])
		expected_geometry.append([Vector2(270 + index * 37, 75), Vector2(30, 30)])
	_check("a11_static_status_geometry", icon_geometry, expected_geometry)
	var caster: Dictionary = battle.allies[0]
	var enemy: Dictionary = {}
	for candidate: Dictionary in battle.enemies:
		if bool(candidate.alive):
			enemy = candidate
			break
	if enemy.is_empty():
		_report("a11_live_enemy_fixture", false, "no living enemy available")
		return
	var saved_status := int(enemy.status)
	enemy.status = 1
	battle.battle_hud.refresh_active(enemy)
	_check("a11_hud_enemy_values_hidden", [battle.battle_hud.hp_text.text, battle.battle_hud.level_value.text, battle.battle_hud._status_icons[0].texture == null], ["", "??", true])
	battle.battle_hud.refresh_active(caster)
	_check("a11_hud_ally_values_visible", battle.battle_hud.hp_text.text.is_empty(), false)
	var saved_level := int(caster.level)
	caster.level = 2
	_check("a11_intelligence_skill_handled", await battle._special_skill(caster, caster, 234), true)
	_check("a11_intelligence_first_cast", [battle._intelligence_flags, battle._intelligence_turns], [1, [10, 0, 0]])
	battle.battle_hud.refresh_active(enemy)
	_check("a11_hud_basic_shows_values", [battle.battle_hud.hp_text.text.is_empty(), battle.battle_hud.level_value.text.is_empty(), battle.battle_hud._status_icons[0].texture == null], [false, false, true])
	battle._set_intelligence(235, 1)
	battle._set_intelligence(236, 52)
	battle.battle_hud.refresh_active(enemy)
	# 2026-11-25：标题改回原版字符串（0x4EBABD 起的 Big5「攻擊/命中/移動/防禦/
	# 閃避/速度」，字库按繁体字形绘制）；数值改原版 "%3d" 右对齐到 3 位
	# （438100..，FTYPE1@24 → ASCII 半宽步进 12）。
	_check("a11_hud_details_and_status", [battle.battle_hud._intelligence_labels[0].text, battle.battle_hud._intelligence_values[0].text, battle.battle_hud._status_icons[0].texture != null], ["攻擊", "%3d" % int(enemy.atk), true])
	_check("a11_hud_enemy_uses_plain_bars", battle.battle_hud.get_node("%Bars").texture, battle._wm_texture(4, 0))
	battle.battle_hud.refresh_active(caster)
	_check("a11_hud_ally_uses_status_bars", battle.battle_hud.get_node("%Bars").texture, battle._wm_texture(1, 0))
	var status_fixture: Dictionary = enemy.duplicate()
	status_fixture.status = 0
	status_fixture.status_turns = {}
	status_fixture.erase("status_slots")
	BattleRules.add_status(status_fixture, 1 << 22, 2)
	BattleRules.add_status(status_fixture, 1 << 0, 3)
	BattleRules.add_status(status_fixture, 1 << 22, 5)
	_check("a11_status_slots_insert_and_refresh", [BattleRules.status_slots(status_fixture).slice(0, 2), status_fixture.status_turns[22]], [[22, 0], 5])
	battle.battle_hud.refresh_active(status_fixture)
	var paths: Array = battle.battle_hud._status_icon_paths
	_check("a11_status_icons_follow_slot_order", [
		battle.battle_hud._status_icons[0].texture == Assets.load_texture("jvg/Mu2/" + paths[22]),
		battle.battle_hud._status_icons[1].texture == Assets.load_texture("jvg/Mu2/" + paths[0]),
	], [true, true])
	var shot_path := OS.get_environment("SANGUO_A11_SHOT")
	if not shot_path.is_empty():
		var was_visible := battle.visible
		var previous_action := battle.battle_hud.action_label.text
		battle.show()
		battle._show_action_name("")
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_check("a11_window_capture", get_viewport().get_texture().get_image().save_png(shot_path), OK)
		battle._show_action_name(previous_action)
		battle.visible = was_visible
	BattleRules.remove_status(status_fixture, 1 << 22)
	BattleRules.add_status(status_fixture, 1 << 5, 1)
	_check("a11_status_slots_reuse_hole", BattleRules.status_slots(status_fixture).slice(0, 2), [5, 0])
	BattleRules.tick_statuses(status_fixture)
	_check("a11_status_expiry_clears_slot", [BattleRules.status_slots(status_fixture).slice(0, 2), status_fixture.status_turns.has(5)], [[-1, 0], false])
	var full := {"status": 0, "status_turns": {}, "alive": true}
	_check("a11_status_slots_accept_eight", BattleRules.add_status(full, 0xff, 3), 0xff)
	_check("a11_status_slots_reject_ninth", [BattleRules.add_status(full, 1 << 8, 3), int(full.status)], [0, 0xff])
	_check("a11_status_slots_refresh_when_full", BattleRules.add_status(full, 1 << 0, 4), 1)
	var high_status := {"status": 0, "status_turns": {}, "alive": true}
	_check("a11_high_status_insert", [BattleRules.add_original_status(high_status, 1 << 31), BattleRules.status_slots(high_status)[0], high_status.status_turns.get(31, -99)], [1 << 31, 31, 0])
	BattleRules.tick_statuses(high_status)
	_check("a11_high_status_expiry", [high_status.status, high_status.status_turns.has(31), BattleRules.status_slots(high_status)[0]], [0, false, -1])
	BattleRules.add_original_status(high_status, 1 << 31)
	BattleRules.remove_status(high_status, 1 << 31)
	_check("a11_high_status_remove", [high_status.status, high_status.status_turns.has(31), BattleRules.status_slots(high_status)[0]], [0, false, -1])
	var original_status := {"status": 0, "status_turns": {}, "alive": true}
	_check("a11_original_status_applied", BattleRules.add_original_status(original_status,
		(1 << 15) | (1 << 22) | (1 << 25) | (1 << 26)),
		(1 << 15) | (1 << 22) | (1 << 25) | (1 << 26))
	_check("a11_original_status_durations", original_status.status_turns,
		{15: 0, 22: 4, 25: -1, 26: 4})
	BattleRules.tick_statuses(original_status)
	_check("a11_original_zero_expires_negative_persists", original_status.status_turns,
		{22: 3, 25: -1, 26: 3})
	BattleRules.add_original_status(original_status, 1 << 22)
	_check("a11_original_refresh_restores_duration", original_status.status_turns[22], 4)
	for ignored in 4:
		BattleRules.tick_statuses(original_status)
	_check("a11_original_permanent_status_survives", [original_status.status, original_status.status_turns],
		[1 << 25, {25: -1}])
	var saved_active := battle.active
	var saved_state := battle._state
	var saved_visible := battle.visible
	var saved_action_name := battle._selection_action_name
	var saved_camera := battle._camera_offset
	battle.active = caster
	battle._state = "select_target"
	battle.show()
	battle._focus_camera_on(enemy)
	battle._show_action_name("")
	var motion := InputEventMouseMotion.new()
	motion.position = battle.get_global_transform().affine_inverse() \
		* (battle.stage.get_global_transform() \
		* battle.cell_to_px(enemy.cell.x, enemy.cell.y))
	_check("a11_hover_enemy_in_viewport", battle.BOARD_AREA.has_point(motion.position), true)
	_check("a11_hover_enemy_cell_roundtrip", battle.cell_from_screen(motion.position), enemy.cell)
	_check("a11_hover_enemy_cell_occupant", battle._unit_at(enemy.cell), enemy)
	battle._gui_input(motion)
	_check("a11_hover_event_selects_enemy", battle.battle_hud.name_label.text, str(enemy.name))
	var empty_cell := Vector2i(-1, -1)
	for index in 1024:
		var candidate := Vector2i(index % 32, int(index / 32))
		var candidate_position := battle.get_global_transform().affine_inverse() \
			* (battle.stage.get_global_transform() \
			* battle.cell_to_px(candidate.x, candidate.y))
		if battle.BOARD_AREA.has_point(candidate_position) and battle._unit_at(candidate).is_empty():
			empty_cell = candidate
			break
	_check("a11_hover_empty_fixture", empty_cell != Vector2i(-1, -1), true)
	motion.position = battle.get_global_transform().affine_inverse() \
		* (battle.stage.get_global_transform() \
		* battle.cell_to_px(empty_cell.x, empty_cell.y))
	battle._gui_input(motion)
	_check("a11_hover_empty_returns_active", battle.battle_hud.name_label.text, str(caster.name))
	battle.active = saved_active
	battle._state = saved_state
	battle._show_action_name(saved_action_name)
	battle._camera_offset = saved_camera
	battle._layout_board()
	battle.visible = saved_visible
	_check("a11_intelligence_independent_and_byte_wrap", [battle._intelligence_flags, battle._intelligence_turns], [7, [10, 5, 4]])
	battle._age_intelligence()
	_check("a11_intelligence_action_age", battle._intelligence_turns, [9, 4, 3])
	battle._set_intelligence(234, 1)
	_check("a11_intelligence_recast_replaces_duration", battle._intelligence_turns, [5, 4, 3])
	for i in 3:
		battle._age_intelligence()
	_check("a11_intelligence_expires_independently", [battle._intelligence_flags, battle._intelligence_turns], [3, [2, 1, 0]])
	battle._age_intelligence()
	_check("a11_intelligence_next_expiry", [battle._intelligence_flags, battle._intelligence_turns], [1, [1, 0, 0]])
	battle._set_intelligence(236, 256)
	battle._age_intelligence()
	_check("a11_intelligence_zero_duration_keeps_flag", [battle._intelligence_flags, battle._intelligence_turns], [4, [0, 0, 0]])
	battle.battle_hud.refresh_active(enemy)
	_check("a11_hud_expired_details_hidden", [battle.battle_hud.hp_text.text, battle.battle_hud._intelligence_labels[0].text], ["", ""])
	enemy.status = saved_status
	caster.level = saved_level


func _test_skill_selectable_units(battle: BattleScene) -> void:
	var saved_units := battle.units
	var caster := {"alive": true, "ally": true, "battle_faction": 100, "status": 0, "cell": Vector2i(5, 5)}
	var friend := {"alive": true, "ally": true, "battle_faction": 20, "status": 0, "cell": Vector2i(5, 6)}
	var enemy := {"alive": true, "ally": false, "battle_faction": 0, "status": 1 << 10, "cell": Vector2i(6, 5)}
	var distant := {"alive": true, "ally": false, "battle_faction": 0, "status": 0, "cell": Vector2i(8, 5)}
	battle.units = [caster, friend, enemy, distant]
	var shape := {"range": 1, "diamond": true, "cell_type": 1, "faction": 0}
	_check("skill_selection_enemy_protected_still_selectable", battle._skill_selectable_units(caster, shape), [enemy])
	shape.faction = 1
	_check("skill_selection_friends", battle._skill_selectable_units(caster, shape), [caster, friend])
	shape.faction = 2
	_check("skill_selection_either_side", battle._skill_selectable_units(caster, shape), [caster, friend, enemy])
	shape.faction = 0
	caster.status = 1 << 17
	_check("skill_selection_confusion_inverts_side", battle._skill_selectable_units(caster, shape), [caster, friend])
	shape.cell_type = 2
	_check("skill_selection_empty_cells_exclude_units", battle._skill_selectable_units(caster, shape), [])
	var cells := battle._skill_selectable_empty_cells(caster, shape)
	_check("skill_selection_empty_cells_in_radius", [cells.has(Vector2i(4, 5)), cells.has(Vector2i(3, 5)), cells.has(enemy.cell)], [true, false, false])
	shape.cell_type = 0
	_check("skill_selection_all_cells_include_empty", battle._skill_selectable_empty_cells(caster, shape).has(Vector2i(4, 5)), true)
	shape.cell_type = 1
	_check("skill_selection_unit_cells_exclude_empty", battle._skill_selectable_empty_cells(caster, shape), [])
	battle.units = saved_units

func _test_effect_target_filter(battle: BattleScene) -> void:
	var saved_units := battle.units
	var saved_grid := battle.grid
	var saved_terrain := battle._effect_terrain
	var saved_obstacles := battle._obstacle_cells
	battle.grid = []
	battle.grid.resize(1024)
	battle.grid.fill(1)
	battle._init_effect_terrain()
	battle._obstacle_cells = []
	var caster := {"alive": true, "ally": true, "battle_faction": 100, "status": 0, "cell": Vector2i(5, 5)}
	var friend := {"alive": true, "ally": true, "battle_faction": 20, "status": 0, "cell": Vector2i(5, 6)}
	var enemy := {"alive": true, "ally": false, "battle_faction": 0, "status": 0, "cell": Vector2i(6, 5)}
	var protected := {"alive": true, "ally": false, "battle_faction": 0, "status": 1 << 10, "cell": Vector2i(6, 6)}
	battle.units = [caster, friend, enemy, protected]
	var shape := {"aoe_radius": 0, "faction": 0}
	_check("effect_filter_single_enemy", battle._skill_effect_targets(caster, enemy, shape, false), [enemy])
	_check("effect_filter_single_friend", battle._skill_effect_targets(caster, friend, shape, false), [])
	_check("effect_filter_protected_enemy", battle._skill_effect_targets(caster, protected, shape, false), [])
	shape.faction = 1
	_check("effect_filter_single_ally", battle._skill_effect_targets(caster, friend, shape, true), [friend])
	caster.status = 1 << 17
	_check("effect_filter_confusion_inverts_side", battle._skill_effect_targets(caster, enemy, shape, true), [enemy])
	caster.status = 0
	shape.faction = 2
	shape.aoe_radius = -2
	shape.exclude_center = true
	_check("effect_filter_all_except_center", battle._skill_effect_targets(caster, enemy, shape, false), [caster, friend])
	shape.aoe_radius = 0
	shape.exclude_center = false
	enemy.cell = Vector2i.ZERO
	_check("effect_filter_origin_targets_all", battle._skill_effect_targets(caster, enemy, shape, false), [enemy, caster, friend])
	enemy.cell = Vector2i(6, 5)
	shape.aoe_radius = 1
	_check("effect_filter_skill_60_excludes_center", battle._skill_effect_targets(caster, caster, shape, false, 60), [enemy, friend])
	_check("effect_filter_skill_178_excludes_center", battle._skill_effect_targets(caster, caster, shape, false, 178), [enemy, friend])
	battle.grid[friend.cell.y * 32 + friend.cell.x] = 0
	battle._init_effect_terrain()
	_check("effect_filter_raw_zero_excludes_outer_cell", battle._skill_effect_targets(caster, caster, shape, false), [caster, enemy])
	battle._set_obstacle(enemy.cell, 0)
	_check("effect_filter_obstacle_excludes_outer_cell", battle._skill_effect_targets(caster, caster, shape, false), [caster])
	for i in 11:
		battle._age_obstacles()
	_check("effect_filter_aged_obstacle_restores_outer_cell", battle._skill_effect_targets(caster, caster, shape, false), [caster, enemy])
	caster.battle_faction = 9
	shape.faction = 0
	shape.aoe_radius = -1
	shape.whole_field = true
	battle.units = [protected, friend, enemy, caster]
	_check("effect_filter_faction_nine_exception_and_grid_order", battle._skill_effect_targets(caster, enemy, shape, false), [caster, enemy, friend, protected])
	battle.units = saved_units
	battle.grid = saved_grid
	battle._effect_terrain = saved_terrain
	battle._obstacle_cells = saved_obstacles

func _check(name: String, actual: Variant, expected: Variant) -> void:
	_report(name, actual == expected, "actual=%s expected=%s" % [str(actual), str(expected)])

func _test_original_weather_damage_branches() -> void:
	# 2026-11-27 整改：旧 WEATHER_BOOST 的 ×2.0 不再参与运行时伤害，
	# 只作为历史证据隔离在 LegacyEvidence.gd。这里同时锁两件事：
	#   1) 历史表内容仍是反编译记录的样子（可追溯）；
	#   2) BattleRules/BattleScene 源码里不再引用旧倍率/双状态字段。
	_check("legacy_boost_fire_table", LegacyEvidence.WEATHER_BOOST[1], [70, 33, 41, 137])
	_check("legacy_boost_storm_table", LegacyEvidence.WEATHER_BOOST[2], [42, 34])
	_check("legacy_boost_overcast_table", LegacyEvidence.WEATHER_BOOST[4], [37, 40])
	_check("legacy_text_overcast_mapping", LegacyEvidence.TEXT_MAPPING[4], [9, 40, 36])
	_check("legacy_overcast_conflict_unresolved",
		String(LegacyEvidence.CONFLICTS[4]["status"]), "unresolved")
	_check("legacy_multiplier_evidence_only",
		LegacyEvidence.legacy_multiplier(70, 1), 2.0)
	var rules_src := FileAccess.get_file_as_string("res://features/battle/BattleRules.gd")
	var scene_src := FileAccess.get_file_as_string("res://features/battle/BattleScene.gd")
	_check("runtime_rules_have_no_legacy_reference",
		rules_src.contains("LegacyEvidence.") or rules_src.contains("weather_skill_multiplier"), false)
	_check("runtime_battle_has_no_dual_weather",
		scene_src.contains("_weather_state") or scene_src.contains("_env_weather"), false)
	# 火箭/枭雄刀的旧烈陽翻倍已下线：无天气与「天候=1」的证据值都不影响运行时。
	var caster := {"atk": 100}
	var target := {"hp": 50, "max_hp": 100}
	_check("a16_fire_arrow_no_wounded_target_bonus", BattleRules.skill_flat_damage(caster, target, 70), 0)
	_check("a16_xiaoxiong_wounded_target_bonus", BattleRules.skill_flat_damage(caster, target, 137), 100)
	_check("a16_xiaoxiong_no_sun_double",
		BattleRules.skill_flat_damage(caster, target, 137), 100)

func _test_rocket_percent_rules() -> void:
	var rng := TksRandom.new()
	var comparison := TksRandom.new()
	rng.reseed(FIXED_SEED)
	comparison.reseed(FIXED_SEED)
	comparison.randi_range(0, 99)
	var target := {"hp": 99, "physical_resist": 25, "status": 0}
	var caster := {"status": 0}
	_check("fixed_effect_guaranteed_damage", BattleRules.resolve_fixed_effect_damage(caster, target, 20, rng), 20)
	_check("fixed_effect_guaranteed_consumes_hit_roll", rng.state_value(), comparison.state_value())
	rng.reseed(FIXED_SEED)
	_check("a04_percent_resistance_rounding", BattleRules.rocket_damage(caster, target, 1005, rng), 3)
	_check("a04_percent_consumes_hit_roll", rng.state_value(), comparison.state_value())
	_check("a04_percent_no_runtime_weather_double", BattleRules.rocket_damage(caster, target, 1005, rng), 3)
	target.hp = 19
	_check("a04_percent_zero_damage", BattleRules.rocket_damage(caster, target, 1005, rng), 0)
	target.hp = 100
	target.physical_resist = -20
	_check("a04_percent_negative_resistance", BattleRules.rocket_damage(caster, target, 1005, rng), 6)
	target.status = 1 << 22
	_check("a04_percent_status_after_resistance", BattleRules.rocket_damage(caster, target, 1005, rng), 12)
	target.status = 0
	target.physical_resist = 25
	_check("a04_fixed_base_resistance", BattleRules.rocket_damage(caster, target, 20, rng), 15)
	caster.status = 1 << 5
	_check("a04_fixed_charge_before_resistance", BattleRules.rocket_damage(caster, target, 20, rng), 20)
	caster.status = (1 << 0) | (1 << 24)
	_check("a04_fixed_statuses_use_original_base", BattleRules.rocket_damage(caster, target, 20, rng), 9)
	_check("a04_percent_ignores_caster_attack_status", BattleRules.rocket_damage(caster, target, 1005, rng), 4)
	caster.status_source_slot = -3
	_check("a04_fixed_source_marker_uses_original_base", BattleRules.rocket_damage(caster, target, 20, rng), 13)
	_check("a04_percent_ignores_source_marker", BattleRules.rocket_damage(caster, target, 1005, rng), 4)
	var raw := PackedByteArray()
	raw.resize(TKSSaveCodec.WARPC_REC)
	TKSSaveCodec.write_i16(raw, TKSSaveCodec.W_PHYSICAL_RESIST * 2, -23)
	var decoded := TKSSaveCodec._warpc_to_character(0, raw)
	_check("a04_native_resistance_signed", int(decoded.physical_resist), -23)
	var block_a := PackedByteArray()
	block_a.resize(TKSSaveCodec.SEG1_SIZE)
	var block_b := PackedByteArray()
	block_b.resize(TKSSaveCodec.SEG2_SIZE)
	var encoded := TKSSaveCodec.from_state({"characters": {"0": decoded}}, block_a, block_b, raw)
	_check("a04_native_resistance_writeback",
		TKSSaveCodec.read_i16(encoded.warpc, TKSSaveCodec.W_PHYSICAL_RESIST * 2), -23)

func _test_five_peaks_rules() -> void:
	var caster := {"hit": 60, "status": 0, "atk_count": 1}
	var target := {"hp": 99, "eva": 40, "physical_resist": 25, "status": 0}
	_check("a05_hit_includes_kon_accuracy", BattleRules.five_peaks_hit_chance(caster, target, 20, 0), 90)
	caster.atk_count = 3
	_check("a05_three_attacks_reduce_melee_hit", BattleRules.five_peaks_hit_chance(caster, target, 20, 0), 77)
	_check("a05_three_attacks_increase_ranged_hit", BattleRules.five_peaks_hit_chance(caster, target, 20, 5), 95)
	caster.atk_count = 1
	caster.status = (1 << 2) | (1 << 7) | (1 << 25)
	target.status = (1 << 3) | (1 << 8) | (1 << 25)
	_check("a05_hit_status_order", BattleRules.five_peaks_hit_chance(caster, target, 20, 0), 84)
	caster.status = 0
	target.status = 0
	caster.hit = 999
	var rng := TksRandom.new()
	rng.reseed(FIXED_SEED)
	var damage := BattleRules.five_peaks_damage(caster, target, 20, 0, rng)
	_check("a05_current_hp_resistance", damage, 149)
	target.hp = 31
	target.physical_resist = -20
	target.status = 1 << 22
	_check("a05_negative_resistance_then_burn", BattleRules.five_peaks_damage(caster, target, 20, 0, rng), 148)

func _test_five_peaks_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_rng_snap := battle._rng.snapshot()
	var shape := GameData.skill_kon_shape(0, 113)
	_check("a05_real_kon_51_damage", int(shape.get("hp_damage", 0)), 1200)
	caster.hit = 999
	target.hp = 99
	target.max_hp = 200
	target.def = 9999
	target.physical_resist = 75
	target.status = 0
	target.alive = true
	var skill := {"id": 113, "name": "连破五岳", "shape": shape, "status": 0, "atk_type": 0}
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a05_battle_percent_ignores_defense", int(target.hp), 49)
	# Select a seed that would trigger the old pre-damage 50% reflection.
	var seed_value := 0
	var sample := TksRandom.new()
	for candidate in range(1, 1000):
		sample.reseed(candidate)
		if sample.randi_range(0, 99) <= 95 and sample.randi_range(1, 100) <= 50:
			seed_value = candidate
			break
	_check("a05_reflection_fixture_seed", seed_value > 0, true)
	target.character = {"passives": [310], "skills": []}
	target.hp = 99
	target.alive = true
	var caster_hp := int(caster.hp)
	battle._rng.reseed(seed_value)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a05_physical_skill_damages_reflector", int(target.hp), 49)
	_check("a05_physical_skill_does_not_reflect", int(caster.hp), caster_hp)
	target.hp = 99
	skill = {"id": 70, "name": "火箭", "shape": GameData.skill_kon_shape(6, 70), "status": 0, "atk_type": 0}
	battle._rng.reseed(seed_value)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_physical_skill_damages_reflector", int(target.hp), 98)
	_check("a04_physical_skill_does_not_reflect", int(caster.hp), caster_hp)
	battle._rng.restore(saved_rng_snap)
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)

func _test_physical_percentage_rules() -> void:
	var caster := {"hit": 999, "status": 0, "atk_count": 1}
	var target := {"hp": 99, "max_hp": 9999, "eva": 0, "def": 9999,
		"physical_resist": 25, "status": 0}
	var rng := TksRandom.new()
	var oracle := TksRandom.new()
	for entry in [[1020, 15], [1050, 37], [1200, 149]]:
		rng.reseed(FIXED_SEED)
		oracle.reseed(FIXED_SEED)
		oracle.randi_range(0, 99)
		_check("percent_hp_%d_current_hp_resistance" % entry[0],
			BattleRules.physical_percentage_damage(caster, target, entry[0], 20, 0, rng), entry[1])
		_check("percent_hp_%d_no_defense_roll" % entry[0], rng.state_value(), oracle.state_value())
	target.hp = 1
	_check("percent_hp_rounds_down_to_zero",
		BattleRules.physical_percentage_damage(caster, target, 1050, 20, 0, rng), 0)
	target.hp = 31
	target.physical_resist = -20
	target.status = 1 << 22
	_check("percent_hp_signed_resistance_then_burn",
		BattleRules.physical_percentage_damage(caster, target, 1050, 20, 0, rng), 36)
	caster.hit = 0
	caster.atk_count = 1
	target.eva = 999
	var miss_seed := 0
	var glance_seed := 0
	for candidate in range(1, 1000):
		oracle.reseed(candidate)
		if oracle.randi_range(0, 99) <= 10:
			continue
		if oracle.randi_range(0, 99) < 35:
			glance_seed = candidate
		else:
			miss_seed = candidate
		if miss_seed > 0 and glance_seed > 0:
			break
	_check("percent_hp_secondary_roll_seeds", miss_seed > 0 and glance_seed > 0, true)
	rng.reseed(miss_seed)
	_check("percent_hp_two_failed_rolls_miss",
		BattleRules.physical_percentage_damage(caster, target, 1050, 0, 0, rng), -1)
	rng.reseed(glance_seed)
	oracle.reseed(glance_seed)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 99)
	_check("percent_hp_secondary_hit_keeps_percentage",
		BattleRules.physical_percentage_damage(caster, target, 1050, 0, 0, rng), 36)
	_check("percent_hp_secondary_hit_no_defense_roll", rng.state_value(), oracle.state_value())

func _test_physical_percentage_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_rng := battle._rng.snapshot()
	caster.hit = 999
	target.max_hp = 20000
	target.def = 9999
	target.eva = 0
	target.physical_resist = 50
	target.magic_def = 100
	target.character = {"passives": [310], "skills": []}
	target.status_resistances = []
	target.immunity = 0
	var caster_hp := int(caster.hp)
	for entry in [[63, 1020, 10469], [115, 1050, 8724]]:
		var shape := GameData.skill_kon_shape(0, entry[0])
		_check("percent_hp_skill_%d_original_record" % entry[0],
			int(shape.get("hp_damage", 0)), entry[1])
		target.hp = 11632
		target.alive = true
		target.status = 0
		target.erase("status_slots")
		target.status_turns = {}
		battle._rng.reseed(FIXED_SEED)
		var skill := {"id": entry[0], "name": GameData.skill_name(entry[0]),
			"shape": shape, "status": 0, "atk_type": 0}
		battle._resolve_skill_effects(caster, target, skill, {}, [])
		_check("percent_hp_skill_%d_uses_original_transaction" % entry[0], int(target.hp), entry[2])
		_check("percent_hp_skill_%d_does_not_reflect" % entry[0], int(caster.hp), caster_hp)
	battle._rng.restore(saved_rng)
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)

func _test_combo_rules() -> void:
	var caster := {"atk": 100, "hit": 999, "status": 0, "atk_count": 1}
	var target := {"def": 0, "eva": 0, "physical_resist": 25, "status": 0}
	var rng := TksRandom.new()
	rng.reseed(FIXED_SEED)
	_check("a06_base_attack_plus_sixty_and_resistance", BattleRules.combo_damage(caster, target, 50, 1, rng), 120)
	caster.status = (1 << 5) | (1 << 0) | (1 << 24)
	target.status = 1 << 22
	_check("a06_status_before_ten_resistance_before_burn", BattleRules.combo_damage(caster, target, 50, 1, rng), 208)
	caster.hit = -999
	caster.status = 0
	target.status = 0
	var sample := TksRandom.new()
	var miss_seed := 0
	var glance_seed := 0
	var expected_glance := 0
	for candidate in range(1, 1000):
		sample.reseed(candidate)
		if sample.randi_range(0, 99) <= 10:
			continue
		var second := sample.randi_range(0, 99)
		if second >= 35 and miss_seed == 0:
			miss_seed = candidate
		elif second < 35 and glance_seed == 0:
			glance_seed = candidate
			expected_glance = maxi(1, sample.randi_range(0, 59))
		if miss_seed > 0 and glance_seed > 0:
			break
	_check("a06_hit_fixture_seeds", miss_seed > 0 and glance_seed > 0, true)
	rng.reseed(miss_seed)
	_check("a06_two_failed_rolls_miss", BattleRules.combo_damage(caster, target, 50, 1, rng), -1)
	rng.reseed(glance_seed)
	_check("a06_second_roll_glancing_damage", BattleRules.combo_damage(caster, target, 50, 1, rng), expected_glance)
	caster.hit = 999
	target.def = 100
	target.defending = true
	target.status = (1 << 6) | (1 << 1) | (1 << 24)
	sample.reseed(FIXED_SEED)
	_check("a06_defense_fixture_normal_hit", sample.randi_range(0, 99) <= 95, true)
	# power=120; defense=100+60+30-30-15=145: low=25, high=35.
	var expected_defense_damage := 25 + sample.randi_range(0, 10)
	rng.reseed(FIXED_SEED)
	_check("a06_defense_status_and_integer_range", BattleRules.combo_damage(caster, target, 50, 1, rng), expected_defense_damage)
	caster.status_source_slot = -3
	target.def = 0
	target.defending = false
	target.status = 0
	rng.reseed(FIXED_SEED)
	_check("a06_source_marker_before_flat_bonus", BattleRules.combo_damage(caster, target, 50, 1, rng), 154)

func _test_back_attack_rules() -> void:
	var caster := {"atk": 20, "hit": 999, "status": 0, "atk_count": 1, "facing": 1}
	var target := {"def": 18, "eva": 0, "physical_resist": 0, "status": 0, "facing": 3}
	_check("a06_front_facing_has_no_back_attack_bonus",
		BattleRules.skill_attack_power_bonus(caster, target, 49), 0)
	target.facing = 1
	_check("a06_same_facing_back_attack_bonus",
		BattleRules.skill_attack_power_bonus(caster, target, 49), 100)
	_check("a06_back_attack_is_not_final_damage",
		BattleRules.skill_flat_damage(caster, target, 49), 0)

	var seed_value := 0
	var sample := TksRandom.new()
	for candidate in range(1, 1000):
		sample.reseed(candidate)
		if sample.randi_range(0, 99) <= 95:
			seed_value = candidate
			break
	_check("a06_back_attack_fixture_seed", seed_value > 0, true)
	sample.reseed(seed_value)
	sample.randi_range(0, 99)
	var expected_damage := 92 + sample.randi_range(0, 10)
	var rng := TksRandom.new()
	rng.reseed(seed_value)
	var actual_damage := BattleRules.roll_damage(caster, target,
		1.55 + float(caster["atk"]) / 600.0, rng, 0, 4, 0, 1,
		BattleRules.skill_attack_power_bonus(caster, target, 49))
	_check("a06_back_attack_bonus_precedes_physical_defense", actual_damage, expected_damage)

	var upgraded_caster := caster.duplicate()
	upgraded_caster["atk"] = 27
	target["facing"] = 3
	rng.reseed(seed_value)
	var front_damage := BattleRules.roll_damage(upgraded_caster, target,
		1.55 + float(upgraded_caster["atk"]) / 600.0, rng, 0, 4, 0, 1,
		BattleRules.skill_attack_power_bonus(upgraded_caster, target, 49))
	_check("a06_front_rogue_skill_does_not_one_shot_first_save", front_damage < 55, true)

func _test_normal_attack_does_not_apply_command_skill_bonus() -> void:
	var attack_fixture := BattleScene.new()
	var rogue_record := GameData.warpc(111)
	var rogue_stats := BattleRules.scaled_enemy_stats(rogue_record, 1, 3)
	var attacker := {
		"id": 76, "warpc_id": 111, "atk": rogue_stats.atk, "hit": 999,
		"atk_count": rogue_stats.atk_count, "status": 0, "facing": 1,
	}
	var target := {
		"hp": 55, "def": 0, "eva": 0, "physical_resist": 0, "status": 0,
		"defending": false, "facing": 1,
	}
	var basic_shape := BattleRules.basic_attack_shape(attacker)
	_check("a06_first_area_rogue_attack_profile",
		[int(rogue_record.atk_base), int(rogue_stats.atk), int(rogue_stats.atk_count),
		BattleRules.basic_attack_kon_index(attacker), int(basic_shape.hp_damage)],
		[15, 20, 1, 456, -1])
	var seed_value := 0
	for candidate in range(1, 1000):
		attack_fixture._rng.reseed(candidate)
		if attack_fixture._rng.randi_range(0, 99) <= 95:
			seed_value = candidate
			break
	attack_fixture._rng.reseed(seed_value)
	var damage := attack_fixture._roll_attack_damage(attacker, target)
	_check("a06_normal_attack_does_not_apply_back_skill_bonus",
		seed_value > 0 and damage >= 0 and damage <= int(rogue_stats.atk)
			and damage < int(target.hp), true)
	attack_fixture.free()

func _test_treasure_marker_source() -> void:
	var overlay := BattleBoardOverlay.new()
	overlay.update_markers([], [], [Vector2i(12, 13)], true)
	_check("intuition_marks_only_supplied_treasure_cells",
		overlay._treasures, [BattleBoardOverlay.cell_to_px(12, 13) + Vector2(0, -28)])
	overlay.free()

func _test_treasure_skill(battle: BattleScene) -> void:
	var test_rng := TksRandom.new()
	var roll_seeds := {}
	for candidate in range(1, 1000):
		test_rng.reseed(candidate)
		var roll := test_rng.randi_range(0, 999)
		if roll <= 49 and not roll_seeds.has("rare"):
			roll_seeds["rare"] = candidate
		elif roll >= 50 and roll <= 199 and not roll_seeds.has("medium"):
			roll_seeds["medium"] = candidate
		elif roll >= 200 and not roll_seeds.has("common"):
			roll_seeds["common"] = candidate
		if roll_seeds.size() == 3:
			break
	_check("treasure_skill_has_all_probability_fixtures", roll_seeds.size(), 3)

	var caster: Dictionary = battle.allies[0]
	var saved_rng: TksRandom = battle._rng
	var saved_drops := battle._rewards.drop_queue.duplicate(true)
	var saved_personal_exp := battle._rewards.personal_exp.duplicate(true)
	var saved_personal_jp := battle._rewards.personal_jp.duplicate(true)
	var saved_log := battle._battle_log.duplicate()
	var item_ids := [8037, 8038, 8039]
	var saved_item_counts: Array[int] = []
	for item_id in item_ids:
		saved_item_counts.append(GameState.item_count(item_id))

	for fixture in [
			{"tier": "rare", "drop_index": 2, "roll_seed": int(roll_seeds.get("rare", 0))},
			{"tier": "medium", "drop_index": 1, "roll_seed": int(roll_seeds.get("medium", 0))},
			{"tier": "common", "drop_index": 0, "roll_seed": int(roll_seeds.get("common", 0))},
	]:
		var drops := item_ids.duplicate()
		var target := {"drops": drops}
		battle._rng = TksRandom.new()
		battle._rng.reseed(int(fixture["roll_seed"]))
		await battle._treasure_dig(caster, target)
		var expected_drops := item_ids.duplicate()
		expected_drops[int(fixture["drop_index"])] = 0
		_check("treasure_skill_%s_uses_target_tier" % String(fixture["tier"]),
			drops, expected_drops)
		_check("treasure_skill_%s_awards_one_item" % String(fixture["tier"]),
			GameState.item_count(item_ids[int(fixture["drop_index"])]),
			saved_item_counts[int(fixture["drop_index"])] + 1)
		for item_index in item_ids.size():
			GameState.add_item(item_ids[item_index],
				saved_item_counts[item_index] - GameState.item_count(item_ids[item_index]))

	battle._rng = TksRandom.new()
	battle._rng.reseed(int(roll_seeds.get("common", 1)))
	var empty_target := {"drops": [0, 0, 0]}
	await battle._treasure_dig(caster, empty_target)
	_check("treasure_skill_empty_target_has_no_fallback_item",
		[item_ids.map(func(item_id: int) -> int: return GameState.item_count(item_id)),
		empty_target["drops"]], [saved_item_counts, [0, 0, 0]])

	battle._rng = saved_rng
	battle._rewards.drop_queue = saved_drops
	battle._rewards.personal_exp = saved_personal_exp
	battle._rewards.personal_jp = saved_personal_jp
	battle._battle_log = saved_log

func _test_battle_treasure_skills(battle: BattleScene) -> void:
	var previous_count := OS.get_environment("SANGUO_BATTLE_COUNT")
	OS.set_environment("SANGUO_BATTLE_COUNT", "4")
	battle._cleanup()
	battle._rng.reseed(FIXED_SEED)
	if not battle._setup_battle(1):
		_report("battle_treasure_fixture", false, "cannot set up battle 1")
	else:
		var item_id := 8039
		var item_count_before := GameState.item_count(item_id)
		_check("move_treasure_skill_maps_to_passive",
			String(GameData.skill_passive_effect(336).get("kind", "")), "search_treasure")
		var map_treasure_index := -1
		for treasure_index in battle._treasure_cells.size():
			if int(battle._treasure_cells[treasure_index].get("item_id", 0)) == 8039:
				map_treasure_index = treasure_index
				break
		_check("battle_initializes_map_treasure", map_treasure_index >= 0, true)
		if map_treasure_index >= 0:
			var treasure: Dictionary = battle._treasure_cells[map_treasure_index]
			var cell: Vector2i = treasure["cell"]
			_check("battle_treasure_uses_wardata_region",
				int(battle.grid[cell.y * 32 + cell.x]), 4)
			_check("battle_treasure_uses_quantity_minimum",
				int(treasure.get("count", 0)), 1)
			var saved_battle_data: Dictionary = battle.battle_data
			battle.battle_data = saved_battle_data.duplicate(true)
			battle.battle_data["trea_sub"] = [item_id]
			battle.battle_data["trea_quant"] = [2, 4]
			battle.battle_data["trap_xy"] = [-4, 0]
			battle.battle_data["trap_type"] = []
			battle._rng.reseed(FIXED_SEED)
			battle._initialize_battle_treasures()
			var ranged_count := int(battle._treasure_cells[0].get("count", 0)) \
				if not battle._treasure_cells.is_empty() else 0
			_check("battle_treasure_uses_inclusive_quantity_range",
				ranged_count in [2, 3, 4], true)
			battle.battle_data = saved_battle_data
			battle._rng.reseed(FIXED_SEED)
			battle._initialize_battle_treasures()
			treasure = battle._treasure_cells[0]
			cell = treasure["cell"]
			await battle._special_skill(battle.allies[0], battle.allies[0], 240)
			_check("intuition_reveals_initialized_treasure",
				battle.overlay._treasures,
				[BattleBoardOverlay.cell_to_px(cell.x, cell.y) + Vector2(0, -28)])

			var mover: Dictionary = battle.allies[0]
			var path: Array[Vector2i] = [mover["cell"], cell]
			var character: Dictionary = mover["character"]
			character["passives"] = []
			character["skill_slots"] = [-1, -1, -1, -1, -1, -1]
			character.erase("reaction_skill")
			await battle._settle_movement(mover, path, 1, false)
			_check("move_treasure_does_not_trigger_without_skill",
				[battle._treasure_cells.size(), GameState.item_count(item_id)],
				[1, item_count_before])

			character["passives"] = [336, 321]
			character["skill_slots"] = [-1, -1, -1, -1, 336, 321]
			await battle._settle_movement(mover, path, 1, false)
			_check("move_treasure_skill_collects_path_item",
				[battle._treasure_cells.size(), GameState.item_count(item_id)],
				[0, item_count_before + int(treasure.get("count", 0))])
			_check("exploration_skill_rewards_treasure_pickup",
				int(battle._rewards.personal_exp.get(int(mover["id"]), 0)), 50)
			_check("intuition_marker_clears_after_pickup", battle.overlay._treasures, [])
		GameState.add_item(item_id, item_count_before - GameState.item_count(item_id))
	battle._cleanup()
	OS.set_environment("SANGUO_BATTLE_COUNT", previous_count)
	battle._rng.reseed(FIXED_SEED)
	if not battle._setup_battle(101):
		_report("battle_treasure_restore_fixture", false, "cannot restore battle 101")
	else:
		_test_random_battlefield_effects(battle)
		await _test_battlefield_effect_limits(battle)

func _test_random_battlefield_effects(battle: BattleScene) -> void:
	var saved_traps := battle._trap_cells.duplicate(true)
	var saved_treasures := battle._treasure_cells.duplicate(true)
	var saved_rng := battle._battlefield_rng.snapshot()
	var fixed_traps: Array = []
	for trap: Dictionary in saved_traps:
		if String(trap.get("source", "fixed")) == "fixed":
			fixed_traps.append(trap)
	var fixed_treasures: Array = []
	for treasure: Dictionary in saved_treasures:
		if String(treasure.get("source", "fixed")) == "fixed":
			fixed_treasures.append(treasure)
	_check("battle_initializes_fixed_trap", not fixed_traps.is_empty(), true)
	if not fixed_traps.is_empty():
		_check("fixed_trap_preserves_wardata_kind",
			int(fixed_traps[0].get("kind", 0)) in range(1, 7), true)
	battle._trap_cells.clear()
	for trap: Dictionary in fixed_traps:
		battle._trap_cells.append(trap.duplicate(true))
	battle._treasure_cells.clear()
	for treasure: Dictionary in fixed_treasures:
		battle._treasure_cells.append(treasure.duplicate(true))
	var candidate_count := battle._random_battle_effect_candidates().size()
	var max_random_count := maxi(1, int(floor(float(candidate_count) * 10.0 / 100.0)))
	var both_spawned := false
	var spawned_trap: Dictionary = {}
	var spawned_treasure: Dictionary = {}
	var counts_in_range := true
	var counts_are_positive := true
	var cells_are_valid := true
	var effect_types_are_exclusive := true
	var saw_damage_trap := false
	var saw_status_trap := false
	var saw_item_treasure := false
	var saw_buff_treasure := false
	for seed_value in range(1, 1001):
		battle._trap_cells.clear()
		for trap: Dictionary in fixed_traps:
			battle._trap_cells.append(trap.duplicate(true))
		battle._treasure_cells.clear()
		for treasure: Dictionary in fixed_treasures:
			battle._treasure_cells.append(treasure.duplicate(true))
		battle._battlefield_rng.reseed(seed_value)
		battle._initialize_random_battle_effects()
		var random_trap_count := 0
		var random_treasure_count := 0
		var seen_cells: Dictionary = {}
		for trap: Dictionary in battle._trap_cells:
			if String(trap.get("source", "")) != "random":
				continue
			random_trap_count += 1
			var trap_cell: Vector2i = trap["cell"]
			if seen_cells.has(trap_cell) or not battle._cell_walkable(trap_cell) \
					or battle._cell_occupied(trap_cell):
				cells_are_valid = false
			seen_cells[trap_cell] = true
			var trap_effect_type := String(trap.get("effect_type", ""))
			if trap_effect_type == "damage":
				saw_damage_trap = true
				if trap.has("status_bit"):
					effect_types_are_exclusive = false
			elif trap_effect_type == "status":
				saw_status_trap = true
				if not trap.has("status_bit"):
					effect_types_are_exclusive = false
			else:
				effect_types_are_exclusive = false
		for treasure: Dictionary in battle._treasure_cells:
			if String(treasure.get("source", "")) != "random":
				continue
			random_treasure_count += 1
			var treasure_cell: Vector2i = treasure["cell"]
			if seen_cells.has(treasure_cell) or not battle._cell_walkable(treasure_cell) \
					or battle._cell_occupied(treasure_cell):
				cells_are_valid = false
			seen_cells[treasure_cell] = true
			var reward_type := String(treasure.get("reward_type", ""))
			if reward_type == "item":
				saw_item_treasure = true
				if not treasure.has("item_id") or treasure.has("buff_bit"):
					effect_types_are_exclusive = false
			elif reward_type == "buff":
				saw_buff_treasure = true
				if not treasure.has("buff_bit") or treasure.has("item_id"):
					effect_types_are_exclusive = false
			else:
				effect_types_are_exclusive = false
		if random_trap_count > max_random_count \
				or random_treasure_count > max_random_count:
			counts_in_range = false
		if random_trap_count < 1 or random_treasure_count < 1:
			counts_are_positive = false
		if random_trap_count > 0 and random_treasure_count > 0:
			both_spawned = true
			if spawned_trap.is_empty():
				for trap: Dictionary in battle._trap_cells:
					if String(trap.get("source", "")) == "random":
						spawned_trap = trap
						break
			if spawned_treasure.is_empty():
				for treasure: Dictionary in battle._treasure_cells:
					if String(treasure.get("source", "")) == "random":
						spawned_treasure = treasure
						break
	_check("random_battle_effect_counts_within_10_percent",
		counts_in_range, true)
	_check("random_battle_effect_counts_at_least_one_percent",
		counts_are_positive, true)
	_check("random_battle_can_spawn_trap_and_treasure", both_spawned, true)
	_check("random_battle_effect_cells_are_valid", cells_are_valid, true)
	_check("random_battle_effect_types_are_exclusive",
		effect_types_are_exclusive, true)
	_check("random_battle_has_damage_and_status_traps",
		saw_damage_trap and saw_status_trap, true)
	_check("random_battle_has_item_and_buff_treasures",
		saw_item_treasure and saw_buff_treasure, true)
	if both_spawned:
		var trap_cell: Vector2i = spawned_trap["cell"]
		var treasure_cell: Vector2i = spawned_treasure["cell"]
		_check("random_battle_effect_cells_are_distinct",
			trap_cell != treasure_cell, true)
		if String(spawned_trap.get("effect_type", "")) == "damage":
			_check("random_battle_damage_trap_uses_safe_base_kind",
				int(spawned_trap["kind"]) in [1, 2, 3], true)
			_check("random_battle_damage_trap_skill_matches_kind",
				int(spawned_trap["skill_id"]), int(spawned_trap["kind"]) + 3)
		else:
			_check("random_battle_status_trap_uses_supported_status",
				int(spawned_trap.get("status_bit", -1)) in [20, 22, 27], true)
		if String(spawned_treasure.get("reward_type", "")) == "item":
			_check("random_battle_treasure_uses_existing_item",
				not GameData.item(int(spawned_treasure["item_id"])).is_empty(), true)
		else:
			_check("random_battle_treasure_uses_supported_buff",
				int(spawned_treasure.get("buff_bit", -1)) in [5, 6, 7, 8, 9, 12], true)
	battle._trap_cells = saved_traps
	battle._treasure_cells = saved_treasures
	battle._battlefield_rng.restore(saved_rng)

func _test_battlefield_effect_limits(battle: BattleScene) -> void:
	var node := Node2D.new()
	battle.add_child(node)
	var unit := {
		"id": 999,
		"name": "battlefield_test",
		"alive": true,
		"ally": true,
		"battle_faction": 100,
		"hp": 1000,
		"max_hp": 1000,
		"mp": 100,
		"max_mp": 100,
		"cell": Vector2i(5, 5),
		"status": 0,
		"status_turns": {},
		"status_slots": [],
		"status_resistances": [],
		"immunity": 0,
		"character": {
			"passives": [336],
			"skill_slots": [-1, -1, -1, -1, 336, -1],
		},
		"battle_record": {},
		"node": node,
		"sprite": null,
	}
	var saved_traps := battle._trap_cells.duplicate(true)
	var saved_treasures := battle._treasure_cells.duplicate(true)
	var saved_drop_queue := battle._rewards.drop_queue.duplicate(true)
	var saved_drop_lines := battle._rewards.drop_lines.duplicate()
	var item_id := 101
	var item_count_before := GameState.item_count(item_id)

	battle._trap_cells.clear()
	battle._treasure_cells.clear()
	battle._rewards.drop_queue.clear()
	battle._rewards.drop_lines.clear()
	unit["battlefield_trap_triggers"] = 0
	unit["status"] = 0
	unit["status_turns"] = {}
	unit["status_slots"] = []
	battle._trap_cells.append({
		"cell": unit["cell"],
		"kind": 0,
		"skill_id": -1,
		"neutral": true,
		"effect_type": "status",
		"status_bit": 20,
	})
	await battle._check_trap(unit, unit["cell"], false)
	_check("status_trap_applies_debuff",
		BattleRules.has_status(unit, 20) and int(unit["hp"]) == 1000, true)

	unit["status"] = 0
	unit["status_turns"] = {}
	unit["status_slots"] = []
	unit["hp"] = 1000
	unit["battlefield_trap_triggers"] = 0
	battle._trap_cells.clear()
	for _index in 4:
		battle._trap_cells.append({
			"cell": unit["cell"],
			"kind": 1,
			"skill_id": 4,
			"neutral": true,
			"effect_type": "damage",
		})
		await battle._check_trap(unit, unit["cell"], false)
	_check("trap_trigger_limit_is_three",
		[int(unit.get("battlefield_trap_triggers", 0)), battle._trap_cells.size(),
		int(unit["hp"])], [3, 1, 910])

	unit["battlefield_treasure_triggers"] = 0
	battle._treasure_cells.clear()
	for _index in 4:
		battle._treasure_cells.append({
			"cell": unit["cell"],
			"item_id": item_id,
			"count": 1,
			"reward_type": "item",
		})
	for _index in 4:
		battle._collect_battle_treasure(unit, unit["cell"])
	_check("treasure_trigger_limit_is_three",
		[int(unit.get("battlefield_treasure_triggers", 0)),
		battle._treasure_cells.size(), GameState.item_count(item_id)],
		[3, 1, item_count_before + 3])

	unit["status"] = 0
	unit["status_turns"] = {}
	unit["status_slots"] = []
	unit["battlefield_treasure_triggers"] = 0
	battle._treasure_cells.clear()
	battle._treasure_cells.append({
		"cell": unit["cell"],
		"reward_type": "buff",
		"buff_bit": 7,
	})
	battle._collect_battle_treasure(unit, unit["cell"])
	_check("treasure_buff_is_separate_from_item",
		[BattleRules.has_status(unit, 7), GameState.item_count(item_id)],
		[true, item_count_before + 3])

	GameState.add_item(item_id, item_count_before - GameState.item_count(item_id))
	battle._rewards.drop_queue = saved_drop_queue
	battle._rewards.drop_lines = saved_drop_lines
	battle._trap_cells = saved_traps
	battle._treasure_cells = saved_treasures
	node.queue_free()

func _test_dragon_charge_rules() -> void:
	var caster := {"atk": 100, "status": 0}
	var target := {"physical_resist": 25, "status": 0}
	var rng := TksRandom.new()
	var sample := TksRandom.new()
	rng.reseed(FIXED_SEED)
	sample.reseed(FIXED_SEED)
	sample.randi_range(0, 99)
	_check("a07_attack_plus_130_resistance", BattleRules.dragon_charge_damage(caster, target, rng), 173)
	_check("a07_consumes_one_hit_roll", rng.state_value(), sample.state_value())
	caster.status = (1 << 5) | (1 << 24)
	target.status = 1 << 22
	_check("a07_status_resistance_burn_order", BattleRules.dragon_charge_damage(caster, target, rng), 398)
	caster.atk = 0
	caster.status = 0
	target.physical_resist = -20
	target.status = 0
	_check("a07_zero_attack_negative_resistance", BattleRules.dragon_charge_damage(caster, target, rng), 156)
	caster.status_source_slot = -3
	_check("a07_source_marker_before_resistance", BattleRules.dragon_charge_damage(caster, target, rng), 202)

func _test_dragon_charge_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var neighbor: Dictionary = battle.enemies[1]
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_neighbor := neighbor.duplicate(true)
	var saved_units := battle.units.duplicate()
	var saved_rng_snap := battle._rng.snapshot()
	var saved_neighbor_terrain: int = battle._effect_terrain[5 * 32 + 6]
	battle._effect_terrain[5 * 32 + 6] = 0
	var shape := GameData.skill_kon_shape(0, 112)
	_check("a07_real_kon_damage_and_flags", [int(shape.get("hp_damage", 0)), int(shape.get("exec_flags", -1)), int(shape.get("aoe_radius", -1))], [2130, 0, 1])
	caster.atk = 100
	caster.status = 0
	target.cell = Vector2i(5, 5)
	neighbor.cell = Vector2i(6, 5)
	for unit in [target, neighbor]:
		unit.hp = 1000
		unit.max_hp = 1000
		unit.def = 9999
		unit.eva = 9999
		unit.physical_resist = 25
		unit.status = 0
		unit.alive = true
		unit.character = {"passives": [310], "skills": []}
		unit.next_time = 20
	battle.units = [caster, target, neighbor]
	var caster_hp := int(caster.hp)
	var skill := {"id": 112, "name": "龙奔百里", "shape": shape, "status": 0, "atk_type": 0}
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a07_area_ignores_defense_evasion", [int(target.hp), int(neighbor.hp)], [827, 827])
	_check("a07_no_spell_reflection", int(caster.hp), caster_hp)
	_check("a07_damaged_targets_delayed", [int(target.next_time), int(neighbor.next_time)], [280 - int(target.spd), 280 - int(neighbor.spd)])
	target.physical_resist = 100
	target.next_time = 20
	neighbor.hp = 1
	neighbor.next_time = 30
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a07_zero_damage_not_delayed", int(target.next_time), 20)
	_check("a07_dead_target_not_delayed", [bool(neighbor.alive), int(neighbor.next_time)], [false, 30])
	battle.units = saved_units
	battle._rng.restore(saved_rng_snap)
	battle._effect_terrain[5 * 32 + 6] = saved_neighbor_terrain
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)
	neighbor.clear()
	neighbor.merge(saved_neighbor, true)

func _test_rainbow_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_rng_snap := battle._rng.snapshot()
	for character_id in [0, 36, 141, 142]:
		for index in 6:
			var shape := GameData.skill_kon_shape(character_id, 101 + index)
			_check("b04_original_record_%d_%d" % [character_id, index],
				[int(shape.get("hp_damage", 0)), int(shape.get("accuracy", -1)), int(shape.get("exec_flags", -1))],
				[-1, (index + 1) * 10 if index < 5 else 0, 4 if index < 5 else 0])
	_check("b04_weapon_301_attack", int(GameData.item(301).get("atk", 0)), 14)
	_check("b04_weapon_301_cached_index", int(GameData.item_at_index(153).get("item_id", -1)), 301)
	caster.atk = 100
	caster.hit = 999
	caster.atk_count = 1
	caster.status = 0
	caster.status_source_slot = -1
	caster.character.equipment = [301, -1, -1, -1]
	target.max_hp = 10000
	target.def = 0
	target.eva = 0
	target.defending = false
	target.physical_resist = 0
	target.status = 0
	target.alive = true
	target.character = {"passives": [310], "skills": []}
	var caster_hp := int(caster.hp)
	for index in 6:
		var shape := GameData.skill_kon_shape(0, 101 + index)
		var skill := {"id": 101 + index, "name": "飞虹", "shape": shape, "status": 0, "atk_type": 0}
		target.hp = 10000
		battle._rng.reseed(FIXED_SEED)
		battle._resolve_skill_effects(caster, target, skill, {}, [])
		_check("b04_real_skill_damage_%d" % index, 10000 - int(target.hp), [114, 156, 198, 240, 282, 224][index])
		_check("b04_physical_skill_no_reflection_%d" % index, int(caster.hp), caster_hp)
	var skill := {"id": 101, "name": "赤血", "shape": GameData.skill_kon_shape(0, 101), "status": 0, "atk_type": 0}
	caster.status = (1 << 5) | (1 << 0) | (1 << 24)
	caster.status_source_slot = -3
	target.hp = 10000
	target.physical_resist = 25
	target.status = 1 << 22
	battle._rng.reseed(FIXED_SEED)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_power_status_resistance_burn_order", 10000 - int(target.hp), 198)
	caster.status = 0
	caster.status_source_slot = -1
	target.status = 0
	target.physical_resist = 0
	caster.character = {}
	caster.battle_record = {"equip_idx0": 153}
	target.hp = 10000
	battle._rng.reseed(FIXED_SEED)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_enemy_weapon_uses_cached_index", 10000 - int(target.hp), 114)
	caster.battle_record.equip_idx0 = -1
	target.hp = 10000
	battle._rng.reseed(FIXED_SEED)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_unarmed_first_form_keeps_character_attack", 10000 - int(target.hp), 100)
	skill = {"id": 106, "name": "紫破", "shape": GameData.skill_kon_shape(0, 106), "status": 0, "atk_type": 0}
	target.hp = 10000
	target.status = 1 << 26
	battle._rng.reseed(FIXED_SEED)
	var zero_rng_state := battle._rng.state_value()
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_unarmed_last_form_zero_damage", int(target.hp), 10000)
	_check("b04_zero_power_skips_hit_roll", battle._rng.state_value(), zero_rng_state)
	_check("b04_zero_power_keeps_sleep", BattleRules.has_status(target, 26), true)
	target.status = 0
	caster.battle_record.equip_idx0 = 153
	caster.hit = -999
	target.def = 9999
	target.eva = 9999
	var oracle := TksRandom.new()
	oracle.reseed(FIXED_SEED)
	oracle.randi_range(0, 99)
	battle._rng.reseed(FIXED_SEED)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_last_form_ignores_evasion_and_defense", 10000 - int(target.hp), 224)
	_check("b04_last_form_only_one_hit_roll", battle._rng.state_value(), oracle.state_value())
	caster.hit = 40
	target.def = 0
	target.eva = 50
	skill = {"id": 101, "name": "赤血", "shape": GameData.skill_kon_shape(0, 101), "status": 0, "atk_type": 0}
	var boundary_seed := -1
	for candidate in 20000:
		oracle.reseed(candidate)
		if oracle.randi_range(0, 99) == 50 and oracle.randi_range(0, 99) >= 35:
			boundary_seed = candidate
			break
	_check("b04_hit_boundary_fixture", boundary_seed >= 0, true)
	target.hp = 10000
	battle._rng.reseed(boundary_seed)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_accuracy_included_in_hit_threshold", 10000 - int(target.hp), 114)
	skill.shape = skill.shape.duplicate()
	skill.shape.accuracy = 0
	target.hp = 10000
	battle._rng.reseed(boundary_seed)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_without_accuracy_same_roll_misses", int(target.hp), 10000)
	oracle.reseed(boundary_seed)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 99)
	_check("b04_miss_consumes_two_rolls", battle._rng.state_value(), oracle.state_value())
	skill.shape.accuracy = 10
	caster.hit = 999
	target.eva = 0
	target.def = 100
	target.defending = true
	target.status = (1 << 6) | (1 << 1) | (1 << 24)
	target.hp = 10000
	oracle.reseed(FIXED_SEED)
	_check("b04_normal_hit_fixture", oracle.randi_range(0, 99) <= 95, true)
	# power114, defense145: low23, high32.
	var normal_damage := 23 + oracle.randi_range(0, 9)
	battle._rng.reseed(FIXED_SEED)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_defense_status_integer_range", 10000 - int(target.hp), normal_damage)
	_check("b04_normal_hit_rng", battle._rng.state_value(), oracle.state_value())
	caster.hit = -999
	var glance_seed := -1
	var glance_damage := 0
	for candidate in 1000:
		oracle.reseed(candidate)
		if oracle.randi_range(0, 99) > 10 and oracle.randi_range(0, 99) < 35:
			glance_seed = candidate
			glance_damage = maxi(1, oracle.randi_range(0, 10))
			break
	_check("b04_glancing_fixture", glance_seed >= 0, true)
	target.hp = 10000
	battle._rng.reseed(glance_seed)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_failed_hit_can_glance", 10000 - int(target.hp), glance_damage)
	_check("b04_glancing_hit_rng", battle._rng.state_value(), oracle.state_value())
	target.character = {}
	target.reaction_group = 10
	target.hp = 10000
	battle._rng.reseed(FIXED_SEED)
	var immune_rng_state := battle._rng.state_value()
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("b04_reaction_ten_resists_physical_skill", int(target.hp), 10000)
	_check("b04_reaction_ten_skips_hit_roll", battle._rng.state_value(), immune_rng_state)
	battle._rng.restore(saved_rng_snap)
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)

func _test_original_turn_delta() -> void:
	_check("timing_original_zero", BattleRules.original_turn_delta(80, 0, -1), 180)
	_check("timing_original_100", BattleRules.original_turn_delta(80, 100, -1), 180)
	_check("timing_original_dragon", BattleRules.original_turn_delta(80, 150, 112), 230)
	_check("timing_original_move_then_dragon", BattleRules.original_turn_delta(80, 160, 112), 240)
	_check("timing_original_minus_50", BattleRules.original_turn_delta(80, -50, -1), 160)
	_check("timing_original_other_negative", BattleRules.original_turn_delta(80, -1, -1), 175)
	for skill_id in [1, 117, 118, 119, 121]:
		_check("timing_original_triple_%d" % skill_id, BattleRules.original_turn_delta(80, 100, skill_id), 720)
	_check("timing_original_132", BattleRules.original_turn_delta(80, 100, 132), 360)
	_check("timing_original_133", BattleRules.original_turn_delta(80, 100, 133), 540)
	_check("timing_original_79", BattleRules.original_turn_delta(80, 100, 79), 100)
	_check("timing_original_signed_word_wrap", BattleRules.original_turn_delta(80, 32767, 133), -32329)

func _test_seven_stars_timing(battle: BattleScene) -> void:
	var saved_units := battle.units
	var caster: Dictionary = battle.allies[0].duplicate(true)
	var ally: Dictionary = battle.allies[1].duplicate(true)
	var enemy: Dictionary = battle.enemies[0].duplicate(true)
	caster.cell = Vector2i(1, 1)
	ally.cell = Vector2i(2, 1)
	enemy.cell = Vector2i(3, 1)
	for unit: Dictionary in [caster, ally, enemy]:
		unit.alive = true
		unit.status = 0
		unit.next_time = 200
	battle.units = [caster, ally, enemy]
	var zhuge_shape := GameData.skill_kon_shape(10, 1)
	var sima_shape := GameData.skill_kon_shape(2, 1)
	_check("a17_original_seven_stars_timing_values", [zhuge_shape.get("timing_mod"), sima_shape.get("timing_mod")], [-100, -150])
	var skill := {"id": 1, "name": "七星阵", "shape": zhuge_shape, "status": 0}
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a17_zhuge_timing_friendly_targets", [caster.next_time, ally.next_time, enemy.next_time], [100, 100, 200])
	caster.next_time = -32700
	ally.next_time = 200
	skill.shape = sima_shape
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a17_sima_timing_and_signed_wrap", [caster.next_time, ally.next_time, enemy.next_time], [32686, 50, 200])
	battle.units = saved_units


func _test_turn_order(battle: BattleScene) -> void:
	var saved_units := battle.units
	var first := {"alive": true, "next_time": 10.0, "spd": 30, "level": 10, "luk": 20}
	var second := {"alive": true, "next_time": 10.0, "spd": 31, "level": 1, "luk": 1}
	battle.units = [first, second]
	_check("timing_equal_prefers_speed", is_same(battle._pick_next_unit(), second), true)
	first.next_time = 10.0
	second.next_time = 10.0
	second.spd = 30
	second.level = 11
	_check("timing_equal_speed_prefers_level", is_same(battle._pick_next_unit(), second), true)
	first.next_time = 10.0
	second.next_time = 10.0
	second.level = 10
	second.luk = 21
	_check("timing_equal_speed_level_prefers_luck", is_same(battle._pick_next_unit(), second), true)
	first.next_time = 10.0
	second.next_time = 10.0
	second.luk = 20
	_check("timing_complete_tie_keeps_list_order", is_same(battle._pick_next_unit(), first), true)
	first.next_time = 5.0
	second.next_time = 6.0
	second.spd = 200
	_check("timing_earlier_time_beats_stats", is_same(battle._pick_next_unit(), first), true)
	_check("timing_queue_normalizes_all", [float(first.next_time), float(second.next_time)], [0.0, 1.0])
	battle.units = saved_units

func _test_integrated_timing(battle: BattleScene) -> void:
	var unit: Dictionary = battle.allies[0]
	var saved := unit.duplicate(true)
	var saved_active := battle.active
	var saved_state := battle._state
	unit.spd = 80
	unit.alive = true
	unit.next_time = -25
	unit.action_time = 10
	battle._add_action_time(unit, 150)
	unit.last_skill = 112
	battle._end_turn_timing(unit)
	_check("timing_scene_move_then_dragon_preserves_existing", int(unit.next_time), 215)
	unit.next_time = 0
	unit.action_time = -50
	unit.last_skill = -1
	battle._end_turn_timing(unit)
	_check("timing_scene_wait", int(unit.next_time), 160)
	battle.active = unit
	battle._state = "menu"
	unit.battle_flags = 0x100
	unit.action_time = 0
	battle._on_defend_pressed()
	_check("defense_command_sets_flag_and_cost", [unit.defending, int(unit.battle_flags), int(unit.action_time)], [true, 0x1100, 20])
	battle._end_turn_timing(unit)
	_check("defense_persists_after_turn", [unit.defending, int(unit.battle_flags)], [true, 0x1100])
	var other := {"battle_flags": 0x1000, "defending": true}
	battle._start_unit_turn(other)
	_check("defense_other_turn_preserves_unit", unit.defending, true)
	battle._start_unit_turn(unit)
	_check("defense_clears_at_next_turn", [unit.defending, int(unit.battle_flags), int(unit.action_time), int(unit.last_skill)], [false, 0x100, 0, -1])
	unit.next_time = 0
	unit.action_time = 20
	unit.last_skill = 117
	battle._end_turn_timing(unit)
	_check("timing_scene_skill_extra_intervals", int(unit.next_time), 720)
	unit.next_time = 32760
	unit.action_time = 0
	unit.last_skill = -1
	battle._end_turn_timing(unit)
	_check("timing_scene_signed_word_wrap", int(unit.next_time), -32596)
	unit.alive = false
	unit.next_time = 10
	unit.action_time = 160
	unit.last_skill = 112
	battle._end_turn_timing(unit)
	_check("timing_scene_dead_actor_not_rescheduled", int(unit.next_time), 10)
	unit.clear()
	unit.merge(saved, true)
	battle.active = saved_active
	battle._state = saved_state

func _test_reverse_timing(battle: BattleScene) -> void:
	var saved_units := battle.units
	var caster: Dictionary = battle.allies[0]
	var caster_time: Variant = caster.next_time
	var other := {"alive": true, "next_time": 10.0, "spd": 30, "level": 1, "luk": 1}
	var dead := {"alive": false, "next_time": 25.0}
	caster.next_time = 0.0
	battle.units = [caster, other, dead]
	_check("reverse_timing_handled", await battle._special_skill(caster, other, 125), true)
	# 4458B0:608-615 对**活跃参战列表全体**取反，没有 alive 过滤；
	# 死亡单位仍在该列表内（43C734 只读不删），因此也取反。
	# 旧断言期望 dead 保持 25.0，与反编译不符，已按原版订正为 -25.
	# 注意：_signed_word 返回 int，故取反后是整数值；
	# 断言的期望值必须同为 int，否则 GDScript 数组比较会因 int/float 类型不同而不等。
	_check("reverse_timing_all_active",
		[int(caster.next_time), int(other.next_time), int(dead.next_time)], [0, -10, -25])
	_check("reverse_timing_changes_next_actor", is_same(battle._pick_next_unit(), other), true)
	caster.next_time = caster_time
	battle.units = saved_units

func _test_combo_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_rng_snap := battle._rng.snapshot()
	var shape := GameData.skill_kon_shape(0, 50)
	_check("a06_real_kon_damage", int(shape.get("hp_damage", 0)), 2050)
	_check("a06_real_kon_accuracy", int(shape.get("accuracy", 0)), 50)
	caster.atk = 100
	caster.hit = 999
	caster.status = 0
	target.hp = 1000
	target.max_hp = 1000
	target.def = 0
	target.eva = 0
	target.physical_resist = 25
	target.status = 0
	target.alive = true
	target.character = {"passives": [310], "skills": []}
	var sample := TksRandom.new()
	var seed_value := 0
	for candidate in range(1, 1000):
		sample.reseed(candidate)
		if sample.randi_range(0, 99) > 95:
			continue
		sample.randi_range(0, 0)
		if sample.randi_range(0, 99) <= 95:
			seed_value = candidate
			break
	_check("a06_two_hits_fixture_seed", seed_value > 0, true)
	battle._rng.reseed(seed_value)
	var caster_hp := int(caster.hp)
	var skill := {"id": 50, "name": "连击", "shape": shape, "status": 0, "atk_type": 0}
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	# **实机实测（2026-11-16）**：多段的 local_3e 是**独立命中判定次数**，
	# 不是伤害倍数。连击(2 段)对 u2/u3 实测伤害 50/53，与单段技能突击(49)
	# 几乎相同。
	#
	# 原因：`4458B0` 的累积受 `0x9537D6` 门控，而该标志由 `9D6C30` 驱动、
	# `9D6C30` 又被 `9DFA93` 表相乘（`434C0C:19`）。普通技能该表项为 0，
	# 所以**只有最后一段的伤害落地**。
	#
	# 旧断言期待 760（两次各 120，共 240）—— 那是「累积」语义，与实测不符。
	var damage_done := 1000 - int(target.hp)
	_check("a06_combo_single_settlement", damage_done, 120)
	_check("a06_combo_not_doubled", damage_done < 240, true)
	_check("a06_physical_combo_does_not_reflect", int(caster.hp), caster_hp)
	battle._rng.restore(saved_rng_snap)
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)

func _test_rocket_percent_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var original := target.duplicate(true)
	var shape := GameData.skill_kon_shape(6, 70)
	var skill := {"id": 70, "name": "火箭", "shape": shape, "status": 0, "atk_type": 0}
	target.hp = 99
	target.max_hp = 200
	target.def = 9999
	target.physical_resist = 25
	target.status = 0
	target.alive = true
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_percent_battle_damage_ignores_defense", int(target.hp), 96)
	target.hp = 19
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_percent_battle_zero", int(target.hp), 19)
	target.status = 1 << 26
	target.status_turns = {26: 2}
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_zero_damage_wakes_sleep", BattleRules.has_status(target, 26), false)
	target.status = (1 << 26) | (1 << 29)
	target.status_turns = {26: 2, 29: 2}
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_zero_damage_mingjing_keeps_sleep", BattleRules.has_status(target, 26), true)
	_check("a04_zero_damage_mingjing_keeps_sleep_timer", int(target.status_turns.get(26, 0)), 2)
	target.hp = 99
	target.physical_resist = 25
	caster.status = 1 << 5
	skill.shape = GameData.skill_kon_shape(0, 70)
	battle._resolve_skill_effects(caster, target, skill, {}, [])
	_check("a04_fixed_battle_damage_ignores_defense", int(target.hp), 79)
	_check("a04_fixed_damage_mingjing_keeps_sleep", BattleRules.has_status(target, 26), true)
	target.hp = 99
	target.status = 1 << 29
	target.status_turns = {29: 2}
	skill.status = 1 << 22
	var events: Array = []
	battle._resolve_skill_effects(caster, target, skill, {}, events)
	_check("a04_mingjing_rejects_burn", BattleRules.has_status(target, 22), false)
	_check("a04_mingjing_no_false_burn_popup", events.any(func(event): return event.text == "燃烧"), false)
	target.hp = 99
	target.status = 0
	target.status_turns = {}
	events.clear()
	battle._resolve_skill_effects(caster, target, skill, {}, events)
	_check("a04_burn_applied", BattleRules.has_status(target, 22), true)
	_check("a04_burn_original_duration", int(target.status_turns.get(22, -99)), 4)
	_check("a04_burn_popup_on_application", events.any(func(event): return event.text == "燃烧"), true)
	var saved_rng := battle._rng.state_value()
	var sampler := TksRandom.new()
	var seeds := {}
	for candidate in 5000:
		sampler.reseed(candidate)
		sampler.randi_range(0, 32)
		sampler.randi_range(0, 24)
		var roll := sampler.randi_range(0, 99)
		if roll in [50, 51] and not seeds.has(roll):
			seeds[roll] = candidate
	_check("status_skill_queue_boundary_seeds", seeds.size(), 2)
	var resistances: Array = []
	resistances.resize(32)
	resistances.fill(0)
	resistances[22] = 50
	target.status_resistances = resistances
	target.immunity = 0
	skill.heal = true
	for roll in [50, 51]:
		target.hp = 99
		target.status = 0
		target.status_turns = {}
		battle._rng.reseed(int(seeds[roll]))
		battle._resolve_skill_effects(caster, target, skill, {}, [])
		_check("status_skill_queue_boundary_%d" % roll, BattleRules.has_status(target, 22), roll == 50)
	var immune_target := {"status": 0, "status_turns": {}, "immunity": 1 << 22}
	_check("status_partial_immunity_reports_applied", BattleRules.add_status(immune_target, (1 << 22) | (1 << 23), 3), 1 << 23)
	_check("status_partial_immunity_only_records_applied", [immune_target.status, immune_target.status_turns], [1 << 23, {23: 3}])
	_check("status_full_immunity_reports_none", BattleRules.add_status(immune_target, 1 << 22, 3), 0)
	caster.status = 0
	for key in original:
		target[key] = original[key]

func _test_enemy_initialization() -> void:
	_check("a23_all_party_without_restriction",
		BattleRules.participating_party_slots([0, 1, 11], [0, 0, 0, 0, 0, 0]), [0, 1, 2])
	_check("a23_restricted_party_preserves_order",
		BattleRules.participating_party_slots([0, 1, 11], [12, 1, 12, 0, 0, 0]), [0, 2])
	_check("a23_unavailable_required_member",
		BattleRules.participating_party_slots([0, 1, 11], [13, 0, 0, 0, 0, 0]), [])
	_check("a23_signed_required_byte",
		BattleRules.participating_party_slots([0, 254], [255, 0, 0, 0, 0, 0]), [])
	_check("a23_empty_party_slots_skipped",
		BattleRules.participating_party_slots([0, -1, 11], [0, 0, 0, 0, 0, 0]), [0, 2])
	var learned_move := {"skills": [335], "passives": [-1, -1]}
	_check("a18_unequipped_move_skill_inactive", GameData.character_has_passive(learned_move, "extra_move"), false)
	learned_move.passives[1] = 335
	_check("a18_equipped_move_skill_active", GameData.character_has_passive(learned_move, "extra_move"), true)
	_check("a23_fixed_range_keeps_lower", BattleRules.enemy_level_range(8, 0, 2, 5), Vector2i(8, 0))
	_check("a23_fallback_range", BattleRules.enemy_level_range(0, 1, 8, 12), Vector2i(8, 12))
	_check("a23_average_range", BattleRules.enemy_level_range(0, 0, 8, 12, 20), Vector2i(16, 24))
	_check("a23_average_default_spread", BattleRules.enemy_level_range(8, 0, 0, 0, 10), Vector2i(7, 13))
	_check("a23_random_encounter_low_hero", BattleRules.random_encounter_level(8, 5), 2)
	_check("a23_random_encounter_close_level", BattleRules.random_encounter_level(3, 5), 2)
	var soldier := GameData.warpc(115)
	var plain := BattleRules.scaled_enemy_stats(soldier, 1, 0)
	_check("a23_original_base_stats", [plain.hp, plain.mp, plain.atk, plain.def, plain.hit, plain.eva, plain.spd], [15, 10, 15, 10, 15, 15, 24])
	_check("enemy_resistance_preserves_warpc_bytes", [plain.status_resistances[21], plain.immunity & (1 << 21)], [100, 1 << 21])
	var equipped_effects := {
		"hp_base": 51, "mp_base": 51, "atk_base": 51, "def_base": 51,
		"hit_base": 51, "eva_base": 51, "spd_base": 51, "mov_base": 2,
		"growth_early": 27, "growth_mid": 24, "growth_late": 21,
		"equip_skill2": 273, "equip_skill3": 288, "passive2": 334,
	}
	var equipped_enemy := BattleRules.scaled_enemy_stats(equipped_effects, 1, 0)
	_check("enemy_active_slots_apply_combo_magic_defense_and_float",
		[int(equipped_enemy.atk_count), int(equipped_enemy.magic_def), int(equipped_enemy.eva)],
		[2, 10, 56])
	_check("enemy_attack_count_uses_active_combo_skill",
		BattleRules.attack_count(equipped_enemy), 2)
	var powered := BattleRules.scaled_enemy_stats(soldier, 2, 3)
	_check("a23_growth_and_power", [powered.hp, powered.mp, powered.atk, powered.def, powered.hit, powered.eva, powered.spd], [64, 19, 22, 15, 20, 20, 25])
	var skill_fixture := soldier.duplicate(true)
	skill_fixture.equip_skill2 = 252
	skill_fixture.equip_skill3 = 253
	skill_fixture.passive2 = 333
	var with_skills := BattleRules.scaled_enemy_stats(skill_fixture, 1, 0)
	_check("a23_skill_slots_round_separately", with_skills.max_hp, 24)
	_check("a23_current_hp_uses_base", with_skills.hp, 15)
	_check("a23_current_mp_uses_base", with_skills.mp, 10)
	_check("a23_move_skill_slot", with_skills.mov, int(soldier.mov_base) + 3)
	skill_fixture.equip_skill3 = 252
	var duplicate_skills := BattleRules.scaled_enemy_stats(skill_fixture, 1, 0)
	_check("a23_duplicate_slots_both_apply", duplicate_skills.max_hp, 21)
	skill_fixture.equip_skill2 = 299
	skill_fixture.equip_skill3 = 297
	var resistant := BattleRules.scaled_enemy_stats(skill_fixture, 1, 0)
	_check("enemy_resistance_slot_overwrite", [resistant.status_resistances.slice(0, 2), resistant.immunity & 3, resistant.status_resistances[21]], [[50, 50], 0, 100])
	skill_fixture.equip_skill3 = 299
	resistant = BattleRules.scaled_enemy_stats(skill_fixture, 1, 0)
	_check("enemy_resistance_full_immunity", [resistant.status_resistances.slice(0, 2), resistant.immunity & 3], [[100, 100], 3])

func _test_random_enemy_slots(battle: BattleScene) -> void:
	var expected_rng := TksRandom.new()
	var cases := 0
	for party_size in range(1, 7):
		for seed_value in range(100):
			expected_rng.reseed(seed_value)
			battle._rng.reseed(seed_value)
			var branch := expected_rng.randi_range(0, 999)
			var bound := party_size + party_size / 2 if branch < 300 else party_size * 2 - 2
			var roll := expected_rng.randi_range(0, bound - 1) if bound > 0 else 0
			var expected := roll + (1 if branch < 300 else 3)
			if BattleRules.enemy_slot_limit(party_size, battle._rng) != expected:
				_report("a23_enemy_slot_limit", false, "party=%d seed=%d" % [party_size, seed_value])
				return
			if expected_rng.state_value() != battle._rng.state_value():
				_report("a23_enemy_slot_rng", false, "party=%d seed=%d" % [party_size, seed_value])
				return
			cases += 1
	_check("a23_enemy_slot_limit_600_cases", cases, 600)
	var boundary_seeds := {}
	for seed_value in 20000:
		expected_rng.reseed(seed_value)
		var branch := expected_rng.randi_range(0, 999)
		if branch == 299 or branch == 300:
			if not boundary_seeds.has(branch):
				boundary_seeds[branch] = seed_value
			if boundary_seeds.size() == 2:
				break
	_check("a23_both_branch_boundary_seeds_found", boundary_seeds.size(), 2)
	if boundary_seeds.size() == 2:
		battle._rng.reseed(int(boundary_seeds[299]))
		_check("a23_branch_299_one_party", BattleRules.enemy_slot_limit(1, battle._rng), 1)
		battle._rng.reseed(int(boundary_seeds[300]))
		expected_rng.reseed(int(boundary_seeds[300]))
		expected_rng.randi_range(0, 999)
		_check("a23_branch_300_one_party", BattleRules.enemy_slot_limit(1, battle._rng), 3)
		_check("a23_zero_bound_does_not_consume_rng", battle._rng.state_value(), expected_rng.state_value())
	battle._rng.reseed(426)
	expected_rng.reseed(426)
	var limit := BattleRules.enemy_slot_limit(GameState.party.size(), expected_rng)
	var data := GameData.battle(101)
	var expected_count := 0
	for i in mini(limit, data.enemy_ids.size()):
		if int(data.enemy_ids[i]) > 0:
			expected_count += 1
	if battle._setup_battle(101):
		_check("a23_battle_101_scans_random_prefix", battle.enemies.size(), expected_count)
		battle._cleanup()
	else:
		_report("a23_battle_101_random_fixture", false, "cannot set up battle 101")

func _test_filtered_party_placement(battle: BattleScene) -> void:
	var saved_party: Array = GameState.party.duplicate()
	GameState.party = [1, 0, 11]
	battle._cleanup()
	battle.grid = []
	battle.grid.resize(1024)
	battle.grid.fill(1)
	battle.battle_data = {
		"must_chars": [1, 0, 0, 0, 0, 0],
		"ally_xy": [5, 5, 9, 9, 10, 10],
		"enemy_ids": [],
	}
	battle._create_units()
	_check("a23_filtered_party_original_slot", int(battle.allies[0].slot), 1)
	_check("a23_filtered_party_packed_placement", battle.allies[0].cell, Vector2i(5, 5))
	battle._cleanup()
	GameState.party = saved_party

func _test_enemy_slot_hole(battle: BattleScene) -> void:
	battle._cleanup()
	battle.grid = []
	battle.grid.resize(1024)
	battle.grid.fill(1)
	battle.battle_data = {
		"must_chars": [1, 0, 0, 0, 0, 0],
		"ally_xy": [5, 5],
		"enemy_ids": [1, 0, 2, 3],
		"enemy_xy": [10, 10, 11, 10, 12, 10, 13, 10],
	}
	OS.set_environment("SANGUO_BATTLE_COUNT", "3")
	battle._create_units()
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	_check("a23_empty_enemy_slot_not_replaced", battle.enemies.map(
		func(unit: Dictionary) -> int: return int(unit.id)), [1, 2])
	_check("a23_enemy_position_uses_original_slot", battle.enemies[1].cell, Vector2i(12, 10))
	battle._cleanup()

func _test_battle_placement_safety(battle: BattleScene) -> void:
	battle._cleanup()
	battle.grid = []
	battle.grid.resize(1024)
	battle.grid.fill(255)
	for y in range(2, 30):
		for x in range(2, 30):
			battle.grid[y * 32 + x] = 1
	var blocked := Vector2i(8, 8)
	battle.grid[blocked.y * 32 + blocked.x] = 255
	battle.battle_data = {
		"must_chars": [1, 0, 0, 0, 0, 0],
		"ally_xy": [blocked.x, blocked.y],
		"enemy_ids": [1],
		"enemy_xy": [blocked.x, blocked.y],
	}
	battle._create_units()
	_check("placement_fixed_blocked_cell_falls_back",
		[battle.allies.size(), battle.enemies.size()], [1, 1])
	_check("placement_fixed_blocked_cell_is_walkable",
		[battle._cell_walkable(battle.allies[0].cell),
		battle._cell_walkable(battle.enemies[0].cell)], [true, true])
	_check("placement_fixed_blocked_cell_is_not_shared",
		battle.allies[0].cell == battle.enemies[0].cell, false)
	_check("placement_candidates_exclude_blocked_and_border",
		battle._place_candidates().all(func(cell: Vector2i) -> bool:
			return battle._cell_walkable(cell) and cell.x >= 2 and cell.y >= 2
	), true)
	battle.grid.fill(255)
	battle._cleanup()
	battle.grid = []
	battle.grid.resize(1024)
	battle.grid.fill(255)
	battle.battle_data = {
		"must_chars": [1, 0, 0, 0, 0, 0],
		"ally_xy": [blocked.x, blocked.y],
		"enemy_ids": [1],
		"enemy_xy": [blocked.x, blocked.y],
	}
	battle._create_units()
	_check("placement_without_walkable_cell_creates_no_units",
		[battle.allies.size(), battle.enemies.size()], [0, 0])
	_check("placement_without_walkable_cell_returns_no_candidates",
		battle._place_candidates().is_empty(), true)
	battle._cleanup()

func _test_death_match(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a19_duel_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	caster.hp = 1
	target.hp = 1
	target.hit = 1000
	caster.eva = 1
	var oracle := TksRandom.new()
	var seed_value := 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(target, caster, 1.0, oracle) > 0:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._death_match(caster, target)
	_check("a19_target_attacks_first", [caster.alive, target.alive], [false, true])
	_check("a19_duel_does_not_add_status", [caster.status, target.status], [0, 0])
	battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a19_long_duel_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	target = battle.enemies[0]
	caster.hp = 100
	caster.atk = 1
	caster.hit = 1000
	caster.def = 10000
	target.hp = 8
	target.atk = 1
	target.def = 10000
	target.hit = 1
	battle._rng.reseed(426)
	await battle._death_match(caster, target)
	_check("a19_duel_continues_past_six_rounds", [caster.alive, target.alive], [true, false])
	_check("a19_duel_kill_attributed", int(battle._rewards.personal_exp.get(int(caster.id), 0)) > 0, true)
	battle._cleanup()

func _test_battle_item_targeting(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a19_item_target_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var nearby: Dictionary = battle.allies[1]
	var distant: Dictionary = battle.allies[2]
	var enemy: Dictionary = battle.enemies[0]
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(nearby, Vector2i(12, 10))
	battle._move_unit_to_cell(distant, Vector2i(13, 10))
	battle._move_unit_to_cell(enemy, Vector2i(10, 12))
	battle.active = caster
	for item_id in [116, 117, 8029]:
		GameState.add_item(item_id, 1)
	battle._state = "menu"
	battle._on_item_pressed()
	for item_id in [116, 117, 8029]:
		var item_name := GameData.item_name(item_id)
		_check("item_inflict_only_visible_%d" % item_id, battle.popup_panel._list.get_children().any(
			func(button: Node) -> bool: return button is Button and item_name in (button as Button).text), true)
		GameState.add_item(item_id, -1)
	battle._choose_battle_item(6001)
	_check("a19_item_range_two_allies", [battle._targets.has(caster), battle._targets.has(nearby),
		battle._targets.has(distant), battle._targets.has(enemy)], [true, true, false, false])
	battle._choose_battle_item(104)
	_check("a19_item_range_three_ally", battle._targets.has(distant), true)
	battle._choose_battle_item(115)
	_check("a19_item_status_targets_enemy", [battle._targets.has(enemy), battle._targets.has(nearby)],
		[true, false])
	caster.status = int(caster.status) | (1 << 17)
	battle._choose_battle_item(115)
	_check("a19_item_confusion_reverses_target_side", [battle._targets.has(enemy),
		battle._targets.has(nearby)], [false, true])
	battle._cleanup()

func _test_battle_item_fixed_recovery(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a13_item_fixed_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var target: Dictionary = battle.allies[0]
	battle.active = target
	battle._state = "busy"
	target.max_hp = 5000
	target.max_mp = 5000
	target.hp = 100
	target.mp = 100
	var record := GameData.item(6001)
	var original_hp := int(record.hp_heal)
	var original_mp := int(record.mp_heal)
	record.hp_heal = 1100
	record.mp_heal = 1100
	GameState.add_item(6001, 1)
	await battle._use_battle_item_on(6001, target)
	_check("a13_item_recovery_is_fixed", [target.hp, target.mp], [1200, 1200])
	record.hp_heal = -100
	record.mp_heal = -100
	GameState.add_item(6001, 1)
	await battle._use_battle_item_on(6001, target)
	_check("a13_item_negative_recovery_ignored", [target.hp, target.mp], [1200, 1200])
	record.hp_heal = original_hp
	record.mp_heal = original_mp
	battle._cleanup()

func _test_battle_item_status(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("item_status_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	battle.active = caster
	battle._state = "busy"
	target.hp = 100
	target.status = 1 << 29
	target.status_turns = {29: 3}
	target.erase("status_slots")
	target.immunity = 0
	target.status_resistances = []
	target.enemy_power = 0
	var oracle := TksRandom.new()
	oracle.reseed(1234)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	var expected := BattleRules.apply_skill_status(target.duplicate(true), 31, oracle, battle.units.find(caster), 115)
	battle._rng.reseed(1234)
	GameState.add_item(115, 1)
	var count_before := GameState.item_count(115)
	await battle._use_battle_item_on(115, target)
	_check("item_115_mirror_and_status", [target.status, battle._rng.state_value()], [expected, oracle.state_value()])
	_check("item_status_consumed_once", GameState.item_count(115), count_before - 1)
	for ally: Dictionary in battle.allies:
		ally.alive = ally == caster
	caster.hp = 100
	caster.status = 0
	caster.status_turns = {}
	caster.erase("status_slots")
	caster.immunity = 0
	caster.status_resistances = []
	caster.enemy_power = 0
	oracle.reseed(5678)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	expected = BattleRules.apply_skill_status(caster.duplicate(true), 1, oracle, battle.units.find(caster))
	battle._rng.reseed(5678)
	battle._apply_public_dice_effect(caster, caster, 242, {"status_lo": 1})
	_check("dice_status_queue_and_roll", [caster.status, battle._rng.state_value()], [expected, oracle.state_value()])
	battle._cleanup()

func _test_whole_field_item(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a19_whole_item_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var ally: Dictionary = battle.allies[1]
	var enemy: Dictionary = battle.enemies[0]
	battle.active = caster
	caster.hp = 1
	caster.mp = 1
	ally.hp = 1
	ally.mp = 1
	enemy.hp = 1
	enemy.mp = 1
	var item := GameData.item(8070)
	var kon: Dictionary = GameData.tkkon_records[int(item.tkkon_index)]
	_check("a19_original_whole_item_record", [int(item.tkkon_index), int(kon.exec_mode),
		int(kon.target_param), int(kon.target_filter), int(kon.hp_restore), int(kon.mp_restore)],
		[643, -256, -256, 257, 1100, 1100])
	GameState.add_item(8070, 1)
	var count_before := GameState.item_count(8070)
	battle._state = "menu"
	battle._on_item_pressed()
	_check("a19_whole_item_visible_in_menu", battle.popup_panel._list.get_children().any(
		func(button: Node) -> bool: return button is Button and GameData.item_name(8070) in (button as Button).text), true)
	battle._state = "busy"
	battle.popup_panel.entry_selected.emit(8070)
	_check("a19_whole_item_restores_allies", [caster.hp, caster.mp, ally.hp, ally.mp],
		[caster.max_hp, caster.max_mp, ally.max_hp, ally.max_mp])
	_check("a19_whole_item_excludes_enemy", [enemy.hp, enemy.mp], [1, 1])
	_check("a19_whole_item_consumed_once", GameState.item_count(8070), count_before - 1)
	battle._cleanup()

func _test_sleep_field_item(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("item_8089_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var ally: Dictionary = battle.allies[1]
	var protected: Dictionary = battle.allies[2]
	var enemy: Dictionary = battle.enemies[0]
	battle.active = caster
	for unit: Dictionary in [caster, ally, protected, enemy]:
		unit.hp = 100
		unit.status = 0
		unit.status_turns = {}
		unit.erase("status_slots")
		unit.status_resistances = []
		unit.immunity = 0
		unit.enemy_power = 0
	protected.status = 1 << 10
	protected.status_turns = {10: 3}
	var item := GameData.item(8089)
	var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[int(item.tkkon_index)])
	_check("item_8089_original_shape", [int(item.tkkon_index), int(shape.range),
		int(shape.aoe_radius), int(shape.faction), int(shape.inflict)], [549, -2, -2, 2, 1 << 26])
	var targets := battle._skill_effect_targets(caster, caster, shape, true)
	_check("item_8089_filtered_targets", [targets.size(), targets.has(ally), targets.has(enemy),
		targets.has(caster), targets.has(protected)], [2, true, true, false, false])
	GameState.add_item(8089, 1)
	var count_before := GameState.item_count(8089)
	battle._state = "menu"
	battle._on_item_pressed()
	_check("item_8089_visible_in_menu", battle.popup_panel._list.get_children().any(
		func(button: Node) -> bool: return button is Button and GameData.item_name(8089) in (button as Button).text), true)
	var oracle := TksRandom.new()
	oracle.reseed(12345)
	for ignored in 2:
		oracle.randi_range(0, 32)
		oracle.randi_range(0, 24)
	for ignored in 2:
		oracle.randi_range(0, 99)
	battle._rng.reseed(12345)
	battle._state = "busy"
	battle._choose_battle_item(8089)
	_check("item_8089_status_and_exclusions", [ally.status, enemy.status, caster.status, protected.status],
		[1 << 26, 1 << 26, 0, 1 << 10])
	_check("item_8089_rng_and_consumption", [battle._rng.state_value(), GameState.item_count(8089)],
		[oracle.state_value(), count_before - 1])
	for other: Dictionary in [protected, enemy]:
		other.alive = false
	var seeds := {}
	for candidate in 2000:
		oracle.reseed(candidate)
		oracle.randi_range(0, 32)
		oracle.randi_range(0, 24)
		var roll := oracle.randi_range(0, 99)
		if roll in [25, 26] and not seeds.has(roll):
			seeds[roll] = candidate
	_check("item_8089_boundary_seeds", seeds.size(), 2)
	var resistances: Array = []
	resistances.resize(32)
	resistances.fill(0)
	resistances[26] = 75
	for roll in [25, 26]:
		ally.status = 0
		ally.status_turns = {}
		ally.erase("status_slots")
		ally.status_resistances = resistances
		battle._rng.reseed(int(seeds[roll]))
		GameState.add_item(8089, 1)
		battle._state = "busy"
		battle._choose_battle_item(8089)
		_check("item_8089_resistance_75_roll_%d" % roll, BattleRules.has_status(ally, 26), roll == 25)
	battle._cleanup()

func _test_tenglong_rules() -> void:
	var rng := TksRandom.new()
	var oracle := TksRandom.new()
	var caster := {"status": (1 << 5) | (1 << 0) | (1 << 24), "status_source_slot": -3}
	var target := {"physical_resist": 25, "magic_def": 100, "status": 1 << 22}
	rng.reseed(FIXED_SEED)
	oracle.reseed(FIXED_SEED)
	oracle.randi_range(0, 99)
	_check("tenglong_power_resistance_burn_order",
		BattleRules.tenglong_damage(caster, target, 3000, rng), 5176)
	_check("tenglong_fixed_hit_rng", rng.state_value(), oracle.state_value())
	caster.status = 0
	caster.status_source_slot = -1
	target.status = 0
	for power in [200, 300]:
		_check("tenglong_positive_record_%d" % power,
			BattleRules.tenglong_damage(caster, target, power, rng), power * 3 / 4)
	target.physical_resist = 100
	_check("tenglong_full_physical_resistance",
		BattleRules.tenglong_damage(caster, target, 3000, rng), 0)
	target.reaction_group = 10
	var before := rng.state_value()
	_check("tenglong_reaction_ten_immunity",
		BattleRules.tenglong_damage(caster, target, 3000, rng), -1)
	_check("tenglong_immunity_skips_hit_roll", rng.state_value(), before)
	_check("tenglong_no_additive_panel_bonus",
		BattleRules.skill_flat_damage(caster, target, 118), 0)


func _test_tenglong_battle(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var neighbor: Dictionary = battle.enemies[1]
	var saved_units := battle.units.duplicate()
	var saved_caster := caster.duplicate(true)
	var saved_target := target.duplicate(true)
	var saved_neighbor := neighbor.duplicate(true)
	var saved_rng := battle._rng.snapshot()
	battle.units = [caster, target, neighbor]
	caster.character = {}
	caster.hp = 10000
	caster.max_hp = 10000
	caster.atk = 1
	caster.hit = -999
	caster.status = 0
	caster.status_source_slot = -1
	for unit: Dictionary in [target, neighbor]:
		unit.hp = 10000
		unit.max_hp = 10000
		unit.alive = true
		unit.def = 9999
		unit.eva = 9999
		unit.magic_def = 100
		unit.status = 0
		unit.character = {"passives": [310], "skills": []}
	target.physical_resist = 20
	neighbor.physical_resist = 0
	var shape := GameData.skill_kon_shape(0, 118)
	_check("tenglong_original_shape",
		[shape.hp_damage, shape.exec_flags, shape.exclude_center, shape.faction],
		[-1, 0, true, 0])
	var skill := {"id": 118, "name": "腾龙八齐", "shape": shape, "atk_type": 1}
	var oracle := TksRandom.new()
	for trial in 8:
		target.hp = 10000
		neighbor.hp = 10000
		caster.hp = 10000
		battle._rng.reseed(trial)
		oracle.reseed(trial)
		oracle.randi_range(0, 99)
		oracle.randi_range(0, 99)
		battle._resolve_skill_effects(caster, caster, skill, {}, [])
		_check("tenglong_fixed_all_targets_%d" % trial,
			[target.hp, neighbor.hp, caster.hp], [7600, 7000, 10000])
		_check("tenglong_one_roll_per_target_%d" % trial,
			battle._rng.state_value(), oracle.state_value())
	battle.units = saved_units
	battle._rng.restore(saved_rng)
	caster.clear()
	caster.merge(saved_caster, true)
	target.clear()
	target.merge(saved_target, true)
	neighbor.clear()
	neighbor.merge(saved_neighbor, true)


func _test_special_item_damage() -> void:
	var rng := TksRandom.new()
	var oracle := TksRandom.new()
	var caster := {"status": (1 << 5) | (1 << 0) | (1 << 24), "status_source_slot": -3}
	var target := {"physical_resist": 25, "magic_def": 30, "status": 1 << 22, "battle_flags": 0}
	rng.reseed(FIXED_SEED)
	oracle.reseed(FIXED_SEED)
	oracle.randi_range(0, 99)
	_check("item_8071_fixed_damage_and_status_order", BattleRules.special_item_damage(caster, target, 8071, rng), 864)
	_check("item_8071_consumes_hit_roll", rng.state_value(), oracle.state_value())
	_check("item_8098_unmarked_zero_damage", BattleRules.special_item_damage(caster, target, 8098, rng), 0)
	target.battle_flags = 0x4000
	_check("item_8098_marked_magic_resistance_override", BattleRules.special_item_damage(caster, target, 8098, rng), 350)
	target.magic_def = -20
	_check("item_8098_signed_magic_resistance", BattleRules.special_item_damage(caster, target, 8098, rng), 600)

func _test_special_damage_items(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("special_damage_item_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var friend: Dictionary = battle.allies[1]
	var enemy: Dictionary = battle.enemies[0]
	battle.active = caster
	battle.units = [caster, friend, enemy]
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(friend, Vector2i(11, 10))
	battle._move_unit_to_cell(enemy, Vector2i(12, 11))
	for unit: Dictionary in battle.units:
		unit.hp = 1000
		unit.max_hp = 1000
		unit.status = 0
		unit.status_turns = {}
		unit.erase("status_slots")
		unit.status_resistances = []
		unit.immunity = 0
		unit.enemy_power = 0
		unit.physical_resist = 0
		unit.battle_flags = 0
		battle._effect_terrain[unit.cell.y * 32 + unit.cell.x] = 0
	enemy.status = 1 << 26
	enemy.status_turns = {26: 4}
	var center := Vector2i(12, 10)
	var oracle := TksRandom.new()
	oracle.reseed(321)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	for ignored in 2:
		oracle.randi_range(0, 32)
		oracle.randi_range(0, 24)
	for ignored in 2:
		oracle.randi_range(0, 99)
	battle._rng.reseed(321)
	GameState.add_item(8071, 1)
	var before := GameState.item_count(8071)
	battle._state = "menu"
	battle._on_item_pressed()
	_check("item_8071_visible_in_menu", battle.popup_panel._list.get_children().any(
		func(button: Node) -> bool: return button is Button and GameData.item_name(8071) in (button as Button).text), true)
	battle._choose_battle_item(8071)
	_check("item_8071_empty_center_selectable", battle.overlay.targets.has(center), true)
	await battle._on_board_click(center)
	_check("item_8071_area_damage_and_burn", [friend.hp, enemy.hp, caster.hp, friend.status, enemy.status],
		[500, 500, 1000, 1 << 22, 1 << 22])
	_check("item_8071_queue_rng_and_consumption", [battle._rng.state_value(), GameState.item_count(8071)], [oracle.state_value(), before - 1])
	friend.battle_faction = 0
	friend.status = 1 << 26
	friend.status_turns = {26: 4}
	friend.erase("status_slots")
	friend.hp = 1000
	enemy.hp = 1000
	enemy.status = 0
	enemy.status_turns = {}
	enemy.erase("status_slots")
	enemy.battle_flags = 0x4000
	enemy.magic_def = 30
	oracle.reseed(654)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	oracle.randi_range(0, 99)
	battle._rng.reseed(654)
	GameState.add_item(8098, 1)
	before = GameState.item_count(8098)
	battle._state = "menu"
	battle._on_item_pressed()
	_check("item_8098_visible_in_menu", battle.popup_panel._list.get_children().any(
		func(button: Node) -> bool: return button is Button and GameData.item_name(8098) in (button as Button).text), true)
	battle._choose_battle_item(8098)
	_check("item_8098_marked_damage_unmarked_wakes", [enemy.hp, enemy.status, friend.hp, friend.status],
		[650, 1 << 25, 1000, 0])
	_check("item_8098_queue_rng_and_consumption", [battle._rng.state_value(), GameState.item_count(8098)], [oracle.state_value(), before - 1])
	enemy.hp = 100
	enemy.status = 1 << 26
	enemy.status_turns = {26: 4}
	enemy.erase("status_slots")
	enemy.drops = []
	oracle.reseed(987)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	battle._rng.reseed(987)
	var shape := GameData.skill_catalog.kon_shape(GameData.tkkon_records[551])
	battle._resolve_special_damage_item(8071, [enemy], shape)
	_check("item_8071_lethal_skips_wake_and_status_roll", [enemy.alive, enemy.status, battle._rng.state_value()],
		[false, 1 << 26, oracle.state_value()])
	battle._cleanup()

func _test_skill_cleanup_guards(battle: BattleScene) -> void:
	var completions := [0]
	var count_completion := func() -> void: completions[0] += 1
	battle._unit_turn_done.connect(count_completion)
	for phase in ["special_animation", "special_delay", "normal_delay"]:
		OS.set_environment("SANGUO_BATTLE_COUNT", "1")
		var ready := battle._setup_battle(101)
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		if not ready:
			_report("skill_cleanup_fixture_" + phase, false, "cannot set up battle 101")
			break
		var caster: Dictionary = battle.allies[0]
		var skill_id := 11 if phase == "normal_delay" else 242
		if phase != "normal_delay":
			caster.id = 24
			caster.warpc_id = 24
			caster.hp = 1000
			caster.max_hp = 1000
		var shape := GameData.skill_kon_shape(int(caster.warpc_id), skill_id)
		battle.active = caster
		battle._state = "menu"
		battle._pending_skill = {"id": skill_id, "name": "test", "cost": 0,
			"shape": shape, "heal": true, "aoe": false}
		battle._execute_skill(caster)
		var started := bool(caster.get("action_active", false))
		_check("skill_cleanup_action_started_" + phase, started, true)
		if phase != "special_animation" and started:
			for ignored in 300:
				if not bool(caster.get("action_active", false)):
					break
				await get_tree().create_timer(0.01).timeout
			_check("skill_cleanup_action_finished_" + phase, bool(caster.get("action_active", false)), false)
		battle._cleanup()
		await get_tree().create_timer(0.45).timeout
		_check("skill_cleanup_no_stale_completion_" + phase, completions[0], 0)
	battle._unit_turn_done.disconnect(count_completion)

func _test_auto_item_duel_input(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("auto_item_duel_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.allies[1]
	battle.units = [caster, target]
	battle.active = caster
	battle._moved = false
	for unit: Dictionary in battle.units:
		unit.hp = 10000
		unit.max_hp = 10000
		unit.atk = 1
		unit.def = 10000
		unit.status = 0
		unit.status_turns = {}
		unit.erase("status_slots")
	caster.status = 1 << 13
	target.immunity = 1 << 26
	var completions := [0]
	var count_completion := func() -> void: completions[0] += 1
	battle._unit_turn_done.connect(count_completion)
	GameState.add_item(8089, 1)
	var count_before := GameState.item_count(8089)
	battle._state = "menu"
	battle._on_item_pressed()
	battle._choose_battle_item(8089)
	_check("auto_item_duel_busy_during_action", battle._state, "busy")
	battle._on_cancel()
	_check("auto_item_duel_cancel_does_not_reopen_commands", battle._state, "busy")
	_check("auto_item_duel_consumed_once", GameState.item_count(8089), count_before - 1)
	target.alive = false
	await get_tree().create_timer(0.4).timeout
	_check("auto_item_duel_turn_completed_once", completions[0], 1)
	target.alive = true
	caster.status = 0
	GameState.add_item(8089, 1)
	battle._state = "menu"
	battle._choose_battle_item(8089)
	_check("auto_item_without_duel_completed_once", completions[0], 2)
	caster.status = 1 << 13
	GameState.add_item(8089, 1)
	battle._state = "menu"
	battle._choose_battle_item(8089)
	_check("auto_item_duel_busy_before_cleanup", battle._state, "busy")
	battle._cleanup()
	await get_tree().create_timer(0.4).timeout
	_check("auto_item_duel_cleanup_no_stale_completion", completions[0], 2)
	battle._unit_turn_done.disconnect(count_completion)

func _test_death_match_item_and_cleanup(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a19_item_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.allies[1]
	battle.active = caster
	battle._state = "busy"
	caster.hp = 1
	caster.eva = 1
	caster.status = 1 << 13
	target.hp = 1
	target.hit = 1000
	GameState.add_item(6001, 1)
	var count_before := GameState.item_count(6001)
	var oracle := TksRandom.new()
	var seed_value := 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(target, caster, 1.0, oracle) > 0:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._use_battle_item_on(6001, target)
	_check("a19_item_heals_before_duel", int(target.hp), 11)
	_check("a19_item_consumed_before_duel", GameState.item_count(6001), count_before - 1)
	_check("a19_item_target_attacks_caster", bool(caster.alive), false)
	battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	target = battle.allies[1]
	battle.active = caster
	battle._state = "busy"
	caster.hp = 1
	caster.status = (1 << 13) | (1 << 17)
	target.hp = 1
	GameState.add_item(6001, 1)
	await battle._use_battle_item_on(6001, target)
	_check("a19_confusion_skips_duel", [caster.hp, target.hp], [1, 11])
	battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	battle.active = caster
	battle._state = "busy"
	caster.hp = 1
	caster.atk = 10000
	caster.def = 1
	caster.hit = 1000
	caster.eva = 1
	caster.status = 1 << 13
	GameState.add_item(6001, 1)
	seed_value = 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(caster, caster, 1.0, oracle) >= 11:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._use_battle_item_on(6001, caster)
	_check("a19_self_target_does_not_loop_forever", [caster.hp, caster.alive], [0, false])
	battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	target = battle.enemies[0]
	caster.hp = 100
	target.hp = 100
	caster.atk = 1
	target.atk = 1
	caster.def = 10000
	target.def = 10000
	battle._death_match(caster, target)
	var hp_at_cleanup := [caster.hp, target.hp]
	battle._cleanup()
	await get_tree().create_timer(0.4).timeout
	_check("a19_duel_stops_after_cleanup", [caster.hp, target.hp], hp_at_cleanup)

func _test_death_match_attack_and_skill(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a20_attack_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	caster.character = {}
	target.character = {}
	caster.status = 1 << 13
	caster.hp = 1
	caster.atk = 1
	caster.hit = 1000
	caster.eva = 1
	target.hp = 100
	target.def = 10000
	target.hit = 1000
	target.eva = 1
	var oracle := TksRandom.new()
	var seed_value := 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(caster, target, 1.0, oracle) > 0 \
				and BattleRules.roll_damage(target, caster, 1.0, oracle) > 0:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._attack(caster, target)
	_check("a20_attack_then_death_match", [caster.alive, target.hp], [false, 99])
	battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	target = battle.enemies[0]
	caster.character = {}
	target.character = {}
	caster.hp = 1
	caster.atk = 10000
	caster.hit = 1000
	target.hp = 1
	target.def = 1
	target.eva = 1
	battle.active = caster
	var shape := GameData.skill_kon_shape(15, 130)
	_check("a20_skill_130_original_kon_damage", int(shape.get("hp_damage", 0)), 2150)
	battle._pending_skill = {"id": 130, "name": "浴血奋战", "cost": 0, "shape": shape, "status": 0}
	seed_value = 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(caster, target, 1.0, oracle) > 0:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._execute_skill(target)
	_check("a20_skill_130_effect_precedes_duel", [caster.alive, target.alive], [true, false])
	battle._cleanup()

	for confused in [false, true]:
		OS.set_environment("SANGUO_BATTLE_COUNT", "1")
		battle._setup_battle(101)
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		caster = battle.allies[0]
		target = battle.enemies[0]
		caster.character = {}
		target.character = {}
		caster.hp = 1
		caster.atk = 1
		caster.hit = 1000
		caster.eva = 1
		caster.status = (1 << 17) if confused else 0
		target.hp = 5000
		target.def = 10000
		target.eva = 1
		target.hit = 1000
		battle.active = caster
		battle._pending_skill = {"id": 130, "name": "浴血奋战", "cost": 0, "shape": shape, "status": 0}
		seed_value = 0
		while true:
			oracle.reseed(seed_value)
			if BattleRules.roll_damage(caster, target, 1.0, oracle) > 0 \
					and BattleRules.roll_damage(target, caster, 1.0, oracle) > 0:
				break
			seed_value += 1
		battle._rng.reseed(seed_value)
		await battle._execute_skill(target)
		_check("a20_skill_130_initial_effect_" + str(confused), int(target.hp) < 5000, not confused)
		_check("a20_skill_130_confusion_guard_" + str(confused), bool(caster.alive), confused)
		battle._cleanup()

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	caster = battle.allies[0]
	target = battle.enemies[0]
	battle.active = caster
	var turn_signals: Array = []
	var on_turn_done := func() -> void: turn_signals.append(true)
	battle._unit_turn_done.connect(on_turn_done)
	var hp_before := int(target.hp)
	battle._execute_attack(target)
	battle._cleanup()
	await get_tree().create_timer(1.0).timeout
	_check("a20_cleanup_cancels_pending_attack", int(target.hp), hp_before)
	_check("a20_cleanup_does_not_signal_old_turn", turn_signals.size(), 0)
	battle._unit_turn_done.disconnect(on_turn_done)

func _test_broken_weapon_attack(battle: BattleScene) -> void:
	var stats := {"atk": 101, "status": 1}
	_check("a12_broken_weapon_minus_30_percent", BattleRules.stat(stats, "atk"), 71)
	stats.status = 1 | (1 << 5) | (1 << 24)
	_check("a12_attack_statuses_use_original_base", BattleRules.stat(stats, "atk"), 86)
	stats.status = 1 << 28
	_check("a12_charm_does_not_raise_attack", BattleRules.stat(stats, "atk"), 101)
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("a12_ai_fixture", false, "cannot set up battle 101")
		return
	var attacker: Dictionary = battle.enemies[0]
	var target: Dictionary = battle.allies[0]
	for unit: Dictionary in battle.units:
		unit.alive = unit == attacker or unit == target
	attacker.status = 1
	attacker.skills = []
	attacker.atk = 100
	attacker.hit = 100
	target.hp = 1000
	target.max_hp = 1000
	target.eva = 0
	target.def = 10
	target.character = {}
	target.battle_record = {}
	battle._move_unit_to_cell(attacker, Vector2i(10, 10))
	battle._move_unit_to_cell(target, Vector2i(11, 10))
	battle.active = attacker
	var oracle := TksRandom.new()
	var seed_value := 0
	while true:
		oracle.reseed(seed_value)
		if BattleRules.roll_damage(attacker, target, 1.0, oracle) > 0:
			break
		seed_value += 1
	battle._rng.reseed(seed_value)
	await battle._ai_turn(attacker)
	_check("a12_broken_weapon_ai_zero_score_does_not_attack", int(target.hp), 1000)
	battle._cleanup()

func _test_movement_skills(battle: BattleScene) -> void:
	var unit := {"mov": 5, "status": 0, "battle_flags": 0}
	_check("a09_move_base", BattleRules.stat(unit, "mov"), 5)
	unit.battle_flags = 0x100
	_check("a09_lock_reduces_by_one", BattleRules.stat(unit, "mov"), 4)
	unit.battle_flags = 0x300
	_check("a09_lock_and_teleport_stack", BattleRules.stat(unit, "mov"), 9)
	unit.status = (1 << 4) | (1 << 9)
	_check("a09_movement_statuses_stack", BattleRules.stat(unit, "mov"), 9)
	unit.mov = 1
	unit.battle_flags = 0x100
	unit.status = 1 << 4
	_check("a09_movement_minimum", BattleRules.stat(unit, "mov"), 1)
	unit.mov = 9
	unit.battle_flags = 0x200
	unit.status = 1 << 9
	_check("a09_movement_maximum", BattleRules.stat(unit, "mov"), 10)

	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	if not battle._setup_battle(101):
		OS.unset_environment("SANGUO_BATTLE_COUNT")
		_report("a09_skill_fixture", false, "cannot set up battle 101")
		return
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	var caster: Dictionary = battle.allies[0]
	var shape := GameData.skill_kon_shape(16, 194)
	_check("a09_original_lock_all_factions", [shape.whole_field, shape.faction], [true, 2])
	var skill := {"id": 194, "name": "锁足", "shape": shape, "status": 0}
	var before := battle.units.map(func(entry: Dictionary) -> int: return int(entry.status))
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a09_lock_applies_to_all_units", battle.units.all(func(entry: Dictionary) -> bool:
		return (int(entry.get("battle_flags", 0)) & 0x100) != 0), true)
	_check("a09_lock_does_not_add_status", battle.units.map(func(entry: Dictionary) -> int:
		return int(entry.status)), before)
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a09_lock_is_not_cumulative", BattleRules.stat(caster, "mov"),
		clampi(int(caster.mov) - 1, 1, 10))
	skill.id = 195
	skill.shape = GameData.skill_kon_shape(16, 195)
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a09_teleport_applies_to_all_units", battle.units.all(func(entry: Dictionary) -> bool:
		return (int(entry.get("battle_flags", 0)) & 0x300) == 0x300), true)
	battle._cleanup()
	var fixture: Dictionary = battle.battle_data.duplicate(true)
	fixture.enemy_ids = [1, 0, 2]
	fixture.enemy_flags = [0x100, 0, 0x200]
	battle.battle_data = fixture
	OS.set_environment("SANGUO_BATTLE_COUNT", "3")
	battle._create_units()
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	_check("a09_enemy_flags_follow_original_slot", battle.enemies.map(func(entry: Dictionary) -> int:
		return int(entry.battle_flags)), [0x100, 0x200])
	_check("a09_party_flags_start_clear", battle.allies.all(func(entry: Dictionary) -> bool:
		return int(entry.battle_flags) == 0), true)
	var summon := battle._make_summon_unit(115, 1)
	_check("enemy_summon_preserves_status_resistance", [summon.status_resistances[21], summon.immunity & (1 << 21)], [100, 1 << 21])
	_check("a09_summon_flags_start_clear", int(summon.battle_flags), 0)
	(summon.node as Node).queue_free()
	battle._cleanup()
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	_check("a09_flags_reset_next_battle", battle.units.all(func(entry: Dictionary) -> bool:
		return int(entry.battle_flags) == 0), true)
	battle._cleanup()
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("enemy_move_skill_fixture", false, "cannot set up battle 101")
		return
	var enemy: Dictionary = battle.enemies[0]
	var ally: Dictionary = battle.allies[0]
	var saved_grid := battle.grid.duplicate()
	var saved_obstacles := battle._obstacle_cells.duplicate()
	var saved_traps := battle._trap_cells.duplicate(true)
	var saved_units: Array[Dictionary] = []
	for current: Dictionary in battle.units:
		saved_units.append({
			"unit": current,
			"alive": bool(current["alive"]),
			"cell": current["cell"],
			"mov": int(current.get("mov", 1)),
			"character": current.get("character", {}).duplicate(true),
			"battle_record": current.get("battle_record", {}).duplicate(true),
		})
		current["alive"] = false
	enemy["alive"] = true
	ally["alive"] = true
	enemy["battle_record"]["passive1"] = 304
	enemy["battle_record"]["passive2"] = 343
	enemy["reaction_group"] = 0
	enemy["reaction_trigger"] = 0
	var reaction := BattleRules.reaction_profile(enemy)
	_check("enemy_reaction_skill_reads_equipped_passive",
		[int(reaction.get("group", -1)), int(reaction.get("chance", -1))], [1, 60])
	_check("enemy_mp_move_skill_343_is_resolved",
		BattleRules.passive_value(enemy, "move_mp", "pct", 0), 4)
	enemy["mp"] = 100
	enemy["max_mp"] = 1000
	battle._apply_move_regen(enemy, 2)
	_check("enemy_mp_move_skill_343_restores_per_step", int(enemy["mp"]), 180)

	enemy["battle_record"]["passive2"] = 335
	enemy["mov"] = 1
	battle.grid.resize(1024)
	battle.grid.fill(1)
	battle._obstacle_cells.clear()
	battle._trap_cells.clear()
	battle._move_unit_to_cell(enemy, Vector2i(10, 10))
	battle._move_unit_to_cell(ally, Vector2i(20, 20))
	battle._update_occupied()
	var start_cell: Vector2i = enemy["cell"]
	await battle._ai_extra_movement(enemy, battle._battle_generation)
	_check("enemy_extra_move_skill_moves_after_action", enemy["cell"] != start_cell, true)
	enemy["battle_record"]["passive1"] = 321
	battle._rewards.reset()
	battle._award_exploration_reward(enemy)
	_check("enemy_exploration_reward_does_not_leak_to_party_id",
		[battle._rewards.personal_exp.size(), battle._rewards.personal_jp.size()], [0, 0])
	var ally_skill_slots := [-1, -1, -1, -1, 321, -1]
	ally["character"] = {"passives": [321, -1], "skill_slots": ally_skill_slots}
	ally["max_hp"] = 1000
	ally["hp"] = 1000
	battle._trap_cells.append({
		"cell": ally["cell"], "kind": 1, "skill_id": 4, "ally": false,
	})
	await battle._check_trap(ally, ally["cell"], false)
	var ally_id := int(ally["id"])
	_check("explore_trap_awards_personal_experience",
		[int(ally["hp"]), int(battle._rewards.personal_exp.get(ally_id, 0))],
		[int(ally["max_hp"]) - 30, 50])
	ally["character"]["passives"] = [322, -1]
	ally_skill_slots[4] = 322
	ally["character"]["skill_slots"] = ally_skill_slots
	battle._award_exploration_reward(ally)
	_check("explore_tier_two_adds_personal_jp",
		[int(battle._rewards.personal_exp.get(ally_id, 0)),
		int(battle._rewards.personal_jp.get(ally_id, 0))], [150, 5])
	ally["character"]["passives"] = [323, -1]
	ally_skill_slots[4] = 323
	ally["character"]["skill_slots"] = ally_skill_slots
	battle._award_exploration_reward(ally)
	_check("explore_tier_three_adds_personal_jp",
		[int(battle._rewards.personal_exp.get(ally_id, 0)),
		int(battle._rewards.personal_jp.get(ally_id, 0))], [300, 15])

	battle.grid = saved_grid
	battle._obstacle_cells = saved_obstacles
	battle._trap_cells = saved_traps
	for saved: Dictionary in saved_units:
		var current: Dictionary = saved.unit
		current["alive"] = bool(saved.alive)
		current["mov"] = int(saved.mov)
		current["character"] = saved.character
		current["battle_record"] = saved.battle_record
		battle._move_unit_to_cell(current, saved.cell)
	battle._update_occupied()
	battle._cleanup()

func _test_empty_skill_center(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("skill_empty_center_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var ally: Dictionary = battle.allies[1]
	caster.mp = 1000
	ally.hp = 1
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(ally, Vector2i(12, 10))
	battle._effect_terrain[10 * 32 + 12] = 0
	battle.active = caster
	battle._choose_skill(11)
	var center := Vector2i(11, 10)
	_check("skill_empty_center_selectable", battle.overlay.targets.has(center), true)
	await battle._on_board_click(center)
	_check("skill_empty_center_heals_nearby_ally", int(ally.hp) > 1, true)
	battle._cleanup()

func _test_automatic_skill_center(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("skill_automatic_center_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var ally: Dictionary = battle.allies[1]
	var enemy: Dictionary = battle.enemies[0]
	battle.active = caster
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(ally, Vector2i(15, 15))
	battle._move_unit_to_cell(enemy, Vector2i(20, 20))
	caster.mp = 1000
	caster.hp = 1
	ally.hp = 1
	_check("skill_89_zero_range_and_radius", [
		int(GameData.skill_kon_shape(0, 89).range),
		int(GameData.skill_kon_shape(0, 89).aoe_radius),
	], [0, 0])
	await battle._choose_skill(89)
	_check("skill_89_automatic_self_heal", int(caster.hp) > 1, true)
	_check("skill_89_does_not_heal_other", int(ally.hp), 1)
	caster.hp = 1
	caster.mp = 1000
	_check("skill_117_negative_range_and_radius", [
		int(GameData.skill_kon_shape(0, 117).range),
		int(GameData.skill_kon_shape(0, 117).aoe_radius),
	], [-2, -2])
	await battle._choose_skill(117)
	_check("skill_117_automatic_heals_distant_ally", int(ally.hp) > 1, true)
	_check("skill_117_excludes_caster", int(caster.hp), 1)
	caster.mp = 1000
	enemy.alive = false
	var mp_before := int(caster.mp)
	var mp_cost := int(battle._skill_cost_for(118).mp)
	await battle._choose_skill(118)
	_check("skill_118_automatic_without_targets", int(caster.last_skill), 118)
	_check("skill_118_cost_without_targets", int(caster.mp), mp_before - mp_cost)
	battle._cleanup()

func _test_original_healing(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "2")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("original_healing_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var ally: Dictionary = battle.allies[1]
	var protected: Dictionary = battle.allies[2]
	var enemy: Dictionary = battle.enemies[0]
	var dead: Dictionary = battle.enemies[1]
	for unit: Dictionary in battle.units:
		unit.max_hp = 100
		unit.hp = 50
		unit.max_mp = 40
		unit.mp = 5
		unit.status = 0
	caster.hp = 10
	ally.hp = 95
	ally.mp = 39
	protected.status = 1 << 10
	dead.alive = false
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(ally, Vector2i(11, 10))
	battle._move_unit_to_cell(protected, Vector2i(12, 10))
	battle._move_unit_to_cell(enemy, Vector2i(13, 10))
	battle._move_unit_to_cell(dead, Vector2i(14, 10))
	battle._rewards.reset()
	var shape := GameData.skill_kon_shape(0, 117)
	var skill := {"id": 117, "name": "神并天地", "shape": shape, "heal": true, "status": 0}
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a08_117_original_target_hp", [caster.hp, ally.hp, protected.hp, enemy.hp, dead.hp], [10, 100, 50, 100, 50])
	_check("a08_117_original_target_mp", [caster.mp, ally.mp, protected.mp, enemy.mp, dead.mp], [5, 40, 5, 40, 5])
	_check("a08_117_nominal_healing_exp", int(battle._rewards.personal_exp.get(0, 0)), 34)
	shape = GameData.skill_kon_shape(132, 117)
	_check("a08_117_variant_shape", [shape.range, shape.aoe_radius, shape.hp_restore, shape.mp_restore], [-1, -1, 1050, 0])
	for unit: Dictionary in [caster, ally, enemy]:
		unit.hp = 50
		unit.mp = 5
	battle._rewards.reset()
	skill.shape = shape
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a08_variant_includes_self_and_enemy", [caster.hp, ally.hp, enemy.hp], [100, 100, 100])
	_check("a08_variant_does_not_restore_mp", [caster.mp, ally.mp, enemy.mp], [5, 5, 5])
	_check("a08_variant_healing_exp", int(battle._rewards.personal_exp.get(0, 0)), 18)
	_check("healing_percent_truncates_to_zero", BattleRules.kon_resource_amount(1035, 1), 0)
	shape = GameData.skill_kon_shape(0, 92)
	caster.hp = 50
	caster.mp = 0
	battle._rewards.reset()
	skill = {"id": 92, "name": "回气", "shape": shape, "heal": true, "status": 0}
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("mp_only_heal_does_not_restore_hp", [caster.hp, caster.mp], [50, 40])
	_check("mp_only_heal_nominal_exp", int(battle._rewards.personal_exp.get(0, 0)), 7)
	caster.max_hp = 32767
	caster.hp = 32000
	caster.max_mp = 32767
	caster.mp = 32000
	battle._rewards.reset()
	skill = {"id": 117, "name": "神并天地", "shape": GameData.skill_kon_shape(132, 117), "heal": true, "status": 0}
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("a13_high_hp_heal_saturates_without_death", [caster.hp, caster.alive], [32767, true])
	battle._apply_public_dice_effect(caster, caster, 242, {"hp_restore": 100, "mp_restore": 1050})
	_check("a13_dice_high_mp_saturates", [caster.hp, caster.mp, caster.alive], [32767, 32767, true])
	caster.hp = 33000
	caster.mp = 33000
	shape = GameData.skill_kon_shape(0, 117).duplicate()
	shape.range = -1
	shape.aoe_radius = -1
	skill.shape = shape
	battle._rewards.reset()
	battle._resolve_skill_effects(caster, caster, skill, {}, [])
	_check("healing_does_not_reduce_above_max", [caster.hp, caster.mp, caster.alive], [33000, 33000, true])
	battle._apply_public_dice_effect(caster, caster, 242, {"hp_restore": 100, "mp_restore": 100})
	_check("dice_healing_does_not_reduce_above_max", [caster.hp, caster.mp, caster.alive], [33000, 33000, true])
	battle._cleanup()

func _test_swap_selection(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("a09_swap_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var first: Dictionary = battle.allies[1]
	var second: Dictionary = battle.allies[2]
	var outside: Dictionary = battle.enemies[0]
	caster.id = 16
	caster.warpc_id = 16
	caster.mp = 100
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(first, Vector2i(14, 14))
	battle._move_unit_to_cell(second, Vector2i(10, 12))
	battle._move_unit_to_cell(outside, Vector2i(19, 10))
	battle.active = caster
	battle._choose_skill(196)
	_check("a09_swap_includes_caster_and_radius_eight", battle._targets.has(caster) and battle._targets.has(first), true)
	_check("a09_swap_excludes_radius_nine", battle._targets.has(outside), false)
	await battle._on_board_click(first.cell)
	_check("a09_swap_first_selection_no_cost", [int(caster.mp), battle._targets.has(first)], [100, false])
	battle._on_cancel()
	_check("a09_swap_cancel_second_restores_first", [battle._targets.has(first), battle._pending_skill.has("swap_first")], [true, false])
	await battle._on_board_click(first.cell)
	await battle._on_board_click(second.cell)
	_check("a09_swap_selected_units", [first.cell, second.cell, caster.cell], [Vector2i(10, 12), Vector2i(14, 14), Vector2i(10, 10)])
	_check("a09_swap_occupancy", [battle._unit_at(Vector2i(10, 12)).id, battle._unit_at(Vector2i(14, 14)).id], [first.id, second.id])
	_check("a09_swap_cost_once", int(caster.mp), 70)
	battle._cleanup()

func _test_obstacle_selection(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("a09_obstacle_fixture", false, "cannot set up battle 101")
		return
	var caster: Dictionary = battle.allies[0]
	var occupied: Dictionary = battle.allies[1]
	caster.id = 16
	caster.warpc_id = 16
	caster.mp = 100
	var other_index := 0
	for unit: Dictionary in battle.units:
		if unit == caster or unit == occupied:
			continue
		battle._move_unit_to_cell(unit, Vector2i(20 + other_index % 8, 20 + other_index / 8))
		other_index += 1
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(occupied, Vector2i(11, 10))
	battle.active = caster
	battle._choose_skill(197)
	_check("a09_obstacle_empty_radius_four", battle.overlay.targets.has(Vector2i(14, 10)), true)
	_check("a09_obstacle_excludes_radius_five", battle.overlay.targets.has(Vector2i(15, 10)), false)
	_check("a09_obstacle_excludes_occupied", battle.overlay.targets.has(occupied.cell), false)
	battle._on_cancel()
	_check("a09_obstacle_cancel_no_cost", [int(caster.mp), battle._state], [100, "menu"])
	battle._choose_skill(197)
	await battle._on_board_click(Vector2i(14, 10))
	_check("a09_obstacle_places_selected_cell", battle._obstacle_cells.has(Vector2i(14, 10)), true)
	_check("a09_obstacle_blocks_navigation", battle._cell_walkable(Vector2i(14, 10)), false)
	_check("a09_obstacle_does_not_block_occupied_cell", battle._obstacle_cells.has(occupied.cell), false)
	_check("a09_obstacle_cost_once", int(caster.mp), 70)
	var cell := Vector2i(15, 10)
	var index := cell.y * 32 + cell.x
	var original_grid: Array = GameData.warway(battle.map_id).grid
	var original_value := int(original_grid[index])
	battle.grid[index] = original_value
	battle._set_obstacle(cell, 2)
	_check("a09_obstacle_encoded_level", int(battle.grid[index]), 242)
	_check("a09_obstacle_grid_is_battle_copy", int(original_grid[index]), original_value)
	battle._distance_field(Vector2i(14, 10))
	_check("a09_obstacle_blocks_distance_field", battle._distance_field(Vector2i(14, 10)).has(cell), false)
	for tick in 12:
		battle._age_obstacles()
	_check("a09_obstacle_penultimate_tick", [int(battle.grid[index]), battle._cell_walkable(cell)], [254, false])
	battle._age_obstacles()
	_check("a09_obstacle_expires_to_ground", battle._cell_walkable(cell), true)
	_check("a09_obstacle_expiry_refreshes_navigation", battle._distance_field(Vector2i(14, 10)).has(cell), true)
	battle._set_obstacle(cell, 2)
	battle._age_obstacles()
	battle._set_obstacle(cell, 1)
	_check("a09_obstacle_recast_replaces_duration", [int(battle.grid[index]), battle._obstacle_cells.count(cell)], [243, 1])
	battle._set_obstacle(cell, 245)
	battle._age_obstacles()
	_check("a09_obstacle_signed_byte_permanent", [int(battle.grid[index]), battle._cell_walkable(cell)], [255, false])
	battle._set_obstacle(cell, 117)
	_check("a09_obstacle_byte_wrap", [int(battle.grid[index]), battle._cell_walkable(cell)], [127, true])
	var enemy: Dictionary = battle.enemies[0]
	battle._move_unit_to_cell(enemy, Vector2i(10, 11))
	caster.mp = 100
	caster.warpc_id = 0
	caster.skills = [197, 101]
	var decision := BattleAI.choose_skill(caster, enemy, battle.units, TksRandom.new())
	_check("a09_obstacle_ai_keeps_other_candidate", int(decision.get("skill", {}).get("id", -1)), 101)
	caster.skills = [197]
	_check("a09_obstacle_ai_zero_score", BattleAI.choose_skill(caster, enemy, battle.units, TksRandom.new()).is_empty(), true)
	_check("a09_obstacle_ai_not_movement_reach", BattleAI.skill_reach(caster), 0)
	battle._cleanup()

func _test_debate_skills(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "2")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready or battle.enemies.size() < 2:
		_report("debate_fixture", false, "cannot set up two enemies")
		return
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var second: Dictionary = battle.enemies[1]
	for skill_id in [172, 173, 174, 175]:
		var threshold: int = (176 - skill_id) * 10 + 30
		_check("debate_%d_threshold_below" % skill_id, BattleRules.debate_succeeds(skill_id, 10, true, threshold - 1), true)
		_check("debate_%d_threshold_equal" % skill_id, BattleRules.debate_succeeds(skill_id, 10, true, threshold), false)
		_check("debate_%d_normal_zero_roll" % skill_id, BattleRules.debate_succeeds(skill_id, 10, false, 0), false)
	caster.level = 250
	battle._random_encounter = false
	var initial_status := int(target.status)
	for skill_id in [172, 173, 174, 175]:
		await battle._special_skill(caster, target, skill_id)
	_check("debate_normal_battle_resisted", [target.alive, target.ally, int(target.status), battle._negotiated_victory],
		[true, false, initial_status, false])
	battle._random_encounter = true
	await battle._special_skill(caster, target, 172)
	_check("debate_persuasion_removes_without_reward", [target.alive, int(target.hp), battle._rewards.exp_pool], [false, 0, 0])
	await battle._special_skill(caster, second, 173)
	_check("debate_defection_changes_side", [second.alive, second.ally, second.ai_controlled, second.battle_faction,
		battle.enemies.has(second), battle.allies.has(second)], [true, true, true, 20, false, true])
	battle._rewards.exp_pool = 10
	battle._rewards.gold_pool = 20
	battle._rewards.personal_exp[0] = 5
	await battle._special_skill(caster, second, 174)
	_check("debate_reconciliation_clears_rewards", [battle._negotiated_victory, battle._rewards.exp_pool,
		battle._rewards.gold_pool, battle._rewards.personal_exp.is_empty()], [true, 0, 0, true])
	_check("debate_reconciliation_ends_battle", await battle._battle_loop(), 1)
	battle._random_encounter = false
	battle._cleanup()

func _test_debate_reinforcement(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "2")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready or battle.enemies.is_empty():
		_report("reinforcement_fixture", false, "cannot set up battle")
		return
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var fixture := battle.battle_data.duplicate(true)
	fixture.enemy_ids = [0, 2, 3, 4, 5]
	fixture.enemy_lv = [0, 20, 0, 10, 0]
	fixture.enemy_power = [0, 0, 1, 0, 0]
	fixture.enemy_flags = [0, 0, 0, 0, 0x300]
	fixture.enemy_lv_range = [0, 0, 0, 0, 0, 0, 0, 0, 12, 12]
	fixture.enemy_delay = [0, 0, 0, 0, 1]
	battle.battle_data = fixture
	battle._encounter_level_basis = 0
	battle._encounter_leader_level = 500
	battle.grid.fill(255)
	for x in 32:
		battle.grid[2 * 32 + x] = 1
	var before := battle.enemies.size()
	battle._random_encounter = true
	caster.level = 500
	await battle._special_skill(caster, target, 175)
	_check("reinforcement_skill_adds_unit", battle.enemies.size(), before + 1)
	for i in 5:
		_check("reinforcement_repeat_%d" % i, battle._add_reinforcement(), true)
	var added: Array = battle.enemies.slice(before)
	_check("reinforcement_six_limit", [battle._reinforcement_count, battle._add_reinforcement(), battle.enemies.size()], [6, false, before + 6])
	_check("reinforcement_original_slot_data", added.all(func(unit: Dictionary) -> bool:
		return int(unit.source_enemy_slot) == 4 and int(unit.id) == 5 and int(unit.level) == 12 \
			and int(unit.battle_flags) == 0x300 and int(unit.battle_faction) == 0), true)
	_check("reinforcement_cells_are_walkable", added.all(func(unit: Dictionary) -> bool:
		return battle._cell_walkable(unit.cell) and battle._unit_at(unit.cell) == unit), true)
	battle._reinforcement_count = 0
	fixture.enemy_ids = [0, 2, 3, 4, 0]
	_check("reinforcement_no_candidate", battle._add_reinforcement(), false)
	fixture.enemy_ids[4] = 5
	battle.grid.fill(255)
	_check("reinforcement_no_empty_cell", battle._add_reinforcement(), false)
	battle._random_encounter = false
	battle._cleanup()

func _test_summon_selection(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("summon_selection_fixture", false, "cannot set up battle")
		return
	var caster: Dictionary = battle.allies[0]
	var occupied: Dictionary = battle.allies[1]
	var character_id := -1
	for id in 527:
		var shape := GameData.skill_kon_shape(id, 224)
		if int(shape.get("range", 0)) == 2 and int(shape.get("cell_type", -1)) == 2:
			character_id = id
			break
	if character_id < 0:
		_report("summon_selection_record", false, "no matching original record")
		battle._cleanup()
		return
	caster.id = character_id
	caster.mp = 100
	var beasts_before := GameState.get_counter(GameState.COUNTER_BEASTS)
	GameState.add_counter(GameState.COUNTER_BEASTS, 10)
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(occupied, Vector2i(11, 10))
	battle.active = caster
	var blocked := Vector2i(10, 12)
	battle.grid[blocked.y * 32 + blocked.x] = 255
	var ai_caster: Dictionary = caster.duplicate()
	ai_caster.id = character_id - 35
	ai_caster.warpc_id = character_id
	ai_caster.skills = [224]
	var enemy: Dictionary = battle.enemies[0]
	battle._move_unit_to_cell(enemy, Vector2i(10, 11))
	_check("summon_ai_zero_score", BattleAI.choose_skill(ai_caster, enemy, battle.units, TksRandom.new()).is_empty(), true)
	_check("summon_ai_zero_score_not_reach", BattleAI.skill_reach(ai_caster), 0)
	ai_caster.skills = [224, 101]
	var ai_decision := BattleAI.choose_skill(ai_caster, enemy, battle.units, TksRandom.new())
	_check("summon_ai_other_candidate", int(ai_decision.get("skill", {}).get("id", -1)), 101)
	_check("summon_ai_uses_warpc_shape", ai_decision.get("skill", {}).get("shape", {}), GameData.skill_kon_shape(character_id, 101))
	_check("summon_ai_exception_not_suppressed", BattleAI._zero_score_summon({"id": 31, "warpc_id": 66}, 222), false)
	battle._choose_skill(224)
	_check("summon_select_two_cell_boundary", battle.overlay.targets.has(blocked), true)
	_check("summon_select_outside_range", battle.overlay.targets.has(Vector2i(10, 13)), false)
	_check("summon_select_occupied", battle.overlay.targets.has(occupied.cell), false)
	var resources_before := GameState.get_counter(GameState.COUNTER_BEASTS)
	battle._on_cancel()
	_check("summon_cancel_no_cost", [caster.mp, GameState.get_counter(GameState.COUNTER_BEASTS)], [100, resources_before])
	battle._choose_skill(224)
	await battle._on_board_click(occupied.cell)
	_check("summon_invalid_cell_no_cost", [caster.mp, battle._state], [100, "select_cell"])
	var count := battle.units.size()
	await battle._on_board_click(blocked)
	_check("summon_uses_selected_blocked_cell", [battle.units.size(), battle.units.back().cell], [count + 1, blocked])
	_check("summon_selected_cost_once", [caster.mp, GameState.get_counter(GameState.COUNTER_BEASTS)], [50, resources_before - 2])
	battle._cleanup()
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	ready = battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if ready:
		caster = battle.allies[0]
		caster.id = character_id
		caster.mp = 100
		battle._move_unit_to_cell(caster, Vector2i(10, 10))
		battle.active = caster
		battle._choose_skill(224)
		var turn_signals: Array = []
		var on_turn_done := func() -> void: turn_signals.append(true)
		battle._unit_turn_done.connect(on_turn_done)
		battle._on_board_click(Vector2i(10, 12))
		battle._cleanup()
		await get_tree().create_timer(1.0).timeout
		_check("summon_cleanup_cancels_pending_action", [battle.units.size(), turn_signals.size()], [0, 0])
		battle._unit_turn_done.disconnect(on_turn_done)
	else:
		_report("summon_cleanup_fixture", false, "cannot set up battle")
	GameState.add_counter(GameState.COUNTER_BEASTS, beasts_before - GameState.get_counter(GameState.COUNTER_BEASTS))

func _test_dynamic_battle_slots(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "2")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("dynamic_battle_slots_fixture", false, "cannot set up battle")
		return
	var initial := battle.units.size()
	_check("dynamic_slots_initial_contiguous", battle.units.map(
		func(unit: Dictionary) -> int: return int(unit.battle_slot)), range(initial))
	var fixture := battle.battle_data.duplicate(true)
	for key in ["enemy_ids", "enemy_lv", "enemy_power", "enemy_flags", "enemy_delay"]:
		fixture[key] = []
		fixture[key].resize(18)
		fixture[key].fill(0)
	fixture.enemy_lv_range = []
	fixture.enemy_lv_range.resize(36)
	fixture.enemy_lv_range.fill(0)
	var reinforcement_slot := initial + 2
	fixture.enemy_ids[reinforcement_slot] = 5
	battle.battle_data = fixture
	battle.grid.fill(1)
	_check("dynamic_slots_first_reinforcement", battle._add_reinforcement(), true)
	var first: Dictionary = battle.units.back()
	_check("dynamic_slots_reinforcement_reserves_summons", int(first.battle_slot), reinforcement_slot)
	_check("dynamic_slots_source_is_new_slot", int(first.next_time),
		BattleRules._signed_word(310 - int(first.spd)))
	_check("dynamic_slots_second_reinforcement", battle._add_reinforcement(), true)
	var second: Dictionary = battle.units.back()
	_check("dynamic_slots_source_reads_prior_reinforcement", int(second.next_time),
		BattleRules._signed_word(310 - int(first.spd)))
	var caster: Dictionary = battle.allies[0]
	battle._summon_units(caster, 224)
	var summon: Dictionary = battle.units.back()
	_check("dynamic_slots_summon_first_slot", int(summon.battle_slot), initial)
	battle._summon_units(caster, 225)
	var summon_two: Dictionary = battle.units.back()
	_check("dynamic_slots_summon_second_slot", int(summon_two.battle_slot), initial + 1)
	var count := battle.units.size()
	battle._summon_units(caster, 226)
	_check("dynamic_slots_third_summon_rejected", battle.units.size(), count)
	fixture.enemy_ids[reinforcement_slot] = 0
	fixture.enemy_ids[initial] = 5
	_check("dynamic_slots_summon_source_reinforcement", battle._add_reinforcement(), true)
	_check("dynamic_slots_reads_live_summon_speed", int(battle.units.back().next_time),
		BattleRules._signed_word(310 - int(summon.spd)))
	battle._remove_unit(summon)
	_check("dynamic_slots_dead_summon_source_reinforcement", battle._add_reinforcement(), true)
	_check("dynamic_slots_retains_dead_summon_speed", int(battle.units.back().next_time),
		BattleRules._signed_word(310 - int(summon.spd)))
	battle._summon_units(caster, 226)
	var replacement: Dictionary = battle.units.back()
	_check("dynamic_slots_reuses_first_summon_slot", int(replacement.battle_slot), initial)
	_check("dynamic_slots_replacement_reinforcement", battle._add_reinforcement(), true)
	_check("dynamic_slots_reads_replacement_speed", int(battle.units.back().next_time),
		BattleRules._signed_word(310 - int(replacement.spd)))
	var original_enemy: Dictionary = battle.enemies[0]
	var original_enemy_slot := int(original_enemy.battle_slot)
	fixture.enemy_ids[initial] = 0
	fixture.enemy_ids[original_enemy_slot] = 5
	battle._remove_unit(original_enemy)
	_check("dynamic_slots_dead_initial_source_reinforcement", battle._add_reinforcement(), true)
	_check("dynamic_slots_retains_dead_initial_speed", int(battle.units.back().next_time),
		BattleRules._signed_word(310 - int(original_enemy.spd)))
	battle._cleanup()
	OS.set_environment("SANGUO_BATTLE_COUNT", "2")
	ready = battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("dynamic_slots_next_battle_fixture", false, "cannot set up next battle")
		return
	_check("dynamic_slots_next_battle_initial_count", battle._initial_battle_slot_count, initial)
	_check("dynamic_slots_next_battle_clears_summon_slot", battle._battle_slots.has(initial), false)
	fixture.enemy_ids[original_enemy_slot] = 0
	fixture.enemy_ids[initial] = 5
	battle.battle_data = fixture
	battle.grid.fill(1)
	_check("dynamic_slots_next_battle_reinforcement", battle._add_reinforcement(), true)
	_check("dynamic_slots_next_battle_empty_source_speed_zero", int(battle.units.back().next_time), 310)
	battle._cleanup()

func _test_obstacle_turn_loop(battle: BattleScene) -> void:
	OS.set_environment("SANGUO_BATTLE_COUNT", "1")
	var ready := battle._setup_battle(101)
	OS.unset_environment("SANGUO_BATTLE_COUNT")
	if not ready:
		_report("a09_obstacle_loop_fixture", false, "cannot set up battle 101")
		return
	var cell := Vector2i(15, 10)
	var index := cell.y * 32 + cell.x
	battle._set_obstacle(cell, 2)
	for unit: Dictionary in battle.units:
		unit.status = 1 << 19
		unit.status_turns = {19: 50}
	battle.turn_limit = 1
	var per_round: int = battle.allies.size() + battle.enemies.size()
	var result := await battle._battle_loop()
	_check("a09_obstacle_loop_result", result, 2)
	_check("a09_obstacle_loop_updates_between_actions", [battle._turn_serial, int(battle.grid[index])],
		[per_round + 1, 242 + per_round])
	battle._cleanup()

func _test_pofengdao(battle: BattleScene) -> void:
	_reset_mulberry_units(battle)
	var target: Dictionary = battle.allies[0]
	var other: Dictionary = battle.allies[1]
	var persistent := GameState.character(int(target.id))
	persistent.skill_slots[4] = 252
	persistent.skill_slots[5] = 333
	persistent.passives = [252, 333]
	target.character = persistent.duplicate(true)
	GameState.apply_battle_character_stats(target.character)
	target.mov = int(target.character.mov)
	target.max_hp = int(target.character.max_hp)
	target.hp = int(target.max_hp)
	other.character.skill_slots[5] = 333
	other.character.passives = [-1, 333]
	GameState.apply_battle_character_stats(other.character)
	other.mov = int(other.character.mov)
	var previous_status := int(target.status)
	var previous_attack_slots: Array = target.character.skill_slots.slice(0, 4)
	var skill := {"id": 140, "name": "泼风刀", "status": 0,
		"shape": {"whole_field": true, "faction": 0}}
	battle._resolve_skill_effects(battle.enemies[0], target, skill, {}, [])
	_check("a18_all_targets_clear_slots", [target.character.skill_slots.slice(4, 6), other.character.skill_slots.slice(4, 6)], [[-1, -1], [-1, -1]])
	_check("a18_preserves_other_slots", target.character.skill_slots.slice(0, 4), previous_attack_slots)
	_check("a18_no_invented_status", int(target.status), previous_status)
	_check("a18_recalculates_move", int(target.mov), int(target.character.base_mov))
	_check("a18_caps_current_hp", int(target.hp), int(target.max_hp))
	_check("a18_persistent_slots_unchanged_in_battle", persistent.skill_slots.slice(4, 6), [252, 333])
	battle._rewards.write_back_party([target])
	_check("a18_slots_written_after_battle", persistent.skill_slots.slice(4, 6), [-1, -1])
	_check("a18_move_written_after_battle", int(persistent.mov), int(target.mov))
	var enemy: Dictionary = battle.enemies[0]
	enemy.battle_record.passive2 = 333
	var before := BattleRules.scaled_enemy_stats(enemy.battle_record, int(enemy.level), int(enemy.enemy_power))
	enemy.mov = before.mov
	battle._clear_battle_passive_slots(enemy)
	_check("a18_enemy_clears_both_slots", [enemy.battle_record.passive1, enemy.battle_record.passive2], [-1, -1])
	_check("a18_enemy_move_recalculated", int(enemy.mov), int(before.mov) - 3)
	var summon := battle._make_summon_unit(115, 1)
	summon.battle_record.passive2 = 333
	battle._clear_battle_passive_slots(summon)
	_check("a18_summon_clears_move_slot", int(summon.battle_record.passive2), -1)
	_check("a18_player_rebuild_clears_innate_enemy_resistance",
		[int(summon.status_resistances[21]), int(summon.get("mp_reduce", 0))], [0, 10])
	summon.battle_record.equip_idx0 = 153
	summon.battle_record.equip_id0 = 301
	summon.battle_record.equip_skill3 = 309
	summon.reaction_trigger = 50
	battle._clear_battle_passive_slots(summon)
	var bare_record: Dictionary = summon.battle_record.duplicate(true)
	bare_record.equip_skill2 = -1
	bare_record.equip_skill3 = -1
	var bare := BattleRules.scaled_enemy_stats(bare_record, int(summon.level), int(summon.enemy_power))
	_check("a18_enemy_42234c_applies_equipment",
		[summon.atk, summon.hit], [int(bare.atk) + 14, int(bare.hit) + 12])
	_check("a18_enemy_42234c_rebuilds_remaining_reaction",
		[summon.get("reaction_group", -1), summon.get("reaction_trigger", -1)], [3, 30])
	summon.battle_record.equip_skill3 = -1
	battle._clear_battle_passive_slots(summon)
	_check("a18_enemy_cleared_group_keeps_inactive_probability",
		[summon.get("reaction_group", -1), summon.get("reaction_trigger", -1)], [0, 30])
	var original_character: Dictionary = target.character
	target.character = original_character.duplicate(true)
	target.character.skill_slots[4] = 299
	target.character.passives = [299, -1]
	GameState.apply_battle_character_stats(target.character)
	target.status_resistances = target.character.status_resistances.duplicate()
	target.immunity = int(target.character.immunity)
	target.status = 0
	target.status_turns = {}
	target.erase("status_slots")
	var status_skill := {"id": 140, "name": "清槽顺序夹具", "status": 1,
		"shape": {"faction": 0, "aoe_radius": 0}}
	battle._resolve_skill_effects(battle.enemies[0], target, status_skill, {}, [])
	_check("a18_current_effect_uses_preclear_resistance",
		[BattleRules.has_status(target, 0), int(target.status_resistances[0])], [false, 0])
	target.character = original_character
	target.status = previous_status
	target.status_turns = {}
	target.erase("status_slots")
	target.status_resistances = original_character.status_resistances.duplicate()
	target.immunity = int(original_character.immunity)
	var rewards := BattleRewards.new()
	rewards.exp_pool = 100
	var rng := TksRandom.new()
	rng.reseed(FIXED_SEED)
	rewards.grant_rewards([target, summon], rng)
	_check("a18_summon_excluded_from_reward_share", rewards.shared_exp, 100)
	_check("a18_summon_has_no_party_reward", rewards.granted_exp.has(int(summon.id)), false)
	battle._rewards.write_back_party([target])
	var expected_exp := int(target.character.exp)
	_check("a18_reward_exp_written_back", int(GameState.character(int(target.id)).exp), expected_exp)
	_check("a18_save_json", GameState.save_game(7), true)
	_check("a18_load_json", GameState.load_game(7), true)
	var json_slots: Array = GameState.character(int(target.id)).skill_slots
	_check("a18_json_keeps_cleared_slots", [int(json_slots[4]), int(json_slots[5])], [-1, -1])
	summon.node.queue_free()


func _test_set_now_def_semantics() -> void:
	# 原版 40B520：SetNowDef 写 cur_A/B/C；超过 max 后归零。
	# 同时覆盖 scene=-1 的全局实体 #0，避免只验证普通地图实体。
	GameState.reset_new_game()
	for entity_id in [0, 1341, 2104, 305]:
		GameState.entity_overrides.erase(entity_id)
	var vm: ScriptVM = preload("res://features/story/script_runtime/ScriptVM.tscn").instantiate()
	add_child(vm)
	vm._set_now_def([0, 2, 1])
	_check("setnowdef_global_entity_stage", GameState.get_entity_stage(0, 1, -1), 1)
	vm._set_now_def([1341, 1, 2])
	_check("setnowdef_zero_length_chain_wraps", GameState.get_entity_stage(1341, 0, -1), 0)
	vm._set_now_def([2104, 2, 4])
	_check("setnowdef_over_max_wraps", GameState.get_entity_stage(2104, 1, -1), 0)
	vm._set_now_def([305, 2, 4])
	_check("setnowdef_valid_stage_kept", GameState.get_entity_stage(305, 1, -1), 4)
	vm.queue_free()


func _test_original_text() -> void:
	var texts: Dictionary = Assets.load_json("text/tkt_sc_by_id.json")
	var skills: Array = Assets.load_json("data/tkskill.json")
	var reverse: String = String(texts.get("9626", "")).replace("\n", "")
	var mulberry: String = String(texts.get("9668", "")).replace("\n", "")
	var odd_even: String = String(texts.get("9743", "")).replace("\n", "")
	_check("source_skill_167_description_mapping", int(skills[167].get("skill_desc_id", -1)), 9668)
	_check("source_skill_242_description_mapping", int(skills[242].get("skill_desc_id", -1)), 9743)
	_check("source_text_reverse_sequence", reverse.contains("使战斗的预设时序颠倒执行"), true)
	_check("source_text_mulberry_lowest_hp", mulberry.contains("战场上生命值最少的人物立即死亡"), true)
	_check("source_text_odd_even_effect", odd_even.contains("单数则所有己方人物受到50点伤害") and odd_even.contains("双数则所有己方人物恢复50点生命"), true)


func _test_a22_equip_slot_guards() -> void:
	# A22 regression: explicit ENTER/menu slot calls must reject category mismatches.
	# IDs come from the original TKItem tables: 6001 consumable, 8012 weapon,
	# 4012 armor, 8025 accessory.
	GameState.reset_new_game()
	var character_id := 0
	var cases := [
		[6001, 0, false, "consumable_into_weapon"],
		[8012, 1, false, "weapon_into_armor"],
		[4012, 0, false, "armor_into_weapon"],
		[8025, 0, false, "accessory_into_weapon"],
		[8012, 0, true, "weapon_into_weapon"],
	]
	for entry: Array in cases:
		var item_id := int(entry[0])
		var slot := int(entry[1])
		var expected := bool(entry[2])
		var label := String(entry[3])
		GameState.add_item(item_id, 1)
		var before := GameState.item_count(item_id)
		var actual := GameState.equip_item(character_id, item_id, slot)
		var after := GameState.item_count(item_id)
		_check("a22_%s_result" % label, actual, expected)
		if expected:
			_check("a22_%s_slot" % label, int(GameState.character(character_id).equipment[slot]), item_id)
		else:
			_check("a22_%s_inventory" % label, after, before)
	# Leave the fixture clean for subsequent battle probes.
	GameState.reset_new_game()


func _test_original_item_descriptions() -> void:
	var source_description := GameData.display_text(9353)
	_check("source_fullwidth_percent_text", source_description, "生命＋20％")
	_check("source_fullwidth_percent_not_duplicated", GameData._bonus_items_covered(source_description, "特效：生命+20%"), "")
	var texts: Dictionary = Assets.load_json("text/tkt_sc_by_id.json")
	var firestone_text := String(texts.get("11045", "")).replace("\n", "")
	_check("source_firestone_text_keeps_original_wording", firestone_text.contains("攻击＋5、闪避＋5"), true)
	var rainbow_texts := [9602, 9603, 9604, 9605, 9606]
	var rainbow_accuracy := [10, 20, 30, 30, 40]
	for i in rainbow_texts.size():
		var text := String(texts.get(str(rainbow_texts[i]), "")).replace("\n", "")
		_check("source_rainbow_accuracy_text_%d" % rainbow_texts[i], text.contains("命中值增加%d点" % rainbow_accuracy[i]), true)


func _test_original_item_fields() -> void:
	var items: Array = Assets.load_json("data/tkitem.json")
	var firestone: Dictionary = {}
	for record: Dictionary in items:
		if int(record.get("item_id", -1)) == 536:
			firestone = record
			break
	_check("source_firestone_item_exists", not firestone.is_empty(), true)
	_check("source_firestone_atk_field", int(firestone.get("atk", -1)), 5)
	_check("source_firestone_hit_field", int(firestone.get("hit", -1)), 5)
	_check("source_firestone_dodge_field", int(firestone.get("dodge", -1)), 0)
	_check("source_firestone_mp_inc_field", int(firestone.get("mp_inc", -1)), 0)


func _test_original_skill_data_edges() -> void:
	# A04: the original data intentionally has character-specific Rocket mappings.
	# The protagonist's WarPC entry uses fixed 20 damage, while several other
	# characters use TKKon's 1005 encoding (5% of current target HP).
	var texts: Dictionary = Assets.load_json("text/tkt_sc_by_id.json")
	var rocket_text := String(texts.get("9571", "")).replace("\n", "")
	_check("source_rocket_text_says_five_percent", rocket_text.contains("生命值5％伤害"), true)
	var protagonist_rocket := GameData.skill_kon(0, 70)
	var percentage_rocket := GameData.skill_kon(6, 70)
	_check("source_rocket_protagonist_fixed_20", int(protagonist_rocket.get("hp_damage", -1)), 20)
	_check("source_rocket_other_character_percent_1005", int(percentage_rocket.get("hp_damage", -1)), 1005)
	_check("source_rocket_protagonist_burn", int(protagonist_rocket.get("inflict_status_hi", -1)), 64)

	# A14: the original text says 明镜, but TKKon#582 writes status bit 13
	# (死战) to all same-side targets within radius 2. Preserve this original
	# data/text mismatch instead of applying the 2013 rewrite.
	var battle_order_text := String(texts.get("9598", "")).replace("\n", "")
	var battle_order := GameData.skill_kon(0, 97)
	var battle_order_shape := GameData.skill_kon_shape(0, 97)
	_check("source_battle_order_text_says_mingjing", battle_order_text.contains("明镜"), true)
	_check("source_battle_order_inflicts_death_match", int(battle_order.get("inflict_status_lo", -1)), 8192)
	_check("source_battle_order_radius_two", int(battle_order_shape.get("aoe_radius", -99)), 2)
	_check("source_battle_order_same_side", int(battle_order_shape.get("faction", -1)), 1)

func _reward_fixture() -> Array:
	GameState.reset_new_game()
	GameState.add_team_member(1)
	GameState.add_team_member(11)
	var units: Array = []
	for id in [0, 1, 11]:
		var character := GameState.character(id)
		character.equipment = [-1, -1, -1, -1]
		character.special_flags = 0
		character.exp_bonus = 0
		character.jp_bonus = 0
		character.level = 59
		character.exp = 0
		character.jp = 0
		character.hp = 20
		character.mp = 10
		character.max_hp = 1000
		character.max_mp = 100
		character.status = 1 << 20
		units.append({
			"id": id, "character": character, "name": str(id), "alive": true,
			"hp": 20, "mp": 10, "max_hp": 1000, "max_mp": 100,
			"status": 1 << 20, "status_turns": {20: 5},
		})
	return units

func _reward_transaction() -> BattleRewards:
	var rewards := BattleRewards.new()
	rewards.exp_pool = 301
	rewards.jp_pool = 7
	rewards.personal_exp = {0: 10, 1: 20, 11: 30}
	return rewards

func _reward_column(units: Array, column: String) -> Array:
	var values: Array = []
	for unit: Dictionary in units:
		values.append(unit.character[column])
	return values

func _test_original_rewards() -> void:
	# Expected values are hand-worked from the archived current-release 43B7FC.
	var rng := TksRandom.new()
	rng.reseed(FIXED_SEED)
	var units := _reward_fixture()
	var rewards := _reward_transaction()
	rewards.gold_pool = 20000
	rewards.grant_rewards(units, rng)
	_check("a03_normal_ceil_exp_share", rewards.shared_exp, 101)
	_check("a03_normal_personal_exp", _reward_column(units, "exp"), [111, 121, 131])
	_check("a03_full_jp_pool_per_survivor", _reward_column(units, "jp"), [7, 7, 7])
	_check("a03_gold_award_cap", [GameState.money, rewards.granted_gold], [9999, 9999])
	_check("a03_no_unrequested_recovery", _reward_column(units, "hp"), [20, 20, 20])

	units = _reward_fixture()
	GameState.add_item(545, 1)
	_check("a03_original_restore_ring_equips", GameState.equip_item(0, 545, 2), true)
	_check("a03_original_restore_ring_flag", int(units[0].character.special_flags) & 2, 2)
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	var recovered_hp := int(units[0].character.max_hp)
	var recovered_mp := int(units[0].character.max_mp)
	_check("a03_restore_only_wearer", _reward_column(units, "hp"), [recovered_hp, 20, 20])
	_check("a03_restore_unit_hp_mp", [units[0].hp, units[0].mp], [recovered_hp, recovered_mp])
	_check("a03_restore_unit_status", [units[0].status, units[0].status_turns], [0, {}])
	_check("a03_other_status_unchanged", [units[1].status, units[1].status_turns], [1 << 20, {20: 5}])
	rewards.write_back_party(units)
	_check("a03_restore_survives_party_writeback", _reward_column(units, "hp"), [recovered_hp, 20, 20])

	units = _reward_fixture()
	units[1].character.special_flags = 8
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_solo_keeps_entire_public_pool", _reward_column(units, "exp"), [0, 321, 0])

	units = _reward_fixture()
	units[0].character.special_flags = 4
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_double_redistributes_and_excludes_wearer", _reward_column(units, "exp"), [0, 231, 241])
	_check("a03_double_shared_pool", rewards.shared_exp, 211)
	rewards = _reward_transaction()
	rewards.exp_pool = 60000
	rewards.grant_rewards(units, rng)
	_check("a03_redistributed_pool_cap_before_division", rewards.shared_exp, 15000)
	_check("a03_double_wearer_receives_zero", int(rewards.granted_exp[0]), 0)

	units = _reward_fixture()
	units[0].character.special_flags = 4
	units[1].character.special_flags = 8
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_double_and_solo_skip_remaining_division", _reward_column(units, "exp"), [0, 442, 0])
	units = _reward_fixture()
	units[0].character.special_flags = 12
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_same_wearer_double_and_solo_zero", _reward_column(units, "exp"), [0, 0, 0])

	units = _reward_fixture()
	units[0].character.special_flags = 4
	rewards = _reward_transaction()
	rewards.grant_rewards([units[0]], rng)
	_check("a03_only_double_survivor_zero_exp", int(units[0].character.exp), 0)
	_check("a03_only_double_survivor_full_jp", int(units[0].character.jp), 7)
	units = _reward_fixture()
	units[0].character.special_flags = 4
	units[1].character.special_flags = 4
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_last_double_wearer_selected", _reward_column(units, "exp"), [231, 0, 251])

	units = _reward_fixture()
	units[0].character.special_flags = 4
	rewards = _reward_transaction()
	rewards.exp_pool = 300
	rewards.personal_exp[0] = 32760
	rewards.grant_rewards(units, rng)
	_check("a03_original_word_intermediate_wrap", _reward_column(units, "exp"), [0, 212, 222])

	units = _reward_fixture()
	units[0].character.exp_bonus = 25
	units[0].character.jp_bonus = 50
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_personal_percent_rounds_up", [units[0].character.exp, units[0].character.jp], [139, 11])

	units = _reward_fixture()
	GameState.add_item(549, 1)
	_check("a03_original_team_stone_equips", GameState.equip_item(1, 549, 2), true)
	units[1].alive = false
	units[1].hp = 0
	units[1].character.hp = 0
	rewards = _reward_transaction()
	rewards.gold_pool = 100
	rewards.grant_rewards([units[0], units[2]], rng)
	_check("a03_dead_wearer_team_flag_exp", _reward_column(units, "exp"), [322, 0, 362])
	_check("a03_dead_wearer_team_flag_jp", _reward_column(units, "jp"), [14, 0, 14])
	_check("a03_team_stone_gold_fivefold", GameState.money, 500)
	_check("a03_team_stone_recovers_survivors", [units[0].hp, units[1].hp, units[2].hp], [1000, 0, 1000])
	_check("a03_team_stone_clears_survivor_status", [units[0].status, units[2].status], [0, 0])
	rewards.write_back_party(units)
	_check("a03_dead_return_one_hp", int(units[1].character.hp), 1)

	units = _reward_fixture()
	GameState.add_item(549, 1)
	GameState.equip_item(1, 549, 2)
	units[0].character.special_flags = 1
	var expected_rng := TksRandom.new()
	expected_rng.reseed(FIXED_SEED)
	var expected_jp := 7 * expected_rng.randi_range(2, 3)
	rng.reseed(FIXED_SEED)
	rewards = _reward_transaction()
	rewards.grant_rewards(units, rng)
	_check("a03_personal_jp_random_overrides_team_double", int(units[0].character.jp), expected_jp)
	_check("a03_other_jp_still_team_double", int(units[2].character.jp), 14)
	_check("a03_personal_jp_random_draw_count", rng.state_value(), expected_rng.state_value())

	units = _reward_fixture()
	GameState.add_item(549, 1)
	GameState.add_item(548, 1)
	GameState.equip_item(1, 549, 2)
	GameState.equip_item(0, 548, 3)
	units[0].alive = false
	units[0].hp = 0
	expected_rng.reseed(FIXED_SEED)
	var expected_gold := 100 * expected_rng.randi_range(2, 5)
	rng.reseed(FIXED_SEED)
	rewards = _reward_transaction()
	rewards.gold_pool = 100
	rewards.grant_rewards([units[1], units[2]], rng)
	_check("a03_dead_money_ring_overrides_stone_multiplier", GameState.money, expected_gold)
	_check("a03_gold_random_draw_count", rng.state_value(), expected_rng.state_value())


func _combat_reward_target(power: int = 1) -> Dictionary:
	return {"ally": false, "battle_faction": 0, "level": 59, "enemy_power": power,
		"hp": 0, "max_hp": 30000, "_hp_before_death": 5,
		"jp_reward": 2, "gold_reward": 2, "drops": []}


func _test_reward_accumulation() -> void:
	var rng := TksRandom.new()
	var attacker := {"id": 1, "ally": true, "battle_faction": 100}
	# 手算样例：HP5/power1先得B=6，再得k=9，不能合并成5*(1+3)/2。
	for row: Array in [[0, 7, 14, 2, 4], [1, 9, 18, 2, 4], [2, 12, 24, 3, 6],
			[3, 15, 30, 4, 8], [127, 324, 648, 86, 172],
			[128, -312, -624, -83, -166], [255, 6, 12, 2, 4]]:
		var rewards := BattleRewards.new()
		var target := _combat_reward_target(int(row[0]))
		rng.reseed(FIXED_SEED)
		var rng_before := rng.state_value()
		rewards.accumulate_enemy_reward(target, attacker, rng)
		_check("reward_kill_power_%d" % int(row[0]),
			[int(rewards.personal_exp[1]), rewards.exp_pool, rewards.jp_pool, rewards.gold_pool], row.slice(1))
		_check("reward_no_drop_no_rng_power_%d" % int(row[0]), rng.state_value(), rng_before)
	var rewards := BattleRewards.new()
	var target := _combat_reward_target()
	rewards.hit_exp(attacker, target, 2)
	_check("reward_hit_truncates_before_doubling", rewards.exp_pool, 4)
	_check("reward_hit_only_public_exp", [rewards.personal_exp, rewards.jp_pool, rewards.gold_pool], [{}, 0, 0])
	target.level = 1
	rewards.hit_exp(attacker, target, 2)
	_check("reward_independent_of_character_level", rewards.exp_pool, 8)
	target.enemy_power = 255
	rewards.hit_exp(attacker, target, 2)
	_check("reward_negative_product_truncates_toward_zero", rewards.exp_pool, 12)
	target.enemy_power = 128
	target._hp_before_death = 1
	rewards.reset()
	rewards.accumulate_enemy_reward(target, attacker, rng)
	_check("reward_negative_kill_uses_arithmetic_shift", [rewards.personal_exp[1], rewards.exp_pool], [-62, -124])
	var exploration_units := _reward_fixture()
	var exploration_rewards := BattleRewards.new()
	exploration_rewards.jp_pool = 7
	exploration_rewards.add_exploration_reward(exploration_units[0], 100, 5)
	exploration_rewards.grant_rewards(exploration_units, rng)
	var wearer_id := int(exploration_units[0].id)
	_check("exploration_reward_is_personal",
		[exploration_rewards.granted_exp[wearer_id], exploration_rewards.granted_jp[wearer_id],
		exploration_rewards.granted_jp[int(exploration_units[1].id)]], [100, 12, 7])
	# 阵营门控同时控制经验、JP、银两和随机掉落；缺少施术者也不能领奖。
	for pair: Array in [[20, 0], [0, 0], [99, 0], [100, 10], [100, 20], [100, 100]]:
		rewards.reset()
		var source := attacker.duplicate()
		source.battle_faction = pair[0]
		target = _combat_reward_target()
		target.battle_faction = pair[1]
		target.drops = [6001, 6002, 6003]
		rng.reseed(FIXED_SEED)
		var rng_before := rng.state_value()
		rewards.hit_exp(source, target, 2)
		rewards.accumulate_enemy_reward(target, source, rng)
		_check("reward_gate_%d_%d" % [pair[0], pair[1]],
			[rewards.exp_pool, rewards.jp_pool, rewards.gold_pool, rewards.personal_exp, rewards.drop_queue, rng.state_value()],
			[0, 0, 0, {}, [], rng_before])
	rewards.accumulate_enemy_reward(target, {}, rng)
	_check("reward_no_killer_no_rewards", [rewards.exp_pool, rewards.drop_queue], [0, []])
	target = _combat_reward_target()
	target.battle_faction = 255
	rewards.hit_exp(attacker, target, 2)
	_check("reward_target_faction_is_signed_byte", rewards.exp_pool, 4)
	# 累积是dword；上限属于战后分配阶段。
	rewards.reset()
	rewards.exp_pool = 2147483646
	rewards.personal_exp[1] = 2147483646
	rewards.jp_pool = 2147483647
	rewards.gold_pool = 2147483646
	target = _combat_reward_target(0)
	target._hp_before_death = 1
	rewards.accumulate_enemy_reward(target, attacker, rng)
	_check("reward_original_dword_accumulation", [rewards.exp_pool, rewards.personal_exp[1], rewards.jp_pool, rewards.gold_pool],
		[-2147483648, 2147483647, -2147483647, -2147483646])
	# 用真实Godot RNG搜索能精确抽到边界的种子，验证0..999及严格小于。
	for boundary: Array in [[1, 0, true], [1, 199, true], [1, 200, false],
			[2, 49, true], [2, 50, false], [2, 999, false]]:
		var found_seed := -1
		for candidate in range(100000):
			rng.reseed(candidate)
			if rng.randi_range(0, 999) == int(boundary[1]):
				found_seed = candidate
				break
		_check("reward_drop_seed_%d_%d" % [boundary[0], boundary[1]], found_seed >= 0, true)
		rewards.reset()
		target = _combat_reward_target()
		target.drops = [0, 0, 0]
		target.drops[int(boundary[0])] = 6001
		rng.reseed(found_seed)
		rng.randi_range(0, 999)
		var expected_state := rng.state_value()
		rng.reseed(found_seed)
		rewards.accumulate_enemy_reward(target, attacker, rng)
		_check("reward_drop_boundary_%d_%d" % [boundary[0], boundary[1]],
			[rewards.drop_queue.size(), rng.state_value()], [1 if bool(boundary[2]) else 0, expected_state])
	rewards.reset()
	GameState.reset_new_game()
	GameState.items.clear()
	rewards.queue_drop(6001, 1)
	rewards.queue_drop(6001, 1)
	_check("reward_duplicate_drops_keep_separate_entries", rewards.drop_queue,
		[{"item_id": 6001, "count": 1}, {"item_id": 6001, "count": 1}])
	rewards.flush_drops()
	_check("reward_duplicate_drops_granted_in_order", [GameState.item_count(6001), rewards.drop_lines.size(), rewards.drop_queue], [2, 2, []])
	rewards.queue_drop(6001, 120)
	rewards.flush_drops()
	_check("reward_entry_count_cap_at_grant", rewards.drop_lines.back(), "获得 %s ×99" % GameData.item_name(6001))
	rewards.reset()
	for i in range(64):
		rewards.queue_drop(6001, 1)
	rewards.queue_drop(6002, 1)
	_check("reward_queue_capacity_counts_duplicates", [rewards.drop_queue.size(), rewards.drop_queue.back().item_id], [64, 6001])
	target = _combat_reward_target()
	target.drops = [6001, 6002, 6003]
	rng.reseed(FIXED_SEED)
	rng.randi_range(0, 999)
	rng.randi_range(0, 999)
	var expected_state := rng.state_value()
	rng.reseed(FIXED_SEED)
	rewards.accumulate_enemy_reward(target, attacker, rng)
	_check("reward_full_queue_still_draws_optional_drops", [rewards.drop_queue.size(), rng.state_value(), rewards.exp_pool], [64, expected_state, 18])
	rewards.reset()
	_check("reward_reset_clears_pending_entries", [rewards.drop_queue, rewards.personal_exp, rewards.exp_pool], [[], {}, 0])


func _test_battle_reward_gate(battle: BattleScene) -> void:
	var attacker: Dictionary = battle.allies[0]
	var enemy: Dictionary = battle.enemies[0]
	_reset_mulberry_units(battle)
	enemy.enemy_power = 1
	enemy.jp_reward = 2
	enemy.gold_reward = 2
	enemy.drops = []
	enemy.hp = 7
	battle._rewards.reset()
	battle._apply_damage(enemy, 2, attacker)
	_check("reward_scene_nonlethal_hit", [enemy.hp, battle._rewards.exp_pool], [5, 4])
	battle._apply_damage(enemy, 999, attacker)
	_check("reward_scene_overkill_uses_remaining_hp", [enemy.alive, enemy.hp, battle._rewards.exp_pool,
		battle._rewards.personal_exp[attacker.id], battle._rewards.jp_pool, battle._rewards.gold_pool], [false, 0, 22, 9, 2, 4])
	battle._kill_unit(enemy, attacker)
	_check("reward_scene_repeated_death_does_not_reward", battle._rewards.exp_pool, 22)
	_reset_mulberry_units(battle)
	battle._rewards.reset()
	battle._kill_unit(enemy)
	_check("reward_scene_unowned_death_no_rewards", _mulberry_reward_state(battle), [0, 0, 0, {}, []])
	_reset_mulberry_units(battle)
	var summon: Dictionary = battle._make_summon_unit(40, 1)
	_check("reward_summon_faction_20", summon.battle_faction, 20)
	enemy.hp = 5
	battle._apply_damage(enemy, 999, summon)
	_check("reward_scene_summon_kill_no_rewards", _mulberry_reward_state(battle), [0, 0, 0, {}, []])
	summon.node.queue_free()
	_reset_mulberry_units(battle)
	enemy.battle_faction = 20
	enemy.hp = 5
	battle._apply_damage(enemy, 999, attacker)
	_check("reward_scene_nonhostile_target_no_rewards", _mulberry_reward_state(battle), [0, 0, 0, {}, []])
	enemy.battle_faction = 0


func _test_mulberry(battle: BattleScene) -> void:
	var powers: Array = []
	for unit: Dictionary in battle.enemies:
		powers.append(int(unit.get("enemy_power", -1)))
	_check("mulberry_original_battle_101_power_bytes", powers, [0, 0, 1, 0, 0, 3, 0, 0, 2, 0, 0, 3, 0, 0, 0])
	var ally_powers: Array = []
	for unit: Dictionary in battle.allies:
		ally_powers.append(int(unit.get("enemy_power", -1)))
	_check("mulberry_party_power_zero", ally_powers, [0, 0, 0])
	_reset_mulberry_units(battle)
	var ally: Dictionary = battle.allies[0]
	var caster: Dictionary = battle.allies[1]
	var enemy: Dictionary = battle.enemies[0]
	var dead_enemy: Dictionary = battle.enemies[1]
	dead_enemy.alive = false
	dead_enemy.hp = 1
	ally.hp = 40
	enemy.hp = 60
	await battle._special_skill(caster, enemy, 167)
	_check("mulberry_kills_lowest_living_hp_across_sides", [ally.alive, ally.hp, enemy.alive, enemy.hp, dead_enemy.alive, dead_enemy.hp], [false, 0, true, 60, false, 1])
	# 447122 的 signed byte >2；等级99不保护power2，等级1也不取消power3保护。
	for power in [0, 2, 3, 127, 128, 255]:
		for hp in [30, 31]:
			_reset_mulberry_units(battle)
			enemy.enemy_power = power
			enemy.level = 99 if power == 2 else 1
			enemy.hp = hp
			var expected_hp: int = (hp + 1) / 2 if power > 2 and power < 128 else 0
			await battle._special_skill(caster, ally, 167)
			_check("mulberry_power_%d_hp_%d" % [power, hp], [enemy.hp, enemy.alive], [expected_hp, expected_hp > 0])
	_reset_mulberry_units(battle)
	var strong_enemy: Dictionary = battle.enemies[5]
	strong_enemy.enemy_power = 3
	strong_enemy.hp = 1
	await battle._special_skill(caster, ally, 167)
	_check("mulberry_halving_one_hp_stays_alive", [strong_enemy.hp, strong_enemy.alive], [1, true])
	# 参战顺序不由下次行动时间重排；删除首个目标后轮到下一个。
	_reset_mulberry_units(battle)
	ally.hp = 40
	enemy.hp = 40
	ally.next_time = 100.0
	enemy.next_time = 0.0
	_check("mulberry_fixture_enemy_acts_first", battle._pick_next_unit() == enemy, true)
	await battle._special_skill(caster, enemy, 167)
	_check("mulberry_equal_hp_uses_entry_order", [ally.alive, enemy.alive], [false, true])
	await battle._special_skill(caster, ally, 167)
	_check("mulberry_skips_removed_first_target", [ally.alive, enemy.alive], [false, false])
	# 两个分支都不调用普通伤害：不解除睡眠、不掷时序回馈、不累计奖励。
	for power in [2, 3]:
		_reset_mulberry_units(battle)
		enemy.enemy_power = power
		enemy.hp = 31
		enemy.status = 1 << 26
		enemy.status_turns = {26: 4}
		enemy.character = {"passives": [316]}
		enemy.next_time = 100.0
		enemy.jp_reward = 10
		enemy.gold_reward = 20
		enemy.drops = [6001, 6002, 6003]
		battle._rewards.exp_pool = 123
		battle._rewards.jp_pool = 5
		battle._rewards.gold_pool = 11
		battle._rewards.personal_exp = {int(caster.id): 7}
		battle._rewards.drop_queue = [{"item_id": 6001, "count": 1}]
		var rewards_before := _mulberry_reward_state(battle)
		var kills_before := battle._kills
		battle._rng.reseed(FIXED_SEED)
		var rng_before := battle._rng.state_value()
		_check("mulberry_power_%d_timing_passive_fixture" % power, BattleRules.passive_chance(enemy, "timing_gain"), 35)
		await battle._special_skill(caster, enemy, 167)
		_check("mulberry_power_%d_preserves_damage_status" % power, [enemy.status, enemy.status_turns, enemy.next_time], [1 << 26, {26: 4}, 100.0])
		_check("mulberry_power_%d_preserves_reward_pools" % power, _mulberry_reward_state(battle), rewards_before)
		_check("mulberry_power_%d_preserves_combat_rng" % power, battle._rng.state_value(), rng_before)
		_check("mulberry_power_%d_kill_counter" % power, battle._kills - kills_before, 1 if power == 2 else 0)
		enemy.character = {}
	# 真实召唤入口追加的单位power=0，既参与选取也不抢并列的较早参战者。
	_reset_mulberry_units(battle)
	var units_before := battle.units.size()
	battle._summon_units(caster, 224)
	_check("mulberry_summon_added", battle.units.size(), units_before + 1)
	if battle.units.size() == units_before + 1:
		var summon: Dictionary = battle.units.back()
		_check("mulberry_summon_power_zero", int(summon.get("enemy_power", -1)), 0)
		enemy.hp = 20
		summon.hp = 20
		await battle._special_skill(caster, summon, 167)
		_check("mulberry_summon_tie_keeps_earlier_enemy", [enemy.alive, summon.alive], [false, true])
		await battle._special_skill(caster, enemy, 167)
		_check("mulberry_selects_lowest_summon", [summon.alive, summon.hp], [false, 0])
	# 原版从30000起且没有无候选保护；复刻避免无效索引并阻止回落到通用伤害。
	_reset_mulberry_units(battle)
	for unit: Dictionary in battle.units:
		unit.hp = 30000
	var handled: bool = await battle._special_skill(caster, enemy, 167)
	_check("mulberry_no_candidate_is_handled", [handled, enemy.hp, ally.hp], [true, 30000, 30000])
	_reset_mulberry_units(battle)
	strong_enemy.enemy_power = 3
	strong_enemy.hp = 31
	await battle._special_skill(caster, enemy, 167)
	await _capture_mulberry(battle, strong_enemy)
	_reset_mulberry_units(battle)


func _reset_mulberry_units(battle: BattleScene) -> void:
	# Each revived fixture starts a separate case, including its terminal outcome.
	battle._objective_result = 0
	for unit: Dictionary in battle.units:
		unit.hp = 500
		unit.max_hp = 500
		unit.alive = true
		unit.enemy_power = 0
		unit.status = 0
		unit.status_turns = {}
		unit.next_time = 100.0
	battle._update_occupied()


func _mulberry_reward_state(battle: BattleScene) -> Array:
	var rewards := battle._rewards
	return [rewards.exp_pool, rewards.jp_pool, rewards.gold_pool,
		rewards.personal_exp.duplicate(), rewards.drop_queue.duplicate()]


func _capture_mulberry(battle: BattleScene, selected: Dictionary) -> void:
	var path := OS.get_environment("SANGUO_MULBERRY_SHOT")
	if path.is_empty():
		return
	battle.show()
	battle.active = selected
	battle.battle_hud.refresh_party(selected, battle.units)
	battle.battle_hud.refresh_active(selected)
	battle._refresh_unit_huds()
	battle.hint_label.text = "陌上桑：强化阶级3，生命31 → 16"
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_check("mulberry_window_capture", get_viewport().get_texture().get_image().save_png(path), OK)


func _seed_for_die_value(value: int) -> int:
	var rng := TksRandom.new()
	for seed_value in 4096:
		rng.reseed(seed_value)
		if rng.randi_range(0, 999) == value:
			return seed_value
	return -1


func _seed_for_eighteen_roll(value: int) -> int:
	var rng := TksRandom.new()
	for seed_value in 4096:
		rng.reseed(seed_value)
		if rng.randi_range(0, 8) == value:
			return seed_value
	return -1

func _seed_for_dice_roll(value: int) -> int:
	var rng := TksRandom.new()
	for seed_value in 4096:
		rng.reseed(seed_value)
		if rng.randi_range(0, 5) == value:
			return seed_value
	return -1


func _test_eighteen(battle: BattleScene) -> void:
	# 4400DC: skill243抽0..8并生成0或40..110；不调用42A690四骰规则。
	for roll in range(0, 9):
		var rng := TksRandom.new()
		rng.reseed(_seed_for_eighteen_roll(roll))
		var transaction := BattleRules.eighteen_transaction(rng, 0)
		var expected_damage := 0 if roll == 0 else (roll + 3) * 10
		_check("eighteen_roll_%d_base_damage" % roll, [transaction.roll, transaction.temporary_hp_damage], [roll, expected_damage])

	_reset_mulberry_units(battle)
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	target["magic_def"] = 0
	# 用原版鲁肃映射验证 hp_damage=0 的恢复后反噬条件。
	var caster_id_before := int(caster["id"])
	var caster_warpc_before := int(caster["warpc_id"])
	caster["id"] = 24
	caster["warpc_id"] = 24
	for roll in [0, 1, 8]:
		_reset_mulberry_units(battle)
		caster.hp = 100
		target.hp = 500
		var seed_value := _seed_for_eighteen_roll(roll)
		battle._rng.reseed(seed_value)
		var target_hp_before := int(target.hp)
		await battle._special_skill(caster, target, 243)
		var expected_target_hp: int = target_hp_before - (0 if roll == 0 else (roll + 3) * 10)
		_check("eighteen_skill_%d_target_damage" % roll, target.hp, expected_target_hp)
		_check("eighteen_skill_%d_recoil" % roll, caster.hp, 40)
	_reset_mulberry_units(battle)
	caster.hp = 200
	target.hp = 500
	target.magic_def = 25
	target.status = (1 << 22) | (1 << 26)
	target.status_turns = {22: 4, 26: 4}
	target.erase("status_slots")
	target.reaction_group = 3
	target.reaction_trigger = 100
	var oracle := TksRandom.new()
	var reflected_seed := _seed_for_eighteen_roll(1)
	oracle.reseed(reflected_seed)
	oracle.randi_range(0, 8)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 32)
	oracle.randi_range(0, 24)
	oracle.randi_range(0, 99)
	battle._rng.reseed(reflected_seed)
	await battle._special_skill(caster, target, 243)
	# 40 -> resistance 30 -> reaction 20 -> burning 40, then reflect20 and recoil60.
	_check("eighteen_public_damage_wake_reflect_recoil",
		[target.hp, BattleRules.has_status(target, 26), caster.hp, battle._rng.state_value()],
		[460, false, 120, oracle.state_value()])
	target.reaction_group = 0
	target.reaction_trigger = 0
	target.magic_def = 0
	_reset_mulberry_units(battle)
	caster.hp = 100
	target.hp = 40
	battle._rng.reseed(_seed_for_eighteen_roll(8))
	oracle.reseed(_seed_for_eighteen_roll(8))
	oracle.randi_range(0, 8)
	oracle.randi_range(0, 99)
	# Rewards may consume drop draws; use a same-faction target to isolate early return.
	target.battle_faction = 100
	await battle._special_skill(caster, target, 243)
	_check("eighteen_same_faction_target_filtered", [target.hp, caster.hp], [40, 40])
	target.battle_faction = 0
	_reset_mulberry_units(battle)
	caster.hp = 100
	target.hp = 40
	battle._rng.reseed(_seed_for_eighteen_roll(8))
	await battle._special_skill(caster, target, 243)
	_check("eighteen_all_effect_targets_dead_skips_recoil",
		[target.alive, caster.hp, battle._battle_finished()], [false, 100, false])
	# 战斗结束后不再追加反噬：最后一个敌人被击破时，4458B0直接返回。
	_reset_mulberry_units(battle)
	caster.hp = 100
	target.hp = 40
	for enemy: Dictionary in battle.enemies:
		if enemy != target:
			enemy.alive = false
			enemy.hp = 0
	var kill_seed := _seed_for_eighteen_roll(8)
	battle._rng.reseed(kill_seed)
	await battle._special_skill(caster, target, 243)
	_check("eighteen_last_enemy_skips_recoil", [target.alive, caster.hp], [false, 100])
	caster["id"] = caster_id_before
	caster["warpc_id"] = caster_warpc_before

func _test_dice_reactions(battle: BattleScene) -> void:
	var rng := TksRandom.new()
	var caster := {"status": (1 << 5) | (1 << 24), "status_source_slot": -3}
	var target := {"status": 1 << 22, "magic_def": 25, "reaction_group": 3}
	# 50 + 15 + 15 - 7 = 73; resistance -> 55; reaction -> 36; burning -> 72.
	_check("dice_reflect_resistance_before_burning",
		BattleRules.odd_even_damage(caster, target, 50, rng), 72)
	target.reaction_group = 5
	_check("dice_overridden_reflection_has_no_reduction",
		BattleRules.odd_even_damage(caster, target, 50, rng), 110)
	target.reaction_group = 10
	rng.reseed(777)
	var state_before := rng.state_value()
	_check("dice_group10_cancels_before_hit_roll",
		[BattleRules.odd_even_damage(caster, target, 50, rng), rng.state_value()], [-1, state_before])
	var seeds := {}
	var oracle := TksRandom.new()
	for candidate in 10000:
		oracle.reseed(candidate)
		oracle.randi_range(0, 99)
		var roll := oracle.randi_range(0, 99)
		if roll in [49, 50] and not seeds.has(roll):
			seeds[roll] = candidate
		if seeds.size() == 2:
			break
	_check("dice_reaction_boundary_seeds", seeds.size(), 2)
	var unit: Dictionary = battle.allies[0]
	var original_character: Dictionary = unit.character
	var original_id := int(unit.id)
	var original_warpc := int(unit.warpc_id)
	var original_speed := int(unit.spd)
	unit.id = 24
	unit.warpc_id = 24
	battle._move_unit_to_cell(unit, Vector2i(10, 10))
	for roll in [49, 50]:
		_reset_mulberry_units(battle)
		unit.character = {"passives": [310]}
		unit.magic_def = 0
		unit.hp = 200
		oracle.reseed(int(seeds[roll]))
		oracle.randi_range(0, 99)
		oracle.randi_range(0, 99)
		battle._rng.reseed(int(seeds[roll]))
		var rewards_before := _mulberry_reward_state(battle)
		battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": 50})
		_check("dice_self_reflect_roll_%d" % roll,
			[unit.hp, battle._rng.state_value(), _mulberry_reward_state(battle)],
			[151 if roll == 49 else 167, oracle.state_value(), rewards_before])
	_reset_mulberry_units(battle)
	unit.character = {"passives": [310]}
	unit.hp = 40
	battle._rng.reseed(int(seeds[49]))
	battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": 50})
	_check("dice_reflect_direct_death", [unit.hp, unit.alive], [0, false])
	_reset_mulberry_units(battle)
	unit.character = {"passives": [315]}
	unit.spd = 20
	unit.next_time = -32760
	# Seed with a reaction draw below 20.
	var timing_seed := -1
	for candidate in 1000:
		oracle.reseed(candidate)
		oracle.randi_range(0, 99)
		if oracle.randi_range(0, 99) < 20:
			timing_seed = candidate
			break
	battle._rng.reseed(timing_seed)
	battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": 50})
	_check("dice_timing_reaction_signed_word", [unit.hp, unit.next_time], [450, 32756])
	_reset_mulberry_units(battle)
	unit.character = {}
	unit.reaction_group = 0
	unit.reaction_trigger = 0
	battle._rng.reseed(777)
	oracle.reseed(777)
	oracle.randi_range(0, 99)
	oracle.randi_range(0, 99)
	battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": 50})
	_check("dice_nonreactor_still_draws", battle._rng.state_value(), oracle.state_value())
	_reset_mulberry_units(battle)
	unit.reaction_group = 10
	battle._rng.reseed(777)
	state_before = battle._rng.state_value()
	battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": 50})
	_check("dice_group10_preserves_hp_rng", [unit.hp, battle._rng.state_value()], [500, state_before])
	for amount in [31767, 31768]:
		_reset_mulberry_units(battle)
		unit.hp = 32767
		unit.max_hp = 32767
		unit.reaction_group = 0
		unit.reaction_trigger = 0
		unit.status_source_slot = -1
		oracle.reseed(777)
		oracle.randi_range(0, 99)
		if amount == 31767:
			oracle.randi_range(0, 99)
		battle._rng.reseed(777)
		battle._apply_public_dice_effect(unit, unit, 242, {"hp_damage": amount})
		_check("dice_damage_marker_signed_word_%d" % amount,
			[unit.hp, battle._rng.state_value()], [32767 - amount, oracle.state_value()])
	var side: Array = battle.allies
	var saved: Array = []
	for ally: Dictionary in side:
		saved.append({"character": ally.character, "reaction_group": ally.get("reaction_group", 0),
			"reaction_trigger": ally.get("reaction_trigger", 0), "cell": ally.cell, "spd": ally.spd,
			"battle_record": ally.get("battle_record", {}).duplicate(true)})
		ally.character = {}
		ally.reaction_group = 0
		ally.reaction_trigger = 0
		ally.battle_record = {}
	_reset_mulberry_units(battle)
	unit.reaction_group = 5
	unit.reaction_trigger = 50
	unit.spd = 20
	side[1].reaction_group = 3
	side[1].reaction_trigger = 50
	battle._move_unit_to_cell(unit, Vector2i(15, 20))
	battle._move_unit_to_cell(side[1], Vector2i(1, 1))
	var roster_seed := -1
	for candidate in 1000:
		oracle.reseed(candidate)
		for _ally in side:
			oracle.randi_range(0, 99)
		var first := oracle.randi_range(0, 99)
		var second := oracle.randi_range(0, 99)
		if first < 50 and second >= 50:
			roster_seed = candidate
			break
	oracle.reseed(roster_seed)
	for _draw in side.size() * 2:
		oracle.randi_range(0, 99)
	battle._rng.reseed(roster_seed)
	battle._apply_public_dice_effect(unit, {"cell": Vector2i.ZERO}, 242, {"hp_damage": 50})
	_check("dice_reactions_follow_roster_not_target_cells",
		[unit.hp, unit.next_time, side[1].hp, battle._rng.state_value()], [450, 80, 467, oracle.state_value()])
	for index in side.size():
		for key in saved[index]:
			side[index][key] = saved[index][key]
	battle._update_occupied()
	unit.character = original_character
	unit.id = original_id
	unit.warpc_id = original_warpc
	unit.spd = original_speed
	unit.reaction_group = int(original_character.get("reaction_group", 0))
	unit.reaction_trigger = int(original_character.get("reaction_trigger", 0))
	_reset_mulberry_units(battle)


func _test_dice_remaining_reactions(battle: BattleScene) -> void:
	var saved: Array = []
	for unit: Dictionary in battle.units:
		saved.append(unit.duplicate(true))
	var original_battle_id := battle.battle_id
	var rewards_before := _mulberry_reward_state(battle)
	var caster: Dictionary = battle.allies[0]
	var neighbor: Dictionary = battle.allies[1]
	var diagonal: Dictionary = battle.allies[2]
	var enemy: Dictionary = battle.enemies[0]
	var oracle := TksRandom.new()
	_reset_mulberry_units(battle)
	caster.id = 24
	caster.warpc_id = 24
	caster.magic_def = 0
	caster.mp = 500
	caster.max_mp = 500
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(neighbor, Vector2i(11, 10))
	battle._move_unit_to_cell(diagonal, Vector2i(11, 11))
	battle._move_unit_to_cell(enemy, Vector2i(10, 11))
	for skill_id in [327, 328, 329]:
		caster.character = {"skill_slots": [-1, -1, -1, -1, skill_id, -1]}
		neighbor.character = {"passives": [329]}
		neighbor.hp = 100
		neighbor.mp = 100
		neighbor.max_mp = 500
		diagonal.hp = 100
		enemy.hp = 100
		var exp_before: Dictionary = battle._rewards.personal_exp.duplicate()
		battle._rng.reseed(777)
		var rng_before := battle._rng.state_value()
		battle._apply_public_dice_effect(caster, caster, 242, {"hp_restore": 50, "mp_restore": 100})
		var hp_share: int = {327: 10, 328: 17, 329: 25}[skill_id]
		var mp_share: int = {327: 20, 328: 35, 329: 50}[skill_id]
		_check("dice_share_%d_full_recipient_still_shares" % skill_id,
			[caster.hp, caster.mp, neighbor.hp, neighbor.mp], [500, 500, 100 + hp_share, 100 + mp_share])
		_check("dice_share_%d_cardinal_same_faction_no_recursion" % skill_id,
			[diagonal.hp, enemy.hp, battle._rewards.personal_exp, battle._rng.state_value()],
			[100, 100, exp_before, rng_before])
	# Sharing is keyed by +AC, even when another equipped slot supplied group 9.
	caster.character = {"skill_slots": [-1, -1, -1, -1, 328, 327]}
	caster.hp = 490
	neighbor.hp = 490
	battle._apply_public_dice_effect(caster, caster, 242, {"hp_restore": 100})
	_check("dice_share_theoretical_amount_capped_without_extra_exp",
		[caster.hp, neighbor.hp, int(battle._rewards.personal_exp.get(24, 0)) -
			int(rewards_before[3].get(24, 0))], [500, 500, 12])
	# Explicit 100 in 446E40..54 bypasses partial resistance and the -2/-3 source guard.
	caster.character = {}
	caster.reaction_group = 0
	caster.reaction_trigger = 0
	enemy.character = {}
	enemy.reaction_group = 8
	enemy.reaction_trigger = 100
	enemy.magic_def = 0
	enemy.hp = 500
	caster.status = 0
	caster.status_turns = {}
	caster.status_slots = []
	caster.status_source_slot = -3
	caster.status_resistances = []
	caster.status_resistances.resize(32)
	caster.status_resistances.fill(0)
	caster.status_resistances[28] = 75
	oracle.reseed(777)
	for _draw in 3:
		oracle.randi_range(0, 99)
	battle._rng.reseed(777)
	battle._apply_public_dice_effect(caster, enemy, 243, {"hp_damage": 50})
	_check("dice_charm_targets_caster_with_explicit_probability",
		[BattleRules.has_status(caster, 28), caster.status_turns.get(28, -1),
			caster.status_source_slot, battle._rng.state_value()],
		[true, 2, battle.units.find(enemy), oracle.state_value()])
	for guarded in ["mirror", "immune"]:
		caster.status = (1 << 29) if guarded == "mirror" else 0
		caster.status_slots = []
		caster.status_turns = {}
		caster.status_resistances[28] = 100 if guarded == "immune" else 0
		battle._rng.reseed(777)
		oracle.reseed(777)
		oracle.randi_range(0, 99)
		oracle.randi_range(0, 99)
		battle._apply_public_dice_effect(caster, enemy, 243, {"hp_damage": 50})
		_check("dice_charm_%s_prevents_status_roll" % guarded,
			[BattleRules.has_status(caster, 28), battle._rng.state_value()], [false, oracle.state_value()])
	caster.status_resistances[28] = 0
	caster.enemy_power = 2
	for roll in [15, 16]:
		var boundary_seed := -1
		for candidate in 4096:
			oracle.reseed(candidate)
			oracle.randi_range(0, 99)
			oracle.randi_range(0, 99)
			if oracle.randi_range(0, 99) == roll:
				boundary_seed = candidate
				break
		caster.status = 0
		caster.status_slots = []
		caster.status_turns = {}
		enemy.hp = 500
		battle._rng.reseed(boundary_seed)
		battle._apply_public_dice_effect(caster, enemy, 243, {"hp_damage": 50})
		_check("dice_charm_power2_boundary_%d" % roll,
			[BattleRules.has_status(caster, 28), battle._rng.state_value()], [roll == 15, oracle.state_value()])
	caster.enemy_power = 0
	# Group 6 writes the silver DWORD and excludes the two original training ranges.
	enemy.reaction_group = 6
	for skill_id in [318, 319, 320]:
		enemy.battle_record = {"passive1": skill_id}
		enemy.hp = 500
		battle.battle_id = 101
		var gold_before := battle._rewards.gold_pool
		battle._apply_public_dice_effect(caster, enemy, 243, {"hp_damage": 50})
		_check("dice_compensation_%d_silver" % skill_id,
			battle._rewards.gold_pool - gold_before, {318: 20, 319: 30, 320: 50}[skill_id])
	enemy.battle_record = {"passive1": 318}
	for id in [8, 9, 13, 14, 70, 71, 80, 81]:
		battle.battle_id = id
		enemy.hp = 500
		battle._rewards.gold_pool = 0x7ffffffa
		battle._apply_public_dice_effect(caster, enemy, 243, {"hp_damage": 50})
		_check("dice_compensation_battle_%d" % id, battle._rewards.gold_pool,
			0x7ffffffa if id in [9, 13, 71, 80] else -2147483634)
	caster.character = {"skill_slots": [-1, -1, -1, -1, 328, 327]}
	caster.hp = 490
	caster.mp = 490
	caster.status = 0
	neighbor.hp = 100
	neighbor.mp = 100
	var exp_before := int(battle._rewards.personal_exp.get(24, 0))
	var action_events: Array = []
	battle._resolve_skill_effects(caster, caster, {
		"id": -1, "heal": true, "name": "恢复分享验证",
		"shape": {"aoe_radius": 0, "faction": 1, "hp_restore": 100, "mp_restore": 100},
	}, {}, action_events)
	_check("skill_recovery_shares_hp_and_mp_without_recursive_xp",
		[caster.hp, caster.mp, neighbor.hp, neighbor.mp,
			int(battle._rewards.personal_exp.get(24, 0)) - exp_before], [500, 500, 135, 135, 24])
	# Ordinary TKItem recovery shares its fixed amount and grants no restoration XP.
	var item_id := 6001
	var item: Dictionary = GameData.item(item_id)
	var item_count := GameState.item_count(item_id)
	var item_before: Dictionary = item.duplicate(true)
	var active_before: Dictionary = battle.active
	var state_before: String = battle._state
	item.hp_heal = 100
	item.mp_heal = 100
	GameState.add_item(item_id, 2)
	battle.active = caster
	caster.hp = 600
	caster.mp = 600
	neighbor.hp = 100
	neighbor.mp = 100
	exp_before = int(battle._rewards.personal_exp.get(24, 0))
	await battle._use_battle_item_on(item_id, caster)
	_check("item_recovery_shares_and_preserves_above_maximum",
		[caster.hp, caster.mp, neighbor.hp, neighbor.mp,
			int(battle._rewards.personal_exp.get(24, 0)) - exp_before,
			GameState.item_count(item_id)], [600, 600, 135, 135, 0, item_count + 1])
	item.clear()
	item.merge(item_before)
	GameState.add_item(item_id, item_count - GameState.item_count(item_id))
	battle.active = active_before
	battle._state = state_before
	for index in battle.units.size():
		var unit: Dictionary = battle.units[index]
		unit.clear()
		unit.merge(saved[index])
		battle._move_unit_to_cell(unit, unit.cell)
	battle.battle_id = original_battle_id
	battle._rewards.exp_pool = rewards_before[0]
	battle._rewards.jp_pool = rewards_before[1]
	battle._rewards.gold_pool = rewards_before[2]
	battle._rewards.personal_exp = rewards_before[3]
	battle._rewards.drop_queue.assign(rewards_before[4])
	battle._update_occupied()


func _test_odd_even(battle: BattleScene) -> void:
	var caster: Dictionary = battle.allies[0]
	var target: Dictionary = battle.enemies[0]
	var side: Array = battle._side_of_caster(caster, true)
	var opposing: Array = battle._side_of_caster(caster, false)
	if side.size() < 2:
		_report("odd_even_fixture_has_two_allies", false, "battle 101 needs two living allies")
		return
	var caster_id := int(caster.id)
	var caster_warpc_id := int(caster.warpc_id)
	caster.id = 24
	caster.warpc_id = 24
	caster.magic_def = 0
	caster.status = 0
	battle._move_unit_to_cell(caster, Vector2i(10, 10))
	battle._move_unit_to_cell(side[1], Vector2i(11, 10))
	var original_shape := GameData.skill_kon_shape(24, 242)
	_check("odd_even_lusu_original_range", [original_shape.range, original_shape.aoe_radius, original_shape.faction], [-1, 0, 1])
	for value in [0, 1, 998, 999]:
		for unit: Dictionary in battle.units:
			unit.alive = true
			unit.hp = 200
			unit.max_hp = 300
		if value % 2 == 0:
			side[0].hp = 290
			side[1].hp = 20
		else:
			side[0].hp = 140
			side[1].hp = 60
		battle._rng.reseed(_seed_for_die_value(value))
		await battle._special_skill(caster, caster, 242)
		var opposing_state: Array = []
		for unit: Dictionary in opposing:
			opposing_state.append([int(unit.hp), bool(unit.alive)])
		var expected_opposing: Array = []
		for _unit: Dictionary in opposing:
			expected_opposing.append([200, true])
		var actual := [int(side[0].hp), int(side[1].hp), bool(side[0].alive), bool(side[1].alive), opposing_state]
		var expected := [90, 60, true, true, expected_opposing] if value % 2 == 1 else [300, 20, true, true, expected_opposing]
		_check("odd_even_roll_%d_boundaries" % value, actual, expected)
	caster.id = 60
	caster.warpc_id = 60
	var alternate_shape := GameData.skill_kon_shape(60, 242)
	_check("odd_even_alternate_original_range", [alternate_shape.range, alternate_shape.aoe_radius, alternate_shape.faction], [0, 0, 0])
	caster.hp = 100
	side[1].hp = 100
	battle._rng.reseed(_seed_for_die_value(0))
	await battle._special_skill(caster, caster, 242)
	_check("odd_even_alternate_faction_override", [caster.hp, side[1].hp], [150, 100])
	caster.status = 1 << 17
	caster.hp = 100
	battle._rng.reseed(_seed_for_die_value(0))
	await battle._special_skill(caster, caster, 242)
	_check("odd_even_confusion_filters_caster", caster.hp, 100)
	caster.status = 0
	caster.id = 24
	caster.warpc_id = 24
	caster.hp = 100
	caster.mp = 500
	side[1].hp = 100
	battle.active = caster
	battle._state = "menu"
	battle._rng.reseed(_seed_for_die_value(0))
	await battle._choose_skill(242)
	_check("odd_even_auto_cast_only_caster", [caster.hp, side[1].hp], [150, 100])
	var damage_rng := TksRandom.new()
	damage_rng.reseed(123)
	var damage_caster := {"status": (1 << 5) | (1 << 0) | (1 << 24), "status_source_slot": -3}
	var damage_target := {"status": 1 << 22, "magic_def": 25}
	_check("odd_even_damage_status_resistance_burning_order",
		BattleRules.odd_even_damage(damage_caster, damage_target, 50, damage_rng), 88)
	damage_caster.status = 0
	damage_caster.status_source_slot = -1
	damage_target.status = 0
	for resistance in [100, 125, -20]:
		damage_target.magic_def = resistance
		_check("odd_even_signed_magic_resistance_%d" % resistance,
			BattleRules.odd_even_damage(damage_caster, damage_target, 50, damage_rng),
			50 - resistance * 50 / 100)
	var original_character: Dictionary = caster.character
	caster.character = {"passives": [316]}
	caster.next_time = 100
	var oracle := TksRandom.new()
	for protected in [false, true]:
		caster.hp = 200
		caster.status = (1 << 26) | ((1 << 29) if protected else 0)
		caster.status_turns = {26: 4, 29: 4} if protected else {26: 4}
		caster.erase("status_slots")
		oracle.reseed(321)
		oracle.randi_range(0, 99)
		oracle.randi_range(0, 32)
		oracle.randi_range(0, 24)
		var reaction_roll := oracle.randi_range(0, 99)
		battle._rng.reseed(321)
		battle._apply_public_dice_effect(caster, caster, 242, {"hp_damage": 50})
		_check("odd_even_wake_queue_protected_%s" % protected,
			[caster.hp, BattleRules.has_status(caster, 26), caster.next_time, battle._rng.state_value()],
			[150, protected, 100 - (int(caster.spd) if reaction_roll < 35 else 0), oracle.state_value()])
	caster.hp = 200
	caster.magic_def = 100
	caster.status = 1 << 26
	caster.status_turns = {26: 4}
	caster.erase("status_slots")
	battle._rng.reseed(321)
	battle._apply_public_dice_effect(caster, caster, 242, {"hp_damage": 50})
	_check("odd_even_zero_damage_wakes", [caster.hp, BattleRules.has_status(caster, 26)], [200, false])
	caster.magic_def = 0
	caster.hp = 50
	caster.status = 1 << 26
	caster.status_turns = {26: 4}
	caster.erase("status_slots")
	oracle.reseed(321)
	oracle.randi_range(0, 99)
	battle._rng.reseed(321)
	battle._apply_public_dice_effect(caster, caster, 242, {"hp_damage": 50})
	_check("odd_even_lethal_skips_wake_queue", [caster.alive, BattleRules.has_status(caster, 26), battle._rng.state_value()],
		[false, true, oracle.state_value()])
	caster.alive = true
	caster.status = 0
	caster.character = original_character
	caster.id = caster_id
	caster.warpc_id = caster_warpc_id
	for skill_id in [244, 245, 246, 247]:
		for roll in range(0, 6):
			var rng := TksRandom.new()
			rng.reseed(_seed_for_dice_roll(roll))
			var effect := BattleRules.dice_transaction(skill_id, rng)
			_check("dice_%d_roll_%d" % [skill_id, roll], int(effect.roll), roll)
			if skill_id == 247:
				var expected_hp := 100 if roll == 1 else (1035 if roll == 3 else (1050 if roll == 5 else 0))
				var expected_mp := 100 if roll == 2 else (1035 if roll == 4 else (1050 if roll == 5 else 0))
				_check("dice_%d_roll_%d_restore" % [skill_id, roll], [int(effect.hp_restore), int(effect.mp_restore)], [expected_hp, expected_mp])
	_reset_mulberry_units(battle)
	var dice_caster: Dictionary = battle.allies[0]
	var dice_target: Dictionary = battle.enemies[0]
	var dice_caster_id := int(dice_caster.id)
	var dice_caster_warpc_id := int(dice_caster.warpc_id)
	dice_caster.id = 24
	dice_caster.warpc_id = 24
	for enemy: Dictionary in battle.enemies:
		enemy.alive = enemy == dice_target
		enemy.hp = 100 if enemy == dice_target else 0
		enemy.max_hp = 300
		enemy.mp = 20 if enemy == dice_target else 0
		enemy.max_mp = 100
	battle._rewards.reset()
	battle._rng.reseed(_seed_for_dice_roll(1))
	await battle._special_skill(dice_caster, dice_target, 247)
	_check("wood_dice_hp_restore_public", dice_target.hp, 200)
	_check("wood_dice_restore_personal_exp", int(battle._rewards.personal_exp.get(24, 0)), 12)
	dice_caster.id = dice_caster_id
	dice_caster.warpc_id = dice_caster_warpc_id
	_reset_mulberry_units(battle)
	var enemy_caster: Dictionary = battle.enemies[0]
	var ally_target: Dictionary = battle.allies[0]
	var enemy_id_before := int(enemy_caster.id)
	var enemy_warpc_before := int(enemy_caster.warpc_id)
	enemy_caster.id = 25
	enemy_caster.warpc_id = 60
	enemy_caster.hp = 100
	enemy_caster.max_hp = 300
	ally_target.hp = 100
	ally_target.max_hp = 300
	battle._rng.reseed(_seed_for_dice_roll(1))
	await battle._special_skill(enemy_caster, ally_target, 247)
	_check("wood_dice_enemy_uses_warpc_target_record", [ally_target.hp, enemy_caster.hp], [200, 100])
	enemy_caster.id = enemy_id_before
	enemy_caster.warpc_id = enemy_warpc_before


func _report(name: String, passed: bool, detail: String = "") -> void:
	_cases.append({"name": name, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(name)
		print("[original_logic] FAIL ", name, " ", detail)
	else:
		print("[original_logic] PASS ", name)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	var output_path := OS.get_environment("SANGUO_ORIGINAL_LOGIC_OUTPUT")
	if not output_path.is_empty():
		var output := FileAccess.open(output_path, FileAccess.WRITE)
		if output == null:
			_report("probe_report_output", false, "cannot write " + output_path)
		else:
			output.store_string(JSON.stringify({"cases": _cases, "failures": _failures}, "\t") + "\n")
	if _failures.is_empty() and not _cases.is_empty():
		print("ORIGINAL_LOGIC PASS assertions=%d" % _cases.size())
		get_tree().quit(0)
	else:
		print("ORIGINAL_LOGIC FAIL assertions=%d failures=%s" % [_cases.size(), _failures])
		get_tree().quit(1)
