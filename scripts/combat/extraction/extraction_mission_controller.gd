## 撤离突围战三阶段任务状态机（ExtractionMissionController）
##
## 阶段流转：
## - STAGE_1_SUPPLY: 收集全部必需物资（car_key + fuel_can）
## - STAGE_2_CROSS_BRIDGE: 前往桥东市场撤离车辆信标
## - STAGE_3_HOLD_EVAC: 启动引擎并坚守 45.0s
## - VICTORY / FAILED: 计算 S / A / B 评级与战绩汇总
##
## 严格隔离：必须处于 GameState.is_combat_session == true 才允许启动，严禁写入任何探索存档！
class_name ExtractionMissionController
extends Node3D

signal stage_changed(stage_name: String)
signal supply_updated(supply_id: String, collected_map: Dictionary)
signal holdout_progress_changed(elapsed: float, duration: float)
signal stats_updated(summary: Dictionary)
signal mission_finished(victory: bool, rank: String, summary: Dictionary)

enum MissionStage {
	IDLE,
	STAGE_1_SUPPLY,
	STAGE_2_CROSS_BRIDGE,
	STAGE_3_HOLD_EVAC,
	VICTORY,
	FAILED,
}

var stage: MissionStage = MissionStage.IDLE
var required_supplies: Array[String] = ["car_key", "fuel_can"]
var holdout_duration: float = 45.0

var collected_supplies: Dictionary = {}
var elapsed_time: float = 0.0
var holdout_elapsed: float = 0.0
var dog_kills: int = 0
var zombie_kills: int = 0
var headshots: int = 0
var perfect_dodges: int = 0
var fail_reason: String = ""

## 评分与评级阈值（可由 extraction_mode.json 覆盖）
var score_victory_base: int = 500
var score_dog_kill: int = 120
var score_zombie_kill: int = 60
var score_headshot_bonus: int = 40
var score_perfect_dodge_bonus: int = 80
var score_fast_clear_time: float = 115.0
var score_fast_clear_bonus: int = 250
var rank_s_threshold: int = 1200
var rank_a_threshold: int = 800
var rank_b_threshold: int = 0


func configure(config: Dictionary) -> void:
	var stages_raw: Variant = config.get("stages", [])
	if stages_raw is Array:
		for item: Variant in (stages_raw as Array):
			if item is Dictionary:
				var sd: Dictionary = item as Dictionary
				var sid: String = str(sd.get("id", ""))
				if sid == "STAGE_1_SUPPLY":
					var req_raw: Variant = sd.get("required_supplies", [])
					if req_raw is Array and not (req_raw as Array).is_empty():
						required_supplies.clear()
						for r: Variant in (req_raw as Array):
							var r_str: String = str(r)
							if not r_str.is_empty():
								required_supplies.append(r_str)
				elif sid == "STAGE_3_HOLD_EVAC":
					holdout_duration = maxf(1.0, float(sd.get("holdout_duration", holdout_duration)))

	var scoring_raw: Variant = config.get("scoring", {})
	if scoring_raw is Dictionary:
		var sc: Dictionary = scoring_raw as Dictionary
		score_victory_base = int(sc.get("victory_base", score_victory_base))
		score_dog_kill = int(sc.get("dog_kill", score_dog_kill))
		score_zombie_kill = int(sc.get("zombie_kill", score_zombie_kill))
		score_headshot_bonus = int(sc.get("headshot_bonus", score_headshot_bonus))
		score_perfect_dodge_bonus = int(sc.get("perfect_dodge_bonus", score_perfect_dodge_bonus))
		score_fast_clear_time = float(sc.get("fast_clear_time_sec", score_fast_clear_time))
		score_fast_clear_bonus = int(sc.get("fast_clear_bonus", score_fast_clear_bonus))

	var ranks_raw: Variant = config.get("rank_thresholds", {})
	if ranks_raw is Dictionary:
		var rt: Dictionary = ranks_raw as Dictionary
		rank_s_threshold = int(rt.get("S", rank_s_threshold))
		rank_a_threshold = int(rt.get("A", rank_a_threshold))
		rank_b_threshold = int(rt.get("B", rank_b_threshold))


func start_mission() -> bool:
	# 严格隔离校验：非独立战斗会话下拒绝启动，确保零探索存档污染
	if GameState == null or not GameState.is_combat_session:
		push_warning("ExtractionMissionController: 仅允许在 GameState.is_combat_session == true 时启动撤离任务")
		return false

	collected_supplies.clear()
	for sid: String in required_supplies:
		collected_supplies[sid] = false

	elapsed_time = 0.0
	holdout_elapsed = 0.0
	dog_kills = 0
	zombie_kills = 0
	headshots = 0
	perfect_dodges = 0
	fail_reason = ""
	_set_stage(MissionStage.STAGE_1_SUPPLY)
	stats_updated.emit(get_summary())
	return true


