class_name TouchControls
extends CanvasLayer

enum Gesture { PENDING, DRAG, RIGHT_CLICK, SCROLL, PAN, BLOCKED }

const DRAG_DISTANCE := 12.0
const SCROLL_DISTANCE := 24.0

@onready var _toolbar: HBoxContainer = %Toolbar
@onready var _back_button: Button = %BackButton

var _main: Node
var _finger := -1
var _touches: Dictionary[int, Vector2] = {}
var _start := Vector2.ZERO
var _position := Vector2.ZERO
var _gesture := Gesture.PENDING
var _scroll_distance := 0.0
var _held_button: MouseButton = MOUSE_BUTTON_NONE
var _suspended := false
var _previous_pause := false

static func is_touch_enabled() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") \
		or OS.get_environment("SANGUO_TOUCH") == "1"

func _ready() -> void:
	visible = is_touch_enabled()
	set_process(visible)
	set_process_input(visible)
	if visible:
		BattleBitmapFont.apply(_back_button, &"text16", Color(1.0, 0.94, 0.8))
		get_viewport().size_changed.connect(_layout_toolbar)
		_back_button.pressed.connect(_go_back)
		_layout_toolbar()

func configure(main: Node) -> void:
	_main = main
	if visible:
		_update_toolbar()

func _layout_toolbar() -> void:
	var safe_area := DisplayServer.get_display_safe_area()
	var safe_start := get_viewport().get_screen_transform().affine_inverse() \
		* Vector2(safe_area.position)
	_toolbar.position = Vector2(maxf(8.0, safe_start.x + 8.0),
		maxf(8.0, safe_start.y + 8.0))

func _update_toolbar() -> void:
	var playing: bool = not _main.title_screen.visible and not _main.ending_ui.visible
	var modal: bool = _main.game_menu.visible or _main.shop_ui.visible \
		or _main.battle_ui.visible or _main.minigame_ui.visible
	# 环境脚本会常驻 vm_scripts，不能拿它判断“玩家不可操作”。
	var map_blocked: bool = is_instance_valid(_main.current_map) \
		and not _main.current_map.can_open_menu()
	var confirming := _awaiting_confirmation()
	# 对白/气泡等待确认时，点屏幕任意位置已经能继续，左上角按钮只会重复
	# 同一操作；战斗界面则用双指右击完成取消/返回。两种情况都收起工具栏，
	# 避免按钮遮挡战斗 HUD。
	_toolbar.visible = playing and not _suspended and not _main.game_menu.visible \
		and not confirming and not _main.battle_ui.visible
	_back_button.text = "返回" if modal else "菜单"
	_back_button.disabled = _main.changing or (map_blocked and not modal and not confirming)

func _awaiting_confirmation() -> bool:
	return _main.dialogue.visible or (is_instance_valid(_main.current_map) \
		and _main.current_map.speech_bubbles != null \
		and _main.current_map.speech_bubbles.is_waiting_for_talk_b())

func _process(_delta: float) -> void:
	if _main == null:
		return
	_update_toolbar()

func _input(event: InputEvent) -> void:
	if _main == null or _suspended:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index, event.position, event.canceled)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _touches.has(event.index):
			_touches[event.index] = event.position
			if event.index == _finger and _gesture != Gesture.BLOCKED:
				_drag(event.position)
		get_viewport().set_input_as_handled()

func _touch_down(index: int, position: Vector2) -> void:
	if _touches.has(index):
		return
	_touches[index] = position
	if _touches.size() == 1:
		_finger = index
		_start = position
		_position = position
		_scroll_distance = 0.0
		_gesture = Gesture.PENDING
		_mouse_motion(position, Vector2.ZERO)
	elif _touches.size() == 2 and _gesture != Gesture.BLOCKED:
		if _held_button != MOUSE_BUTTON_NONE:
			_mouse_button(_held_button, false, _position, true)
		_gesture = Gesture.RIGHT_CLICK
		_mouse_motion(_position, Vector2.ZERO)
		_mouse_button(MOUSE_BUTTON_RIGHT, true, _position)

