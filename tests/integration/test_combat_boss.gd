## 独立生存战斗模式 · 魂系精英 Boss「张塝杀猪匠 · 铁牛」端到端集成测试
## 覆盖：可弹反「!」与不可弹反「危」区分、体势崩溃与单次处决消费、爆头封顶与时空震荡波半额削韧、
##       二阶段狂暴召唤与 Attack Token 互斥、冲撞撞墙眩晕、检查点重来与零存档污染。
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


func _spawn_boss_arena() -> CombatArenaScene:
	_arena = ARENA_SCENE.instantiate() as CombatArenaScene
	add_child(_arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_arena.restart_from_boss_checkpoint(true)
	await get_tree().physics_frame
	return _arena


func test_boss_parry_only_on_parryable_windup() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	var p := arena.player
	p.global_position = Vector3(0.0, 0.02, 6.0)
	p.rotation = Vector3.ZERO
	boss.global_position = Vector3(0.0, 0.02, 4.1)
	boss.set_physics_process(false)

	# 1. 不可弹反「危」招式（跳砸）：闪避不得触发弹反、不得返还 CD、不得打断招式
	boss.force_start_move(EliteBossEnemy.MoveId.LEAP_SLAM)
	assert_true(boss.is_winding_up(), "跳砸应处于前摇状态")
	assert_false(boss.is_parryable_windup(), "橙色「危」招式必须不可弹反")

	arena.combat_component.evade_cd_timer = 0.0
	arena.combat_component._start_evade()
	assert_eq(arena.combat_component.boss_parries, 0, "对「危」招式闪避不应计入 Boss 弹反")
	assert_eq(arena.combat_component.perfect_evades, 0, "对「危」招式闪避不应触发完美闪避")
	assert_almost_eq(arena.combat_component.evade_cd_timer, arena.combat_component.evade_skill.cooldown, 0.02, "对「危」招式闪避不应返还冷却")
	assert_eq(boss.ai_state, EliteBossEnemy.AIState.WINDUP, "对「危」招式闪避不应打断 Boss 出招")

	# 2. 可弹反「!」招式（横扫剁击）：近身闪避应触发弹反踉跄 + 额外扣 45 体势 + 返还 50% 冷却
	boss.force_start_move(EliteBossEnemy.MoveId.CLEAVE)
	assert_true(boss.is_parryable_windup(), "横扫剁击应为可弹反「!」前摇")
	var posture_before := boss.current_posture
	arena.combat_component.evade_cd_timer = 0.0
	arena.combat_component.action_state = CombatComponent.ActionState.IDLE
	arena.combat_component._start_evade()

	assert_eq(arena.combat_component.boss_parries, 1, "对「!」前摇闪避应成功触发 Boss 弹反")
	assert_eq(boss.ai_state, EliteBossEnemy.AIState.PARRY_FLINCH, "弹反成功应使 Boss 进入小踉跄")
	assert_false(boss.is_staggered(), "弹反小踉跄不应直接允许 2.6x 处决")
	assert_almost_eq(posture_before - boss.current_posture, EliteBossEnemy.PARRY_BONUS_POSTURE, 0.5, "弹反应额外削减 45 点体势")
	assert_almost_eq(arena.combat_component.evade_cd_timer, arena.combat_component.evade_skill.cooldown * 0.5, 0.03, "弹反成功应返还 50% 闪避冷却")


func test_boss_posture_break_and_single_finisher_window() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	var p := arena.player
	p.global_position = Vector3(0.0, 0.02, 8.0)
	p.rotation = Vector3.ZERO
	p.set_third_person(false)
	p._cam_blend = 0.0
	boss.global_position = Vector3(0.0, 0.02, 6.4)
	boss.set_physics_process(false)
	await get_tree().physics_frame

	# 削空 240 体势触发体势崩溃
	var break_ev := DamageEvent.new()
	break_ev.base_damage = 10.0
	break_ev.poise_damage = EliteBossEnemy.MAX_POSTURE
	break_ev.attack_id = 9001
	var bres := boss.apply_damage(break_ev)
	assert_true(bool(bres.get("broke_poise", false)), "打空体势应触发破防标记")
	assert_eq(boss.ai_state, EliteBossEnemy.AIState.POSTURE_BROKEN, "Boss 应进入体势崩溃状态")
	assert_true(boss.is_staggered(), "体势崩溃期间应允许撬棍处决")

	# 第 1 棍：吃满 2.6x 处决伤害（30 * 2.6 = 78）且立即结束崩溃窗口
	arena.combat_component.switch_weapon(1)
	var hp_before_1 := boss.health.current_hp
	var hit1 := arena.combat_component.execute_melee_sweep(arena.combat_component.get_active_weapon())
	assert_eq(hit1, 1, "撬棍挥击 Boss 应去重为 1 次命中")
	assert_almost_eq(hp_before_1 - boss.health.current_hp, 30.0 * 2.6, 0.5, "第 1 棍应造成 2.6x 处决重击伤害")
	assert_false(boss.is_staggered(), "处决 1 次后必须立即结束崩溃窗口")
	assert_almost_eq(boss.current_posture, EliteBossEnemy.MAX_POSTURE, 0.1, "处决后体势应恢复满值")

	# 第 2 棍：仅造成普通连击第 2 段伤害（30 * 1.15 = 34.5），不可连嫖处决
	var hp_before_2 := boss.health.current_hp
	var hit2 := arena.combat_component.execute_melee_sweep(arena.combat_component.get_active_weapon())
	assert_eq(hit2, 1)
	assert_almost_eq(hp_before_2 - boss.health.current_hp, 30.0 * 1.15, 0.5, "崩溃结束后第 2 棍应回归普通连击伤害")


func test_boss_headshot_cap_and_chrono_shockwave_half_posture() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	boss.global_position = Vector3(0.0, 0.02, 5.5)
	arena.player.global_position = Vector3(0.0, 0.02, 4.0)
	boss.set_physics_process(false)

	# 1. 爆头倍率应封顶为 1.8x（即使手枪传入 2.2x）
	var hs_ev := DamageEvent.new()
	hs_ev.base_damage = 28.0
	hs_ev.zone = DamageEvent.HitZone.HEAD
	hs_ev.zone_multiplier = 2.2
	hs_ev.poise_damage = 20.0
	hs_ev.attack_id = 9101
	var hs_res := boss.apply_damage(hs_ev)
	assert_almost_eq(float(hs_res.get("final_damage", 0.0)), 28.0 * 1.8, 0.1, "Boss 爆头倍率应封顶 1.8x")

	# 2. 时空闪切震荡波仅扣一半体势（90 * 0.5 = 45），绝不强制破防硬直
	var posture_before := boss.current_posture
	arena.combat_component._emit_chrono_shockwave(1.0)
	assert_almost_eq(posture_before - boss.current_posture, arena.combat_component.chrono_skill.poise_damage * 0.5, 0.5, "震荡波对 Boss 仅应造成 50% 体势削减")
	assert_false(boss.is_staggered(), "震荡波绝不得强行打断 Boss 进入硬直")


func test_boss_phase_two_summon_and_attack_token_mutex() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	boss.set_physics_process(false)

	# 打到 <= 50% HP（360）触发二阶段狂暴 + 召唤 3 只狂奔者
	var ev := DamageEvent.new()
	ev.base_damage = 370.0
	ev.attack_id = 9201
	boss.apply_damage(ev)

	assert_eq(boss.phase, 2, "HP ≤ 50% 必须切入二阶段")
	assert_eq(boss.ai_state, EliteBossEnemy.AIState.PHASE_SHIFT, "转阶段应进入狂暴咆哮状态")
	var runners := arena.combat_director.get_active_zombies()
	assert_eq(runners.size(), 3, "二阶段转阶段必须召唤 3 只狂奔者")

	# 转阶段/出招期间，杂兵申请 Attack Token 必须被拒绝（防止重叠瞬秒）
	assert_true(boss.is_busy_attacking(), "转阶段期间 Boss 应处于忙碌攻击态")
	assert_false(arena.combat_director.request_attack_token(runners[0]), "Boss 出招/转阶段期间杂兵不得获得 Attack Token")


func test_boss_wall_stun_during_bull_charge() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy

	# 在 Boss 正前方放置一堵静态 WORLD 墙体
	var wall := StaticBody3D.new()
	wall.collision_layer = CombatLayers.WORLD
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6.0, 3.0, 0.6)
	cs.shape = box
	wall.add_child(cs)
	arena.add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, -14.0)

	boss.global_position = Vector3(0.0, 0.02, -12.6)
	boss.rotation = Vector3.ZERO # 朝向 -Z 墙体
	boss.force_start_move(EliteBossEnemy.MoveId.BULL_CHARGE)
	boss._launch_current_move()
	boss._charge_elapsed = 0.25
	var posture_before := boss.current_posture

	for _i in range(18):
		await get_tree().physics_frame
		if boss.ai_state == EliteBossEnemy.AIState.WALL_STUNNED:
			break

	assert_eq(boss.ai_state, EliteBossEnemy.AIState.WALL_STUNNED, "冲撞撞上 WORLD 墙体应触发撞墙眩晕")
	assert_true(boss.is_staggered(), "撞墙眩晕期间应允许撬棍处决")
	assert_almost_eq(posture_before - boss.current_posture, EliteBossEnemy.WALL_STUN_POSTURE_LOSS, 0.5, "撞墙眩晕应自损 70 点体势")


