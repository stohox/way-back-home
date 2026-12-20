## 玩家战斗核心组件（与 player.gd 严格解耦）
##
## 职责：
## - 数据驱动武器切换（[1] 9mm 手枪 / [2] 锈蚀撬棍）与帧级动作状态机（Startup / Active / Recovery / Reload / Evade）
## - 140ms 输入缓冲、动作取消窗口、局部顿帧、RE2 凝视准星收束、后坐力与 Trauma 镜头微震
## - 实验 B 验证的双视角命中校准：远程两阶段视差校正 + 近战相机偏航弧形扫掠（单次挥砍去重 + 硬直处决）
## - 双技能：紧急闪避推开（含 350ms 无敌帧与完美闪避反推）+ 2008 时空闪切震荡波
class_name CombatComponent
extends Node

signal weapon_changed(weapon: WeaponConfig, mag_ammo: int, reserve_ammo: int)
signal ammo_changed(mag_ammo: int, reserve_ammo: int)
signal reload_progress(ratio: float, active: bool)
signal hit_confirmed(zone: DamageEvent.HitZone, final_damage: float, broke_poise: bool, crippled: bool, killed: bool, is_finisher: bool)
signal skill_state_changed(evade_cd_ratio: float, chrono_cd_ratio: float, chrono_active_ratio: float)
signal combat_callout(text: String, color: Color)
signal player_damaged(damage: float, current_hp: float, max_hp: float)
signal player_died()
signal chrono_phase_changed(active: bool)
signal shot_fired_visual(origin: Vector3, hit_pos: Vector3, hit_enemy: bool)
signal shockwave_visual(origin: Vector3, radius: float)

enum ActionState {
	IDLE,
	STARTUP,
	ACTIVE,
	RECOVERY,
	RELOAD,
	EVADE,
}

const INPUT_BUFFER_WINDOW := 0.140 # 140ms 输入缓冲

var player: CharacterBody3D = null
var director: Node = null
var health: HealthPoiseComponent = null

## 武器与技能配置
var weapons: Array[WeaponConfig] = []
var active_weapon_idx: int = 0
var mag_ammo: int = 8
var reserve_ammo: int = 24
var evade_skill: SkillConfig = null
var chrono_skill: SkillConfig = null

## 状态机与帧级计时
var action_state: ActionState = ActionState.IDLE
var _state_elapsed: float = 0.0
var _action_total_elapsed: float = 0.0
var _active_fired_this_swing: bool = false
var _combo_index: int = 0
var _combo_reset_timer: float = 0.0
var _attack_seq_id: int = 100

## 输入缓冲
var _buffered_action: String = ""
var _buffer_timer: float = 0.0

## 准星收束 / 扩散 / 镜头微震
var current_spread_deg: float = 3.2
var _focus_blend: float = 0.0
var _bloom_deg: float = 0.0
var _trauma: float = 0.0
var _shake_time: float = 0.0
var _recoil_recover_pitch: float = 0.0

## 技能冷却与状态
var evade_cd_timer: float = 0.0
var chrono_cd_timer: float = 0.0
var chrono_active_timer: float = 0.0
var is_chrono_phased: bool = false
var _evade_dir: Vector3 = Vector3.ZERO

## 武器 1P / 3P 轻量视觉节点
var _fp_weapon_pivot: Node3D = null
var _fp_pistol_mesh: Node3D = null
var _fp_crowbar_mesh: Node3D = null
var _tp_weapon_attach: BoneAttachment3D = null
var _tp_pistol_mesh: Node3D = null
var _tp_crowbar_mesh: Node3D = null
var _muzzle_flash: MeshInstance3D = null
var _muzzle_flash_timer: float = 0.0
var _weapon_recoil_offset: Vector3 = Vector3.ZERO
var _weapon_swing_rot: Vector3 = Vector3.ZERO

## 统计遥测
var shots_fired: int = 0
var hits_landed: int = 0
var headshots: int = 0
var perfect_evades: int = 0


func setup(p_player: CharacterBody3D, p_director: Node = null) -> void:
	player = p_player
	director = p_director

	weapons = [
		WeaponConfig.create_default_pistol(),
		WeaponConfig.create_default_crowbar(),
	]
	evade_skill = SkillConfig.create_emergency_evade()
	chrono_skill = SkillConfig.create_chrono_rift()

	if health == null:
		health = HealthPoiseComponent.new()
		health.name = "PlayerHealthPoise"
		health.max_hp = 100.0
		health.max_poise = 60.0
		add_child(health)
		health.died.connect(_on_player_died)

	reset_combat_state()
	if player != null:
		player.combat_mode_active = true
		_setup_weapon_visuals()


