extends Node

const FRAME_SEQUENCE_SCRIPT := preload("res://features/world/map/FrameSequence.gd")
const PET_FOLLOWER_SCENE: PackedScene = preload("res://features/world/map/PetFollower.tscn")
const MAP_ENTITY_SCENE: PackedScene = preload("res://features/world/map/entity/MapEntity.tscn")
const PET_EFFECT_SCENE: PackedScene = preload("res://features/battle/PetEffectOverlay.tscn")

var checks := 0
var errors: Array[String] = []
var _pet_roster_events := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.reset_new_game()
	_check("nine_species_catalogued", BeastCatalog.all_species().size(), 9)
	var created: Array[Dictionary] = []
	for species_id in BeastCatalog.species_ids().slice(0, PetRoster.MAX_PETS):
		var pet := GameState.add_pet(species_id, 1200 + species_id, 7)
		_check("pet_created_%d" % species_id, not pet.is_empty())
		if not pet.is_empty():
			created.append(pet)
	_check("pet_capacity_is_three", GameState.pets.size(), PetRoster.MAX_PETS)
	GameState.pet_roster_changed.connect(Callable(self, "_on_pet_roster_changed"))
	var battle_pet: Dictionary = GameState.pets[1]
	var battle_state := {
		"is_pet": true,
		"pet_uid": int(battle_pet["pet_uid"]),
		"hp": 0,
		"mp": -1,
		"max_mp": int(PetRoster.stats(battle_pet)["max_mp"]),
	}
	GameState.write_back_battle_pets([battle_state])
	_check("battle_pet_writeback_restores_dead_unit_to_one_hp",
		int(battle_pet["hp"]), 1)
	_check("battle_pet_writeback_clamps_mp",
		int(battle_pet["mp"]), 0)
	_check("battle_pet_writeback_emits_roster_change", _pet_roster_events, 1)
	GameState.write_back_battle_pets([battle_state])
	_check("unchanged_battle_pet_writeback_skips_roster_signal", _pet_roster_events, 1)
	GameState.pet_roster_changed.disconnect(Callable(self, "_on_pet_roster_changed"))

	var wolf := GameState.pets[0]
	wolf["hp"] = 1
	wolf["mp"] = 1
	GameState.apply_attribute(-1, 5, 10000)
	GameState.apply_attribute(-1, 6, 10000)
	var wolf_stats := PetRoster.stats(wolf)
	_check("inn_rest_restores_pet_hp", int(wolf["hp"]), int(wolf_stats["max_hp"]))
	_check("inn_rest_restores_pet_mp", int(wolf["mp"]), int(wolf_stats["max_mp"]))
	wolf["equipment"]["bracelet"] = 9003
	wolf["equipment"]["armor"] = 9006
	wolf["equipment"]["collar"] = 9009
	var equipped_stats := PetRoster.stats(wolf)
	_check("tier_three_bracelet_special_effect",
		int(equipped_stats["bracelet_double_chance"]), 30)
	_check("tier_three_armor_special_effect",
		bool(equipped_stats["lethal_guard_once"]), true)
	_check("tier_three_collar_special_effect",
		bool(equipped_stats["first_strike"]), true)

	var sequence := FRAME_SEQUENCE_SCRIPT.new()
	add_child(sequence)
	for species_id in BeastCatalog.species_ids():
		var pet := {
			"pet_uid": int(species_id),
			"species_id": int(species_id),
			"level": 7,
			"hp": 1,
			"mp": 1,
		}
		var follower := PET_FOLLOWER_SCENE.instantiate()
		add_child(follower)
		follower.configure(pet, sequence)
		_check("jvg_idle_frames_%d" % int(pet["species_id"]),
			follower.get("_idle_frames").size() > 0)
		_check("jvg_sprite_loaded_%d" % int(pet["species_id"]),
			follower.sprite.texture != null)
		follower.queue_free()
	sequence.queue_free()

	for skill_id in [1001, 1002, 1003, 1004, 1101, 1102, 1103, 1104, 1105,
			1106, 1107, 1108, 1109]:
		var skill := PetSkills.get_skill(skill_id)
		_check("pet_skill_data_%d" % skill_id, not skill.is_empty())
		_check("pet_skill_effect_anchor_%d" % skill_id, skill.has("effect_anchor"))
		if String(skill.get("kind", "")) == "active":
			_check("pet_skill_handler_%d" % skill_id, skill.has("handler"))
			_check("pet_skill_targeting_%d" % skill_id, skill.has("targeting"))
		else:
			_check("pet_passive_stats_%d" % skill_id, skill.has("passive_stats"))
	_check("wolf_exclusive_skill", PetSkills.exclusive_skill_for_species(140), 1101)
	_check("qilin_exclusive_skill", PetSkills.exclusive_skill_for_species(138), 1105)
	for skill_id in [1001, 1002, 1003, 1004, 1101, 1102, 1103, 1104, 1105,
			1106, 1107, 1108, 1109, 344]:
		var effect_path := PetSkills.effect_asset(skill_id)
		var texture := Assets.load_texture(effect_path)
		_check("pet_effect_asset_%d" % skill_id, texture != null)
		if texture != null:
			_check("pet_effect_atlas_width_%d" % skill_id, texture.get_width(), 2048)
			_check("pet_effect_atlas_height_%d" % skill_id, texture.get_height(), 896)
		var back_texture := Assets.load_texture(PetSkills.effect_back_asset(skill_id))
		_check("pet_effect_back_asset_%d" % skill_id, back_texture != null)
		if back_texture != null:
			_check("pet_effect_back_atlas_width_%d" % skill_id, back_texture.get_width(), 2048)
			_check("pet_effect_back_atlas_height_%d" % skill_id, back_texture.get_height(), 896)
		_check("pet_effect_positive_scale_%d" % skill_id, PetSkills.effect_scale(skill_id) > 0.0)
	for skill_id in [1001, 1002, 1101, 1102, 1103, 1104, 1105,
			1106, 1107, 1108, 1109, 344]:
		var hit_path := PetSkills.effect_asset(skill_id, &"hit")
		var back_hit_path := PetSkills.effect_back_asset(skill_id, &"hit")
		_check("pet_hit_effect_has_path_%d" % skill_id, not hit_path.is_empty())
		_check("pet_hit_effect_has_back_path_%d" % skill_id, not back_hit_path.is_empty())
		_check("pet_attack_and_hit_paths_differ_%d" % skill_id,
			hit_path != PetSkills.effect_asset(skill_id))
		_check("pet_attack_and_hit_back_paths_differ_%d" % skill_id,
			back_hit_path != PetSkills.effect_back_asset(skill_id))
		var hit_texture := Assets.load_texture(hit_path)
		var hit_back_texture := Assets.load_texture(back_hit_path)
		_check("pet_hit_effect_asset_%d" % skill_id, hit_texture != null)
		_check("pet_hit_effect_back_asset_%d" % skill_id, hit_back_texture != null)
		if hit_texture != null:
			_check("pet_hit_effect_atlas_size_%d" % skill_id,
				hit_texture.get_size(), Vector2(2048, 896))
		if hit_back_texture != null:
			_check("pet_hit_effect_back_atlas_size_%d" % skill_id,
				hit_back_texture.get_size(), Vector2(2048, 896))
		_check("pet_hit_effect_positive_scale_%d" % skill_id,
			PetSkills.effect_scale(skill_id, &"hit") > 0.0)
	for skill_id in [1003, 1004]:
		_check("pet_passive_has_no_hit_asset_%d" % skill_id,
			PetSkills.effect_asset(skill_id, &"hit"), "")
		_check("pet_passive_has_no_back_hit_asset_%d" % skill_id,
			PetSkills.effect_back_asset(skill_id, &"hit"), "")
	_check("unknown_pet_effect_has_no_asset", PetSkills.effect_asset(-1), "")
	_check("unknown_pet_effect_has_no_back_asset", PetSkills.effect_back_asset(-1), "")
	_check("unknown_pet_hit_effect_has_no_asset", PetSkills.effect_asset(-1, &"hit"), "")
	_check("unknown_pet_hit_effect_has_no_back_asset", PetSkills.effect_back_asset(-1, &"hit"), "")
	await _check_effect_playback()

	if not GameState.pets.is_empty():
		GameState.set_active_pet(int(GameState.pets[0]["pet_uid"]))
		var map_scene := load(MapScene.scene_path_for(72)) as PackedScene
		var map := map_scene.instantiate() as MapScene
		add_child(map)
		map.enter()
		map.set_process(false)
		await get_tree().process_frame
		_check("map_binds_active_pet_follower", map.pet_follower != null)
		_check("map_follower_uses_current_player", map.pet_follower == null or map.pet_follower.get("_player") == map.player)
		if map.pet_follower != null and map.player != null:
			var player_texture := map.player.sprite.sprite_frames.get_frame_texture(
				map.player.sprite.animation, map.player.sprite.frame)
			var ground_offset := map.player.sprite.position.y \
				+ map.player.sprite.offset.y + player_texture.get_height()
			_check("follower_ground_matches_current_player_frame",
				is_equal_approx(map.pet_follower.get("_ground_offset"), ground_offset))
			var pet_bottom := map.pet_follower.sprite.position.y \
				+ map.pet_follower.sprite.texture.get_height() \
				* map.pet_follower.sprite.scale.y
			_check("follower_sprite_bottom_touches_ground",
				is_equal_approx(pet_bottom, ground_offset))
			var player_offset := map.player.sprite.offset
			map.player.sprite.offset.y += 4.0
			map.pet_follower._process(0.0)
			_check("follower_tracks_player_frame_ground_change",
				is_equal_approx(map.pet_follower.get("_ground_offset"), ground_offset + 4.0))
			map.player.sprite.offset = player_offset
			map.pet_follower._process(0.0)
			_check("follower_starts_with_move_frames",
				map.pet_follower.get("_move_frames").size() > 0)
			map.pet_follower._set_moving(true)
			_check("follower_moving_uses_awk_texture",
				String(map.pet_follower.get("_last_texture_path")).contains("/Awk/"))
			_check("follower_moving_clears_idle_hold",
				not String(map.pet_follower.get("_last_texture_path")).contains("/Awt/"))
			map.pet_follower._set_moving(false)
			_check("follower_idle_restores_awt_texture",
				String(map.pet_follower.get("_last_texture_path")).contains("/Awt/"))
			# 跟随朝向取本拍实际位移：向右走必须用正面组（方向 3），
			# 不能因为「已落点=目标」退回绑定时的旧方向。
			map.player.set_direction_value(3)
			map.pet_follower.bind_player(map.player)
			map.player.set_pos(map.player.position.x + 10, map.player.position.y)
			map.pet_follower._process(1.0 / 60.0)
			_check("follower_faces_actual_step_right", map.pet_follower.get("_direction"), 3)
		var alternate_player := MAP_ENTITY_SCENE.instantiate() as EntityRoot
		alternate_player.entity_id = 5999
		alternate_player.entity_type = 200
		map.entity_layer.add_child(alternate_player)
		map.entities[alternate_player.entity_id] = alternate_player
		map.set_player_entity(alternate_player.entity_id)
		_check("set_player_rebinds_pet_follower",
			map.pet_follower == null or map.pet_follower.get("_player") == alternate_player)
		map.queue_free()

	print("PET_RUNTIME ", "PASS" if errors.is_empty() else "FAIL",
		" checks=", checks, " errors=", errors.size())
	for error in errors:
		push_error(error)
	await Audio.shutdown()
	get_tree().quit(0 if errors.is_empty() else 1)

