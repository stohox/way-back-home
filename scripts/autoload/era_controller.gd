## 时空管理器 autoload 单例
##
## 维护当前时点状态（2008/2026），执行原地穿越切换。[br]
## 设计理由：方案 A——单一物理空间 + 运行时切换两个时点。[br]
## 穿越流程：过渡启动 → 黑屏期间切换 Era2008/Era2026 visible →
## 切换天空盒/光照/环境音 → 渐显 → 发射 era_changed 信号。
extends Node

## 当前时点（"2008" 或 "2026"）
var current_era: String = "2008"

## 是否正在穿越过渡中（用于锁定玩家输入与场景切换）
var is_transitioning: bool = false

## 穿越冷却时间（秒），同一物件触发后 3 秒内不能再触发
const TRAVEL_COOLDOWN := 3.0

## 当前时点变化信号
signal era_changed(new_era: String)

## 穿越过渡开始信号（玩家输入应锁定）
signal transition_started()

## 穿越过渡结束信号（玩家输入应解锁）
signal transition_ended()

## 穿越次数（用于存档统计）
var travel_count: int = 0

## 上次触发穿越的物件 ID 与时间（用于冷却判断）
var _last_trigger_object_id: String = ""
var _last_trigger_time: float = 0.0


## 执行穿越到指定时点
## [param era] 目标时点（"2008" 或 "2026"）
## [param trigger_object_id] 触发穿越的物件 ID（用于冷却判断）
## [return] 是否成功启动穿越（冷却期内返回 false）
func travel_to(era: String, trigger_object_id: String = "") -> bool:
	if is_transitioning:
		GameLogger.warning("穿越已在进行中，忽略新请求")
		return false
	if era == current_era:
		GameLogger.warning("目标时点与当前时点相同，忽略")
		return false
	# 冷却检查
	if trigger_object_id != "" and trigger_object_id == _last_trigger_object_id:
		var elapsed := Time.get_ticks_msec() / 1000.0 - _last_trigger_time
		if elapsed < TRAVEL_COOLDOWN:
			GameLogger.debug("物件 %s 冷却期内，忽略触发" % trigger_object_id)
			return false

	_last_trigger_object_id = trigger_object_id
	_last_trigger_time = Time.get_ticks_msec() / 1000.0
	is_transitioning = true
	transition_started.emit()

	# TODO: 阶段 2 实现——调用 TransitionOverlay 播放过渡动画
	# 过渡黑屏期间切换场景内容、天空盒、光照、环境音
	# 过渡完成后：
	#   current_era = era
	#   era_changed.emit(era)
	#   travel_count += 1
	#   is_transitioning = false
	#   transition_ended.emit()
	GameLogger.info("穿越到 %s（占位实现，待阶段 2 完善）" % era)
	current_era = era
	travel_count += 1
	era_changed.emit(era)
	is_transitioning = false
	transition_ended.emit()
	return true


## 检查物件是否在冷却期内
## [param object_id] 物件 ID
## [return] 是否在冷却期内
func is_object_in_cooldown(object_id: String) -> bool:
	if object_id != _last_trigger_object_id:
		return false
	var elapsed := Time.get_ticks_msec() / 1000.0 - _last_trigger_time
	return elapsed < TRAVEL_COOLDOWN