func reset_combat_state() -> void:
	active_weapon_idx = 0
	var pistol := weapons[0]
	mag_ammo = pistol.mag_size
	reserve_ammo = pistol.initial_reserve
	action_state = ActionState.IDLE
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_combo_index = 0
	_combo_reset_timer = 0.0
	_buffered_action = ""
	_buffer_timer = 0.0
	_bloom_deg = 0.0
	_focus_blend = 0.0
	_trauma = 0.0
	evade_cd_timer = 0.0
	chrono_cd_timer = 0.0
	chrono_active_timer = 0.0
	is_chrono_phased = false
	shots_fired = 0
	hits_landed = 0
	headshots = 0
	perfect_evades = 0
	if health != null:
		health.reset_full()
	if player != null:
		player.has_external_velocity = false
		player.external_cam_shake = Vector3.ZERO
		player.combat_move_speed_scale = 1.0
	_sync_weapon_mesh_visibility()
	weapon_changed.emit(get_active_weapon(), mag_ammo, reserve_ammo)
	ammo_changed.emit(mag_ammo, reserve_ammo)


func teardown() -> void:
	if player != null and is_instance_valid(player):
		player.combat_mode_active = false
		player.has_external_velocity = false
		player.external_cam_shake = Vector3.ZERO
		player.combat_move_speed_scale = 1.0
	if _fp_weapon_pivot != null and is_instance_valid(_fp_weapon_pivot):
		_fp_weapon_pivot.queue_free()
	if _tp_weapon_attach != null and is_instance_valid(_tp_weapon_attach):
		_tp_weapon_attach.queue_free()
	_fp_weapon_pivot = null
	_tp_weapon_attach = null


func get_active_weapon() -> WeaponConfig:
	return weapons[active_weapon_idx]


func add_ammo(amount: int) -> void:
	reserve_ammo += maxi(0, amount)
	ammo_changed.emit(mag_ammo, reserve_ammo)
	CombatSfxSynth.play("pickup_ammo", -6.0, 1.0)
	combat_callout.emit("+%d 发 9mm 弹药" % amount, Color(0.96, 0.88, 0.55))


func heal_player(amount: float) -> float:
	if health == null:
		return 0.0
	var healed := health.heal(amount)
	if healed > 0.0:
		CombatSfxSynth.play("pickup_ammo", -5.0, 1.25)
		combat_callout.emit("恢复生命 +%d" % int(roundf(healed)), Color(0.55, 0.95, 0.65))
		player_damaged.emit(0.0, health.current_hp, health.max_hp)
	return healed


## 丧尸攻击命中玩家入口（受无敌帧与时空异位面保护）
func receive_enemy_attack(attacker: Node3D, damage: float, reach: float) -> bool:
	if player == null or health == null or health.is_dead:
		return false
	if is_chrono_phased:
		return false
	var dist := player.global_position.distance_to(attacker.global_position)
	if dist > reach + 0.35:
		return false
	var ev := DamageEvent.new()
	ev.base_damage = damage
	ev.poise_damage = 18.0
	ev.hitstop_duration = 0.040
	ev.source = attacker
	var res := health.apply_damage(ev)
	if not res.get("applied", false):
		return false
	# 玩家受击后赋予 0.45s 保护无敌帧，防止极端瞬秒
	health.grant_invulnerability(0.45)
	add_trauma(0.52)
	CombatSfxSynth.play("player_hurt", -3.0, randf_range(0.92, 1.06))
	player_damaged.emit(damage, health.current_hp, health.max_hp)
	return true


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if player == null or not player.combat_mode_active or player.input_locked or (health != null and health.is_dead):
		return
	if player.is_photo_mode or player.is_inspect_camera:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not OS.has_feature("android"):
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			buffer_action("attack")
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			switch_weapon((active_weapon_idx + 1) % weapons.size())
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			switch_weapon((active_weapon_idx + weapons.size() - 1) % weapons.size())
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_1:
			switch_weapon(0)
			get_viewport().set_input_as_handled()
		elif k == KEY_2:
			switch_weapon(1)
			get_viewport().set_input_as_handled()
		elif k == KEY_R:
			buffer_action("reload")
			get_viewport().set_input_as_handled()
		elif k == KEY_SPACE or k == KEY_F:
			buffer_action("evade")
			get_viewport().set_input_as_handled()
		elif k == KEY_Q:
			buffer_action("chrono")
			get_viewport().set_input_as_handled()


func buffer_action(action_name: String) -> void:
	_buffered_action = action_name
	_buffer_timer = INPUT_BUFFER_WINDOW


func switch_weapon(idx: int) -> void:
	if idx < 0 or idx >= weapons.size() or idx == active_weapon_idx:
		return
	if action_state == ActionState.EVADE:
		return
	active_weapon_idx = idx
	if action_state == ActionState.RELOAD:
		action_state = ActionState.IDLE
		reload_progress.emit(0.0, false)
	_combo_index = 0
	_sync_weapon_mesh_visibility()
	CombatSfxSynth.play("reload", -10.0, 1.35)
	weapon_changed.emit(get_active_weapon(), mag_ammo, reserve_ammo)


