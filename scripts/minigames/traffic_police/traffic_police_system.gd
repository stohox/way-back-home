## 2026 乡镇交警 & 驾照扣分插件（TrafficPoliceSystem）
##
## 插件化规范：
##   - 非 Autoload；独立目录 scripts/minigames/traffic_police/（与 2008 熊孩子星级彻底解耦）
##   - 严格年代隔离：仅在 2026 年生效，切回 2008 自动挂起
##   - 状态持久化统一读写 GameState.modules["traffic_police"]
##   - 扣满 12 分暂扣驾照，回东升驾校找张教练重考科目二即可恢复
class_name TrafficPoliceSystem
extends Node

const CONFIG_PATH := "res://data/traffic_police.json"
const MODULE_KEY := "traffic_police"
const FEATURE_ID := "traffic_police_2026"

const STATE_ACTIVE := "ACTIVE"
const STATE_SUSPENDED := "SUSPENDED"

signal points_changed(points_left: int, max_points: int, license_suspended: bool)
signal violation_recorded(violation_id: String, label: String, points_deducted: int, fine_rmb: int, message: String)
signal license_suspended_triggered(message: String)
signal retake_completed(new_points: int)
signal state_changed(new_state: String)

var current_era: String = "2026"
var current_state: String = STATE_ACTIVE
var max_points: int = 12
var points_left: int = 12
var license_suspended: bool = false
var total_fines: int = 0
var violations_count: int = 0
var retakes_count: int = 0

var is_driving: bool = false
var live_speed_kmh: float = 0.0

var _speed_zones: Array = []
var _violations: Dictionary = {}
var _suspended_message: String = "12 分已扣完！驾照暂扣——回东升驾校找张教练重考科目二！"
var _retake_message: String = "张教练：“这次算你过，12 分恢复，上路慢点开！”"
var _cooldowns: Dictionary = {}
var _is_suspended_by_era: bool = false
var _custom_era_override: bool = false


func _ready() -> void:
	load_config()
	_load_from_module()
	if not _custom_era_override and EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)
	_sync_era_gate()


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	var root := json.data as Dictionary
	max_points = maxi(1, int(root.get("max_points", 12)))
	points_left = max_points
	_speed_zones = root.get("speed_camera_zones", [])
	_violations = root.get("violations", {})
	_suspended_message = str(root.get("suspended_message", _suspended_message))
	_retake_message = str(root.get("retake_message", _retake_message))
	return true


func _load_from_module() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	if saved.is_empty():
		return
	points_left = clampi(int(saved.get("points_left", max_points)), 0, max_points)
	license_suspended = bool(saved.get("license_suspended", points_left <= 0))
	total_fines = maxi(0, int(saved.get("total_fines", 0)))
	violations_count = maxi(0, int(saved.get("violations_count", 0)))
	retakes_count = maxi(0, int(saved.get("retakes_count", 0)))


func _save_to_module() -> void:
	if GameState == null or not GameState.has_method("set_module"):
		return
	GameState.set_module(MODULE_KEY, {
		"points_left": points_left,
		"license_suspended": license_suspended,
		"total_fines": total_fines,
		"violations_count": violations_count,
		"retakes_count": retakes_count,
	}, true)


func set_era(era: String) -> void:
	_custom_era_override = true
	_on_era_changed(era)


func _on_era_changed(new_era: String) -> void:
	current_era = new_era
	_sync_era_gate()


func _sync_era_gate() -> void:
	var should_suspend := not FeatureFlags.is_enabled(FEATURE_ID, current_era)
	_is_suspended_by_era = should_suspend
	var next_state := STATE_SUSPENDED if should_suspend else STATE_ACTIVE
	if next_state != current_state:
		current_state = next_state
		state_changed.emit(current_state)


func _process(delta: float) -> void:
	tick(delta)
	if _is_suspended_by_era:
		is_driving = false
		live_speed_kmh = 0.0
		return
	_poll_occupied_vehicles()


func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for key in _cooldowns.keys():
		var left := float(_cooldowns[key]) - delta
		if left <= 0.0:
			_cooldowns.erase(key)
		else:
			_cooldowns[key] = left


func _poll_occupied_vehicles() -> void:
	is_driving = false
	live_speed_kmh = 0.0
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group("town_vehicles"):
		if node is Node3D and "is_occupied" in node and bool(node.get("is_occupied")):
			is_driving = true
			var spd := absf(float(node.get("current_speed")))
			live_speed_kmh = spd * 3.6
			var vtype := str(node.get("vehicle_type")) if "vehicle_type" in node else "car"
			evaluate_speed_check((node as Node3D).global_position, spd, vtype)
			return


## 确定性测速抓拍判定（非机动车 bicycle/bike 豁免）
func evaluate_speed_check(world_pos: Vector3, speed_ms: float, vehicle_type: String = "car") -> String:
	if _is_suspended_by_era:
		return ""
	if vehicle_type == "bike" or vehicle_type == "bicycle":
		return ""
	for z in _speed_zones:
		if not (z is Dictionary):
			continue
		var zd := z as Dictionary
		var zpos := Vector3(float(zd.get("x", 0.0)), float(zd.get("y", 0.0)), float(zd.get("z", 0.0)))
		var radius := float(zd.get("radius", 20.0))
		var horiz_dist := Vector2(world_pos.x - zpos.x, world_pos.z - zpos.z).length()
		var limit_ms := float(zd.get("speed_limit_ms", 9.0))
		if horiz_dist <= radius and absf(speed_ms) > limit_ms:
			var vid := str(zd.get("violation_id", "speeding"))
			if record_violation(vid):
				return vid
	return ""


## 记录一次交通违章（扣分 + 罚款 + 满 12 分暂扣驾照）
func record_violation(violation_id: String) -> bool:
	if _is_suspended_by_era:
		return false
	if _cooldowns.has(violation_id):
		return false
	var vdef: Dictionary = _violations.get(violation_id, {})
	if vdef.is_empty():
		return false

	var cd := float(vdef.get("cooldown_sec", 0.0))
	if cd > 0.0:
		_cooldowns[violation_id] = cd

	var pts := maxi(0, int(vdef.get("points", 2)))
	var fine := maxi(0, int(vdef.get("fine_rmb", 50)))
	var label := str(vdef.get("label", violation_id))
	var msg := str(vdef.get("message", "违反交通规则！"))

	var was_suspended := license_suspended
	points_left = maxi(0, points_left - pts)
	total_fines += fine
	violations_count += 1
	if points_left <= 0:
		license_suspended = true

	_save_to_module()
	points_changed.emit(points_left, max_points, license_suspended)
	violation_recorded.emit(violation_id, label, pts, fine, msg)

	if license_suspended and not was_suspended:
		license_suspended_triggered.emit(_suspended_message)
	return true


## 回东升驾校找张教练重考科目二，恢复满分 12 分
func complete_retake() -> String:
	if _is_suspended_by_era:
		return ""
	points_left = max_points
	license_suspended = false
	retakes_count += 1
	_cooldowns.clear()
	_save_to_module()
	points_changed.emit(points_left, max_points, false)
	retake_completed.emit(points_left)
	return _retake_message


func get_speed_zones() -> Array:
	return _speed_zones.duplicate(true)


func get_suspended_message() -> String:
	return _suspended_message


func get_retake_message() -> String:
	return _retake_message
