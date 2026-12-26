## P1 (老屋记忆陈列馆 / 蕲春方言本 / 童年幻想层 Boss 獒王) & P2 (统一钱包 / 车载电台+双年代手机) 单元测试
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"


func test_old_house_museum_place_and_complete() -> void:
	var museum := OldHouseMuseumPlugin.new()
	assert_true(museum.load_config("res://data/old_house_museum.json"), "陈列馆配置应正常加载")
	assert_eq(museum.get_total_count(), 10, "陈列馆应包含 10 个老物件展台")
	add_child_autofree(museum)
	museum.setup(null)
	await get_tree().process_frame

	assert_false(museum.place_item("old_camera"), "未拥有物件时不应允许陈列")
	GameState.mark_object_triggered("old_camera")
	assert_true(museum.place_item("old_camera"), "拥有后应成功陈列老物件")
	assert_eq(museum.get_placed_count(), 1)
	assert_false(museum.place_item("old_camera"), "同一展台不应重复计数")
	assert_true(museum.is_item_placed("old_camera"))

	for oid in ["water_well", "calendar_2008", "radio", "abacus", "old_freezer", "riverside_bike", "iron_gate", "blackboard", "bike_shed"]:
		assert_true(museum.place_item(oid, true), "应可摆放 " + oid)
	assert_true(museum.is_completed(), "放满 10 件后陈列馆应进入已圆满状态")


func test_qichun_dialect_unlock_and_affinity() -> void:
	var dialect := QichunDialectPlugin.new()
	add_child_autofree(dialect)
	await get_tree().process_frame
	assert_gte(dialect.get_total_count(), 16, "应收录至少 16 条蕲春方言词条")
	assert_true(dialect.unlock_term("de_wei"), "应能解锁方言词条「得味」")
	assert_false(dialect.unlock_term("de_wei"), "重复解锁不应重复计分")
	assert_eq(dialect.get_unlocked_count(), 1)
	assert_eq(dialect.get_affinity_bonus(), 5)
	assert_true(dialect.is_unlocked("de_wei"))
	dialect.toggle_notebook()
	assert_true(dialect.is_open(), "toggle_notebook 应打开方言本面板")
	dialect.toggle_notebook()
	assert_false(dialect.is_open())


func test_fantasy_boss_aowang_nostalgia_and_reconcile() -> void:
	var boss := FantasyBossesPlugin.new()
	assert_true(boss.load_config("res://data/fantasy_bosses.json"))
	add_child_autofree(boss)
	boss.setup(null)
	await get_tree().process_frame

	boss.set_nostalgia_only(true)
	assert_false(boss.start_encounter(), "纯怀旧模式下应禁用 Boss 战斗")
	boss.set_nostalgia_only(false)
	assert_true(boss.start_encounter(), "关闭纯怀旧后应正常开启 2008 童年幻想挑战")
	assert_eq(boss.state, FantasyBossesPlugin.BossState.WINDUP)

	boss.on_hit_by_player(Vector3.ZERO, 8.0, 220.0, "消防斧")
	assert_eq(boss.state, FantasyBossesPlugin.BossState.RECONCILED, "击败后应缩回并触发情感和解")
	assert_true(bool(GameState.npc_flags.get("fantasy_aowang_reconciled", false)), "和解标记应写入 npc_flags")


func test_wallet_dual_era_and_jobs() -> void:
	var wallet := WalletPlugin.new()
	add_child_autofree(wallet)
	wallet.setup(null)
	await get_tree().process_frame

	var b08 := wallet.get_balance("2008")
	assert_true(wallet.complete_job("job_bottles_2008"), "2008 卖空汽水瓶应发零花钱")
	assert_eq(wallet.get_balance("2008"), b08 + 5)
	assert_false(wallet.complete_job("job_bottles_2008"), "冷却期内不应重复领奖")
	assert_true(wallet.spend(3, "2008"))
	assert_false(wallet.spend(9999, "2008"), "余额不足时应拒绝扣款")

	var b26 := wallet.get_balance("2026")
	wallet.earn(28, "2026", "外卖")
	assert_eq(wallet.get_balance("2026"), b26 + 28)


func test_retro_phone_and_car_radio() -> void:
	var pr := RetroPhoneRadioPlugin.new()
	add_child_autofree(pr)
	await get_tree().process_frame
	var s0 := pr.get_current_station()
	var s1 := pr.cycle_radio()
	assert_ne(str(s0.get("id", "")), str(s1.get("id", "")), "切换电台应改变当前频道")
	pr.toggle_phone()
	assert_true(pr.is_phone_open(), "应能打开双年代随身手机")
	pr.toggle_phone()
	assert_false(pr.is_phone_open())