func _physics_process(delta: float) -> void:
	if player == null or not player.combat_mode_active:
		return
	if health != null:
		health.tick(delta)
		if health.is_dead:
			player.has_external_velocity = false
			player.external_cam_shake = Vector3.ZERO
			return

	# 冷却计时推进
	evade_cd_timer = maxf(0.0, evade_cd_timer - delta)
	chrono_cd_timer = maxf(0.0, chrono_cd_timer - delta)
	if is_chrono_phased:
		chrono_active_timer -= delta
		if chrono_active_timer <= 0.0:
			_end_chrono_phase()

	skill_state_changed.emit(
		evade_cd_timer / maxf(0.01, evade_skill.cooldown),
		chrono_cd_timer / maxf(0.01, chrono_skill.cooldown),
		(chrono_active_timer / maxf(0.01, chrono_skill.duration)) if is_chrono_phased else 0.0
	)

	# 局部顿帧（仅定格武器动作进度，不卡死物理与相机）
	var in_hitstop := health != null and health.is_in_hitstop()

	# 输入缓冲倒计时与消费
	if _buffer_timer > 0.0:
		_buffer_timer = maxf(0.0, _buffer_timer - delta)
		if _buffer_timer <= 0.0:
			_buffered_action = ""

	if not in_hitstop and not _buffered_action.is_empty():
		_try_consume_buffered_action()

	if _combo_reset_timer > 0.0:
		_combo_reset_timer = maxf(0.0, _combo_reset_timer - delta)
		if _combo_reset_timer <= 0.0:
			_combo_index = 0

	# 推进帧级动作状态机
	if not in_hitstop:
		_tick_action_state(delta)

	# 准星收束 / 扩散（RE2 凝视聚焦收束）
	_update_reticle_spread(delta)
	# Trauma 镜头微震与后坐力回正
	_update_camera_feedback(delta)
	# 武器 1P / 3P 动画与枪口火光
	_update_weapon_visuals(delta)


func _try_consume_buffered_action() -> void:
	var w := get_active_weapon()
	var can_cancel := (action_state == ActionState.IDLE) or (action_state == ActionState.RELOAD) or (action_state == ActionState.RECOVERY and _action_total_elapsed >= w.cancel_window_start)

	if _buffered_action == "evade":
		if evade_cd_timer <= 0.0 and (can_cancel or action_state == ActionState.STARTUP):
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_evade()
	elif _buffered_action == "chrono":
		if chrono_cd_timer <= 0.0 and not is_chrono_phased and action_state != ActionState.EVADE:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_chrono_phase()
	elif _buffered_action == "reload":
		if action_state == ActionState.IDLE and w.kind == WeaponConfig.WeaponKind.RANGED:
			if mag_ammo < w.mag_size and reserve_ammo > 0:
				_buffered_action = ""
				_buffer_timer = 0.0
				_start_reload()
			else:
				_buffered_action = ""
	elif _buffered_action == "attack":
		var can_attack := (action_state == ActionState.IDLE) or (action_state == ActionState.RECOVERY and _action_total_elapsed >= w.cancel_window_start + 0.05)
		if can_attack:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_attack()


func _start_attack() -> void:
	var w := get_active_weapon()
	if w.kind == WeaponConfig.WeaponKind.RANGED:
		if mag_ammo <= 0:
			CombatSfxSynth.play("dry_fire", -4.0)
			if reserve_ammo > 0:
				_start_reload()
			else:
				combat_callout.emit("弹药耗尽！按 2 切撬棍近战", Color(1.0, 0.45, 0.35))
			return
	action_state = ActionState.STARTUP
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_active_fired_this_swing = false
	if w.kind == WeaponConfig.WeaponKind.MELEE:
		CombatSfxSynth.play("melee_swing", -5.0, 0.94 + float(_combo_index) * 0.09)


func _start_reload() -> void:
	action_state = ActionState.RELOAD
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	CombatSfxSynth.play("reload", -5.0, 1.0)
	reload_progress.emit(0.0, true)


