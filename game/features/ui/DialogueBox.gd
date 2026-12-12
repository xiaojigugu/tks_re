extends Control
class_name DialogueBox

signal advanced
signal choice_selected(index: int)
signal name_submitted(name: String)

@onready var _panel: Panel = %Panel
@onready var _name_panel: Panel = %NamePanel
@onready var _name_label: Label = %NameLabel
@onready var _text_label: RichTextLabel = %TextLabel
@onready var _portrait_frame: Panel = %PortraitFrame
@onready var _portrait: TextureRect = %Portrait
@onready var _hint_label: Label = %HintLabel
@onready var _center_label: Label = %CenterLabel
@onready var _choice_panel: Panel = %ChoicePanel
@onready var _choice_question: Label = %ChoiceQuestion
@onready var _choice_scroll: ScrollContainer = %ChoiceScroll
@onready var _choice_list: VBoxContainer = %ChoiceList
var _choice_buttons: Array = []
var _choice_active := false
var _choice_sequence := 0
var _choice_index := 0
@onready var _name_entry_panel: Panel = %NameEntryPanel
@onready var _name_entry_edit: LineEdit = %NameEntryEdit
var _name_entry_active := false

const CHOICE_BUTTON_SCENE: PackedScene = preload("res://features/ui/components/DialogueChoiceButton.tscn")
## 选择项菜单保持紧凑：原版 MenuTalk 是窄列表，不再使用接近全屏的 460×330 面板。
const CHOICE_PANEL_WIDTH := 340.0
const CHOICE_PANEL_X := (640.0 - CHOICE_PANEL_WIDTH) * 0.5
const CHOICE_PANEL_Y := 110.0
const CHOICE_PANEL_PADDING := 16.0
const CHOICE_QUESTION_HEIGHT := 44.0
const CHOICE_ROW_HEIGHT := 30.0
const CHOICE_MAX_VISIBLE_ROWS := 6
var _typing := false
var _type_progress := 0.0
var _type_total := 0
var _blink := 0.0
var _center_tween: Tween
@onready var _voice: AudioStreamPlayer = $Voice

func _ready() -> void:
	_name_entry_edit.text_submitted.connect(_submit_name)
	$NameEntryPanel/ConfirmButton.pressed.connect(func(): _submit_name(_name_entry_edit.text))
	hide()
	set_process(true)

func show_name_input(current_name: String) -> String:
	show()
	_panel.visible = false
	_name_panel.visible = false
	_center_label.visible = false
	_choice_panel.visible = false
	_name_entry_panel.visible = true
	_name_entry_active = true
	_name_entry_edit.text = current_name
	_name_entry_edit.grab_focus()
	_name_entry_edit.select_all()
	var result: String = await name_submitted
	_name_entry_active = false
	_name_entry_panel.visible = false
	_panel.visible = true
	hide()
	return result

func _submit_name(value: String) -> void:
	if not _name_entry_active:
		return
	var trimmed := value.strip_edges()
	if trimmed.is_empty():
		trimmed = "天翔"
	name_submitted.emit(trimmed)

func _portrait_for_entity(entity_id: int) -> Texture2D:
	if entity_id < 0:
		return null
	var character_id := GameData.character_for_entity(entity_id)
	if character_id >= 0:
		var portrait_id := int(GameData.warpc(character_id).get("portrait", 0))
		if portrait_id > 0:
			return GameData.portrait_texture(portrait_id, GameData.PORTRAIT_FA_LARGE)
	return null

func _set_portrait(entity_id: int) -> void:
	var texture := _portrait_for_entity(entity_id)
	_portrait.texture = texture
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR \
		if texture != null else CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait_frame.visible = texture != null
	if texture != null:
		_text_label.position = Vector2(118, 12)
		_text_label.size = Vector2(466, 96)
	else:
		_text_label.position = Vector2(18, 12)
		_text_label.size = Vector2(568, 96)

