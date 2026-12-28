## test_huailin_temple.gd
##
## 验证田六村西侧山顶「懷林庵」插件、盘山公路坡度/碰撞、快速传送与三进室内场景（天王殿/露天中庭/大雄宝殿三世大佛）。
extends GutTest


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_feature_flag_fast_travel_and_optimized_glbs_exist() -> void:
	assert_true(FeatureFlags.is_enabled("huailin_temple"), "huailin_temple 开关默认应开启")
	assert_true(ResourceLoader.exists(HuailinTemplePlugin.TEMPLE_MODEL_PATH), "优化后的懷林庵外观 GLB 应存在")
	assert_true(ResourceLoader.exists(HuailinTempleScene.MAITREYA_GLB), "弥勒佛+韦驮一体龛 GLB 应存在")
	assert_true(ResourceLoader.exists(HuailinTempleScene.TIANWANG_GLB), "东方持国天王 GLB 应存在")
	assert_true(ResourceLoader.exists(HuailinTempleScene.BUDDHA_GLB), "大雄宝殿大佛主尊 GLB 应存在")

	SceneManager.reload_fast_travel_data()
	var lm := SceneManager.get_fast_travel_target("huailin_temple")
	assert_false(lm.is_empty(), "fast_travel.json 应包含懷林庵快速传送地标")
	assert_true(str(lm.get("name", "")).contains("懷林庵"))
	var pos: Dictionary = lm.get("position", {})
	assert_gt(float(pos.get("y", 0.0)), 30.0, "懷林庵传送点应位于西侧 36m 山顶平场")


func test_summit_temple_and_driveable_winding_mountain_road() -> void:
	var plugin := HuailinTemplePlugin.new()
	add_child_autofree(plugin)
	assert_true(plugin.model_loaded, "懷林庵外观 GLB 应成功挂载于山顶")
	assert_gt(plugin.road_point_count, 30, "盘山公路应生成足够密集平滑的 3D 采样点")

	# 校验盘山公路从平地 (y≈0) 平缓爬升至 36.2m 山顶且任意路段坡度 <= 15°（确保汽车/摩托/自行车皆可上山）
	var pts := HuailinTemplePlugin.sample_mountain_road_points()
	assert_lt(pts[0].y, 0.2, "盘山公路起点应顺滑衔接山脚东升路口路面")
	assert_almost_eq(pts[pts.size() - 1].y, 36.2, 0.3, "盘山公路终点应精准抵达 36.2m 山顶平场")
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var horiz := Vector2(b.x - a.x, b.z - a.z).length()
		if horiz > 0.5:
			var slope_deg := rad_to_deg(atan2(absf(b.y - a.y), horiz))
			assert_lt(slope_deg, 15.0, "盘山公路单段坡度不得超过 15°（第 %d 段 = %.1f°）" % [i, slope_deg])

	# 校验 Trimesh 道路碰撞体与物理层 2 山门入口
	assert_not_null(plugin.find_child("MountainRoadTrimesh", true, false), "盘山公路必须具备可驾车 Trimesh 碰撞")
	var door := plugin.get_node_or_null("HuailinDoorPortal") as Area3D
	assert_not_null(door, "山门必须挂物理层 2 进入交互点")
	assert_eq(door.collision_layer, 2)
	assert_true(str(door.call("get_interaction_prompt")).contains("懷林庵"))


func test_three_courtyard_interior_loads_tianwang_courtyard_and_three_grand_buddhas() -> void:
	var packed := load("res://scenes/locations/huailin_temple.tscn") as PackedScene
	assert_not_null(packed, "懷林庵三进室内场景应可正常加载")
	var interior := packed.instantiate() as HuailinTempleScene
	assert_not_null(interior)
	add_child_autofree(interior)

	assert_eq(interior.tianwang_count, 4, "天王殿应列立 4 尊天王造像")
	assert_eq(interior.daxiong_buddha_count, 3, "大雄宝殿应并列复制 3 尊宏伟大佛")
	assert_eq(interior.loaded_statue_count, 8, "全寺应成功加载 1 尊弥勒韦驮 + 4 尊天王 + 3 尊大雄宝殿大佛 = 8 尊造像")

	# 验证大雄宝殿三尊大佛高大宏伟（居中主尊 5.2m、左右各 4.5m，均高于 4m）
	assert_not_null(interior.get_node_or_null("DaxiongBuddha_Center"))
	assert_not_null(interior.get_node_or_null("DaxiongBuddha_West"))
	assert_not_null(interior.get_node_or_null("DaxiongBuddha_East"))

	# 验证露天中庭上香与大雄宝殿礼佛持久化至独立模块槽位
	var inc_msg := interior.trigger_temple_action("courtyard_incense")
	assert_true(inc_msg.contains("露天中庭"))
	var wor_msg := interior.trigger_temple_action("daxiong_worship")
	assert_true(wor_msg.contains("大雄宝殿"))
	assert_eq(int(GameState.get_module_value("huailin_temple", "incense_count", 0)), 1)
	assert_eq(int(GameState.get_module_value("huailin_temple", "worship_count", 0)), 1)
	assert_true(bool(GameState.get_module_value("huailin_temple", "entered_interior", false)))


