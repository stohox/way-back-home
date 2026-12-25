## 东升驾校「科目二考核」纯可控状态机（Subject2ExamController）
##
## 负责三关流程（倒车入库 / 侧方停车 / S 弯）、检查点推进、压线/超时扣分、
## 及实机模式下自动检测 "town_vehicles" 组内被驾驶车辆经过检查点。
class_name Subject2ExamController
extends Node3D

const CONFIG_PATH := "res://data/driving_school.json"

signal exam_started()
signal stage_changed(stage_index: int, stage_name: String, checkpoint_index: int, checkpoint_label: String)
signal checkpoint_cleared(stage_index: int, checkpoint_index: int, checkpoint_label: String)
signal score_changed(score: int, penalty_label: String, penalty_points: int)
signal exam_finished(passed: bool, final_score: int, elapsed_time: float, message: String)
signal exam_cancelled()

var is_active: bool = false
var score: int = 100
var initial_score: int = 100
var passing_score: int = 80
var stage_index: int = 0
var checkpoint_index: int = 0
var elapsed_time: float = 0.0
var passed: bool = false
var line_touches: int = 0
var timeout_count: int = 0

var _stages: Array = []
var _line_touch_penalty: int = 20
var _line_touch_label: String = "压线"
var _line_touch_cooldown_sec: float = 1.6
var _timeout_penalty: int = 10
var _timeout_label: String = "超时"
var _pass_message: String = "恭喜通过科目二考核！"
var _fail_message: String = "未达及格线，请重试！"
var _stage_elapsed: float = 0.0
var _stage_timeout_applied: bool = false
var _live_line_cooldown: float = 0.0


func _ready() -> void:
	if _stages.is_empty():
		load_config()


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	var root: Dictionary = json.data as Dictionary
	configure_from_dict(root)
	return true


func configure_from_dict(cfg: Dictionary) -> void:
	initial_score = maxi(1, int(cfg.get("initial_score", 100)))
	passing_score = clampi(int(cfg.get("passing_score", 80)), 0, initial_score)
	var raw_stages: Variant = cfg.get("stages", [])
	_stages = (raw_stages as Array).duplicate(true) if raw_stages is Array else []
	var penalties: Dictionary = {}
	var raw_penalties: Variant = cfg.get("penalties", {})
	if raw_penalties is Dictionary:
		penalties = raw_penalties as Dictionary
	var raw_lt: Variant = penalties.get("line_touch", {})
	if raw_lt is Dictionary:
		var lt: Dictionary = raw_lt as Dictionary
		_line_touch_penalty = maxi(0, int(lt.get("points", 20)))
		_line_touch_label = str(lt.get("label", "压线"))
		_line_touch_cooldown_sec = maxf(0.1, float(lt.get("cooldown_sec", 1.6)))
	var raw_to: Variant = penalties.get("timeout", {})
	if raw_to is Dictionary:
		var to_dict: Dictionary = raw_to as Dictionary
		_timeout_penalty = maxi(0, int(to_dict.get("points", 10)))
		_timeout_label = str(to_dict.get("label", "超时"))
	_pass_message = str(cfg.get("pass_message", _pass_message))
	_fail_message = str(cfg.get("fail_message", _fail_message))


func start_exam() -> bool:
	if _stages.is_empty():
		load_config()
	if _stages.is_empty():
		return false
	is_active = true
	score = initial_score
	stage_index = 0
	checkpoint_index = 0
	elapsed_time = 0.0
	_stage_elapsed = 0.0
	_stage_timeout_applied = false
	_live_line_cooldown = 0.0
	passed = false
	line_touches = 0
	timeout_count = 0
	exam_started.emit()
	score_changed.emit(score, "", 0)
	stage_changed.emit(stage_index, get_current_stage_name(), checkpoint_index, get_current_checkpoint_label())
	return true


func cancel_exam() -> void:
	if not is_active:
		return
	is_active = false
	_stage_elapsed = 0.0
	_stage_timeout_applied = false
	exam_cancelled.emit()


func advance_checkpoint(idx: int) -> bool:
	if not is_active or stage_index < 0 or stage_index >= _stages.size():
		return false
	var stage: Dictionary = _stages[stage_index] as Dictionary
	var cps: Array = stage.get("checkpoints", []) as Array
	if cps.is_empty():
		return false
	if idx != checkpoint_index:
		return false
	var cp_dict: Dictionary = cps[checkpoint_index] as Dictionary
	var cp_label: String = str(cp_dict.get("label", "检查点 %d" % (checkpoint_index + 1)))
	checkpoint_cleared.emit(stage_index, checkpoint_index, cp_label)
	checkpoint_index += 1
	if checkpoint_index >= cps.size():
		stage_index += 1
		checkpoint_index = 0
		_stage_elapsed = 0.0
		_stage_timeout_applied = false
		if stage_index >= _stages.size():
			finish_exam()
			return true
	stage_changed.emit(stage_index, get_current_stage_name(), checkpoint_index, get_current_checkpoint_label())
	return true


