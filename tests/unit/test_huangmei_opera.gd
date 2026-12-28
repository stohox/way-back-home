## test_huangmei_opera.gd
##
## 张塝老戏台广场 · 黄梅戏观演插件单元测试（含内置视频播放器与全戏台机位防回归）。
extends GutTest

var _plugin: HuangmeiOperaPlugin = null


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()

	_plugin = HuangmeiOperaPlugin.new()
	add_child_autofree(_plugin)


func after_each() -> void:
	if _plugin != null and _plugin.is_watching:
		_plugin.exit_watch_mode()
	FeatureFlags.clear_overrides()


func test_feature_flag_and_fast_travel_landmark_registered() -> void:
	assert_true(FeatureFlags.is_enabled("huangmei_opera"), "huangmei_opera 开关默认应启用")
	assert_true(FeatureFlags.is_enabled("huangmei_opera", "2008"))
	assert_true(FeatureFlags.is_enabled("huangmei_opera", "2026"))

	SceneManager.reload_fast_travel_data()
	var lm := SceneManager.get_fast_travel_target("opera_plaza")
	assert_false(lm.is_empty(), "fast_travel.json 应包含张塝老戏台广场地标 opera_plaza")
	assert_true(str(lm.get("name", "")).contains("老戏台"))


func test_watch_camera_stays_at_stage_local_space_and_no_stage_screen() -> void:
	# 回归断言：防止再次误用全局 look_at_from_position 把镜头飞到张塝大桥 (0, 3.15, 10.35)
	var xf := _plugin.get_watch_camera_local_transform()
	assert_almost_eq(xf.origin.x, 0.0, 0.05)
	assert_almost_eq(xf.origin.z, 13.8, 0.05, "观演相机局部 Z 应位于古戏台正前方台下")
	var cam_node := _plugin.get_node_or_null("OperaWatchCamera") as Camera3D
	assert_not_null(cam_node)
	assert_almost_eq(cam_node.global_position.x, 110.0, 0.5, "世界 X 必须停在张塝老戏台广场 X=110")
	assert_almost_eq(cam_node.global_position.z, 79.8, 0.5, "世界 Z 必须停在古戏台台下 Z≈79.8")

	# 确认舞台上不再挂载 3D 屏幕
	assert_null(_plugin.get_node_or_null("OperaStageScreen"), "舞台本体应保持干净，不得挂 3D 巨幕")


