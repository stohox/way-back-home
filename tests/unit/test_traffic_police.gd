## test_traffic_police.gd
##
## 2026 乡镇交警 & 驾照扣分插件（M3）单元测试。
extends GutTest

var _sys: TrafficPoliceSystem = null
var _suspended_events: int = 0
var _retake_events: int = 0


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	_suspended_events = 0
	_retake_events = 0

	_sys = TrafficPoliceSystem.new()
	_sys.set_era("2026")
	add_child_autofree(_sys)
	_sys.license_suspended_triggered.connect(func(_msg: String) -> void:
		_suspended_events += 1
	)
	_sys.retake_completed.connect(func(_pts: int) -> void:
		_retake_events += 1
	)


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_era_gating_suspends_in_2008() -> void:
	assert_eq(_sys.current_state, TrafficPoliceSystem.STATE_ACTIVE, "2026 年交警插件应激活")
	_sys.set_era("2008")
	assert_eq(_sys.current_state, TrafficPoliceSystem.STATE_SUSPENDED, "切回 2008 应自动挂起")
	assert_false(_sys.record_violation("speeding"), "2008 年不得记录汽车违章")
	assert_eq(_sys.points_left, 12)


func test_speed_camera_checks_cars_and_exempts_bikes() -> void:
	# 张塝大桥测速区 (-16, 0, -14)，限速 8.5 m/s
	var bridge_pos := Vector3(-16.0, 1.85, -14.0)
	assert_eq(_sys.evaluate_speed_check(bridge_pos, 14.0, "bike"), "", "自行车应豁免测速")
	assert_eq(_sys.evaluate_speed_check(bridge_pos, 6.0, "car"), "", "正常车速不应处罚")
	assert_eq(_sys.evaluate_speed_check(bridge_pos, 12.0, "car"), "speeding", "汽车超速应触发抓拍")
	assert_eq(_sys.points_left, 9, "超速应扣 3 分")
	assert_eq(_sys.total_fines, 100, "超速应罚款 100 元")
	# 冷却期内不重复罚
	assert_eq(_sys.evaluate_speed_check(bridge_pos, 15.0, "car"), "", "冷却期内不应重复抓拍")


func test_twelve_points_suspends_and_retake_restores() -> void:
	assert_true(_sys.record_violation("reckless_driving")) # -4 -> 8
	assert_true(_sys.record_violation("speeding"))         # -3 -> 5
	assert_true(_sys.record_violation("wrong_way"))        # -3 -> 2
	assert_true(_sys.record_violation("sidewalk"))         # -2 -> 0
	assert_eq(_sys.points_left, 0)
	assert_true(_sys.license_suspended, "扣满 12 分应暂扣驾照")
	assert_eq(_suspended_events, 1, "应派发吊销/暂扣事件")
	assert_eq(int(GameState.get_module_value("traffic_police", "points_left", -1)), 0)

	# 验证东升驾校重考交互点（物理层 2 契约）
	var desk := RetakeDeskTrigger.new()
	desk.setup(_sys, Vector3.ZERO)
	add_child_autofree(desk)
	assert_eq(desk.collision_layer, 2, "补考处必须在物理层 2")
	assert_true(desk.is_non_pickup_interactable())
	assert_true(desk.get_interaction_prompt().contains("重考科目二"))

	desk.on_pickup()
	assert_eq(_sys.points_left, 12, "重考后应恢复 12 分")
	assert_false(_sys.license_suspended, "重考后应解除暂扣")
	assert_eq(_retake_events, 1)
	assert_eq(int(GameState.get_module_value("traffic_police", "retakes_count", 0)), 1)


func test_module_persistence_reloads_cleanly() -> void:
	_sys.record_violation("stall_bump") # -3, ¥200
	var fresh := TrafficPoliceSystem.new()
	fresh.set_era("2026")
	add_child_autofree(fresh)
	assert_eq(fresh.points_left, 9, "新实例应从 modules['traffic_police'] 恢复分数")
	assert_eq(fresh.total_fines, 200, "新实例应恢复累计罚款")
	assert_eq(fresh.violations_count, 1)
