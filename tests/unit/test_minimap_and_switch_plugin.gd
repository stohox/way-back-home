## 验证原神借鉴正式落地插件：TownMinimapPlugin（小地图+Alt光标） & CharacterSwitchPlugin（双端切人+惯性保留）
extends GutTest

var _prev_char_id: String = "default"
var _prev_combat_session: bool = false


func before_each() -> void:
	_prev_char_id = GameState.selected_character_id
	_prev_combat_session = GameState.is_combat_session
	GameState.is_combat_session = false
	GameState.selected_character_id = "default"


func after_each() -> void:
	GameState.is_combat_session = _prev_combat_session
	GameState.set_selected_character(_prev_char_id)


func test_feature_flags_and_ui_tokens() -> void:
	assert_true(FeatureFlags.is_enabled("town_minimap"), "town_minimap 开关应已启用")
	assert_true(FeatureFlags.is_enabled("quick_character_switch_proto"), "quick_character_switch_proto 开关应已启用")
	var cap := UiTokens.make_hud_capsule(12)
	assert_eq(cap.corner_radius_top_left, 12)
	var paper := UiTokens.make_paper_card()
	assert_almost_eq(paper.bg_color.r, 0.94, 0.02, "宣纸详情卡底色应为暖米白")


func test_minimap_loads_geography_and_clicks_open_fullscreen_map() -> void:
	var host := Node3D.new()
	add_child_autofree(host)
	var fake_player := Node3D.new()
	fake_player.name = "Player"
	fake_player.position = Vector3(45.0, 0.0, -14.5)
	host.add_child(fake_player)

	var minimap := TownMinimapPlugin.new()
	host.add_child(minimap)
	minimap.setup(fake_player)

	assert_gt(minimap._river_baked.size(), 10, "小地图应加载真实蕲水河 S 弯采样点")
	assert_gte(minimap._landmarks.size(), 10, "小地图应加载真实地标点位")
	assert_not_null(minimap._click_btn, "小地图应具备可点击打开全图热区")
	assert_not_null(minimap._radar_ctrl, "小地图应创建雷达绘制控件")

	# 模拟 Alt 调出与松开回收（在 headless 下验证状态机不抛错且能清干净）
	minimap._alt_unlocked_mouse = true
	minimap._release_alt_cursor_if_owned()
	assert_false(minimap.is_alt_cursor_active(), "松开 Alt 应清除自有鼠标解锁标记")


func test_character_switch_plugin_pc_slots_inertia_and_isolation() -> void:
	GameState.is_combat_session = true
	var player_ps := load("res://scenes/world/player.tscn") as PackedScene
	var player := player_ps.instantiate() as CharacterBody3D
	add_child_autofree(player)

	var plugin := CharacterSwitchPlugin.new()
	plugin._is_mobile = false
	add_child_autofree(plugin)
	plugin.setup(player)
	plugin._deferred_prewarm()

	# PC 端固定显示全部 3 槽位 + 当前 ◀ 标
	var vis_count := 0
	for cid in GameState.CHARACTER_IDS:
		var btn := plugin._slot_btns[cid] as Button
		if btn != null and btn.visible:
			vis_count += 1
	assert_eq(vis_count, 3, "PC 端右侧应固定显示全部 3 槽位以保持键帽肌肉记忆")
	assert_true((plugin._active_arrows["default"] as Label).visible, "PC 端默认在场角色应显示 ◀ 标")

	# 疾跑中切人继承速度惯性
	player.velocity = Vector3(3.2, 0.0, -4.5)
	assert_true(plugin._request_switch_with_inertia("xiaoying"))
	assert_almost_eq(player.velocity.x, 3.2, 0.001, "疾跑切人必须保留 X 方向速度惯性")
	assert_almost_eq(player.velocity.z, -4.5, 0.001, "疾跑切人必须保留 Z 方向速度惯性")
	assert_true((plugin._active_arrows["xiaoying"] as Label).visible, "切换后 ◀ 标应移至小樱")
	assert_false((plugin._active_arrows["default"] as Label).visible)

	# 冷却期内连按拦截
	assert_false(plugin._request_switch_with_inertia("kunkun"), "0.8s 冷却期内必须拦截")

	# 验证手机端模式只显示后台 2 行
	plugin._is_mobile = true
	plugin._refresh_roster_ui()
	var mob_vis := 0
	for cid in GameState.CHARACTER_IDS:
		var btn := plugin._slot_btns[cid] as Button
		if btn != null and btn.visible:
			mob_vis += 1
	assert_eq(mob_vis, 2, "手机端右侧应隐藏当前在场角色，仅展示后台 2 行")