func _start_evade() -> void:
	if action_state == ActionState.RELOAD:
		reload_progress.emit(0.0, false)
	action_state = ActionState.EVADE
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	evade_cd_timer = evade_skill.cooldown
	if health != null:
		health.grant_invulnerability(evade_skill.iframes_duration)

	# 闪避方向：优先按当前移动输入，无输入则向后急退
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_dir.length() > 0.1:
		_evade_dir = (player.transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	else:
		_evade_dir = (player.transform.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	_evade_dir.y = 0.0
	if _evade_dir.length() < 0.01:
		_evade_dir = Vector3.BACK
	_evade_dir = _evade_dir.normalized()

	CombatSfxSynth.play("dodge_whoosh", -4.0, randf_range(0.96, 1.08))
	_check_perfect_evade_shove()


## 紧急推开 & 完美闪避反推判定（若附近存在处于 WINDUP 前摇的丧尸，打断其攻击、返还 50% CD 并触发硬直！）
func _check_perfect_evade_shove() -> void:
	if director == null or not director.has_method("get_active_zombies"):
		return
	var zombies: Array = director.call("get_active_zombies")
	var triggered_perfect := false
	_attack_seq_id += 1
	var aid := _attack_seq_id

	for z in zombies:
		if not is_instance_valid(z) or not z.is_active():
			continue
		var diff: Vector3 = z.global_position - player.global_position
		diff.y = 0.0
		var dist := diff.length()
		if dist <= evade_skill.radius:
			var is_windup: bool = z.is_winding_up()
			var ev := DamageEvent.new()
			ev.base_damage = evade_skill.damage if is_windup else 4.0
			ev.poise_damage = evade_skill.poise_damage if is_windup else 22.0
			ev.knockback_impulse = (diff.normalized() if dist > 0.05 else -player.global_transform.basis.z) * evade_skill.knockback_strength
			ev.hitstop_duration = evade_skill.hitstop_duration if is_windup else 0.025
			ev.is_stagger_counter = is_windup
			ev.attack_id = aid
			ev.source = player
			z.apply_damage(ev)
			if is_windup:
				triggered_perfect = true

	if triggered_perfect:
		perfect_evades += 1
		evade_cd_timer *= (1.0 - evade_skill.perfect_refund_ratio)
		if health != null:
			health.apply_hitstop(evade_skill.hitstop_duration)
		add_trauma(0.32)
		combat_callout.emit("完美闪避反推！冷却减半 · 敌方硬直", Color(0.45, 0.96, 1.0))


func _start_chrono_phase() -> void:
	is_chrono_phased = true
	chrono_active_timer = chrono_skill.duration
	chrono_cd_timer = chrono_skill.cooldown
	if health != null:
		health.grant_invulnerability(chrono_skill.iframes_duration)
	player.combat_move_speed_scale = 1.28
	CombatSfxSynth.play("chrono_pulse", -3.0, 1.08)
	_emit_chrono_shockwave(1.0)
	chrono_phase_changed.emit(true)
	combat_callout.emit("2008 时空闪切 · 脱离围堵 (%.1fs)" % chrono_skill.duration, Color(0.98, 0.84, 0.45))


func _end_chrono_phase() -> void:
	is_chrono_phased = false
	chrono_active_timer = 0.0
	if player != null:
		player.combat_move_speed_scale = 1.0
	CombatSfxSynth.play("chrono_pulse", -3.5, 0.86)
	_emit_chrono_shockwave(0.75)
	chrono_phase_changed.emit(false)
	combat_callout.emit("回归 2026 · 时空震荡冲击!", Color(0.65, 0.88, 1.0))


func _emit_chrono_shockwave(power_scale: float) -> void:
	shockwave_visual.emit(player.global_position + Vector3(0.0, 0.8, 0.0), chrono_skill.radius)
	add_trauma(0.38 * power_scale)
	if director == null or not director.has_method("get_active_zombies"):
		return
	_attack_seq_id += 1
	var aid := _attack_seq_id
	for z in director.call("get_active_zombies"):
		if not is_instance_valid(z) or not z.is_active():
			continue
		var diff: Vector3 = z.global_position - player.global_position
		diff.y = 0.0
		var dist := diff.length()
		if dist <= chrono_skill.radius:
			var ev := DamageEvent.new()
			ev.base_damage = chrono_skill.damage * power_scale
			ev.poise_damage = chrono_skill.poise_damage * power_scale
			ev.knockback_impulse = (diff.normalized() if dist > 0.05 else Vector3.FORWARD) * (chrono_skill.knockback_strength * power_scale)
			ev.hitstop_duration = chrono_skill.hitstop_duration
			ev.is_stagger_counter = true
			ev.attack_id = aid
			ev.source = player
			var res: Dictionary = z.apply_damage(ev)
			if res.get("applied", false):
				hit_confirmed.emit(DamageEvent.HitZone.TORSO, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), false, bool(res.get("killed", false)), false)


func _tick_action_state(delta: float) -> void:
	var w := get_active_weapon()
	_state_elapsed += delta
	_action_total_elapsed += delta

	match action_state:
		ActionState.STARTUP:
			if _state_elapsed >= w.startup_time:
				action_state = ActionState.ACTIVE
				_state_elapsed = 0.0
				_execute_active_hit_frame()

		ActionState.ACTIVE:
			if _state_elapsed >= w.active_time:
				action_state = ActionState.RECOVERY
				_state_elapsed = 0.0

		ActionState.RECOVERY:
			if _state_elapsed >= w.recovery_time:
				action_state = ActionState.IDLE
				_state_elapsed = 0.0

		ActionState.RELOAD:
			var ratio := clampf(_state_elapsed / maxf(0.1, w.reload_time), 0.0, 1.0)
			reload_progress.emit(ratio, true)
			if _state_elapsed >= w.reload_time:
				var need := w.mag_size - mag_ammo
				var take := mini(need, reserve_ammo)
				mag_ammo += take
				reserve_ammo -= take
				ammo_changed.emit(mag_ammo, reserve_ammo)
				reload_progress.emit(1.0, false)
				action_state = ActionState.IDLE
				CombatSfxSynth.play("reload", -6.0, 1.18)

		ActionState.EVADE:
			var prog := clampf(_state_elapsed / maxf(0.05, evade_skill.duration), 0.0, 1.0)
			var dash_spd := evade_skill.dash_speed * (1.0 - prog * 0.55)
			player.has_external_velocity = true
			player.external_velocity_override = _evade_dir * dash_spd
			if _state_elapsed >= evade_skill.duration:
				player.has_external_velocity = false
				action_state = ActionState.IDLE


func _execute_active_hit_frame() -> void:
	if _active_fired_this_swing:
		return
	_active_fired_this_swing = true
	var w := get_active_weapon()
	if w.kind == WeaponConfig.WeaponKind.RANGED:
		_fire_ranged_shot(w)
	else:
		execute_melee_sweep(w)


## 实验 B 验证的最优远程瞄准方案：两阶段视差校正（相机准星射线求焦点 -> 枪口遮挡验算）
func solve_ranged_aim_ray(spread_rad: float = 0.0) -> Dictionary:
	var cam := player.get_node("Head/CameraSpringArm/Camera3D") as Camera3D
	var space := player.get_world_3d().direct_space_state
	var cam_pos := cam.global_position
	var cam_fwd := -cam.global_transform.basis.z
	var muzzle := _get_muzzle_world_pos()
	var mask := CombatLayers.WORLD | CombatLayers.ENEMY_HURTBOX

	# 应用散布偏转（聚焦凝视时近似零散布）
	var aim_dir := cam_fwd
	if spread_rad > 0.0001:
		var rx := randf_range(-spread_rad, spread_rad)
		var ry := randf_range(-spread_rad, spread_rad)
		aim_dir = (cam_fwd + cam.global_transform.basis.x * rx + cam.global_transform.basis.y * ry).normalized()

	# Stage 1: 3P 下从跳过玩家身位后的深度起射，寻找准星所指真实世界点
	var start_skip := 0.05
	if player._cam_blend > 0.15:
		var sa := player.get_node_or_null("Head/CameraSpringArm") as SpringArm3D
		start_skip = (sa.get_hit_length() if sa != null else player.third_person_arm_length) + 0.05
	var q1 := PhysicsRayQueryParameters3D.create(cam_pos + aim_dir * start_skip, cam_pos + aim_dir * 45.0, mask)
	q1.collide_with_areas = true
	q1.collide_with_bodies = true
	q1.exclude = [player.get_rid()]
	var h1 := space.intersect_ray(q1)
	var focal_pt := cam_pos + aim_dir * 45.0
	if not h1.is_empty():
		focal_pt = h1["position"]

	# 贴脸最小汇聚距离夹紧，避免枪口反向射击
	if muzzle.distance_to(focal_pt) < 0.65:
		focal_pt = muzzle + aim_dir * 2.0

	# Stage 2: 从枪口向焦点发射最终验证射线（防止 3P 右肩穿掩体偷射）
	var final_dir := (focal_pt - muzzle).normalized()
	var q2 := PhysicsRayQueryParameters3D.create(muzzle, muzzle + final_dir * 45.0, mask)
	q2.collide_with_areas = true
	q2.collide_with_bodies = true
	q2.exclude = [player.get_rid()]
	var h2 := space.intersect_ray(q2)
	return {
		"muzzle": muzzle,
		"dir": final_dir,
		"hit": h2,
		"end_pos": h2["position"] if not h2.is_empty() else (muzzle + final_dir * 45.0),
	}


func _fire_ranged_shot(w: WeaponConfig) -> void:
	mag_ammo = maxi(0, mag_ammo - 1)
	shots_fired += 1
	ammo_changed.emit(mag_ammo, reserve_ammo)

	var solved := solve_ranged_aim_ray(deg_to_rad(current_spread_deg))
	var muzzle: Vector3 = solved["muzzle"]
	var final_dir: Vector3 = solved["dir"]
	var hit: Dictionary = solved["hit"]
	var end_pos: Vector3 = solved["end_pos"]

	# 枪声、枪口火光、扩散与后坐力抬枪
	CombatSfxSynth.play("pistol_fire", -4.5, randf_range(0.95, 1.06))
	_muzzle_flash_timer = 0.045
	_weapon_recoil_offset = Vector3(0.0, 0.025, 0.085)
	_bloom_deg = minf(6.5, _bloom_deg + w.bloom_per_shot_deg)
	var head_node := player.get_node("Head") as Node3D
	var kick_rad := deg_to_rad(w.recoil_pitch_deg * (0.68 if player.is_focus_zooming else 1.0))
	head_node.rotation.x = clampf(head_node.rotation.x + kick_rad, -player.look_limit_1p, player.look_limit_1p)
	_recoil_recover_pitch += kick_rad * 0.55
	add_trauma(w.trauma_on_fire)

	var hit_enemy := false
	if not hit.is_empty():
		var collider: Object = hit["collider"]
		if collider is Hurtbox3D:
			var hb := collider as Hurtbox3D
			var target := hb.owner_actor
			if target != null and target.has_method("apply_damage"):
				hit_enemy = true
				hits_landed += 1
				_attack_seq_id += 1
				var ev := DamageEvent.new()
				ev.base_damage = w.base_damage
				ev.zone = hb.zone
				ev.poise_damage = w.poise_damage
				ev.knockback_impulse = Vector3(final_dir.x, 0.0, final_dir.z).normalized() * w.knockback_strength
				ev.hit_position = hit["position"]
				ev.hit_normal = hit["normal"]
				ev.attack_id = _attack_seq_id
				ev.source = player

				if hb.zone == DamageEvent.HitZone.HEAD:
					ev.zone_multiplier = w.headshot_multiplier
					ev.poise_damage = w.poise_damage * 2.15 # 爆头高概率直接破韧硬直！
					ev.hitstop_duration = w.hitstop_weakpoint
					headshots += 1
				elif hb.zone == DamageEvent.HitZone.LEGS:
					ev.zone_multiplier = w.leg_multiplier
					ev.causes_cripple = true
					ev.cripple_duration = 4.5
					ev.hitstop_duration = w.hitstop_normal
				else:
					ev.zone_multiplier = 1.0
					ev.hitstop_duration = w.hitstop_normal

				var res: Dictionary = target.call("apply_damage", ev)
				if res.get("applied", false):
					if health != null:
						health.apply_hitstop(ev.hitstop_duration * 0.5)
					if hb.zone == DamageEvent.HitZone.HEAD:
						CombatSfxSynth.play("hit_headshot", -3.5, randf_range(0.95, 1.05))
					else:
						CombatSfxSynth.play("hit_flesh", -5.0, randf_range(0.92, 1.08))
					hit_confirmed.emit(hb.zone, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), bool(res.get("crippled", false)), bool(res.get("killed", false)), false)

	shot_fired_visual.emit(muzzle, end_pos, hit_enemy)