func test_ancient_opera_stage_glb_walkable_deck_and_area_bgm_only() -> void:
	assert_true(_plugin.using_external_stage_2008, "2008 应加载外部古戏台 GLB")
	assert_true(_plugin.using_external_stage_2026, "2026 应复用外部古戏台 GLB")
	assert_true(_plugin.using_area_bgm, "场景附近背景音乐应加载 nvfuma_erhu.ogg")
	assert_eq(_plugin.area_bgm_path, "res://assets/audio/opera/nvfuma_erhu.ogg")
	assert_false(FileAccess.file_exists("res://assets/video/opera/nvfuma_erhu.ogv"), "nvfuma_erhu.ogv 不应再内置")

	var deck_body := _plugin.get_node_or_null("OperaStageDeckCollider") as StaticBody3D
	assert_not_null(deck_body, "应存在可站立古戏台碰撞体")
	var main_deck := deck_body.get_node_or_null("MainDeckShape") as CollisionShape3D
	assert_not_null(main_deck, "应存在主台面碰撞")
	var box := main_deck.shape as BoxShape3D
	assert_almost_eq(main_deck.position.y + box.size.y * 0.5, 0.93, 0.02, "主台面顶面应与实测古戏台地板 0.93m 齐平")
	assert_not_null(deck_body.get_node_or_null("FrontStairsRamp"), "应存在正面台阶顺滑上台斜坡")
	assert_not_null(deck_body.get_node_or_null("SideStairsRamp"), "应存在东侧台阶顺滑上台斜坡")

	var huadan := _plugin.get_actor("huadan")
	var xiaosheng := _plugin.get_actor("xiaosheng")
	assert_almost_eq(huadan.position.y, 0.93, 0.02, "虞姬脚底应精准贴合古戏台台面")
	assert_almost_eq(xiaosheng.position.y, 0.93, 0.02, "霸王脚底应精准贴合古戏台台面")
	assert_true(huadan.is_using_external_model(), "虞姬应加载外部 GLB 模型")
	assert_true(xiaosheng.is_using_external_model(), "霸王应加载外部 GLB 模型")
	assert_eq(huadan.display_name, "虞姬")
	assert_eq(xiaosheng.display_name, "霸王")
	assert_null(huadan.find_child("WaterSleeveL", true, false), "成品虞姬不应叠加假水袖")
	assert_null(xiaosheng.find_child("OperaHeadpiece", true, false), "成品霸王不应叠加假头冠")

	# 验证青石板广场纹理、多排座椅（18把）、入座 NPC（8人）与空置玩家座位（6个可交互空位）
	var pad_mesh := _plugin.get_node_or_null("OperaPlazaPad/BluestoneSurface") as MeshInstance3D
	assert_not_null(pad_mesh, "老戏台广场应铺设青石板路面")
	var pad_mat := pad_mesh.material_override as StandardMaterial3D
	assert_not_null(pad_mat)
	assert_not_null(pad_mat.albedo_texture, "青石板路面应绑定 albedo 贴图")

	var seats_root := _plugin.get_node_or_null("OperaSeatsRoot") as Node3D
	assert_not_null(seats_root, "应存在多排座椅根节点 OperaSeatsRoot")
	assert_eq(_plugin._seats_count, 18, "应布置 3 排 × 6 把 = 18 把官帽座椅")
	assert_eq(_plugin._seated_npc_count, 8, "应放置 8 名 NPC 坐在座椅上")
	assert_gte(_plugin._seat_triggers.size(), 4, "应保留多个空置座椅供玩家坐着看戏")
	assert_not_null(_plugin.get_node_or_null("OperaBenchTrigger"), "应保留主空座交互点 OperaBenchTrigger")


func test_repertoires_playback_lyrics_and_actor_choreography() -> void:
	var ids := _plugin.get_repertoire_ids()
	assert_eq(ids.size(), 3, "移除民乐视频后应仅加载 3 出内置黄梅戏剧目")
	assert_true("tianxianpei" in ids)
	assert_true("nvfuma" in ids)
	assert_true("liangzhu" in ids)
	assert_false("nvfuma_erhu" in ids, "《女驸马》民乐不应出现在内置剧目列表中")

	for rid in ["tianxianpei", "nvfuma", "liangzhu"]:
		assert_true(_plugin.select_repertoire(rid, false))
		assert_true(_plugin.using_external_audio, "剧目应内置真实 OGG 音轨: " + rid)
		assert_true(_plugin.using_local_video, "剧目应内置真实 OGV 视频: " + rid)

	assert_true(_plugin.select_repertoire("tianxianpei", false))
	var huadan := _plugin.get_actor("huadan")
	var xiaosheng := _plugin.get_actor("xiaosheng")
	assert_not_null(huadan, "台上应存在花旦演员")
	assert_not_null(xiaosheng, "台上应存在小生演员")
	assert_true(huadan.is_singing, "第 1 句应由七仙女开唱")
	assert_false(xiaosheng.is_singing, "第 1 句董永应处于倾听配合状态")

	# 推进至第 2 句（4.8s）-> 切换为董永对唱
	_plugin.tick_performance(4.8)
	assert_eq(_plugin.current_line_index, 1)
	assert_true(xiaosheng.is_singing, "第 2 句应切换为董永主唱")
	assert_eq(xiaosheng.current_pose, OperaPerformer.POSE_DUET_FACE)


