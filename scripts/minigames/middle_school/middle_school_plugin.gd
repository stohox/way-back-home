## 张塝中学乒乓球与 Story B《张塝中学的未寄信》插件（MiddleSchoolPlugin）
##
## 非 Autoload；通过 setup(player_ref) 挂载水泥乒乓球台、教室/荣誉榜/桥头晚霞触发器、
## PingpongMinigame 与 MiddleSchoolHud。状态仅持久化于 GameState.modules["middle_school"]。
class_name MiddleSchoolPlugin
extends Node3D

const CONFIG_PATH := "res://data/middle_school.json"
const MODULE_KEY := "middle_school"
const FEATURE_ID := "middle_school_campus"

signal module_state_changed(state: Dictionary)
signal story_b_progressed(step_id: String, stage: int, completed: bool)

var current_era: String = "2008"
var best_rally: int = 0
var total_hits: int = 0
var story_b_stage: int = 0
var story_b_completed: bool = false
var note_found_2026: bool = false
var clue_found_2008: bool = false

var _player: CharacterBody3D = null
var _config: Dictionary = {}
var _story_title: String = "《张塝中学的未寄信》"
var _story_steps: Dictionary = {}
var _flashbacks: Array = []
var _flashback_cursor: int = 0
var _pingpong: PingpongMinigame = null
var _hud: MiddleSchoolHud = null
var _setup_done: bool = false


func _ready() -> void:
	if _config.is_empty():
		load_config()
	_load_from_module()
	if EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)


func setup(player_ref: CharacterBody3D = null) -> void:
	if _setup_done:
		return
	_setup_done = true
	if player_ref != null:
		_player = player_ref
	elif is_inside_tree():
		var found: Node = get_tree().get_first_node_in_group("player")
		if found is CharacterBody3D:
			_player = found as CharacterBody3D

	if _config.is_empty():
		load_config()
	_load_from_module()

	_pingpong = PingpongMinigame.new()
	_pingpong.name = "PingpongMinigame"
	var raw_pp: Variant = _config.get("pingpong", {})
	if raw_pp is Dictionary:
		_pingpong.configure(raw_pp as Dictionary)
	_pingpong.set_saved_stats(best_rally, total_hits)
	_pingpong.stats_changed.connect(_on_pingpong_stats_changed)
	_pingpong.rally_ended.connect(_on_pingpong_ended)
	add_child(_pingpong)

	_hud = MiddleSchoolHud.new()
	_hud.name = "MiddleSchoolHud"
	add_child(_hud)
	_hud.bind_pingpong(_pingpong)
	_hud.swing_requested.connect(func() -> void:
		if _pingpong != null:
			_pingpong.swing()
	)
	_hud.pingpong_close_requested.connect(stop_pingpong)

	var pp_pos: Vector3 = _read_vec3("pingpong_table_pos", Vector3(-92.0, 0.08, -462.0))
	var note_pos: Vector3 = _read_vec3("classroom_note_pos_2026", Vector3(-96.0, 0.08, -468.0))
	var clue_pos: Vector3 = _read_vec3("honor_roll_pos_2008", Vector3(-101.0, 0.08, -465.0))
	var sunset_pos: Vector3 = _read_vec3("bridge_sunset_pos", Vector3(-13.2, 1.85, -14.0))

	_build_pingpong_table(pp_pos)

	_spawn_trigger("PingpongTrigger", "pingpong", pp_pos + Vector3(0.0, 0.0, 1.65), "", "水泥乒乓球台")
	_spawn_trigger("ClassroomNoteTrigger2026", "note_2026", note_pos, "2026", "教室课桌缝隙（2026）")
	_spawn_trigger("HonorRollTrigger2008", "clue_2008", clue_pos, "2008", "月考荣誉榜（2008）")
	_spawn_trigger("BridgeSunsetTrigger", "bridge_sunset", sunset_pos, "", "桥头晚霞 · 未寄信")


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	_config = (json.data as Dictionary).duplicate(true)
	var raw_story: Variant = _config.get("story_b", {})
	if raw_story is Dictionary:
		var sd: Dictionary = raw_story as Dictionary
		_story_title = str(sd.get("title", _story_title))
		var raw_steps: Variant = sd.get("steps", {})
		_story_steps = (raw_steps as Dictionary).duplicate(true) if raw_steps is Dictionary else {}
	var raw_fb: Variant = _config.get("flashbacks", [])
	_flashbacks = (raw_fb as Array).duplicate(true) if raw_fb is Array else []
	if _pingpong != null:
		var raw_pp: Variant = _config.get("pingpong", {})
		if raw_pp is Dictionary:
			_pingpong.configure(raw_pp as Dictionary)
	return true


