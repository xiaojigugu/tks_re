class_name PetFollower
extends Node2D
## Map-only follower rendered from the original WarPC Awt/Awk JVG frames.

const FOLLOW_DISTANCE := 38.0
const SAMPLE_DISTANCE := 5.0
const MAX_TRAIL_POINTS := 160
const FRAME_SECONDS := 0.06
const PET_SPEED := 150.0
const IDLE_HOLD_SECONDS := 0.12
const TARGET_HEIGHTS := {
	129: 44.0,
	132: 48.0,
	133: 58.0,
	134: 54.0,
	135: 58.0,
	136: 46.0,
	137: 42.0,
	138: 50.0,
	140: 42.0,
}

@onready var sprite: Sprite2D = $Sprite

var _player: EntityRoot
var _sequence: FrameSequence
var _pet_uid := -1
var _warpc_id := -1
var _idle_frames: Array = []
var _move_frames: Array = []
var _direction := 5
var _frame_index := 0
var _frame_accum := 0.0
var _sprite_scale := 0.5
var _last_texture_path := ""
var _trail: Array[Vector2] = []
var _last_player_position := Vector2.ZERO
var _moving := false
var _ground_offset := 0.0
var _idle_hold := 0.0

func _ready() -> void:
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 0
	set_process(true)
	queue_redraw()

func configure(pet: Dictionary, sequence: FrameSequence) -> void:
	var species := BeastCatalog.species(int(pet.get("species_id", -1)))
	var warpc_id := int(species.get("warpc_id", -1))
	var pet_uid := int(pet.get("pet_uid", -1))
	if _pet_uid == pet_uid and _warpc_id == warpc_id:
		return
	_pet_uid = pet_uid
	_warpc_id = warpc_id
	_sequence = sequence
	var block := warpc_id + 12
	_idle_frames = sequence.block_frames("Awt", block)
	_move_frames = sequence.block_frames("Awk", block)
	if _move_frames.is_empty():
		_move_frames = _idle_frames
	_sprite_scale = _calculate_sprite_scale(_idle_frames, warpc_id)
	_frame_index = 0
	_frame_accum = 0.0
	_refresh_frame(true)

func bind_player(player: EntityRoot) -> void:
	_player = player
	_trail.clear()
	if _player == null or not is_instance_valid(_player):
		hide()
		return
	var forward := _direction_vector(_player.direction)
	var player_position := _player.global_position
	_last_player_position = player_position
	_trail.append(player_position - forward * FOLLOW_DISTANCE)
	_trail.append(player_position)
	global_position = player_position - forward * FOLLOW_DISTANCE
	_direction = _player.direction
	_moving = false
	_idle_hold = 0.0
	_frame_index = 0
	_refresh_frame(true)
	show()

func _process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		hide()
		return
	_sync_grounding()
	var player_position := _player.global_position
	var moved := player_position.distance_to(_last_player_position)
	var player_moved := moved > 0.001
	_last_player_position = player_position
	if moved > 160.0:
		bind_player(_player)
		return
	# 玩家每个逻辑拍移动一次；宠物也必须只在这同一拍移动，
	# 否则相机逐拍锁定后，宠物会在两次位移之间滑动、再被相机跳步扯回，
	# 屏幕上就是 10px 锯齿，走路帧完全看不出来。
	if player_moved:
		if _trail.is_empty() or player_position.distance_to(_trail.back()) >= SAMPLE_DISTANCE:
			_trail.append(player_position)
			while _trail.size() > MAX_TRAIL_POINTS:
				_trail.pop_front()
	var target := _trailing_position(player_position)
	var distance := global_position.distance_to(target)
	var player_walking := _player.manual_moving or _player.moving \
		or (_player.record != null and _player.record.busy)
	if player_moved:
		# 跟随步长取玩家本拍实际位移：宠物与玩家同拍同速，
		# 屏幕相对位置稳定，Awk 行走循环才能连续看清。
		var step := moved
		if step < 1.0:
			step = PET_SPEED * FRAME_SECONDS
		# 被转弯或阻挡甩远时逐拍补一点，避免永远追不上；
		# 只补超出部分的一小段，不把宠物瞬移到目标点。
		if distance > step + 2.0:
			step = minf(distance, step + (distance - step) * 0.35)
		var before := global_position
		global_position = global_position.move_toward(target, step)
		# 朝向必须取本拍真实位移方向。若拿「已落点→目标」求方向，
		# 稳态跟随会落在目标上得到同格，朝向永远停在绑定时的旧方向，
		# 就会出现「向右走却播背面/镜像那一组、看起来像没走路帧」。
		var facing := MapClickWalk._direction_to(
			Vector2i(before.round()),
			Vector2i(global_position.round()),
			8
		)
		if facing <= 0:
			facing = MapClickWalk._direction_to(
				Vector2i(global_position.round()),
				Vector2i(target.round()),
				8
			)
		if facing > 0:
			_direction = facing
		_set_moving(true)
		_idle_hold = IDLE_HOLD_SECONDS
	elif player_walking:
		_set_moving(true)
		_idle_hold = IDLE_HOLD_SECONDS
	elif distance > 1.0:
		var before := global_position
		global_position = global_position.move_toward(target, PET_SPEED * delta)
		var facing := MapClickWalk._direction_to(
			Vector2i(before.round()),
			Vector2i(global_position.round()),
			8
		)
		if facing <= 0:
			facing = MapClickWalk._direction_to(
				Vector2i(global_position.round()),
				Vector2i(target.round()),
				8
			)
		if facing > 0:
			_direction = facing
		_set_moving(true)
		_idle_hold = IDLE_HOLD_SECONDS
	elif _idle_hold > 0.0:
		_idle_hold = maxf(0.0, _idle_hold - delta)
	else:
		_direction = _player.direction
		_set_moving(false)
	_frame_accum += delta
	while _frame_accum >= FRAME_SECONDS:
		_frame_accum -= FRAME_SECONDS
		_advance_frame()

