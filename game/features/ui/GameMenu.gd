class_name GameMenu
extends Control
## 菜单控制器：输入、角色操作与存取档。固定界面由 GameMenu.tscn 组合。

signal load_requested
signal load_cancelled
signal closed
signal member_dismissed(member_id: int)
signal scene_change_requested(scene_id: int, x: int, y: int, direction: int)
signal travel_denied

const PAGE_KEYS := ["status", "skills", "items", "equip", "party", "system"]
const CONFIRMATION_PAGE := preload("res://features/ui/menu/GameMenuConfirmationPage.gd")
const PAN_SCROLL_STEP := 0.35
const TOP_TAB_X := 192.0
const TOP_TAB_STEP := 64.0
const TOP_TAB_WIDTH := 62.0

var _state := GameMenuState.new()
var _data := GameMenuData.new(_state)
var _sprites := GameMenuSprites.new()
var _pending_action_id := -1
var _pending_member_id := -1
var _return_to_title_on_load_cancel := false
var _system_row := 0
var _save_row := 0
var _save_focus := 0

var _page: int:
	get: return _state.page
	set(value): _state.page = value

var _party_index: int:
	get: return _state.party_index
	set(value): _state.party_index = value

var _skill_category: int:
	get: return _state.skill_category
	set(value): _state.skill_category = value

var _skill_focus: int:
	get: return _state.skill_focus
	set(value): _state.skill_focus = value

var _skill_row: int:
	get: return _state.skill_row
	set(value): _state.skill_row = value

var _skill_scroll: int:
	get: return _state.skill_scroll
	set(value): _state.skill_scroll = value

var _item_category: int:
	get: return _state.item_category
	set(value): _state.item_category = value

var _item_row: int:
	get: return _state.item_row
	set(value): _state.item_row = value

var _item_scroll: int:
	get: return _state.item_scroll
	set(value): _state.item_scroll = value

var _equip_slot: int:
	get: return _state.equip_slot
	set(value): _state.equip_slot = value

var _equip_row: int:
	get: return _state.equip_row
	set(value): _state.equip_row = value

var _equip_scroll: int:
	get: return _state.equip_scroll
	set(value): _state.equip_scroll = value

var _team_tab: int:
	get: return _state.team_tab
	set(value): _state.team_tab = value

var _journal_page: int:
	get: return _state.journal_page
	set(value): _state.journal_page = value

var _save_mode: int:
	get: return _state.save_mode
	set(value): _state.save_mode = value

var _save_page: int:
	get: return _state.save_page
	set(value): _state.save_page = value

var _hover: Vector2:
	get: return _state.hover
	set(value): _state.hover = value

var _click_row: int:
	get: return _state.click_row
	set(value): _state.click_row = value

var _detail_item: int:
	get: return _state.detail_item
	set(value): _state.detail_item = value

var _equip_detail_held := false

@onready var _canvas: Control = %Canvas
@onready var _backdrop: TextureRect = %Backdrop
@onready var _chrome: GameMenuPage = %Chrome
@onready var _pages: Control = %Pages
@onready var _save_view: GameMenuPage = %Save
@onready var _travel_view: GameMenuTravelPage = %Travel
@onready var _confirmation_view: GameMenuPage = %Confirmation

func _ready() -> void:
	_sprites.load_sprites()
	_backdrop.texture = _sprites.background
	_chrome.configure(_state, _data, _sprites)
	for page: GameMenuPage in _pages.get_children():
		page.configure(_state, _data, _sprites)
	_save_view.configure(_state, _data, _sprites)
	_travel_view.configure(_state, _data, _sprites)
	_confirmation_view.configure(_state, _data, _sprites)
	# 保留原调试入口对 Canvas.queue_redraw() 的支持。
	_canvas.draw.connect(_refresh_pages)
	_canvas.gui_input.connect(_on_canvas_input)
	_canvas.mouse_exited.connect(_on_canvas_mouse_exited)
	hide()
	_refresh_pages()

func _refresh_pages() -> void:
	_chrome.visible = _save_mode == 0
	_chrome.queue_redraw()
	for index in _pages.get_child_count():
		var page: GameMenuPage = _pages.get_child(index)
		page.visible = _save_mode == 0 and index == _page
		if page.visible:
			page.queue_redraw()
	_save_view.visible = _save_mode > 0
	if _save_view.visible:
		_save_view.queue_redraw()
	if _travel_view.visible:
		_travel_view.queue_redraw()
	if _confirmation_view.visible:
		_confirmation_view.queue_redraw()

func open(page: String = "") -> void:
	if visible:
		return
	# 上一次读档/存档页可能是直接 hide() 退出的（读档成功路径），
	# 没有经过 close() 的清零分支；不重置的话下次普通打开菜单会直接落在存档页。
	_save_mode = 0
	_return_to_title_on_load_cancel = false
	_state.travel_choice = 0
	_state.pet_item_target_uid = -1
	_travel_view.hide()
	if not page.is_empty():
		if page == "save":
			_page = 5
			_save_mode = 2
		elif page == "load":
			_save_mode = 1
			_save_page = 0
			_return_to_title_on_load_cancel = true
		elif page == "pets":
			_page = 0
			_state.selected_is_pet = not GameState.pets.is_empty()
			_team_tab = 0
		else:
			var index := PAGE_KEYS.find(page)
			if index >= 0:
				_page = index
	if GameState.party.is_empty():
		_party_index = 0
	else:
		_party_index = clampi(_party_index, 0, GameState.party.size() - 1)
	_state.pet_index = clampi(_state.pet_index, 0, maxi(0, GameState.pets.size() - 1))
	if GameState.pets.is_empty():
		_state.selected_is_pet = false
	_skill_focus = 0 if _page == 1 else -1
	if _page == 1:
		_skill_category = 0
	_system_row = 0
	_save_row = 0
	_save_focus = 0
	_click_row = -1
	_equip_detail_held = false
	_detail_item = -1
	_state.confirmation_kind = 0
	_state.pet_item_target_uid = -1
	_confirmation_view.hide()
	show()
	get_tree().paused = true
	Audio.play_bgm(0)
	_sync_audio_state()
	_refresh_pages()
	if _save_mode > 0:
		_sync_save_hover()
		_refresh_pages()
	elif _page == 5:
		_sync_system_hover()
		_refresh_pages()

## 原版 sub_411624 在初始化时写入系统页的状态初值（0x41193e..0x411965）：
##   0x755c78=1 / 0x755c7a=2 → 第一行（y=100）= BGM，开、音量 2
##   0x755c74=1 / 0x755c76=3 → 第二行（y=165）= 音效，开、音量 3
## 哪一行是谁以 sub_41FAAC case 5 操作对象为准（第一行 mp3、第二行 WAV）；
## 早期文档把两行命名写反了。重制版把这些值放进 GameState.switches/variables
## （随存档往返），但新游戏不会主动写，缺省读出来就是 0 → 系统页会把「开」画成「关」，
## Audio 通道也没有按状态静音/调音量。这里在每次打开菜单时补齐并同步。
const DEFAULT_AUDIO_SWITCH := 1
const DEFAULT_AUDIO_VOLUME := [2, 3]