## 实验 B 验证的最优近战方案：相机水平偏航锚定弧形扫掠 + 单次挥砍去重 + 硬直处决（2.6x）
func execute_melee_sweep(w: WeaponConfig) -> int:
	var cam := player.get_node("Head/CameraSpringArm/Camera3D") as Camera3D
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = -player.global_transform.basis.z
		fwd.y = 0.0
	fwd = fwd.normalized()

	var space := player.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = w.melee_sweep_radius
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = sphere
	sq.collision_mask = CombatLayers.ENEMY_HURTBOX
	sq.collide_with_areas = true
	sq.collide_with_bodies = false
	sq.transform = Transform3D.IDENTITY.translated(player.global_position + Vector3(0.0, 1.02, 0.0) + fwd * 1.15)

	var hits := space.intersect_shape(sq, 24)
	_attack_seq_id += 1
	var aid := _attack_seq_id
	var seen_actors := {}
	var hit_count := 0

	var combo_dmg_mul := float(w.combo_damage_multipliers[mini(_combo_index, w.combo_damage_multipliers.size() - 1)])
	var combo_poise_mul := float(w.combo_poise_multipliers[mini(_combo_index, w.combo_poise_multipliers.size() - 1)])

	# 挥棍视觉摆动
	var swing_sign := -1.0 if (_combo_index % 2 == 0) else 1.0
	_weapon_swing_rot = Vector3(deg_to_rad(-55.0), deg_to_rad(68.0 * swing_sign), deg_to_rad(-25.0 * swing_sign))

	for h in hits:
		var area := h["collider"] as Hurtbox3D
		if area == null or area.owner_actor == null:
			continue
		var actor: Node3D = area.owner_actor as Node3D
		if actor == null or seen_actors.has(actor.get_instance_id()):
			continue
		var to_t := actor.global_position - player.global_position
		to_t.y = 0.0
		var dist := to_t.length()
		if dist > w.melee_reach:
			continue
		if dist > 0.15 and fwd.dot(to_t.normalized()) < cos(deg_to_rad(w.melee_half_angle_deg)):
			continue

		seen_actors[actor.get_instance_id()] = true
		var is_finisher: bool = actor.has_method("is_staggered") and bool(actor.call("is_staggered"))

		var ev := DamageEvent.new()
		ev.base_damage = w.base_damage * combo_dmg_mul
		ev.zone = DamageEvent.HitZone.TORSO
		ev.zone_multiplier = w.finisher_multiplier if is_finisher else 1.0
		ev.poise_damage = w.poise_damage * combo_poise_mul
		ev.knockback_impulse = (to_t.normalized() if dist > 0.05 else fwd) * (w.knockback_strength * (1.75 if is_finisher else 1.0))
		ev.hitstop_duration = w.hitstop_weakpoint if is_finisher else w.hitstop_normal
		ev.is_finisher = is_finisher
		ev.hit_position = actor.global_position + Vector3(0.0, 1.15, 0.0)
		ev.attack_id = aid
		ev.source = player

		if actor.has_method("apply_damage"):
			var res: Dictionary = actor.call("apply_damage", ev)
			if res.get("applied", false):
				hit_count += 1
				hits_landed += 1
				if health != null:
					health.apply_hitstop(ev.hitstop_duration)
				add_trauma(0.42 if is_finisher else w.trauma_on_fire)
				CombatSfxSynth.play("hit_headshot" if is_finisher else "hit_flesh", -3.0, 0.85 if is_finisher else randf_range(0.92, 1.08))
				if is_finisher:
					combat_callout.emit("重击处决！", Color(1.0, 0.85, 0.28))
				hit_confirmed.emit(ev.zone, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), false, bool(res.get("killed", false)), is_finisher)

	_combo_index = (_combo_index + 1) % 3
	_combo_reset_timer = w.combo_reset_window
	return hit_count


