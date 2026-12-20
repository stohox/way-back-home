## 战斗核心逻辑确定性单元测试
## 覆盖：伤害管线与部位倍率、单次攻击去重、破韧硬直与腿部致残、无敌帧与局部顿帧、Attack Token 并发上限、输入缓冲取消换弹
extends GutTest


func test_damage_event_zone_multipliers() -> void:
	var pistol := WeaponConfig.create_default_pistol()
	var ev_head := DamageEvent.new()
	ev_head.base_damage = pistol.base_damage
	ev_head.zone = DamageEvent.HitZone.HEAD
	ev_head.zone_multiplier = pistol.headshot_multiplier
	assert_almost_eq(ev_head.get_final_damage(), 28.0 * 2.2, 0.01, "爆头应准确应用 2.2x 倍率")

	var ev_leg := DamageEvent.new()
	ev_leg.base_damage = pistol.base_damage
	ev_leg.zone = DamageEvent.HitZone.LEGS
	ev_leg.zone_multiplier = pistol.leg_multiplier
	assert_almost_eq(ev_leg.get_final_damage(), 28.0 * 0.78, 0.01, "腿部应准确应用 0.78x 倍率")


func test_hitbox_attack_id_deduplication() -> void:
	var hp := HealthPoiseComponent.new()
	hp.max_hp = 100.0
	add_child_autofree(hp)

	var applied_count := 0
	for _i in range(3):
		var ev := DamageEvent.new()
		ev.base_damage = 30.0
		ev.attack_id = 777
		var res := hp.apply_damage(ev)
		if res["applied"]:
			applied_count += 1

	assert_eq(applied_count, 1, "同一 attack_id 命中多部位 Hurtbox 时必须去重为严格 1 次伤害")
	assert_almost_eq(hp.current_hp, 70.0, 0.01, "血量应仅扣除 1 次 30 点")


func test_poise_break_stagger_and_leg_cripple() -> void:
	var hp := HealthPoiseComponent.new()
	hp.max_hp = 120.0
	hp.max_poise = 45.0
	hp.stagger_duration = 1.4
	add_child_autofree(hp)

	var ev1 := DamageEvent.new()
	ev1.base_damage = 20.0
	ev1.poise_damage = 25.0
	ev1.zone = DamageEvent.HitZone.LEGS
	ev1.causes_cripple = true
	ev1.cripple_duration = 4.5
	ev1.attack_id = 1
	var r1 := hp.apply_damage(ev1)
	assert_true(r1["crippled"], "腿部命中应触发致残减速")
	assert_true(hp.is_crippled(), "致残状态应激活")
	assert_false(r1["broke_poise"], "25 削韧不应击破 45 韧性")

	var ev2 := DamageEvent.new()
	ev2.base_damage = 20.0
	ev2.poise_damage = 25.0
	ev2.attack_id = 2
	var r2 := hp.apply_damage(ev2)
	assert_true(r2["broke_poise"], "累计 50 削韧应击破 45 韧性并触发硬直")
	assert_true(hp.is_staggered(), "破韧后应进入硬直状态")


func test_invulnerability_frames_and_hitstop_pause() -> void:
	var hp := HealthPoiseComponent.new()
	hp.max_hp = 100.0
	hp.max_poise = 20.0
	hp.stagger_duration = 1.0
	add_child_autofree(hp)

	hp.grant_invulnerability(0.35)
	var ev := DamageEvent.new()
	ev.base_damage = 25.0
	ev.attack_id = 10
	var blocked := hp.apply_damage(ev)
	assert_false(blocked["applied"], "无敌帧内应拦截伤害")
	assert_eq(blocked["blocked_reason"], "invulnerable")

	# 推进 0.40s 让无敌帧结束
	hp.tick(0.40)
	assert_false(hp.is_invulnerable(), "0.40s 后无敌帧应过期")

	var ev2 := DamageEvent.new()
	ev2.base_damage = 25.0
	ev2.poise_damage = 25.0
	ev2.hitstop_duration = 0.06
	ev2.attack_id = 11
	var hit := hp.apply_damage(ev2)
	assert_true(hit["applied"], "无敌帧结束后应正常受击")
	assert_true(hp.is_in_hitstop(), "受击应激活局部顿帧")
	var stag_before := hp.stagger_timer
	hp.tick(0.03)
	assert_almost_eq(hp.stagger_timer, stag_before, 0.001, "局部顿帧期间硬直计时器应暂停流逝")


func test_attack_token_concurrency_cap_and_post_gap() -> void:
	var root_n := Node3D.new()
	add_child_autofree(root_n)
	var director := CombatDirector.new()
	add_child_autofree(director)
	director.setup(root_n, null, null)
	director.current_wave = 1 # Wave 1 max_tokens = 1, post_gap = 0.45s

	var z0: ZombieEnemy = director._pool[0]
	var z1: ZombieEnemy = director._pool[1]
	z0.ai_state = ZombieEnemy.AIState.APPROACH
	z1.ai_state = ZombieEnemy.AIState.APPROACH

	assert_true(director.request_attack_token(z0), "第 1 只丧尸应获得 Attack Token")
	assert_false(director.request_attack_token(z1), "Wave 1 并发上限为 1，第 2 只丧尸必须被拒绝")
	assert_eq(director.get_active_token_count(), 1)
	assert_eq(director.max_concurrent_tokens_observed, 1)

	# 释放 Token 后应进入全局冷却间隔（防止紧贴重叠瞬秒）
	director.release_attack_token(z0)
	assert_eq(director.get_active_token_count(), 0)
	assert_false(director.request_attack_token(z1), "释放后在 post_gap 间隔期内不应立即发放新 Token")


func test_input_buffer_evade_cancels_reload_with_iframes() -> void:
	var player_packed := preload("res://scenes/world/player.tscn")
	var p := player_packed.instantiate() as CharacterBody3D
	add_child_autofree(p)
	var comp := CombatComponent.new()
	add_child_autofree(comp)
	await get_tree().process_frame
	comp.setup(p, null)

	comp.mag_ammo = 2
	comp.buffer_action("reload")
	comp._physics_process(0.016)
	assert_eq(comp.action_state, CombatComponent.ActionState.RELOAD, "应进入换弹状态")

	# 换弹途中按闪避应立即取消换弹并获得无敌帧
	comp.buffer_action("evade")
	comp._physics_process(0.016)
	assert_eq(comp.action_state, CombatComponent.ActionState.EVADE, "输入缓冲闪避应能即时取消换弹")
	assert_true(comp.health.is_invulnerable(), "闪避启动后应获得无敌帧")
	comp.teardown()
