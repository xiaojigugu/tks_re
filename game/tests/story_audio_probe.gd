extends Node
## 剧情音效回归：实体帧音效、PlaySound 循环位、替换语义与切场景停声。

const ENTITY: PackedScene = preload("res://features/world/map/entity/MapEntity.tscn")

@onready var sequence: FrameSequence = $Sequence
var _checks := 0
var _failures: Array[String] = []

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var bird := EntityRecord.from_dict(GameData.entity(339))
	var bird_events := bird.animation_sound_events()
	_expect(bird_events.size() == 1
		and int(bird_events[0].get("sound", -1)) == 49
		and int(bird_events[0].get("frame", -1)) == 0,
		true, "changsha bird uses SSF049 at frame 0")

	Audio.stop_all_sfx()
	var entity := ENTITY.instantiate() as EntityRoot
	add_child(entity)
	entity.setup(bird, null, sequence)
	entity.set_process(false)
	entity.animator.advance_ani_tick()
	_expect(Audio._story_voices.values().has(49), true,
		"bird frame cue starts SSF049")

	Audio.play_story_sfx(34, true)
	_expect(Audio._story_voices.values().has(34), true, "looping story cue starts")
	_expect(Audio._story_voices.size(), 2, "different ids coexist")
	var looped := Assets.load_wav("audio/wav/SSF/034.wav") as AudioStreamWAV
	var loop_copy := Audio._stream_for_playback(looped, true) as AudioStreamWAV
	_expect(loop_copy.loop_mode, AudioStreamWAV.LOOP_FORWARD, "loop flag reaches WAV")
	_expect(loop_copy.loop_end > 0, true, "loop end covers decoded samples")
	_expect(looped.loop_mode, AudioStreamWAV.LOOP_DISABLED, "cached WAV stays one-shot")

	Audio.play_story_sfx(25)
	_expect(Audio._story_voices.size(), 3, "PlaySound 25 adds a voice")
	Audio.play_story_sfx(25)
	_expect(Audio._story_voices.size(), 3, "same id stops before replay")
	Audio.play_story_sfx(26)
	_expect(Audio._story_voices.values().has(26), true, "PlaySound 26 starts")
	Audio.stop_story_sfx(26)
	_expect(not Audio._story_voices.values().has(26), true,
		"StopSound stops only that cue")
	_expect(Audio._story_voices.values().has(34), true,
		"StopSound leaves other ids playing")

	var vm_source := FileAccess.get_file_as_string(
		"res://features/story/script_runtime/ScriptVM.gd")
	_expect(vm_source.contains(
		"Audio.play_story_sfx(_arg(args, 0), _arg(args, 1, 0) != 0)"),
		true, "PlaySound forwards its loop word")
	var horse := EntityRecord.from_dict(GameData.entity(361))
	var horse_events := horse.animation_sound_events()
	_expect(horse_events.size() == 1
		and int(horse_events[0].get("sound", -1)) == 46,
		true, "stable horse (type 200) also has a frame cue")
	_expect([bird.uses_ani(), horse.uses_ani()], [true, false],
		"only type 20/Ani type 200 entities tick 408704")
	var gate := EntityRecord.from_dict(GameData.entity(2))
	_expect(gate.animation_sound_events().is_empty(), true,
		"type 10 gate lines are not parsed as sounds")

	Audio.stop_all_sfx()
	entity.free()
	await Audio.shutdown()
	print("STORY_AUDIO ", "PASS" if _failures.is_empty() else "FAIL",
		" checks=", _checks)
	for failure in _failures:
		push_error(failure)
	get_tree().quit(0 if _failures.is_empty() else 1)

func _expect(actual: Variant, expected: Variant, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s actual=%s expected=%s" % [label, actual, expected])
