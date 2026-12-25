## NpcVariantFactory、TownResidentNpc 漫游路人与 ZombieEnemy 原型派生测试
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"


func test_variant_factory_instantiates_all_four_prototypes() -> void:
	for proto in NpcVariantFactory.get_prototype_keys():
		var recipe := NpcVariantFactory.build_random_recipe(proto.hash(), [proto], false)
		var built := NpcVariantFactory.instantiate_variant(recipe, "unit_" + proto)
		assert_true(bool(built.get("ok", false)), "原型 %s 应成功实例化" % proto)
		var root := built.get("root") as Node3D
		assert_not_null(root, "原型 %s 应返回根节点" % proto)
		add_child_autofree(root)
		assert_not_null(built.get("skeleton"), "原型 %s 应含 Skeleton3D" % proto)
		assert_not_null(built.get("anim_tree"), "原型 %s 应含 AnimationTree" % proto)
		var mats: Array = built.get("materials", [])
		assert_gte(mats.size(), 1, "原型 %s 应绑定派生换色 ShaderMaterial" % proto)

		NpcVariantFactory.set_infection(mats, 1.0)
		NpcVariantFactory.set_hit_flash(mats, 0.8)
		var smat := mats[0] as ShaderMaterial
		assert_almost_eq(float(smat.get_shader_parameter("infection_amount")), 1.0, 0.01)
		assert_almost_eq(float(smat.get_shader_parameter("hit_flash")), 0.8, 0.01)


func test_town_world_spawns_and_culls_roaming_residents() -> void:
	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(packed)
	var town := packed.instantiate()
	add_child_autofree(town)
	await get_tree().process_frame
	await get_tree().physics_frame

	var residents := get_tree().get_nodes_in_group("town_residents")
	assert_eq(residents.size(), 16, "无缝主世界应派生 16 名可移动镇民/村民")

	var tl_res: TownResidentNpc = null
	var xx_res: TownResidentNpc = null
	for r in residents:
		var rn := r as TownResidentNpc
		assert_not_null(rn)
		if rn.resident_id.begins_with("tl_"):
			tl_res = rn
		elif rn.resident_id.begins_with("xx_"):
			xx_res = rn

	assert_not_null(tl_res, "田六村应存在派生村民")
	assert_not_null(xx_res, "中心小学沿线应存在派生镇民")
	assert_true(tl_res.visible, "玩家出生在田六村附近，当地村民应处于可见激活态")
	assert_false(xx_res.visible, "距离 >135m 的中心小学路人应自动隐藏裁剪")

	tl_res.on_interact()
	assert_eq(tl_res.state, TownResidentNpc.ResidentState.TALKING, "交互后路人应进入对话状态")
	assert_true(tl_res._speech_label.visible and not tl_res._speech_label.text.is_empty(), "交互后应显示街头日常台词气泡")


func test_zombie_enemy_uses_rigged_prototype_and_animations() -> void:
	var arena_ps := load("res://scenes/combat/tianliu_combat.tscn") as PackedScene
	assert_not_null(arena_ps)
	var arena := arena_ps.instantiate() as CombatArenaScene
	add_child_autofree(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var z: ZombieEnemy = arena.combat_director._pool[0]
	assert_true(z._using_rigged_variant, "丧尸对象池应挂载 4 套带骨居民原型之一")
	assert_not_null(z._variant_skel, "丧尸应具有 Skeleton3D 骨骼")
	assert_not_null(z._variant_anim_tree, "丧尸应具有 AnimationTree 动画状态机")
	z.activate_from_pool(Vector3(0.0, 0.02, -4.0), ZombieEnemy.Archetype.RUNNER, arena.combat_director, arena.player, CombatLayers.NAV_ERA_2026, arena.combat_director._pool)
	assert_true(z._variant_anim_tree.active, "激活后丧尸 AnimationTree 应处于运行态")
	assert_eq(z._variant_current_anim, &"Run", "狂奔者应切换到 Run 动作")
	for _i in range(4):
		await get_tree().process_frame
	var z_hl := z._variant_skel.get_bone_global_pose(z._variant_skel.find_bone("Hand.L")).origin
	var z_hr := z._variant_skel.get_bone_global_pose(z._variant_skel.find_bone("Hand.R")).origin
	var eye_sphere := z.eye_light_meshes[0].mesh as SphereMesh
	assert_lt(eye_sphere.height, 0.05, "丧尸眼珠应为紧凑球体而非 1m 长条")
	assert_gt(z_hl.z, 0.22, "丧尸左手应向正前方伸出抓扑")
	assert_gt(z_hr.z, 0.22, "丧尸右手应向正前方伸出抓扑")
	arena.combat_director.stop_encounter()
	assert_false(z._variant_anim_tree.active, "回池休眠后应关闭 AnimationTree 节省 CPU")
