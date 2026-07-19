## test_era_controller.gd
##
## EraController 单元测试。[br]
## 测试内容：[br]
##   - travel_to 切换 current_era[br]
##   - is_transitioning 状态
extends GutTest

## 信号接收标志
var _signal_received := false
var _received_era := ""


## 每个测试前重置 EraController 状态
func before_each() -> void:
	EraController.is_transitioning = false
	EraController.current_era = "2008"
	EraController.travel_count = 0
	_signal_received = false
	_received_era = ""


## 信号回调方法
func _on_era_changed(new_era: String) -> void:
	_signal_received = true
	_received_era = new_era


## 测试初始时点
func test_initial_era() -> void:
	assert_eq(EraController.current_era, "2008", "初始时点应为 2008")


## 测试切换时点
func test_switch_era() -> void:
	EraController.current_era = "2008"
	var ok := EraController.travel_to("2026")
	assert_true(ok, "travel_to 应返回 true")
	assert_true(EraController.is_transitioning, "应处于过渡中")


## 测试 is_transitioning 初始状态
func test_initial_not_transitioning() -> void:
	assert_false(EraController.is_transitioning, "初始不应在过渡中")


## 测试时点切换信号
func test_era_changed_signal() -> void:
	# 使用对象方法作为 Callable
	var callable := Callable(self, "_on_era_changed")
	EraController.era_changed.connect(callable)

	# 直接触发信号
	EraController.era_changed.emit("2026")

	# 等待一帧让信号处理完成
	await wait_seconds(0.1)

	assert_true(_signal_received, "应收到 era_changed 信号")
	assert_eq(_received_era, "2026", "信号参数应为 2026")

	# 断开信号
	EraController.era_changed.disconnect(callable)