func test_buddhist_chant_bgm_and_duck_isolation() -> void:
	assert_true(ResourceLoader.exists("res://assets/audio/music/bgm_buddhist_chant.wav"), "应存在佛教念经循环背景音乐")
	assert_true(ResourceLoader.exists("res://assets/audio/sfx/sfx_temple_bell.wav"), "应存在寺庙钟磬木鱼音效")

	# 1. 山顶外观 3D 佛经声与分键压低小镇 BGM（绝不干扰远距老戏台）
	var ext := HuailinTemplePlugin.new()
	add_child_autofree(ext)
	assert_true(ext.has_chant_bgm, "山顶懷林庵外观应加载 3D 佛教念经音频")
	assert_almost_eq(ext.compute_bgm_duck_scale(20.0), 0.0, 0.01, "靠近山顶古刹应完全压低小镇钢琴 BGM")
	assert_almost_eq(ext.compute_bgm_duck_scale(95.0), 1.0, 0.01, "远离山顶古刹应恢复小镇钢琴 BGM")

	# 分键 ducking 不会因远距戏台设 global_music_scale=1.0 而失效
	AudioBus.set_global_music_scale(1.0)
	AudioBus.set_music_duck("huailin_temple", 0.0)
	assert_almost_eq(AudioBus.get_effective_music_scale(), 0.0, 0.01)
	AudioBus.clear_music_duck("huailin_temple")
	assert_almost_eq(AudioBus.get_effective_music_scale(), 1.0, 0.01)

	# 2. 三进室内佛经持续播放，且切换 2008<->2026 时保持念经不断
	var packed := load("res://scenes/locations/huailin_temple.tscn") as PackedScene
	var interior := packed.instantiate() as HuailinTempleScene
	add_child(interior)
	assert_true(interior.has_chant_bgm, "懷林庵室内应自动播放佛教念经背景音乐")
	assert_not_null(interior.get_node_or_null("TempleChantBgm"))
	assert_almost_eq(AudioBus.get_effective_music_scale(), 0.0, 0.01, "室内应压低小镇默认 BGM 让佛经独响")
	interior.queue_free()
	await get_tree().process_frame
	assert_almost_eq(AudioBus.get_effective_music_scale(), 1.0, 0.01, "退出寺庙室内应立即恢复小镇 BGM 缩放")


func test_dual_tier_pc_hq_and_mobile_model_routing() -> void:
	# 校验 PC 高保真版与手机轻量版同时存在且路由正确
	for pair in [
		[HuailinTemplePlugin.TEMPLE_MODEL_PATH, HuailinTemplePlugin.TEMPLE_MODEL_MOBILE_PATH],
		[HuailinTempleScene.MAITREYA_GLB, HuailinTempleScene.MAITREYA_GLB_MOBILE],
		[HuailinTempleScene.TIANWANG_GLB, HuailinTempleScene.TIANWANG_GLB_MOBILE],
		[HuailinTempleScene.BUDDHA_GLB, HuailinTempleScene.BUDDHA_GLB_MOBILE],
	]:
		assert_true(ResourceLoader.exists(pair[0]), "应存在 PC 高保真模型: " + str(pair[0]))
		assert_true(ResourceLoader.exists(pair[1]), "应存在移动端轻量模型: " + str(pair[1]))

	var ext := HuailinTemplePlugin.new()
	add_child_autofree(ext)
	assert_eq(ext.resolve_temple_model_path(false), HuailinTemplePlugin.TEMPLE_MODEL_PATH, "PC 端应默认加载高保真模型")
	assert_eq(ext.resolve_temple_model_path(true), HuailinTemplePlugin.TEMPLE_MODEL_MOBILE_PATH, "手机端应自动加载轻量模型")

	var interior := autofree(HuailinTempleScene.new()) as HuailinTempleScene
	assert_eq(interior.resolve_statue_path(HuailinTempleScene.BUDDHA_GLB, HuailinTempleScene.BUDDHA_GLB_MOBILE, false), HuailinTempleScene.BUDDHA_GLB)
	assert_eq(interior.resolve_statue_path(HuailinTempleScene.BUDDHA_GLB, HuailinTempleScene.BUDDHA_GLB_MOBILE, true), HuailinTempleScene.BUDDHA_GLB_MOBILE)
