## 张塝大河水深/游泳 & 开放小镇武器召唤/攻击路人单元测试
extends GutTest


func test_river_swim_threshold_scales_with_character_height() -> void:
	var ctrl := RiverSwimController.new()
	ctrl.configure({
		"enabled": true,
		"water_surface_y": -4.2,
		"max_depth": 2.4,
		"leg_ratio_threshold": 0.45,
	}, null)
	var child_thresh := ctrl.get_swim_threshold_for_height(1.38)
	var adult_thresh := ctrl.get_swim_threshold_for_height(1.68)
	assert_lt(child_thresh, adult_thresh, "2008 孩童进入游泳所需水深应小于 2026 成人")
	assert_almost_eq(child_thresh, 0.621, 0.01, "孩童腿深阈值 ≈ 0.62m")
	assert_almost_eq(adult_thresh, 0.756, 0.01, "成人腿深阈值 ≈ 0.76m")
	ctrl.free()


func test_river_carving_creates_deep_swimming_channel() -> void:
	var town_packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(town_packed)
	var town_node := town_packed.instantiate() as Node3D
	add_child_autofree(town_node)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var swim := town_node.find_child("RiverSwimController", true, false) as RiverSwimController
	assert_not_null(swim, "TownWorld 应通过 RiverActivitiesPlugin 挂载 RiverSwimController")
	assert_true(swim.is_river_carved(), "启动后应完成河床平滑挖深")

	# 探测河心碰撞深度（原仅 -4.45 / 0.25m 深，挖深后应超过 1.3m 深水游泳区）
	var space: PhysicsDirectSpaceState3D = town_node.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(-28.0, 2.0, -14.0), Vector3(-28.0, -12.0, -14.0), 1)
	var hit: Dictionary = space.intersect_ray(q)
	assert_false(hit.is_empty(), "河心射线应命中河床碰撞")
	var depth: float = swim.water_surface_y - float(hit.position.y)
	assert_gt(depth, 1.3, "河心水深应超过 1.3m 以支持游泳，当前=%.2fm" % depth)

	# 动态调节最大水深
	assert_true(swim.apply_river_depth(3.2), "应支持运行时调整最大水深")
	await get_tree().physics_frame
	var hit2: Dictionary = space.intersect_ray(q)
	var depth2: float = swim.water_surface_y - float(hit2.position.y)
	assert_gt(depth2, depth + 0.4, "调大 max_depth 后河心实际水深应同步增加")


func test_player_water_state_transitions() -> void:
	var p_packed := load("res://scenes/world/player.tscn") as PackedScene
	var player := p_packed.instantiate() as CharacterBody3D
	add_child_autofree(player)
	await get_tree().process_frame

	player.set("is_crouching", true)
	player.call("set_water_state", 1.2, -4.2, -5.4, false, true, 3.8, 5.8)
	assert_true(bool(player.get("is_swimming")), "深水应切换为游泳状态")
	assert_false(bool(player.get("is_crouching")), "进入游泳时应自动取消下蹲")
	player.call("set_water_state", 0.35, -4.2, -4.55, true, false, 3.8, 5.8)
	assert_false(bool(player.get("is_swimming")), "回到浅水应退出游泳")
	assert_true(bool(player.get("is_wading")), "浅水应处于涉水状态")