func test_boss_checkpoint_victory_and_zero_save_pollution() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	GameState.current_scene_id = "tianliu_village"
	GameState.current_era = "2008"
	GameState.save_game()
	var before_raw := FileAccess.get_file_as_string(GameState.SAVE_PATH)

	var arena := await _spawn_boss_arena()
	assert_true(arena.combat_director.boss_checkpoint_unlocked, "检查点启动应标记 boss_checkpoint_unlocked")
	assert_true(arena.combat_hud._boss_panel.visible, "Boss 登场后魂系 Boss 血条面板应可见")

	var victory_flag := [false]
	arena.combat_director.all_waves_victory.connect(func(_k: int): victory_flag[0] = true)

	# 击杀 Boss
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	var kill_ev := DamageEvent.new()
	kill_ev.base_damage = 9999.0
	kill_ev.attack_id = 9999
	boss.apply_damage(kill_ev)

	assert_eq(arena.combat_director.boss_stage, CombatDirector.BossStage.BOSS_DEFEATED, "击杀 Boss 后应切入 BOSS_DEFEATED 演出阶段")
	# 推进结算延迟
	arena.combat_director._physics_process(CombatDirector.BOSS_VICTORY_DELAY + 0.1)
	assert_true(victory_flag[0], "击杀 Boss 演出结束后应触发全胜利结算")

	arena.queue_free()
	_arena = null
	await get_tree().process_frame
	await get_tree().process_frame

	var after_raw := FileAccess.get_file_as_string(GameState.SAVE_PATH)
	assert_eq(after_raw, before_raw, "精英 Boss 战全程不得污染原版探索存档")
	assert_false(GameState.is_combat_session, "退出战斗后必须恢复 is_combat_session = false")


