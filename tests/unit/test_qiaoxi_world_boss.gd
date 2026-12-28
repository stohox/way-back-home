## 验证桥西地域 Boss「桥西剑鬼 · 万般机巧，风霜旧影」完整 5 段式闭环
extends GutTest

var _prev_boss_mod: Dictionary = {}
var _prev_wallet_mod: Dictionary = {}


func before_each() -> void:
	_prev_boss_mod = GameState.get_module("qiaoxi_world_boss")
	_prev_wallet_mod = GameState.get_module("wallet")
	GameState.set_module("qiaoxi_world_boss", {}, false)
	GameState.set_module("wallet", {"rmb_2026": 0, "coin_2008": 0}, false)


func after_each() -> void:
	GameState.set_module("qiaoxi_world_boss", _prev_boss_mod, false)
	GameState.set_module("wallet", _prev_wallet_mod, false)


func test_config_shaders_and_arena_setup() -> void:
	assert_true(FeatureFlags.is_enabled("qiaoxi_world_boss"), "qiaoxi_world_boss 开关应已启用")
	assert_true(ResourceLoader.exists("res://assets/shaders/boss_kenki_aura.gdshader"), "应存在霜蓝战气与消散 Shader")
	assert_true(ResourceLoader.exists("res://assets/shaders/boss_ground_telegraph.gdshader"), "应存在六边形预警阵 Shader")

	var player := Node3D.new()
	player.position = Vector3(-52.5, 0.12, -28.0) # 桥西下河滩
	add_child_autofree(player)

	var plugin := QiaoxiWorldBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(player)

	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.DORMANT, "玩家在桥西下河滩时 Boss 应处于休眠态")
	var bnode := plugin.get_boss_node()
	assert_not_null(bnode, "应生成 Boss 节点")
	assert_true(bnode.is_in_group("fantasy_bosses"), "Boss 应注册进 fantasy_bosses 组以接通全武器受击")
	assert_almost_eq(plugin.arena_center.x, -100.0, 0.1)
	assert_almost_eq(plugin.arena_center.z, -60.0, 0.1)


func test_full_five_stage_loop_awakening_phase2_stun_dissolve_and_chest() -> void:
	var player := Node3D.new()
	player.position = Vector3(-92.0, 0.05, -60.0) # 进入 16m 接战圈
	add_child_autofree(player)

	var plugin := QiaoxiWorldBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(player)

	# 1. 觉醒缓冲期（不可伤、允许准备）
	assert_true(plugin.start_awakening(), "应顺利触发觉醒起势")
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.AWAKENING)
	var hp_before := plugin.hp
	plugin.on_hit_by_player(player.global_position, 8.0, 100.0, "消防斧")
	assert_eq(plugin.hp, hp_before, "觉醒起势期间应处于缓冲无敌保护")

	# 2. 进入战斗并打入二阶段（HP <= 55% 触发六边形冰霜重砸）
	plugin.state = QiaoxiWorldBossPlugin.State.COMBAT_IDLE
	plugin.on_hit_by_player(player.global_position, 8.0, 480.0, "双管猎枪")
	assert_eq(plugin.phase, 2, "血量跌破 55% 应切入二阶段")
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.FROST_HEX_SLAM, "二阶段应立刻施放浮空霜域重砸")

	# 3. 眩晕破绽窗享 1.55x 暴击倍率
	plugin.state = QiaoxiWorldBossPlugin.State.STUNNED
	var hp_stun := plugin.hp
	plugin.on_hit_by_player(player.global_position, 8.0, 100.0, "消防斧")
	assert_almost_eq(hp_stun - plugin.hp, 155.0, 0.5, "硬直窗口内应享受 1.55x 暴击增伤")

	# 4. 击杀瞬间进入消散态，同秒原地刷出物理层 2 实体宝箱
	plugin.on_hit_by_player(player.global_position, 8.0, 999.0, "双管猎枪")
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.DEFEATED_DISSOLVE, "清空血量应进入瓦解消散演出")
	assert_not_null(plugin._chest, "击败同秒应在场中刷出实体桥西征讨宝匣")
	assert_eq(plugin._chest.collision_layer, 2, "宝匣必须遵循物理层 2 交互契约")
	assert_true(plugin._chest.get_interaction_prompt().contains("宝匣"))

	# 5. 开启宝箱：弹出横排奖励卡 + 免体力发钱包币 + 模块落盘
	plugin._chest.on_interact()
	assert_true(plugin._chest.is_opened, "交互后宝匣应已开启")
	assert_true(plugin._hud.is_reward_open(), "开箱应展示电影黑边横排奖品卡")
	assert_eq(int(GameState.get_module_value("qiaoxi_world_boss", "defeats", 0)), 1, "应记录击败次数")
	assert_eq(int(GameState.get_module_value("wallet", "rmb_2026", 0)), 88, "应发放 88 元乡土赏金")
	assert_eq(int(GameState.get_module_value("wallet", "coin_2008", 0)), 15, "应发放 15 角童年零花")

	# 6. 关闭奖励卡进入可重复挑战冷却
	plugin._hud.close_reward_overlay()
	assert_false(plugin._hud.is_reward_open())
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.RESPAWN_COOLDOWN, "领奖完毕后应进入刷新冷却")