func _read_vec3(key: String, fallback: Vector3) -> Vector3:
	var raw: Variant = _config.get(key, null)
	if raw is Dictionary:
		var d: Dictionary = raw as Dictionary
		return Vector3(float(d.get("x", fallback.x)), float(d.get("y", fallback.y)), float(d.get("z", fallback.z)))
	return fallback


func _spawn_trigger(node_name: String, kind: String, pos: Vector3, era: String, label: String) -> void:
	var trig := SchoolClassroomTrigger.new()
	trig.name = node_name
	trig.setup(self, kind, pos, era, label)
	add_child(trig)


func _build_pingpong_table(pos: Vector3) -> void:
	var table_root := Node3D.new()
	table_root.name = "ConcretePingpongTable"
	table_root.position = pos
	add_child(table_root)

	var slab := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(2.74, 0.09, 1.52)
	slab.mesh = sb
	slab.position = Vector3(0.0, 0.76, 0.0)
	var slab_mat := StandardMaterial3D.new()
	slab_mat.albedo_color = Color(0.24, 0.42, 0.34)
	slab_mat.roughness = 0.88
	slab.material_override = slab_mat
	table_root.add_child(slab)

	var net := MeshInstance3D.new()
	var nb := BoxMesh.new()
	nb.size = Vector3(0.04, 0.16, 1.58)
	net.mesh = nb
	net.position = Vector3(0.0, 0.88, 0.0)
	var net_mat := StandardMaterial3D.new()
	net_mat.albedo_color = Color(0.86, 0.86, 0.84)
	net.material_override = net_mat
	table_root.add_child(net)

	var leg_mat := StandardMaterial3D.new()
	leg_mat.albedo_color = Color(0.62, 0.62, 0.60)
	leg_mat.roughness = 0.92
	var offsets: Array[Vector3] = [Vector3(-0.9, 0.36, 0.0), Vector3(0.9, 0.36, 0.0)]
	for off in offsets:
		var leg := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.18, 0.72, 1.24)
		leg.mesh = lb
		leg.position = off
		leg.material_override = leg_mat
		table_root.add_child(leg)


func _load_from_module() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	if saved.is_empty():
		return
	best_rally = maxi(0, int(saved.get("best_rally", 0)))
	total_hits = maxi(0, int(saved.get("total_hits", 0)))
	story_b_stage = maxi(0, int(saved.get("story_b_stage", 0)))
	story_b_completed = bool(saved.get("story_b_completed", false))
	note_found_2026 = bool(saved.get("note_found_2026", false))
	clue_found_2008 = bool(saved.get("clue_found_2008", false))


func _save_to_module() -> void:
	var payload: Dictionary = {
		"best_rally": best_rally,
		"total_hits": total_hits,
		"story_b_stage": story_b_stage,
		"story_b_completed": story_b_completed,
		"note_found_2026": note_found_2026,
		"clue_found_2008": clue_found_2008,
	}
	if GameState != null and GameState.has_method("set_module"):
		GameState.set_module(MODULE_KEY, payload, true)
	module_state_changed.emit(payload)


func get_module_state() -> Dictionary:
	return {
		"best_rally": best_rally,
		"total_hits": total_hits,
		"story_b_stage": story_b_stage,
		"story_b_completed": story_b_completed,
		"note_found_2026": note_found_2026,
		"clue_found_2008": clue_found_2008,
	}


func start_pingpong() -> void:
	if _pingpong == null:
		return
	if _player != null and is_instance_valid(_player) and "input_locked" in _player:
		_player.set("input_locked", true)
	_pingpong.start_rally()


