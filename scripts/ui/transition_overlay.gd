## 穿越过渡覆盖层脚本
##
## 全屏 ColorRect，承载胶片曝光式穿越过渡动画。[br]
## 设计理由：过渡本身就是主题表达，5 阶段胶片曝光契合复古影像风。[br]
## 5 阶段：凝固(0.2s) → 曝光过冲(0.3s) → 黑屏(0.3s) → 显影(0.5s) → 稳定(0.2s)。
extends ColorRect

## 过渡完成信号
signal transition_complete()

## 各阶段时长（秒）
const PHASE_FREEZE := 0.2
const PHASE_OVEREXPOSE := 0.3
const PHASE_BLACK := 0.3
const PHASE_DEVELOP := 0.5
const PHASE_STABLE := 0.2


func _ready() -> void:
	# 初始透明
	color = Color(0, 0, 0, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## 播放完整穿越过渡动画
## 过渡完成后发射 transition_complete 信号
func play_transition() -> void:
	# TODO: 阶段 2 实现完整 5 阶段动画
	# 当前占位：简单淡黑淡白
	GameLogger.info("播放穿越过渡（占位实现）")

	# 淡黑
	var tween := create_tween()
	tween.tween_property(self, "color:a", 1.0, PHASE_BLACK)
	await tween.finished

	# 黑屏期间由 EraController 切换场景内容
	# 此处等待外部切换完成（由调用方控制时序）

	# 淡显
	var tween2 := create_tween()
	tween2.tween_property(self, "color:a", 0.0, PHASE_DEVELOP)
	await tween2.finished

	transition_complete.emit()