func _get_muzzle_world_pos() -> Vector3:
	if _fp_weapon_pivot != null and is_instance_valid(_fp_weapon_pivot) and not player.is_third_person:
		return _fp_weapon_pivot.global_transform * Vector3(0.0, 0.04, -0.34)
	var eye_y: float = player._current_eye_y
	return player.global_transform * Vector3(0.22, eye_y - 0.16, -0.45)


func _update_reticle_spread(delta: float) -> void:
	var w := get_active_weapon()
	var focus_target := 1.0 if player.is_focus_zooming else 0.0
	_focus_blend = move_toward(_focus_blend, focus_target, delta / maxf(0.05, w.focus_converge_time))
	_bloom_deg = maxf(0.0, _bloom_deg - w.bloom_decay_per_sec * delta)
	var move_penalty := clampf(Vector2(player.velocity.x, player.velocity.z).length() / 4.5, 0.0, 1.0) * 1.15
	current_spread_deg = lerpf(w.hip_spread_deg, w.focus_spread_deg, _focus_blend) + _bloom_deg + move_penalty * (1.0 - _focus_blend * 0.65)


func _update_camera_feedback(delta: float) -> void:
	_shake_time += delta * 42.0
	if _trauma > 0.0:
		var mag := _trauma * _trauma * 0.055
		player.external_cam_shake = Vector3(
			sin(_shake_time * 1.3) * mag,
			cos(_shake_time * 1.7) * mag,
			0.0
		)
		_trauma = maxf(0.0, _trauma - delta * 2.2)
	else:
		player.external_cam_shake = Vector3.ZERO

	if _recoil_recover_pitch > 0.0005:
		var step := minf(_recoil_recover_pitch, delta * deg_to_rad(5.5))
		var head_node := player.get_node("Head") as Node3D
		head_node.rotation.x -= step
		_recoil_recover_pitch -= step


