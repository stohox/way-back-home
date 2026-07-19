## test_travel_flow.gd
##
## 穿越完整流程集成测试。[br]
## 测试内容：[br]
##   - 穿越流程：travel_to → 过渡 → 时点切换 → 信号发射[br]
##   - 过渡期间 is_transitioning 状态
extends GutTest

## 信号接收标志
var _ts_received := false
var _ec_received := false
var _te_received := false


## 每个测试前重置 EraController
func before_each() -> void:
	EraController.is_transitioning = false
	EraController.current_era = "2008"
	EraController.travel_count = 0
	_ts_received = false
	_ec_received = false
	_te_received = false


## transition_started 信号回调
func _on_transition_started() -> void:
	_ts_received = true


## era_changed 信号回调
func _on_era_changed(_new_era: String) -> void:
	_ec_received = true


## transition_ended 信号回调
func _on_transition_ended() -> void:
	_te_received = true


## 测试穿越流程
func test_travel_flow() -> void:
	EraController.current_era = "2008"
	assert_false(EraController.is_transitioning, "初始不应在过渡中")

	# 连接信号（使用对象方法）
	var ts_callable := Callable(self, "_on_transition_started")
	var ec_callable := Callable(self, "_on_era_changed")
	var te_callable := Callable(self, "_on_transition_ended")
	EraController.transition_started.connect(ts_callable)
	EraController.era_changed.connect(ec_callable)
	EraController.transition_ended.connect(te_callable)

	# 触发穿越
	var ok := EraController.travel_to("2026")
	assert_true(ok, "travel_to 应返回 true")
	assert_true(EraController.is_transitioning, "应处于过渡中")

	# 等待穿越完成（过渡动画约 1 秒，headless 模式下无 TransitionOverlay 用 timer）
	await wait_seconds(2.0)

	assert_true(_ts_received, "应收到 transition_started 信号")
	assert_true(_ec_received, "应收到 era_changed 信号")
	assert_true(_te_received, "应收到 transition_ended 信号")
	assert_eq(EraController.current_era, "2026", "穿越后时点应为 2026")
	assert_false(EraController.is_transitioning, "穿越完成后不应在过渡中")

	# 断开信号
	EraController.transition_started.disconnect(ts_callable)
	EraController.era_changed.disconnect(ec_callable)
	EraController.transition_ended.disconnect(te_callable)


## 测试穿越到相同时点不触发
func test_travel_to_same_era() -> void:
	EraController.current_era = "2008"
	var ok := EraController.travel_to("2008")
	assert_false(ok, "穿越到相同时点应返回 false")
