extends Node
## 真实实体/战斗场景验证。期望取自原版4075C0/408704/409618/40C1A4/40CB90。
const ENTITY: PackedScene = preload("res://features/world/map/entity/MapEntity.tscn")
const MAP: PackedScene = preload("res://features/world/map/scenes/map_012.tscn")
const BATTLE: PackedScene = preload("res://features/battle/BattleScene.tscn")
@onready var sequence: FrameSequence = $Sequence
var _checks := 0
var _failures: Array[String] = []

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var directions := [Vector2.UP, Vector2(1, -1), Vector2.RIGHT, Vector2(1, 1),
		Vector2.DOWN, Vector2(-1, 1), Vector2.LEFT, Vector2(-1, -1)]
	for i in directions.size():
		_expect(EntityRoot.dir_from_vector(directions[i]), i + 1, "direction%d" % (i + 1))
	for row in [[Vector2(3, -1), 2], [Vector2(3.01, -1), 3], [Vector2(1, -3), 2],
		[Vector2(1, -3.01), 1], [Vector2(-3, 1), 6], [Vector2(-3.01, 1), 7]]:
		_expect(EntityRoot.dir_from_vector(row[0]), row[1], "ratio boundary " + str(row[0]))
	var hero := _entity(200)
	hero.record.dir_mode = 8
	hero.record.cha_block = 147
	hero.animator.configure_character()
	for direction in range(1, 9):
		hero.animator.rest(direction)
		hero.animator.advance_walk(direction, 1)
		_expect([hero.sprite.animation, hero.sprite.frame, hero.sprite.is_playing()],
			[StringName("walk%d" % direction), 1, false], "single clock dir%d" % direction)
		var frame: Dictionary = sequence.block_frames("Cha", 147)[(direction - 1) * 9 + 1]
		_expect(hero.sprite.offset, Vector2(frame.x_off, frame.y_off), "manifest offset dir%d" % direction)
	var held := hero.sprite.frame
	await get_tree().create_timer(0.15).timeout
	_expect(hero.sprite.frame, held, "engine must not advance logical frames")
	hero.set_manual_motion(Vector2.RIGHT, 0.18)
	_expect(hero.sprite.frame, 4, "manual motion preserves phase plus three ticks after turning")
	hero.set_manual_motion(Vector2.ZERO)
	_expect([hero.sprite.frame, hero.manual_moving], [0, false], "manual stop rests immediately")
	hero.set_pos(100, 100, 7)
	_expect(hero.sprite.animation, &"walk7", "SetPos updates facing")
	hero.animator.set_paused(true)
	hero.animator.advance_walk(7, 1)
	_expect(hero.sprite.frame, 0, "paused walk")
	hero.animator.set_paused(false)
	_expect(hero.sprite.is_playing(), false, "resume keeps one clock")
	hero.record.ani_block = 60
	hero.record.ani_start = 0
	hero.record.ani_end = 9
	hero.set_walk_mode(1)
	_expect([hero.record.moving_mode, hero.sprite.animation], [1, &"ani"], "Switch to Ani")
	hero.set_walk_mode(0)
	_expect([hero.record.moving_mode, hero.sprite.animation, hero.sprite.frame], [0, &"walk7", 0], "Switch to Cha")
	hero.free()
	for hz in [30, 60, 144]:
		var ani := _entity(20)
		ani.record.tick_frames = 3
		for i in hz:
			ani.animator.tick_ani(1.0 / hz)
		_expect(ani.sprite.frame, 5, "Ani independent of rendering hz%d" % hz)
		ani.free()
	var ani := _entity(20)
	ani.record.tick_frames = 2
	ani.set_ani(-1, 2, 4, 3, 1, 0)
	_expect([ani.sprite.frame, ani.record.tick_frames, ani.record.hold_last], [3, 2, true], "SetAni current and sixth parameter")
	ani.animator.tick_ani(0.12)
	_expect(ani.sprite.frame, 4, "SetTick advances at two main ticks")
	ani.animator.tick_ani(0.6)
	_expect(ani.sprite.frame, 4, "nonloop holds endpoint")
	ani.set_ani(-1, 2, 4, 4, 1, 1)
	ani.animator.tick_ani(0.12)
	_expect(ani.sprite.frame, 2, "loop flag overrides hold-last")
	ani.free()
	ani = _entity(20, -1, false)
	ani.set_ani(-1, 2, 4, 4, 0, 0)
	ani.animator.tick_ani(0.06)
	_expect([ani.sprite.frame, ani.record.script_wait_ticks], [2, -1], "negative wait wraps then disables")
	ani.animator.tick_ani(0.6)
	_expect(ani.sprite.frame, 2, "negative wait stays disabled")
	ani.free()
	ani = _entity(20, -1, true)
	ani.set_ani(-1, 2, 4, 4, 1, 0)
	ani.animator.tick_ani(0.06)
	_expect([ani.sprite.frame, ani.record.script_wait_ticks], [4, -1], "negative wait with hold-last")
	ani.free()
	GameState.reset_new_game()
	var map := MAP.instantiate() as MapScene
	add_child(map)
	map.enter(Vector2i(360, 340), 0)
	map.set_process(false)
	for entity in map.entities.values():
		entity.set_process(false)
	map.input_locked = false
	map.player_act = true
	_expect(map.camera.position_smoothing_enabled, false,
		"map camera must not smooth across discrete walk ticks")
	_expect(map.camera.global_position, map.player.global_position,
		"map camera locks to the player within the same tick")
	for i in directions.size():
		_expect(map.dir_from_vector(directions[i]), i + 1, "map direction%d" % (i + 1))
	var live_hero: EntityRoot = map.player
	live_hero.stop_walk(3)
	# _move_player内部会写朝向，必须连续调用真实地图链验证帧不被重置。
	for i in 3:
		map._move_player(Vector2(1, 0))
		live_hero.set_manual_motion(Vector2.RIGHT, 0.06)
	_expect(live_hero.sprite.frame, 3, "real map three consecutive movement ticks")
	for i in 6:
		map._move_player(Vector2(1, 0))
		live_hero.set_manual_motion(Vector2.RIGHT, 0.06)
	_expect(live_hero.sprite.frame, 1, "real map loops walking 1..8 without rest frame")
	live_hero.animator.advance_walk(3, 16)
	_expect(live_hero.sprite.frame, 1, "multiple walking cycles preserve 1..8 phase")
	live_hero.animator.advance_walk(3, 0)
	_expect(live_hero.sprite.frame, 1, "zero ticks keep walking phase")
	live_hero.set_manual_motion(Vector2.ZERO)
	_expect(live_hero.sprite.frame, 0, "real map stop")
	map.free()
	var battle := BATTLE.instantiate() as BattleScene
	add_child(battle)
	battle.set_process(false)
	GameState.reset_new_game()
	battle._setup_battle(101)
	battle.show()
	var unit: Dictionary = battle.allies[0]
	for kind in ["walk", "attack"]:
		battle._set_anim(unit, "idle")
		unit["anim_hold"] = 0.18
		battle._set_anim(unit, kind)
		_expect(unit["anim_hold"], 0.0, kind + " clears idle hold")
		battle._process(0.07)
		_expect(unit["anim_frame"], 1, kind + " advances immediately")
	battle._cleanup()
	battle.free()
	print("ENTITY_ANIMATION ", "PASS" if _failures.is_empty() else "FAIL", " checks=", _checks)
	for failure in _failures:
		push_error(failure)
	get_tree().quit(0 if _failures.is_empty() else 1)

func _entity(type: int, wait: int = 0, hold: bool = false) -> EntityRoot:
	var raw: Array = []
	raw.resize(96)
	raw.fill(0)
	raw[4] = 1
	raw[9] = 4 if type == 20 else 1
	raw[13] = 1
	raw[51] = 147
	raw[53] = 8
	raw[64] = 60
	raw[68] = 9
	raw[66] = wait
	raw[69] = 1 if hold else 0
	var rec := EntityRecord.from_dict({"index": 0, "type": type, "flags": 3 | (0x10000 if type == 20 and wait == 0 else 0), "raw": raw})
	var entity := ENTITY.instantiate() as EntityRoot
	add_child(entity)
	entity.setup(rec, null, sequence)
	entity.set_process(false)
	return entity

func _expect(actual: Variant, expected: Variant, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s actual=%s expected=%s" % [label, actual, expected])
