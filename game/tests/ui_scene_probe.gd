extends Node

var output: Dictionary = {}
var signals_seen: Dictionary = {}

func make_ui(title: String) -> Node:
	var ui := (load("res://features/ui/%s.tscn" % title) as PackedScene).instantiate()
	ui.name = title
	add_child(ui)
	ui.set_process(false)
	return ui

func watch(ui: Node, event: String) -> void:
	signals_seen[event] = 0
	ui.connect(event, func(): signals_seen[event] += 1)

func normalized(value: Variant) -> Variant:
	if value is Texture2D:
		var image: Image = value.get_image()
		return {"texture": [value.get_width(), value.get_height(), hash(image.get_data())] if image != null else []}
	if value is SystemFont:
		return {"font": Array(value.font_names), "weight": value.font_weight, "antialiasing": value.antialiasing}
	if value is StyleBox:
		var result := {"style": value.get_class()}
		for prop in value.get_property_list():
			if prop.usage & PROPERTY_USAGE_STORAGE and prop.name not in ["resource_local_to_scene", "resource_name", "script"]:
				result[prop.name] = normalized(value.get(prop.name))
		return result
	if value is Object:
		return value.get_class()
	return var_to_str(value)

func snapshot(ui: Node) -> Array:
	var result: Array = []
	append_snapshot(ui, result)
	return result

func append_snapshot(node: Node, result: Array) -> void:
	if node.name in ["Voice", "BackgroundFallback", "TitleFallback"]:
		return
	if node.name == "Ball" and not node.visible:
		return
	if node.name != "BodyHost":
		var record := {"class": node.get_class()}
		if node is CanvasItem:
			record.visible = node.visible
			record.modulate = normalized(node.modulate)
			record.filter = node.texture_filter
		if node is Control:
			record.rect = normalized(node.get_global_rect())
			record.minimum = normalized(node.get_combined_minimum_size())
			record.mouse_filter = node.mouse_filter
			for prop in node.get_property_list():
				var key := String(prop.name)
				if key.begins_with("theme_override_") and node.get(key) != null:
					record[key] = normalized(node.get(key))
		if node is Label or node is RichTextLabel or node is Button or node is LineEdit:
			record.text = node.text
		if node is Button:
			record.disabled = node.disabled
		if node is Sprite2D:
			record.position = normalized(node.position)
			record.offset = normalized(node.offset)
			record.flip_h = node.flip_h
		if node is TextureRect or node is Sprite2D or node is CPUParticles2D:
			record.texture = normalized(node.texture)
		result.append(record)
	for child in node.get_children():
		append_snapshot(child, result)

func choice_case(ui: Node) -> void:
	output.choice_result = await ui.show_choice("抉择", ["甲", "乙", "丙"])

func name_case(ui: Node) -> void:
	output.name_result = await ui.show_name_input("天翔")