func _setup_weapon_visuals() -> void:
	var cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
	if cam != null:
		_fp_weapon_pivot = Node3D.new()
		_fp_weapon_pivot.name = "CombatFPWeaponPivot"
		_fp_weapon_pivot.position = Vector3(0.24, -0.22, -0.44)
		cam.add_child(_fp_weapon_pivot)
		_fp_pistol_mesh = _create_pistol_mesh()
		_fp_crowbar_mesh = _create_crowbar_mesh()
		_fp_weapon_pivot.add_child(_fp_pistol_mesh)
		_fp_weapon_pivot.add_child(_fp_crowbar_mesh)

		# 枪口火光球（轻量 Emissive，不用 OmniLight 省 Iris Xe 开销）
		_muzzle_flash = MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.065
		_muzzle_flash.mesh = fm
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(1.0, 0.88, 0.45)
		fmat.emission_enabled = true
		fmat.emission = Color(1.0, 0.72, 0.25)
		fmat.emission_energy_multiplier = 6.0
		_muzzle_flash.material_override = fmat
		_muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_muzzle_flash.position = Vector3(0.0, 0.04, -0.32)
		_muzzle_flash.visible = false
		_fp_pistol_mesh.add_child(_muzzle_flash)

	# 3P 挂载至 2026 主角骨骼 Hand.R（盘点确认 20 根骨骼含 Hand.R）
	var m26 := player.get_node_or_null("VisualPivot/Model2026")
	var skel := _find_skeleton(m26)
	if skel != null and skel.find_bone("Hand.R") != -1:
		_tp_weapon_attach = BoneAttachment3D.new()
		_tp_weapon_attach.name = "CombatTPHandR"
		_tp_weapon_attach.bone_name = "Hand.R"
		skel.add_child(_tp_weapon_attach)
		_tp_pistol_mesh = _create_pistol_mesh()
		_tp_pistol_mesh.scale = Vector3(0.85, 0.85, 0.85)
		_tp_pistol_mesh.rotation_degrees = Vector3(85.0, 0.0, 0.0)
		_tp_crowbar_mesh = _create_crowbar_mesh()
		_tp_crowbar_mesh.scale = Vector3(0.95, 0.95, 0.95)
		_tp_crowbar_mesh.rotation_degrees = Vector3(85.0, 0.0, 0.0)
		_tp_weapon_attach.add_child(_tp_pistol_mesh)
		_tp_weapon_attach.add_child(_tp_crowbar_mesh)

	_sync_weapon_mesh_visibility()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node == null:
		return null
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null


