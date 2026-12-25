## Phase 4B 撤离突围战（田六村 → 桥东市场）+ 丧犬 集成测试
## 覆盖：JSON 配置校验、丧犬状态机、伤害/打断/击杀、三阶段完整流程、S/A/B 评级、失败态、
##       物品/信标交互契约与严格零探索存档污染。
extends GutTest

var _prev_combat_session: bool = false
var _spawned_nodes: Array[Node] = []


func before_each() -> void:
	_prev_combat_session = GameState.is_combat_session
	GameState.is_combat_session = true


func after_each() -> void:
	for n: Node in _spawned_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_spawned_nodes.clear()
	GameState.is_combat_session = _prev_combat_session
	await get_tree().process_frame


func _track(node: Node) -> Node:
	add_child(node)
	_spawned_nodes.append(node)
	return node


func test_extraction_json_config_loads_validly() -> void:
	var path: String = "res://data/extraction_mode.json"
	assert_true(FileAccess.file_exists(path), "extraction_mode.json 应存在")
	var file := FileAccess.open(path, FileAccess.READ)
	var json := JSON.new()
	var err: int = json.parse(file.get_as_text())
	file.close()
	assert_eq(err, OK, "JSON 应解析成功")
	var cfg: Dictionary = json.data as Dictionary
	assert_eq(str(cfg.get("feature_flag", "")), "extraction_combat_mode")

	var stages: Array = cfg.get("stages", []) as Array
	assert_eq(stages.size(), 3, "应包含 3 个撤离阶段")
	assert_eq(str((stages[0] as Dictionary).get("id", "")), "STAGE_1_SUPPLY")
	assert_eq(str((stages[1] as Dictionary).get("id", "")), "STAGE_2_CROSS_BRIDGE")
	assert_eq(str((stages[2] as Dictionary).get("id", "")), "STAGE_3_HOLD_EVAC")
	assert_almost_eq(float((stages[2] as Dictionary).get("holdout_duration", 0.0)), 45.0, 0.01)

	var dog: Dictionary = cfg.get("zombie_dog", {}) as Dictionary
	assert_almost_eq(float(dog.get("hp", 0.0)), 65.0, 0.01)
	assert_almost_eq(float(dog.get("move_speed", 0.0)), 7.4, 0.01)
	assert_almost_eq(float(dog.get("pounce_speed", 0.0)), 15.0, 0.01)
	assert_almost_eq(float(dog.get("telegraph", 0.0)), 0.55, 0.01)
	assert_almost_eq(float(dog.get("pounce_damage", 0.0)), 18.0, 0.01)

	var ranks: Dictionary = cfg.get("rank_thresholds", {}) as Dictionary
	assert_true(ranks.has("S") and ranks.has("A") and ranks.has("B"), "应包含 S/A/B 评级阈值")


func test_zombie_dog_state_machine_approach_telegraph_pounce_recover() -> void:
	var dummy_target := Node3D.new()
	_track(dummy_target)
	dummy_target.global_position = Vector3(0.0, 0.0, -4.2)

	var dog := ZombieDogEnemy.new()
	_track(dog)
	dog.global_position = Vector3(0.0, 0.0, 0.0)
	dog.set_target(dummy_target)
	dog.set_physics_process(false)

	var telegraph_count: Array[int] = [0]
	var hit_damages: Array[float] = []
	dog.dog_pounce_telegraphed.connect(func(_d: ZombieDogEnemy, _dur: float) -> void:
		telegraph_count[0] += 1
	)
	dog.dog_pounce_hit.connect(func(dmg: float) -> void:
		hit_damages.append(dmg)
	)

	assert_eq(dog.state, ZombieDogEnemy.DogState.APPROACH, "初始应为 APPROACH 状态")
	dog.step_ai(0.05)
	assert_eq(dog.state, ZombieDogEnemy.DogState.TELEGRAPH_CROUCH, "进入扑击距离后应转为 TELEGRAPH_CROUCH")
	assert_eq(telegraph_count[0], 1, "应发射 dog_pounce_telegraphed 信号")

	dog.step_ai(0.60)
	assert_eq(dog.state, ZombieDogEnemy.DogState.POUNCE, "前摇 0.55s 结束后应进入 POUNCE")
	assert_almost_eq(Vector2(dog.velocity.x, dog.velocity.z).length(), 15.0, 0.1, "扑击速度应为 15.0")

	# 移动目标至扑击命中半径内触发 dog_pounce_hit
	dummy_target.global_position = dog.global_position + Vector3(0.0, 0.0, -1.0)
	dog.step_ai(0.05)
	assert_eq(hit_damages.size(), 1, "扑击命中应发射一次 dog_pounce_hit")
	assert_almost_eq(hit_damages[0], 18.0, 0.01, "扑击伤害应为 18")
	assert_eq(dog.state, ZombieDogEnemy.DogState.RECOVER, "命中后应进入 RECOVER")


