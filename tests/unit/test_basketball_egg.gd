## test_basketball_egg.gd
##
## 校园篮球场「坤坤」1v1 投篮彩蛋插件单元测试。
extends GutTest

var _plugin: BasketballEggPlugin = null
var _ctrl: BasketballDuelController = null
var _quips: Array[String] = []
var _shots: Array[Dictionary] = []
var _finished_results: Array[Dictionary] = []


class DummyPlayer extends CharacterBody3D:
	var input_locked: bool = false


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	_quips.clear()
	_shots.clear()
	_finished_results.clear()


func _mount_plugin(player_ref: CharacterBody3D = null) -> void:
	_plugin = BasketballEggPlugin.new()
	add_child_autofree(_plugin)
	_plugin.setup(player_ref)
	_ctrl = _plugin.get_controller()
	_ctrl.set_rng_seed(20080808)
	_ctrl.quip_triggered.connect(func(_speaker: String, text: String) -> void:
		_quips.append(text)
	)
	_ctrl.shot_evaluated.connect(func(shooter: String, made: bool, swish: bool, pts: int, label: String) -> void:
		_shots.append({"shooter": shooter, "made": made, "swish": swish, "points": pts, "label": label})
	)
	_ctrl.duel_finished.connect(func(result: Dictionary) -> void:
		_finished_results.append(result)
	)


func test_config_json_loaded_with_expected_fields() -> void:
	_mount_plugin()
	var cfg: Dictionary = _plugin.get_config()
	assert_eq(str(cfg.get("feature_id", "")), "kunkun_basketball", "feature_id 应为 kunkun_basketball")
	assert_eq(str(cfg.get("module_key", "")), "basketball_egg", "module_key 应为 basketball_egg")
	assert_almost_eq(_plugin.get_court_center().x, 158.0, 0.01, "球场中心 X 应为 158.0")
	assert_almost_eq(_plugin.get_court_center().y, 0.05, 0.01, "球场中心 Y 应为 0.05")
	assert_almost_eq(_plugin.get_court_center().z, 132.0, 0.01, "球场中心 Z 应为 132.0")
	assert_almost_eq(_ctrl.get_duration_sec(), 60.0, 0.01, "对决时长应为 60 秒")
	assert_eq(_ctrl.get_green_zone(), Vector2(0.66, 0.80), "绿区窗口应为 [0.66, 0.80]")
	var reward: Dictionary = _ctrl.get_reward_info()
	assert_eq(str(reward.get("badge_id", "")), "practice_25_badge", "徽章 ID 应为 practice_25_badge")
	assert_eq(str(reward.get("badge_name", "")), "练习两年半纪念篮球徽章", "徽章名称应匹配")


func test_evaluate_shot_green_zone_swish_make_and_miss() -> void:
	_mount_plugin()

	var swish_2pt: Dictionary = _ctrl.evaluate_shot(0.73, false)
	assert_true(bool(swish_2pt.get("made", false)), "绿区中投应命中")
	assert_true(bool(swish_2pt.get("swish", false)), "绿区应判定为空心")
	assert_eq(int(swish_2pt.get("points", 0)), 3, "中投空心应含 +1 奖励分 = 3 分")

	var swish_3pt: Dictionary = _ctrl.evaluate_shot(0.66, true)
	assert_true(bool(swish_3pt.get("swish", false)), "绿区下界 0.66 应判定为空心")
	assert_eq(int(swish_3pt.get("points", 0)), 4, "三分空心应含 +1 奖励分 = 4 分")

	var normal_make_low: Dictionary = _ctrl.evaluate_shot(0.60, false)
	assert_true(bool(normal_make_low.get("made", false)), "0.60 应常规命中")
	assert_false(bool(normal_make_low.get("swish", true)), "0.60 不应为空心")
	assert_eq(int(normal_make_low.get("points", 0)), 2, "中投常规命中应为 2 分")

	var normal_make_high: Dictionary = _ctrl.evaluate_shot(0.85, true)
	assert_true(bool(normal_make_high.get("made", false)), "0.85 应常规命中")
	assert_false(bool(normal_make_high.get("swish", true)), "0.85 不应为空心")
	assert_eq(int(normal_make_high.get("points", 0)), 3, "三分常规命中应为 3 分")

	var miss_short: Dictionary = _ctrl.evaluate_shot(0.30, false)
	assert_false(bool(miss_short.get("made", true)), "0.30 应力度过轻打铁")
	assert_eq(int(miss_short.get("points", -1)), 0, "打铁得分应为 0")

	var miss_long: Dictionary = _ctrl.evaluate_shot(0.96, true)
	assert_false(bool(miss_long.get("made", true)), "0.96 应力度过猛砸筐")
	assert_eq(int(miss_long.get("points", -1)), 0, "砸筐得分应为 0")


