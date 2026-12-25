## 校园篮球场「坤坤」1v1 投篮对决控制器（BasketballDuelController）
##
## 负责 60 秒 1v1 投篮状态机、绿区蓄力判定、抛物线篮球动画、坤坤 AI 节奏投篮与彩蛋台词，
## 以及通过 GameState.modules["basketball_egg"] 持久化战绩与徽章。
class_name BasketballDuelController
extends Node3D

const STATE_IDLE := "IDLE"
const STATE_PLAYING := "PLAYING"
const STATE_FINISHED := "FINISHED"
const MODULE_KEY := "basketball_egg"
const DEFAULT_CONFIG_PATH := "res://data/basketball_egg.json"

signal duel_started(duration_sec: float)
signal duel_state_changed(new_state: String)
signal score_updated(player_score: int, kunkun_score: int, time_remaining: float)
signal charge_updated(charge_01: float, is_charging: bool, is_three_point: bool)
signal shot_evaluated(shooter: String, made: bool, swish: bool, points: int, label: String)
signal quip_triggered(speaker: String, text: String)
signal duel_finished(result: Dictionary)
signal duel_cancelled()

var state: String = STATE_IDLE
var player_score: int = 0
var kunkun_score: int = 0
var time_remaining: float = 60.0
var is_three_point_mode: bool = false
var perfect_swishes_this_duel: int = 0
var shots_attempted: int = 0
var shots_made: int = 0

var _config: Dictionary = {}
var _player: CharacterBody3D = null
var _rim_world_pos: Vector3 = Vector3(112.0, 3.10, 134.8)
var _player_shot_pos: Vector3 = Vector3(112.0, 1.50, 142.2)
var _kunkun_shot_pos: Vector3 = Vector3(114.35, 1.65, 138.65)

var _duration_sec: float = 60.0
var _charge_speed: float = 0.95
var _green_min: float = 0.66
var _green_max: float = 0.80
var _make_min: float = 0.54
var _make_max: float = 0.90
var _two_point_points: int = 2
var _three_point_points: int = 3
var _swish_bonus: int = 1
var _shot_cooldown_sec: float = 0.85
var _flight_duration_sec: float = 0.78

var _is_charging: bool = false
var _charge_value: float = 0.0
var _charge_dir: float = 1.0
var _shot_cooldown: float = 0.0
var _elapsed_sec: float = 0.0

var _ai_schedule: Array[float] = []
var _ai_next_index: int = 0
var _ai_make_prob: float = 0.62
var _ai_swish_prob: float = 0.26
var _ai_three_prob: float = 0.45
var _ai_name: String = "坤坤"
var _quips: Dictionary = {}

var _badge_id: String = "practice_25_badge"
var _badge_name: String = "练习两年半纪念篮球徽章"
var _badge_desc: String = "在中央学校篮球场 1v1 投篮对决中击败坤坤获得的纪念徽章。"
var _unlock_on_win: bool = true

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _active_balls: Array[Dictionary] = []
var _ball_container: Node3D = null
var _last_result: Dictionary = {}
var _locked_player_by_us: bool = false


func _ready() -> void:
	_rng.randomize()
	if _config.is_empty():
		load_config_from_json(DEFAULT_CONFIG_PATH)
	_ensure_ball_container()


func _exit_tree() -> void:
	_unlock_player_if_needed()


func _process(delta: float) -> void:
	if state == STATE_PLAYING or not _active_balls.is_empty():
		step_simulation(delta)


func _ensure_ball_container() -> void:
	if _ball_container != null and is_instance_valid(_ball_container):
		return
	var existing: Node = get_node_or_null("ActiveBalls")
	if existing is Node3D:
		_ball_container = existing as Node3D
		return
	_ball_container = Node3D.new()
	_ball_container.name = "ActiveBalls"
	add_child(_ball_container)