func test_zombie_dog_damage_interrupt_and_kill() -> void:
	var dummy_target := Node3D.new()
	_track(dummy_target)
	dummy_target.global_position = Vector3(0.0, 0.0, -4.0)

	var dog := ZombieDogEnemy.new()
	_track(dog)
	dog.global_position = Vector3.ZERO
	dog.set_target(dummy_target)
	dog.set_physics_process(false)

	var defeated_flags: Array[bool] = [false]
	var defeated_headshots: Array[bool] = [false]
	dog.dog_defeated.connect(func(_d: ZombieDogEnemy, _p: Vector3, hs: bool) -> void:
		defeated_flags[0] = true
		defeated_headshots[0] = hs
	)

	# 进入前摇后手动打断
	dog.step_ai(0.05)
	assert_eq(dog.state, ZombieDogEnemy.DogState.TELEGRAPH_CROUCH)
	assert_true(dog.interrupt_pounce(), "前摇期间 interrupt_pounce 应返回 true")
	assert_eq(dog.state, ZombieDogEnemy.DogState.RECOVER, "打断后应进入 RECOVER")
	assert_true(dog.is_staggered(), "被打断后应标记硬直")

	# 测试 float 伤害入口
	var r1: Dictionary = dog.apply_damage(20.0)
	assert_true(bool(r1.get("applied", false)))
	assert_almost_eq(dog.current_hp, 45.0, 0.01)
	assert_false(dog.is_dead())

	# 测试 DamageEvent 爆头击杀
	var ev := DamageEvent.new()
	ev.base_damage = 30.0
	ev.zone = DamageEvent.HitZone.HEAD
	ev.zone_multiplier = 2.0
	ev.attack_id = 4001
	var r2: Dictionary = dog.apply_damage(ev)
	assert_true(bool(r2.get("applied", false)))
	assert_true(bool(r2.get("killed", false)))
	assert_true(dog.is_dead())
	assert_true(defeated_flags[0], "击杀应发射 dog_defeated 信号")
	assert_true(defeated_headshots[0], "爆头击杀应传递 headshot=true")


func test_full_three_stage_extraction_mission_flow() -> void:
	var mc := ExtractionMissionController.new()
	_track(mc)

	var stage_log: Array[String] = []
	var finish_args: Dictionary = {}
	mc.stage_changed.connect(func(s: String) -> void:
		stage_log.append(s)
	)
	mc.mission_finished.connect(func(victory: bool, rank: String, summary: Dictionary) -> void:
		finish_args["victory"] = victory
		finish_args["rank"] = rank
		finish_args["summary"] = summary
	)

	assert_true(mc.start_mission(), "is_combat_session=true 时应允许启动撤离任务")
	assert_eq(mc.get_stage_name(), "STAGE_1_SUPPLY")

	# 未收齐物资不能触发撤离
	assert_false(mc.reach_evac_zone(), "物资未齐时不应进入 STAGE_3_HOLD_EVAC")

	assert_true(mc.collect_supply("car_key"))
	assert_eq(mc.get_stage_name(), "STAGE_1_SUPPLY", "仅收集车钥匙仍应处于阶段 1")

	assert_true(mc.collect_supply("fuel_can"))
	assert_eq(mc.get_stage_name(), "STAGE_2_CROSS_BRIDGE", "集齐双物资后应进入阶段 2")

	assert_true(mc.reach_evac_zone())
	assert_eq(mc.get_stage_name(), "STAGE_3_HOLD_EVAC", "到达撤离点后应进入阶段 3")

	mc.tick(20.0)
	assert_eq(mc.get_stage_name(), "STAGE_3_HOLD_EVAC", "坚守 20s 时尚未完成 45s")
	assert_almost_eq(mc.holdout_elapsed, 20.0, 0.01)

	mc.tick(25.0)
	assert_eq(mc.get_stage_name(), "VICTORY", "坚守满 45s 应判定 VICTORY")
	assert_true(bool(finish_args.get("victory", false)))
	var expected_stages: Array[String] = ["STAGE_1_SUPPLY", "STAGE_2_CROSS_BRIDGE", "STAGE_3_HOLD_EVAC", "VICTORY"]
	assert_eq(stage_log, expected_stages)


