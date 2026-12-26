## 掉落物拾取、警员/行人倒地不复活与新派/重生单元测试
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2026"


func test_loot_drop_collect_stacks_and_credits_wallet() -> void:
	var loot1 := LootDropPickup.spawn_drop(self, Vector3.ZERO, "cash_police_2026", "零钱", "2026", 1, 25, Color.GOLD)
	var loot2 := LootDropPickup.spawn_drop(self, Vector3.RIGHT, "cash_police_2026", "零钱", "2026", 1, 15, Color.GOLD)
	await get_tree().process_frame

	assert_true(loot1.collect())
	assert_true(loot2.collect())
	assert_eq(int(GameState.get_module_value("wallet", "rmb_2026", 0)), 40, "两笔现金掉落应累加进钱包")
	var found_cnt := 0
	for item in GameState.get_backpack_items():
		if str(item.get("id", "")) == "cash_police_2026":
			found_cnt = int(item.get("count", 1))
	assert_eq(found_cnt, 2, "同 ID 掉落物应在背包中自动叠加数量")


func test_resident_knockdown_drops_loot_hides_and_respawns_fresh() -> void:
	var npc := TownResidentNpc.new()
	var wps: Array[Vector3] = [Vector3(0.0, 0.0, 0.0), Vector3(8.0, 0.0, 0.0)]
	npc.setup_resident("test_loot_npc", "测试路人", NpcVariantFactory.build_random_recipe(77), wps, true, 1.4)
	add_child_autofree(npc)
	await get_tree().process_frame

	var before_drops := get_tree().get_nodes_in_group("loot_drops").size()
	npc.on_hit_by_player(Vector3(-1.0, 0.0, 0.0), 6.0, 150.0, "猎枪")
	assert_eq(npc.state, TownResidentNpc.ResidentState.KNOCKED_DOWN)
	assert_gt(get_tree().get_nodes_in_group("loot_drops").size(), before_drops, "行人倒地后应掉落可拾取物品")

	# 尸体倒地时间结束后应消失而不是原地复活
	npc._down_timer = 0.01
	npc._physics_process(0.05)
	assert_false(npc.visible, "倒地时间结束后尸体应消失")

	# 重生冷却结束后在初始路径点生成全新满血路人
	npc._down_timer = 0.01
	npc._physics_process(0.05)
	assert_true(npc.visible, "冷却结束后应重新生成全新路人")
	assert_eq(npc.state, TownResidentNpc.ResidentState.PATROL)
	assert_almost_eq(npc.get_hp(), 100.0, 0.1)


func test_police_officer_knockdown_drops_loot_and_never_revives() -> void:
	var sys := TownPoliceSystem.new()
	add_child_autofree(sys)
	var off := TownPoliceSystem.PoliceOfficer.new()
	off.setup_officer(sys, "2026", 1)
	add_child_autofree(off)
	await get_tree().process_frame

	var before_drops := get_tree().get_nodes_in_group("loot_drops").size()
	off.on_hit_by_player(Vector3(-1.0, 0.0, 0.0), 6.0, 180.0, "猎枪")
	assert_true(off.is_dead, "警员被击倒后应标记死亡并不再复活")
	assert_false(off.is_in_group("town_police"), "倒地警员应立即移出可攻击警员组")
	assert_gte(get_tree().get_nodes_in_group("loot_drops").size(), before_drops + 2, "警员倒地应掉落零钱+装备")

	# 确认不会再切回 chase
	off.update_officer(0.1, Vector3(2.0, 0.0, 0.0), true, 3.0)
	assert_eq(off.state, "down")
	assert_true(off.is_dead)

	# 清理掉落物
	for n in get_tree().get_nodes_in_group("loot_drops"):
		n.queue_free()