func load_config_from_json(path: String = DEFAULT_CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json: JSON = JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return false
	if not (json.data is Dictionary):
		return false
	var parsed: Dictionary = json.data as Dictionary
	_apply_config(parsed)
	return true


func setup(
	p_config: Dictionary,
	p_player: CharacterBody3D = null,
	p_rim_world_pos: Vector3 = Vector3.ZERO,
	p_player_shot_pos: Vector3 = Vector3.ZERO,
	p_kunkun_shot_pos: Vector3 = Vector3.ZERO
) -> void:
	if not p_config.is_empty():
		_apply_config(p_config)
	elif _config.is_empty():
		load_config_from_json(DEFAULT_CONFIG_PATH)
	_player = p_player
	if p_rim_world_pos != Vector3.ZERO:
		_rim_world_pos = p_rim_world_pos
	if p_player_shot_pos != Vector3.ZERO:
		_player_shot_pos = p_player_shot_pos
	if p_kunkun_shot_pos != Vector3.ZERO:
		_kunkun_shot_pos = p_kunkun_shot_pos
	_ensure_ball_container()


func set_rng_seed(seed_value: int) -> void:
	_rng.seed = seed_value


func _apply_config(cfg: Dictionary) -> void:
	_config = cfg.duplicate(true)

	var duel_raw: Variant = _config.get("duel", {})
	if duel_raw is Dictionary:
		var duel: Dictionary = duel_raw as Dictionary
		_duration_sec = maxf(1.0, float(duel.get("duration_sec", 60.0)))
		_charge_speed = maxf(0.2, float(duel.get("charge_speed", 0.95)))
		_two_point_points = int(duel.get("two_point_points", 2))
		_three_point_points = int(duel.get("three_point_points", 3))
		_swish_bonus = int(duel.get("swish_bonus", 1))
		_shot_cooldown_sec = maxf(0.1, float(duel.get("shot_cooldown_sec", 0.85)))
		_flight_duration_sec = maxf(0.25, float(duel.get("shot_flight_duration_sec", 0.78)))

		var gz_raw: Variant = duel.get("green_zone", [0.66, 0.80])
		if gz_raw is Array:
			var gz_arr: Array = gz_raw as Array
			if gz_arr.size() >= 2:
				_green_min = float(gz_arr[0])
				_green_max = float(gz_arr[1])

		var mw_raw: Variant = duel.get("make_window", [0.54, 0.90])
		if mw_raw is Array:
			var mw_arr: Array = mw_raw as Array
			if mw_arr.size() >= 2:
				_make_min = float(mw_arr[0])
				_make_max = float(mw_arr[1])

	var ai_raw: Variant = _config.get("kunkun_ai", {})
	if ai_raw is Dictionary:
		var ai: Dictionary = ai_raw as Dictionary
		_ai_name = str(ai.get("display_name", "坤坤"))
		_ai_make_prob = clampf(float(ai.get("make_probability", 0.62)), 0.0, 1.0)
		_ai_swish_prob = clampf(float(ai.get("swish_probability", 0.26)), 0.0, 1.0)
		_ai_three_prob = clampf(float(ai.get("three_point_probability", 0.45)), 0.0, 1.0)

		_ai_schedule.clear()
		var sched_raw: Variant = ai.get("shot_schedule_sec", [])
		if sched_raw is Array:
			var sched_arr: Array = sched_raw as Array
			for item: Variant in sched_arr:
				_ai_schedule.append(float(item))
		_ai_schedule.sort()

		var quips_raw: Variant = ai.get("quips", {})
		if quips_raw is Dictionary:
			_quips = (quips_raw as Dictionary).duplicate(true)

	var reward_raw: Variant = _config.get("reward", {})
	if reward_raw is Dictionary:
		var reward: Dictionary = reward_raw as Dictionary
		_badge_id = str(reward.get("badge_id", "practice_25_badge"))
		_badge_name = str(reward.get("badge_name", "练习两年半纪念篮球徽章"))
		_badge_desc = str(reward.get("badge_desc", ""))
		_unlock_on_win = bool(reward.get("unlock_on_win", true))

	time_remaining = _duration_sec


func is_duel_active() -> bool:
	return state == STATE_PLAYING


func is_charging() -> bool:
	return _is_charging


func get_charge_value() -> float:
	return _charge_value


func get_green_zone() -> Vector2:
	return Vector2(_green_min, _green_max)


func get_make_window() -> Vector2:
	return Vector2(_make_min, _make_max)


func get_duration_sec() -> float:
	return _duration_sec


func get_reward_info() -> Dictionary:
	return {
		"badge_id": _badge_id,
		"badge_name": _badge_name,
		"badge_desc": _badge_desc,
		"unlock_on_win": _unlock_on_win,
	}


func get_last_result() -> Dictionary:
	return _last_result.duplicate(true)


func set_three_point_mode(enabled: bool) -> void:
	is_three_point_mode = enabled
	charge_updated.emit(_charge_value, _is_charging, is_three_point_mode)


func toggle_three_point_mode() -> void:
	set_three_point_mode(not is_three_point_mode)


func start_duel() -> bool:
	if state == STATE_PLAYING:
		return false
	if _config.is_empty():
		load_config_from_json(DEFAULT_CONFIG_PATH)

	_clear_active_balls()
	player_score = 0
	kunkun_score = 0
	time_remaining = _duration_sec
	_elapsed_sec = 0.0
	_ai_next_index = 0
	_is_charging = false
	_charge_value = 0.0
	_charge_dir = 1.0
	_shot_cooldown = 0.0
	perfect_swishes_this_duel = 0
	shots_attempted = 0
	shots_made = 0
	_last_result.clear()

	state = STATE_PLAYING
	_lock_player_if_needed()

	duel_state_changed.emit(state)
	duel_started.emit(_duration_sec)
	score_updated.emit(player_score, kunkun_score, time_remaining)
	charge_updated.emit(_charge_value, _is_charging, is_three_point_mode)
	_emit_quip("intro")
	return true


func begin_charge() -> bool:
	if state != STATE_PLAYING:
		return false
	if _shot_cooldown > 0.0:
		return false
	_is_charging = true
	_charge_value = 0.0
	_charge_dir = 1.0
	charge_updated.emit(_charge_value, _is_charging, is_three_point_mode)
	return true


func evaluate_shot(charge_01: float, is_three_point: bool = false) -> Dictionary:
	var c: float = clampf(charge_01, 0.0, 1.0)
	var base_pts: int = _three_point_points if is_three_point else _two_point_points
	if c >= _green_min and c <= _green_max:
		var swish_pts: int = base_pts + _swish_bonus
		var swish_label: String = "超远空心 +%d!" % swish_pts if is_three_point else "完美空心 +%d!" % swish_pts
		return {
			"made": true,
			"swish": true,
			"points": swish_pts,
			"label": swish_label,
		}
	if c >= _make_min and c <= _make_max:
		var make_label: String = "三分命中 +%d" % base_pts if is_three_point else "稳健命中 +%d" % base_pts
		return {
			"made": true,
			"swish": false,
			"points": base_pts,
			"label": make_label,
		}
	if c < _make_min:
		return {
			"made": false,
			"swish": false,
			"points": 0,
			"label": "力度太轻 · 打铁",
		}
	return {
		"made": false,
		"swish": false,
		"points": 0,
		"label": "用力过猛 · 砸筐",
	}


func release_shot(charge_01: float = -1.0) -> Dictionary:
	if state != STATE_PLAYING:
		return {"made": false, "swish": false, "points": 0, "label": "对决未开始"}
	var used_charge: float = _charge_value if charge_01 < 0.0 else clampf(charge_01, 0.0, 1.0)
	_is_charging = false
	_charge_value = 0.0
	_shot_cooldown = _shot_cooldown_sec
	charge_updated.emit(_charge_value, _is_charging, is_three_point_mode)

	var eval_result: Dictionary = evaluate_shot(used_charge, is_three_point_mode)
	var made: bool = bool(eval_result.get("made", false))
	var swish: bool = bool(eval_result.get("swish", false))
	var pts: int = int(eval_result.get("points", 0))
	var label: String = str(eval_result.get("label", ""))

	shots_attempted += 1
	if made:
		shots_made += 1
		player_score += pts
	if swish:
		perfect_swishes_this_duel += 1

	var start_pos: Vector3 = _get_player_launch_pos()
	_spawn_basketball_arc(start_pos, _rim_world_pos, made, swish, is_three_point_mode)

	shot_evaluated.emit("player", made, swish, pts, label)
	score_updated.emit(player_score, kunkun_score, time_remaining)

	if swish:
		_emit_quip("player_swish")
	elif made:
		_emit_quip("player_make")
	else:
		_emit_quip("player_brick")

	return eval_result


func step_simulation(delta: float) -> void:
	if delta <= 0.0:
		return

	_step_active_balls(delta)

	if state != STATE_PLAYING:
		return

	_elapsed_sec += delta
	time_remaining = maxf(0.0, _duration_sec - _elapsed_sec)

	if _shot_cooldown > 0.0:
		_shot_cooldown = maxf(0.0, _shot_cooldown - delta)

	if _is_charging:
		_charge_value += _charge_dir * _charge_speed * delta
		if _charge_value >= 1.0:
			_charge_value = 1.0
			_charge_dir = -1.0
		elif _charge_value <= 0.0:
			_charge_value = 0.0
			_charge_dir = 1.0
		charge_updated.emit(_charge_value, _is_charging, is_three_point_mode)

	while _ai_next_index < _ai_schedule.size() and _elapsed_sec >= _ai_schedule[_ai_next_index]:
		_ai_next_index += 1
		_execute_ai_shot()

	score_updated.emit(player_score, kunkun_score, time_remaining)

	if time_remaining <= 0.0:
		finish_duel()


func finish_duel() -> Dictionary:
	if state != STATE_PLAYING:
		return get_last_result()

	state = STATE_FINISHED
	_is_charging = false
	_charge_value = 0.0
	time_remaining = 0.0
	_unlock_player_if_needed()

	var winner: String = "draw"
	if player_score > kunkun_score:
		winner = "player"
	elif kunkun_score > player_score:
		winner = "kunkun"

	var player_won: bool = winner == "player"
	var stats: Dictionary = _persist_result(player_won)

	var newly_unlocked: bool = bool(stats.get("newly_unlocked", false))
	var badge_unlocked: bool = bool(stats.get("badge_unlocked", false))

	_last_result = {
		"winner": winner,
		"player_score": player_score,
		"kunkun_score": kunkun_score,
		"perfect_swishes": perfect_swishes_this_duel,
		"shots_attempted": shots_attempted,
		"shots_made": shots_made,
		"high_score": int(stats.get("high_score", player_score)),
		"wins": int(stats.get("wins", 0)),
		"games_played": int(stats.get("games_played", 0)),
		"total_perfect_swishes": int(stats.get("perfect_swishes", 0)),
		"badge_id": _badge_id,
		"badge_name": _badge_name,
		"badge_unlocked": badge_unlocked,
		"newly_unlocked": newly_unlocked,
	}

	if winner == "player":
		_emit_quip("victory")
	elif winner == "kunkun":
		_emit_quip("defeat")
	else:
		_emit_quip("draw")

	charge_updated.emit(0.0, false, is_three_point_mode)
	duel_state_changed.emit(state)
	duel_finished.emit(_last_result.duplicate(true))
	return get_last_result()


func cancel_duel() -> void:
	if state == STATE_IDLE:
		return
	state = STATE_IDLE
	_is_charging = false
	_charge_value = 0.0
	_shot_cooldown = 0.0
	_clear_active_balls()
	_unlock_player_if_needed()
	charge_updated.emit(0.0, false, is_three_point_mode)
	duel_state_changed.emit(state)
	duel_cancelled.emit()


func _execute_ai_shot() -> void:
	var roll_make: float = _rng.randf()
	var is_three: bool = _rng.randf() < _ai_three_prob
	var made: bool = roll_make < _ai_make_prob
	var swish: bool = made and (_rng.randf() < _ai_swish_prob)
	var base_pts: int = _three_point_points if is_three else _two_point_points
	var pts: int = 0
	var label: String = "坤坤打铁"
	if swish:
		pts = base_pts + _swish_bonus
		label = "坤坤空心 +%d!" % pts
	elif made:
		pts = base_pts
		label = "坤坤命中 +%d" % pts

	if made:
		kunkun_score += pts

	_spawn_basketball_arc(_kunkun_shot_pos, _rim_world_pos, made, swish, is_three)
	shot_evaluated.emit("kunkun", made, swish, pts, label)

	if swish:
		_emit_quip("ai_swish")
	elif made:
		_emit_quip("ai_make")
	else:
		_emit_quip("ai_brick")


func _persist_result(player_won: bool) -> Dictionary:
	var existing: Dictionary = GameState.get_module(MODULE_KEY) if GameState != null else {}
	var prev_wins: int = int(existing.get("wins", 0))
	var prev_games: int = int(existing.get("games_played", 0))
	var prev_high: int = int(existing.get("high_score", 0))
	var prev_swishes: int = int(existing.get("perfect_swishes", 0))
	var prev_badge: bool = bool(existing.get("badge_unlocked", false))

	var next_wins: int = prev_wins + (1 if player_won else 0)
	var next_games: int = prev_games + 1
	var next_high: int = maxi(prev_high, player_score)
	var next_swishes: int = prev_swishes + perfect_swishes_this_duel
	var next_badge: bool = prev_badge or (_unlock_on_win and player_won)
	var newly_unlocked: bool = next_badge and not prev_badge

	var payload: Dictionary = {
		"wins": next_wins,
		"games_played": next_games,
		"high_score": next_high,
		"perfect_swishes": next_swishes,
		"badge_unlocked": next_badge,
	}

	if GameState != null:
		GameState.set_module(MODULE_KEY, payload, true)

	payload["newly_unlocked"] = newly_unlocked
	return payload


func _emit_quip(category: String) -> void:
	var lines_raw: Variant = _quips.get(category, [])
	if not (lines_raw is Array):
		return
	var lines: Array = lines_raw as Array
	if lines.is_empty():
		return
	var idx: int = _rng.randi_range(0, lines.size() - 1)
	var text: String = str(lines[idx])
	if not text.is_empty():
		quip_triggered.emit(_ai_name, text)


func _get_player_launch_pos() -> Vector3:
	if _player != null and is_instance_valid(_player) and _player.is_inside_tree():
		var p_pos: Vector3 = _player.global_position
		if p_pos.distance_to(_rim_world_pos) <= 18.0:
			return p_pos + Vector3(0.0, 1.48, 0.0)
	return _player_shot_pos


func _spawn_basketball_arc(
	start_pos: Vector3,
	rim_pos: Vector3,
	made: bool,
	swish: bool,
	is_three: bool
) -> void:
	_ensure_ball_container()
	var ball_node: MeshInstance3D = _create_basketball_mesh()
	_ball_container.add_child(ball_node)
	if ball_node.is_inside_tree():
		ball_node.global_position = start_pos
	else:
		ball_node.position = start_pos

	var target: Vector3 = rim_pos
	if not made:
		var side_sign: float = -1.0 if _rng.randf() < 0.5 else 1.0
		target = rim_pos + Vector3(side_sign * 0.28, 0.05, 0.22)

	var rebound_dir: Vector3 = Vector3(
		_rng.randf_range(-1.4, 1.4),
		-2.2,
		_rng.randf_range(0.8, 2.2)
	)
	if made:
		rebound_dir = Vector3(0.0, -3.2, 0.0)

	var arc_height: float = 2.65 if is_three else 2.10
	if swish:
		arc_height += 0.35

	_active_balls.append({
		"node": ball_node,
		"start": start_pos,
		"target": target,
		"elapsed": 0.0,
		"flight_dur": _flight_duration_sec,
		"total_dur": _flight_duration_sec + 0.55,
		"arc_height": arc_height,
		"rebound_dir": rebound_dir,
		"made": made,
	})


func _step_active_balls(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for entry: Dictionary in _active_balls:
		var node_var: Variant = entry.get("node", null)
		if not is_instance_valid(node_var) or not (node_var is MeshInstance3D):
			continue
		var ball: MeshInstance3D = node_var as MeshInstance3D
		var elapsed: float = float(entry.get("elapsed", 0.0)) + delta
		var flight_dur: float = float(entry.get("flight_dur", 0.78))
		var total_dur: float = float(entry.get("total_dur", 1.33))
		entry["elapsed"] = elapsed

		if elapsed >= total_dur:
			ball.queue_free()
			continue

		var start_pos: Vector3 = entry.get("start", Vector3.ZERO) as Vector3
		var target_pos: Vector3 = entry.get("target", Vector3.ZERO) as Vector3
		var arc_h: float = float(entry.get("arc_height", 2.2))

		if elapsed <= flight_dur:
			var t: float = clampf(elapsed / maxf(0.01, flight_dur), 0.0, 1.0)
			var base_pos: Vector3 = start_pos.lerp(target_pos, t)
			var lift: float = arc_h * 4.0 * t * (1.0 - t)
			var next_pos: Vector3 = base_pos + Vector3(0.0, lift, 0.0)
			if ball.is_inside_tree():
				ball.global_position = next_pos
			else:
				ball.position = next_pos
			ball.rotate_x(-8.5 * delta)
		else:
			var drop_t: float = clampf((elapsed - flight_dur) / maxf(0.01, total_dur - flight_dur), 0.0, 1.0)
			var rebound: Vector3 = entry.get("rebound_dir", Vector3(0.0, -3.0, 0.0)) as Vector3
			var made: bool = bool(entry.get("made", false))
			var drop_offset: Vector3 = rebound * drop_t
			if not made:
				drop_offset.y = 0.55 * 4.0 * drop_t * (1.0 - drop_t) - 2.4 * drop_t * drop_t
			else:
				drop_offset.y = -2.8 * drop_t * drop_t
			var drop_pos: Vector3 = target_pos + drop_offset
			if ball.is_inside_tree():
				ball.global_position = drop_pos
			else:
				ball.position = drop_pos
			ball.rotate_x(-4.0 * delta)

		keep.append(entry)
	_active_balls = keep


func _clear_active_balls() -> void:
	for entry: Dictionary in _active_balls:
		var node_var: Variant = entry.get("node", null)
		if node_var is Node and is_instance_valid(node_var as Node):
			(node_var as Node).queue_free()
	_active_balls.clear()


func _create_basketball_mesh() -> MeshInstance3D:
	var inst: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.125
	sphere.height = 0.25
	sphere.radial_segments = 16
	sphere.rings = 10
	inst.mesh = sphere
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.42, 0.10, 1.0)
	mat.roughness = 0.62
	inst.material_override = mat

	var seam: MeshInstance3D = MeshInstance3D.new()
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = 0.122
	ring.outer_radius = 0.129
	ring.rings = 18
	ring.ring_segments = 6
	seam.mesh = ring
	var seam_mat: StandardMaterial3D = StandardMaterial3D.new()
	seam_mat.albedo_color = Color(0.10, 0.08, 0.07, 1.0)
	seam_mat.roughness = 0.85
	seam.material_override = seam_mat
	inst.add_child(seam)
	return inst


func _lock_player_if_needed() -> void:
	if _player != null and is_instance_valid(_player):
		_player.set("input_locked", true)
		_locked_player_by_us = true


func _unlock_player_if_needed() -> void:
	if _locked_player_by_us and _player != null and is_instance_valid(_player):
		_player.set("input_locked", false)
	_locked_player_by_us = false
