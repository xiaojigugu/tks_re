extends Node
## 原版音效与音乐播放。
##
## 用引擎组件而不是手写池：
##   · 一次性音效 → `AudioStreamPolyphonic`（一个播放实例可叠加任意多路，
##     自带 voice 管理），不再自己维护 8 个 AudioStreamPlayer 与轮转下标。
##   · 停止指定音效 → 只停「该 sound_id 的 voice」。原版 `StopSound(id)`（全库仅 4 处、
##     只涉及 2 个 ID）语义就是「停掉这个音效」，所以按 id 记 voice 就够。
##   · 背景音乐 → 单路 `AudioStreamPlayer`（本来就只播一首），音量走 AudioServer 总线。
##
## 保真依据：原版 sub_451C38 按调用来源选包——菜单/剧情 = SSF、战斗 = SWS。
## 菜单点击固定 SSF 轨 0（见逆向指南 §四.3/§六）。

const SFX_BANKS := ["SSF", "SWS", "SMG"]
const MENU_SFX := 0
## 原版同一音效可叠加；Polyphonic 的最大同时发声数，够覆盖一屏特效。
const MAX_VOICES := 32
## AudioServer 异步删除停止的播放实例，退出前留出一次短暂的混音清理窗口。
## 4.7.2 在数据自检退出时，0.6 秒仍可能留下 MP3 播放实例。
const SHUTDOWN_DRAIN_SECONDS := 2.0

@onready var _sfx: AudioStreamPlayer = %SFX
var _sfx_playback: AudioStreamPlaybackPolyphonic
## 剧情/地图实体音效：原版 sub_451C38 在同一 sound_id 上先停再播，
## 不同 id 可叠加；UI 点击仍走上面的 Polyphonic。
@onready var _story_sfx: AudioStreamPlayer = %StorySFX
## voice id → sound_id，只记录剧情/实体音效，供 StopSound 精确停某一路。
var _story_voices: Dictionary = {}
var _story_playback: AudioStreamPlaybackPolyphonic
@onready var _bgm: AudioStreamPlayer = %BGM
## voice id → sound_id，用于 StopSound 精确停某一路。
var _voice_sounds: Dictionary = {}
var _sfx_muted := false
var _bgm_muted := false
var _sfx_volume := 4
var _bgm_volume := 5
var _shutdown_requested := false
var _background_suspended := false
var _master_mute_before_suspend := false
var _suspended_players: Array[AudioStreamPlayer] = []
var _suspended_videos: Array[VideoStreamPlayer] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _exit_tree() -> void:
	_stop_all_audio()

func _release_audio() -> void:
	# The polyphonic playback is held both by the player and this service.
	# Stop voices and release our references before AudioServer shuts down.
	_sfx.stop()
	_sfx.stream = null
	_story_sfx.stop()
	_story_sfx.stream = null
	_story_voices.clear()
	_story_playback = null
	_bgm.stop()
	_bgm.stream = null
	_voice_sounds.clear()
	_sfx_playback = null
	if Assets != null and Assets.has_method("clear_audio_cache"):
		Assets.clear_audio_cache()

func shutdown() -> void:
	## 调用者 await 后再退出；autoload 由 SceneTree 正常销毁。
	_shutdown_requested = true
	_stop_all_audio()
	await get_tree().create_timer(SHUTDOWN_DRAIN_SECONDS, true, false, true).timeout

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			suspend_audio()
		NOTIFICATION_APPLICATION_RESUMED:
			resume_audio()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_stop_all_audio()

## 切后台时暂停所有音频和视频，避免 iOS/Android 在后台继续出声。
func suspend_audio() -> void:
	if _shutdown_requested or _background_suspended:
		return
	_background_suspended = true
	_suspended_players.clear()
	_suspended_videos.clear()
	for node in _audio_nodes():
		var player := node as AudioStreamPlayer
		if player == null or not player.playing or player.stream_paused:
			continue
		player.stream_paused = true
		_suspended_players.append(player)
	for node in _video_nodes():
		var video := node as VideoStreamPlayer
		if video == null or video.stream == null or video.paused:
			continue
		video.paused = true
		_suspended_videos.append(video)
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		_master_mute_before_suspend = AudioServer.is_bus_mute(master)
		AudioServer.set_bus_mute(master, true)

func resume_audio() -> void:
	if not _background_suspended or _shutdown_requested:
		return
	_background_suspended = false
	for player in _suspended_players:
		if is_instance_valid(player):
			player.stream_paused = false
	for video in _suspended_videos:
		if is_instance_valid(video):
			video.paused = false
	_suspended_players.clear()
	_suspended_videos.clear()
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, _master_mute_before_suspend)

## 退出时停止场景树内所有音频源，包括对白配音和片尾视频，
## 不再只依赖 Audio 自己的两个播放器。
func _stop_all_audio() -> void:
	_background_suspended = false
	_suspended_players.clear()
	_suspended_videos.clear()
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, true)
	_release_audio()
	for node in _audio_nodes():
		var player := node as AudioStreamPlayer
		if player == null:
			continue
		player.stop()
		player.stream = null
	for node in _video_nodes():
		var video := node as VideoStreamPlayer
		if video == null:
			continue
		video.stop()
		video.stream = null

func _audio_nodes() -> Array:
	if get_tree() == null:
		return []
	return get_tree().root.find_children("*", "AudioStreamPlayer", true, false)

func _video_nodes() -> Array:
	if get_tree() == null:
		return []
	return get_tree().root.find_children("*", "VideoStreamPlayer", true, false)


## 菜单点击音：原版所有菜单交互都用 SSF 轨 0。
func play_menu_sfx() -> void:
	play_sfx(MENU_SFX)

