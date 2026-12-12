extends Node
## 商店幸运/医术货单：属性参与 stock_attribute，且换装改变属性后缓存必须失效。

const SHOP_SCENE := preload("res://features/ui/ShopUI.tscn")

var _checks := 0
var _errors: Array[String] = []

func _ready() -> void:
	var root := "/tmp/sanguo_shop_luck_probe"
	OS.set_environment("SANGUO_SAVE_ROOT", root)
	DirAccess.make_dir_recursive_absolute(root)
	GameState.reset_new_game()
	GameState.add_team_member(3)
	var shop: ShopUI = SHOP_SCENE.instantiate()
	add_child(shop)
	await get_tree().process_frame

	GameState.character(0).luk = 30
	GameState.character(3).luk = 65
	GameState.character(0).medicine = 25
	GameState.character(3).medicine = 40
	shop._category = 1
	_check(shop._stock_attribute() == 65, "non-medicine shop uses highest party luck")
	shop._category = 0
	_check(shop._stock_attribute() == 65, "medicine shop sums party medicine")

	shop._category = 1
	shop._shop_id = 1
	shop._stock_cache.clear()
	GameState.rng.reseed(20261211)
	shop._refresh_stock()
	var first := shop._stock_items.duplicate()
	var rng_after_first := GameState.rng.state_value()
	shop._refresh_stock()
	_check(shop._stock_items == first and GameState.rng.state_value() == rng_after_first,
		"unchanged luck reuses cached stock")

	GameState.character(3).luk = 20
	shop._refresh_stock()
	_check(GameState.rng.state_value() != rng_after_first,
		"luck change invalidates stock cache")
	shop._category = 0
	GameState.character(3).medicine = 10
	_check(shop._stock_attribute() == 35, "medicine total follows party changes")

	print("SHOP_LUCK ", "PASS" if _errors.is_empty() else "FAIL",
		" checks=", _checks, " errors=", _errors.size())
	for error in _errors:
		push_error(error)
	shop.queue_free()
	get_tree().quit(0 if _errors.is_empty() else 1)

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_errors.append(label)
