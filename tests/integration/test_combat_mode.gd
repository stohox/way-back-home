## 独立战斗模式端到端集成测试
## 覆盖：双年代 NavMesh 构建、1P/3P 远程爆头命中一致性、近战弧形扫掠去重与硬直处决、
##       2008 时空闪切安全切换、以及独立战斗模式对原版探索存档的零污染与清理。
extends GutTest

const ARENA_SCENE := preload("res://scenes/combat/tianliu_combat.tscn")

var _arena: CombatArenaScene = null


func after_each() -> void:
	if _arena != null and is_instance_valid(_arena):
		_arena.queue_free()
		_arena = null
	GameState.is_combat_session = false
	EraController.is_transitioning = false
	await get_tree().process_frame


func _spawn_arena() -> CombatArenaScene:
	_arena = ARENA_SCENE.instantiate() as CombatArenaScene
	add_child(_arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	return _arena


func test_combat_arena_builds_dual_era_navmeshes() -> void:
	var arena := await _spawn_arena()
	assert_not_null(arena.nav_builder, "应构建 DualEraNavBuilder")
	var p08 := arena.nav_builder.nav_region_2008.navigation_mesh.get_polygon_count()
	var p26 := arena.nav_builder.nav_region_2026.navigation_mesh.get_polygon_count()
	assert_gt(p08, 40, "2008 NavMesh 应包含完整可通行地面多边形")
	assert_gt(p26, 40, "2026 NavMesh 应包含完整可通行地面多边形")
	assert_true(GameState.is_combat_session, "战斗场景激活期间必须开启存档隔离标记")


func test_1p_and_3p_ranged_aim_headshot_parity() -> void:
	var arena := await _spawn_arena()
	arena.combat_director.stop_encounter()
	var p := arena.player
	p.input_locked = true
	p.global_position = Vector3(0.0, 0.02, 10.0)
	p.rotation = Vector3.ZERO

	# 激活 1 只静止测试丧尸在正前方 5.5m
	var z: ZombieEnemy = arena.combat_director._pool[0]
	z.activate_from_pool(Vector3(0.0, 0.02, 4.5), ZombieEnemy.Archetype.SHAMBLER, arena.combat_director, p, CombatLayers.NAV_ERA_2026, arena.combat_director._pool)
	z.set_physics_process(false)
	await get_tree().physics_frame

	var head_pt := z.global_position + Vector3(0.0, 1.56, -0.04)
	for tp in [false, true]:
		p.set_third_person(tp)
		p._cam_blend = 1.0 if tp else 0.0
		var head := p.get_node("Head") as Node3D
		var sa := p.get_node("Head/CameraSpringArm") as SpringArm3D
		var cam := p.get_node("Head/CameraSpringArm/Camera3D") as Camera3D
		head.position = Vector3(0.0, p._current_eye_y, -0.10 if not tp else 0.0)
		sa.spring_length = 2.30 if tp else 0.0
		sa.position = Vector3(0.30, 0.08, 0.0) if tp else Vector3.ZERO
		cam.position = Vector3(0.0, 0.0, 2.30 if tp else 0.0)
		for _it in range(6):
			var d := head_pt - cam.global_position
			p.rotation.y = atan2(-d.x, -d.z)
			head.rotation.x = atan2(d.y, maxf(0.001, Vector2(d.x, d.z).length()))
		await get_tree().physics_frame

		var solved := arena.combat_component.solve_ranged_aim_ray(0.0)
		var hit: Dictionary = solved["hit"]
		assert_false(hit.is_empty(), "1P/3P 均应命中目标 (tp=%s)" % str(tp))
		var hb := hit.get("collider") as Hurtbox3D
		assert_not_null(hb, "应命中 Hurtbox3D (tp=%s)" % str(tp))
		assert_eq(hb.zone, DamageEvent.HitZone.HEAD, "两阶段视差校正后 1P 与 3P 均应精准爆头 (tp=%s)" % str(tp))


func test_melee_sweep_dedup_and_stagger_finisher() -> void:
	var arena := await _spawn_arena()
	arena.combat_director.stop_encounter()
	var p := arena.player
	p.global_position = Vector3(0.0, 0.02, 10.0)
	p.rotation = Vector3.ZERO
	p.set_third_person(false)
	p._cam_blend = 0.0

	var z: ZombieEnemy = arena.combat_director._pool[0]
	z.activate_from_pool(Vector3(0.0, 0.02, 8.6), ZombieEnemy.Archetype.SHAMBLER, arena.combat_director, p, CombatLayers.NAV_ERA_2026, arena.combat_director._pool)
	z.set_physics_process(false)
	# 人工置入破韧硬直状态
	z.health.stagger_timer = 1.5
	z.ai_state = ZombieEnemy.AIState.STAGGERED
	await get_tree().physics_frame

	var hp_before := z.health.current_hp
	arena.combat_component.switch_weapon(1) # 切换至撬棍
	var hit_cnt := arena.combat_component.execute_melee_sweep(arena.combat_component.get_active_weapon())
	assert_eq(hit_cnt, 1, "单次挥棍面对 3 个部位 Hurtbox 应去重为 1 次命中")
	var expected_dmg := 30.0 * 2.6 # base_damage(30) * finisher_multiplier(2.6) = 78
	assert_almost_eq(hp_before - z.health.current_hp, expected_dmg, 0.5, "命中硬直丧尸应触发 2.6x 重击处决伤害")


func test_chrono_rift_switches_era_and_restores_safely() -> void:
	var arena := await _spawn_arena()
	assert_true(arena.era_2026.visible and not arena.era_2008.visible, "默认应处于 2026 战斗场景")

	arena.combat_component._start_chrono_phase()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(arena.combat_component.is_chrono_phased, "应激活时空闪切异位面状态")
	assert_true(arena.era_2008.visible and not arena.era_2026.visible, "闪切后应切换至 2008 场景")
	assert_true(arena.combat_component.health.is_invulnerable(), "闪切期间玩家应具备无敌/脱战保护")

	arena.combat_component._end_chrono_phase()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_false(arena.combat_component.is_chrono_phased, "结束后应关闭异位面状态")
	assert_true(arena.era_2026.visible and not arena.era_2008.visible, "结束后应恢复 2026 场景")


func test_combat_mode_zero_save_pollution_and_clean_teardown() -> void:
	# 写入一份已知原版探索存档快照
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	GameState.current_scene_id = "qiaodong_market"
	GameState.current_era = "2008"
	GameState.save_game()
	var before_raw := FileAccess.get_file_as_string(GameState.SAVE_PATH)

	# 进入战斗并触发时空闪切
	var arena := await _spawn_arena()
	arena.combat_component._start_chrono_phase()
	await get_tree().physics_frame
	arena.combat_component._end_chrono_phase()
	await get_tree().physics_frame

	# 退出清理
	arena.queue_free()
	_arena = null
	await get_tree().process_frame
	await get_tree().process_frame

	var after_raw := FileAccess.get_file_as_string(GameState.SAVE_PATH)
	assert_eq(after_raw, before_raw, "进出独立战斗模式并切年代绝不得污染原版 save_slot_1.json")
	assert_false(GameState.is_combat_session, "退出战斗场景后 is_combat_session 必须自动复位为 false")