func record_line_touch() -> int:
	if not is_active:
		return score
	line_touches += 1
	score = maxi(0, score - _line_touch_penalty)
	score_changed.emit(score, _line_touch_label, _line_touch_penalty)
	return score


func record_timeout_penalty() -> int:
	if not is_active:
		return score
	timeout_count += 1
	score = maxi(0, score - _timeout_penalty)
	score_changed.emit(score, _timeout_label, _timeout_penalty)
	return score


func submit_position(pos: Vector3) -> bool:
	if not is_active or stage_index < 0 or stage_index >= _stages.size():
		return false
	var stage: Dictionary = _stages[stage_index] as Dictionary
	var cps: Array = stage.get("checkpoints", []) as Array
	if checkpoint_index < 0 or checkpoint_index >= cps.size():
		return false
	var cp: Dictionary = cps[checkpoint_index] as Dictionary
	var target := Vector3(float(cp.get("x", 0.0)), float(cp.get("y", 0.0)), float(cp.get("z", 0.0)))
	var radius: float = maxf(0.5, float(cp.get("radius", 3.5)))
	var dist: float = Vector2(pos.x - target.x, pos.z - target.z).length()
	if dist <= radius:
		return advance_checkpoint(checkpoint_index)
	return false


func finish_exam() -> bool:
	if not is_active:
		return passed
	is_active = false
	passed = score >= passing_score
	var msg: String = _pass_message if passed else _fail_message
	exam_finished.emit(passed, score, elapsed_time, msg)
	return passed


func tick(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	elapsed_time += delta
	_stage_elapsed += delta
	if _live_line_cooldown > 0.0:
		_live_line_cooldown = maxf(0.0, _live_line_cooldown - delta)
	if stage_index >= 0 and stage_index < _stages.size():
		var stage: Dictionary = _stages[stage_index] as Dictionary
		var limit_sec: float = float(stage.get("time_limit_sec", 60.0))
		if limit_sec > 0.0 and not _stage_timeout_applied and _stage_elapsed > limit_sec:
			_stage_timeout_applied = true
			record_timeout_penalty()


func _process(delta: float) -> void:
	if not is_active:
		return
	tick(delta)
	_poll_occupied_vehicle()


func _poll_occupied_vehicle() -> void:
	if not is_inside_tree():
		return
	var vehicles: Array[Node] = get_tree().get_nodes_in_group("town_vehicles")
	for node in vehicles:
		if node is Node3D and "is_occupied" in node and bool(node.get("is_occupied")):
			var veh_pos: Vector3 = (node as Node3D).global_position
			submit_position(veh_pos)
			_check_live_corridor(veh_pos)
			return


func _check_live_corridor(veh_pos: Vector3) -> void:
	if not is_active or _live_line_cooldown > 0.0:
		return
	if stage_index < 0 or stage_index >= _stages.size():
		return
	var stage: Dictionary = _stages[stage_index] as Dictionary
	var cps: Array = stage.get("checkpoints", []) as Array
	if cps.is_empty():
		return
	var target_idx: int = clampi(checkpoint_index, 0, cps.size() - 1)
	var cp: Dictionary = cps[target_idx] as Dictionary
	var target := Vector3(float(cp.get("x", 0.0)), float(cp.get("y", 0.0)), float(cp.get("z", 0.0)))
	var max_dev: float = float(stage.get("corridor_half_width", 9.5))
	var horiz_dist: float = Vector2(veh_pos.x - target.x, veh_pos.z - target.z).length()
	if horiz_dist > max_dev + 14.0:
		_live_line_cooldown = _line_touch_cooldown_sec
		record_line_touch()


func get_stages() -> Array:
	return _stages.duplicate(true)


func get_stage_count() -> int:
	return _stages.size()


func get_current_stage_name() -> String:
	if stage_index < 0 or stage_index >= _stages.size():
		return "已完成" if passed else "未开始"
	var stage: Dictionary = _stages[stage_index] as Dictionary
	return str(stage.get("name", ""))


func get_current_stage_id() -> String:
	if stage_index < 0 or stage_index >= _stages.size():
		return ""
	var stage: Dictionary = _stages[stage_index] as Dictionary
	return str(stage.get("id", ""))


func get_current_checkpoint_label() -> String:
	if stage_index < 0 or stage_index >= _stages.size():
		return ""
	var stage: Dictionary = _stages[stage_index] as Dictionary
	var cps: Array = stage.get("checkpoints", []) as Array
	if checkpoint_index < 0 or checkpoint_index >= cps.size():
		return ""
	var cp: Dictionary = cps[checkpoint_index] as Dictionary
	return str(cp.get("label", ""))


func get_current_checkpoint_pos() -> Vector3:
	if stage_index < 0 or stage_index >= _stages.size():
		return Vector3.ZERO
	var stage: Dictionary = _stages[stage_index] as Dictionary
	var cps: Array = stage.get("checkpoints", []) as Array
	if checkpoint_index < 0 or checkpoint_index >= cps.size():
		return Vector3.ZERO
	var cp: Dictionary = cps[checkpoint_index] as Dictionary
	return Vector3(float(cp.get("x", 0.0)), float(cp.get("y", 0.0)), float(cp.get("z", 0.0)))
