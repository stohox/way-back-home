## test_seamless_town.gd
##
## 无缝张塝镇主世界、区块距离裁剪、双年代同步、桥东夜市摊位与快速传送集成测试。
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"
	EraController.is_transitioning = false
	DialogueManager.end_dialogue()
	QuestManager.reload_quests()


func test_seamless_town_chunks_era_and_nightmarket() -> void:
	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(packed, "zhangbang_town.tscn 应存在且可加载")
	var town := packed.instantiate()
	add_child_autofree(town)
	await get_tree().process_frame
	await get_tree().process_frame

	var c_village = town.get_chunk("tianliu_village")
	var c_market = town.get_chunk("qiaodong_market")
	var c_school = town.get_chunk("central_school")
	assert_not_null(c_village, "田六村区块应已挂载")
	assert_not_null(c_market, "桥东市场区块应已挂载")
	assert_not_null(c_school, "中心小学区块应已挂载")

	# 玩家出生在田六村，因此距离 >125m 的小学区块细节应自动裁剪休眠
	assert_true(c_village.is_detail_active(), "玩家所在的田六村区块应激活细节")
	assert_false(c_school.is_detail_active(), "远端中心小学区块应裁剪休眠")

	# 验证桥东夜市烧烤摊与新疆羊肉串摊存在且可点单
	var stalls := get_tree().get_nodes_in_group("nightmarket_stalls")
	assert_gte(stalls.size(), 2, "桥东夜市应至少包含烧烤摊与新疆羊肉串摊")
	for st in stalls:
		st.call("serve_order", "test")
	assert_true(bool(GameState.get_npc_flag("ate_stall_bbq_2008", false)), "点单后应记录烧烤摊标记")
	assert_true(bool(GameState.get_npc_flag("ate_stall_xinjiang_kebab_2008", false)), "点单后应记录羊肉串摊标记")

	# 验证快速传送门禁：对话期间禁止传送；解锁桥东后可正常触发
	assert_false(town.call("teleport_to_landmark", "qiaodong_market"), "未解锁桥东地标时禁止快速传送")
	GameState.unlock_landmark("qiaodong_market", false)
	DialogueManager.start_dialogue("dlg_alimu_2026", "npc_uyghur_uncle")
	assert_false(town.call("teleport_to_landmark", "qiaodong_market"), "对话进行中禁止快速传送")
	DialogueManager.end_dialogue()

	# 验证区块坐标转换（用于任务指引罗盘，对齐高德真实方位与拉长尺度）
	var school_world: Vector3 = town.call("resolve_landmark_world_pos", "central_school", Vector3.ZERO)
	assert_almost_eq(school_world.x, 135.0, 0.1)
	assert_almost_eq(school_world.z, 168.0, 0.1)

	# 切换 2026 并验证主世界与区块同步
	EraController.current_era = "2026"
	EraController.era_changed.emit("2026")
	await get_tree().process_frame
	assert_true(town.sun_2026.visible)
	assert_false(town.sun_2008.visible)

	# 验证 3 台载具（教练车/摩托/自行车）挂载与上下车流程（含骑行姿态挂载主角）
	var vehicles := get_tree().get_nodes_in_group("town_vehicles")
	assert_eq(vehicles.size(), 3, "无缝主世界应生成 3 台可用载具")
	var car := vehicles[0]
	assert_not_null(car)
	car.call("mount_driver", town.player)
	assert_true(bool(car.get("is_occupied")), "上车后应进入驾驶状态")
	car.call("dismount_driver")
	assert_false(bool(car.get("is_occupied")), "下车后应恢复步行状态")

	var moto := vehicles[1]
	moto.call("mount_driver", town.player)
	assert_true(bool(moto.get("is_occupied")), "骑上摩托车应进入骑行状态")
	assert_true(town.player.visible, "骑摩托车时主角应保持可见并坐在车座上")
	assert_lt(town.player.position.y, -0.4, "骑车时应按角色骨盆高度落座于车座而非站立在坐垫上方")
	assert_almost_eq(town.player.rotation.x, 0.0, 0.01, "骑车时不应整身僵直前倾，应通过骨骼屈膝坐姿实现")
	var moto_skel: Skeleton3D = moto.get("_rider_skel") as Skeleton3D
	assert_not_null(moto_skel, "骑摩托应绑定角色 Skeleton3D 施加跨骑坐姿")
	var uleg_idx := moto_skel.find_bone("UpperLeg.L")
	assert_gt(moto_skel.get_bone_rest(uleg_idx).basis.get_rotation_quaternion().angle_to(moto_skel.get_bone_pose_rotation(uleg_idx)), 0.35, "骑车时大腿应真实前抬屈膝")
	moto.call("dismount_driver")
	assert_false(bool(moto.get("is_occupied")), "下车后应恢复步行状态")

	var bike := vehicles[2]
	bike.call("mount_driver", town.player)
	assert_true(bool(bike.get("is_occupied")), "骑上自行车应进入骑行状态")
	assert_true(town.player.visible, "骑自行车时主角应保持可见并坐在车座上")
	assert_lt(town.player.position.y, -0.4, "骑自行车时骨盆应精准落座于车座")
	bike.call("dismount_driver")
	assert_false(bool(bike.get("is_occupied")), "下车后应恢复步行状态")
	assert_eq(town.player.get_parent(), town, "下车后主角应归还原父节点 TownWorld")

	# 验证地图 UI 坐标映射与 3D 导航光柱
	var map_ui := town.get_node_or_null("TownMapUI")
	assert_not_null(map_ui)
	map_ui.call("open_map")
	assert_true(map_ui.visible)
	var test_world := Vector3(32.0, 0.0, 44.0)
	var cpos: Vector2 = map_ui.call("world_to_canvas", Vector2(test_world.x, test_world.z))
	var back: Vector3 = map_ui.call("canvas_to_world", cpos)
	assert_almost_eq(back.x, test_world.x, 1.5)
	assert_almost_eq(back.z, test_world.z, 1.5)
	town.call("set_waypoint_beacon", test_world)
	assert_not_null(town.get_node_or_null("RoadsRoot/WaypointSkyBeacon"))
	map_ui.call("close_map")