func _sync_audio_state() -> void:
	for i in 2:
		if not GameState.switches.has(i + 1):
			GameState.set_switch(i + 1, DEFAULT_AUDIO_SWITCH)
		if not GameState.variables.has(i + 1):
			GameState.set_var(i + 1, int(DEFAULT_AUDIO_VOLUME[i]))
		_apply_volume(i)

func close() -> void:
	if not visible:
		return
	if _confirmation_view.visible:
		_confirm_pending_action(false)
		return
	if _travel_view.visible:
		_travel_view.hide()
		_state.travel_choice = 0
		_refresh_pages()
		return
	if _save_mode > 0:
		_cancel_save_page()
		return
	hide()
	_equip_detail_held = false
	_detail_item = -1
	_state.hover_equip_tab = -1
	_state.pet_item_target_uid = -1
	get_tree().paused = false
	closed.emit()

func _cancel_save_page() -> void:
	_save_mode = 0
	if not _return_to_title_on_load_cancel:
		_refresh_pages()
		return
	_return_to_title_on_load_cancel = false
	_clear_detail()
	_refresh_pages()
	hide()
	get_tree().paused = false
	load_cancelled.emit()

func _member_id() -> int:
	return _data.member_id()

func _is_pet_selected() -> bool:
	return _state.selected_is_pet and not _selected_pet().is_empty()

func _actor_name() -> String:
	return _data.actor_name()

func _character() -> Dictionary:
	return _data.character()

func _learnable_skills(category: int, focus: int = -1) -> Array:
	return _data.learnable_skills(category, focus)

func _inventory_rows(category: int) -> Array:
	return _data.inventory_rows(category)

func _equip_candidates(category: int) -> Array:
	return _data.equip_candidates(category)

func _item_stat(item_id: int, index: int) -> int:
	return _data.item_stat(item_id, index)

func _percent(value) -> int:
	return _data.percent(value)

func _collection_percent(count: int) -> int:
	return _data.collection_percent(count)

func _team_members() -> Array:
	return _data.team_members()

func _journal_entries(kind: int) -> Array:
	return _data.journal_entries(kind)

func _save_index(slot: int) -> Dictionary:
	return _data.save_index(slot)

func _native_save_index(slot: int) -> Dictionary:
	return _data.native_save_index(slot)

var _pan_scroll_accum := 0.0

## 原版「操作成功」确认音 SSF 5：换装/装技能成功时播放，普通点击仍是 SSF 0。
## 证据（tests/menu_equip_sfx_probe.gd 里有复现参数）：录像 4 处独立观测——换武器
## 240.76s、换防具 172.25s、技能槽装配 210.69s、技能槽替换 258.82s，互相关
## 0.73~0.95、残差 0.04~0.10，且这四处都不伴随 SSF 0 的普通点击音。
## 卸下（右键装备槽 / 清空技能槽）在录像里没有单独样本，按"同一个确认音"处理。
const EQUIP_CONFIRM_SFX := 5
## 装备页三个分类页签的原版点击音：SSF 23 起播后 0.183s 叠 SSF 7。
const EQUIP_TAB_SFX := [23, 7]
const EQUIP_TAB_SFX_GAP := 0.183

func _on_canvas_input(event: InputEvent) -> void:
	if _confirmation_view.visible:
		if event is InputEventMouseMotion:
			var choice := CONFIRMATION_PAGE.choice_at(event.position)
			if choice >= 0:
				_state.confirmation_choice = choice
				_confirmation_view.queue_redraw()
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_confirm_pending_action(false)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				_confirm_pending_action(CONFIRMATION_PAGE.choice_at(event.position) == 0)
				accept_event()
		return
	if event is InputEventMouseMotion:
		_hover = (event as InputEventMouseMotion).position
		_update_hover()
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_RIGHT and mouse.pressed:
			_handle_right_click(mouse.position)
			accept_event()
		elif mouse.button_index == MOUSE_BUTTON_RIGHT and not mouse.pressed \
				and _page == 3 and _equip_detail_held:
			_equip_detail_held = false
			_detail_item = -1
			_refresh_pages()
			accept_event()
		elif mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			_equip_detail_held = false
			_detail_item = -1
			_on_click(mouse.position)

