## test_tian_ancestral_hall.gd
##
## 田六村「田氏宗祠」插件与田六村重新规划布局单元测试。
extends GutTest


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()


func after_each() -> void:
	FeatureFlags.clear_overrides()


func test_flag_landmark_and_glb_exist() -> void:
	assert_true(FeatureFlags.is_enabled("tian_ancestral_hall"), "tian_ancestral_hall 开关默认应开启")
	assert_true(ResourceLoader.exists(TianAncestralHallPlugin.MODEL_PATH), "优化后的田氏宗祠 GLB 应存在")

	SceneManager.reload_fast_travel_data()
	var lm := SceneManager.get_fast_travel_target("tian_ancestral_hall")
	assert_false(lm.is_empty(), "fast_travel.json 应包含田氏宗祠传送地标")
	assert_true(str(lm.get("name", "")).contains("田氏宗祠"))


func test_ancestral_hall_loads_and_inspect_persists() -> void:
	var plugin := TianAncestralHallPlugin.new()
	add_child_autofree(plugin)
	assert_true(plugin.model_loaded, "田氏宗祠 .glb 模型应成功实例化")
	assert_eq(plugin.position, TianAncestralHallPlugin.HALL_CENTER, "宗祠应位于避让 S205 弯道后的青石高台 (-43, 0.02, -412)")
	assert_null(plugin.get_node_or_null("StoneIncenseBurner"), "无现成香炉模型时应清理原方块香炉占位")

	# 祠前广场与主体台基必须全部铺设真实青石板 PBR 贴图（opera_bluestone）
	var court_slab := plugin.find_child("ForecourtBluestoneSlab", true, false) as MeshInstance3D
	assert_not_null(court_slab, "应存在青石板祠前广场网格")
	var court_mat := court_slab.material_override as StandardMaterial3D
	assert_not_null(court_mat)
	assert_not_null(court_mat.albedo_texture, "青石板广场必须绑定真实青石板贴图而非纯色方块")
	assert_true(court_mat.uv1_triplanar, "青石板材质应启用三平面映射避免大幅拉伸")

	# 牌匾应贴合门廊原木匾（Z ≈ 6.54），绝不悬空
	var plaque_board := plugin.get_node_or_null("AncestralPlaqueBoard") as Node3D
	assert_not_null(plaque_board)
	assert_lt(plaque_board.position.z, 7.0, "牌匾必须贴合门廊木匾，不得悬空突出")

	# 正门入口交互点必须存在且位于物理层 2
	var door_portal := plugin.get_node_or_null("AncestralDoorPortal") as Area3D
	assert_not_null(door_portal, "正门必须挂载可进入参观的传送交互点")
	assert_eq(door_portal.collision_layer, 2)
	assert_true(door_portal.call("get_interaction_prompt").contains("进入田氏宗祠"))

	var lore_2008 := plugin.inspect_hall()
	assert_true(lore_2008.contains("田氏宗祠"), "2008 瞻仰应返回宗祠解说")
	assert_eq(plugin.incense_count, 1)
	assert_eq(int(GameState.get_module_value("tian_ancestral_hall", "incense_count", 0)), 1)


func test_ancestral_hall_interior_scene_loads_and_interacts() -> void:
	var packed := load("res://scenes/locations/tian_ancestral_hall.tscn") as PackedScene
	assert_not_null(packed, "田氏宗祠室内场景应可加载")
	var interior := packed.instantiate() as TianAncestralHallScene
	assert_not_null(interior)
	add_child_autofree(interior)

	var msg_inc := interior.trigger_interior_action("incense")
	assert_true(msg_inc.contains("追远堂"), "正殿敬香应返回追远堂解说")
	var msg_gen := interior.trigger_interior_action("genealogy")
	assert_true(msg_gen.contains("田氏宗谱"), "翻阅宗谱应返回家族史")
	var msg_motto := interior.trigger_interior_action("motto")
	assert_true(msg_motto.contains("耕读传家"), "研读家训应返回楹联内容")
	assert_true(bool(GameState.get_module_value("tian_ancestral_hall", "entered_interior", false)))


func test_tianliu_chunk_replan_clears_s205_center_road() -> void:
	var chunk := TownChunk.new()
	chunk.chunk_id = "tianliu_village"
	chunk.source_scene_path = "res://scenes/locations/tianliu_village.tscn"
	chunk.position = Vector3(-48.0, 0.0, -380.0)
	chunk.rotation.y = PI
	add_child_autofree(chunk)
	assert_true(chunk.load_chunk(), "田六村区块应正常加载")

	var env_2008 := chunk.era_2008.get_node_or_null("Env2008")
	assert_not_null(env_2008)
	var center_walls := env_2008.find_child("SM_Past_House_Center_Walls", true, false) as Node3D
	assert_not_null(center_walls, "应保留 House_Center 实体")
	# 原局部 X≈1.2（世界 X≈-49.2 死堵 S205 主路），重规划后应向东移 +13m（世界 X≈-36.2，彻底让出 S205）
	assert_gt(center_walls.global_position.x, -41.0, "原堵路屋应移至东排南口，彻底打通 S205 主街")


func test_ancestral_hall_and_bluestone_forecourt_clear_s205_traffic() -> void:
	var nav := TownRoadNavigator.new()
	assert_true(nav.build_from_json("res://data/town_chunks.json"), "应正常加载 town_chunks.json 路网")
	var hc := TianAncestralHallPlugin.HALL_CENTER
	# 主体台基 (14.2 x 19.0)、祠前青石广场 (16.0 x 8.5)、入口青石引道 (5.0 x 3.1)
	var rects := [
		[Vector2(hc.x - 7.1, hc.z - 9.5), Vector2(hc.x + 7.1, hc.z + 9.5)],
		[Vector2(hc.x - 8.0, hc.z + 9.2), Vector2(hc.x + 8.0, hc.z + 17.7)],
		[Vector2(hc.x - 2.5, hc.z + 17.7), Vector2(hc.x + 2.5, hc.z + 20.8)],
	]
	for pl in nav.get_road_polylines():
		var rid := str(pl.get("id", ""))
		if not rid.begins_with("s205"):
			continue
		var outer_half := float(pl.get("width", 9.0)) * 0.5 + 1.28
		var pts: PackedVector3Array = pl.get("points", PackedVector3Array())
		for bp in pts:
			var p := Vector2(bp.x, bp.z)
			for r in rects:
				var rmin: Vector2 = r[0]
				var rmax: Vector2 = r[1]
				var q := Vector2(clampf(p.x, rmin.x, rmax.x), clampf(p.y, rmin.y, rmax.y))
				var clearance := p.distance_to(q) - outer_half
				assert_gt(clearance, 0.8, "宗祠主体/青石广场/引道必须完全避让 %s 路面与路缘石（余量=%.2fm）" % [rid, clearance])