func show_line(speaker: String, text: String, portrait_entity: int = -1, voice_text_id: int = -1) -> void:
	show()
	_name_panel.visible = not speaker.is_empty()
	_name_label.text = speaker
	_set_portrait(portrait_entity)
	# 原版 sub_44E49C 按 FCOLOR 分段上色：TKT 里的关键词（人名/九鼎等）本来就是红的。
	var segments := GameData.display_segments(voice_text_id) if voice_text_id >= 0 else []
	if segments.is_empty():
		segments = [{"text": text, "color": 17}]
	_text_label.text = GameData.segments_to_bbcode(segments)
	_type_total = _text_label.get_total_character_count()
	_type_progress = 0.0
	_typing = _type_total > 0
	_text_label.visible_characters = 0 if _typing else -1
	_hint_label.visible = not _typing
	_blink = 0.0
	_play_voice(voice_text_id)

## 开场等关键场景的配音按台词文本 ID 存放（assets/audio/voice/<id>.wav）。
## 没有对应文件的台词静默跳过，不影响原有流程。
func _play_voice(text_id: int) -> void:
	if text_id < 0:
		return
	var path := Assets.file_path("audio/voice/%d.wav" % text_id)
	if not FileAccess.file_exists(path):
		return
	var stream := AudioStreamWAV.load_from_file(path)
	if stream == null:
		return
	_voice.stream = stream
	_voice.play()

func stop_voice() -> void:
	if _voice != null and _voice.playing:
		_voice.stop()

func show_and_wait(speaker: String, text: String, portrait_entity: int = -1) -> void:
	show_line(speaker, text, portrait_entity)
	await advanced

func show_choice(text: String, options: Array) -> int:
	_choice_sequence += 1
	show()
	_choice_active = true
	_typing = false
	_panel.visible = false
	_name_panel.visible = false
	_center_label.visible = false
	_choice_panel.visible = true
	_choice_question.text = text
	_choice_question.visible = not text.strip_edges().is_empty()
	for child in _choice_list.get_children():
		_choice_list.remove_child(child)
		child.queue_free()
	_choice_buttons.clear()
	for i in options.size():
		var button := CHOICE_BUTTON_SCENE.instantiate() as Button
		button.text = "%d．%s" % [i + 1, String(options[i])]
		button.pressed.connect(_choose.bind(i))
		button.focus_entered.connect(_on_choice_focused.bind(i))
		_choice_list.add_child(button)
		_choice_buttons.append(button)
	_layout_choice_panel()
	_choice_index = clampi(_choice_index, 0, maxi(0, _choice_buttons.size() - 1))
	_focus_choice()
	var result: int = await choice_selected
	_choice_active = false
	_choice_panel.visible = false
	_panel.visible = true
	hide()
	return result

func _layout_choice_panel() -> void:
	var question_visible := not _choice_question.text.strip_edges().is_empty()
	var question_height := CHOICE_QUESTION_HEIGHT if question_visible else 0.0
	var visible_rows := clampi(_choice_buttons.size(), 1, CHOICE_MAX_VISIBLE_ROWS)
	var list_height := visible_rows * CHOICE_ROW_HEIGHT
	_choice_panel.position = Vector2(CHOICE_PANEL_X, CHOICE_PANEL_Y)
	_choice_panel.size = Vector2(CHOICE_PANEL_WIDTH,
		CHOICE_PANEL_PADDING * 2.0 + question_height + list_height)
	_choice_question.position = Vector2(CHOICE_PANEL_PADDING, 12)
	_choice_question.size = Vector2(
		CHOICE_PANEL_WIDTH - CHOICE_PANEL_PADDING * 2.0, question_height)
	_choice_scroll.position = Vector2(
		CHOICE_PANEL_PADDING - 2.0, 12.0 + question_height)
	_choice_scroll.size = Vector2(
		CHOICE_PANEL_WIDTH - CHOICE_PANEL_PADDING * 2.0 + 4.0, list_height)
	_choice_list.custom_minimum_size = Vector2(
		CHOICE_PANEL_WIDTH - CHOICE_PANEL_PADDING * 2.0, 0)
	for button in _choice_buttons:
		button.custom_minimum_size = Vector2(
			CHOICE_PANEL_WIDTH - CHOICE_PANEL_PADDING * 2.0, CHOICE_ROW_HEIGHT - 4.0)
		button.add_theme_font_size_override("font_size", 14)

