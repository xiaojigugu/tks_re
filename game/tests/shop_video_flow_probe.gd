extends Node
## 四种原版商店的真实 Main 鼠标操作与交易边界回归。

const MAIN := preload("res://app/main/Main.tscn")
var _main: Node
var _pilot: Node
var _shop: ShopUI
var _checks := 0
var _errors := 0
var _root := ""

func _check(good: bool, description: String) -> void:
	_checks += 1
	if not good:
		_errors += 1
		print("SHOP_VIDEO_FLOW FAIL ", description)

func _frames(count: int = 4) -> void:
	for frame in count:
		await get_tree().process_frame

func _click(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await _pilot._execute({"op": "click", "x": point.x, "y": point.y, "button": button})
	await _frames()

func _mouse_button(point: Vector2, pressed: bool) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.position = point
	mouse.global_position = point
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = pressed
	get_viewport().push_input(mouse, true)
	await _frames()

func _pointer(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	get_viewport().push_input(motion, true)
	await _frames()

func _capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	_check(image.save_png(_root.path_join(label + ".png")) == OK, "save " + label)
	var background := _shop._sprites.background.get_image()
	var image_scale := Vector2(image.get_size()) / get_viewport().get_visible_rect().size
	var sample := Vector2i(Vector2(205.5, 470.5) * image_scale)
	_check(image.get_pixelv(sample).is_equal_approx(background.get_pixel(205, 470)),
		"original Mb background pixel " + label)

func _fixture(category: int) -> void:
	_shop.open(7, category)
	_shop._stock_items.clear()
	for record in GameData.item_by_index:
		if _shop._tabs.has(int(record.get("tab_code", -1))) \
				and int(record.get("price", 0)) > 0:
			_shop._stock_items.append(int(record.item_id))
	_shop._rebuild()
	await _frames()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = OS.get_environment("SANGUO_SAVE_ROOT")
	if _root.is_empty() or _root.contains("/full_story_20261117/"):
		push_error("shop_video_flow_probe requires isolated saves")
		get_tree().quit(2)
		return
	OS.set_environment("SANGUO_SCENE", "82")
	OS.set_environment("SANGUO_STORY_RUN", _root.path_join("pilot"))
	GameState.reset_new_game()
	GameState.party = [1, 11, 15, 18, 21]
	for member_id in GameState.party:
		GameState.character(member_id)
	_main = MAIN.instantiate()
	add_child(_main)
	await _frames(12)
	_main.title_screen.hide()
	_main.current_map.set_process(false)
	GameState.party = [1, 11, 15, 18, 21]
	for member_id in GameState.party:
		GameState.character(member_id)
	_pilot = _main.diagnostics.get_node("StoryPilot")
	_shop = _main.shop_ui
	_check(_shop != null, "real Main exposes ShopUI")
	GameState.money = 20000
	GameState.items.clear()
	for category in [1, 3, 4, 2]:
		await _fixture(category)
		_check(_shop.visible and not get_tree().paused, "modal remains unpaused category %d" % category)
		var first := int(_shop._visible_items()[0])
		var price := _shop._unit_price(first)
		var before := GameState.money
		await _click(Vector2(581, 118))
		await _click(Vector2(593, 118))
		_check(_shop._pending.get(first, 0) == 6 and _shop._total == 6 * price,
			"row buttons accumulate one plus five category %d" % category)
		_check(GameState.money == before and GameState.item_count(first) == 0,
			"order changes no inventory before confirmation category %d" % category)
		var report: Dictionary = _pilot._shop_state(true)
		_check(report.items.size() == mini(8, _shop._current_items().size())
			and report.items[0].quantities.size() == 3 and report.total == _shop._total,
			"pilot exposes visible rows and row quantity targets category %d" % category)
		await _capture("category_%d_order" % category)
		# 说明窗跟随悬停：指针移到哪一行，右侧说明就换成该行货品，不再需要按住右键。
		var row_center := Vector2(300,
			ShopUI.PAINTED_ROW_TOP + 12)
		await _pointer(row_center)
		_check(_shop._selected_item == first and _shop.visible
			and int(_shop.inspect_state(false).get("detail_item", -1)) == first,
			"hover shows the row description category %d" % category)
		await _capture("category_%d_description" % category)
		if _shop._visible_items().size() > 1:
			var second_row := int(_shop._visible_items()[1])
			await _pointer(row_center + Vector2(0, ShopUI.PAINTED_ROW_STEP))
			_check(_shop._selected_item == second_row
				and int(_shop.inspect_state(false).get("detail_item", -1)) == second_row,
				"description follows the hovered row category %d" % category)
			await _pointer(row_center)
		await _mouse_button(row_center, true)
		await _mouse_button(row_center, false)
		_check(_shop.visible and _shop._selected_item == first,
			"right button on a row no longer gates the description category %d" % category)
		if _shop._tabs.size() == 2:
			await _click(Vector2(318, 65))
			var second := int(_shop._visible_items()[0])
			var second_price := _shop._unit_price(second)
			await _click(Vector2(581, 118))
			_check(_shop._pending.get(first, 0) == 6 and _shop._pending.get(second, 0) == 1
				and _shop._total == 6 * price + second_price, "cross-tab order remains")
			await _click(Vector2(257, 65))
		if _shop._current_items().size() > 8:
			await _click(Vector2(390, 65))
			_check(_shop._page == 1 and _shop._pending.get(first, 0) == 6,
				"page down preserves order")
			await _click(Vector2(370, 65))
			_check(_shop._page == 0, "page up restores first page")
		await _click(Vector2(581, 397))
		_check(_shop.visible and _shop._pending.is_empty() and _shop._total == 0
			and GameState.money == before, "cancel clears pending and stays open category %d" % category)
		await _click(Vector2(593, 118))
		await _click(Vector2(526, 397))
		_check(_shop.visible and GameState.item_count(first) == 5
			and GameState.money == before - 5 * price and _shop._total == 0,
			"confirm commits order and stays open category %d" % category)
		await _click(Vector2(575, 22))
		_check(_shop._mode == 1 and _shop._tab == 0
			and _shop._current_items().has(first), "sell mode displays inventory category %d" % category)
		await _click(Vector2(605, 118))
		_check(_shop._pending.get(first, 0) == 5
			and _shop._total == 5 * (price / 2), "sell all uses owned count and half price category %d" % category)
		await _capture("category_%d_sell" % category)
		await _click(Vector2(526, 397))
		_check(GameState.item_count(first) == 0
			and GameState.money == before - 5 * price + 5 * (price / 2),
			"sell confirm commits half-price inventory category %d" % category)
		await _click(Vector2(200, 455), MOUSE_BUTTON_RIGHT)
		_check(not _shop.visible, "right blank exits category %d" % category)
	await _transaction_boundaries()
	await _stock_rules()
	await _painted_hit_cases()
	await _pet_equipment_shop()
	_main.queue_free()
	await _frames()
	await Audio.shutdown()
	print("SHOP_VIDEO_FLOW ", "PASS" if _errors == 0 else "FAIL",
		" checks=", _checks, " errors=", _errors)
	get_tree().quit(0 if _errors == 0 else 1)

func _transaction_boundaries() -> void:
	await _fixture(3)
	var item := int(_shop._visible_items()[0])
	var price := _shop._unit_price(item)
	GameState.money = price * 2 + price / 2
	await _click(Vector2(605, 118))
	_check(_shop._pending.get(item, 0) == 2 and _shop._total == price * 2, "buy capped by funds")
	await _click(Vector2(455, 22))
	_check(_shop._pending.get(item, 0) == 2, "same buy mode preserves order")
	await _click(Vector2(575, 22))
	_check(_shop._pending.is_empty() and _shop._total == 0, "mode switch discards pending")
	await _click(Vector2(455, 22))
	GameState.money = 30000
	GameState.items[item] = 98
	await _click(Vector2(605, 118))
	_check(_shop._pending.get(item, 0) == 1, "buy capped at ninety-nine total")
	await _click(Vector2(526, 397))
	_check(GameState.item_count(item) == 99, "buy commits ninety-nine cap")
	await _click(Vector2(575, 22))
	GameState.money = 30000 - price / 2
	await _click(Vector2(605, 118))
	_check(_shop._pending.get(item, 0) == 1, "sell capped by money capacity")
	await _click(Vector2(526, 397))
	_check(GameState.money == 30000 and GameState.item_count(item) == 98, "sell never exceeds money cap")
	await _click(Vector2(455, 22))
	_shop._stock_items = [item]
	_shop._rebuild()
	var record := GameData.item(item)
	var original_price := int(record.price)
	record.price = 0
	await _click(Vector2(605, 118))
	_check(_shop._total == 0 and _shop._pending.is_empty(), "zero price remains visible and cannot buy")
	record.price = 1
	await _click(Vector2(575, 22))
	await _click(Vector2(605, 118))
	_check(_shop._total == 0 and _shop._pending.is_empty(), "one-price item truncates sell to zero")
	record.price = original_price
	await _click(Vector2(455, 22))
	GameState.items[item] = 0
	GameState.money = original_price * 2
	await _click(Vector2(593, 118))
	GameState.money = 0
	await _click(Vector2(526, 397))
	_check(GameState.item_count(item) == 0 and GameState.money == 0 and _shop._pending.is_empty(),
		"stale funds invalidate complete order")
	_shop._close()

func _stock_rules() -> void:
	GameState.rng.reseed(20261123)
	_shop._stock_cache.clear()
	_shop.open(1, 0)
	var first := _shop._stock_items.duplicate()
	var rng_before := GameState.rng.state_value()
	_shop._close()
	_shop.open(1, 0)
	_check(_shop._stock_items == first and GameState.rng.state_value() == rng_before,
		"same category and shop within ten minutes reuses stock")
	_shop._close()
	_shop.open(2, 0)
	_check(GameState.rng.state_value() != rng_before and _shop._stock_cache[0].shop_id == 2,
		"different shop refreshes category stock")
	_shop._stock_cache[0].time = Time.get_ticks_msec() - 600001
	_shop._close()
	var rng_before_expiry := GameState.rng.state_value()
	_shop.open(2, 0)
	_check(GameState.rng.state_value() != rng_before_expiry, "ten-minute expiry refreshes stock")
	var candidates: Array[int] = []
	for record in GameData.shop_records:
		if int(record.area_id) == 0 and int(record.condition) == 1:
			candidates.append(int(GameData.item_at_index(int(record.item_ref)).item_id))
	var selected := 0
	for item_id in _shop._stock_items:
		if candidates.has(item_id):
			selected += 1
	_check(selected == mini(5, candidates.size()), "stock lottery chooses exactly five candidates")
	var prior_index := -1
	var ordered := true
	for item_id in _shop._stock_items:
		var index := -1
		for record in GameData.shop_records:
			if int(record.area_id) == 0 \
					and int(GameData.item_at_index(int(record.item_ref)).item_id) == item_id:
				index = int(record.index)
				break
		ordered = ordered and index > prior_index
		prior_index = index
	_check(ordered, "stock preserves original TKShop record order")
	_shop._close()

func _painted_hit_cases() -> void:
	await _fixture(2)
	await _click(Vector2(296, 106))
	_check(_shop._tab == 1 and int(_shop._tabs[_shop._tab]) == 3,
		"painted second category tab selects armor")
	_shop._close()

	await _fixture(0)
	await _click(Vector2(337, 106))
	_check(_shop._page == 1, "painted next-page arrow advances the ledger")
	await _click(Vector2(317, 106))
	_check(_shop._page == 0, "painted previous-page arrow restores the ledger")
	var item := int(_shop._selected_item)
	var price := _shop._unit_price(item)
	GameState.money = 30000
	GameState.items[item] = 0
	await _click(Vector2(574, 70))
	_check(_shop._mode == 1, "painted sell plaque switches transaction mode")
	await _click(Vector2(494, 70))
	_check(_shop._mode == 0, "painted buy plaque restores transaction mode")
	await _click(Vector2(398, 148))
	_check(_shop._pending.get(item, 0) == 1, "painted one-unit seal adds one")
	await _click(Vector2(422, 148))
	_check(_shop._pending.get(item, 0) == 6, "painted five-unit seal adds five")
	await _click(Vector2(446, 148))
	_check(_shop._pending.get(item, 0) == 99, "painted all seal respects item capacity")
	await _click(Vector2(584, 393))
	_check(_shop._pending.is_empty() and _shop._total == 0
		and GameState.item_count(item) == 0, "painted cancel button clears the cart")
	await _click(Vector2(446, 148))
	await _click(Vector2(523, 393))
	_check(GameState.item_count(item) == 99
		and GameState.money == 30000 - price * 99,
		"painted confirm button commits the purchase")
	await _click(Vector2(574, 70))
	await _click(Vector2(446, 148))
	_check(_shop._pending.get(item, 0) == 99, "painted all seal prepares a full sale")
	await _click(Vector2(584, 393))
	_check(_shop._pending.is_empty() and GameState.item_count(item) == 99,
		"painted cancel button leaves inventory untouched")
	await _click(Vector2(446, 148))
	await _click(Vector2(523, 393))
	_check(GameState.item_count(item) == 0
		and GameState.money == 30000 - price * 99 + (price / 2) * 99,
		"painted confirm button commits the sale")
	_shop._close()

func _pet_equipment_shop() -> void:
	GameState.reset_new_game()
	GameState.money = 10000
	_shop._stock_cache.erase(4)
	_shop.open(7, 4)
	await _frames()
	for item_id in [9001, 9002, 9004, 9005, 9007, 9008]:
		_check(_shop._stock_items.has(item_id),
			"accessory shop stocks purchasable pet equipment %d" % item_id)
	for item_id in [9003, 9006, 9009]:
		_check(not _shop._stock_items.has(item_id),
			"accessory shop excludes tier-three pet equipment %d" % item_id)
	_check(_shop._tabs.has(4), "accessory shop uses accessory tab")
	_check(GameData.item_name(9001) == "兽牙护腕", "pet equipment has a shop name")
	_check(GameData.item_description(9001).contains("宠物专用"),
		"pet equipment description marks pet-only use")
	_shop._stock_items = [9001]
	_shop._rebuild()
	var price := _shop._unit_price(9001)
	_shop._add_quantity(9001, 1)
	_check(int(_shop._pending.get(9001, 0)) == 1, "pet equipment joins accessory order")
	_shop._execute_action()
	_check(GameState.item_count(9001) == 1, "accessory shop grants pet equipment")
	_check(GameState.money == 10000 - price, "accessory shop charges pet equipment price")
	_shop._close()
	GameState.pets.clear()
	GameState.active_pet_uid = -1
	GameState.next_pet_uid = 1
	var pet := GameState.add_pet(140, 50, 5)
	_check(GameState.equip_best_pet_item(int(pet["pet_uid"]), PetEquipment.BRACELET),
		"pet equips purchased accessory")
	_check(int(pet["equipment"][PetEquipment.BRACELET]) == 9001,
		"purchased bracelet reaches pet slot")
	_check(GameState.item_count(9001) == 0, "equipping purchased bracelet consumes bag copy")