func play_sfx(sound_id: int) -> void:
	if _shutdown_requested or _sfx_muted:
		return
	var stream := _find_sfx(sound_id)
	if stream == null:
		return
	# Start the polyphonic mixer when its first voice is actually needed.
	if not _sfx.playing:
		_sfx.play()
		_sfx_playback = _sfx.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if _sfx_playback == null:
		return
	var voice := _sfx_playback.play_stream(stream)
	if voice >= 0:
		_voice_sounds[voice] = sound_id

## 原版脚本 PlaySound / 实体帧音效（sub_451C38）。
## 同一 sound_id 先停再播，不同 sound_id 可叠加；第二参数是循环位。
func play_story_sfx(sound_id: int, loop: bool = false) -> void:
	if _shutdown_requested or _sfx_muted:
		return
	var stream := Assets.load_wav("audio/wav/SSF/%03d.wav" % sound_id)
	if stream == null:
		return
	# 首次播放时 _story_playback 还不存在；先起播放器再停同 id，避免重复 stop 空转。
	if not _story_sfx.playing:
		_story_sfx.play()
		_story_playback = _story_sfx.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if _story_playback == null:
		return
	stop_story_sfx(sound_id)
	_prune_finished_story_voices()
	stream = _stream_for_playback(stream, loop)
	var voice := _story_playback.play_stream(stream)
	if voice >= 0:
		_story_voices[voice] = sound_id

## 原版 StopSound(id)：停掉该音效当前所有在播的 voice。
func stop_sfx(sound_id: int) -> void:
	stop_story_sfx(sound_id)
	if _sfx_playback == null:
		return
	for voice in _voice_sounds.keys():
		if int(_voice_sounds[voice]) != sound_id:
			continue
		_sfx_playback.stop_stream(voice)
		_voice_sounds.erase(voice)

func stop_story_sfx(sound_id: int) -> void:
	if _story_playback == null:
		return
	for voice in _story_voices.keys():
		if int(_story_voices[voice]) != sound_id:
			continue
		_story_playback.stop_stream(voice)
		_story_voices.erase(voice)

## 自然播完的 voice 不占混音资源，但要从 id 表中移除，避免长期游玩后累积。
func _prune_finished_story_voices() -> void:
	if _story_playback == null:
		return
	for voice in _story_voices.keys():
		if not _story_playback.is_stream_playing(voice):
			_story_voices.erase(voice)

## 原版切场景入口会停掉当前音效，避免长音效拖入下一张地图。
func stop_all_sfx() -> void:
	if _story_playback != null:
		for voice in _story_voices.keys():
			_story_playback.stop_stream(voice)
	_story_voices.clear()
	_story_sfx.stop()
	_story_playback = null
	if _sfx_playback != null:
		for voice in _voice_sounds.keys():
			_sfx_playback.stop_stream(voice)
	_sfx.stop()
	_sfx_playback = null
	_voice_sounds.clear()

func _stream_for_playback(stream: AudioStream, loop: bool) -> AudioStream:
	if not loop or not (stream is AudioStreamWAV):
		return stream
	var wav := (stream as AudioStreamWAV).duplicate() as AudioStreamWAV
	var frames := int(round(wav.get_length() * wav.mix_rate))
	if frames > 0:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = frames
	return wav

func _find_sfx(sound_id: int) -> AudioStream:
	var file_name := "%03d.wav" % sound_id
	for bank in SFX_BANKS:
		var stream := Assets.load_wav("audio/wav/%s/%s" % [bank, file_name])
		if stream != null:
			return stream
	return null

func play_bgm(index: int, loop: bool = true) -> void:
	if _shutdown_requested:
		return
	var path := Assets.file_path("audio/bgm/%04d.mp3" % index)
	if not FileAccess.file_exists(path):
		return
	var stream := AudioStreamMP3.load_from_file(path)
	if stream == null:
		return
	# Release the previous decoded stream before replacing it.  Godot keeps the
	# old playback object alive until the player loses its stream reference.
	_bgm.stop()
	_bgm.stream = null
	stream.loop = loop
	_bgm.stream = stream
	_bgm.play()

func stop_bgm() -> void:
	_bgm.stop()
	# Clearing the stream here matters when a caller quits immediately after a
	# script command or a diagnostic check; waiting for autoload teardown leaks
	# AudioStreamMP3/AudioStreamPlaybackMP3 in that path.
	_bgm.stream = null

func set_sfx_muted(muted: bool) -> void:
	_sfx_muted = muted
	# 已开始播放的 voice 不受 `play_sfx` 的早退保护，必须同步把通道压到 -80dB。
	_apply_volume(_sfx, _sfx_volume)
	_apply_volume(_story_sfx, _sfx_volume)

## 原版音量档位 1..5（存档 var 1/2），每档 3dB。
func set_sfx_volume(volume: int) -> void:
	_sfx_volume = clampi(volume, 1, 5)
	_apply_volume(_sfx, _sfx_volume)
	_apply_volume(_story_sfx, _sfx_volume)

func set_bgm_volume(volume: int) -> void:
	_bgm_volume = clampi(volume, 1, 5)
	_apply_volume(_bgm, _bgm_volume)

func set_bgm_muted(muted: bool) -> void:
	_bgm_muted = muted
	_apply_volume(_bgm, _bgm_volume)

func _apply_volume(player: AudioStreamPlayer, volume: int) -> void:
	if player == null:
		return
	var muted := _bgm_muted if player == _bgm else _sfx_muted
	if muted:
		player.volume_db = -80.0
	else:
		player.volume_db = -3.0 * (5 - volume)