func test_fighting_boss_with_melee_and_guns_never_triggers_police() -> void:
	var p_packed := load("res://scenes/world/player.tscn") as PackedScene
	var player := p_packed.instantiate() as CharacterBody3D
	player.position = Vector3(-98.2, 0.05, -60.0) # 站在剑鬼身前 1.8m
	player.rotation.y = PI * 0.5 # 面向 -X（朝向 Boss -100, -60）
	add_child_autofree(player)

	var boss_plugin := QiaoxiWorldBossPlugin.new()
	add_child_autofree(boss_plugin)
	boss_plugin.setup(player)
	boss_plugin.state = QiaoxiWorldBossPlugin.State.COMBAT_IDLE

	var sandbox := TownSandboxCombatPlugin.new()
	add_child_autofree(sandbox)
	sandbox.setup(player)

	# 1. 掏出双管猎枪在 Boss 擂台开火打 Boss
	sandbox.equip_slot(4)
	sandbox.perform_attack()
	var police := sandbox.get_police_system()
	assert_eq(police.stars, 0, "在 Boss 擂台开枪打 Boss 绝不可触发警察通缉星级")
	assert_almost_eq(police.heat, 0.0, 0.01, "在 Boss 擂台开枪打 Boss 通缉热度必须保持 0")

	# 2. 切消防斧近战劈砍 Boss
	sandbox._cooldown_left = 0.0
	sandbox.equip_slot(1)
	sandbox.perform_attack()
	assert_eq(police.stars, 0, "近战打 Boss 绝不可触发警察追捕")
	assert_almost_eq(police.heat, 0.0, 0.01, "近战打 Boss 通缉热度必须保持 0")


func test_independent_party_hp_heal_item_and_ko_autoswitch() -> void:
	var prev_cid := GameState.selected_character_id
	GameState.selected_character_id = "default"

	var player := Node3D.new()
	player.position = Vector3(-92.0, 0.05, -60.0)
	add_child_autofree(player)

	var plugin := QiaoxiWorldBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(player)
	plugin.state = QiaoxiWorldBossPlugin.State.COMBAT_IDLE

	assert_almost_eq(plugin.get_character_hp("default"), 1000.0, 0.1)
	assert_almost_eq(plugin.get_character_hp("xiaoying"), 900.0, 0.1)
	assert_almost_eq(plugin.get_character_hp("kunkun"), 1100.0, 0.1)

	# 主角 default 受伤，绝不影响 xiaoying 与 kunkun 的独立血量
	plugin._damage_player_if_in_radius(player.global_position, 5.0, 350.0)
	assert_almost_eq(plugin.get_character_hp("default"), 650.0, 0.1, "default 应独立扣血")
	assert_almost_eq(plugin.get_character_hp("xiaoying"), 900.0, 0.1, "xiaoying 血量绝不应被共享扣减")
	assert_almost_eq(plugin.get_character_hp("kunkun"), 1100.0, 0.1, "kunkun 血量绝不应被共享扣减")

	# 使用回血补给（H 键 / 按钮）：回 35% 上限，消耗 1 次补给并进入 4s 冷却
	assert_true(plugin.use_heal_item(), "受伤后应可正常使用补给道具回血")
	assert_almost_eq(plugin.get_character_hp("default"), 1000.0, 0.1, "default 应恢复至满血 1000")
	assert_eq(plugin.heal_charges, 2, "补给次数应从 3 减至 2")
	assert_false(plugin.use_heal_item(), "冷却中或满血时应拒绝重复触发")

	# default 血量归零后自动切至下一位存活角色，而非整队直接团灭撤退
	plugin._player_invuln_timer = 0.0
	plugin._damage_player_if_in_radius(player.global_position, 5.0, 1200.0)
	assert_almost_eq(plugin.get_character_hp("default"), 0.0, 0.1, "default 应倒地归零")
	assert_false(plugin.is_character_alive("default"))
	assert_ne(GameState.selected_character_id, "default", "在场角色倒地后应自动切换至存活队友")
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.COMBAT_IDLE, "仍有队友存活时不应中断 Boss 战")

	# 连续击倒剩余 2 名队友才触发全队撤退并重置满血
	plugin._player_invuln_timer = 0.0
	plugin._damage_player_if_in_radius(player.global_position, 5.0, 1200.0)
	plugin._player_invuln_timer = 0.0
	plugin._damage_player_if_in_radius(player.global_position, 5.0, 1200.0)
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.DORMANT, "3 名角色全倒后应撤退休整")
	assert_almost_eq(plugin.get_character_hp("default"), 1000.0, 0.1, "撤退后全队血量应补满")
	assert_almost_eq(plugin.get_character_hp("xiaoying"), 900.0, 0.1)
	assert_almost_eq(plugin.get_character_hp("kunkun"), 1100.0, 0.1)

	GameState.selected_character_id = prev_cid


