## 原神借鉴原型：切人状态不变量 & 性能对比 & HUD 壳层空间校验测试
extends GutTest

var _prev_char_id: String = "default"
var _prev_combat_session: bool = false


func before_each() -> void:
	_prev_char_id = GameState.selected_character_id
	_prev_combat_session = GameState.is_combat_session
	GameState.is_combat_session = false
	GameState.selected_character_id = "default"


func after_each() -> void:
	GameState.is_combat_session = _prev_combat_session
	GameState.set_selected_character(_prev_char_id)


func _spawn_player_and_proto(variant: int) -> Dictionary:
	var player_ps := load("res://scenes/world/player.tscn") as PackedScene
	var player := player_ps.instantiate() as CharacterBody3D
	add_child_autofree(player)
	var proto := CharacterSwitchProto.new()
	proto.variant = variant
	add_child_autofree(proto)
	proto.attach_player(player)
	return {"player": player, "proto": proto}


func test_switch_latency_cold_vs_prewarmed_s2_s3() -> void:
	# S1 冷加载切人（首次加载 9.36 MB xiaoying.glb）
	var r1 := _spawn_player_and_proto(CharacterSwitchProto.SwitchVariant.S1_BASELINE_COLD)
	var p1: CharacterSwitchProto = r1["proto"]
	assert_true(p1.request_switch("xiaoying"), "S1 应允许切换至小樱")
	var cold_ms := p1.last_switch_latency_ms
	assert_eq(p1.disk_flush_count, 1, "S1 每次切人都会立刻写磁盘")

	# S2 预热后切人（原神光柱 + 冷却 + 写盘防抖）
	GameState.selected_character_id = "default"
	var r2 := _spawn_player_and_proto(CharacterSwitchProto.SwitchVariant.S2_GENSHIN_PILLAR)
	var p2: CharacterSwitchProto = r2["proto"]
	var warm_cost_ms := p2.prewarm_roster()
	assert_true(p2.request_switch("xiaoying"), "S2 预热后应允许切换")
	var s2_ms := p2.last_switch_latency_ms
	assert_eq(p2.last_vfx_node_name, "ProtoSwitchPillarVFX", "S2 应挂载竖向光柱过渡节点")
	assert_true(p2.frame0_tree_active, "S2 第 0 帧 AnimationTree 应已激活并同步姿态（防 T-pose 闪帧）")
	assert_eq(p2.disk_flush_count, 0, "S2 切人瞬间不应阻塞写盘（应防抖）")

	# S3 预热后胶片柔光切人
	GameState.selected_character_id = "default"
	var r3 := _spawn_player_and_proto(CharacterSwitchProto.SwitchVariant.S3_FILM_SOFT_FADE)
	var p3: CharacterSwitchProto = r3["proto"]
	p3.prewarm_roster()
	assert_true(p3.request_switch("kunkun"), "S3 预热后应允许切至坤坤")
	var s3_ms := p3.last_switch_latency_ms
	assert_eq(p3.last_vfx_node_name, "ProtoSwitchFilmHaloVFX", "S3 应挂载暖金光环过渡节点")
	assert_true(p3.frame0_tree_active, "S3 第 0 帧 AnimationTree 应已激活")

	print("[PROTO_BENCH] cold_S1=%.2fms | prewarm_cost=%.2fms | hot_S2=%.2fms | hot_S3=%.2fms" % [cold_ms, warm_cost_ms, s2_ms, s3_ms])
	assert_lt(s2_ms, 30.0, "预热后 S2 切人应控制在 30ms 内避免主线程卡顿")
	assert_lt(s3_ms, 30.0, "预热后 S3 切人应控制在 30ms 内")