func _ready() -> void:
	if OS.get_environment("SANGUO_SAVE_ROOT").is_empty():
		push_error("UI probe requires SANGUO_SAVE_ROOT at process launch")
		get_tree().quit(2)
		return
	var fader := make_ui("Fader")
	await fader.fade_out(Color(0.1, 0.2, 0.3), 0.01)
	output.fade_out = normalized(fader.get("_rect").color)
	await fader.fade_in(Color.BLACK, 0.01)
	fader.clear()
	output.fade_clear = snapshot(fader)
	fader.free()
	var cursor := make_ui("GameCursor")
	cursor.set_override_screen(Vector2(120, 210))
	cursor.set_active(true)
	cursor.set_block(3, 1)
	cursor.call("_process", 0.18)
	output.cursor = cursor.current_state()
	cursor.set_active(false)
	cursor.free()
	var dialogue := make_ui("DialogueBox")
	watch(dialogue, "advanced")
	dialogue.show_line("南华", "天地玄黄", -1, -1)
	dialogue.call("_process", 0.1)
	output.dialogue_typing = [dialogue.get("_typing"), dialogue.get("_text_label").visible_characters]
	dialogue.advance_now()
	dialogue.advance_now()
	choice_case(dialogue)
	await get_tree().process_frame
	output.choice_layout = snapshot(dialogue)
	await capture("dialogue_choice", dialogue)
	dialogue.call("_move_choice", 1)
	dialogue.call("_choose", 1)
	name_case(dialogue)
	await get_tree().process_frame
	output.name_layout = snapshot(dialogue)
	dialogue.call("_submit_name", "  孔明  ")
	output.dialogue_signals = signals_seen.duplicate()
	dialogue.free()
	var floating := make_ui("FloatText")
	floating.push(10, 26, 40, true, true)
	floating.push(11, 17, 40, false, false)
	await get_tree().process_frame
	output.float_layout = snapshot(floating)
	floating.call("_process", 0.1)
	floating.call("_process", 2.0/60.0)
	var entries: Array = floating.get("_entries")
	output.float_timer = [entries[0].timer, entries[0].root.visible, entries[1].timer, entries[1].root.visible]
	floating.call("_process", 1.0)
	output.float_expired = [entries[0].used, entries[1].used]
	floating.free()
	var title := make_ui("TitleScreen")
	title.show()
	await capture("title", title)
	watch(title, "new_game_requested")
	watch(title, "continue_requested")
	watch(title, "quit_requested")
	title.new_game_requested.connect(func(): pass)
	title.continue_requested.connect(func(): output.title_continue_requested = true)
	title.call("_on_new_game")
	title.show()
	title.call("_on_continue")
	title.call("_on_quit")
	output.title_signals = signals_seen.duplicate()
	title.free()
	var ending := make_ui("EndingScreen")
	watch(ending, "closed")
	ending.get("_video").speed_scale = 64.0
	ending.show_ending(2)
	var ending_started := Time.get_ticks_msec()
	while ending.get("_bg").texture == null \
			and Time.get_ticks_msec() - ending_started < 20000:
		await get_tree().process_frame
	if ending.get("_bg").texture != null:
		await get_tree().create_timer(0.95).timeout
		await capture("ending", ending)
	output.ending_image = normalized(ending.get("_bg").texture)
	ending.call("_close")
	ending_started = Time.get_ticks_msec()
	while ending.visible and Time.get_ticks_msec() - ending_started < 1000:
		await get_tree().process_frame
	output.ending_closed = [signals_seen.closed, ending.visible]
	ending.free()
	for type in range(1,8):
		seed(20261112)
		var mg := make_ui("MinigameUI")
		watch(mg, "closed")
		mg.open(type)
		await get_tree().process_frame
		await get_tree().process_frame
		output["minigame%d_initial" % type] = snapshot(mg)
		await capture("minigame%d" % type, mg)
		var board: Node = mg.get_active_board()
		match type:
			1:
				board.call("_t1_cell_click", 13)
				board.call("_t1_cell_click", 17)
				output.t1_move = board.get("_t1_pieces").duplicate(true)
				board.set("_t1_pieces", [{"cell": Vector2i(1,2), "size": Vector2i(2,2)}])
				board.call("_t1_layout")
				board.call("_t1_slide", 0, Vector2i.DOWN)
			2:
				for i in 8:
					board.call("_t2_pool_click", board.get("_t2_pool").find([64,37,26,28,7,39,55,52][i]))
					board.call("_t2_slot_click", i)
				output.t2_placed = board.get("_t2_placed")
			3:
				board.call("_t3_select_bet", 500)
				board.call("_t3_roll_selected")
				await get_tree().create_timer(0.95).timeout
				output.t3_first_roll = [board.get("_t3_player_funds"), board.get("_t3_dealer_funds"), mg.get("_status").text, board.get("_t3_roll_button").disabled]
				board.set("_t3_dealer_funds", 500)
				board.set("_t3_player_funds", 3000)
				var winning_seed := 0
				while true:
					seed(winning_seed)
					var player := 0
					var dealer := 0
					for i in 4:
						dealer += randi_range(1,6)
						player += randi_range(1,6)
					if player >= dealer:
						break
					winning_seed += 1
				seed(winning_seed)
				board.call("_t3_roll", 500)
				await get_tree().create_timer(0.95).timeout
			4:
				board.call("_t4_pool_click", 0)
				board.call("_t4_left_click", 0)
				for target in [6,5,4,3,2,1]:
					board.call("_t4_pool_click", board.get("_t4_pool").find(target))
				output.t4_order = board.get("_t4_left").duplicate()
			5:
				board.call("_t5_click", 0)
				board.call("_t5_click", 1)
				output.t5_swap = board.get("_t5_board").duplicate()
				board.set("_t5_board", [3,16,2,13,5,10,11,8,9,6,7,12,4,15,14,1])
				board.call("_t5_click", 0)
				board.call("_t5_click", 1)
			6:
				board.call("_t6_left", 0)
				board.call("_t6_left", 1)
				output.t6_swap = [board.get("_t6_rot").duplicate(), board.get("_t6_sym").duplicate()]
				board.set("_t6_rot", [2,3,3,3,3,3,3,3,3])
				var click := InputEventMouseButton.new()
				click.pressed = true
				click.button_index = MOUSE_BUTTON_RIGHT
				board.call("_t6_gui_input", click, 0)
			7:
				board.call("_t7_click", 0)
				output.t7_flip = board.get("_t7_side").duplicate()
				board.set("_t7_side", [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
				board.call("_t7_flip", 0, false)
				board.call("_t7_click", 0)
		await get_tree().create_timer(0.8).timeout
		output["minigame%d_result" % type] = [mg.get("_result"), mg.visible, signals_seen.closed]
		print("UI_PROBE type=", type, " result=", output["minigame%d_result" % type])
		# 同一宿主重新打开场景后，Esc 必须返回0并只发出一次关闭信号。
		mg.open(type)
		var cancel := InputEventKey.new()
		cancel.pressed = true
		cancel.keycode = KEY_ESCAPE
		mg.call("_unhandled_input", cancel)
		assert(mg.get("_result") == 0 and not mg.visible and signals_seen.closed == 2)
		mg.free()
	var summary: Dictionary = {}
	for key in output:
		summary[key] = JSON.stringify(JSON.parse_string(JSON.stringify(output[key]))).sha256_text()
	var output_path := OS.get_environment("SANGUO_UI_OUTPUT")
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		assert(file != null)
		file.store_string(JSON.stringify(summary, "  "))
	var fixture_path := OS.get_environment("SANGUO_UI_EXPECT")
	if fixture_path.is_empty():
		fixture_path = "res://tests/fixtures/ui_scene_sha256.json"
	var expected: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	var failures: Array[String] = []
	if not expected is Dictionary:
		failures.append("missing fixture: " + fixture_path)
	else:
		for key in summary:
			if expected.get(key) != summary[key]:
				failures.append(key)
		if expected.size() != summary.size():
			failures.append("group count")
	if failures.is_empty():
		print("UI_SCENE_PASS groups=", summary.size(), " all 7 games completed")
	else:
		push_error("UI_SCENE_FAIL " + ", ".join(failures))
	# 无头探针退出前先释放音频线程持有的播放实例，再结束 SceneTree。
	for child in Audio.get_children():
		if child is AudioStreamPlayer:
			child.stop()
	Audio.set("_sfx_playback", null)
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if failures.is_empty() else 1)

func capture(label: String, ui: Node) -> void:
	var directory := OS.get_environment("SANGUO_UI_SHOTS")
	if directory.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(directory)
	# 标题粒子相位与遮罩渐变依赖渲染帧数，截图固定为完整标题与静止背景。
	var particles: CPUParticles2D = null
	var fade: ColorRect = null
	var fade_color := Color.TRANSPARENT
	if ui.name == "TitleScreen":
		particles = ui.get("_ember_layer").get_child(0) as CPUParticles2D
		particles.visible = false
		fade = ui.get("_fade") as ColorRect
		fade_color = fade.color
		fade.color.a = 0.0
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	assert(image.save_png(directory.path_join(label + ".png")) == OK)
	if particles != null:
		particles.visible = true
	if fade != null:
		fade.color = fade_color
