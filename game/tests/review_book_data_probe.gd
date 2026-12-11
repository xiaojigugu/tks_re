extends Node
## 书籍（教技能的物品）数据一致性
##
## 27 件书/魂通过 `use_learn1/2` 教技能（item_id 是 8013/8076/208.. 这类，
## **不是** index）。核对：所教技能都存在且 type 合法、描述「功用」与字段吻合。

var checks := 0
var errors: Array[String] = []

func _ready() -> void:
	_run()
	print("BOOK_DATA ", "PASS" if errors.is_empty() else "FAIL",
		" checks=", checks, " errors=", errors.size())
	for error in errors:
		push_error(error)
	get_tree().quit(0 if errors.is_empty() else 1)

func _run() -> void:
	var books := []
	for item_id in GameData.item_records.keys():
		var record: Dictionary = GameData.item_records[item_id]
		if int(record.get("use_learn1", 0)) > 0 or int(record.get("use_learn2", 0)) > 0:
			books.append(int(item_id))
	_check("book_count", books.size(), 27)

	# ---- 1. use_learn 指向的技能都存在且 type 合法 ----
	var bad_ref := 0
	var bad_type := 0
	for item_id in books:
		var record: Dictionary = GameData.item_records[item_id]
		for key in ["use_learn1", "use_learn2"]:
			var sid := int(record.get(key, 0))
			if sid <= 0:
				continue
			var skill := GameData.skill(sid)
			if skill.is_empty():
				bad_ref += 1
				continue
			var t := int(skill.get("type", -1))
			if t < 0 or t > 3:
				bad_type += 1
	_check("all_learn_refs_exist", bad_ref, 0)
	_check("all_learn_types_valid", bad_type, 0)

	# ---- 2. 五禽戏(8013)：医术10 生命5 内力5 命中5 闪避5 ----
	var wq := GameData.item(8013)
	_check("wuqinxi_exists", not wq.is_empty())
	_check("wuqinxi_medicine", int(wq.get("medicine", 0)), 10)
	_check("wuqinxi_hp", int(wq.get("hp_inc", 0)), 5)
	_check("wuqinxi_mp", int(wq.get("mp_inc", 0)), 5)
	_check("wuqinxi_hit", int(wq.get("hit", 0)), 5)
	_check("wuqinxi_dodge", int(wq.get("dodge", 0)), 5)

	# ---- 3. 恒天鉴法录(8076)：七项各 10 ----
	var ht := GameData.item(8076)
	_check("hengtian_exists", not ht.is_empty())
	_check("hengtian_hp", int(ht.get("hp_inc", 0)), 10)
	_check("hengtian_atk", int(ht.get("atk", 0)), 10)
	_check("hengtian_spi", int(ht.get("spi", 0)), 10)

	# ---- 4. 兽魂系列教召唤技能 ----
	# 狼之魂(item_id 看数据)：教 skill 224 召唤野狼，命中+1
	var soul_found := false
	for item_id in books:
		var record: Dictionary = GameData.item_records[item_id]
		if int(record.get("use_learn1", 0)) == 224:
			soul_found = true
			_check("wolf_soul_hit", int(record.get("hit", 0)), 1)
	_check("wolf_soul_present", soul_found)

	# ---- 5. 书籍说明补出 use_learn 的实际功效 ----
	_check("miaogu_lists_tubeng",
		GameData.item_description(208).contains("可开启学习：土崩术"))
	_check("taishi_lists_fire_flood",
		GameData.item_description(209).contains("可开启学习：火焰术、洪水术"))
	_check("taiping_lists_wind_log",
		GameData.item_description(211).contains("可开启学习：狂风术、滚木术"))
	_check("dunjia_lists_fangshu",
		GameData.item_description(214).contains("可开启学习：瀚力术、迟缓术"))
	_check("wuqinxi_lists_skill",
		GameData.item_description(8013).contains("可开启学习：五禽功"))
	_check("daowang_lists_actual_skill",
		GameData.item_description(227).contains("可开启学习：赤血"))
	_check("shouyuan_lists_skill",
		GameData.item_description(236).contains("可开启学习：降兽击"))

func _check(label: String, actual: Variant, expected: Variant = true) -> void:
	checks += 1
	if actual != expected:
		errors.append("%s actual=%s expected=%s" % [label, str(actual), str(expected)])
