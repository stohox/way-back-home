## test_wanted_stars.gd
##
## 2008 熊孩子版「大人警觉星级」M1 插件单元测试。
extends GutTest

var _sys: WantedStarsSystem = null
var _caught_log: Array = []
var _escaped_log: Array = []


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	_caught_log.clear()
	_escaped_log.clear()

	_sys = WantedStarsSystem.new()
	_sys.set_era("2008")
	add_child_autofree(_sys)
	_sys.player_caught.connect(func(role: String, msg: String, coins: int) -> void:
		_caught_log.append({"role": role, "msg": msg, "coins": coins})
	)
	_sys.escaped.connect(func(prev_stars: int) -> void:
		_escaped_log.append(prev_stars)
	)


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_mischief_escalates_stars_and_respects_cooldown() -> void:
	var added1 := _sys.report_mischief("steal_melon")
	assert_gt(added1, 0.0, "偷摘西瓜应增加热度")
	assert_eq(_sys.stars, 2, "30 热度应升至 2 星（看瓜大爷扫帚追击）")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_ALERTED, "应进入 ALERTED 状态")

	var added_cd := _sys.report_mischief("steal_melon")
	assert_eq(added_cd, 0.0, "冷却中重复触发应被拦截")

	_sys.report_mischief("skip_school")
	assert_eq(_sys.stars, 3, "累计 56 热度应升至 3 星（妈妈鸡毛掸子）")
	assert_eq(int(GameState.get_module_value("wanted_stars", "max_stars_reached", 0)), 3, "应写入 modules['wanted_stars']")


func test_era_switch_to_2026_suspends_pursuit() -> void:
	_sys.report_mischief("steal_melon")
	assert_eq(_sys.stars, 2)

	_sys.set_era("2026")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_SUSPENDED, "切到 2026 应自动挂起追逐")
	assert_eq(_sys.report_mischief("firecracker_scare"), 0.0, "2026 年不得触发熊孩子星级")

	_sys.set_era("2008")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_ALERTED, "切回 2008 应恢复状态")


func test_grandma_house_clears_stars_instantly() -> void:
	_sys.report_mischief("steal_melon")
	_sys.report_mischief("skip_school")
	assert_gte(_sys.stars, 3)

	_sys.enter_safe_zone("grandma_house")
	assert_eq(_sys.stars, 0, "进入奶奶家安全屋应瞬间清零星级")
	assert_eq(_sys.heat, 0.0, "热量应清零")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_CALM)
	assert_eq(_escaped_log.size(), 1, "应派发 escaped 信号")
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_escapes", 0)), 1, "应累计脱身次数")


func test_haystack_accelerates_decay_until_escaped() -> void:
	_sys.report_mischief("firecracker_scare") # 16 heat -> 1 star
	assert_eq(_sys.stars, 1)

	_sys.enter_safe_zone("haystack")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_HIDING, "躲进稻草垛应进入 HIDING")

	# 2.4 * 4.2 = 10.08/s -> 2 秒应清零
	_sys.tick(2.2)
	assert_eq(_sys.stars, 0, "躲进草垛 2.2s 后应成功消星")
	assert_eq(_sys.current_state, WantedStarsSystem.STATE_CALM)
	assert_eq(_escaped_log.size(), 1)


func test_caught_is_non_lethal_and_records_module_stats() -> void:
	_sys.report_mischief("steal_melon")
	_sys.report_mischief("skip_school") # 3 stars -> penalty 2 coins
	var result := _sys.trigger_caught()

	assert_eq(str(result.get("role", "")), "mom", "3 星被抓应为妈妈鸡毛掸子")
	assert_eq(int(result.get("penalty_coins", 0)), 2, "3 星被抓应扣 2 毛零花钱")
	assert_eq(_sys.stars, 0, "挨训后星级应清零")
	assert_eq(_caught_log.size(), 1)
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_caught", 0)), 1)
	assert_eq(int(GameState.get_module_value("wanted_stars", "pocket_coins_lost", 0)), 2)


func test_mischief_trigger_matches_interaction_contract() -> void:
	var trigger := MischiefTrigger.new()
	trigger.setup(_sys, "steal_melon", Vector3.ZERO)
	add_child_autofree(trigger)

	assert_eq(trigger.collision_layer, 2, "胡闹触发器必须位于物理层 2")
	assert_true(trigger.is_non_pickup_interactable(), "应标记为非拾取交互物")
	assert_true(trigger.get_interaction_prompt().contains("偷摘西瓜"), "提示语应包含行为名称")

	trigger.on_pickup()
	assert_eq(_sys.stars, 2, "调用 on_pickup() 应上报胡闹并升星")