func _focus_choice() -> void:
	for i in _choice_buttons.size():
		var button: Button = _choice_buttons[i]
		button.modulate = Color(1, 1, 1) if i == _choice_index else Color(0.78, 0.78, 0.78)
	if _choice_index >= 0 and _choice_index < _choice_buttons.size():
		_choice_buttons[_choice_index].grab_focus()
		_choice_scroll.ensure_control_visible(_choice_buttons[_choice_index])

func _on_choice_focused(index: int) -> void:
	if not _choice_active or index == _choice_index:
		return
	_choice_index = index
	for i in _choice_buttons.size():
		_choice_buttons[i].modulate = Color(1, 1, 1) if i == index \
			else Color(0.78, 0.78, 0.78)
	if index >= 0 and index < _choice_buttons.size():
		_choice_scroll.ensure_control_visible(_choice_buttons[index])

func _choose(index: int) -> void:
	if not _choice_active or index < 0 or index >= _choice_buttons.size():
		return
	_choice_active = false
	if is_inside_tree():
		get_viewport().gui_release_focus()
	choice_selected.emit(index)

func _move_choice(step: int) -> void:
	if _choice_buttons.is_empty():
		return
	_choice_index = posmod(_choice_index + step, _choice_buttons.size())
	_focus_choice()

func cancel_choice() -> void:
	if not _choice_active:
		return
	_choice_active = false
	if is_inside_tree():
		get_viewport().gui_release_focus()
	choice_selected.emit(-1)

func _process(delta: float) -> void:
	if not visible:
		return
	if _typing:
		_type_progress += delta * 42.0
		_text_label.visible_characters = int(_type_progress)
		if _type_progress >= float(_type_total):
			_finish_typing()
	else:
		_blink += delta
		_hint_label.modulate.a = 0.45 + 0.35 * sin(_blink * 3.4)

func _finish_typing() -> void:
	_typing = false
	_text_label.visible_characters = -1
	_hint_label.visible = true

func advance_now() -> void:
	if not visible:
		return
	if _name_entry_active:
		# 自动推进/调试模式下没人按确认键，直接用当前输入框内容提交，
		# 否则 SetCursor(0) 之后的整条剧情会永久卡在命名面板。
		_submit_name(_name_entry_edit.text)
		return
	if _choice_active:
		# 同理：MenuTalk 选项面板也需要一次确认，自动模式下按当前焦点项提交，
		# 否则九鼎七齐的「选将」等剧情会永久停在这里。
		if _choice_index >= 0 and _choice_index < _choice_buttons.size():
			_choose(_choice_index)
		return
	if _typing:
		_finish_typing()
		return
	stop_voice()
	hide()
	advanced.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _name_entry_active:
		return
	if _choice_active:
		_handle_choice_input(event)
		return
	var advance_event := false
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		advance_event = mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT
	elif event.is_action_pressed("ui_accept"):
		advance_event = true
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and (key.keycode == KEY_SPACE or key.keycode == KEY_ENTER):
			advance_event = true
	if not advance_event:
		return
	get_viewport().set_input_as_handled()
	if _typing:
		_finish_typing()
		return
	hide()
	advanced.emit()

func _handle_choice_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	var key := key_event.keycode
	if key >= KEY_1 and key <= KEY_9:
		_choose(key - KEY_1)
	elif key == KEY_UP or key == KEY_W:
		_move_choice(-1)
	elif key == KEY_DOWN or key == KEY_S:
		_move_choice(1)
	elif key == KEY_ENTER or key == KEY_KP_ENTER or key == KEY_SPACE:
		_choose(_choice_index)
	else:
		return
	get_viewport().set_input_as_handled()

func show_center(text: String, duration: float = 1.8) -> void:
	_center_label.text = text
	_center_label.visible = true
	_center_label.modulate.a = 1.0
	if _center_tween != null and _center_tween.is_valid():
		_center_tween.kill()
	_center_tween = create_tween()
	_center_tween.tween_interval(duration)
	_center_tween.tween_property(_center_label, "modulate:a", 0.0, 0.35)
	_center_tween.tween_callback(func(): _center_label.visible = false)
	await _center_tween.finished