## 菜单打开时由顶层先接收滚轮/触控板手势，避免被页面 Control 或子控件吞掉。
## 滚轮每格正好翻一步；触控板 PanGesture 累积到阈值后翻一步，并限制每次事件最多一步。
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index in [
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_scroll(-1 if mouse.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			_pan_scroll_accum = 0.0
			get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		_pan_scroll_accum += (event as InputEventPanGesture).delta.y
		if absf(_pan_scroll_accum) >= PAN_SCROLL_STEP:
			_scroll(1 if _pan_scroll_accum > 0.0 else -1)
			_pan_scroll_accum = 0.0
		get_viewport().set_input_as_handled()

func _handle_right_click(pos: Vector2) -> void:
	if _confirmation_view.visible or _save_mode > 0 or _travel_view.visible:
		close()
		return
	if _page == 1:
		var slot := _skill_slot_at(pos)
		var slots: Array = _character().get("skill_slots", [])
		if slot >= 0 and slot < slots.size() and int(slots[slot]) >= 0 \
				and GameState.user_skill_slot(slot):
			GameState.clear_skill_slot(_member_id(), slot)
			Audio.play_sfx(EQUIP_CONFIRM_SFX)
			_refresh_pages()
			return
		close()
		return
	if _page == 3:
		if _is_pet_selected():
			var pet_slot := _equipment_slot_at(pos)
			if pet_slot >= 0 and pet_slot < PetEquipment.SLOTS.size():
				var pet := _selected_pet()
				if not pet.is_empty() and GameState.unequip_pet_item(
						int(pet["pet_uid"]), String(PetEquipment.SLOTS[pet_slot])):
					Audio.play_sfx(EQUIP_CONFIRM_SFX)
					_refresh_pages()
				return
			var pet_row := _row_at(pos)
			var pet_item_id := _row_item(pet_row)
			if pet_item_id >= 0:
				_equip_detail_held = true
				_detail_item = pet_item_id
				_refresh_pages()
				return
			if pet_row >= 0:
				return
			close()
			return
		var slot := _equipment_slot_at(pos)
		if slot >= 0:
			_clear_detail()
			if GameState.unequip_item(_member_id(), slot):
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
				_refresh_pages()
				return
		var row := _row_at(pos)
		var item_id := _row_item(row)
		if item_id >= 0:
			_equip_detail_held = true
			_detail_item = item_id
			_refresh_pages()
			return
	if _page == 2 or _page == 3:
		var row := _row_at(pos)
		if row >= 0 and _row_item(row) >= 0:
			return
	close()

func _on_canvas_mouse_exited() -> void:
	if _page == 2 or _page == 3:
		_state.hover = Vector2(-1, -1)
		_equip_detail_held = false
		_detail_item = -1
		_refresh_pages()

func _clear_detail() -> void:
	_equip_detail_held = false
	if _detail_item >= 0:
		_detail_item = -1
	_refresh_pages()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		var local := _canvas.get_global_transform_with_canvas().affine_inverse() * mouse.position
		if mouse.button_index == MOUSE_BUTTON_RIGHT and mouse.pressed:
			_handle_right_click(local)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if _confirmation_view.visible:
			match key.keycode:
				KEY_ESCAPE, KEY_TAB, KEY_N:
					_confirm_pending_action(false)
				KEY_ENTER, KEY_KP_ENTER:
					_confirm_pending_action(_state.confirmation_choice == 0)
				KEY_Y:
					_confirm_pending_action(true)
				KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
					_state.confirmation_choice = 1 - _state.confirmation_choice
					_confirmation_view.queue_redraw()
			get_viewport().set_input_as_handled()
			return
		match key.keycode:
			KEY_ESCAPE, KEY_TAB:
				close()
			KEY_LEFT:
				_move_horizontal(-1)
			KEY_RIGHT:
				_move_horizontal(1)
			KEY_UP:
				_move_vertical(-1)
			KEY_DOWN:
				_move_vertical(1)
			KEY_PAGEUP:
				_switch_page(-1)
			KEY_PAGEDOWN:
				_switch_page(1)
			KEY_BACKSPACE:
				_secondary_action()
			KEY_ENTER, KEY_KP_ENTER:
				_activate()
			_:
				return
		get_viewport().set_input_as_handled()

func _tab_at(pos: Vector2) -> int:
	if pos.y < 6 or pos.y > 40:
		return -1
	for j in PAGE_KEYS.size():
		var left := TOP_TAB_X + TOP_TAB_STEP * j
		if pos.x >= left and pos.x <= left + TOP_TAB_WIDTH:
			return j
	return -1

func _roster_at(pos: Vector2) -> int:
	if pos.x < 8.0 or pos.x > 127.0:
		return -1
	var top := GameMenuPage.ROSTER_CHAR_TOP
	var step := GameMenuPage.ROSTER_CHAR_STEP
	var row_height := 30.0
	if _sprites.handpainted == null:
		top = 40.0
		step = 52.0
		row_height = 46.0
	for row in mini(GameState.party.size(), 6):
		var rect := Rect2(10, top + row * step,
			114, row_height)
		if rect.has_point(pos):
			return row
	return -1

func _pet_roster_at(pos: Vector2) -> int:
	if pos.x < 8.0 or pos.x > 127.0:
		return -1
	var top := GameMenuPage.ROSTER_PET_TOP
	var step := GameMenuPage.ROSTER_PET_STEP
	if _sprites.handpainted == null:
		top = 378.0
		step = 27.0
	for row in mini(GameState.pets.size(), PetRoster.MAX_PETS):
		var rect := Rect2(10, top + row * step,
			114, 30)
		if rect.has_point(pos):
			return row
	return -1

func _skill_slot_at(pos: Vector2) -> int:
	var top := GameMenuPage.SKILL_SLOT_TOP - 16.0
	if pos.x < 440 or pos.x > 620 or pos.y < top:
		return -1
	var slot := int((pos.y - top) / GameMenuPage.SKILL_SLOT_STEP)
	if slot < 0 or slot >= 6:
		return -1
	return slot

func _equipment_slot_at(pos: Vector2) -> int:
	# 420844：四个装备槽的有效区域为 y=57..87 + 39*slot。
	if pos.x < 480 or pos.x > 630 or pos.y < 57:
		return -1
	var top := 57.0
	if _is_pet_selected() and _sprites != null and _sprites.handpainted != null:
		top = 118.0
	if pos.y < top:
		return -1
	var slot := int((pos.y - top) / 39)
	var slot_count := PetEquipment.SLOTS.size() if _is_pet_selected() else 4
	if slot >= slot_count or pos.y > top + 30 + 39 * slot:
		return -1
	return slot

## 装备页三个分类页签（武器/防具/飾品）：GameMenuEquipmentPage._draw_equip() 用
## `_draw_category_tabs(["武器","防具","飾品"], slot_index, 230, 51)` 绘制，
## 手绘版每格 59x24、步距 61（2px 缝），所以 i 号页签矩形 =
## (230+61*i, 51, 59, 24)。
## BUG：命中表原先完全没有这三个页签，点"防具"页签 `_equip_slot` 不变。
func _equip_tab_at(pos: Vector2) -> int:
	for i in 3:
		var rect := Rect2(GameMenuPage.EQUIP_TAB_X
			+ GameMenuPage.EQUIP_TAB_STEP * i, GameMenuPage.EQUIP_TAB_Y,
			GameMenuPage.EQUIP_TAB_W, GameMenuPage.EQUIP_TAB_H)
		if rect.has_point(pos):
			return i
	return -1

## 点第 i 个分类页签 → 选中的装备槽。
## 装备槽→物品类别是 [2,3,4,4]：槽 2、3 都是饰品（第 3 个页签），
## 所以点饰品页签时若当前已在 2/3 就保持原槽，不把第 3 槽硬挪到第 2 槽。
func _select_equip_tab(tab: int) -> void:
	var previous_slot := _equip_slot
	var target := tab
	if tab == 2 and (previous_slot == 2 or previous_slot == 3):
		target = previous_slot
	_equip_slot = target
	_equip_row = 0
	_equip_scroll = 0
	_equip_detail_held = false
	_detail_item = -1
	_play_equip_tab_sfx()
	_refresh_pages()

## 装备页分类页签的原版点击音是两段：SSF 23 起播后 0.183s 再叠 SSF 7。
func _play_equip_tab_sfx() -> void:
	Audio.play_sfx(int(EQUIP_TAB_SFX[0]))
	var tree := get_tree()
	if tree == null:
		return
	# 菜单期间 get_tree().paused = true，所以必须 process_always = true。
	tree.create_timer(EQUIP_TAB_SFX_GAP, true, false, true).timeout.connect(
		func() -> void: Audio.play_sfx(int(EQUIP_TAB_SFX[1])))

## 技能页四类页签：原版几何 42*i+219（x）、y=98、42x42。
const SKILL_CATEGORY_X := 219.0
const SKILL_CATEGORY_Y := 98.0
const SKILL_CATEGORY_SIZE := 42.0

func _skill_category_at(pos: Vector2) -> int:
	if pos.y < SKILL_CATEGORY_Y or pos.y > SKILL_CATEGORY_Y + SKILL_CATEGORY_SIZE:
		return -1
	if pos.x < SKILL_CATEGORY_X or pos.x > SKILL_CATEGORY_X + SKILL_CATEGORY_SIZE * 4:
		return -1
	var index := int((pos.x - SKILL_CATEGORY_X) / SKILL_CATEGORY_SIZE)
	if index >= 0 and index <= 3:
		return index
	return -1

func _skill_list_row_at(pos: Vector2) -> int:
	if pos.x < 151 or pos.x > 431:
		return -1
	if pos.y < 142 or pos.y >= 142 + 31 * 10:
		return -1
	return int((pos.y - 142) / 31)

## 装备页候选列表的右边界：Mu 82「选中条」从 x=261 起、宽 204，到 465 结束；
## 465..638 是 Mu 38 属性面板（数值列 486/556/610），不属于列表。
## BUG-077：右边界曾取 620，导致属性文字区的 hover/click 被当成第 5 行候选。
const EQUIP_LIST_RIGHT := 465

func _row_at(pos: Vector2) -> int:
	if _page == 2:
		if _sprites != null and _sprites.handpainted != null:
			if pos.x >= 150 and pos.x <= 455 and pos.y >= 145 \
					and pos.y < 145 + 27 * 10:
				return int((pos.y - 145) / 27)
			return -1
		if pos.x >= 150 and pos.x <= 455 and pos.y >= 137 \
				and pos.y < 137 + 27 * 10:
			return int((pos.y - 137) / 27)
		if pos.x < 230 or pos.x > 630 or pos.y < 103 or pos.y > 103 + 31 * 10:
			return -1
		return int((pos.y - 103) / 31)
	if _page == 3:
		if _sprites != null and _sprites.handpainted != null:
			if pos.x < 218 or pos.x >= EQUIP_LIST_RIGHT or pos.y < 78 \
					or pos.y >= 78 + 31 * 12:
				return -1
			return int((pos.y - 78) / 31)
		# 左边界含图标（225..255），右边界止于属性面板起点，避免穿透到属性文字。
		if pos.x < 220 or pos.x >= EQUIP_LIST_RIGHT or pos.y < 83 or pos.y > 83 + 31 * 12:
			return -1
		return int((pos.y - 83) / 31)
	return -1

func _row_item(row: int) -> int:
	if row < 0:
		return -1
	if _page == 2:
		var rows := _inventory_rows(_item_category)
		var index := row + _item_scroll
		return int(rows[index]) if index < rows.size() else -1
	if _page == 3:
		var rows := _equip_candidates([2, 3, 4, 4][clampi(_equip_slot, 0, 3)])
		var index := row + _equip_scroll
		return int(rows[index]) if index < rows.size() else -1
	return -1

func _update_hover() -> void:
	if _travel_view.visible:
		_state.travel_choice = _travel_view.choice_at(_hover)
		_travel_view.queue_redraw()
		return
	# 装备页分类页签的 hover 高亮（原版只有两态底色，这里只换描边色）。
	_state.hover_equip_tab = _equip_tab_at(_hover) if _page == 3 and _save_mode == 0 else -1
	var tab := _tab_at(_hover)
	var row := _roster_at(_hover)
	var pet_row := _pet_roster_at(_hover)
	if tab >= 0 or row >= 0 or pet_row >= 0:
		if _page == 2 or _page == 3:
			_detail_item = -1
		_refresh_pages()
		return
	if _page == 1:
		# 原版 sub_4212E0：hover 只更新选中行（a1[614891]），不切焦点（a1[614866]）。
		# 分类页签与右侧技能槽的焦点都只能由点击改变（见 _on_skill_click）。
		var list_row := _skill_list_row_at(_hover)
		if list_row >= 0:
			var skill_count := _pet_skill_options().size() if _is_pet_selected() \
				else _learnable_skills(_skill_category, _skill_focus).size()
			_skill_row = clampi(list_row + _skill_scroll, 0, maxi(0, skill_count - 1))
	elif _page == 2 or _page == 3:
		var item_row := _row_at(_hover)
		if item_row >= 0:
			if _page == 2:
				var item_rows := _inventory_rows(_item_category)
				_item_row = clampi(item_row + _item_scroll, 0, maxi(0, item_rows.size() - 1))
				_detail_item = int(item_rows[_item_row]) if not item_rows.is_empty() else -1
			else:
				var equip_rows := _equip_candidates([2, 3, 4, 4][clampi(_equip_slot, 0, 3)])
				_equip_row = clampi(item_row + _equip_scroll, 0, maxi(0, equip_rows.size() - 1))
				_detail_item = int(equip_rows[_equip_row]) \
					if _equip_detail_held and not equip_rows.is_empty() else -1
		else:
			_detail_item = -1
	_refresh_pages()

func _scroll(delta: int) -> void:
	if _travel_view.visible or _confirmation_view.visible:
		return
	if _save_mode > 0:
		_save_page = clampi(_save_page + delta, 0, 2)
		_refresh_pages()
		return
	match _page:
		1:
			var skill_count := _pet_skill_options().size() if _is_pet_selected() \
				else _learnable_skills(_skill_category, _skill_focus).size()
			_skill_scroll = clampi(_skill_scroll + delta, 0, maxi(0, skill_count - 10))
			_skill_row = clampi(_skill_row + delta, 0, maxi(0, skill_count - 1))
			if _skill_row < _skill_scroll:
				_skill_row = _skill_scroll
			if _skill_row >= _skill_scroll + 10:
				_skill_row = _skill_scroll + 9
		2:
			var item_count := _inventory_rows(_item_category).size()
			_item_scroll = clampi(_item_scroll + delta, 0, maxi(0, item_count - 10))
			_item_row = clampi(_item_row + delta, _item_scroll,
				mini(_item_scroll + 9, maxi(0, item_count - 1)))
		3:
			var equip_count := _equip_candidates([2, 3, 4, 4][clampi(_equip_slot, 0, 3)]).size()
			_equip_scroll = clampi(_equip_scroll + delta, 0, maxi(0, equip_count - 12))
			_equip_row = clampi(_equip_row + delta, _equip_scroll,
				mini(_equip_scroll + 11, maxi(0, equip_count - 1)))
		4:
			if _team_tab == 3:
				var record := GameData.warpc(_member_id())
				var raw: Array = record.get("_raw16", [])
				var history_id := int(raw[262]) if raw.size() > 262 else 0
				if history_id == 0:
					history_id = 9050 + _member_id()
				var segments := GameData.display_segments(history_id, 16)
				var line_count := MenuFont.wrapped_line_count(segments, 340, 16)
				_state.journal_scroll = clampi(_state.journal_scroll + delta,
					0, maxi(0, line_count - 21))
			else:
				var pages := maxi(1, (_journal_entries(_team_tab).size() + 2) / 3)
				_journal_page = clampi(_journal_page + delta, 0, pages - 1)
	_refresh_pages()

func _move_horizontal(delta: int) -> void:
	if _travel_view.visible:
		_move_travel_choice(delta)
		return
	if _save_mode > 0:
		_save_focus = clampi(_save_focus + delta, 0, 1)
		_sync_save_hover()
		_refresh_pages()
		return
	if _confirmation_view.visible:
		_state.confirmation_choice = 1 - _state.confirmation_choice
		_confirmation_view.queue_redraw()
		return
	if _page == 1:
		# 0..3 = 四个分类页签，4..9 = 右侧六个技能槽。连续移动可以跨过两组。
		var focus := clampi(_skill_focus + delta, 0, 9)
		if focus != _skill_focus:
			_skill_focus = focus
			if focus < 4:
				_skill_category = focus
			_skill_row = 0
			_skill_scroll = 0
	elif _page == 4 and (_team_tab == 0 or _is_pet_selected()):
		if _is_pet_selected():
			_state.pet_action_index = posmod(_state.pet_action_index + delta, 4)
		else:
			_party_index = clampi(_party_index + delta, 0,
				maxi(0, GameState.party.size() - 1))
	elif _page == 3:
		var slot := clampi(_equip_slot + delta, 0,
			2 if _is_pet_selected() else 3)
		if slot != _equip_slot:
			_equip_slot = slot
			_equip_row = 0
			_equip_scroll = 0
			_detail_item = -1
	elif _page == 5 and _system_row < 2:
		var value := clampi(GameState.get_var(_system_row + 1) + delta, 1, 5)
		GameState.set_var(_system_row + 1, value)
		_apply_volume(_system_row)
		_sync_system_hover()
	_refresh_pages()

func _move_vertical(delta: int) -> void:
	if _travel_view.visible:
		_move_travel_choice(delta)
		return
	if _save_mode > 0:
		_save_row = clampi(_save_row + delta, 0, 2)
		_sync_save_hover()
		_refresh_pages()
		return
	if _confirmation_view.visible:
		_state.confirmation_choice = 1 - _state.confirmation_choice
		_confirmation_view.queue_redraw()
		return
	match _page:
		0:
			_move_roster_selection(delta)
		1:
			# 左/右负责分类页签与右侧技能槽，上下始终滚动当前技能列表；
			# 这样手柄可以「先选槽，再选技能」完成精确装配。
			var skill_count := _pet_skill_options().size() if _is_pet_selected() \
				else _learnable_skills(_skill_category, _skill_focus).size()
			_skill_row = clampi(_skill_row + delta, 0, maxi(0, skill_count - 1))
		2:
			_item_row = clampi(_item_row + delta, 0, maxi(0,
				_inventory_rows(_item_category).size() - 1))
		3:
			_equip_row = clampi(_equip_row + delta, 0, maxi(0,
				_equip_candidates([2, 3, 4, 4][clampi(_equip_slot, 0, 3)]).size() - 1))
		4:
			if _team_tab == 0 or _is_pet_selected():
				_move_roster_selection(delta)
		5:
			_system_row = clampi(_system_row + delta, 0, 4)
			_sync_system_hover()
	_refresh_pages()

func _move_roster_selection(delta: int) -> void:
	if _is_pet_selected():
		if GameState.pets.is_empty():
			_state.selected_is_pet = false
		else:
			_state.pet_index = clampi(_state.pet_index + delta, 0,
				GameState.pets.size() - 1)
	else:
		_party_index = clampi(_party_index + delta, 0,
			maxi(0, GameState.party.size() - 1))

func _move_travel_choice(delta: int) -> void:
	var choice := int(_state.travel_choice)
	if choice < 1 or choice > GameMenuTravelPage.DESTINATIONS.size():
		choice = 1
	else:
		choice = posmod(choice - 1 + delta, GameMenuTravelPage.DESTINATIONS.size()) + 1
	_state.travel_choice = choice
	_refresh_pages()

func _switch_page(delta: int) -> void:
	if _confirmation_view.visible or _travel_view.visible:
		return
	if _save_mode > 0:
		_save_page = clampi(_save_page + delta, 0, 2)
		_save_row = 0
		_sync_save_hover()
		_refresh_pages()
		return
	_page = posmod(_page + delta, PAGE_KEYS.size())
	if _page != 2:
		_state.pet_item_target_uid = -1
	_skill_focus = 0 if _page == 1 else -1
	if _page == 1:
		_skill_category = 0
	_skill_row = 0
	_skill_scroll = 0
	_item_row = 0
	_item_scroll = 0
	_equip_row = 0
	_equip_scroll = 0
	_system_row = 0
	_equip_detail_held = false
	_detail_item = -1
	if _page == 5:
		_sync_system_hover()
	Audio.play_menu_sfx()
	_refresh_pages()

func _sync_system_hover() -> void:
	_system_row = clampi(_system_row, 0, 4)
	if _system_row < 2:
		var top: float = SYSTEM_ROW_Y[_system_row]
		var on_rect := Rect2(SYSTEM_ON_RECT.position + Vector2(0, top), SYSTEM_ON_RECT.size)
		var off_rect := Rect2(SYSTEM_OFF_RECT.position + Vector2(0, top), SYSTEM_OFF_RECT.size)
		_state.hover = (on_rect if GameState.get_switch(_system_row + 1) != 0 else off_rect).get_center()
	else:
		_state.hover = (SYSTEM_OPTION_ROWS[_system_row - 2] as Rect2).get_center()

func _sync_save_hover() -> void:
	if _save_mode <= 0:
		return
	_save_row = clampi(_save_row, 0, 2)
	var rect: Rect2
	if _save_focus == 0:
		rect = GameMenuSavePage.action_rect(_save_row)
	else:
		rect = GameMenuSavePage.cancel_rect(_save_row)
	_state.hover = rect.get_center()

func _secondary_action() -> void:
	if _save_mode > 0 or _travel_view.visible or _confirmation_view.visible:
		return
	if _page == 2:
		_item_category = posmod(_item_category + 1, 6)
		_item_row = 0
		_item_scroll = 0
		_equip_detail_held = false
		_detail_item = -1
		Audio.play_menu_sfx()
		_refresh_pages()
		return
	if _page == 4:
		_team_tab = posmod(_team_tab + 1, 4)
		_journal_page = 0
		_state.journal_scroll = 0
		Audio.play_menu_sfx()
		_refresh_pages()
		return
	if _page == 3 and _is_pet_selected():
		var pet := _selected_pet()
		if not pet.is_empty() \
				and GameState.unequip_pet_item(int(pet["pet_uid"]),
					String(PetEquipment.SLOTS[clampi(_equip_slot, 0, 2)])):
			Audio.play_sfx(EQUIP_CONFIRM_SFX)
			_refresh_pages()
		return
	if _page == 1 and _skill_focus >= 4:
		var slot := _skill_focus - 4
		var slots: Array = _character().get("skill_slots", [])
		if slot < slots.size() and int(slots[slot]) >= 0 and GameState.user_skill_slot(slot):
			GameState.clear_skill_slot(_member_id(), slot)
			Audio.play_sfx(EQUIP_CONFIRM_SFX)
			_refresh_pages()
	elif _page == 3:
		var equipment: Array = _character().get("equipment", [])
		if _equip_slot >= 0 and _equip_slot < equipment.size() \
				and int(equipment[_equip_slot]) >= 0:
			if GameState.unequip_item(_member_id(), _equip_slot):
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
				_refresh_pages()

func _on_click(pos: Vector2) -> void:
	if _confirmation_view.visible:
		_confirm_pending_action(CONFIRMATION_PAGE.choice_at(pos) == 0)
		return
	if _travel_view.visible:
		_confirm_travel(_travel_view.choice_at(pos))
		return
	var tab := _tab_at(pos)
	if tab >= 0:
		_page = tab
		if _page != 2:
			_state.pet_item_target_uid = -1
		_skill_focus = 0 if _page == 1 else -1
		if _page == 1:
			_skill_category = 0
		_system_row = 0
		_equip_detail_held = false
		_detail_item = -1
		if _page == 5:
			_sync_system_hover()
		Audio.play_menu_sfx()
		_refresh_pages()
		return
	if _save_mode > 0:
		_on_save_click(pos)
		return
	var row := _roster_at(pos)
	if row >= 0:
		_state.selected_is_pet = false
		_party_index = row
		_state.journal_scroll = 0
		_skill_row = 0
		_skill_scroll = 0
		_item_row = 0
		_equip_row = 0
		Audio.play_menu_sfx()
		_refresh_pages()
		return
	var pet_row := _pet_roster_at(pos)
	if pet_row >= 0:
		_state.selected_is_pet = true
		_state.pet_index = pet_row
		_team_tab = 0
		_state.pet_action_index = 0
		_state.journal_scroll = 0
		_skill_row = 0
		_skill_scroll = 0
		_item_row = 0
		_equip_row = 0
		Audio.play_menu_sfx()
		_refresh_pages()
		return
	match _page:
		0:
			pass
		1:
			_on_skill_click(pos)
		2:
			_on_item_click(pos)
		3:
			_on_equip_click(pos)
		4:
			_on_party_click(pos)
		5:
			_on_system_click(pos)
	_refresh_pages()

func _on_skill_click(pos: Vector2) -> void:
	if _is_pet_selected():
		var pet := _selected_pet()
		var list_row := _skill_list_row_at(pos)
		if list_row < 0:
			return
		var options := _pet_skill_options(pet)
		if list_row >= options.size():
			return
		_state.skill_row = list_row
		if GameState.learn_pet_skill(int(pet.get("pet_uid", -1)), options[list_row]):
			Audio.play_sfx(EQUIP_CONFIRM_SFX)
		else:
			Audio.play_menu_sfx()
		_refresh_pages()
		return
	var category := _skill_category_at(pos)
	if category >= 0:
		_skill_category = category
		_skill_focus = category
		_skill_row = 0
		_skill_scroll = 0
		Audio.play_menu_sfx()
		return
	var slot := _skill_slot_at(pos)
	if slot >= 0:
		var focus := slot + 4
		if _skill_focus != focus:
			_skill_focus = focus
			_skill_row = 0
			_skill_scroll = 0
		Audio.play_menu_sfx()
		return
	var list_row := _skill_list_row_at(pos)
	if list_row >= 0:
		var rows := _learnable_skills(_skill_category, _skill_focus)
		var index := list_row + _skill_scroll
		if index >= rows.size():
			return
		_skill_row = index
		var entry: Array = rows[index]
		var skill_id := int(entry[0])
		var state := int(entry[1])
		if state >= 20 and _skill_focus >= 6 and GameState.user_skill_slot(_skill_focus - 4):
			var slot_skill := int(_character().skill_slots[_skill_focus - 4])
			if slot_skill == skill_id:
				# 点右侧技能槽里已装备的技能 = 卸下（原版 422EF4 的装备技能栏清除）。
				GameState.clear_skill_slot(_member_id(), _skill_focus - 4)
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
				return
		if state >= 10 and state < 20:
			if int(_character().get("jp", 0)) < GameState.learn_skill_cost(_member_id(), skill_id):
				Audio.play_menu_sfx()
				return
			_open_confirmation(1, skill_id)
		elif state < 40:
			# 41F318：指令槽也可装配；同一指令再次选择不清空。
			var target := _assign_slot_for(skill_id, _skill_focus - 4 if _skill_focus >= 4 else -1)
			if target >= 0 and GameState.assign_skill_slot(_member_id(), target, skill_id):
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
			else:
				Audio.play_menu_sfx()
		else:
			# 状态 40 = 关联技能随装备卸下而失效，只能重新装备对应物品恢复（422EF4）。
			Audio.play_menu_sfx()

func _first_free_slot(skill_id: int) -> int:
	var slots: Array = _character().get("skill_slots", [])
	for i in 6:
		if int(slots[i]) >= 0:
			continue
		if GameState.skill_slot_type(i) == int(GameData.skill(skill_id).get("type", 0)):
			return i
	return -1

## 六槽都可装配，指令组员及主角武器限制由 CharacterSkills 核验。

func _assign_slot_for(skill_id: int, prefer_slot: int) -> int:
	if prefer_slot >= 0 and GameState.user_skill_slot(prefer_slot):
		if GameState.skill_slot_type(prefer_slot) == int(GameData.skill(skill_id).get("type", 0)):
			return prefer_slot
		return -1
	for i in range(6):
		if int(_character().skill_slots[i]) >= 0:
			continue
		if GameState.skill_slot_type(i) == int(GameData.skill(skill_id).get("type", 0)):
			return i
	return -1

func _on_item_click(pos: Vector2) -> void:
	if (pos.y >= 120 and pos.y <= 140 and pos.x >= 153 and pos.x <= 471) \
			or (pos.y >= 48 and pos.y <= 88):
		var category := int((pos.x - 229) / 61)
		if pos.y >= 120:
			category = int((pos.x - 153) / 53)
		if category >= 0 and category < 6:
			_item_category = category
			_item_row = 0
			_item_scroll = 0
			_equip_detail_held = false
			_detail_item = -1
			Audio.play_menu_sfx()
		return
	var row := _row_at(pos)
	if row < 0:
		return
	var rows := _inventory_rows(_item_category)
	var index := row + _item_scroll
	if index >= rows.size():
		return
	_item_row = index
	var item_id := int(rows[index])
	Audio.play_menu_sfx()
	if _data.inventory_item_disabled(item_id):
		return
	if _is_pet_selected():
		if GameState.pet_item_usable(item_id):
			_open_confirmation(6, item_id, int(_selected_pet().get("pet_uid", -1)))
	elif _state.pet_item_target_uid >= 0:
		if GameState.pet_item_usable(item_id):
			_open_confirmation(6, item_id, _state.pet_item_target_uid)
	elif item_id == 8073 or GameState.item_usable(item_id):
		_open_confirmation(2, item_id)

func _open_confirmation(kind: int, action_id: int, pet_uid: int = -1) -> void:
	_state.confirmation_kind = kind
	_state.confirmation_choice = 0
	_pending_action_id = action_id
	_pending_member_id = _member_id()
	if kind == 6:
		_state.pet_item_target_uid = pet_uid
	_equip_detail_held = false
	_detail_item = -1
	_confirmation_view.show()
	_refresh_pages()

func _confirm_pending_action(accepted: bool) -> void:
	var kind := _state.confirmation_kind
	var action_id := _pending_action_id
	var member_id := _pending_member_id
	var pet_uid := _state.pet_item_target_uid
	_state.confirmation_kind = 0
	_pending_action_id = -1
	_pending_member_id = -1
	_confirmation_view.hide()
	if accepted and action_id >= 0 and (member_id >= 0 or (kind == 6 and pet_uid >= 0)):
		if kind == 1:
			if GameState.learn_skill(member_id, action_id):
				Audio.play_sfx(8)
		elif kind == 2:
			Audio.play_sfx(8)
			_use_confirmed_item(member_id, action_id)
		elif kind == 6:
			if GameState.use_item_on_pet(pet_uid, action_id):
				var pet_index := PetRoster.find_index(GameState.pets, pet_uid)
				if pet_index >= 0:
					_state.pet_index = pet_index
					_page = 2
					_state.selected_is_pet = true
				Audio.play_sfx(8)
			else:
				Audio.play_menu_sfx()
			_state.pet_item_target_uid = -1
		elif kind == 5:
			var result := GameState.release_pet(action_id)
			if bool(result.get("released", false)):
				_state.pet_index = clampi(_state.pet_index, 0, maxi(0, GameState.pets.size() - 1))
				_state.selected_is_pet = not GameState.pets.is_empty()
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
		if kind == 6:
			_state.pet_item_target_uid = -1
	_refresh_pages()

func _use_confirmed_item(member_id: int, item_id: int) -> void:
	if item_id == 8073 and GameState.item_count(item_id) > 0:
		_state.travel_choice = 0
		_travel_view.show()
		return
	GameState.use_item_on(member_id, item_id)

func _confirm_travel(choice: int) -> void:
	# 两段式关闭是有意设计，不是重复调用：_travel_view 可见时 close() 只收起
	# 子页并 return（菜单保持打开、仍暂停）；子页收起后第二次 close() 才真正
	# 隐藏菜单并解除暂停。中途 return 时必须停在"子页已收起、菜单还在"的状态。
	close()
	if choice < 1 or choice > GameMenuTravelPage.DESTINATIONS.size() \
			or GameState.item_count(8073) <= 0:
		return
	close()
	# 原版只检查当前场景为0；物品说明中的四地是目的地，不能作为白名单。
	if GameState.current_scene != 0:
		travel_denied.emit()
		return
	var destination: Array = GameMenuTravelPage.DESTINATIONS[choice - 1]
	scene_change_requested.emit(destination[0], destination[1], destination[2], destination[3])

func _on_equip_click(pos: Vector2) -> void:
	if _is_pet_selected():
		var selected_slot := _equipment_slot_at(pos)
		if selected_slot >= 0:
			_equip_slot = selected_slot
			_equip_row = 0
			_equip_scroll = 0
			_detail_item = -1
			Audio.play_menu_sfx()
			return
		var tab := _equip_tab_at(pos)
		if tab >= 0 and tab < 3:
			_select_equip_tab(tab)
			return
		var row := _row_at(pos)
		if row < 0:
			return
		var rows := _equip_candidates([2, 3, 4][_equip_slot])
		var index := row + _equip_scroll
		if index >= rows.size():
			return
		_equip_row = index
		var item_id := int(rows[index])
		if GameState.equip_pet_item(int(_selected_pet().get("pet_uid", -1)), item_id):
			Audio.play_sfx(EQUIP_CONFIRM_SFX)
		else:
			Audio.play_menu_sfx()
		_refresh_pages()
		return
	var selected_slot := _equipment_slot_at(pos)
	if selected_slot >= 0:
		_equip_slot = selected_slot
		_equip_row = 0
		_equip_scroll = 0
		_detail_item = -1
		Audio.play_menu_sfx()
		return
	# 三个分类页签必须排在候选列表命中之前：页签在 y=51..75，
	# 列表行从 y=83 起，两者不重叠，但顺序保证"点页签"不会被当成行。
	var tab := _equip_tab_at(pos)
	if tab >= 0:
		_select_equip_tab(tab)
		return
	var row := _row_at(pos)
	if row < 0:
		return
	var rows := _equip_candidates([2, 3, 4, 4][clampi(_equip_slot, 0, 3)])
	var index := row + _equip_scroll
	if index >= rows.size():
		return
	_equip_row = index
	var item_id := int(rows[index])
	var slot := clampi(_equip_slot, 0, 3)
	var equipped := int(_character().equipment[slot]) if slot < _character().equipment.size() else -1
	if item_id == equipped:
		return
	if GameState.equip_item(_member_id(), item_id, slot):
		Audio.play_sfx(EQUIP_CONFIRM_SFX)
		_refresh_pages()

## 队伍页四类页签：sub_41A080 `frame(50+i) @ (60*i+215, 56)`，帧宽 62、高 30；
## 手绘版收窄到 58，留出和顶部页签一致的 2px 缝。
func _party_tab_at(pos: Vector2) -> int:
	for i in 4:
		if Rect2(GameMenuPage.PARTY_TAB_X
				+ GameMenuPage.PARTY_TAB_STEP * i, GameMenuPage.PARTY_TAB_Y,
				GameMenuPage.PARTY_TAB_W, GameMenuPage.PARTY_TAB_H).has_point(pos):
			return i
	return -1

func _on_party_click(pos: Vector2) -> void:
	if _is_pet_selected():
		var action := GameMenuPartyPage.pet_action_at(pos)
		if action >= 0:
			_state.pet_action_index = action
			_activate_pet_action(_selected_pet(), action)
		return
	var tab := _party_tab_at(pos)
	if tab >= 0:
		_team_tab = tab
		_journal_page = 0
		_state.journal_scroll = 0
		Audio.play_menu_sfx()
		return
	if _team_tab != 0:
		# 原版 sub_417F0C 的记事/功绩翻页箭头：左箭头 (460,50)、右箭头 (480,55)，
		# 页码在 (525,60)。重制版此前只画了箭头没有命中区，滚轮虽能翻页但
		# 玩家按原版习惯点箭头时没有任何反应（用户反馈“列表项不能滑动”）。
		var pages := maxi(1, (_journal_entries(_team_tab).size() + 2) / 3)
		if pos.x >= 456 and pos.x <= 476 and pos.y >= 46 and pos.y <= 70:
			if _journal_page > 0:
				_journal_page -= 1
				Audio.play_menu_sfx()
			return
		if pos.x >= 476 and pos.x <= 500 and pos.y >= 51 and pos.y <= 75:
			if _journal_page + 1 < pages:
				_journal_page += 1
				Audio.play_menu_sfx()
			return
		return
	if pos.x >= 560 and pos.x <= 620:
		var row := int((pos.y - 270) / 35)
		var members := _team_members()
		if row >= 0 and row < members.size():
			var member_id := int(members[row])
			if member_id != 0:
				GameState.remove_team_member(member_id)
				member_dismissed.emit(member_id)
				_party_index = clampi(_party_index, 0, maxi(0, GameState.party.size() - 1))
				Audio.play_menu_sfx()
			return
	if pos.x >= 420 and pos.x <= 560 and pos.y >= 270:
		var row := int((pos.y - 270) / 35)
		var members := _team_members()
		if row >= 0 and row < members.size():
			_party_index = GameState.party.find(int(members[row]))
			Audio.play_menu_sfx()

func _activate_pet_action(pet: Dictionary, action: int) -> void:
	var pet_uid := int(pet["pet_uid"])
	match action:
		0:
			var target_uid := -1 if GameState.active_pet_uid == pet_uid else pet_uid
			if GameState.set_active_pet(target_uid):
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
			else:
				Audio.play_menu_sfx()
		1:
			if GameState.upgrade_pet(pet_uid):
				Audio.play_sfx(EQUIP_CONFIRM_SFX)
			else:
				Audio.play_menu_sfx()
		2:
			_open_confirmation(5, pet_uid)
			return
		3:
			_state.selected_is_pet = true
			_state.pet_item_target_uid = pet_uid
			_page = 2
			_item_category = 0
			_item_row = 0
			_item_scroll = 0
			_detail_item = -1
			Audio.play_menu_sfx()
			_refresh_pages()
			return
	_refresh_pages()

func _selected_pet() -> Dictionary:
	return _data.selected_pet()

func _pet_skill_options(pet: Dictionary = {}) -> Array[int]:
	var selected := pet if not pet.is_empty() else _selected_pet()
	if selected.is_empty():
		return []
	return PetSkills.options_for_species(int(selected.get("species_id", -1)))

## 系统页命中几何，全部取自 sub_41FAAC case 5 的立即数：
##   第一行 y∈[0x61,0x81]=[97,129]（BGM，mp3）；第二行 y∈[0xa4,0xc6]=[164,198]（音效，WAV）。
##   ON  x∈[0x1b9,0x1f8]=[441,504]；OFF x∈[0x21d,0x25c]=[541,604]；
##   音量档 v 的滑块 x∈[13v+0x14c, 13v+0x158]（v=1..5 → 345..409）。
const SYSTEM_ROW_Y := [97, 164]
const SYSTEM_ROW_H := 33.0
const SYSTEM_ON_RECT := Rect2(441, 0, 64, 33)
const SYSTEM_OFF_RECT := Rect2(541, 0, 64, 33)
const SYSTEM_OPTION_ROWS := [
	Rect2(240, 229, 66, 35),  # 存档
	Rect2(240, 294, 66, 35),  # 读档
	Rect2(240, 359, 66, 35),  # 离开
]

func _on_system_click(pos: Vector2) -> void:
	for i in 2:
		var top: float = SYSTEM_ROW_Y[i]
		if pos.y < top or pos.y > top + SYSTEM_ROW_H:
			continue
		var on_rect := Rect2(SYSTEM_ON_RECT.position + Vector2(0, top), SYSTEM_ON_RECT.size)
		var off_rect := Rect2(SYSTEM_OFF_RECT.position + Vector2(0, top), SYSTEM_OFF_RECT.size)
		if on_rect.has_point(pos):
			GameState.set_switch(i + 1, 1)
			_apply_volume(i)
			Audio.play_menu_sfx()
		elif off_rect.has_point(pos):
			GameState.set_switch(i + 1, 0)
			_apply_volume(i)
			Audio.play_menu_sfx()
		else:
			# 音量滑杆不要求开关为 ON：OFF 状态下也允许调档并重绘，
			# 这样静音时仍能先设好档位再打开（重制版有意放宽的交互）。
			for volume in range(1, 6):
				var bar := Rect2(13.0 * volume + 332.0, top, 13.0, SYSTEM_ROW_H)
				if bar.has_point(pos):
					GameState.set_var(i + 1, volume)
					_apply_volume(i)
					Audio.play_menu_sfx()
					break
		return
	if SYSTEM_OPTION_ROWS[0].has_point(pos):
		_save_mode = 2
		_save_page = 0
		_save_row = 0
		_save_focus = 0
		_sync_save_hover()
		_refresh_pages()
		Audio.play_menu_sfx()
	elif SYSTEM_OPTION_ROWS[1].has_point(pos):
		_save_mode = 1
		_save_page = 0
		_save_row = 0
		_save_focus = 0
		_sync_save_hover()
		_refresh_pages()
		Audio.play_menu_sfx()
	elif SYSTEM_OPTION_ROWS[2].has_point(pos):
		close()
		closed.emit()

func _apply_volume(index: int) -> void:
	if index == 0:
		Audio.set_bgm_volume(clampi(GameState.get_var(1), 1, 5))
		Audio.set_bgm_muted(GameState.get_switch(1) == 0)
	else:
		Audio.set_sfx_volume(clampi(GameState.get_var(2), 1, 5))
		Audio.set_sfx_muted(GameState.get_switch(2) == 0)

func _on_save_click(pos: Vector2) -> void:
	# 命中区必须与 GameMenuSavePage 的绘制矩形同一份常量，否则会出现
	# "画在 118、点在 128" 以及取消按钮无限上界这类错位。
	var hit := GameMenuSavePage.hit_test(pos)
	match String(hit.get("kind", "")):
		"up":
			_save_page = maxi(0, _save_page - 1)
			_refresh_pages()
			return
		"down":
			_save_page = mini(2, _save_page + 1)
			_refresh_pages()
			return
		"cancel":
			_cancel_save_page()
			return
		"action":
			pass
		_:
			return
	var slot := 3 * _save_page + int(hit["row"]) + 1
	if _save_mode == 2:
		GameState.save_game(slot)
		Audio.play_menu_sfx()
	else:
		if GameState.load_game(slot):
			Audio.play_menu_sfx()
			_return_to_title_on_load_cancel = false
			get_tree().paused = false
			hide()
			load_requested.emit()
	_refresh_pages()

func _activate() -> void:
	if _confirmation_view.visible:
		_confirm_pending_action(_state.confirmation_choice == 0)
		return
	if _travel_view.visible:
		_confirm_travel(_state.travel_choice)
		return
	if _save_mode > 0:
		_sync_save_hover()
		_on_save_click(_state.hover)
		return
	if _page == 1:
		_on_skill_click(Vector2(310, 31 * (_skill_row - _skill_scroll) + 145))
	elif _page == 2:
		if _sprites != null and _sprites.handpainted != null:
			# 手绘物品列表的行距是 27、行心从 157.5 起；键盘/手柄确认
			# 必须走同一份几何，否则会落到列表上方的分类签区域。
			_on_item_click(Vector2(285, 27 * (_item_row - _item_scroll) + 157.5))
		else:
			_on_item_click(Vector2(285, 31 * (_item_row - _item_scroll) + 105))
	elif _page == 3:
		_on_equip_click(Vector2(265, 31 * (_equip_row - _equip_scroll) + 85))
	elif _page == 4 and _is_pet_selected():
		_activate_pet_action(_selected_pet(), _state.pet_action_index)
	elif _page == 5:
		_sync_system_hover()
		_on_system_click(_state.hover)
	_refresh_pages()
