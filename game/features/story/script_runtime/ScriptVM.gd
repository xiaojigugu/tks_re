class_name ScriptVM
extends Node

signal finished(mode: int)
signal _redraw_frame_ready
signal dispatch_resumed
signal dispatch_returned

const TICK_SECONDS := 1.0 / 60.0
const REDRAW_FRAME_MSEC := 60

## 原版 SCE 每条命令按 WORD 读取：命令 ID 占 1 WORD，参数紧随其后。
## 414F64/414CC4 编译块时只输出命令与跳转长度；花括号不占 WORD。
## Else 有独立的 opcode/长度两个 WORD。AST 只执行命令，游标包含这些头部。
const PC_LAYOUT_LEGACY := 1
const PC_LAYOUT_ORIGINAL := 2
const COMMAND_WORD_LENGTHS: Dictionary = {
	"End": 2, "TalkB": 5, "SetTalkB": 5, "DoTalkB": 1,
	"SetNowDef": 4, "SysTalk": 7, "SetHint": 4, "MenuTalk": 3,
	"SetScene": 3, "SetWalk": 4, "WaitWalk": 3, "StopWalk": 3,
	"SetEnabled": 3, "SetVisible": 3, "SetWait": 4, "Nop": 1,
	"SetCursor": 4, "FadeOut": 5, "FadeIn": 5, "ChangeScene": 5,
	"SetAni": 8, "SetTick": 3, "SetShadow": 3, "SetPos": 5,
	"Disable": 2, "Enable": 2, "Redraw": 2, "SetPlayer": 2,
	"SetCamera": 2, "SetView": 3, "SlideTo": 4, "PlayerAct": 2,
	"SetFlag": 3, "AddFlag": 3, "TalkA": 6, "Switch": 3,
	"SetVar": 3, "Random": 4, "SetFlagVar": 3, "AddFlagVar": 3,
	"GetItem": 3, "BlackTalk": 5, "SetChaPic": 3, "SetWeather": 3,
	"ShowMenu": 3, "TeamMember": 3, "Note": 3, "SetBlock": 3,
	"Attribute": 4, "SetSwitch": 3, "BuyMenu": 4, "PlaySound": 3,
	"StopSound": 2, "PlayMusic": 3, "SetMusic": 3, "TheEnd": 2,
	"Fix": 2,
	"CheckResult": 4, "CheckFlag": 5, "CheckItem": 5, "CheckTeam": 5,
	"MiniGame": 5, "CheckMember": 6, "War": 3,
}

static var _ast_cache: Dictionary = {}

var map
var dialogue
var fader
var shop_ui
var battle_ui
var float_text
var minigame_ui
var ending_ui
var owner_entity_id: int = -1
var end_mode: int = 0
var dispatch_result: int = 0
var invalid_end := false
var preserve_dispatch_context := false

## 调度状态。`script_pc`/`script_saved_pc` 镜像到宿主 EntityRecord.raw[42/43]。
var script_pc: int = -1
var script_saved_pc: int = -1
var _resume_target_pc: int = -1
var _active_next_pc: int = -1
var _yielded_command := false
var _waiting_for_talk_b := false
var _waiting_for_menu_talk_refresh := false

var _aborted := false
var _ended := false
var _finished_emitted := false
var _locked := false
var _abort_prepared := false
var _menu_result := 0
## 40EBD4: each executed opcode ages the failed-condition marker.
var _branch_marker := 0
## 原版 40A220 的 pool 1：SetTalkB 只入池，TalkB/DoTalkB 才进入
## 40AEF4 的确认循环。它与 TalkA 的 24 槽气泡池完全独立。
var _unknown_commands: Dictionary = {}
var _unknown_conditions: Dictionary = {}

func setup(map_node, dialogue_box, fade_node, shop_node = null, battle_node = null, minigame_node = null, ending_node = null) -> void:
	map = map_node
	dialogue = dialogue_box
	fader = fade_node
	shop_ui = shop_node
	battle_ui = battle_node
	minigame_ui = minigame_node
	ending_ui = ending_node

func run(define_id: int, entity_id: int, start_pc: int = -1, saved_pc: int = -1,
		pc_layout: int = PC_LAYOUT_ORIGINAL) -> void:
	owner_entity_id = entity_id
	script_saved_pc = saved_pc
	script_pc = 0 if start_pc < 0 else start_pc
	_resume_target_pc = start_pc if start_pc > 0 else -1
	_branch_marker = 0
	_set_script_pc(script_pc)
	_set_script_saved_pc(script_saved_pc)
	var body := GameData.define_body(define_id)
	var ast := _get_ast(define_id, body, pc_layout)
	print_verbose("[script] start define=", define_id, " entity=", entity_id,
		" nodes=", ast.size(), " pc=", script_pc, " resume=", _resume_target_pc)
	await _exec_nodes(ast)
	print_verbose("[script] end define=", define_id, " mode=", end_mode)
	_finish()

func prepare_abort() -> void:
	if _finished_emitted:
		return
	_aborted = true
	_abort_prepared = true
	dispatch_resumed.emit()

func abort() -> void:
	if _finished_emitted:
		return
	var cancel_walks := not _abort_prepared
	_aborted = true
	_abort_prepared = true
	dispatch_resumed.emit()
	if dialogue != null and dialogue.visible:
		dialogue.stop_voice()
		dialogue.hide()
		if dialogue.has_method("cancel_choice"):
			dialogue.cancel_choice()
		dialogue.advanced.emit()
	if map != null and cancel_walks and map.has_method("cancel_all_walks"):
		map.cancel_all_walks()
	if map != null:
		if map.has_method("cancel_talk_b_wait"):
			map.cancel_talk_b_wait()
	_unlock_input()
	_redraw_frame_ready.emit()

func _finish() -> void:
	if _finished_emitted:
		return
	_finished_emitted = true
	_unlock_input()
	finished.emit(end_mode)
	dispatch_returned.emit()