func _check_effect_playback() -> void:
	var texture := Assets.load_texture(PetSkills.effect_asset(1001))
	var back_texture := Assets.load_texture(PetSkills.effect_back_asset(1001))
	if texture == null or back_texture == null:
		return
	var effect := PET_EFFECT_SCENE.instantiate() as PetEffectOverlay
	var concurrent := PET_EFFECT_SCENE.instantiate() as PetEffectOverlay
	add_child(effect)
	add_child(concurrent)
	effect.set_process(false)
	concurrent.set_process(false)
	var anchor := Vector2(180, 240)
	effect.configure(texture, anchor, 0.5, 240, back_texture)
	concurrent.configure(texture, Vector2(320, 240), 0.75, 260, back_texture)
	var front := effect.get_node("Sprite") as Sprite2D
	var back := effect.get_node("BackSprite") as Sprite2D
	var concurrent_front := concurrent.get_node("Sprite") as Sprite2D
	_check("pet_effect_position_uses_foot_anchor", effect.position, anchor)
	_check("pet_effect_scale_applied", effect.scale, Vector2(0.5, 0.5))
	_check("pet_effect_front_texture_assigned", front.texture, texture)
	_check("pet_effect_back_texture_assigned", back.texture, back_texture)
	_check("pet_effect_front_origin", front.position, -PetEffectOverlay.FRAME_ANCHOR)
	_check("pet_effect_back_origin", back.position, -PetEffectOverlay.FRAME_ANCHOR)
	_check("pet_effect_front_not_centered", front.centered, false)
	_check("pet_effect_back_not_centered", back.centered, false)
	_check("pet_effect_front_above_actor", effect.z_index + front.z_index, 255)
	_check("pet_effect_back_below_actor", effect.z_index + back.z_index, 239)
	_check("pet_effect_first_frame_region", front.region_rect, Rect2(0, 0, 256, 224))
	effect._process(PetEffectOverlay.FRAME_SECONDS * 8.25)
	_check("pet_effect_second_row_region", front.region_rect, Rect2(0, 224, 256, 224))
	_check("pet_effect_back_tracks_front_frame", back.region_rect, front.region_rect)
	_check("concurrent_pet_effect_starts_independently",
		concurrent_front.region_rect, Rect2(0, 0, 256, 224))
	concurrent._process(PetEffectOverlay.FRAME_SECONDS * 2.25)
	_check("concurrent_pet_effect_advances_independently",
		concurrent_front.region_rect, Rect2(512, 0, 256, 224))
	_check("first_pet_effect_frame_is_independent",
		front.region_rect, Rect2(0, 224, 256, 224))
	effect._process(PetEffectOverlay.FRAME_SECONDS * 8.0)
	_check("pet_effect_third_row_region", front.region_rect, Rect2(0, 448, 256, 224))
	effect._process(PetEffectOverlay.FRAME_SECONDS * 8.0)
	_check("pet_effect_fourth_row_region", front.region_rect, Rect2(0, 672, 256, 224))
	effect._process(PetEffectOverlay.FRAME_SECONDS * 7.0)
	_check("pet_effect_last_frame_region", front.region_rect, Rect2(1792, 672, 256, 224))
	_check("pet_effect_survives_last_frame", effect.is_queued_for_deletion(), false)
	effect._process(PetEffectOverlay.FRAME_SECONDS)
	_check("pet_effect_expires_after_final_frame", effect.is_queued_for_deletion())
	await get_tree().process_frame
	_check("expired_pet_effect_released", not is_instance_valid(effect))
	_check("concurrent_pet_effect_survives_other_expiration", is_instance_valid(concurrent))
	concurrent._process(PetEffectOverlay.FRAME_SECONDS * PetEffectOverlay.FRAME_COUNT)
	await get_tree().process_frame
	_check("concurrent_pet_effect_eventually_released", not is_instance_valid(concurrent))

func _check(label: String, actual: Variant, expected: Variant = true) -> void:
	checks += 1
	if actual != expected:
		errors.append("%s actual=%s expected=%s" % [label, str(actual), str(expected)])

func _on_pet_roster_changed() -> void:
	_pet_roster_events += 1