func _create_pistol_mesh() -> Node3D:
	var root_n := Node3D.new()
	var dark_metal := StandardMaterial3D.new()
	dark_metal.albedo_color = Color(0.16, 0.17, 0.19)
	dark_metal.metallic = 0.72
	dark_metal.roughness = 0.38
	var grip_mat := StandardMaterial3D.new()
	grip_mat.albedo_color = Color(0.24, 0.17, 0.12)
	grip_mat.roughness = 0.78

	var slide := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(0.042, 0.056, 0.24)
	slide.mesh = sb
	slide.material_override = dark_metal
	slide.position = Vector3(0.0, 0.035, -0.10)
	slide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(slide)

	var grip := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.036, 0.11, 0.055)
	grip.mesh = gb
	grip.material_override = grip_mat
	grip.position = Vector3(0.0, -0.035, -0.02)
	grip.rotation_degrees = Vector3(-14.0, 0.0, 0.0)
	grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(grip)
	return root_n


func _create_crowbar_mesh() -> Node3D:
	var root_n := Node3D.new()
	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_color = Color(0.46, 0.16, 0.12)
	rust_mat.metallic = 0.55
	rust_mat.roughness = 0.62

	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.017
	cm.bottom_radius = 0.019
	cm.height = 0.62
	shaft.mesh = cm
	shaft.material_override = rust_mat
	shaft.position = Vector3(0.0, 0.18, -0.06)
	shaft.rotation_degrees = Vector3(-18.0, 0.0, 0.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(shaft)

	var hook := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.034, 0.034, 0.12)
	hook.mesh = hb
	hook.material_override = rust_mat
	hook.position = Vector3(0.0, 0.48, -0.19)
	hook.rotation_degrees = Vector3(24.0, 0.0, 0.0)
	hook.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(hook)
	return root_n


func _sync_weapon_mesh_visibility() -> void:
	var is_pistol: bool = (active_weapon_idx == 0)
	var show_fp: bool = (player != null and not bool(player.is_third_person) and not bool(player.is_photo_mode) and not bool(player.is_inspect_camera))
	if _fp_weapon_pivot != null:
		_fp_weapon_pivot.visible = show_fp
	if _fp_pistol_mesh != null:
		_fp_pistol_mesh.visible = is_pistol
	if _fp_crowbar_mesh != null:
		_fp_crowbar_mesh.visible = not is_pistol
	if _tp_pistol_mesh != null:
		_tp_pistol_mesh.visible = is_pistol and not show_fp
	if _tp_crowbar_mesh != null:
		_tp_crowbar_mesh.visible = (not is_pistol) and not show_fp


func _update_weapon_visuals(delta: float) -> void:
	_sync_weapon_mesh_visibility()
	_weapon_recoil_offset = _weapon_recoil_offset.lerp(Vector3.ZERO, minf(1.0, delta * 14.0))
	_weapon_swing_rot = _weapon_swing_rot.lerp(Vector3.ZERO, minf(1.0, delta * 11.0))

	if _fp_weapon_pivot != null and _fp_weapon_pivot.visible:
		var ads_pos := Vector3(0.11, -0.16, -0.38) if (active_weapon_idx == 0 and player.is_focus_zooming) else Vector3(0.24, -0.22, -0.44)
		var reload_drop := Vector3(0.0, -0.14, 0.04) if action_state == ActionState.RELOAD else Vector3.ZERO
		_fp_weapon_pivot.position = _fp_weapon_pivot.position.lerp(ads_pos + reload_drop + _weapon_recoil_offset, minf(1.0, delta * 14.0))
		_fp_weapon_pivot.rotation = _weapon_swing_rot

	if _muzzle_flash != null:
		if _muzzle_flash_timer > 0.0:
			_muzzle_flash_timer -= delta
			_muzzle_flash.visible = true
		else:
			_muzzle_flash.visible = false


func _on_player_died(_last_event: DamageEvent) -> void:
	player_died.emit()
