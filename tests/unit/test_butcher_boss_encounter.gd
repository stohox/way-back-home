## test_butcher_boss_encounter.gd
##
## 原地图「张塝杀猪匠 · 铁牛」接近触发插件与撤离/Boss 分流路由单元测试。
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	CombatArenaScene.pending_launch_mode = ""
	CombatArenaScene.return_scene_path = ""


func after_each() -> void:
	GameState.is_combat_session = false
	CombatArenaScene.pending_launch_mode = ""
	CombatArenaScene.return_scene_path = ""


func test_feature_flag_and_config_load() -> void:
	FeatureFlags.reload()
	assert_true(FeatureFlags.is_enabled("butcher_boss_encounter"), "butcher_boss_encounter 开关应已注册并启用")
	var plugin := ButcherBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup()
	var cfg: Dictionary = plugin.get_config()
	assert_eq(str(cfg.get("boss_id", "")), "butcher_tieniu", "boss_id 应为 butcher_tieniu")
	assert_not_null(plugin.trigger, "应创建 ButcherBossTrigger")
	assert_eq(plugin.trigger.collision_layer, 2, "触发点应位于物理层 2")
	assert_true(plugin.trigger.is_non_pickup_interactable(), "应是非拾取交互物")
	assert_false(plugin.trigger.get_interaction_prompt().is_empty(), "交互提示语不应为空")


func test_proximity_warning_and_launch_metadata() -> void:
	var plugin := ButcherBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup()
	var t: ButcherBossTrigger = plugin.trigger
	var warned := [0]
	var left := [0]
	t.player_warned.connect(func(_msg: String) -> void: warned[0] += 1)
	t.player_left_zone.connect(func() -> void: left[0] += 1)

	# 远离触发区
	t.check_player_distance(t.global_position + Vector3(25.0, 0.0, 0.0))
	assert_eq(warned[0], 0, "远离时不应警告")

	# 进入外圈警告区
	t.check_player_distance(t.global_position + Vector3(6.0, 0.0, 0.0))
	assert_eq(warned[0], 1, "进入外圈应触发一次警告")

	# 离开外圈清除警告
	t.check_player_distance(t.global_position + Vector3(20.0, 0.0, 0.0))
	assert_eq(left[0], 1, "离开外圈应清除警告")

	# 校验启动元数据（不真实切换场景，避免中断测试树）
	var meta: Dictionary = plugin.launch_boss_arena(false)
	assert_eq(str(meta.get("pending_launch_mode", "")), "boss", "应路由至 boss 决战模式")
	assert_eq(str(meta.get("return_scene_path", "")), "res://scenes/world/zhangbang_town.tscn", "退出应返回张塝镇大地图")
	assert_true(GameState.is_combat_session, "启动 Boss 决战必须开启零存档污染隔离")


func test_combat_director_suppress_auto_boss_flag() -> void:
	var director := CombatDirector.new()
	add_child_autofree(director)
	assert_false(director.suppress_auto_boss, "默认不应屏蔽 Boss（兼容原有测试）")
	director.suppress_auto_boss = true
	assert_true(director.suppress_auto_boss, "撤离模式应可屏蔽自动进 Boss")