func stop_pingpong() -> void:
	if _pingpong != null and _pingpong.is_active:
		_pingpong.stop_rally()
	if _hud != null:
		_hud.hide_all()
	if _player != null and is_instance_valid(_player) and "input_locked" in _player:
		_player.set("input_locked", false)


func _unhandled_input(event: InputEvent) -> void:
	if _pingpong == null or not _pingpong.is_active:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_SPACE:
			_pingpong.swing()
		elif ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			stop_pingpong()


func _on_pingpong_stats_changed(new_best: int, new_total_hits: int) -> void:
	best_rally = maxi(best_rally, new_best)
	total_hits = maxi(total_hits, new_total_hits)
	_save_to_module()


func _on_pingpong_ended(_final_rally: int, new_best: int, _grade: String) -> void:
	best_rally = maxi(best_rally, new_best)
	if _pingpong != null:
		total_hits = maxi(total_hits, _pingpong.total_hits)
	_save_to_module()
	if _player != null and is_instance_valid(_player) and "input_locked" in _player:
		_player.set("input_locked", false)


func interact_story_step(step_id: String) -> Dictionary:
	var raw_step: Variant = _story_steps.get(step_id, {})
	if not (raw_step is Dictionary) or (raw_step as Dictionary).is_empty():
		return {"ok": false, "reason": "unknown_step"}
	var step: Dictionary = raw_step as Dictionary
	var progressed: bool = false

	match step_id:
		"note_2026":
			if not note_found_2026:
				note_found_2026 = true
				story_b_stage = maxi(story_b_stage, 1)
				progressed = true
		"clue_2008":
			if not note_found_2026:
				var locked_hint: String = "抽屉锁得很紧——先回 2026 年的教室课桌缝里看看那半张字条吧。"
				if _hud != null:
					_hud.show_story_card(_story_title, "尚未发现前半张信纸", locked_hint, "线索 0/3")
				return {"ok": false, "reason": "requires_note_2026", "stage": story_b_stage}
			if not clue_found_2008:
				clue_found_2008 = true
				story_b_stage = maxi(story_b_stage, 2)
				progressed = true
		"bridge_sunset":
			if not (note_found_2026 and clue_found_2008):
				var locked_msg: String = "晚霞很美，但信纸还没拼齐——先在 2026 教室与 2008 荣誉榜集齐线索。"
				if _hud != null:
					_hud.show_story_card(_story_title, "未寄信尚未集齐", locked_msg, "进度 %d/3" % story_b_stage)
				return {"ok": false, "reason": "requires_prior_clues", "stage": story_b_stage}
			if not story_b_completed:
				story_b_stage = 3
				story_b_completed = true
				progressed = true

	if progressed:
		_save_to_module()
		story_b_progressed.emit(step_id, story_b_stage, story_b_completed)

	if _hud != null:
		_hud.show_story_card(
			"%s · 进度 %d/3" % [_story_title, story_b_stage],
			str(step.get("title", step_id)),
			str(step.get("text", "")),
			str(step.get("hint", ""))
		)

	return {
		"ok": true,
		"step_id": step_id,
		"progressed": progressed,
		"stage": story_b_stage,
		"completed": story_b_completed,
	}


func show_next_flashback() -> Dictionary:
	if _flashbacks.is_empty():
		return {}
	var idx: int = _flashback_cursor % _flashbacks.size()
	_flashback_cursor += 1
	var fb: Dictionary = (_flashbacks[idx] as Dictionary).duplicate(true)
	if _hud != null:
		_hud.show_story_card(
			"张塝中学回忆 · %s" % str(fb.get("era", "")),
			str(fb.get("title", "")),
			str(fb.get("text", "")),
			""
		)
	return fb


func set_era(era: String) -> void:
	_on_era_changed(era)


func _on_era_changed(new_era: String) -> void:
	current_era = new_era
	var meta: Dictionary = FeatureFlags.get_feature_meta(FEATURE_ID) if FeatureFlags != null else {}
	var active: bool = FeatureFlags.is_enabled(FEATURE_ID, current_era) if not meta.is_empty() else true
	visible = active


func get_pingpong() -> PingpongMinigame:
	return _pingpong


func get_hud() -> MiddleSchoolHud:
	return _hud


func get_config() -> Dictionary:
	return _config.duplicate(true)