func test_sekiro_deflect_and_mikiri_counter() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	var p := arena.player
	p.global_position = Vector3(0.0, 0.02, 6.0)
	p.rotation = Vector3.ZERO
	boss.global_position = Vector3(0.0, 0.02, 4.1)
	boss.set_physics_process(false)

	# 1. 持精钢消防斧右键 240ms 完美弹刀：零扣血 + 反削 Boss 52 体势 + 涨战意
	arena.combat_component.switch_weapon(1)
	arena.combat_component.set_melee_guard(true)
	var hp_before := arena.combat_component.health.current_hp
	var posture_before := boss.current_posture
	boss.force_start_move(EliteBossEnemy.MoveId.CLEAVE)
	var hit_applied := arena.combat_component.receive_boss_attack(boss, 30.0, Vector3.BACK, 6.0, 0.6, false)
	assert_false(hit_applied, "240ms 完美弹刀必须完全化解可格挡劈砍伤害")
	assert_almost_eq(arena.combat_component.health.current_hp, hp_before, 0.01, "完美弹刀玩家应零扣血")
	assert_eq(arena.combat_component.perfect_deflects, 1, "应记录 1 次完美弹刀")
	assert_almost_eq(posture_before - boss.current_posture, CombatComponent.DEFLECT_BOSS_POSTURE, 0.5, "弹刀应反削 Boss 52 体势")
	assert_gt(arena.combat_component.fury_meter, 10.0, "弹刀应积累归乡战意")

	# 2. 只狼见切识破（Mikiri）：Boss 冲撞冲刺期迎面闪避直接踩断并暴削 85 体势
	boss.force_start_move(EliteBossEnemy.MoveId.BULL_CHARGE)
	boss._launch_current_move()
	assert_true(boss.is_mikiri_counterable(), "冲撞冲刺期必须可触发见切识破")
	var posture_pre_mikiri := boss.current_posture
	arena.combat_component.evade_cd_timer = 0.0
	arena.combat_component.action_state = CombatComponent.ActionState.IDLE
	arena.combat_component._start_evade()
	assert_almost_eq(posture_pre_mikiri - boss.current_posture, CombatComponent.MIKIRI_BOSS_POSTURE, 0.5, "见切识破应暴削 85 点体势")
	assert_eq(boss.ai_state, EliteBossEnemy.AIState.PARRY_FLINCH, "识破后 Boss 应进入踉跄状态")


