## 东升驾校科目二考核插件（DrivingSchoolPlugin）
##
## 非 Autoload；通过 setup(player_ref) 挂载考场标线、张教练触发器、科目二控制器与极简 HUD。
## 状态仅持久化于 GameState.modules["driving_school"]；通过考试时同步解锁 GameState.vehicle_unlocked。
class_name DrivingSchoolPlugin
extends Node3D

const CONFIG_PATH := "res://data/driving_school.json"
const MODULE_KEY := "driving_school"
const FEATURE_ID := "driving_school_exam"

signal module_state_changed(state: Dictionary)

var current_era: String = "2026"
var exam_passed: bool = false
var best_score: int = 0
var attempts: int = 0
var story_c_stage: int = 0
var story_c_completed: bool = false

var _player: CharacterBody3D = null
var _config: Dictionary = {}
var _story_steps: Array = []
var _story_title: String = "《东升驾校的“科二战神”》"
var _controller: Subject2ExamController = null
var _coach_trigger: CoachExamTrigger = null
var _hud: DrivingSchoolHud = null
var _markers_root: Node3D = null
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

	_controller = Subject2ExamController.new()
	_controller.name = "Subject2ExamController"
	_controller.configure_from_dict(_config)
	_controller.exam_started.connect(_on_exam_started)
	_controller.exam_finished.connect(_on_exam_finished)
	add_child(_controller)

	_build_ground_bay_lines()

	var coach_raw: Variant = _config.get("coach_trigger_pos", {"x": -111.5, "y": 0.08, "z": -232.0})
	var coach_pos := Vector3(-111.5, 0.08, -232.0)
	if coach_raw is Dictionary:
		var cd: Dictionary = coach_raw as Dictionary
		coach_pos = Vector3(float(cd.get("x", -111.5)), float(cd.get("y", 0.08)), float(cd.get("z", -232.0)))

	_coach_trigger = CoachExamTrigger.new()
	_coach_trigger.name = "CoachExamTrigger"
	_coach_trigger.setup(self, coach_pos)
	add_child(_coach_trigger)

	_hud = DrivingSchoolHud.new()
	_hud.name = "DrivingSchoolHud"
	add_child(_hud)
	_hud.bind_controller(_controller)
	_hud.retry_requested.connect(start_exam)
	_hud.close_requested.connect(cancel_exam)
	_hud.story_next_requested.connect(func() -> void:
		advance_story_c()
	)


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
	var raw_story: Variant = _config.get("story_c", {})
	if raw_story is Dictionary:
		var sd: Dictionary = raw_story as Dictionary
		_story_title = str(sd.get("title", _story_title))
		var raw_steps: Variant = sd.get("steps", [])
		_story_steps = (raw_steps as Array).duplicate(true) if raw_steps is Array else []
	if _controller != null:
		_controller.configure_from_dict(_config)
	return true


func _load_from_module() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	if saved.is_empty():
		return
	exam_passed = bool(saved.get("exam_passed", false))
	best_score = clampi(int(saved.get("best_score", 0)), 0, 100)
	attempts = maxi(0, int(saved.get("attempts", 0)))
	story_c_stage = maxi(0, int(saved.get("story_c_stage", 0)))
	story_c_completed = bool(saved.get("story_c_completed", false))


func _save_to_module() -> void:
	var payload: Dictionary = {
		"exam_passed": exam_passed,
		"best_score": best_score,
		"attempts": attempts,
		"story_c_stage": story_c_stage,
		"story_c_completed": story_c_completed,
	}
	if GameState != null and GameState.has_method("set_module"):
		GameState.set_module(MODULE_KEY, payload, true)
	module_state_changed.emit(payload)


func get_module_state() -> Dictionary:
	return {
		"exam_passed": exam_passed,
		"best_score": best_score,
		"attempts": attempts,
		"story_c_stage": story_c_stage,
		"story_c_completed": story_c_completed,
	}


func start_exam() -> bool:
	if _controller == null:
		return false
	return _controller.start_exam()


func cancel_exam() -> void:
	if _controller != null:
		_controller.cancel_exam()


func open_coach_interaction() -> void:
	if _controller != null and _controller.is_active:
		cancel_exam()
		return
	advance_story_c()
	if not exam_passed or story_c_completed:
		start_exam()