func _get_ast(define_id: int, body: String, pc_layout: int = PC_LAYOUT_ORIGINAL) -> Array:
	if pc_layout == PC_LAYOUT_ORIGINAL and _ast_cache.has(define_id):
		return _ast_cache[define_id]
	var tokens := _tokenize(body)
	var parser := _Parser.new(tokens)
	var ast := parser.parse_program()
	_annotate_ast(ast, 0, pc_layout)
	if pc_layout == PC_LAYOUT_ORIGINAL:
		_ast_cache[define_id] = ast
	return ast

## 旧 JSON 的活跃 PC 保留旧布局，直到该实体的保存上下文结束。
func _annotate_ast(nodes: Array, start_pc: int, pc_layout: int = PC_LAYOUT_ORIGINAL) -> int:
	var pc := start_pc
	for statement in nodes:
		var name := String(statement.get("name", ""))
		var args: Array = statement.get("args", [])
		var statement_pc := pc
		statement["pc"] = statement_pc
		var cursor := statement_pc + _command_word_length(name, args)
		var body = statement.get("body", null)
		if body is Array:
			statement["body_start_pc"] = cursor
			cursor = _annotate_ast(body, cursor, pc_layout)
			statement["body_end_pc"] = cursor
			var else_body: Array = statement.get("else_body", [])
			var has_else := bool(statement.get("has_else", not else_body.is_empty()))
			statement["else_pc"] = cursor if has_else else -1
			if has_else and pc_layout == PC_LAYOUT_ORIGINAL:
				cursor += 2
			statement["else_start_pc"] = cursor
			cursor = _annotate_ast(else_body, cursor, pc_layout)
			statement["else_end_pc"] = cursor
		statement["next_pc"] = cursor
		statement["end_pc"] = cursor
		pc = cursor
	return pc

func _command_word_length(name: String, args: Array) -> int:
	if name == "Else":
		return 2
	if COMMAND_WORD_LENGTHS.has(name):
		return int(COMMAND_WORD_LENGTHS[name])
	return maxi(1, 1 + args.size())

func _pc_in_range(pc: int, start_pc: int, end_pc: int) -> bool:
	return pc >= start_pc and pc < end_pc

## Native saves cannot carry the replica JSON layout tag.
static func original_pc_from_legacy(define_id: int, pc: int) -> int:
	if pc < 0:
		return pc
	var source := GameData.define_body(define_id)
	if source.is_empty():
		return -1
	var vm: ScriptVM = load("res://features/story/script_runtime/ScriptVM.tscn").instantiate()
	var legacy := vm._get_ast(define_id, source, PC_LAYOUT_LEGACY)
	var original := vm._get_ast(define_id, source, PC_LAYOUT_ORIGINAL)
	var translated := vm._translate_legacy_pc(legacy, original, pc)
	if translated < 0 and not legacy.is_empty() and pc == int(legacy[-1].end_pc):
		translated = int(original[-1].end_pc)
	vm.free()
	return translated

func _translate_legacy_pc(legacy: Array, original: Array, pc: int) -> int:
	for index in legacy.size():
		var old: Dictionary = legacy[index]
		var current: Dictionary = original[index]
		if int(old.pc) == pc:
			return int(current.pc)
		if old.get("body") is Array:
			var translated := _translate_legacy_pc(old.body, current.body, pc)
			if translated >= 0:
				return translated
			translated = _translate_legacy_pc(old.else_body, current.else_body, pc)
			if translated >= 0:
				return translated
	return -1

func _tokenize(source: String) -> Array:
	var tokens: Array = []
	var i := 0
	var n := source.length()
	while i < n:
		var code := source.unicode_at(i)
		if code == 59:
			while i < n and source.unicode_at(i) != 10:
				i += 1
		elif code == 47 and i + 1 < n and source.unicode_at(i + 1) == 47:
			while i < n and source.unicode_at(i) != 10:
				i += 1
		elif code == 123 or code == 125 or code == 40 or code == 41 or code == 44:
			tokens.append(source.substr(i, 1))
			i += 1
		elif code == 45 or (code >= 48 and code <= 57):
			var start := i
			if code == 45:
				i += 1
			while i < n and source.unicode_at(i) >= 48 and source.unicode_at(i) <= 57:
				i += 1
			tokens.append(int(source.substr(start, i - start)))
		elif _is_identifier_start(code):
			var start := i
			i += 1
			while i < n and _is_identifier_char(source.unicode_at(i)):
				i += 1
			tokens.append(source.substr(start, i - start))
		else:
			i += 1
	return tokens