func test_watch_mode_builtin_video_toggle_and_persistence() -> void:
	assert_eq(_plugin.current_repertoire_id, "tianxianpei", "老戏台默认开场剧目应为《天仙配》")
	assert_true(_plugin.using_external_audio, "《天仙配》应内置加载 assets/audio/opera/tianxianpei.ogg")
	assert_true(_plugin.using_local_video, "《天仙配》应内置加载 assets/video/opera/tianxianpei.ogv")
	assert_almost_eq(_plugin.compute_bgm_duck_scale(15.0), 0.0, 0.01, "老戏台近距应彻底压低全局 BGM")
	assert_almost_eq(_plugin.compute_bgm_duck_scale(90.0), 1.0, 0.01, "远离老戏台应恢复全局 BGM")

	assert_true(_plugin.enter_watch_mode(), "进入观演模式应成功")
	assert_true(_plugin.is_watching)
	assert_true(_plugin.is_video_overlay_visible, "坐下看戏默认显示内置视频播放窗")

	_plugin.toggle_play_pause()
	assert_true(_plugin.is_paused, "应支持暂停内置视频与音频")
	_plugin.toggle_play_pause()
	assert_false(_plugin.is_paused, "应支持继续播放")

	_plugin.toggle_video_overlay()
	assert_false(_plugin.is_video_overlay_visible, "按 V 可隐藏视频框只看 3D 戏台")
	_plugin.toggle_video_overlay()
	assert_true(_plugin.is_video_overlay_visible)

	var bark := _plugin.applaud()
	assert_false(bark.is_empty())
	assert_eq(_plugin.total_applause, 1)
	assert_eq(int(GameState.get_module_value("huangmei_opera", "total_applause", 0)), 1)

	var area_bgm := _plugin.get_node_or_null("OperaAreaBgm3D") as AudioStreamPlayer3D
	assert_not_null(area_bgm)
	assert_false(area_bgm.playing, "坐下看戏时应停止附近二胡背景音乐避免串音")
	assert_true(_plugin._area_bgm_suspended, "坐下看戏时应标记附近二胡背景音乐已挂起")

	assert_true(_plugin.exit_watch_mode())
	assert_false(_plugin.is_watching)
	assert_false(_plugin._area_bgm_suspended, "离开看戏模式后应恢复附近二胡背景音乐")


func test_procedural_opera_audio_fallback_generates_valid_wav() -> void:
	var info := OperaAudioSynth.get_repertoire_stream({"id": "liangzhu", "bpm": 92, "synth_scale_key": "C_shang"})
	assert_not_null(info.get("stream"), "无外部音频时应生成五声戏曲伴奏兜底流")
	var wav := info.get("stream") as AudioStreamWAV
	assert_not_null(wav)
	assert_gt(wav.data.size(), 10000, "伴奏 WAV 数据应非空")

	var clap := OperaAudioSynth.get_applause_sfx()
	assert_gt(clap.data.size(), 4000, "叫好掌声小锣音效数据应非空")


func test_opera_plaza_has_no_scenery_overhaul_intrusions() -> void:
	# 回归断言：古戏台青石广场 (X∈[95.7, 124.3], Z∈[50.7, 85.3]) 不得被后巷菜地、铁皮棚或屠夫肉铺墙壁占压
	var dummy_world := Node3D.new()
	add_child_autofree(dummy_world)
	var overhaul := TownSceneryOverhaul.new()
	add_child_autofree(overhaul)
	overhaul.build_all(dummy_world)

	var butcher_root := overhaul.get_node_or_null("ButcherAlleySetpiece") as Node3D
	assert_not_null(butcher_root)
	assert_lt(butcher_root.position.x + 4.4, 95.0, "屠夫肉铺后巷墙体必须完全退离古戏台西侧路沿 (X=95.7)")

	var plaza_min := Vector2(95.7, 50.7)
	var plaza_max := Vector2(124.3, 85.3)
	for mname in ["BackyardVeggieBeds", "BackyardVeggieRows", "BackyardIronSheds"]:
		var mi := overhaul.find_child(mname, true, false) as MeshInstance3D
		assert_not_null(mi, "应存在场景装饰网格: " + mname)
		var arr := mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for v in verts:
			var inside := (v.x > plaza_min.x and v.x < plaza_max.x and v.z > plaza_min.y and v.z < plaza_max.y)
			assert_false(inside, "%s 存在顶点 (%.1f, %.1f) 侵入古戏台青石广场" % [mname, v.x, v.z])