func test_extraction_rank_thresholds_s_a_b() -> void:
	# S 级：快速通关 + 多杀 + 爆头 + 完美闪避
	var mc_s := ExtractionMissionController.new()
	_track(mc_s)
	mc_s.start_mission()
	mc_s.collect_supply("car_key")
	mc_s.collect_supply("fuel_can")
	mc_s.reach_evac_zone()
	mc_s.record_kill(true, true)
	mc_s.record_kill(true, true)
	mc_s.record_kill(true, false)
	mc_s.record_perfect_dodge()
	mc_s.tick(45.0)
	assert_eq(mc_s.compute_rank(), "S", "高分快速撤离应获 S 评级")

	# A 级：中等击杀，超时无快速加分
	var mc_a := ExtractionMissionController.new()
	_track(mc_a)
	mc_a.start_mission()
	mc_a.collect_supply("car_key")
	mc_a.collect_supply("fuel_can")
	mc_a.reach_evac_zone()
	mc_a.record_kill(true, false)
	mc_a.record_kill(true, false)
	mc_a.record_kill(true, false)
	mc_a.elapsed_time = 130.0
	mc_a.tick(45.0)
	assert_eq(mc_a.compute_rank(), "A", "500 + 360 = 860 应获 A 评级")

	# B 级：零额外击杀且超时
	var mc_b := ExtractionMissionController.new()
	_track(mc_b)
	mc_b.start_mission()
	mc_b.collect_supply("car_key")
	mc_b.collect_supply("fuel_can")
	mc_b.reach_evac_zone()
	mc_b.elapsed_time = 140.0
	mc_b.tick(45.0)
	assert_eq(mc_b.compute_rank(), "B", "仅基础通关分 500 应获 B 评级")


func test_extraction_fail_state() -> void:
	var mc := ExtractionMissionController.new()
	_track(mc)
	mc.start_mission()
	mc.fail_mission("PLAYER_DOWN")
	assert_eq(mc.get_stage_name(), "FAILED")
	assert_eq(mc.compute_rank(), "F")
	mc.tick(60.0)
	assert_eq(mc.get_stage_name(), "FAILED", "失败后推进时间不应转为胜利")


func test_strict_zero_exploration_save_pollution() -> void:
	var snap_triggered: Array[String] = GameState.triggered_objects.duplicate()
	var snap_modules: Dictionary = GameState.modules.duplicate(true)
	var snap_travel: int = GameState.travel_count

	# 非战斗会话必须拒绝启动
	GameState.is_combat_session = false
	var mc_blocked := ExtractionMissionController.new()
	_track(mc_blocked)
	assert_false(mc_blocked.start_mission(), "非独立战斗会话下必须拒绝启动撤离任务")

	# 战斗会话运行完整流程并验证存档被拦截
	GameState.is_combat_session = true
	var arena_stub := Node3D.new()
	_track(arena_stub)
	var plugin := ExtractionModePlugin.new()
	_track(plugin)
	assert_true(plugin.setup(arena_stub, null))
	assert_true(plugin.start_extraction())
	var mc: ExtractionMissionController = plugin.get_mission_controller()
	mc.collect_supply("car_key")
	mc.collect_supply("fuel_can")
	mc.reach_evac_zone()
	mc.record_kill(true, true)
	mc.tick(45.0)

	assert_false(GameState.save_game(), "战斗会话中 GameState.save_game() 必须被拦截返回 false")
	assert_eq(GameState.triggered_objects, snap_triggered, "严禁污染探索 triggered_objects")
	assert_eq(GameState.modules, snap_modules, "严禁污染探索 modules")
	assert_eq(GameState.travel_count, snap_travel, "严禁污染探索 travel_count")


func test_plugin_setup_and_pickup_beacon_contracts() -> void:
	var arena_stub := Node3D.new()
	_track(arena_stub)
	var plugin := ExtractionModePlugin.new()
	_track(plugin)
	assert_true(plugin.setup(arena_stub, null))

	var hud: ExtractionHud = plugin.get_hud()
	assert_not_null(hud)
	assert_false(hud.is_hud_active(), "未启动撤离前 HUD 应处于隐藏状态")

	var pickups: Array[ExtractionPickup] = plugin.get_pickups()
	assert_eq(pickups.size(), 2, "应生成车钥匙与备用汽油桶两个拾取点")
	for p: ExtractionPickup in pickups:
		assert_eq(p.collision_layer, 2, "物资拾取体应位于物理层 2")
		assert_false(p.is_non_pickup_interactable(), "物资拾取体应为可拾取契约 false")
		assert_false(p.get_interaction_prompt().is_empty(), "物资拾取体应返回有效提示文本")

	var beacon: ExtractionVehicleBeacon = plugin.get_evac_beacon()
	assert_not_null(beacon)
	assert_eq(beacon.collision_layer, 2, "撤离信标应位于物理层 2")
	assert_true(beacon.is_non_pickup_interactable(), "撤离信标应为非拾取交互契约 true")

	assert_true(plugin.start_extraction())
	assert_true(hud.is_hud_active(), "启动后 HUD 应显示")
	pickups[0].on_pickup()
	pickups[1].on_pickup()
	assert_eq(plugin.get_mission_controller().get_stage_name(), "STAGE_2_CROSS_BRIDGE")
	assert_eq(beacon.beacon_state, "READY", "集齐物资后信标应切换为 READY")

	plugin.stop_extraction()
	assert_false(hud.is_hud_active(), "停止后 HUD 应隐藏")