func _is_identifier_start(code: int) -> bool:
	return (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95

func _is_identifier_char(code: int) -> bool:
	return _is_identifier_start(code) or (code >= 48 and code <= 57)

class _Parser:
	var _tokens: Array
	var _pos := 0

	func _init(tokens: Array) -> void:
		_tokens = tokens

	func parse_program() -> Array:
		return _parse_statements(false)

	func _parse_statements(expect_close: bool) -> Array:
		var result: Array = []
		while _pos < _tokens.size():
			var token = _tokens[_pos]
			if typeof(token) == TYPE_STRING and token == "}":
				_pos += 1
				return result
			if typeof(token) != TYPE_STRING:
				_pos += 1
				continue
			var name := String(token)
			_pos += 1
			if name == "Else":
				var else_body: Array = []
				if _peek_string("{") :
					_pos += 1
					else_body = _parse_statements(true)
				result.append({"name": name, "args": [], "body": else_body,
					"else_body": [], "has_else": false})
				continue
			var args: Array = []
			if _peek_string("("):
				_pos += 1
				args = _parse_args()
			var body: Array = []
			var has_body := false
			if _peek_string("{"):
				_pos += 1
				body = _parse_statements(true)
				has_body = true
			var else_body: Array = []
			var has_else := false
			if has_body and _peek_string("Else"):
				has_else = true
				_pos += 1
				if _peek_string("{"):
					_pos += 1
					else_body = _parse_statements(true)
			result.append({
				"name": name,
				"args": args,
				"body": null if not has_body else body,
				"else_body": else_body,
				"has_else": has_else,
			})
		return result

	func _parse_args() -> Array:
		var args: Array = []
		while _pos < _tokens.size():
			var token = _tokens[_pos]
			if typeof(token) == TYPE_STRING and token == ")":
				_pos += 1
				break
			if typeof(token) == TYPE_STRING and token == ",":
				_pos += 1
				continue
			args.append(token)
			_pos += 1
		return args

	func _peek_string(value: String) -> bool:
		if _pos >= _tokens.size():
			return false
		var token = _tokens[_pos]
		return typeof(token) == TYPE_STRING and String(token) == value

func _exec_nodes(nodes: Array) -> void:
	for statement in nodes:
		if _aborted or _ended:
			return
		var name := String(statement.get("name", ""))
		var args: Array = statement.get("args", [])
		var body = statement.get("body", null)
		var statement_pc := int(statement.get("pc", 0))
		var next_pc := int(statement.get("next_pc", statement_pc + _command_word_length(name, args)))
		if _resume_target_pc >= 0:
			var end_pc := int(statement.get("end_pc", next_pc))
			if _resume_target_pc >= end_pc:
				continue
			if _resume_target_pc < statement_pc:
				_resume_target_pc = -1
		if body is Array:
			await _exec_block(statement)
		else:
			if _resume_target_pc >= 0 and statement_pc < _resume_target_pc:
				continue
			_set_script_pc(statement_pc)
			if _resume_target_pc == statement_pc:
				_resume_target_pc = -1
			_branch_marker -= 1
			_active_next_pc = next_pc
			_yielded_command = false
			await _exec_cmd(name, args)
			if not _yielded_command and not _ended and not _aborted:
				_set_script_pc(next_pc)

func _exec_block(statement: Dictionary) -> void:
	var name := String(statement.name)
	var args: Array = statement.args
	var body: Array = statement.body
	var next_pc := int(statement.next_pc)
	var else_pc := int(statement.get("else_pc", -1))
	var else_start := int(statement.get("else_start_pc", next_pc))
	var resumed_body := _pc_in_range(_resume_target_pc,
		int(statement.body_start_pc), int(statement.body_end_pc))
	var resumed_else := _pc_in_range(_resume_target_pc, else_start,
		int(statement.get("else_end_pc", next_pc)))
	var resumed_else_header := else_pc >= 0 \
		and _pc_in_range(_resume_target_pc, else_pc, else_start)
	if resumed_else:
		await _exec_nodes(statement.else_body)
	elif resumed_else_header:
		_resume_target_pc = -1
		await _exec_attached_else(statement)
	else:
		var passed := true
		if not resumed_body:
			_set_script_pc(int(statement.pc))
			_resume_target_pc = -1
			_branch_marker -= 1
			if name == "Else":
				passed = _branch_marker > 0
			elif name == "War":
				passed = await _run_war(args)
			elif name == "MiniGame":
				var score := await _run_minigame(args)
				var target := _arg(args, 1, 1)
				passed = target <= score if _arg(args, 2, 1) == 1 else target > score
			else:
				passed = _eval_condition(name, args)
			if _aborted or _ended:
				return
			if not passed and name != "Else":
				_branch_marker = 2
		if passed:
			await _exec_nodes(body)
		if not _aborted and not _ended:
			_set_script_pc(int(statement.body_end_pc))
			await _exec_attached_else(statement)
	if not _aborted and not _ended:
		_set_script_pc(next_pc)

func _exec_attached_else(statement: Dictionary) -> void:
	if int(statement.get("else_pc", -1)) < 0 or _aborted or _ended:
		return
	_set_script_pc(int(statement.else_pc))
	_branch_marker -= 1
	if _branch_marker > 0:
		await _exec_nodes(statement.else_body)

func _exec_cmd(name: String, args: Array) -> void:
	if _aborted or _ended:
		return
	if not _interpreter_arguments_valid(name, args):
		_reject_instruction()
		return
	match name:
		"TalkB":
			_queue_talk_b(args)
			await _do_talk_b()
		"TalkA":
			_talk_a(args)
		"SetTalkB":
			_queue_talk_b(args)
		"DoTalkB":
			await _do_talk_b()
		"MenuTalk":
			await _menu_talk(args)
		"SysTalk":
			await _sys_talk(args)
		"BlackTalk":
			await _black_talk(args)
		"SetWalk":
			var walker = _script_entity(_arg(args, 0, -2))
			if walker != null:
				walker.walk_to(float(_arg(args, 1, 0)), float(_arg(args, 2, 0)))
		"WaitWalk":
			await _wait_walk(args)
		"StopWalk":
			var stopper = _script_entity(_arg(args, 0, -2))
			if stopper != null:
				stopper.stop_walk()
		"SetPos":
			var poser = _entity(_arg(args, 0, -2))
			if poser != null:
				var px := float(_arg(args, 1, -1))
				var py := float(_arg(args, 2, -1))
				if px < 0.0:
					px = poser.position.x
				if py < 0.0:
					py = poser.position.y
				var pdir := _arg(args, 3, 0)
				if map != null:
					map.set_entity_position(poser.entity_id, px, py, pdir)
				else:
					poser.set_pos(px, py, pdir)
		"Enable":
			if map != null:
				map.enable_entity(_resolve_entity_id(_arg(args, 0, -2)))
		"Disable":
			if map != null:
				map.disable_entity(_resolve_entity_id(_arg(args, 0, -2)))
		"SetEnabled":
			if map != null:
				map.set_entity_enabled_state(_resolve_entity_id(_arg(args, 0, -2)), _arg(args, 1, 1) != 0)
		"SetVisible":
			if map != null:
				map.set_entity_visible_state(_resolve_entity_id(_arg(args, 0, -2)), _arg(args, 1, 1) != 0)
		"SetAni":
			var animated = _entity(_arg(args, 0, -2))
			if animated != null:
				# 缺省值必须是 -1（原版 sub_40C1A4 对 <0 的参数一律跳过）：
				# 用 0 会把帧起点/终点/停末帧/循环位全部写死，开场三仙就停在首帧。
				animated.set_ani(_arg(args, 1, -1), _arg(args, 2, -1), _arg(args, 3, -1), _arg(args, 4, -1), _arg(args, 5, -1), _arg(args, 6, -1))
		"SetChaPic":
			var pictured = _entity(_arg(args, 0, -2))
			if pictured != null:
				var pic_block := _arg(args, 1, 0)
				pictured.set_cha_pic(pic_block)
				# 原版 sub_40D0CC 写的是实体表 d51（TKMat 运行时字段），会随存档 Frame1
				# 保留下来；重制版不维护 TKMat 运行时态，改用 override 持久化。
				# 关键：化妆事件 SetChaPic(0,1) 之后主角才是 Cha 1，此前一直是 Cha 147。
				if pic_block >= 0:
					GameState.set_entity_state(pictured.entity_id, "cha_pic", pic_block)
		"SetWeather":
			if map != null and map.has_method("set_weather"):
				map.set_weather(_arg(args, 0, 0), _arg(args, 1, 0) != 0)
		"SetTick":
			var ticker = _entity(_arg(args, 0, -2))
			if ticker != null:
				ticker.set_tick(_arg(args, 1, 1))
		"SetShadow":
			var shadowed = _entity(_arg(args, 0, -2))
			if shadowed != null:
				shadowed.set_shadow(_arg(args, 1, 0))
		"SetWait":
			await _set_wait(args)
		"PlaySound":
			Audio.play_sfx(_arg(args, 0))
		"StopSound":
			Audio.stop_sfx(_arg(args, 0))
		"PlayMusic":
			var music_id := _arg(args, 0, -1)
			var loop := _arg(args, 1, 1) != 0
			if music_id < 0:
				Audio.stop_bgm()
			else:
				Audio.play_bgm(music_id, loop)
			if loop and GameState.current_scene >= 0:
				GameState.set_scene_music(GameState.current_scene, music_id)
		"SetMusic":
			var scene_id := _arg(args, 0, -1)
			var scene_music := _arg(args, 1, -1)
			if scene_id >= 0:
				GameState.set_scene_music(scene_id, scene_music)
				if scene_id == GameState.current_scene and scene_music < 0:
					Audio.stop_bgm()
		"FadeOut":
			await _fade(args, true)
		"FadeIn":
			await _fade(args, false)
		"ChangeScene":
			_lock_input()
			if map != null:
				map.request_scene_change(_arg(args, 0), _arg(args, 1), _arg(args, 2),
					_arg(args, 3), -1, -1, owner_entity_id)
		"SetFlag":
			GameState.set_flag(_arg(args, 0), _arg(args, 1))
		"AddFlag":
			GameState.add_flag(_arg(args, 0), _arg(args, 1, 1))
		"SetFlagVar":
			GameState.set_flag(_arg(args, 0), GameState.get_var(_arg(args, 1)))
		"AddFlagVar":
			GameState.add_flag(_arg(args, 0), GameState.get_var(_arg(args, 1)))
		"SetVar":
			GameState.set_var(_arg(args, 0), _arg(args, 1))
		"SetSwitch":
			GameState.set_switch(_arg(args, 0), _arg(args, 1))
		"Random":
			GameState.set_var(_arg(args, 0), GameState.rng.range_int(_arg(args, 1), _arg(args, 2)))
		"GetItem":
			var item_id := _arg(args, 0)
			var count := _arg(args, 1, 1)
			# 原版 sub_40CE30 先加减背包数量，无库存且 qty == -1 才回退到队伍卸装。
			GameState.grant_item(item_id, count)
			# 第三个参数 show_msg 恒为 1（opcode 40 只传两个参数），
			# 所以只在真正获得时弹提示：金钱走模板 9、物品走模板 10。
			if count > 0 and float_text != null and float_text.has_method("push"):
				float_text.push(9 if item_id == 10000 else 10)
		"AddTeamJP":
			# 重制版专用（GameData.SCRIPT_PATCHES 注入）：全队技点 +N。
			GameState.grant_team_jp(_arg(args, 0, 0))
		"Attribute":
			GameState.apply_attribute(_arg(args, 0, -1), _arg(args, 1), _arg(args, 2))
		"TeamMember":
			_change_team_member(_arg(args, 0), _arg(args, 1, 1))
		"Note":
			GameState.notes[_arg(args, 0)] = _arg(args, 1)
		"SetNowDef":
			_set_now_def(args)
		"SetBlock":
			if map != null and map.has_method("set_entity_block"):
				map.set_entity_block(_resolve_entity_id(_arg(args, 0, -2)), _arg(args, 1, 1) != 0)
		"PlayerAct":
			GameState.player_act = _arg(args, 0, 1) != 0
			if map != null:
				map.player_act = GameState.player_act
		"SetPlayer":
			if map != null and map.has_method("set_player_entity"):
				map.set_player_entity(_arg(args, 0))
		"SetCamera":
			if map != null and map.has_method("set_camera_target"):
				map.set_camera_target(_arg(args, 0))
		"SetView":
			if map != null and map.has_method("set_camera_position"):
				map.set_camera_position(float(_arg(args, 0)), float(_arg(args, 1)))
		"SlideTo":
			_lock_input()
			if map != null and map.has_method("slide_camera"):
				await map.slide_camera(float(_arg(args, 0)), float(_arg(args, 1)), _arg(args, 2, 30))
		"ShowMenu":
			await _show_menu(args)
		"BuyMenu":
			await _buy_menu(args)
		"Redraw":
			await _redraw(_arg(args, 0, 1))
		"End":
			var raw_mode := ((_arg(args, 0) + 32768) & 0xffff) - 32768
			var decoded := _decode_end_mode(raw_mode)
			# 40EF16错误出口不恢复d42/d43，也不改变链阶段。
			if decoded < 0 or decoded > 6:
				invalid_end = true
				dispatch_result = -1
				_ended = true
				return
			end_mode = decoded
			# 原版 LABEL_16：无论结束模式为何，先从 d43 恢复 d42，
			# 再清空 saved_PC。A 链通常恢复到 -1；B/C 链则返回
			# 启动交互链前保存的 A/B 上下文。
			_restore_saved_pc()
			# 40EF81在阶段更新和PC恢复后检查原WORD的符号。
			dispatch_result = -1 if raw_mode < 0 else 0
			_ended = true
		"TheEnd":
			dispatch_result = -1
			preserve_dispatch_context = true
			var ending_id := _arg(args, 0, 0)
			GameState.begin_ending(ending_id)
			await _show_ending(ending_id)
		"SetHint":
			var hinted = _entity(_arg(args, 0, -2))
			if hinted != null and hinted.has_method("set_hint"):
				hinted.set_hint(_arg(args, 1, 0), _arg(args, 2, 0) != 0)
		"SetScene":
			var scened = _entity(_arg(args, 0, -2))
			if scened != null:
				GameState.set_entity_state(scened.entity_id, "scene", _arg(args, 1, -1))
		"Switch":
			var switcher = _entity(_arg(args, 0, -2))
			if switcher != null and switcher.has_method("set_walk_mode"):
				switcher.set_walk_mode(_arg(args, 1, 0))
		"SetCursor":
			# 原版 sub_411BA4：装载 Cur.JVG 光标并切换显隐；脚本里与 PlayerAct 成对出现
			if map != null and map.has_method("set_walk_cursor"):
				map.set_walk_cursor(_arg(args, 0, 0), _arg(args, 1, 0), _arg(args, 2, 0) != 0)
		"Fix":
			pass
		"Nop":
			# 原版 opcode 15「保存 PC 并出让」：脚本交还控制权、下一 tick 继续。
			# Black 开场三仙的闪烁（SetVisible/Nop/SetVisible…）就靠它逐帧生效。
			_yield_to_next_pc()
			await _await_script_dispatch(_script_dispatch_revision(owner_entity_id))
		_:
			if not _unknown_commands.has(name):
				_unknown_commands[name] = true
				print_verbose("ScriptVM: unsupported command ", name)
			_reject_instruction()

func _run_war(args: Array) -> bool:
	var battle_id := _arg(args, 0, -1)
	if battle_id < 0:
		return true
	if battle_ui == null or not battle_ui.has_method("open"):
		print("[war] no battle ui, auto win battle ", battle_id)
		return true
	_lock_input()
	var result: int = await battle_ui.open(battle_id)
	if _aborted:
		return false
	_unlock_input()
	print("[war] battle ", battle_id, " result=", result)
	# WarData flags bit 2 表示原版允许战败：输了跳过胜利段，有 Else 走 Else，
	# 没有 Else 就接着执行 War 块后的指令（如豆兵练功 War(9)–War(13)）。
	# 只有不允许战败的战斗，输了才结束游戏。
	if result == 0 and not _battle_permits_defeat(battle_id) \
			and map != null and map.has_method("request_game_over"):
		_ended = true
		map.request_game_over()
	return result == 1

const WAR_FLAG_PERMITS_DEFEAT := 2

static func _battle_permits_defeat(battle_id: int) -> bool:
	return (int(GameData.battle(battle_id).get("flags", 0)) & WAR_FLAG_PERMITS_DEFEAT) != 0

func _run_minigame(args: Array) -> int:
	var game_type := _arg(args, 0, 0)
	if minigame_ui == null or not minigame_ui.has_method("open"):
		print("[minigame] no minigame ui, auto pass type ", game_type)
		GameState.results[23] = 1
		return 1
	_lock_input()
	var score: int = await minigame_ui.open(game_type)
	_unlock_input()
	GameState.results[23] = score
	print("[minigame] type ", game_type, " score=", score)
	return score

func _show_ending(ending_id: int) -> void:
	_ended = true
	print("[ending] start id=", ending_id)
	if ending_ui == null or not ending_ui.has_method("show_ending"):
		print("[ending] no ending ui, id=", ending_id)
		return
	await ending_ui.show_ending(ending_id)
	print("[ending] finished id=", ending_id)

func _interpreter_arguments_valid(name: String, args: Array) -> bool:
	# 40EBD4 rejects these operands before any state change or PC advance.
	match name:
		"SetVar":
			return _arg(args, 0) >= 0 and _arg(args, 0) < 250
		"Random":
			return _arg(args, 0) >= 0 and _arg(args, 0) < 256 \
				and _arg(args, 2) > _arg(args, 1)
		"SetFlagVar", "AddFlagVar":
			return _arg(args, 1) >= 0 and _arg(args, 1) < 256
		"SetSwitch":
			return _arg(args, 0) >= 0 and _arg(args, 0) < 32
		"CheckResult":
			return _arg(args, 0) >= 0 and _arg(args, 0) < 24
	return true

func _reject_instruction() -> void:
	dispatch_result = -1
	preserve_dispatch_context = true
	_ended = true

func _eval_condition(name: String, args: Array) -> bool:
	if not _interpreter_arguments_valid(name, args):
		_reject_instruction()
		return false
	match name:
		"CheckFlag":
			return GameState.check_flag(_arg(args, 0), _arg(args, 1), _arg(args, 2))
		"CheckItem":
			return GameState.check_item(_arg(args, 0), _arg(args, 1), _arg(args, 2))
		"CheckMember":
			# 原版 sub_40E88C(char, offset, value, cmp)；offset=0 表示等级。
			return GameState.check_member(_arg(args, 0), _arg(args, 1), _arg(args, 2), _arg(args, 3))
		"CheckTeam":
			return GameState.check_team(_arg(args, 0), _arg(args, 1), _arg(args, 2))
		"CheckResult":
			return int(GameState.results.get(_arg(args, 0), 0)) == _arg(args, 1)
		"CheckSwitch":
			return GameState.get_switch(_arg(args, 0)) == _arg(args, 1)
		"CheckVar":
			return GameState.get_var(_arg(args, 0)) == _arg(args, 1)
		"CheckMoney":
			return GameState.money >= _arg(args, 0)
		"War":
			# 原版 40EB10：War 只作语句执行（清寄存器后进战斗），条件分支里不该出现。
			# 数据中若误用，按"未打赢"处理而不是自动获胜。
			if not _unknown_conditions.has("War"):
				_unknown_conditions["War"] = true
				print_verbose("ScriptVM: War used as condition")
			return false
		_:
			if not _unknown_conditions.has(name):
				_unknown_conditions[name] = true
				print_verbose("ScriptVM: unsupported condition ", name)
			_reject_instruction()
			return false

func _talk_a(args: Array) -> void:
	# 40EBD4 opcode 0x22 只入队并 PC+6；不进入 40AEF4 的确认循环。
	if args.size() < 2 or map == null:
		return
	var speaker := _script_entity(_arg(args, 0, -2))
	if speaker != null and map.has_method("show_speech_bubble"):
		map.show_speech_bubble(speaker, _arg(args, 1), _arg(args, 2, 1),
			_arg(args, 3, -1), _arg(args, 4, 0))

func _queue_talk_b(args: Array) -> void:
	if args.size() < 2 or map == null or not map.has_method("show_talk_bubble"):
		return
	var speaker := _script_entity(_arg(args, 0, -2))
	if speaker != null:
		map.show_talk_bubble(speaker, _arg(args, 1), _arg(args, 2, 1),
			_arg(args, 3, -1))

func talk_b_pool_count() -> int:
	return map.speech_bubbles.talk_b_count() if map != null \
		and map.get("speech_bubbles") != null else 0

func _do_talk_b() -> void:
	var bubble_layer: MapSpeechBubbles = map.get("speech_bubbles") \
		if map != null and map.get("speech_bubbles") != null else null
	if bubble_layer == null or bubble_layer.talk_b_count() == 0:
		return
	_lock_input()
	_waiting_for_talk_b = true
	await bubble_layer.wait_for_talk_b()
	_waiting_for_talk_b = false
	# 40AEF4 只在确认循环内接管输入；后续 SetWait/WaitWalk 不继承模态锁。
	_unlock_input()
	if _aborted:
		return

func is_waiting_for_talk_b() -> bool:
	return _waiting_for_talk_b

func _menu_talk(args: Array) -> void:
	var text_id := _arg(args, 0)
	var result_slot := _arg(args, 1, 0)
	var text := GameData.display_text(text_id)
	_lock_input()
	if dialogue == null:
		GameState.results[result_slot] = 0
		_unlock_input()
		return
	var options := _parse_menu_options(text)
	var question := _menu_question(text)
	if dialogue.has_method("show_choice"):
		_waiting_for_menu_talk_refresh = true
		_menu_result = await dialogue.show_choice(question, options)
	else:
		_waiting_for_menu_talk_refresh = true
		dialogue.show_line("", text)
		await dialogue.advanced
		_menu_result = 0
	_waiting_for_menu_talk_refresh = false
	if _aborted:
		return
	if _menu_result < 0:
		_menu_result = 0
	GameState.results[result_slot] = _menu_result

func is_waiting_for_menu_talk_refresh() -> bool:
	return _waiting_for_menu_talk_refresh

func _menu_question(text: String) -> String:
	var lines: Array = []
	var regex := RegEx.new()
	regex.compile("^\\s*[1-9]\\s*[．.、]\\s*(.*)$")
	for line in text.split("\n"):
		if regex.search(line) == null:
			lines.append(line)
	return "\n".join(lines).strip_edges()

func _show_menu(args: Array) -> void:
	var menu_type := _arg(args, 0, 0)
	if menu_type == 0 and dialogue != null and dialogue.has_method("show_name_input"):
		_lock_input()
		var entered: String = await dialogue.show_name_input(GameState.player_name)
		if not _aborted:
			GameState.player_name = entered

func _buy_menu(args: Array) -> void:
	if shop_ui == null or not shop_ui.has_method("open"):
		return
	_lock_input()
	await shop_ui.open(_arg(args, 0, 0), _arg(args, 1, 0), _arg(args, 2, 0))
	_unlock_input()

func _change_team_member(character_id: int, operation: int) -> void:
	if character_id < 0:
		return
	if operation == 1:
		if not GameState.add_team_member(character_id):
			return
		_hide_linked_entity(character_id)
		return
	if character_id == 0:
		var members: Array = GameState.party.duplicate()
		for member_id in members:
			if int(member_id) == 0:
				continue
			GameState.remove_team_member(int(member_id))
			_restore_linked_entity(int(member_id))
	else:
		GameState.remove_team_member(character_id)
		_restore_linked_entity(character_id)

func _hide_linked_entity(character_id: int) -> void:
	var linked := int(GameData.warpc(character_id).get("entity_link", 0))
	if linked > 0 and map != null and map.has_method("disable_entity"):
		map.disable_entity(linked)

func _restore_linked_entity(character_id: int) -> void:
	var linked := int(GameData.warpc(character_id).get("entity_link", 0))
	if linked > 0 and map != null and map.has_method("restore_entity_at_origin"):
		map.restore_entity_at_origin(linked)

func _parse_menu_options(text: String) -> Array:
	var options: Array = []
	var regex := RegEx.new()
	regex.compile("^\\s*[1-9]\\s*[．.、]\\s*(.*)$")
	for line in text.split("\n"):
		var match := regex.search(line)
		if match != null:
			options.append(match.get_string(1).strip_edges())
	if options.is_empty():
		options = ["确定", "取消"]
	return options

func _sys_talk(args: Array) -> void:
	# 原版 opcode 5：sub_40B1B4(text, color, timer, blink, centered, update) —— 压入浮动队列，不阻塞。
	var text_id := _arg(args, 0)
	if float_text != null and float_text.has_method("push"):
		float_text.push(text_id, _arg(args, 1, 17), _arg(args, 2, 40),
			_arg(args, 4, 1) != 0, _arg(args, 3, 0) != 0)
		return
	_lock_input()
	if dialogue == null:
		_unlock_input()
		return
	dialogue.show_line("", GameData.display_text(text_id))
	await dialogue.advanced

func _black_talk(args: Array) -> void:
	var text_id := _arg(args, 0)
	_lock_input()
	if dialogue == null:
		_unlock_input()
		return
	await dialogue.show_center(GameData.display_text(text_id), 2.4)

func _speaker_for(speaker_id: int) -> String:
	if speaker_id == -1:
		return ""
	if speaker_id == -2:
		return GameData.speaker_name(owner_entity_id)
	return GameData.speaker_name(speaker_id)

## 原版没有「脚本等待即锁玩家」这回事：玩家能否行动只由 PlayerAct 写 dword_755B60
## 决定（sub_412390 每帧检查）。SetWalk/WaitWalk/SetWait 只是设置目标与让出 PC，
## 主角之外的环境脚本（如「南华在房中走路」）会在 Amax 内反复重跑；
## 若在这里全局锁输入，玩家会被永久锁死（实测：换装后按方向键也动不了）。
func _wait_walk(args: Array) -> void:
	var target_arg := _arg(args, 0, -2)
	var flag := _arg(args, 1, 0)
	var retry_pc := script_pc
	var yielded := false
	# 40EBD4 在 flag=0 时把当前命令 PC 留在原地，下一次实体逻辑拍重试；
	# 40BCC0 的范围/类型错误也返回0，不能继续执行后续命令。
	while not _aborted:
		var target: EntityRoot = _script_entity(target_arg) \
			if target_arg >= -2 and target_arg <= 5999 else null
		var valid_target := is_instance_valid(target) \
			and target.entity_type == EntityRecord.TYPE_CHARACTER \
			and target.record != null
		if not valid_target:
			_set_script_pc(retry_pc)
			_yielded_command = true
			yielded = true
			var revision := _script_dispatch_revision(owner_entity_id)
			dispatch_returned.emit()
			await _await_script_dispatch(revision)
			continue
		# 409B30 updates/draws once even when idle. Only later busy passes
		# claim 4E7CD0. A target repaired after an invalid dispatch uses it too.
		if flag != 0 and is_instance_valid(map) \
				and map.has_method("begin_script_redraw"):
			map.begin_script_redraw(self)
			while not _aborted and is_instance_valid(target):
				map.script_redraw_tick(self)
				await _redraw_frame()
				if _aborted or not is_instance_valid(target) or not target.record.busy:
					break
				while not _aborted and not map.claim_logic_frame():
					await get_tree().process_frame
			if is_instance_valid(map):
				map.end_script_redraw(self)
			if yielded and not _aborted:
				_set_script_pc(_active_next_pc)
			return
		if not target.record.busy:
			if yielded:
				_set_script_pc(_active_next_pc)
			return
		if not yielded:
			_set_script_pc(retry_pc)
			_yielded_command = true
			yielded = true
		dispatch_returned.emit()
		if flag != 0 and target.moving:
			# Tool hosts without MapScene have no synchronous world loop.
			await target.walk_finished
			continue
		if flag == 0 and target.moving and target.entity_id == owner_entity_id:
			await target.walk_finished
		var revision := _script_dispatch_revision(owner_entity_id)
		await _await_script_dispatch(revision)

func _set_wait(args: Array) -> void:
	var minimum := _arg(args, 1, 0)
	var maximum := _arg(args, 2, minimum)
	var ticks := minimum
	if maximum > minimum:
		ticks = GameState.rng.range_int(minimum, maximum)
	var raw_target := _arg(args, 0, -2)
	var target_id := _resolve_script_entity_id(raw_target)
	var waits_for_current_entity := raw_target == -2 or raw_target == owner_entity_id
	var revision := _script_dispatch_revision(owner_entity_id) if waits_for_current_entity else -1
	if map != null and map.has_method("set_script_wait"):
		map.set_script_wait(target_id, ticks)
	if waits_for_current_entity:
		_yield_to_next_pc()
		await _wait_for_entity_ticks(target_id, ticks)
		await _await_script_dispatch(revision)

func _script_dispatch_revision(entity_id: int) -> int:
	if map != null and map.has_method("script_dispatch_revision"):
		return int(map.script_dispatch_revision(entity_id))
	return -1

func _await_script_dispatch(after_revision: int) -> void:
	if map != null and is_instance_valid(map) \
			and map.has_method("wait_for_script_dispatch") and after_revision >= 0:
		await map.wait_for_script_dispatch(owner_entity_id, after_revision, self)
	elif is_inside_tree():
		await get_tree().process_frame
	# A new 40EBD4 dispatch starts with no failed-condition marker.
	_branch_marker = 0

func _resolve_script_entity_id(id: int) -> int:
	if id == -2:
		return owner_entity_id
	if id == -1:
		if map != null:
			var controlled = map.get("player")
			if controlled != null and is_instance_valid(controlled):
				return int(controlled.entity_id)
		return int(GameState.controlled_entity)
	return id

func _script_entity(id: int) -> EntityRoot:
	if map == null:
		return null
	var entities = map.get("entities")
	if entities is Dictionary:
		return entities.get(_resolve_script_entity_id(id))
	return null

func _redraw(frames: int) -> void:
	# 40C6EC always updates once, then paces subsequent passes at 60ms.
	# It does not assign d3/d5; nested entity ticks can advance those counters.
	# 40EBD4 advances the current PC only after this command returns.
	if _aborted or not is_inside_tree():
		return
	var redraw_map = map if is_instance_valid(map) \
		and map.has_method("begin_script_redraw") else null
	if redraw_map != null:
		redraw_map.begin_script_redraw(self)
	var next_frame_at := Time.get_ticks_msec()
	for _frame in range(maxi(1, frames)):
		if is_instance_valid(redraw_map) and _frame > 0:
			while not _aborted and not redraw_map.claim_logic_frame():
				await get_tree().process_frame
		elif redraw_map == null:
			while not _aborted and Time.get_ticks_msec() < next_frame_at:
				await get_tree().process_frame
		if _aborted:
			break
		next_frame_at = Time.get_ticks_msec() + REDRAW_FRAME_MSEC
		if is_instance_valid(redraw_map):
			redraw_map.script_redraw_tick(self)
		await _redraw_frame()
	if is_instance_valid(redraw_map):
		redraw_map.end_script_redraw(self)

func _redraw_frame() -> void:
	# process_frame precedes _process and rendering. Cross a complete update
	# before continuing; a pre-process yield alone can skip the actual draw.
	if _aborted or not is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		if not _aborted:
			await get_tree().process_frame
		return
	var drawn := {"ready": false}
	var mark_drawn := func() -> void: drawn.ready = true
	RenderingServer.frame_post_draw.connect(mark_drawn, CONNECT_ONE_SHOT)
	var started := Time.get_ticks_msec()
	# A hidden/occluded window may never draw. Still cross an update, then
	# bound presentation waiting by one original logic interval.
	await get_tree().process_frame
	await get_tree().process_frame
	while not _aborted and not drawn.ready \
			and Time.get_ticks_msec() - started < REDRAW_FRAME_MSEC:
		await get_tree().process_frame
	if RenderingServer.frame_post_draw.is_connected(mark_drawn):
		RenderingServer.frame_post_draw.disconnect(mark_drawn)

func _wait_for_entity_ticks(target_id: int, ticks: int) -> void:
	if ticks <= 0:
		return
	if map != null and map.has_method("script_wait_remaining"):
		# 原版完成条件是实体 d[3] 被 sub_409618 按逻辑拍递减到 0，
		# 不是经过多少渲染秒数。这样输入锁或模态期间逻辑拍暂停时，
		# 脚本等待也不会追赶。
		while not _aborted:
			if int(map.script_wait_remaining(target_id)) <= 0:
				return
			await get_tree().process_frame
		return
	# 仅保留无 MapScene 宿主时的单元测试/工具脚本回退路径。
	var remaining := maxf(0.0, float(ticks) * TICK_SECONDS)
	while remaining > 0.0 and not _aborted:
		await get_tree().process_frame
		remaining -= get_process_delta_time()

func _yield_to_next_pc() -> void:
	## 原版等待类命令在返回主循环前保存“下一条命令”的 WORD PC。
	_yielded_command = true
	_set_script_pc(_active_next_pc)
	dispatch_returned.emit()

func _restore_saved_pc() -> void:
	var restored_pc := script_saved_pc
	script_pc = restored_pc
	script_saved_pc = -1
	if map != null and map.has_method("set_script_pc"):
		map.set_script_pc(owner_entity_id, script_pc, script_saved_pc)

func _set_script_pc(value: int) -> void:
	script_pc = value
	if map != null and map.has_method("set_script_pc"):
		map.set_script_pc(owner_entity_id, value)

func _set_script_saved_pc(value: int) -> void:
	script_saved_pc = value
	if map != null and map.has_method("set_script_pc"):
		map.set_script_pc(owner_entity_id, script_pc, value)

func is_aborted() -> bool:
	return _aborted

func _fade(args: Array, out: bool) -> void:
	var color := Color8(_arg(args, 0, 0), _arg(args, 1, 0), _arg(args, 2, 0))
	var duration := maxf(0.01, float(_arg(args, 3, 200)) / 1000.0)
	_lock_input()
	if fader == null:
		_unlock_input()
		return
	if out:
		await fader.fade_out(color, duration)
	else:
		await fader.fade_in(color, duration)

func _entity(id: int):
	var target := _resolve_entity_id(id)
	if map == null:
		return null
	return map.entities.get(target)

func _resolve_entity_id(id: int) -> int:
	if id == -2:
		return owner_entity_id
	if id == -1:
		return 0
	return id

func _lock_input() -> void:
	if _locked:
		return
	_locked = true
	if map != null:
		map.lock_input(self)

func _unlock_input() -> void:
	if not _locked:
		return
	_locked = false
	if map != null and is_instance_valid(map):
		map.unlock_input(self)

func _arg(args: Array, index: int, fallback: int = 0) -> int:
	if index < 0 or index >= args.size():
		return fallback
	var value = args[index]
	if typeof(value) == TYPE_INT:
		return int(value)
	var text := String(value)
	if text.is_valid_int():
		return int(text)
	return fallback

## 原版 End 参数在 TKD 文本层允许用负数书写 16 位无符号值。
## 0xFFFF..0xFFFA 对应模式 1..6；End(0) 保持 0。
## 链阶段模式和执行器返回码分开传给MapScene。
func _decode_end_mode(raw_mode: int) -> int:
	if raw_mode >= -6 and raw_mode <= -1:
		return -raw_mode
	return raw_mode

func _set_now_def(args: Array) -> void:
	var target_id := _arg(args, 0, -2)
	if target_id == -2:
		target_id = owner_entity_id
	elif target_id < 0:
		target_id = 0
	var chain := clampi(_arg(args, 1, 1) - 1, 0, 2)
	var stage := _arg(args, 2, 0)
	var max_stage := GameData.entity_max_stage(target_id, chain)
	# 原版 sub_40B520 不是钳位，而是写入后按 max_A/B/C 做环绕：
	# cur > max 时直接归零；max==0 的链也必须落到 0。
	# 这影响动态门/剧情脚本把阶段切到“结束态”的语义。
	if stage < 0 or max_stage <= 0 or stage > max_stage:
		stage = 0
	GameState.set_entity_stage(target_id, chain, stage)
