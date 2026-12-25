## test_phase3_school_drive.gd
##
## Phase 3 GUT 单元测试：
##   - 东升驾校科目二考核（driving_school_exam）
##   - 张塝中学乒乓球与 Story B《张塝中学的未寄信》（middle_school_campus）
extends GutTest


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_driving_school_json_config_loads() -> void:
	var plugin := DrivingSchoolPlugin.new()
	assert_true(plugin.load_config(), "driving_school.json 应能成功解析")
	var cfg: Dictionary = plugin.get_config()
	assert_eq(str(cfg.get("feature_id", "")), "driving_school_exam")
	assert_eq(str(cfg.get("module_key", "")), "driving_school")
	assert_eq(int(cfg.get("passing_score", 0)), 80)
	var stages: Array = cfg.get("stages", []) as Array
	assert_eq(stages.size(), 3, "科目二应包含 3 个项目")
	plugin.free()


func test_subject2_pass_unlocks_vehicle_and_persists() -> void:
	var plugin := DrivingSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)

	var ctrl: Subject2ExamController = plugin.get_exam_controller()
	assert_not_null(ctrl)
	assert_true(ctrl.start_exam())
	assert_eq(ctrl.score, 100)
	assert_eq(ctrl.stage_index, 0)

	# 扣一次压线 -20，仍达 80 分及格线
	assert_eq(ctrl.record_line_touch(), 80)

	# 顺序通过 3 关共 6 个检查点
	for s_idx in range(3):
		assert_true(ctrl.advance_checkpoint(0), "应通过第 %d 关检查点 0" % s_idx)
		assert_true(ctrl.advance_checkpoint(1), "应通过第 %d 关检查点 1" % s_idx)

	assert_false(ctrl.is_active, "全部检查点完成后应自动结束考试")
	assert_true(ctrl.passed, "80 分应判为通过")
	assert_true(GameState.vehicle_unlocked, "通过科目二后应解锁 vehicle_unlocked")

	var saved: Dictionary = GameState.get_module("driving_school")
	assert_true(bool(saved.get("exam_passed", false)))
	assert_eq(int(saved.get("best_score", 0)), 80)
	assert_eq(int(saved.get("attempts", 0)), 1)
	assert_true(bool(saved.get("story_c_completed", false)))

	# 校验重新实例化可恢复存档
	var fresh := DrivingSchoolPlugin.new()
	add_child_autofree(fresh)
	fresh.setup(null)
	assert_true(fresh.exam_passed)
	assert_eq(fresh.best_score, 80)
	assert_eq(fresh.attempts, 1)


func test_subject2_fail_below_passing_score_does_not_unlock_vehicle() -> void:
	var plugin := DrivingSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)

	var ctrl: Subject2ExamController = plugin.get_exam_controller()
	assert_true(ctrl.start_exam())
	# 压线 2 次：100 -> 80 -> 60 (< 80)
	ctrl.record_line_touch()
	ctrl.record_line_touch()
	assert_eq(ctrl.score, 60)

	# 验证 submit_position 可按坐标触发当前检查点
	var first_cp: Vector3 = ctrl.get_current_checkpoint_pos()
	assert_true(ctrl.submit_position(first_cp), "到达检查点坐标应推进进度")
	assert_false(ctrl.finish_exam(), "60 分应判为挂科")
	assert_false(GameState.vehicle_unlocked, "挂科不得解锁车辆")
	assert_eq(int(GameState.get_module_value("driving_school", "best_score", -1)), 60)
	assert_false(bool(GameState.get_module_value("driving_school", "exam_passed", true)))


func test_subject2_combat_session_guard() -> void:
	GameState.is_combat_session = true
	var plugin := DrivingSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)
	var ctrl: Subject2ExamController = plugin.get_exam_controller()
	ctrl.start_exam()
	for s_idx in range(3):
		ctrl.advance_checkpoint(0)
		ctrl.advance_checkpoint(1)
	assert_true(ctrl.passed)
	assert_false(GameState.vehicle_unlocked, "独立战斗会话下严禁解锁 vehicle_unlocked")
	assert_true(GameState.get_module("driving_school").is_empty(), "独立战斗会话下严禁写入探索模块存档")
	GameState.is_combat_session = false


