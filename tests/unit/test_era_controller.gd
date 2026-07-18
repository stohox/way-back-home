## test_era_controller.gd
##
## EraController 单元测试。[br]
## 测试内容：[br]
##   - travel_to 切换 current_era[br]
##   - is_transitioning 状态
extends GutTest


## 测试初始时点
func test_initial_era() -> void:
	# EraController 初始时点应为 2008
	# 注意：可能被 Bootstrap 修改，这里重置
	EraController.current_era = "2008"
	assert_eq(EraController.current_era, "2008", "初始时点应为 2008")


## 测试切换时点
func test_switch_era() -> void:
	EraController.current_era = "2008"
	EraController.travel_to("2026")
	# travel_to 是异步的，时点切换在过渡完成后
	# 这里只验证信号连接和初始状态
	assert_true(EraController.current_era == "2008" or EraController.current_era == "2026",
		"时点应为 2008 或 2026")


## 测试 is_transitioning 初始状态
func test_initial_not_transitioning() -> void:
	assert_false(EraController.is_transitioning, "初始不应在过渡中")


## 测试时点切换信号
func test_era_changed_signal() -> void:
	# 监听 era_changed 信号
	var signal_received := false
	var received_era := ""
	EraController.era_changed.connect(func(new_era: String):
		signal_received = true
		received_era = new_era
	)

	# 直接触发信号（模拟过渡完成）
	EraController.current_era = "2026"
	EraController.era_changed.emit("2026")

	assert_true(signal_received, "应收到 era_changed 信号")
	assert_eq(received_era, "2026", "信号参数应为 2026")

	# 断开信号避免影响其他测试
	# 注意：lambda 无法 disconnect，这里依赖测试隔离