func test_boss_respawn_countdown_and_auto_respawn() -> void:
	var player := Node3D.new()
	player.position = Vector3(-92.0, 0.05, -60.0)
	add_child_autofree(player)

	var plugin := QiaoxiWorldBossPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(player)

	plugin.state = QiaoxiWorldBossPlugin.State.RESPAWN_COOLDOWN
	plugin._state_timer = 12.0
	plugin._boss_root.visible = false
	plugin._process(0.5)

	assert_gt(plugin.get_respawn_remaining(), 10.0, "应暴露可读的 Boss 刷新倒计时")
	assert_true(plugin._respawn_label.visible, "刷新冷却期间场中 3D 倒计时标牌应可见")
	assert_true(plugin._respawn_label.text.contains("刷新倒计时"), "3D 标牌应包含刷新倒计时文案")

	# 推进倒计时归零，Boss 应自动重新现身回到 DORMANT
	plugin._process(12.5)
	assert_eq(plugin.state, QiaoxiWorldBossPlugin.State.DORMANT, "倒计时归零后 Boss 应自动重新刷新")
	assert_true(plugin._boss_root.visible, "刷新后 Boss 本体应重新可见")
	assert_false(plugin._respawn_label.visible, "刷新后 3D 倒计时标牌应隐藏")


func test_five_star_police_can_evade_and_exit_cleanly() -> void:
	var player := CharacterBody3D.new()
	player.position = Vector3(0.0, 0.0, 0.0)
	add_child_autofree(player)

	var police := TownPoliceSystem.new()
	add_child_autofree(police)
	police.setup(player)
	police.set_era_override("2008")

	# 1. 打满 5 星后主动退出机制（F9 / HUD 退出按钮）必须瞬间清零
	police.report_crime("assault_police", 100.0)
	assert_eq(police.stars, 5, "应先升至 5 星联防/通缉")
	police.exit_wanted_voluntarily()
	assert_eq(police.stars, 0, "主动退出后 5 星通缉必须立刻清零")
	assert_almost_eq(police.heat, 0.0, 0.01)

	# 2. 切换年代（2008 <-> 2026）自动解除 5 星追捕
	police.report_crime("assault_police", 100.0)
	assert_eq(police.stars, 5)
	police._on_era_changed_clear("2026")
	assert_eq(police.stars, 0, "切换年代应自动消除 5 星联防标记")

	# 3. 远离警力/联防时不再被“赶来中车辆”永久死锁，能平滑消星至 0
	police.set_era_override("2008")
	police.report_crime("assault_police", 100.0)
	assert_eq(police.stars, 5)
	# 玩家位于 (0,0,0)，警车/摩托出生在 >100m 之外，不构成 45m 内近身压迫
	for _i in range(40):
		police._physics_process(0.5)
		if police.stars == 0:
			break
	assert_eq(police.stars, 0, "脱离 45m 视野后 5 星通缉必须在有限时间内平滑消星归零")
