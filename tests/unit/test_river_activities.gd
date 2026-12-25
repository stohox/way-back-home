## test_river_activities.gd
##
## 桥西 & 张塝大河完整玩法插件（river_activities）单元测试。
extends GutTest

var _plugin: RiverActivitiesPlugin = null
var _player: CharacterBody3D = null


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()

	_player = CharacterBody3D.new()
	_player.add_to_group("player")
	_player.set_meta("is_mock", true)
	var player_script := GDScript.new()
	player_script.source_code = "extends CharacterBody3D\nvar input_locked: bool = false\n"
	player_script.reload()
	_player.set_script(player_script)
	add_child_autofree(_player)

	_plugin = RiverActivitiesPlugin.new()
	_plugin.set_era("2008")
	add_child_autofree(_plugin)
	_plugin.setup(_player)


func test_json_config_loads_required_data() -> void:
	var cfg: Dictionary = _plugin.get_config()
	assert_false(cfg.is_empty(), "应成功加载 data/river_activities.json")
	var locs: Dictionary = cfg.get("locations", {}) as Dictionary
	var qiaoxi: Array = locs.get("qiaoxi_riverbank", []) as Array
	var lookout: Array = locs.get("zhangbang_lookout", []) as Array
	assert_eq(qiaoxi.size(), 3, "桥西河岸坐标应为 3 维")
	assert_eq(lookout.size(), 3, "张塝大桥眺望台坐标应为 3 维")

	var table: Array = _plugin.fishing_game.get_fish_table()
	assert_eq(table.size(), 5, "鱼获表应包含 5 类目标")
	var names: Array[String] = []
	for raw in table:
		var entry: Dictionary = raw as Dictionary
		names.append(str(entry.get("name", "")))
	assert_true("鲫鱼" in names, "应包含 鲫鱼")
	assert_true("草鱼" in names, "应包含 草鱼")
	assert_true("白条" in names, "应包含 白条")
	assert_true("老胶鞋" in names, "应包含 老胶鞋")
	assert_true("2008玻璃弹珠" in names, "应包含 2008玻璃弹珠")


func test_stone_skipping_physics_is_deterministic() -> void:
	var zero_throw: int = StoneSkippingGame.compute_skips(0.02, 0.0)
	var sweet_spot: int = StoneSkippingGame.compute_skips(0.74, 0.0)
	var weak_throw: int = StoneSkippingGame.compute_skips(0.22, 0.0)
	var bad_angle: int = StoneSkippingGame.compute_skips(0.74, 0.55)
	var extreme_angle: int = StoneSkippingGame.compute_skips(0.74, 1.0)

	assert_eq(zero_throw, 0, "过轻力度应沉底 0 漂")
	assert_eq(sweet_spot, 9, "最佳力度 0.74 + 正角度应打出满分 9 漂")
	assert_gt(sweet_spot, weak_throw, "最佳力度跳数应大于弱力度")
	assert_lt(bad_angle, sweet_spot, "偏角投掷跳数应低于正角度")
	assert_eq(extreme_angle, 0, "极限偏角应直接沉底")


func test_stone_skipping_persists_best_and_restores_input_lock() -> void:
	var game: StoneSkippingGame = _plugin.skipping_game
	assert_false(bool(_player.get("input_locked")))

	game.start_game()
	assert_true(bool(_player.get("input_locked")), "进入打水漂应锁定玩家输入")

	game.begin_charge()
	var s1: int = game.release_throw(0.35)
	assert_gt(s1, 0)
	assert_eq(game.get_best_skips(), s1)

	var s2: int = game.release_throw(0.74)
	assert_eq(s2, 9)
	assert_eq(game.get_best_skips(), 9, "应刷新最佳纪录为 9 漂")
	assert_eq(game.get_total_skips(), s1 + s2, "应累计总跳数")

	assert_eq(int(GameState.get_module_value("river_activities", "best_skips", 0)), 9)
	assert_eq(int(GameState.get_module_value("river_activities", "total_skips", 0)), s1 + s2)

	game.end_game()
	assert_false(bool(_player.get("input_locked")), "退出打水漂应恢复玩家输入")


func test_fishing_cast_bite_reel_and_dex_persistence() -> void:
	var fg: RiverFishingGame = _plugin.fishing_game
	fg.start_game()
	assert_true(bool(_player.get("input_locked")), "垂钓时应锁定玩家输入")

	assert_true(fg.cast_line(5.0), "应能成功甩竿")
	assert_eq(fg.get_state(), RiverFishingGame.STATE_WAITING)

	assert_true(fg.trigger_bite_for_test(), "应能触发咬钩窗口")
	assert_eq(fg.get_state(), RiverFishingGame.STATE_BITE)

	var caught1: Dictionary = fg.reel_in("crucian_carp")
	assert_eq(str(caught1.get("name", "")), "鲫鱼")
	assert_eq(fg.get_total_caught(), 1)
	assert_eq(fg.get_fish_dex().size(), 1)

	fg.cast_line(5.0)
	fg.trigger_bite_for_test()
	var caught2: Dictionary = fg.reel_in("glass_marble_2008")
	assert_eq(str(caught2.get("name", "")), "2008玻璃弹珠")
	assert_eq(fg.get_total_caught(), 2)
	assert_eq(fg.get_fish_dex().size(), 2)
	assert_true(_plugin.is_marble_collected(), "钓到弹珠应置 marble_collected = true")

	assert_eq(int(GameState.get_module_value("river_activities", "fish_caught", 0)), 2)
	assert_true(bool(GameState.get_module_value("river_activities", "marble_collected", false)))

	fg.cancel_fishing()
	assert_false(bool(_player.get("input_locked")), "取消钓鱼应恢复玩家输入")