func test_switch_invariants_cooldown_spam_postures_and_guards() -> void:
	var r := _spawn_player_and_proto(CharacterSwitchProto.SwitchVariant.S2_GENSHIN_PILLAR)
	var player: CharacterBody3D = r["player"]
	var proto: CharacterSwitchProto = r["proto"]
	proto.prewarm_roster()

	# 1. 保留姿态不变量（蹲伏 + 游泳 + 朝向）
	player.set("is_crouching", true)
	player.set("is_swimming", true)
	player.rotation.y = 1.25
	assert_true(proto.request_switch("xiaoying"), "首次切人应成功")
	assert_true(bool(player.get("is_crouching")), "切人不得丢失下蹲状态")
	assert_true(bool(player.get("is_swimming")), "切人不得丢失游泳状态")
	assert_almost_eq(player.rotation.y, 1.25, 0.001, "切人不得重置角色朝向")

	# 2. 0.8s 冷却内连按 10 次狂点：全部拒绝且零写盘
	for _i in range(10):
		assert_false(proto.request_switch("kunkun"), "冷却期内必须拒绝狂点切人")
	assert_eq(proto.last_reject_reason, "cooldown")
	assert_eq(proto.disk_flush_count, 0, "连按期间不得触发任何磁盘写操作")

	# 3. 冷却结束但处于驾车 / 对话 / 锁输入态时必须拦截
	proto.step_simulation(0.85)
	proto.set_external_guards(true, false)
	assert_false(proto.request_switch("kunkun"), "驾车中不得原地切人")
	assert_eq(proto.last_reject_reason, "in_vehicle")

	proto.set_external_guards(false, true)
	assert_false(proto.request_switch("kunkun"), "对话中不得切人")
	assert_eq(proto.last_reject_reason, "in_dialogue")

	proto.set_external_guards(false, false)
	player.set("input_locked", true)
	assert_false(proto.request_switch("kunkun"), "输入锁定时不得切人")
	assert_eq(proto.last_reject_reason, "input_locked")

	# 4. 解除锁定后可正常切换；等待防抖期满后只写 1 次盘
	player.set("input_locked", false)
	assert_true(proto.request_switch("kunkun"), "解除阻断后应允许切至坤坤")
	proto.step_simulation(1.6)
	assert_eq(proto.disk_flush_count, 1, "多次切换在防抖窗口结束后应合并为 1 次落盘")


func test_combat_session_zero_save_pollution_and_off_field_roster() -> void:
	GameState.is_combat_session = true
	var r := _spawn_player_and_proto(CharacterSwitchProto.SwitchVariant.S2_GENSHIN_PILLAR)
	var proto: CharacterSwitchProto = r["proto"]
	proto.prewarm_roster()

	var off_before := proto.get_off_field_roster("default")
	assert_eq(off_before, ["xiaoying", "kunkun"], "3 人池仅显示后台 2 人")

	assert_true(proto.request_switch("xiaoying"))
	proto.step_simulation(2.0)
	assert_eq(proto.disk_flush_count, 0, "战斗隔离会话中切人绝不可写盘污染探索配置")
	assert_eq(proto.get_off_field_roster("xiaoying"), ["default", "kunkun"], "切换后后台队列应自动剔除当前在场角色")


func test_hud_shell_metrics_pc_and_mobile() -> void:
	var hud := HudShellProto.new()
	add_child_autofree(hud)

	for style in [
		HudShellProto.ShellStyle.H0_CURRENT_BOXED,
		HudShellProto.ShellStyle.H1_GENSHIN_GLASS,
		HudShellProto.ShellStyle.H2_HOMECOMING_INK_PAPER,
	]:
		for vp in [Vector2(1280, 720), Vector2(2670, 1200)]:
			hud.build_layout(style, vp, ["xiaoying", "kunkun"])
			hud.set_cooldown_display(0.6)
			var m := hud.measure_layout_metrics()
			print("[HUD_PROTO] %s @ %s | occ=%.2f%% | center60_clear=%.2f%% | overlaps=%d | party_rows=%d" % [
				m["style"], m["viewport"], m["total_occlusion_pct"], m["center_60_clear_pct"], m["widget_overlaps"], m["party_rows"]
			])
			assert_eq(int(m["widget_overlaps"]), 0, "原型 HUD 控件之间不得重叠")
			assert_eq(int(m["party_rows"]), 2, "仅显示后台 2 名角色")
			assert_gte(float(m["center_60_clear_pct"]), 95.0, "中央 60% 核心视野应保持 >=95% 净空")