func test_sandbox_combat_weapons_and_resident_reactions() -> void:
	var prev_cid := GameState.selected_character_id
	GameState.selected_character_id = "default"
	var plugin := TownSandboxCombatPlugin.new()
	assert_true(plugin.load_config("res://data/town_sandbox_combat.json"), "town_sandbox_combat.json 应正常加载")
	var p_packed := load("res://scenes/world/player.tscn") as PackedScene
	var player := p_packed.instantiate() as CharacterBody3D
	player.position = Vector3(0.0, 0.0, 0.0)
	add_child_autofree(player)
	add_child_autofree(plugin)
	plugin.setup(player)
	await get_tree().process_frame

	assert_eq(plugin.get_active_slot(), 0, "默认应处于空手状态")
	assert_eq(str(plugin.get_active_weapon().get("id", "")), "fists", "空手状态直接左键就是出拳")
	assert_null(plugin.get_tp_weapon_node("2026"), "空手状态不应挂载虚假球体或武器网格")
	assert_null(player.find_child("FistsView", true, false), "绝不应在镜头前挂载双球体 FistsView")

	plugin.equip_slot(1)
	var tp_axe := plugin.get_tp_weapon_node("2008")
	var hand_ba := plugin.get_tp_hand_attachment("2008")
	assert_not_null(hand_ba, "应建立 Hand.R BoneAttachment3D")
	assert_eq(hand_ba.bone_name, "Hand.R", "武器必须挂在 Hand.R 骨骼上")
	assert_not_null(tp_axe, "消防斧应挂载到角色右手骨骼")
	assert_eq(tp_axe.get_parent(), hand_ba, "消防斧的父节点必须是 Hand.R BoneAttachment3D（而非相机）")

	# 切换 1P / 3P 时武器显隐互斥
	player.call("set_third_person", true)
	await get_tree().process_frame
	assert_true(plugin.get_tp_weapon_node(EraController.current_era).visible, "3P 下应显示右手武器")
	player.call("set_third_person", false)
	await get_tree().process_frame
	assert_false(plugin.get_tp_weapon_node(EraController.current_era).visible, "1P 下应隐藏 3P 右手武器避免双模重叠")
	player.call("set_third_person", true)

	plugin.equip_slot(3)
	assert_eq(str(plugin.get_active_weapon().get("id", "")), "pistol", "按 3 应召唤 9mm 手枪")

	# 再次选择同槽位应收起武器回归空手
	plugin.equip_slot(3)
	assert_eq(plugin.get_active_slot(), 0, "再按同槽位应收起武器回归空手")

	# 验证路人非致命受击、硬直、逃跑、倒地与周边目击者恐慌
	var npc := TownResidentNpc.new()
	npc.setup_resident("test_passerby", "测试路人", {}, [Vector3(0.0, 0.0, -1.5)], false, 1.4)
	var witness := TownResidentNpc.new()
	witness.setup_resident("test_witness", "目击路人", {}, [Vector3(4.0, 0.0, -1.5)], false, 1.4)
	add_child_autofree(npc)
	add_child_autofree(witness)
	await get_tree().process_frame
	npc.global_position = Vector3(0.0, 0.0, -1.5)
	witness.global_position = Vector3(4.0, 0.0, -1.5)

	npc.on_hit_by_player(Vector3.ZERO, 8.0, 30.0, "拳头")
	assert_eq(npc.state, TownResidentNpc.ResidentState.STAGGERED, "被击中后应进入硬直状态")
	assert_almost_eq(npc.get_hp(), 70.0, 0.1, "受击应扣除对应体力")
	assert_eq(witness.state, TownResidentNpc.ResidentState.FLEEING, "周边 14m 目击路人应受惊逃跑")

	# 连续击打触发倒地：体力归零并掉落物品（不再原地复活，尸体消失后会在出生点重新生成）
	var drops_before := get_tree().get_nodes_in_group("loot_drops").size()
	npc.on_hit_by_player(Vector3.ZERO, 10.0, 90.0, "消防斧")
	assert_eq(npc.state, TownResidentNpc.ResidentState.KNOCKED_DOWN, "体力归零应进入倒地状态")
	assert_almost_eq(npc.get_hp(), 0.0, 0.1, "倒地后体力应保持为 0，不再原地满血复活")
	assert_gt(get_tree().get_nodes_in_group("loot_drops").size(), drops_before, "行人倒地应掉落可拾取物品")
	for d in get_tree().get_nodes_in_group("loot_drops"):
		d.queue_free()

	# 验证 2008 追击者（妈妈/看瓜大爷）可被枪械/载具击倒
	var ws := WantedStarsSystem.new()
	add_child_autofree(ws)
	var chaser := WantedChaserNpc.new()
	chaser.setup(ws, "mom", Vector3(0.0, 0.0, -2.0), [], player)
	add_child_autofree(chaser)
	await get_tree().process_frame
	chaser.on_hit_by_player(Vector3.ZERO, 12.0, 58.0, "9mm 手枪")
	assert_eq(chaser.state, WantedChaserNpc.ChaserState.STAGGERED, "大妈/妈妈被手枪击中应硬直")
	chaser.on_hit_by_player(Vector3.ZERO, 16.0, 80.0, "双管猎枪")
	assert_eq(chaser.state, WantedChaserNpc.ChaserState.KNOCKED_OUT, "连续射击/撞击应彻底击倒大妈")

	# 验证 GTA 式张塝派出所警车/摩托出警系统（2026 年 & 袭警升星 & 清理）
	var police := plugin.get_police_system()
	assert_not_null(police, "TownSandboxCombatPlugin 应挂载 TownPoliceSystem")
	police.set_era_override("2026")
	var s1 := police.report_crime("assault_resident", 24.0)
	assert_gte(s1, 1, "2026 袭击路人应触发至少 1 星通缉")
	assert_gte(police.get_active_vehicle_count(), 1, "报警后应先从桥东张塝派出所派出警车/摩托而非贴脸瞬移")
	var s2 := police.report_crime("assault_police", 60.0)
	assert_gte(s2, 4, "重度袭警应升至 4 星以上")
	assert_gte(police.get_active_vehicle_count(), 2, "4 星以上应增派第二辆警车支援")
	police.clear_wanted()
	assert_eq(police.stars, 0, "清除通缉后星级归零")
	assert_eq(police.get_active_vehicle_count(), 0, "清除通缉后警车应撤离清空")
	assert_eq(police.get_active_officer_count(), 0, "清除通缉后民警队列应清空")
	GameState.selected_character_id = prev_cid


func test_player_swimming_posture_tilts_forward() -> void:
	var p_packed := load("res://scenes/world/player.tscn") as PackedScene
	var player := p_packed.instantiate() as CharacterBody3D
	add_child_autofree(player)
	await get_tree().process_frame
	player.call("set_water_state", 1.8, -4.2, -6.0, false, true, 3.8, 5.8)
	for _i in range(30):
		player.velocity = Vector3(0.0, 0.0, -3.2)
		player._physics_process(0.03)
	var vp := player.get_node_or_null("VisualPivot") as Node3D
	assert_not_null(vp)
	assert_gt(vp.rotation.x, 0.65, "向前游泳时角色身体应显著前倾平游而非直立站水，当前=%.2f rad" % vp.rotation.x)
	assert_almost_eq(absf(vp.rotation.y), PI, 0.05, "游泳时应保持 VisualPivot 朝向 -Z 前方")