func _touch_up(index: int, position: Vector2, canceled: bool) -> void:
	if not _touches.has(index):
		return
	_touches.erase(index)
	if index == _finger and _gesture != Gesture.BLOCKED:
		_mouse_motion(position, position - _position)
		_position = position
		if not canceled and _gesture == Gesture.PENDING:
			_mouse_button(MOUSE_BUTTON_LEFT, true, position)
	if canceled or index == _finger or _gesture == Gesture.RIGHT_CLICK:
		if _held_button != MOUSE_BUTTON_NONE:
			_mouse_button(_held_button, false, _position, canceled)
		_gesture = Gesture.BLOCKED
	if _touches.is_empty():
		_cancel_touch(canceled)

func _drag(position: Vector2) -> void:
	var relative := position - _position
	_position = position
	if _gesture == Gesture.PENDING and position.distance_to(_start) >= DRAG_DISTANCE:
		if _can_scroll(_start) and absf(position.y - _start.y) > absf(position.x - _start.x):
			_gesture = Gesture.SCROLL
			relative = position - _start
		elif _can_pan(_start):
			_gesture = Gesture.PAN
			relative = position - _start
		else:
			_gesture = Gesture.DRAG
			_mouse_button(MOUSE_BUTTON_LEFT, true, _start)
	match _gesture:
		Gesture.SCROLL:
			_scroll_distance += relative.y
			while absf(_scroll_distance) >= SCROLL_DISTANCE:
				var button := MOUSE_BUTTON_WHEEL_UP if _scroll_distance > 0.0 \
					else MOUSE_BUTTON_WHEEL_DOWN
				_mouse_button(button, true, _start)
				_mouse_button(button, false, _start)
				_scroll_distance -= signf(_scroll_distance) * SCROLL_DISTANCE
		Gesture.PAN:
			_main.battle_ui.pan_camera(relative)
		_:
			_mouse_motion(position, relative)

func _can_scroll(position: Vector2) -> bool:
	if _main.battle_ui.visible:
		var popup: Control = _main.battle_ui.popup_panel
		return popup.visible and popup.get_global_rect().has_point(position)
	return (_main.game_menu.visible or _main.shop_ui.visible) \
		and Rect2(209, 75, 418, 350).has_point(position)

func _can_pan(position: Vector2) -> bool:
	return _main.battle_ui.visible and not _main.battle_ui.result_root.waiting \
		and Rect2(0, 50, 420, 320).has_point(position)

func _mouse_motion(position: Vector2, relative: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.device = -1
	motion.position = position
	motion.global_position = position
	motion.relative = relative
	motion.button_mask = _button_mask()
	get_viewport().push_input(motion, true)

func _mouse_button(button: MouseButton, pressed: bool, position: Vector2,
		canceled: bool = false) -> void:
	if button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_held_button = button if pressed else MOUSE_BUTTON_NONE
	var event := InputEventMouseButton.new()
	event.device = -1
	event.position = position
	event.global_position = position
	event.button_index = button
	event.pressed = pressed
	event.canceled = canceled
	event.button_mask = _button_mask()
	get_viewport().push_input(event, true)

func _button_mask() -> int:
	if _held_button == MOUSE_BUTTON_LEFT:
		return MOUSE_BUTTON_MASK_LEFT
	if _held_button == MOUSE_BUTTON_RIGHT:
		return MOUSE_BUTTON_MASK_RIGHT
	return 0

func _cancel_touch(canceled: bool = true) -> void:
	if _held_button != MOUSE_BUTTON_NONE:
		_mouse_button(_held_button, false, _position, canceled)
	_touches.clear()
	_finger = -1
	_gesture = Gesture.PENDING

func _key(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		get_viewport().push_input(event, true)

func _go_back() -> void:
	_cancel_touch()
	if _main == null or _main.changing or _main.title_screen.visible \
			or _main.ending_ui.visible:
		return
	if _awaiting_confirmation():
		_key(KEY_ENTER)
	elif _main.game_menu.visible or _main.shop_ui.visible \
			or _main.battle_ui.visible or _main.minigame_ui.visible:
		_key(KEY_ESCAPE)
	else:
		_key(KEY_TAB)

func _notification(what: int) -> void:
	if not is_node_ready() or not visible or _main == null:
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED and not _suspended:
		_cancel_touch()
		_previous_pause = get_tree().paused
		_suspended = true
		get_tree().paused = true
		Weather.save_state()
	elif what == NOTIFICATION_APPLICATION_RESUMED and _suspended:
		get_tree().paused = _previous_pause
		_suspended = false
