## 张塝中学「乒乓球对拉」轻量节奏小游戏（PingpongMinigame）
##
## 乒乓球位置在 0.0..1.0 之间往返震荡，玩家在甜蜜区挥拍累计连击并递增球速。
class_name PingpongMinigame
extends Node3D

signal rally_started()
signal ball_updated(ball_pos: float, speed: float, sweet_spot_center: float, good_window: float)
signal hit_result(quality: String, rally_count: int, best_rally: int, timing_offset: float)
signal rally_ended(final_rally: int, best_rally: int, grade: String)
signal stats_changed(best_rally: int, total_hits: int)

var is_active: bool = false
var ball_pos: float = 0.0
var direction: float = 1.0
var ball_speed: float = 0.95
var rally_count: int = 0
var best_rally: int = 0
var total_hits: int = 0
var last_quality: String = ""

var sweet_spot_center: float = 0.5
var perfect_window: float = 0.08
var good_window: float = 0.16
var base_speed: float = 0.95
var speed_increment: float = 0.08
var max_speed: float = 2.4

var _grades: Array = []


func configure(cfg: Dictionary) -> void:
	sweet_spot_center = float(cfg.get("sweet_spot_center", 0.5))
	perfect_window = maxf(0.01, float(cfg.get("perfect_window", 0.08)))
	good_window = maxf(perfect_window, float(cfg.get("good_window", 0.16)))
	base_speed = maxf(0.2, float(cfg.get("base_speed", 0.95)))
	speed_increment = maxf(0.0, float(cfg.get("speed_increment", 0.08)))
	max_speed = maxf(base_speed, float(cfg.get("max_speed", 2.4)))
	var raw_grades: Variant = cfg.get("grades", [])
	_grades = (raw_grades as Array).duplicate(true) if raw_grades is Array else []


func set_saved_stats(p_best_rally: int, p_total_hits: int) -> void:
	best_rally = maxi(0, p_best_rally)
	total_hits = maxi(0, p_total_hits)


func start_rally() -> void:
	is_active = true
	ball_pos = 0.0
	direction = 1.0
	ball_speed = base_speed
	rally_count = 0
	last_quality = ""
	rally_started.emit()
	ball_updated.emit(ball_pos, ball_speed, sweet_spot_center, good_window)


func stop_rally() -> void:
	if not is_active:
		return
	var final_rally: int = rally_count
	is_active = false
	rally_ended.emit(final_rally, best_rally, get_grade(final_rally))


func step(delta: float) -> void:
	if not is_active or delta <= 0.0:
		return
	ball_pos += direction * ball_speed * delta
	if ball_pos >= 1.0:
		ball_pos = 1.0 - (ball_pos - 1.0)
		direction = -1.0
	elif ball_pos <= 0.0:
		ball_pos = -ball_pos
		direction = 1.0
	ball_pos = clampf(ball_pos, 0.0, 1.0)
	ball_updated.emit(ball_pos, ball_speed, sweet_spot_center, good_window)


func _process(delta: float) -> void:
	if is_active:
		step(delta)


func swing(timing_offset_override: float = -999.0) -> Dictionary:
	if not is_active:
		return {
			"hit": false,
			"quality": "inactive",
			"rally_count": rally_count,
			"best_rally": best_rally,
			"total_hits": total_hits,
			"grade": get_grade(rally_count),
			"offset": 1.0,
		}

	var offset: float = absf(timing_offset_override) if timing_offset_override > -900.0 else absf(ball_pos - sweet_spot_center)
	var hit: bool = false
	var quality: String = "miss"

	if offset <= perfect_window:
		hit = true
		quality = "perfect"
		rally_count += 1
		total_hits += 1
		ball_speed = minf(max_speed, ball_speed + speed_increment)
		direction = -direction
	elif offset <= good_window:
		hit = true
		quality = "good"
		rally_count += 1
		total_hits += 1
		ball_speed = minf(max_speed, ball_speed + speed_increment * 0.65)
		direction = -direction

	last_quality = quality

	if hit:
		if rally_count > best_rally:
			best_rally = rally_count
		hit_result.emit(quality, rally_count, best_rally, offset)
		stats_changed.emit(best_rally, total_hits)
		return {
			"hit": true,
			"quality": quality,
			"rally_count": rally_count,
			"best_rally": best_rally,
			"total_hits": total_hits,
			"grade": get_grade(rally_count),
			"offset": offset,
		}

	var final_rally: int = rally_count
	is_active = false
	hit_result.emit("miss", final_rally, best_rally, offset)
	rally_ended.emit(final_rally, best_rally, get_grade(final_rally))
	return {
		"hit": false,
		"quality": "miss",
		"rally_count": final_rally,
		"best_rally": best_rally,
		"total_hits": total_hits,
		"grade": get_grade(final_rally),
		"offset": offset,
	}


func get_grade(rally: int) -> String:
	for entry in _grades:
		if entry is Dictionary:
			var gd: Dictionary = entry as Dictionary
			if rally >= int(gd.get("min_rally", 0)):
				return str(gd.get("label", ""))
	if rally >= 20:
		return "镇校球王"
	if rally >= 10:
		return "课间狠人"
	if rally >= 5:
		return "手感火热"
	if rally >= 1:
		return "初试身手"
	return "拍面打歪了"