func test_coach_trigger_layer2_contract() -> void:
	var plugin := DrivingSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)
	var coach: CoachExamTrigger = plugin.get_coach_trigger()
	assert_not_null(coach)
	assert_eq(coach.collision_layer, 2, "张教练交互点必须在物理层 2")
	assert_true(coach.is_non_pickup_interactable())
	assert_true(coach.get_interaction_prompt().contains("科目二"))


func test_middle_school_json_config_loads() -> void:
	var plugin := MiddleSchoolPlugin.new()
	assert_true(plugin.load_config(), "middle_school.json 应能成功解析")
	var cfg: Dictionary = plugin.get_config()
	assert_eq(str(cfg.get("feature_id", "")), "middle_school_campus")
	assert_eq(str(cfg.get("module_key", "")), "middle_school")
	var fb: Array = cfg.get("flashbacks", []) as Array
	assert_true(fb.size() >= 3, "应至少有 3 条教室怀旧闪回")
	plugin.free()


func test_pingpong_rally_hit_miss_and_persistence() -> void:
	var plugin := MiddleSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)

	var pp: PingpongMinigame = plugin.get_pingpong()
	assert_not_null(pp)
	pp.start_rally()
	assert_true(pp.is_active)

	var r1: Dictionary = pp.swing(0.02)
	assert_true(bool(r1.get("hit", false)))
	assert_eq(str(r1.get("quality", "")), "perfect")
	assert_eq(int(r1.get("rally_count", 0)), 1)

	var r2: Dictionary = pp.swing(0.12)
	assert_true(bool(r2.get("hit", false)))
	assert_eq(str(r2.get("quality", "")), "good")
	assert_eq(int(r2.get("rally_count", 0)), 2)

	var r3: Dictionary = pp.swing(0.42)
	assert_false(bool(r3.get("hit", true)))
	assert_eq(str(r3.get("quality", "")), "miss")
	assert_false(pp.is_active, "漏球后应结束本局对拉")

	var saved: Dictionary = GameState.get_module("middle_school")
	assert_eq(int(saved.get("best_rally", 0)), 2)
	assert_eq(int(saved.get("total_hits", 0)), 2)

	# 验证球体位置在 0..1 区间往返震荡
	pp.start_rally()
	pp.step(1.2)
	assert_true(pp.ball_pos >= 0.0 and pp.ball_pos <= 1.0, "乒乓球位置应保持在 0..1 内")


func test_story_b_cross_era_progression_and_persistence() -> void:
	var plugin := MiddleSchoolPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)

	# 未先拿 2026 半张字条时，2008 线索应被门控
	var blocked_2008: Dictionary = plugin.interact_story_step("clue_2008")
	assert_false(bool(blocked_2008.get("ok", true)))

	# 步骤 1：2026 教室半张字条
	var s1: Dictionary = plugin.interact_story_step("note_2026")
	assert_true(bool(s1.get("ok", false)))
	assert_eq(plugin.story_b_stage, 1)
	assert_true(plugin.note_found_2026)

	# 步骤 2：2008 荣誉榜线索
	var s2: Dictionary = plugin.interact_story_step("clue_2008")
	assert_true(bool(s2.get("ok", false)))
	assert_eq(plugin.story_b_stage, 2)
	assert_true(plugin.clue_found_2008)

	# 步骤 3：桥头晚霞终章
	var s3: Dictionary = plugin.interact_story_step("bridge_sunset")
	assert_true(bool(s3.get("ok", false)))
	assert_eq(plugin.story_b_stage, 3)
	assert_true(plugin.story_b_completed)

	# 新实例从 GameState.modules["middle_school"] 完整恢复
	var fresh := MiddleSchoolPlugin.new()
	add_child_autofree(fresh)
	fresh.setup(null)
	assert_eq(fresh.story_b_stage, 3)
	assert_true(fresh.story_b_completed)
	assert_true(fresh.note_found_2026)
	assert_true(fresh.clue_found_2008)