func _trailing_position(player_position: Vector2) -> Vector2:
	var remaining := FOLLOW_DISTANCE
	var segment_end := player_position
	for index in range(_trail.size() - 1, -1, -1):
		var point := _trail[index]
		var segment_length := segment_end.distance_to(point)
		if segment_length >= remaining and segment_length > 0.0:
			return segment_end.lerp(point, remaining / segment_length)
		remaining -= segment_length
		segment_end = point
	return _trail.front() if not _trail.is_empty() else player_position

func _advance_frame() -> void:
	var frames := _move_frames if _moving else _idle_frames
	var frame_count := int(frames.size() / 4)
	if frame_count <= 1:
		_frame_index = 0
	else:
		_frame_index = posmod(_frame_index + 1, frame_count)
	_refresh_frame(false)

## 待机/行走切换必须立刻换贴图；等到下一次 60ms 帧推进才换，
## 起步时会继续显示 Awt 待机帧达一两拍，看起来就像「移动帧没了」。
func _set_moving(value: bool) -> void:
	if _moving == value:
		return
	_moving = value
	_frame_index = 0
	_frame_accum = 0.0
	_refresh_frame(true)

func _refresh_frame(force: bool) -> void:
	var frames := _move_frames if _moving else _idle_frames
	if frames.is_empty():
		sprite.texture = null
		return
	var per_direction := maxi(1, int(frames.size() / 4))
	var direction_group := clampi((_direction - 1) >> 1, 0, 3)
	var local_frame := posmod(_frame_index, per_direction)
	var frame_index := clampi(direction_group * per_direction + local_frame, 0, frames.size() - 1)
	var frame: Dictionary = frames[frame_index]
	var library := "Awk" if _moving else "Awt"
	var texture_path := "jvg/%s/%s" % [library, String(frame.get("png", ""))]
	if force or texture_path != _last_texture_path:
		sprite.texture = Assets.load_texture(texture_path)
		_last_texture_path = texture_path
	sprite.position.x = float(frame.get("x_off", 0)) * _sprite_scale
	sprite.scale = Vector2.ONE * _sprite_scale
	_sync_grounding()

func _sync_grounding() -> void:
	var ground_offset := _player_ground_offset()
	var changed := not is_equal_approx(_ground_offset, ground_offset)
	_ground_offset = ground_offset
	if sprite.texture != null:
		sprite.position.y = _ground_offset - sprite.texture.get_height() * _sprite_scale
	if changed:
		queue_redraw()

func _player_ground_offset() -> float:
	if _player == null or not is_instance_valid(_player) or _player.sprite == null:
		return 0.0
	var player_sprite := _player.sprite
	if player_sprite.sprite_frames == null:
		return 0.0
	var animation := String(player_sprite.animation)
	if not player_sprite.sprite_frames.has_animation(animation):
		return 0.0
	var frame_count := player_sprite.sprite_frames.get_frame_count(animation)
	if frame_count <= 0:
		return 0.0
	var frame_index := clampi(player_sprite.frame, 0,
		frame_count - 1)
	var player_texture := player_sprite.sprite_frames.get_frame_texture(animation, frame_index)
	if player_texture == null:
		return 0.0
	return player_sprite.position.y + player_sprite.offset.y + player_texture.get_height()

func _draw() -> void:
	# 跟随节点使用角色脚底坐标。补一枚小型地面阴影，让落点和角色一致。
	draw_set_transform(Vector2(0, _ground_offset + 1.0), 0.0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 10.0, Color(0.05, 0.04, 0.03, 0.32))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _calculate_sprite_scale(frames: Array, warpc_id: int) -> float:
	var source_height := 0.0
	for frame: Dictionary in frames:
		source_height = maxf(source_height, float(frame.get("h", 0)))
	if source_height <= 0.0:
		return 0.5
	var target_height := float(TARGET_HEIGHTS.get(warpc_id, 46.0))
	return clampf(target_height / source_height, 0.25, 0.75)

func _direction_vector(direction: int) -> Vector2:
	var direction_index := clampi(direction - 1, 0, MapClickWalk.DIRECTIONS.size() - 1)
	return MapClickWalk.DIRECTIONS[direction_index].normalized()
