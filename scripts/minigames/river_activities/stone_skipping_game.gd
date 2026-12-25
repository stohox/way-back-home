## 桥西打水漂小游戏（StoneSkippingGame）
##
## 蓄力-出手打水漂玩法：
##   - compute_skips(power_01, angle_offset) 为纯确定性物理评分函数（便于单元测试）
##   - 3D 扁石抛物线弹跳动画 + 水面扩散涟漪环 + 水花音效
##   - 成绩持久化统一读写 GameState.modules["river_activities"]（best_skips / total_skips）
##   - 进入锁定 player.input_locked，退出时完整恢复
class_name StoneSkippingGame
extends Node3D

const MODULE_KEY := "river_activities"
const SWEET_SPOT_POWER := 0.74
const POWER_TOLERANCE := 0.68
const MAX_SKIPS := 9

signal game_started()
signal game_ended()
signal charge_changed(power_01: float, charging: bool)
signal stone_skipped(skip_count: int, best_skips: int, is_new_record: bool)

var _active: bool = false
var _charging: bool = false
var _power: float = 0.0
var _charge_dir: float = 1.0
var _charge_speed: float = 0.95
var _last_skips: int = -1

var _origin_pos: Vector3 = Vector3(-52.5, 0.12, -28.0)
var _throw_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _water_y: float = 0.02

var _player_ref: CharacterBody3D = null
var _prev_input_locked: bool = false
var _vfx_root: Node3D = null
var _active_stones: Array[Dictionary] = []


## 纯确定性打水漂跳数计算函数（方便单元测试与平衡调整）
static func compute_skips(power_01: float, angle_offset: float = 0.0) -> int:
	var p: float = clampf(power_01, 0.0, 1.0)
	if p <= 0.04 or absf(angle_offset) >= 1.0:
		return 0
	var p_score: float = clampf(1.0 - absf(p - SWEET_SPOT_POWER) / POWER_TOLERANCE, 0.0, 1.0)
	var a_score: float = clampf(1.0 - absf(angle_offset) * 0.85, 0.0, 1.0)
	var combined: float = p_score * a_score
	if combined < 0.14:
		return 0
	var raw_skips: int = int(round(combined * 8.0))
	if combined > 0.92:
		raw_skips += 1
	return clampi(raw_skips, 1, MAX_SKIPS)


func configure(cfg: Dictionary, origin_pos: Vector3, throw_dir: Vector3 = Vector3(0.0, 0.0, -1.0)) -> void:
	_origin_pos = origin_pos
	position = origin_pos
	_charge_speed = maxf(0.25, float(cfg.get("charge_speed", 0.95)))
	_water_y = float(cfg.get("water_y", 0.02))
	var raw_dir: Variant = cfg.get("throw_direction", [])
	if raw_dir is Array:
		var arr: Array = raw_dir as Array
		if arr.size() >= 3:
			var parsed := Vector3(float(arr[0]), 0.0, float(arr[2]))
			if parsed.length() > 0.01:
				_throw_dir = parsed.normalized()
				return
	if throw_dir.length() > 0.01:
		_throw_dir = Vector3(throw_dir.x, 0.0, throw_dir.z).normalized()


func bind_player(player_ref: CharacterBody3D) -> void:
	_player_ref = player_ref


func _ready() -> void:
	_ensure_vfx_root()


func _ensure_vfx_root() -> void:
	if _vfx_root != null and is_instance_valid(_vfx_root):
		return
	_vfx_root = Node3D.new()
	_vfx_root.name = "StoneVfxRoot"
	add_child(_vfx_root)


func start_game() -> void:
	if _active:
		return
	_active = true
	_charging = false
	_power = 0.0
	_charge_dir = 1.0
	_last_skips = -1
	if _player_ref != null and "input_locked" in _player_ref:
		_prev_input_locked = bool(_player_ref.get("input_locked"))
		_player_ref.set("input_locked", true)
	game_started.emit()


func end_game() -> void:
	if not _active:
		return
	_active = false
	_charging = false
	_power = 0.0
	if _player_ref != null and "input_locked" in _player_ref:
		_player_ref.set("input_locked", _prev_input_locked)
	game_ended.emit()


func begin_charge() -> void:
	if not _active:
		start_game()
	_charging = true
	_power = 0.0
	_charge_dir = 1.0
	charge_changed.emit(_power, true)


func release_throw(power_01: float = -1.0, angle_offset: float = 0.0) -> int:
	if not _active:
		return 0
	var used_power: float = clampf(power_01 if power_01 >= 0.0 else _power, 0.0, 1.0)
	_charging = false
	_power = used_power

	var skips: int = compute_skips(used_power, angle_offset)
	_last_skips = skips

	var prev_best: int = get_best_skips()
	var is_new_record: bool = skips > prev_best
	var new_best: int = maxi(prev_best, skips)
	var new_total: int = get_total_skips() + skips

	_patch_stat("best_skips", new_best)
	_patch_stat("total_skips", new_total)

	_spawn_stone_arc(skips, angle_offset)
	charge_changed.emit(_power, false)
	stone_skipped.emit(skips, new_best, is_new_record)
	return skips


func get_best_skips() -> int:
	return int(_get_stat("best_skips", 0))