func test_duel_timer_ai_scoring_and_player_win_unlocks_badge() -> void:
	var dummy: DummyPlayer = DummyPlayer.new()
	add_child_autofree(dummy)
	_mount_plugin(dummy)

	assert_true(_ctrl.start_duel(), "应成功开始对决")
	assert_true(dummy.input_locked, "对决期间应锁定玩家移动输入")
	assert_gt(_quips.size(), 0, "开场应触发坤坤台词")

	# 玩家多次绿区三分空心确保高分获胜
	_ctrl.set_three_point_mode(true)
	for i: int in range(12):
		var res: Dictionary = _ctrl.release_shot(0.73)
		assert_true(bool(res.get("swish", false)))
		_ctrl.step_simulation(5.1)

	assert_eq(_ctrl.state, BasketballDuelController.STATE_FINISHED, "60s 耗尽后应自动结算")
	assert_false(dummy.input_locked, "结算后应立即恢复玩家输入锁")
	assert_eq(_finished_results.size(), 1, "应发射一次 duel_finished 信号")

	var result: Dictionary = _finished_results[0]
	assert_eq(str(result.get("winner", "")), "player", "高分玩家应获胜")
	assert_gt(_ctrl.kunkun_score, 0, "坤坤 AI 在 60s 内应按照节奏投篮得分")
	assert_true(bool(result.get("badge_unlocked", false)), "获胜应解锁练习两年半纪念篮球徽章")
	assert_true(bool(result.get("newly_unlocked", false)), "首次获胜应标记 newly_unlocked")

	var persisted: Dictionary = GameState.get_module("basketball_egg")
	assert_eq(int(persisted.get("wins", 0)), 1, "应持久化 wins=1")
	assert_eq(int(persisted.get("games_played", 0)), 1, "应持久化 games_played=1")
	assert_eq(int(persisted.get("high_score", 0)), 48, "12 次三分空心应持久化 high_score=48")
	assert_eq(int(persisted.get("perfect_swishes", 0)), 12, "应持久化 perfect_swishes=12")
	assert_true(bool(persisted.get("badge_unlocked", false)), "应持久化 badge_unlocked=true")

	var ai_shot_count: int = 0
	for shot: Dictionary in _shots:
		if str(shot.get("shooter", "")) == "kunkun":
			ai_shot_count += 1
	assert_gt(ai_shot_count, 0, "坤坤 AI 应至少完成多次出手")


func test_player_loss_does_not_unlock_badge_and_records_stats() -> void:
	var dummy: DummyPlayer = DummyPlayer.new()
	add_child_autofree(dummy)
	_mount_plugin(dummy)

	_ctrl.start_duel()
	# 玩家全部打铁（力度 0.1）
	_ctrl.release_shot(0.1)
	_ctrl.step_simulation(60.5)

	assert_eq(_ctrl.state, BasketballDuelController.STATE_FINISHED)
	assert_false(dummy.input_locked, "落败结算后同样应恢复输入锁")
	var result: Dictionary = _ctrl.get_last_result()
	assert_eq(str(result.get("winner", "")), "kunkun", "玩家 0 分应负于坤坤")
	assert_false(bool(result.get("badge_unlocked", true)), "落败不得解锁徽章")

	var persisted: Dictionary = GameState.get_module("basketball_egg")
	assert_eq(int(persisted.get("wins", -1)), 0)
	assert_eq(int(persisted.get("games_played", 0)), 1)
	assert_eq(int(persisted.get("high_score", -1)), 0)
	assert_false(bool(persisted.get("badge_unlocked", true)))


func test_trigger_contract_and_cancel_restores_input() -> void:
	var dummy: DummyPlayer = DummyPlayer.new()
	add_child_autofree(dummy)
	_mount_plugin(dummy)

	var trigger: KunkunCourtTrigger = _plugin.get_trigger()
	assert_not_null(trigger, "插件应挂载 KunkunCourtTrigger")
	assert_eq(trigger.collision_layer, 2, "触发器必须位于物理层 2")
	assert_true(trigger.is_non_pickup_interactable(), "应标记为非拾取交互物")
	assert_true(trigger.get_interaction_prompt().contains("坤坤"), "提示语应包含坤坤")

	trigger.on_pickup()
	assert_true(_ctrl.is_duel_active(), "on_pickup 应启动投篮对决")
	assert_true(dummy.input_locked)

	_ctrl.cancel_duel()
	assert_false(_ctrl.is_duel_active())
	assert_false(dummy.input_locked, "取消对决应立即恢复玩家输入锁")
	assert_eq(_plugin.get_hud().visible, true, "CanvasLayer 本身保持挂载")


func test_combat_session_blocks_module_persistence() -> void:
	_mount_plugin()
	GameState.is_combat_session = true
	_ctrl.start_duel()
	_ctrl.set_three_point_mode(true)
	_ctrl.release_shot(0.73)
	_ctrl.finish_duel()

	var persisted: Dictionary = GameState.get_module("basketball_egg")
	assert_true(persisted.is_empty(), "独立战斗会话隔离下不得写入探索存档 modules['basketball_egg']")