func collect_supply(supply_id: String) -> bool:
	if stage != MissionStage.STAGE_1_SUPPLY and stage != MissionStage.STAGE_2_CROSS_BRIDGE:
		return false
	if supply_id.is_empty():
		return false
	if not collected_supplies.has(supply_id):
		return false
	if bool(collected_supplies.get(supply_id, false)):
		return false

	collected_supplies[supply_id] = true
	supply_updated.emit(supply_id, collected_supplies.duplicate())

	if stage == MissionStage.STAGE_1_SUPPLY and has_all_supplies():
		_set_stage(MissionStage.STAGE_2_CROSS_BRIDGE)

	stats_updated.emit(get_summary())
	return true


func reach_evac_zone() -> bool:
	if stage != MissionStage.STAGE_2_CROSS_BRIDGE:
		return false
	if not has_all_supplies():
		return false

	holdout_elapsed = 0.0
	_set_stage(MissionStage.STAGE_3_HOLD_EVAC)
	holdout_progress_changed.emit(holdout_elapsed, holdout_duration)
	stats_updated.emit(get_summary())
	return true


func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	if stage == MissionStage.IDLE or stage == MissionStage.VICTORY or stage == MissionStage.FAILED:
		return

	elapsed_time += delta
	if stage == MissionStage.STAGE_3_HOLD_EVAC:
		holdout_elapsed = minf(holdout_duration, holdout_elapsed + delta)
		holdout_progress_changed.emit(holdout_elapsed, holdout_duration)
		if holdout_elapsed >= holdout_duration:
			_set_stage(MissionStage.VICTORY)
			var final_summary: Dictionary = get_summary()
			stats_updated.emit(final_summary)
			mission_finished.emit(true, str(final_summary.get("rank", "B")), final_summary)


func record_kill(is_dog: bool, is_headshot: bool) -> void:
	if stage == MissionStage.IDLE or stage == MissionStage.VICTORY or stage == MissionStage.FAILED:
		return
	if is_dog:
		dog_kills += 1
	else:
		zombie_kills += 1
	if is_headshot:
		headshots += 1
	stats_updated.emit(get_summary())


func record_perfect_dodge() -> void:
	if stage == MissionStage.IDLE or stage == MissionStage.VICTORY or stage == MissionStage.FAILED:
		return
	perfect_dodges += 1
	stats_updated.emit(get_summary())


func fail_mission(reason: String = "PLAYER_DOWN") -> void:
	if stage == MissionStage.VICTORY or stage == MissionStage.FAILED:
		return
	fail_reason = reason
	_set_stage(MissionStage.FAILED)
	var final_summary: Dictionary = get_summary()
	stats_updated.emit(final_summary)
	mission_finished.emit(false, "F", final_summary)


func stop_mission() -> void:
	stage = MissionStage.IDLE
	stage_changed.emit(get_stage_name())


func has_supply(supply_id: String) -> bool:
	return bool(collected_supplies.get(supply_id, false))


func has_all_supplies() -> bool:
	if required_supplies.is_empty():
		return true
	for sid: String in required_supplies:
		if not bool(collected_supplies.get(sid, false)):
			return false
	return true


func compute_score() -> int:
	var total: int = 0
	if stage == MissionStage.VICTORY:
		total += score_victory_base
		if elapsed_time <= score_fast_clear_time:
			total += score_fast_clear_bonus
	total += dog_kills * score_dog_kill
	total += zombie_kills * score_zombie_kill
	total += headshots * score_headshot_bonus
	total += perfect_dodges * score_perfect_dodge_bonus
	return total


func compute_rank() -> String:
	if stage == MissionStage.FAILED:
		return "F"
	var score: int = compute_score()
	if score >= rank_s_threshold:
		return "S"
	if score >= rank_a_threshold:
		return "A"
	return "B"


func get_stage_name() -> String:
	match stage:
		MissionStage.STAGE_1_SUPPLY:
			return "STAGE_1_SUPPLY"
		MissionStage.STAGE_2_CROSS_BRIDGE:
			return "STAGE_2_CROSS_BRIDGE"
		MissionStage.STAGE_3_HOLD_EVAC:
			return "STAGE_3_HOLD_EVAC"
		MissionStage.VICTORY:
			return "VICTORY"
		MissionStage.FAILED:
			return "FAILED"
		_:
			return "IDLE"


func get_summary() -> Dictionary:
	return {
		"stage": get_stage_name(),
		"victory": stage == MissionStage.VICTORY,
		"failed": stage == MissionStage.FAILED,
		"fail_reason": fail_reason,
		"rank": compute_rank(),
		"score": compute_score(),
		"elapsed_time": elapsed_time,
		"holdout_elapsed": holdout_elapsed,
		"holdout_duration": holdout_duration,
		"supplies_collected": collected_supplies.duplicate(),
		"required_supplies": required_supplies.duplicate(),
		"dog_kills": dog_kills,
		"zombie_kills": zombie_kills,
		"total_kills": dog_kills + zombie_kills,
		"headshots": headshots,
		"perfect_dodges": perfect_dodges,
		"combat_session_isolated": GameState != null and GameState.is_combat_session,
	}


func _set_stage(next_stage: MissionStage) -> void:
	stage = next_stage
	stage_changed.emit(get_stage_name())