func advance_story_c() -> Dictionary:
	if _story_steps.is_empty():
		return {}
	var idx: int = clampi(story_c_stage, 0, _story_steps.size() - 1)
	var step: Dictionary = (_story_steps[idx] as Dictionary).duplicate(true)
	if idx < _story_steps.size() - 1:
		story_c_stage = idx + 1
	else:
		story_c_stage = _story_steps.size() - 1
		story_c_completed = true
	_save_to_module()
	if _hud != null:
		var has_next: bool = idx < _story_steps.size() - 1
		_hud.show_story_card(_story_title, str(step.get("speaker", "张教练")), str(step.get("text", "")), has_next)
	return step


func _on_exam_started() -> void:
	attempts += 1
	_save_to_module()


func _on_exam_finished(did_pass: bool, final_score: int, _elapsed: float, _msg: String) -> void:
	if final_score > best_score:
		best_score = final_score
	if did_pass:
		exam_passed = true
		if _story_steps.size() > 0:
			story_c_stage = maxi(story_c_stage, _story_steps.size() - 1)
		story_c_completed = true
		if GameState != null and not GameState.is_combat_session:
			GameState.vehicle_unlocked = true
	_save_to_module()


func _build_ground_bay_lines() -> void:
	if _markers_root != null:
		return
	_markers_root = Node3D.new()
	_markers_root.name = "BayMarkerLines"
	add_child(_markers_root)

	# 独立水泥科目二练车场大坪（脱离支路车道，避免压在公路上）
	var origin_raw: Variant = _config.get("origin", {"x": -122.0, "y": 0.08, "z": -264.0})
	var pad_center := Vector3(-122.0, 0.02, -264.0)
	if origin_raw is Dictionary:
		var od: Dictionary = origin_raw as Dictionary
		pad_center = Vector3(float(od.get("x", -122.0)), 0.02, float(od.get("z", -264.0)))
	var pad := MeshInstance3D.new()
	pad.name = "DrivingPracticePad"
	var pbm := BoxMesh.new()
	pbm.size = Vector3(30.0, 0.08, 30.0)
	pad.mesh = pbm
	pad.position = pad_center
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.46, 0.47, 0.48)
	pmat.roughness = 0.90
	pad.material_override = pmat
	_markers_root.add_child(pad)

	var raw_lines: Variant = _config.get("bay_lines", [])
	if not (raw_lines is Array):
		return
	var line_thickness: float = 0.14
	var line_height: float = 0.03
	for raw in raw_lines:
		if not (raw is Dictionary):
			continue
		var ld: Dictionary = raw as Dictionary
		var cx: float = float(ld.get("x", -120.0))
		var cz: float = float(ld.get("z", -236.0))
		var w: float = float(ld.get("w", 3.2))
		var l: float = float(ld.get("l", 6.0))
		var color_name: String = str(ld.get("color", "white"))
		var col: Color = Color(0.96, 0.84, 0.24, 0.92) if color_name == "yellow" else Color(0.94, 0.95, 0.96, 0.92)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.85

		_add_strip(_markers_root, Vector3(cx, 0.095, cz - l * 0.5), Vector3(w, line_height, line_thickness), mat)
		_add_strip(_markers_root, Vector3(cx, 0.095, cz + l * 0.5), Vector3(w, line_height, line_thickness), mat)
		_add_strip(_markers_root, Vector3(cx - w * 0.5, 0.095, cz), Vector3(line_thickness, line_height, l), mat)
		_add_strip(_markers_root, Vector3(cx + w * 0.5, 0.095, cz), Vector3(line_thickness, line_height, l), mat)


func _add_strip(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)


func set_era(era: String) -> void:
	_on_era_changed(era)


func _on_era_changed(new_era: String) -> void:
	current_era = new_era
	var meta: Dictionary = FeatureFlags.get_feature_meta(FEATURE_ID) if FeatureFlags != null else {}
	var active: bool = FeatureFlags.is_enabled(FEATURE_ID, current_era) if not meta.is_empty() else true
	visible = active


func get_exam_controller() -> Subject2ExamController:
	return _controller


func get_hud() -> DrivingSchoolHud:
	return _hud


func get_coach_trigger() -> CoachExamTrigger:
	return _coach_trigger


func get_config() -> Dictionary:
	return _config.duplicate(true)
