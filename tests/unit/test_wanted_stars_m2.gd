## test_wanted_stars_m2.gd
##
## 2008 熊孩子星级 M2 单元测试：实体追击 NPC（看瓜大爷 / 妈妈）+ 《西瓜田大作战》闭环。
extends GutTest

var _sys: WantedStarsSystem = null
var _heist: MelonHeistController = null


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()

	_sys = WantedStarsSystem.new()
	_sys.set_era("2008")
	add_child_autofree(_sys)

	_heist = MelonHeistController.new()
	add_child_autofree(_heist)
	_heist.bind_system(_sys)


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_keeper_and_mom_activation_thresholds() -> void:
	var keeper := WantedChaserNpc.new()
	keeper.setup(_sys, "keeper", Vector3(0.0, 0.0, 0.0))
	add_child_autofree(keeper)

	var mom := WantedChaserNpc.new()
	mom.setup(_sys, "mom", Vector3(10.0, 0.0, 0.0))
	add_child_autofree(mom)

	# 1 星：都不追
	_sys.report_mischief("firecracker_scare")
	assert_eq(_sys.stars, 1)
	keeper.step_ai(0.1, Vector3(5.0, 0.0, 0.0), false)
	mom.step_ai(0.1, Vector3(5.0, 0.0, 0.0), false)
	assert_eq(keeper.state, WantedChaserNpc.ChaserState.PATROL, "1 星时看瓜大爷应保持巡逻")
	assert_eq(mom.state, WantedChaserNpc.ChaserState.PATROL, "1 星时妈妈应保持巡逻")

	# 2 星：大爷追击，妈妈仍未出动
	_sys.report_mischief("steal_melon", 14.0)
	assert_eq(_sys.stars, 2)
	var k_vel := keeper.step_ai(0.1, Vector3(6.0, 0.0, 0.0), false)
	mom.step_ai(0.1, Vector3(6.0, 0.0, 0.0), false)
	assert_eq(keeper.state, WantedChaserNpc.ChaserState.CHASE, "2 星应唤醒看瓜大爷追击")
	assert_gt(k_vel.x, 0.5, "看瓜大爷应朝玩家方向移动")
	assert_eq(mom.state, WantedChaserNpc.ChaserState.PATROL, "2 星时妈妈不应出动")

	# 3 星：妈妈出动
	_sys.report_mischief("skip_school")
	assert_eq(_sys.stars, 3)
	var m_vel := mom.step_ai(0.1, Vector3(6.0, 0.0, 0.0), false)
	assert_eq(mom.state, WantedChaserNpc.ChaserState.CHASE, "3 星应唤醒妈妈提鸡毛掸子追击")
	assert_lt(m_vel.x, -0.5, "妈妈应朝玩家方向移动")


func test_chaser_respects_safe_zone_and_catches_non_lethally() -> void:
	var keeper := WantedChaserNpc.new()
	keeper.setup(_sys, "keeper", Vector3(0.0, 0.0, 0.0))
	add_child_autofree(keeper)

	_sys.report_mischief("steal_melon") # 2 stars
	keeper.step_ai(0.1, Vector3(8.0, 0.0, 0.0), false)
	assert_eq(keeper.state, WantedChaserNpc.ChaserState.CHASE)

	# 玩家躲进奶奶家/安全屋，大爷停步搜索
	var stop_vel := keeper.step_ai(0.1, Vector3(8.0, 0.0, 0.0), true)
	assert_eq(keeper.state, WantedChaserNpc.ChaserState.SEARCHING, "玩家入安全屋后追击者应进入搜索")
	assert_eq(stop_vel.length(), 0.0, "搜索状态不应闯入安全屋")

	# 若未躲藏且被追上，应触发非致命挨训并清星
	keeper.step_ai(0.1, Vector3(0.8, 0.0, 0.0), false)
	assert_eq(_sys.stars, 0, "追上玩家后应触发挨训并清零星级")
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_caught", 0)), 1)


func test_chaser_suspends_in_2026() -> void:
	var mom := WantedChaserNpc.new()
	mom.setup(_sys, "mom", Vector3(0.0, 0.0, 0.0))
	add_child_autofree(mom)

	_sys.report_mischief("steal_melon")
	_sys.report_mischief("skip_school")
	_sys.set_era("2026")
	var vel := mom.step_ai(0.1, Vector3(3.0, 0.0, 0.0), false)
	assert_eq(mom.state, WantedChaserNpc.ChaserState.SUSPENDED, "2026 年追击 NPC 应挂起")
	assert_eq(vel.length(), 0.0)


func test_melon_heist_full_loop_caught_and_success() -> void:
	var trigger := MischiefTrigger.new()
	trigger.setup(_sys, "steal_melon", Vector3.ZERO)
	trigger.bind_heist(_heist)
	add_child_autofree(trigger)

	# 第一次：抱瓜后被抓 -> 西瓜没收重置
	trigger.on_pickup()
	assert_eq(_heist.phase, MelonHeistController.PHASE_CARRYING, "交互瓜田应进入携瓜逃亡阶段")
	assert_eq(_sys.stars, 2, "抱走大西瓜应触发 2 星追击")
	assert_true(_heist.get_objective_text().contains("西瓜田大作战"))

	_sys.trigger_caught("keeper")
	assert_eq(_heist.phase, MelonHeistController.PHASE_IDLE, "被抓后大作战应温和重置")
	assert_eq(_heist.deliver_melon(), false, "空手不得结算交付")

	# 冷却结束后第二次抱瓜并成功送回秘密基地
	_sys.tick(10.0)
	assert_true(_heist.start_grab(), "重置并过冷却后可再次抱瓜")
	assert_true(_heist.deliver_melon("shared_with_friends"), "携瓜抵达秘密基地应结算成功")
	assert_eq(_heist.phase, MelonHeistController.PHASE_COMPLETED)
	assert_eq(int(GameState.get_module_value("wanted_stars", "melon_heist_wins", 0)), 1)
	assert_eq(str(GameState.get_npc_flag("heist_melon_2008_split", "")), "shared_with_friends", "应写入 2026 可引用旗标")
