## test_map_nav_flight_photo.gd
##
## 验证精细地图、沿马路 GPS 寻路与 3D 导航光带、直达传送点扩展、自由飞行、高空鸟瞰全景与跨平台相册路径。
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"
	EraController.is_transitioning = false
	DialogueManager.end_dialogue()
	QuestManager.reload_quests()
	SceneManager.reload_fast_travel_data()


func test_road_navigator_follows_bridge_between_village_and_market() -> void:
	var nav := TownRoadNavigator.new()
	assert_true(nav.build_from_json("res://data/town_chunks.json"), "应从 town_chunks.json 成功构建路网")

	var from_village := Vector3(-48.0, 0.0, -370.0)
	var to_market := Vector3(54.0, 0.0, 78.0)
	var route := nav.compute_route(from_village, to_market)
	assert_gt(route.size(), 10, "田六村到桥东夜市沿路导航应包含平滑道路拐点")

	# 验证路线确实途经张塝大桥桥拱 (y > 1.0) 而不是斜穿大河
	var passed_bridge_arch := false
	for pt in route:
		if pt.y > 1.0:
			passed_bridge_arch = true
			break
	assert_true(passed_bridge_arch, "跨河导航路线必须经由张塝大桥桥面拱顶")

	var rlen := TownRoadNavigator.compute_route_length(route)
	assert_gt(rlen, 420.0, "沿路总距离应合理大于直线距离")


func test_direct_teleports_gps_ribbon_aerial_and_flight() -> void:
	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(packed)
	var town := packed.instantiate()
	add_child_autofree(town)
	await get_tree().process_frame
	await get_tree().process_frame

	# 1. 验证新增直达传送点位数量与可直达性
	var landmarks := SceneManager.get_all_fast_travel_landmarks()
	assert_gte(landmarks.size(), 8, "全镇应配置至少 8 个传送点位")
	assert_true(town.call("teleport_to_landmark", "zhangbang_bridge_top"), "直达传送点「张塝大桥桥心」应允许直接传送")
	await get_tree().create_timer(0.75).timeout
	assert_almost_eq(town.player.global_position.x, -16.0, 2.0)

	# 2. 验证 3D 沿马路 GPS 导航光带生成与清除
	town.call("set_waypoint_beacon", Vector3(54.5, 0.0, 79.0))
	assert_not_null(town.get_node_or_null("RoadsRoot/RoadGpsRouteRibbon"), "应生成 3D 沿路 GPS 光带")
	var dist := float(town.call("get_route_distance_to", Vector3(54.5, 0.0, 79.0)))
	assert_gt(dist, 50.0)
	town.call("clear_waypoint_beacon")

	# 3. 验证自由飞行开关
	var p := town.player as CharacterBody3D
	assert_false(bool(p.get("is_flying")))
	p.call("toggle_flight_mode")
	assert_true(bool(p.get("is_flying")), "应开启自由飞行模式")
	p.call("toggle_flight_mode")
	assert_false(bool(p.get("is_flying")), "应关闭自由飞行模式")

	# 4. 验证高空鸟瞰全景切换
	town.call("enter_aerial_overview")
	assert_true(bool(town.get("is_aerial_mode")), "应进入高空鸟瞰全景模式")
	town.call("exit_aerial_overview")
	assert_false(bool(town.get("is_aerial_mode")), "应退出高空鸟瞰全景模式")


func test_photo_saver_resolves_writable_directory() -> void:
	var info := PhotoSaver.resolve_photo_dir()
	assert_true(bool(info.get("ok", false)), "PhotoSaver 应能解析出可写的相册目录")
	assert_false(str(info.get("dir", "")).is_empty(), "返回路径不应为空")