func test_fishing_bite_window_timeout_misses() -> void:
	var fg: RiverFishingGame = _plugin.fishing_game
	var missed: Array[bool] = [false]
	fg.bite_missed.connect(func() -> void: missed[0] = true)

	fg.start_game()
	fg.cast_line(0.5)
	fg.tick(0.6)
	assert_eq(fg.get_state(), RiverFishingGame.STATE_BITE, "等待超时应进入咬钩状态")
	fg.tick(5.0)
	assert_eq(fg.get_state(), RiverFishingGame.STATE_IDLE, "咬钩窗口超时应回到 IDLE")
	assert_true(missed[0], "超时应派发 bite_missed 信号")
	fg.cancel_fishing()


func test_wading_area_splash_and_cooldown() -> void:
	var wa: RiverWadingArea = _plugin.wading_area
	assert_not_null(wa)
	var before_count: int = wa.splash_count
	wa.trigger_splash_at(Vector3(-52.0, 0.02, -31.8))
	assert_eq(wa.splash_count, before_count + 1, "涉水应触发水花计数")


func test_story_d_2008_to_2026_progression_and_era_gates() -> void:
	assert_eq(_plugin.story_2008_trigger.collision_layer, 2, "2008 小宇触发器应在物理层 2")
	assert_true(_plugin.story_2008_trigger.visible, "2008 年应显示小宇")
	assert_false(_plugin.story_2026_trigger.visible, "2008 年应隐藏周大爷")
	assert_eq(_plugin.story_2026_trigger.collision_layer, 0, "2008 年周大爷触发器应关闭碰撞层")

	var card_2008: Dictionary = _plugin.interact_story_2008()
	assert_eq(str(card_2008.get("speaker", "")), "玩伴小宇")
	assert_true(bool(card_2008.get("can_advance", false)))
	assert_eq(_plugin.advance_story_d(), 1, "推进 2008 对话后 stage 应为 1")

	_plugin.set_era("2026")
	assert_false(_plugin.story_2008_trigger.visible, "2026 年应隐藏小宇")
	assert_true(_plugin.story_2026_trigger.visible, "2026 年应显示周大爷")
	assert_eq(_plugin.story_2026_trigger.collision_layer, 2, "2026 年周大爷触发器应在物理层 2")

	_plugin.mark_marble_collected()
	var card_2026: Dictionary = _plugin.interact_story_2026()
	assert_eq(str(card_2026.get("speaker", "")), "钓鱼周大爷")
	assert_true(str(card_2026.get("body", "")).contains("绿芯玻璃弹珠"), "收集弹珠后应追加周大爷惊喜彩蛋台词")
	assert_eq(_plugin.advance_story_d(), 2, "推进 2026 对话后 stage 应为 2")
	assert_true(_plugin.is_story_d_completed(), "Story D 应标记为已完成")


func test_triggers_match_interaction_contract() -> void:
	var triggers: Array[StoryDRiverTrigger] = [
		_plugin.skipping_trigger,
		_plugin.fishing_trigger,
		_plugin.story_2008_trigger,
		_plugin.story_2026_trigger,
	]
	for t in triggers:
		assert_true(t.is_non_pickup_interactable(), "%s 应为非拾取交互物" % t.name)
		assert_false(t.get_interaction_prompt().is_empty(), "%s 提示语不应为空" % t.name)


func test_plugin_zero_conflict_isolation() -> void:
	var quests_before: Dictionary = GameState.quest_states.duplicate(true)
	GameState.set_module("wanted_stars", {"max_stars_reached": 4}, false)
	GameState.set_module("traffic_police", {"points_left": 9}, false)
	GameState.set_npc_flag("external_flag", "untouched", false)

	_plugin.skipping_game.start_game()
	_plugin.skipping_game.release_throw(0.74)
	_plugin.skipping_game.end_game()
	_plugin.fishing_game.start_game()
	_plugin.fishing_game.cast_line(1.0)
	_plugin.fishing_game.trigger_bite_for_test()
	_plugin.fishing_game.reel_in("whitebait")
	_plugin.fishing_game.cancel_fishing()
	_plugin.interact_story_2008()
	_plugin.advance_story_d()

	assert_eq(int(GameState.get_module_value("wanted_stars", "max_stars_reached", 0)), 4, "不得污染 wanted_stars 分舱")
	assert_eq(int(GameState.get_module_value("traffic_police", "points_left", 0)), 9, "不得污染 traffic_police 分舱")
	assert_eq(str(GameState.get_npc_flag("external_flag", "")), "untouched", "不得污染顶层 npc_flags")
	assert_eq(GameState.quest_states, quests_before, "不得污染顶层 quest_states")