func get_total_skips() -> int:
	return int(_get_stat("total_skips", 0))


func get_last_skips() -> int:
	return _last_skips


func get_current_power() -> float:
	return _power


func is_active() -> bool:
	return _active


func is_charging() -> bool:
	return _charging


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	if _active and _charging:
		_power += _charge_dir * _charge_speed * delta
		if _power >= 1.0:
			_power = 1.0
			_charge_dir = -1.0
		elif _power <= 0.0:
			_power = 0.0
			_charge_dir = 1.0
		charge_changed.emit(_power, true)
	_update_active_stones(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		end_game()
		return
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.keycode == KEY_SPACE and not key_ev.echo:
			get_viewport().set_input_as_handled()
			if key_ev.pressed:
				begin_charge()
			elif _charging:
				release_throw()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				begin_charge()
			elif _charging:
				release_throw()


func _spawn_stone_arc(skips: int, angle_offset: float) -> void:
	if not is_inside_tree():
		return
	_ensure_vfx_root()
	var stone := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.06
	stone.mesh = sphere
	stone.scale = Vector3(1.2, 0.45, 0.95)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.58, 0.60, 1.0)
	mat.roughness = 0.72
	stone.material_override = mat
	_vfx_root.add_child(stone)

	var bounce_count: int = maxi(1, skips)
	var yaw: float = angle_offset * 0.45
	var dir: Vector3 = _throw_dir.rotated(Vector3.UP, yaw).normalized()
	var water_local_y: float = _water_y - _origin_pos.y
	var seg_len: float = 2.0 + float(bounce_count) * 0.14
	var seg_dur: float = 0.24

	stone.position = Vector3(0.0, 0.95, 0.0)
	_active_stones.append({
		"node": stone,
		"dir": dir,
		"water_y": water_local_y,
		"elapsed": 0.0,
		"seg_dur": seg_dur,
		"seg_len": seg_len,
		"bounces": bounce_count,
		"last_bounce": -1,
		"real_skips": skips,
	})


func _update_active_stones(delta: float) -> void:
	if _active_stones.is_empty():
		return
	for i in range(_active_stones.size() - 1, -1, -1):
		var item: Dictionary = _active_stones[i]
		var node: MeshInstance3D = item["node"] as MeshInstance3D
		if node == null or not is_instance_valid(node):
			_active_stones.remove_at(i)
			continue
		var elapsed: float = float(item["elapsed"]) + delta
		var seg_dur: float = float(item["seg_dur"])
		var bounces: int = int(item["bounces"])
		var total_dur: float = seg_dur * float(bounces)
		var dir: Vector3 = item["dir"] as Vector3
		var water_local_y: float = float(item["water_y"])
		var seg_len: float = float(item["seg_len"])

		var seg_idx: int = int(floor(elapsed / seg_dur))
		var t: float = clampf(fmod(elapsed, seg_dur) / seg_dur, 0.0, 1.0)
		var dist: float = (float(seg_idx) + t) * seg_len
		var arc_height: float = maxf(0.14, 0.62 - float(seg_idx) * 0.055)
		var y: float = water_local_y + 4.0 * arc_height * t * (1.0 - t)
		if seg_idx == 0:
			y += (1.0 - t) * 0.55

		node.position = dir * dist + Vector3(0.0, y, 0.0)
		node.rotation.y += delta * 14.0

		var last_bounce: int = int(item["last_bounce"])
		if seg_idx > last_bounce and seg_idx <= bounces:
			item["last_bounce"] = seg_idx
			var impact_pos: Vector3 = dir * (float(seg_idx) * seg_len) + Vector3(0.0, water_local_y + 0.03, 0.0)
			if int(item["real_skips"]) > 0 and seg_idx >= 1:
				_spawn_ripple_ring(impact_pos, seg_idx)

		item["elapsed"] = elapsed
		_active_stones[i] = item

		if elapsed >= total_dur:
			if is_instance_valid(node):
				node.queue_free()
			_active_stones.remove_at(i)


func _spawn_ripple_ring(local_pos: Vector3, bounce_idx: int) -> void:
	if not is_inside_tree():
		return
	_ensure_vfx_root()
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.16
	torus.outer_radius = 0.23
	torus.rings = 16
	torus.ring_segments = 8
	ring.mesh = torus
	ring.position = local_pos
	ring.scale = Vector3(0.35, 0.20, 0.35)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.88, 0.96, 1.0, 0.78)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = mat
	_vfx_root.add_child(ring)

	var ab: Node = get_node_or_null("/root/AudioBus")
	if ab != null and ab.has_method("play_sfx"):
		var pitch: float = 1.0 + float(bounce_idx) * 0.08
		ab.call("play_sfx", "step_water", -8.0, pitch)

	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.8, 0.18, 2.8), 0.72)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.72)
	tw.set_parallel(false)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ring):
			ring.queue_free()
	)


func _get_stat(key: String, default_val: Variant) -> Variant:
	if GameState == null or not GameState.has_method("get_module_value"):
		return default_val
	return GameState.get_module_value(MODULE_KEY, key, default_val)


func _patch_stat(key: String, value: Variant) -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, key, value, true)
