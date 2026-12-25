## test_town_polish_and_barrels.gd
##
## 验证 P0+P1+P2 三线升级：
## 1) TownDressingManager 正常挂载真树/竹林/稻浪/野草/电杆/电动车与 20 套数据驱动道具，双年代显隐同步
## 2) 独立战斗模式可引爆工业油桶（ExplosiveBarrel）受击引爆、对 Boss 造成高额伤害与架势削减，重置恢复且零存档污染
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"
	EraController.is_transitioning = false
	DialogueManager.end_dialogue()
	QuestManager.reload_quests()


func test_town_dressing_and_vegetation_instancing() -> void:
	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(packed)
	var town := packed.instantiate()
	add_child_autofree(town)
	await get_tree().process_frame
	await get_tree().process_frame

	var dressing := town.get_node_or_null("RoadsRoot/TownDressingManager")
	assert_not_null(dressing, "TownDressingManager 应挂载于 RoadsRoot 下")
	assert_not_null(dressing.get_node_or_null("MM_CamphorTrees"), "应实例化香樟树 MultiMesh")
	assert_not_null(dressing.get_node_or_null("MM_WillowTrees"), "应实例化垂柳树 MultiMesh")
	assert_not_null(dressing.get_node_or_null("MM_BambooClumps"), "应实例化毛竹丛 MultiMesh")
	assert_not_null(dressing.get_node_or_null("MM_TianliuPaddyStalks"), "应实例化田六村风吹稻浪 MultiMesh")
	assert_not_null(dressing.get_node_or_null("MM_WildGrass"), "应实例化路肩野草 MultiMesh")
	assert_not_null(dressing.get_node_or_null("MM_UtilityPoles"), "应实例化电线杆 MultiMesh")
	assert_not_null(dressing.get_node_or_null("OverheadPowerCables"), "应生成架空垂弧电线")

	var dressed := get_tree().get_nodes_in_group("town_dressed_props")
	assert_gte(dressed.size(), 30, "应从 town_dressing.json 加载至少 30 处街区与乡村生活道具")

	# 验证木算盘与桌台存在于桥东市场（不再悬空）
	var qd_chunk = town.get_chunk("qiaodong_market")
	assert_not_null(qd_chunk)
	assert_not_null(qd_chunk.find_child("AbacusTable", true, false), "桥东木算盘下方应配置实木小桌台")


func test_combat_explosive_barrel_detonation_and_reset() -> void:
	var packed := load("res://scenes/combat/tianliu_combat.tscn") as PackedScene
	assert_not_null(packed)
	var arena := packed.instantiate() as CombatArenaScene
	add_child_autofree(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var barrels := get_tree().get_nodes_in_group("combat_explosive_barrels")
	assert_eq(barrels.size(), 5, "独立战斗场景应配置 5 个战术可引爆油桶")

	# 切到 Boss 检查点并把 Boss 拉到 0 号油桶旁测试引爆杀伤 + 破架势
	arena.restart_from_boss_checkpoint(true)
	await get_tree().physics_frame
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	assert_not_null(boss)
	var barrel := barrels[0] as ExplosiveBarrel
	boss.global_position = barrel.global_position + Vector3(1.4, 0.0, 0.0)
	var hp_before: float = float(boss.get("hp"))
	var posture_before: float = float(boss.get("posture"))

	var ev := DamageEvent.new()
	ev.base_damage = 25.0
	ev.attack_id = 99901
	var res := barrel.apply_damage(ev)
	assert_true(bool(res.get("killed", false)), "油桶受击超过耐久应立即引爆")
	assert_true(barrel.is_detonated, "引爆后油桶应标记为 is_detonated")
	assert_lt(float(boss.get("hp")), hp_before - 50.0, "油桶爆炸应对范围内 Boss 造成高额生命伤害")
	assert_gt(float(boss.get("posture")), posture_before, "油桶爆炸应大幅累积 Boss 架势值")

	# 重开 Boss 检查点后油桶应恢复完好且不污染探索存档
	arena.restart_from_boss_checkpoint(true)
	await get_tree().physics_frame
	assert_false(barrel.is_detonated, "重置战斗后油桶应自动复原")
	assert_true(GameState.is_combat_session, "战斗隔离标志必须保持 true")