func test_new_weapons_firebomb_fury_and_boss_spectacle_skills() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	var p := arena.player
	p.global_position = Vector3(0.0, 0.02, 8.0)
	p.rotation = Vector3.ZERO
	boss.global_position = Vector3(0.0, 0.02, 4.5)
	boss.set_physics_process(false)

	# 1. 双管猎枪（槽位 2）与独立弹匣切换
	arena.combat_component.switch_weapon(2)
	assert_eq(arena.combat_component.get_active_weapon().weapon_id, "shotgun_double")
	assert_eq(arena.combat_component.mag_ammo, 2, "双管猎枪初始应有 2 发装弹")

	# 2. 土制燃烧瓶投掷与落地火焰区
	arena.combat_component._release_firebomb_projectile()
	assert_eq(arena._firebombs.size(), 1, "应生成 1 枚飞行燃烧瓶")
	var hp_pre_fire := boss.health.current_hp
	arena._detonate_firebomb(boss.global_position, arena.combat_component.firebomb_skill)
	assert_lt(boss.health.current_hp, hp_pre_fire, "燃烧瓶爆炸应对范围内 Boss 造成伤害")
	assert_eq(arena._flame_zones.size(), 1, "燃烧瓶爆炸后应留下持续灼烧火区")

	# 3. 归乡战意子弹时间（敌人减速 55%）
	arena.combat_component.fury_meter = CombatComponent.MAX_FURY
	arena.combat_component._start_fury_overdrive()
	assert_true(arena.combat_component.is_fury_active, "战意满按 X 应激活过载")
	assert_almost_eq(arena.combat_director.get_enemy_time_scale(), 0.55, 0.01, "战意过载期间敌人时间流速应降至 0.55")

	# 4. Boss 新大招：血刃月牙气斩 & 屠戮血柱
	boss.force_start_move(EliteBossEnemy.MoveId.BLOOD_WAVE)
	boss._launch_current_move()
	assert_eq(arena._blood_waves.size(), 1, "Boss 血刃气斩应发射 1 道实体月牙波")

	boss.force_start_move(EliteBossEnemy.MoveId.SLAUGHTER_PILLARS)
	boss._launch_current_move()
	assert_eq(arena._slaughter_pillars.size(), 3, "Boss 屠戮血柱应生成 3 处延迟爆发预警阵")

	# 5. Boss 气场与眼窝校准校验
	assert_true(boss._aura_root != null and boss._aura_root.visible, "Boss 激活时余烬气场根节点应可见")
	if not boss.eye_light_meshes.is_empty():
		assert_lt(boss.eye_light_meshes[0].position.y, 0.0, "Boss 眼珠必须位于 Head 骨原点下方眼窝处，不得漂浮在额头")


func test_aaa_lock_on_stamina_chain_dodge_universal_deflect_and_flasks() -> void:
	var arena := await _spawn_boss_arena()
	var boss: EliteBossEnemy = arena.combat_director.boss_enemy
	boss.global_position = Vector3(0.0, 0.02, -6.0)
	boss.set_physics_process(false)
	var cc := arena.combat_component

	# 1. 目标锁定优先锁定 Boss
	cc.toggle_lock_on()
	assert_eq(cc.locked_target, boss, "中键/Tab 应优先锁定活跃 Boss")
	cc.toggle_lock_on()
	assert_null(cc.locked_target, "再次按下应解除锁定")

	# 2. 精力条支持连续 3 次侧翻（100 精力 / 每次 30）
	cc.stamina = CombatComponent.MAX_STAMINA
	for i in range(3):
		cc.evade_cd_timer = 0.0
		cc.action_state = CombatComponent.ActionState.IDLE
		cc.buffer_action("evade")
		cc._physics_process(0.016)
		assert_eq(cc.action_state, CombatComponent.ActionState.EVADE, "第 %d 次连续侧翻应成功触发" % (i + 1))
	assert_almost_eq(cc.stamina, 10.0, 1.0, "连续 3 次侧翻后应剩余 10 点精力")

	# 3. 持手枪状态下按 G/Alt 瞬时切斧并开启 0.32s 弹刀格挡
	cc.action_state = CombatComponent.ActionState.IDLE
	cc.switch_weapon(0)
	assert_eq(cc.active_weapon_idx, 0)
	cc.set_melee_guard(true, true)
	assert_eq(cc.active_weapon_idx, 1, "全武器瞬时弹刀应自动切到精钢消防斧")
	assert_true(cc.is_guarding, "应立即进入架刀格挡态")

	# 4. H 键伤药瓶回血（3 瓶，每瓶回 60 HP）
	cc.set_melee_guard(false)
	cc.health.current_hp = 35.0
	cc.flask_charges = 3
	cc._start_heal_flask()
	cc._physics_process(0.30)
	assert_eq(cc.flask_charges, 2, "喝药后应消耗 1 瓶伤药")
	assert_almost_eq(cc.health.current_hp, 95.0, 0.5, "单瓶伤药应恢复 60 点生命")
