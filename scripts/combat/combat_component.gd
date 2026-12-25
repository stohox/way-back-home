## 3A 玩家战斗核心组件（CombatComponent · 只狼式对抗感升级版）
##
## 核心机制：
## - 3 把多部件精细武器：[1] 9mm 旧式手枪 / [2] 精钢消防斧（三段斩 + E 破韧重劈 + 右键架刀格挡/240ms 完美弹刀）/ [3] 老式双管猎枪（6 弹丸近距轰击）
## - 4 大战术技能：[Space/F] 紧急闪避与见切识破 / [Q] 2008 时空闪切 / [C] 土制燃烧瓶（抛物线灼烧火区）/ [X] 归乡战意子弹时间（满 100% 敌人减速 55% + 金色剑气）
## - 全套 3P 上半身骨骼战斗动画（举枪瞄准、后坐力回弹、换弹、架刀格挡、三段腰臂连斩、双手过顶重劈、投掷）
## - 1P / 3P 统一两阶段视差瞄准校正 + 140ms 输入缓冲 + 局部顿帧 + 刀光/弹刀火星 VFX 信号
class_name CombatComponent
extends Node

signal weapon_changed(weapon: WeaponConfig, mag_ammo: int, reserve_ammo: int)
signal ammo_changed(mag_ammo: int, reserve_ammo: int)
signal reload_progress(ratio: float, active: bool)
signal hit_confirmed(zone: DamageEvent.HitZone, final_damage: float, broke_poise: bool, crippled: bool, killed: bool, is_finisher: bool)
signal skill_state_changed(evade_cd_ratio: float, chrono_cd_ratio: float, chrono_active_ratio: float)
signal extra_skill_state_changed(firebomb_cd_ratio: float, fury_ratio: float, fury_active_ratio: float, is_guarding: bool)
signal stamina_flask_changed(stamina: float, max_stamina: float, flasks: int, max_flasks: int)
signal lock_on_changed(target: Node3D)
signal combat_callout(text: String, color: Color)
signal player_damaged(damage: float, current_hp: float, max_hp: float)
signal player_died()
signal chrono_phase_changed(active: bool)
signal fury_phase_changed(active: bool, enemy_time_scale: float)
signal shot_fired_visual(origin: Vector3, hit_pos: Vector3, hit_enemy: bool)
signal shockwave_visual(origin: Vector3, radius: float)
signal slash_arc_visual(origin: Vector3, forward: Vector3, combo_index: int, is_heavy: bool, is_fury: bool)
signal deflect_spark_visual(world_pos: Vector3, is_perfect: bool)
signal firebomb_thrown(origin: Vector3, velocity: Vector3, skill_cfg: SkillConfig)

enum ActionState {
	IDLE,
	STARTUP,
	ACTIVE,
	RECOVERY,
	RELOAD,
	EVADE,
	THROW,
	HEAL,
}

const INPUT_BUFFER_WINDOW := 0.160 # 160ms 输入缓冲
const DEFLECT_WINDOW := 0.320      # 320ms 只狼式高容错完美弹刀窗口
const DEFLECT_BOSS_POSTURE := 52.0 # 弹刀反削 Boss 体势
const MIKIRI_BOSS_POSTURE := 85.0  # 见切识破反削 Boss 体势
const MAX_FURY := 100.0
const MAX_STAMINA := 100.0
const EVADE_STAMINA_COST := 30.0   # 满精力可连续侧翻 3 次
const STAMINA_REGEN_RATE := 36.0
const STAMINA_REGEN_DELAY := 0.52
const MAX_FLASK_CHARGES := 3
const FLASK_HEAL_AMOUNT := 60.0

const WEAPON_GLB_PATHS := [
	"res://assets/models/weapons/player_pistol_9mm.glb",
	"res://assets/models/weapons/player_fire_axe.glb",
	"res://assets/models/weapons/player_double_shotgun.glb",
]

var player: CharacterBody3D = null
var director: Node = null
var health: HealthPoiseComponent = null

## 武器与弹药（每把远程武器独立弹匣与备弹）
var weapons: Array[WeaponConfig] = []
var active_weapon_idx: int = 0
var _weapon_mag_ammo: Array[int] = [8, 0, 2]
var _weapon_reserve_ammo: Array[int] = [24, 0, 10]
## 兼容外部与既有测试的当前弹药属性（同步对应当前/手枪弹药）
var mag_ammo: int = 8
var reserve_ammo: int = 24

## 技能配置
var evade_skill: SkillConfig = null
var chrono_skill: SkillConfig = null
var firebomb_skill: SkillConfig = null
var fury_skill: SkillConfig = null

## 动作状态机与输入缓冲
var action_state: ActionState = ActionState.IDLE
var _state_elapsed: float = 0.0
var _action_total_elapsed: float = 0.0
var _active_fired_this_swing: bool = false
var _is_heavy_swing: bool = false
var _combo_index: int = 0
var _combo_reset_timer: float = 0.0
var _attack_seq_id: int = 100

var _buffered_action: String = ""
var _buffer_timer: float = 0.0

## 只狼架刀格挡与完美弹刀状态
var is_guarding: bool = false
var _deflect_window_timer: float = 0.0
var _guard_recoil_timer: float = 0.0

## 精力条、伤药瓶与目标锁定镜头
var stamina: float = MAX_STAMINA
var _stamina_delay_timer: float = 0.0
var flask_charges: int = MAX_FLASK_CHARGES
var locked_target: Node3D = null

## 散布、后坐力与镜头反馈
var current_spread_deg: float = 3.2
var _focus_blend: float = 0.0
var _bloom_deg: float = 0.0
var _trauma: float = 0.0
var _shake_time: float = 0.0
var _recoil_recover_pitch: float = 0.0
var _fire_kick_pose: float = 0.0
var _fov_punch_timer: float = 0.0

## 技能冷却与状态
var evade_cd_timer: float = 0.0
var chrono_cd_timer: float = 0.0
var chrono_active_timer: float = 0.0
var is_chrono_phased: bool = false
var firebomb_cd_timer: float = 0.0
var fury_meter: float = 0.0
var fury_active_timer: float = 0.0
var is_fury_active: bool = false
var _evade_dir: Vector3 = Vector3.ZERO
var _knockback_push_timer: float = 0.0
var _knockback_push_vel: Vector3 = Vector3.ZERO

## 武器 1P / 3P 挂载节点与 3P 骨骼引用
var _fp_weapon_pivot: Node3D = null
var _fp_weapon_meshes: Array[Node3D] = []
var _tp_weapon_attach: BoneAttachment3D = null
var _tp_weapon_meshes: Array[Node3D] = []
var _muzzle_flash: MeshInstance3D = null
var _muzzle_flash_timer: float = 0.0
var _weapon_recoil_offset: Vector3 = Vector3.ZERO
var _weapon_swing_rot: Vector3 = Vector3.ZERO

## 3P 上半身战斗骨骼动画引用
var _tp_skel: Skeleton3D = null
var _tp_anim_tree: AnimationTree = null
var _tp_bone_spine: int = -1
var _tp_bone_chest: int = -1
var _tp_bone_uarm_r: int = -1
var _tp_bone_larm_r: int = -1
var _tp_bone_uarm_l: int = -1
var _tp_bone_larm_l: int = -1

## 战绩统计
var shots_fired: int = 0
var hits_landed: int = 0
var headshots: int = 0
var perfect_evades: int = 0
var boss_parries: int = 0
var perfect_deflects: int = 0


func setup(p_player: CharacterBody3D, p_director: Node = null) -> void:
	player = p_player
	director = p_director

	weapons = [
		WeaponConfig.create_default_pistol(),
		WeaponConfig.create_default_crowbar(),
		WeaponConfig.create_double_shotgun(),
	]
	evade_skill = SkillConfig.create_emergency_evade()
	chrono_skill = SkillConfig.create_chrono_rift()
	firebomb_skill = SkillConfig.create_firebomb()
	fury_skill = SkillConfig.create_fury_overdrive()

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
		_setup_3p_combat_animation_hook()


func reset_combat_state() -> void:
	active_weapon_idx = 0
	_weapon_mag_ammo = [weapons[0].mag_size, 0, weapons[2].mag_size]
	_weapon_reserve_ammo = [weapons[0].initial_reserve, 0, weapons[2].initial_reserve]
	_pull_active_ammo_mirrors()

	action_state = ActionState.IDLE
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_is_heavy_swing = false
	_combo_index = 0
	_combo_reset_timer = 0.0
	_buffered_action = ""
	_buffer_timer = 0.0
	is_guarding = false
	_deflect_window_timer = 0.0
	_guard_recoil_timer = 0.0
	stamina = MAX_STAMINA
	_stamina_delay_timer = 0.0
	flask_charges = MAX_FLASK_CHARGES
	locked_target = null
	_bloom_deg = 0.0
	_focus_blend = 0.0
	_trauma = 0.0
	_fire_kick_pose = 0.0
	_fov_punch_timer = 0.0
	evade_cd_timer = 0.0
	chrono_cd_timer = 0.0
	chrono_active_timer = 0.0
	is_chrono_phased = false
	firebomb_cd_timer = 0.0
	fury_meter = 0.0
	fury_active_timer = 0.0
	is_fury_active = false
	_knockback_push_timer = 0.0
	_knockback_push_vel = Vector3.ZERO
	shots_fired = 0
	hits_landed = 0
	headshots = 0
	perfect_evades = 0
	boss_parries = 0
	perfect_deflects = 0
	if health != null:
		health.reset_full()
	if player != null:
		player.has_external_velocity = false
		player.external_cam_shake = Vector3.ZERO
		player.combat_move_speed_scale = 1.0
	_sync_weapon_mesh_visibility()
	fury_phase_changed.emit(false, 1.0)
	lock_on_changed.emit(null)
	stamina_flask_changed.emit(stamina, MAX_STAMINA, flask_charges, MAX_FLASK_CHARGES)
	weapon_changed.emit(get_active_weapon(), mag_ammo, reserve_ammo)
	ammo_changed.emit(mag_ammo, reserve_ammo)


func teardown() -> void:
	if _tp_anim_tree != null and is_instance_valid(_tp_anim_tree) and _tp_anim_tree.has_signal("mixer_applied"):
		if _tp_anim_tree.mixer_applied.is_connected(_apply_player_3p_combat_pose):
			_tp_anim_tree.mixer_applied.disconnect(_apply_player_3p_combat_pose)
	_tp_anim_tree = null
	_tp_skel = null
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
	_fp_weapon_meshes.clear()
	_tp_weapon_meshes.clear()


func get_active_weapon() -> WeaponConfig:
	return weapons[active_weapon_idx]


func get_enemy_time_scale() -> float:
	return 0.55 if is_fury_active else 1.0


func add_fury(amount: float) -> void:
	if is_fury_active or amount <= 0.0:
		return
	var was_full := fury_meter >= MAX_FURY
	fury_meter = minf(MAX_FURY, fury_meter + amount)
	if not was_full and fury_meter >= MAX_FURY:
		CombatSfxSynth.play("pickup_ammo", -4.0, 1.45)
		combat_callout.emit("战意已满！按 [X] 激活「归乡狂怒 · 子弹时间」", Color(1.0, 0.86, 0.25))


func add_ammo(amount: int) -> void:
	var add_pistol := maxi(0, amount)
	var add_shells := maxi(1, int(floor(float(add_pistol) / 3.0))) if add_pistol > 0 else 0
	_push_active_ammo_mirrors()
	_weapon_reserve_ammo[0] += add_pistol
	_weapon_reserve_ammo[2] += add_shells
	_pull_active_ammo_mirrors()
	ammo_changed.emit(mag_ammo, reserve_ammo)
	CombatSfxSynth.play("pickup_ammo", -6.0, 1.0)
	combat_callout.emit("+%d 发手枪弹 / +%d 发猎枪弹" % [add_pistol, add_shells], Color(0.96, 0.88, 0.55))


func heal_player(amount: float) -> float:
	if health == null:
		return 0.0
	var healed := health.heal(amount)
	if healed > 0.0:
		CombatSfxSynth.play("pickup_ammo", -5.0, 1.25)
		combat_callout.emit("恢复生命 +%d" % int(roundf(healed)), Color(0.55, 0.95, 0.65))
		player_damaged.emit(0.0, health.current_hp, health.max_hp)
	return healed


func refill_flasks() -> void:
	flask_charges = MAX_FLASK_CHARGES
	stamina_flask_changed.emit(stamina, MAX_STAMINA, flask_charges, MAX_FLASK_CHARGES)


## 切换目标锁定镜头（中键 / Tab）：优先锁定活跃 Boss，其次最近丧尸
func toggle_lock_on() -> void:
	if locked_target != null and is_instance_valid(locked_target):
		locked_target = null
		lock_on_changed.emit(null)
		return
	var best := _find_best_lock_target()
	if best != null:
		locked_target = best
		CombatSfxSynth.play("pickup_ammo", -10.0, 1.55)
		lock_on_changed.emit(locked_target)


func _find_best_lock_target() -> Node3D:
	if director == null or player == null:
		return null
	var hostiles: Array = director.call("get_hostile_targets") if director.has_method("get_hostile_targets") else []
	var best_boss: Node3D = null
	var best_zombie: Node3D = null
	var best_z_dist := 18.0
	for t in hostiles:
		if not is_instance_valid(t) or not t.is_active():
			continue
		var d := player.global_position.distance_to((t as Node3D).global_position)
		if t.has_method("is_boss") and bool(t.call("is_boss")) and d <= 26.0:
			best_boss = t as Node3D
		elif d < best_z_dist:
			best_z_dist = d
			best_zombie = t as Node3D
	return best_boss if best_boss != null else best_zombie


## 全武器瞬时架刀格挡与 320ms 完美弹刀窗口（攻中随时可取消当前招式切入弹刀！）
func set_melee_guard(active: bool, auto_switch_to_axe: bool = false) -> void:
	if active:
		if auto_switch_to_axe and get_active_weapon().kind != WeaponConfig.WeaponKind.MELEE:
			switch_weapon(1)
		if action_state in [ActionState.STARTUP, ActionState.RECOVERY, ActionState.RELOAD]:
			if action_state == ActionState.RELOAD:
				reload_progress.emit(0.0, false)
			action_state = ActionState.IDLE
			_is_heavy_swing = false
		if not is_guarding:
			is_guarding = true
			_deflect_window_timer = DEFLECT_WINDOW
			CombatSfxSynth.play("melee_swing", -10.0, 1.45)
	else:
		is_guarding = false
		_deflect_window_timer = 0.0


## 丧尸攻击命中玩家入口（支持只狼架刀格挡 / 240ms 完美弹刀！）
func receive_enemy_attack(attacker: Node3D, damage: float, reach: float) -> bool:
	if player == null or health == null or health.is_dead:
		return false
	if is_chrono_phased:
		return false
	var dist := player.global_position.distance_to(attacker.global_position)
	if dist > reach + 0.35:
		return false

	# 持近战武器格挡/弹刀判定
	if _try_handle_melee_deflect_or_guard(attacker, damage, true):
		return false

	var ev := DamageEvent.new()
	ev.base_damage = damage
	ev.poise_damage = 18.0
	ev.hitstop_duration = 0.040
	ev.source = attacker
	var res := health.apply_damage(ev)
	if not res.get("applied", false):
		return false
	health.grant_invulnerability(0.45)
	add_trauma(0.52)
	CombatSfxSynth.play("player_hurt", -3.0, randf_range(0.92, 1.06))
	player_damaged.emit(damage, health.current_hp, health.max_hp)
	return true


## Boss 定向/范围/气斩攻击命中玩家入口（可格挡招式支持只狼弹刀打铁；橙色「危」招式不可格挡！）
func receive_boss_attack(attacker: Node3D, damage: float, knockback_dir: Vector3 = Vector3.ZERO, knockback_force: float = 0.0, trauma_amount: float = 0.62, is_unblockable: bool = false) -> bool:
	if player == null or health == null or health.is_dead:
		return false
	if is_chrono_phased:
		return false

	# 可格挡招式：尝试触发只狼式完美弹刀（零伤 + 52 体势反削 + 火星）或普通格挡（减伤 75%）
	var final_damage := damage
	var block_result := _evaluate_melee_guard(attacker, damage, not is_unblockable)
	if block_result == "deflected":
		return false
	elif block_result == "blocked":
		final_damage = damage * 0.20
		knockback_force *= 0.40
		trauma_amount *= 0.42
		stamina = maxf(0.0, stamina - 16.0)
		_stamina_delay_timer = STAMINA_REGEN_DELAY

	var ev := DamageEvent.new()
	ev.base_damage = final_damage
	ev.poise_damage = 28.0
	ev.hitstop_duration = 0.048
	ev.source = attacker
	var res := health.apply_damage(ev)
	if not res.get("applied", false):
		return false
	health.grant_invulnerability(0.45)
	add_trauma(trauma_amount)
	if knockback_force > 0.1 and knockback_dir.length_squared() > 0.001 and action_state != ActionState.EVADE:
		var flat := Vector3(knockback_dir.x, 0.0, knockback_dir.z).normalized()
		_knockback_push_vel = flat * knockback_force
		_knockback_push_timer = 0.16
	if block_result == "blocked":
		CombatSfxSynth.play("boss_parried", -5.5, 0.72)
		deflect_spark_visual.emit(player.global_position + Vector3(0.0, 1.25, 0.0) - player.global_transform.basis.z * 0.6, false)
		combat_callout.emit("架刀格挡！（伤害减免 75%）", Color(0.88, 0.90, 0.96))
	else:
		CombatSfxSynth.play("player_hurt", -2.0, randf_range(0.84, 0.96))
	player_damaged.emit(final_damage, health.current_hp, health.max_hp)
	return true


func _try_handle_melee_deflect_or_guard(attacker: Node3D, damage: float, blockable: bool) -> bool:
	var mode := _evaluate_melee_guard(attacker, damage, blockable)
	if mode == "deflected":
		return true
	if mode == "blocked":
		var chip := damage * 0.25
		var ev := DamageEvent.new()
		ev.base_damage = chip
		ev.source = attacker
		var res := health.apply_damage(ev)
		if res.get("applied", false):
			health.grant_invulnerability(0.35)
			add_trauma(0.22)
			CombatSfxSynth.play("boss_parried", -6.0, 0.74)
			deflect_spark_visual.emit(player.global_position + Vector3(0.0, 1.20, 0.0) - player.global_transform.basis.z * 0.55, false)
			player_damaged.emit(chip, health.current_hp, health.max_hp)
		return true
	return false


func _evaluate_melee_guard(attacker: Node3D, _damage: float, blockable: bool) -> String:
	if not blockable or not is_guarding:
		return "none"
	if get_active_weapon().kind != WeaponConfig.WeaponKind.MELEE:
		return "none"
	if action_state == ActionState.EVADE or action_state == ActionState.THROW:
		return "none"

	if _deflect_window_timer > 0.0:
		# 完美弹刀（只狼「铛！」打铁反馈：零伤、零耗精、回 18 精力、反削 52 体势！）
		perfect_deflects += 1
		boss_parries += 1
		_guard_recoil_timer = 0.24
		stamina = minf(MAX_STAMINA, stamina + 18.0)
		health.grant_invulnerability(0.38)
		health.apply_hitstop(0.065)
		add_trauma(0.34)
		add_fury(20.0)
		CombatSfxSynth.play("boss_parried", -1.5, randf_range(1.06, 1.18))
		var spark_pos := player.global_position + Vector3(0.0, 1.28, 0.0) - player.global_transform.basis.z * 0.65
		deflect_spark_visual.emit(spark_pos, true)

		if attacker != null and is_instance_valid(attacker):
			_attack_seq_id += 1
			if attacker.has_method("apply_deflect_recoil"):
				attacker.call("apply_deflect_recoil", DEFLECT_BOSS_POSTURE, player)
			elif attacker.has_method("apply_damage"):
				var rev := DamageEvent.new()
				rev.base_damage = 14.0
				rev.poise_damage = 65.0
				rev.is_stagger_counter = true
				rev.knockback_impulse = (attacker.global_position - player.global_position).normalized() * 6.5
				rev.attack_id = _attack_seq_id
				rev.source = player
				attacker.call("apply_damage", rev)

		combat_callout.emit("铛！完美弹刀！零伤反削体势 · 战意 +18%", Color(1.0, 0.90, 0.32))
		return "deflected"

	_guard_recoil_timer = 0.18
	return "blocked"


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
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if get_active_weapon().kind == WeaponConfig.WeaponKind.MELEE:
				set_melee_guard(mb.pressed, false)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			toggle_lock_on()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			switch_weapon((active_weapon_idx + 1) % weapons.size())
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			switch_weapon((active_weapon_idx - 1 + weapons.size()) % weapons.size())
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and not event.echo:
		var ke := event as InputEventKey
		var k := ke.physical_keycode
		if k == KEY_G or k == KEY_ALT:
			set_melee_guard(ke.pressed, true)
			get_viewport().set_input_as_handled()
			return
		if not ke.pressed:
			return
		if k == KEY_1:
			switch_weapon(0)
			get_viewport().set_input_as_handled()
		elif k == KEY_2:
			switch_weapon(1)
			get_viewport().set_input_as_handled()
		elif k == KEY_3:
			switch_weapon(2)
			get_viewport().set_input_as_handled()
		elif k == KEY_4 or k == KEY_H:
			buffer_action("heal")
			get_viewport().set_input_as_handled()
		elif k == KEY_TAB:
			toggle_lock_on()
			get_viewport().set_input_as_handled()
		elif k == KEY_R:
			buffer_action("reload")
			get_viewport().set_input_as_handled()
		elif k == KEY_E:
			buffer_action("heavy")
			get_viewport().set_input_as_handled()
		elif k == KEY_C:
			buffer_action("firebomb")
			get_viewport().set_input_as_handled()
		elif k == KEY_X:
			buffer_action("fury")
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
	_push_active_ammo_mirrors()
	active_weapon_idx = idx
	_pull_active_ammo_mirrors()
	is_guarding = false
	_deflect_window_timer = 0.0
	if action_state == ActionState.RELOAD:
		action_state = ActionState.IDLE
		reload_progress.emit(0.0, false)
	_combo_index = 0
	_sync_weapon_mesh_visibility()
	CombatSfxSynth.play("reload", -10.0, 1.35 if idx != 2 else 0.85)
	weapon_changed.emit(get_active_weapon(), mag_ammo, reserve_ammo)
	ammo_changed.emit(mag_ammo, reserve_ammo)


func _push_active_ammo_mirrors() -> void:
	if active_weapon_idx >= 0 and active_weapon_idx < _weapon_mag_ammo.size():
		if weapons[active_weapon_idx].kind == WeaponConfig.WeaponKind.RANGED:
			_weapon_mag_ammo[active_weapon_idx] = mag_ammo
			_weapon_reserve_ammo[active_weapon_idx] = reserve_ammo


func _pull_active_ammo_mirrors() -> void:
	if active_weapon_idx >= 0 and active_weapon_idx < _weapon_mag_ammo.size():
		if weapons[active_weapon_idx].kind == WeaponConfig.WeaponKind.RANGED:
			mag_ammo = _weapon_mag_ammo[active_weapon_idx]
			reserve_ammo = _weapon_reserve_ammo[active_weapon_idx]
		else:
			mag_ammo = _weapon_mag_ammo[0]
			reserve_ammo = _weapon_reserve_ammo[0]


func _physics_process(delta: float) -> void:
	if player == null or not player.combat_mode_active:
		return
	if health != null:
		health.tick(delta)
		if health.is_dead:
			player.has_external_velocity = false
			player.external_cam_shake = Vector3.ZERO
			return

	# 近战右键/G/Alt 同步（兜底桌面松开检测）
	if get_active_weapon().kind == WeaponConfig.WeaponKind.MELEE and not OS.has_feature("android"):
		var hold_guard := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_physical_key_pressed(KEY_G) or Input.is_physical_key_pressed(KEY_ALT)
		if is_guarding and not hold_guard:
			is_guarding = false
			_deflect_window_timer = 0.0
	elif get_active_weapon().kind != WeaponConfig.WeaponKind.MELEE:
		is_guarding = false
		_deflect_window_timer = 0.0

	# 精力条恢复
	if _stamina_delay_timer > 0.0:
		_stamina_delay_timer = maxf(0.0, _stamina_delay_timer - delta)
	elif stamina < MAX_STAMINA:
		var regen := 14.0 if is_guarding else STAMINA_REGEN_RATE
		stamina = minf(MAX_STAMINA, stamina + regen * delta)

	# 目标锁定镜头平滑跟踪（只狼/黑神话式死咬目标不丢视野）
	_tick_lock_on_camera(delta)

	_deflect_window_timer = maxf(0.0, _deflect_window_timer - delta)
	_guard_recoil_timer = maxf(0.0, _guard_recoil_timer - delta)
	_fire_kick_pose = maxf(0.0, _fire_kick_pose - delta * 6.5)

	# 冷却计时推进
	evade_cd_timer = maxf(0.0, evade_cd_timer - delta)
	chrono_cd_timer = maxf(0.0, chrono_cd_timer - delta)
	firebomb_cd_timer = maxf(0.0, firebomb_cd_timer - delta)
	if is_chrono_phased:
		chrono_active_timer -= delta
		if chrono_active_timer <= 0.0:
			_end_chrono_phase()

	if is_fury_active:
		fury_active_timer -= delta
		fury_meter = MAX_FURY * clampf(fury_active_timer / maxf(0.1, fury_skill.duration), 0.0, 1.0)
		if fury_active_timer <= 0.0:
			_end_fury_overdrive()

	# 移动速度控制（格挡略缓、闪切与战意提速）
	if is_chrono_phased:
		player.combat_move_speed_scale = 1.28
	elif is_fury_active:
		player.combat_move_speed_scale = 1.22
	elif is_guarding:
		player.combat_move_speed_scale = 0.65
	else:
		player.combat_move_speed_scale = 1.0

	skill_state_changed.emit(
		evade_cd_timer / maxf(0.01, evade_skill.cooldown),
		chrono_cd_timer / maxf(0.01, chrono_skill.cooldown),
		(chrono_active_timer / maxf(0.01, chrono_skill.duration)) if is_chrono_phased else 0.0
	)
	extra_skill_state_changed.emit(
		firebomb_cd_timer / maxf(0.01, firebomb_skill.cooldown),
		fury_meter / MAX_FURY,
		(fury_active_timer / maxf(0.01, fury_skill.duration)) if is_fury_active else 0.0,
		is_guarding
	)
	stamina_flask_changed.emit(stamina, MAX_STAMINA, flask_charges, MAX_FLASK_CHARGES)

	var in_hitstop := health != null and health.is_in_hitstop()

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

	if not in_hitstop:
		_tick_action_state(delta)
		if action_state != ActionState.EVADE and _knockback_push_timer > 0.0:
			_knockback_push_timer -= delta
			if _knockback_push_timer > 0.0:
				player.has_external_velocity = true
				player.external_velocity_override = _knockback_push_vel * (_knockback_push_timer / 0.16)
			else:
				player.has_external_velocity = false
				_knockback_push_vel = Vector3.ZERO

	_update_reticle_spread(delta)
	_update_camera_feedback(delta)
	_update_weapon_visuals(delta)


func _try_consume_buffered_action() -> void:
	var w := get_active_weapon()
	var can_cancel := (action_state == ActionState.IDLE) or (action_state == ActionState.RELOAD) or (action_state == ActionState.RECOVERY and _action_total_elapsed >= w.cancel_window_start)

	if _buffered_action == "evade":
		# 精力条连续侧翻（攻中任意阶段均可即时取消翻滚！）
		var can_roll := evade_cd_timer <= 0.0 and stamina >= EVADE_STAMINA_COST and action_state != ActionState.EVADE
		if can_roll:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_evade()
	elif _buffered_action == "heal":
		if action_state == ActionState.IDLE and flask_charges > 0 and health != null and health.current_hp < health.max_hp:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_heal_flask()
		else:
			if flask_charges <= 0:
				combat_callout.emit("伤药已耗尽", Color(0.95, 0.45, 0.35))
			_buffered_action = ""
	elif _buffered_action == "chrono":
		if chrono_cd_timer <= 0.0 and not is_chrono_phased and action_state != ActionState.EVADE:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_chrono_phase()
	elif _buffered_action == "fury":
		if fury_meter >= MAX_FURY and not is_fury_active and action_state != ActionState.EVADE:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_fury_overdrive()
		else:
			_buffered_action = ""
	elif _buffered_action == "firebomb":
		if firebomb_cd_timer <= 0.0 and can_cancel:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_firebomb_throw()
	elif _buffered_action == "reload":
		if action_state == ActionState.IDLE and w.kind == WeaponConfig.WeaponKind.RANGED:
			if mag_ammo < w.mag_size and reserve_ammo > 0:
				_buffered_action = ""
				_buffer_timer = 0.0
				_start_reload()
			else:
				_buffered_action = ""
	elif _buffered_action == "heavy":
		var can_heavy := (action_state == ActionState.IDLE) or (action_state == ActionState.RECOVERY and _action_total_elapsed >= w.cancel_window_start + 0.04)
		if can_heavy:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_heavy_attack()
	elif _buffered_action == "attack":
		var can_attack := (action_state == ActionState.IDLE) or (action_state == ActionState.RECOVERY and _action_total_elapsed >= w.cancel_window_start + 0.04)
		if can_attack:
			_buffered_action = ""
			_buffer_timer = 0.0
			_start_attack()


func _start_attack() -> void:
	_is_heavy_swing = false
	var w := get_active_weapon()
	if w.kind == WeaponConfig.WeaponKind.RANGED:
		if mag_ammo <= 0:
			CombatSfxSynth.play("dry_fire", -4.0)
			if reserve_ammo > 0:
				_start_reload()
			else:
				combat_callout.emit("弹药耗尽！按 [2] 消防斧弹刀近战", Color(1.0, 0.45, 0.35))
			return
	is_guarding = false
	action_state = ActionState.STARTUP
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_active_fired_this_swing = false
	if w.kind == WeaponConfig.WeaponKind.MELEE:
		CombatSfxSynth.play("melee_swing", -5.0, 0.92 + float(_combo_index) * 0.10)


## E 键破韧重劈（近战直接打出过顶重斩；远程时自动拔斧突劈！）
func _start_heavy_attack() -> void:
	if get_active_weapon().kind != WeaponConfig.WeaponKind.MELEE:
		switch_weapon(1)
	is_guarding = false
	_is_heavy_swing = true
	action_state = ActionState.STARTUP
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_active_fired_this_swing = false
	CombatSfxSynth.play("heavy_slash", -3.0, 0.90)


func _start_firebomb_throw() -> void:
	is_guarding = false
	action_state = ActionState.THROW
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_active_fired_this_swing = false
	firebomb_cd_timer = firebomb_skill.cooldown
	CombatSfxSynth.play("dodge_whoosh", -4.5, 1.25)


func _start_fury_overdrive() -> void:
	is_fury_active = true
	fury_active_timer = fury_skill.duration
	if health != null:
		health.grant_invulnerability(fury_skill.iframes_duration)
	add_trauma(0.45)
	_fov_punch_timer = 0.35
	CombatSfxSynth.play("fury_activate", -2.0, 1.0)
	shockwave_visual.emit(player.global_position + Vector3(0.0, 0.85, 0.0), fury_skill.radius)
	fury_phase_changed.emit(true, 0.55)
	combat_callout.emit("★ 归乡战意爆发！敌人减速 · 全武器强攻 + 剑气！", Color(1.0, 0.88, 0.28))


func _end_fury_overdrive() -> void:
	is_fury_active = false
	fury_active_timer = 0.0
	fury_meter = 0.0
	fury_phase_changed.emit(false, 1.0)


func _start_reload() -> void:
	action_state = ActionState.RELOAD
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	CombatSfxSynth.play("reload", -5.0, 1.0 if active_weapon_idx == 0 else 0.78)
	reload_progress.emit(0.0, true)


func _start_heal_flask() -> void:
	is_guarding = false
	action_state = ActionState.HEAL
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	_active_fired_this_swing = false
	CombatSfxSynth.play("pickup_ammo", -4.0, 0.85)


func _tick_lock_on_camera(delta: float) -> void:
	if locked_target == null:
		return
	var valid := is_instance_valid(locked_target) and (not locked_target.has_method("is_active") or bool(locked_target.call("is_active")))
	if not valid or player.global_position.distance_to(locked_target.global_position) > 28.0:
		locked_target = null
		lock_on_changed.emit(null)
		return
	var aim_pt := locked_target.global_position + Vector3(0.0, 1.38 if (locked_target.has_method("is_boss") and bool(locked_target.call("is_boss"))) else 1.15, 0.0)
	var to_t := aim_pt - (player.global_position + Vector3(0.0, player._current_eye_y, 0.0))
	var flat := Vector2(to_t.x, to_t.z)
	if flat.length() > 0.25:
		var target_yaw := atan2(-to_t.x, -to_t.z)
		player.rotation.y = lerp_angle(player.rotation.y, target_yaw, minf(1.0, delta * 11.0))
		var head_node := player.get_node_or_null("Head") as Node3D
		if head_node != null:
			var target_pitch := clampf(atan2(to_t.y, flat.length()), deg_to_rad(-32.0), deg_to_rad(28.0))
			head_node.rotation.x = lerpf(head_node.rotation.x, target_pitch, minf(1.0, delta * 9.0))


func _start_evade() -> void:
	is_guarding = false
	_deflect_window_timer = 0.0
	if action_state == ActionState.RELOAD:
		reload_progress.emit(0.0, false)
	action_state = ActionState.EVADE
	_state_elapsed = 0.0
	_action_total_elapsed = 0.0
	evade_cd_timer = evade_skill.cooldown
	stamina = maxf(0.0, stamina - EVADE_STAMINA_COST)
	_stamina_delay_timer = STAMINA_REGEN_DELAY
	if health != null:
		health.grant_invulnerability(evade_skill.iframes_duration)

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_dir.length() > 0.1:
		_evade_dir = (player.transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	elif locked_target != null and is_instance_valid(locked_target):
		# 锁定状态下默认右后斜向滑步，绝不傻傻直退吃劈砍！
		_evade_dir = (player.transform.basis * Vector3(0.75, 0.0, 0.66)).normalized()
	else:
		_evade_dir = (player.transform.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	_evade_dir.y = 0.0
	if _evade_dir.length() < 0.01:
		_evade_dir = Vector3.BACK
	_evade_dir = _evade_dir.normalized()

	CombatSfxSynth.play("dodge_whoosh", -4.0, randf_range(0.96, 1.08))
	_check_perfect_evade_shove()


## 紧急闪避推开 / 完美弹反 / 只狼「见切识破」冲撞反制
func _check_perfect_evade_shove() -> void:
	if director == null:
		return
	var hostiles: Array = []
	if director.has_method("get_hostile_targets"):
		hostiles = director.call("get_hostile_targets")
	elif director.has_method("get_active_zombies"):
		hostiles = director.call("get_active_zombies")
	else:
		return

	var triggered_perfect := false
	var parried_boss := false
	var triggered_mikiri := false
	_attack_seq_id += 1
	var aid := _attack_seq_id

	for target in hostiles:
		if not is_instance_valid(target) or not target.is_active():
			continue
		var diff: Vector3 = target.global_position - player.global_position
		diff.y = 0.0
		var dist := diff.length()
		var is_boss_target: bool = target.has_method("is_boss") and bool(target.call("is_boss"))
		var check_radius := evade_skill.radius + (0.65 if is_boss_target else 0.0)
		if dist > check_radius:
			continue

		# 1. 只狼「见切 / 识破（Mikiri）」：Boss 冲撞贴身时闪避直接踩断攻势、暴削 85 体势！
		if target.has_method("is_mikiri_counterable") and bool(target.call("is_mikiri_counterable")):
			var m_res: Dictionary = target.call("apply_mikiri_counter", MIKIRI_BOSS_POSTURE, player)
			if bool(m_res.get("countered", false)):
				triggered_perfect = true
				parried_boss = true
				triggered_mikiri = true
				boss_parries += 1
				add_fury(26.0)
				deflect_spark_visual.emit(target.global_position + Vector3(0.0, 1.1, 0.0), true)
				continue

		# 2. 可弹反红色「!」前摇判定（橙色「危」绝不误触发）
		var is_parryable: bool = bool(target.call("is_parryable_windup")) if target.has_method("is_parryable_windup") else bool(target.call("is_winding_up"))
		var ev := DamageEvent.new()
		ev.base_damage = evade_skill.damage if is_parryable else 4.0
		ev.poise_damage = evade_skill.poise_damage if is_parryable else 22.0
		ev.knockback_impulse = (diff.normalized() if dist > 0.05 else -player.global_transform.basis.z) * evade_skill.knockback_strength
		ev.hitstop_duration = evade_skill.hitstop_duration if is_parryable else 0.025
		ev.is_stagger_counter = is_parryable
		ev.attack_id = aid
		ev.source = player

		if target.has_method("apply_parry_shove"):
			var b_res: Dictionary = target.call("apply_parry_shove", ev)
			if bool(b_res.get("parried", false)):
				triggered_perfect = true
				parried_boss = true
				boss_parries += 1
				add_fury(16.0)
				deflect_spark_visual.emit(target.global_position + Vector3(0.0, 1.3, 0.0), true)
		else:
			target.apply_damage(ev)
			if is_parryable:
				triggered_perfect = true
				add_fury(10.0)

	if triggered_perfect:
		perfect_evades += 1
		evade_cd_timer *= (1.0 - evade_skill.perfect_refund_ratio)
		stamina = minf(MAX_STAMINA, stamina + 24.0)
		if health != null:
			health.apply_hitstop(evade_skill.hitstop_duration)
		add_trauma(0.45 if triggered_mikiri else (0.36 if parried_boss else 0.32))
		if triggered_mikiri:
			combat_callout.emit("★ 识破反制（见切）！冲撞破解 · 暴削 85 体势！", Color(1.0, 0.88, 0.24))
		elif parried_boss:
			combat_callout.emit("完美弹反！打断攻势 · 削减体势 · 冷却减半", Color(0.45, 0.96, 1.0))
		else:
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
	if director == null:
		return
	var hostiles: Array = []
	if director.has_method("get_hostile_targets"):
		hostiles = director.call("get_hostile_targets")
	elif director.has_method("get_active_zombies"):
		hostiles = director.call("get_active_zombies")
	else:
		return

	_attack_seq_id += 1
	var aid := _attack_seq_id
	for target in hostiles:
		if not is_instance_valid(target) or not target.is_active():
			continue
		var diff: Vector3 = target.global_position - player.global_position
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
			var res: Dictionary = target.call("apply_chrono_shockwave", ev) if target.has_method("apply_chrono_shockwave") else target.call("apply_damage", ev)
			if res.get("applied", false):
				hit_confirmed.emit(DamageEvent.HitZone.TORSO, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), false, bool(res.get("killed", false)), false)


func _tick_action_state(delta: float) -> void:
	var w := get_active_weapon()
	var fury_speed_mul := 1.25 if is_fury_active else 1.0
	_state_elapsed += delta * fury_speed_mul
	_action_total_elapsed += delta * fury_speed_mul

	var eff_startup := w.startup_time * (1.55 if _is_heavy_swing else 1.0)
	var eff_recovery := w.recovery_time * (1.25 if _is_heavy_swing else 1.0)

	match action_state:
		ActionState.STARTUP:
			if _state_elapsed >= eff_startup:
				action_state = ActionState.ACTIVE
				_state_elapsed = 0.0
				_execute_active_hit_frame()

		ActionState.ACTIVE:
			if _state_elapsed >= w.active_time:
				action_state = ActionState.RECOVERY
				_state_elapsed = 0.0

		ActionState.RECOVERY:
			if _state_elapsed >= eff_recovery:
				action_state = ActionState.IDLE
				_is_heavy_swing = false
				_state_elapsed = 0.0

		ActionState.RELOAD:
			var reload_dur := w.reload_time * (0.55 if is_fury_active else 1.0)
			var ratio := clampf(_state_elapsed / maxf(0.1, reload_dur), 0.0, 1.0)
			reload_progress.emit(ratio, true)
			if _state_elapsed >= reload_dur:
				var need := w.mag_size - mag_ammo
				var take := mini(need, reserve_ammo)
				mag_ammo += take
				reserve_ammo -= take
				_push_active_ammo_mirrors()
				ammo_changed.emit(mag_ammo, reserve_ammo)
				reload_progress.emit(1.0, false)
				action_state = ActionState.IDLE
				CombatSfxSynth.play("reload", -6.0, 1.18 if active_weapon_idx == 0 else 0.90)

		ActionState.EVADE:
			var prog := clampf(_state_elapsed / maxf(0.05, evade_skill.duration), 0.0, 1.0)
			var dash_spd := evade_skill.dash_speed * (1.0 - prog * 0.55)
			player.has_external_velocity = true
			player.external_velocity_override = _evade_dir * dash_spd
			if _state_elapsed >= evade_skill.duration:
				player.has_external_velocity = false
				action_state = ActionState.IDLE

		ActionState.THROW:
			if not _active_fired_this_swing and _state_elapsed >= 0.14:
				_active_fired_this_swing = true
				_release_firebomb_projectile()
			if _state_elapsed >= 0.34:
				action_state = ActionState.IDLE

		ActionState.HEAL:
			if not _active_fired_this_swing and _state_elapsed >= 0.24:
				_active_fired_this_swing = true
				if flask_charges > 0:
					flask_charges -= 1
					heal_player(FLASK_HEAL_AMOUNT)
					stamina_flask_changed.emit(stamina, MAX_STAMINA, flask_charges, MAX_FLASK_CHARGES)
			if _state_elapsed >= 0.45:
				action_state = ActionState.IDLE


func _release_firebomb_projectile() -> void:
	var cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
	var fwd := -cam.global_transform.basis.z if cam != null else -player.global_transform.basis.z
	var throw_origin := player.global_position + Vector3(0.0, 1.38, 0.0) + fwd.normalized() * 0.45
	var throw_vel := fwd.normalized() * 13.5 + Vector3(0.0, 4.2, 0.0)
	firebomb_thrown.emit(throw_origin, throw_vel, firebomb_skill)
	combat_callout.emit("投出「土制燃烧瓶」！", Color(1.0, 0.58, 0.22))


func _execute_active_hit_frame() -> void:
	if _active_fired_this_swing:
		return
	_active_fired_this_swing = true
	var w := get_active_weapon()
	if w.kind == WeaponConfig.WeaponKind.RANGED:
		_fire_ranged_shot(w)
	else:
		execute_melee_sweep(w, _is_heavy_swing)


func solve_ranged_aim_ray(spread_rad: float = 0.0) -> Dictionary:
	var cam := player.get_node("Head/CameraSpringArm/Camera3D") as Camera3D
	var space := player.get_world_3d().direct_space_state
	var cam_pos := cam.global_position
	var cam_fwd := -cam.global_transform.basis.z
	var muzzle := _get_muzzle_world_pos()
	var mask := CombatLayers.WORLD | CombatLayers.ENEMY_HURTBOX

	var aim_dir := cam_fwd
	if spread_rad > 0.0001:
		var rx := randf_range(-spread_rad, spread_rad)
		var ry := randf_range(-spread_rad, spread_rad)
		aim_dir = (cam_fwd + cam.global_transform.basis.x * rx + cam.global_transform.basis.y * ry).normalized()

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

	if muzzle.distance_to(focal_pt) < 0.65:
		focal_pt = muzzle + aim_dir * 2.0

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
	mag_ammo = maxi(0, mag_ammo - w.ammo_cost_per_shot)
	_push_active_ammo_mirrors()
	shots_fired += 1
	ammo_changed.emit(mag_ammo, reserve_ammo)

	CombatSfxSynth.play(w.fire_sfx_id, -3.5 if w.pellet_count > 1 else -4.5, randf_range(0.95, 1.06))
	_muzzle_flash_timer = 0.060 if w.pellet_count > 1 else 0.045
	_weapon_recoil_offset = Vector3(0.0, 0.04, 0.14) if w.pellet_count > 1 else Vector3(0.0, 0.025, 0.085)
	_fire_kick_pose = 1.0
	_bloom_deg = minf(7.5, _bloom_deg + w.bloom_per_shot_deg)
	var head_node := player.get_node("Head") as Node3D
	var kick_rad := deg_to_rad(w.recoil_pitch_deg * (0.68 if player.is_focus_zooming else 1.0))
	head_node.rotation.x = clampf(head_node.rotation.x + kick_rad, -player.look_limit_1p, player.look_limit_1p)
	_recoil_recover_pitch += kick_rad * 0.55
	add_trauma(w.trauma_on_fire)

	var pellets := maxi(1, w.pellet_count)
	var fury_dmg_mul := 1.35 if is_fury_active else 1.0
	var fury_poise_mul := 1.50 if is_fury_active else 1.0
	var any_hit := false
	var any_headshot := false
	var total_dmg := 0.0
	var any_broke := false
	var any_crippled := false
	var any_killed := false
	var best_zone := DamageEvent.HitZone.TORSO

	for p_idx in range(pellets):
		var spread := deg_to_rad(current_spread_deg + (w.pellet_spread_deg if pellets > 1 else 0.0))
		var solved := solve_ranged_aim_ray(spread)
		var muzzle: Vector3 = solved["muzzle"]
		var final_dir: Vector3 = solved["dir"]
		var hit: Dictionary = solved["hit"]
		var end_pos: Vector3 = solved["end_pos"]
		var hit_enemy := false

		if not hit.is_empty():
			var collider: Object = hit["collider"]
			if collider is Hurtbox3D:
				var hb := collider as Hurtbox3D
				var target := hb.owner_actor
				if target != null and target.has_method("apply_damage"):
					var dist_to_hit := muzzle.distance_to(hit["position"])
					if dist_to_hit <= w.max_range:
						hit_enemy = true
						any_hit = true
						_attack_seq_id += 1
						var falloff := 1.0
						if pellets > 1 and dist_to_hit > 7.5:
							falloff = clampf(1.0 - (dist_to_hit - 7.5) / 14.0, 0.38, 1.0)
						var ev := DamageEvent.new()
						ev.base_damage = w.base_damage * falloff * fury_dmg_mul
						ev.zone = hb.zone
						ev.poise_damage = w.poise_damage * falloff * fury_poise_mul
						ev.knockback_impulse = Vector3(final_dir.x, 0.0, final_dir.z).normalized() * (w.knockback_strength / float(pellets))
						ev.hit_position = hit["position"]
						ev.hit_normal = hit["normal"]
						ev.attack_id = _attack_seq_id
						ev.source = player

						if hb.zone == DamageEvent.HitZone.HEAD:
							ev.zone_multiplier = w.headshot_multiplier
							ev.poise_damage *= 2.15
							ev.hitstop_duration = w.hitstop_weakpoint
							any_headshot = true
							best_zone = DamageEvent.HitZone.HEAD
						elif hb.zone == DamageEvent.HitZone.LEGS:
							ev.zone_multiplier = w.leg_multiplier
							ev.causes_cripple = true
							ev.cripple_duration = 4.5
							ev.hitstop_duration = w.hitstop_normal
							if best_zone != DamageEvent.HitZone.HEAD:
								best_zone = DamageEvent.HitZone.LEGS
						else:
							ev.zone_multiplier = 1.0
							ev.hitstop_duration = w.hitstop_normal

						var res: Dictionary = target.call("apply_damage", ev)
						if res.get("applied", false):
							total_dmg += float(res.get("final_damage", 0.0))
							any_broke = any_broke or bool(res.get("broke_poise", false))
							any_crippled = any_crippled or bool(res.get("crippled", false))
							any_killed = any_killed or bool(res.get("killed", false))

		shot_fired_visual.emit(muzzle, end_pos, hit_enemy)

	if any_hit:
		hits_landed += 1
		if any_headshot:
			headshots += 1
			add_fury(14.0)
			CombatSfxSynth.play("hit_headshot", -3.5, randf_range(0.95, 1.05))
		else:
			add_fury(7.0 if pellets > 1 else 5.0)
			CombatSfxSynth.play("hit_flesh", -5.0, randf_range(0.92, 1.08))
		if health != null:
			health.apply_hitstop(w.hitstop_weakpoint * 0.5 if any_headshot else w.hitstop_normal * 0.45)
		hit_confirmed.emit(best_zone, total_dmg, any_broke, any_crippled, any_killed, false)


## 近战弧形扫掠 + 重劈斩 + 只狼式处决斩光 + 战意剑气波
func execute_melee_sweep(w: WeaponConfig, is_heavy: bool = false) -> int:
	var cam := player.get_node("Head/CameraSpringArm/Camera3D") as Camera3D
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = -player.global_transform.basis.z
		fwd.y = 0.0
	fwd = fwd.normalized()

	var reach_bonus := 0.55 if is_heavy else (0.75 if is_fury_active else 0.0)
	var sweep_r := w.melee_sweep_radius + (0.35 if (is_heavy or is_fury_active) else 0.0)

	var space := player.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = sweep_r
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = sphere
	sq.collision_mask = CombatLayers.ENEMY_HURTBOX
	sq.collide_with_areas = true
	sq.collide_with_bodies = false
	sq.transform = Transform3D.IDENTITY.translated(player.global_position + Vector3(0.0, 1.05, 0.0) + fwd * (1.25 + reach_bonus * 0.45))

	var hits := space.intersect_shape(sq, 24)
	_attack_seq_id += 1
	var aid := _attack_seq_id
	var seen_actors := {}
	var hit_count := 0

	var combo_dmg_mul := w.heavy_damage_multiplier if is_heavy else float(w.combo_damage_multipliers[mini(_combo_index, w.combo_damage_multipliers.size() - 1)])
	var combo_poise_mul := w.heavy_poise_multiplier if is_heavy else float(w.combo_poise_multipliers[mini(_combo_index, w.combo_poise_multipliers.size() - 1)])
	var fury_dmg_mul := 1.35 if is_fury_active else 1.0
	var fury_poise_mul := 1.50 if is_fury_active else 1.0

	# 1P 挥砍 + 3D 弧形刀光残影
	var swing_sign := -1.0 if (_combo_index % 2 == 0) else 1.0
	if is_heavy:
		_weapon_swing_rot = Vector3(deg_to_rad(-88.0), deg_to_rad(12.0), deg_to_rad(-8.0))
	else:
		_weapon_swing_rot = Vector3(deg_to_rad(-58.0), deg_to_rad(72.0 * swing_sign), deg_to_rad(-28.0 * swing_sign))
	slash_arc_visual.emit(player.global_position + Vector3(0.0, 1.12, 0.0) + fwd * 0.85, fwd, _combo_index, is_heavy, is_fury_active)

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
		var is_boss_actor: bool = actor.has_method("is_boss") and bool(actor.call("is_boss"))
		var max_reach := w.melee_reach + reach_bonus + (0.35 if is_boss_actor else 0.0)
		if dist > max_reach:
			continue
		if dist > 0.15 and fwd.dot(to_t.normalized()) < cos(deg_to_rad(w.melee_half_angle_deg + (12.0 if is_heavy else 0.0))):
			continue

		seen_actors[actor.get_instance_id()] = true
		var is_finisher: bool = actor.has_method("is_staggered") and bool(actor.call("is_staggered"))

		var ev := DamageEvent.new()
		ev.base_damage = w.base_damage * combo_dmg_mul * fury_dmg_mul
		ev.zone = DamageEvent.HitZone.TORSO
		ev.zone_multiplier = w.finisher_multiplier if is_finisher else 1.0
		ev.poise_damage = w.poise_damage * combo_poise_mul * fury_poise_mul
		ev.knockback_impulse = (to_t.normalized() if dist > 0.05 else fwd) * (w.knockback_strength * (1.85 if is_finisher else (1.35 if is_heavy else 1.0)))
		ev.hitstop_duration = (0.10 if is_boss_actor else w.hitstop_weakpoint) if is_finisher else (w.hitstop_weakpoint if is_heavy else w.hitstop_normal)
		ev.is_finisher = is_finisher
		ev.hit_position = actor.global_position + Vector3(0.0, 1.15, 0.0)
		ev.attack_id = aid
		ev.source = player

		if actor.has_method("apply_damage"):
			var res: Dictionary = actor.call("apply_damage", ev)
			if res.get("applied", false):
				hit_count += 1
				hits_landed += 1
				add_fury(20.0 if is_finisher else (13.0 if is_heavy else 8.0))
				if health != null:
					health.apply_hitstop(ev.hitstop_duration)
				add_trauma(0.58 if is_finisher else (0.34 if is_heavy else w.trauma_on_fire))
				if is_finisher:
					_fov_punch_timer = 0.28
					deflect_spark_visual.emit(actor.global_position + Vector3(0.0, 1.35, 0.0), true)
					CombatSfxSynth.play("hit_headshot", -1.5, 0.72)
					combat_callout.emit("★ 忍杀处决重击！（%d 伤害）" % int(roundf(float(res.get("final_damage", 0.0)))), Color(1.0, 0.85, 0.24))
				else:
					CombatSfxSynth.play("hit_flesh", -3.5 if is_heavy else -4.5, 0.82 if is_heavy else randf_range(0.92, 1.08))
				hit_confirmed.emit(ev.zone, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), false, bool(res.get("killed", false)), is_finisher)

	if not is_heavy:
		_combo_index = (_combo_index + 1) % 3
	else:
		_combo_index = 0
	_combo_reset_timer = w.combo_reset_window
	return hit_count


func _get_muzzle_world_pos() -> Vector3:
	if _fp_weapon_pivot != null and is_instance_valid(_fp_weapon_pivot) and not player.is_third_person:
		return _fp_weapon_pivot.global_transform * Vector3(0.0, 0.04, -0.40)
	var eye_y: float = player._current_eye_y
	return player.global_transform * Vector3(0.22, eye_y - 0.14, -0.52)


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

	if _fov_punch_timer > 0.0:
		_fov_punch_timer = maxf(0.0, _fov_punch_timer - delta)
		var cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
		if cam != null:
			cam.fov = lerpf(cam.fov, 54.0, minf(1.0, delta * 14.0))

	if _recoil_recover_pitch > 0.0005:
		var step := minf(_recoil_recover_pitch, delta * deg_to_rad(5.5))
		var head_node := player.get_node("Head") as Node3D
		head_node.rotation.x -= step
		_recoil_recover_pitch -= step


## 挂载 3P 上半身战斗骨骼动画钩子（在 AnimationTree 结算后叠加举枪/挥斧/架刀格挡动作）
func _setup_3p_combat_animation_hook() -> void:
	var m26 := player.get_node_or_null("VisualPivot/Model2026")
	if m26 == null:
		return
	_tp_skel = _find_skeleton(m26)
	_tp_anim_tree = m26.get_node_or_null("AnimationTree_2026") as AnimationTree
	if _tp_skel == null or _tp_anim_tree == null:
		return
	_tp_bone_spine = _tp_skel.find_bone("Spine")
	_tp_bone_chest = _tp_skel.find_bone("Chest")
	_tp_bone_uarm_r = _tp_skel.find_bone("UpperArm.R")
	_tp_bone_larm_r = _tp_skel.find_bone("LowerArm.R")
	_tp_bone_uarm_l = _tp_skel.find_bone("UpperArm.L")
	_tp_bone_larm_l = _tp_skel.find_bone("LowerArm.L")
	if _tp_anim_tree.has_signal("mixer_applied") and not _tp_anim_tree.mixer_applied.is_connected(_apply_player_3p_combat_pose):
		_tp_anim_tree.mixer_applied.connect(_apply_player_3p_combat_pose)


func _apply_player_3p_combat_pose() -> void:
	if _tp_skel == null or not is_instance_valid(_tp_skel) or player == null or not player.combat_mode_active:
		return
	if not player.is_third_person:
		return

	var w := get_active_weapon()
	var head_node := player.get_node_or_null("Head") as Node3D
	var aim_pitch := clampf(head_node.rotation.x if head_node != null else 0.0, deg_to_rad(-38.0), deg_to_rad(38.0))

	var spine_yaw := 0.0
	var spine_pitch := 0.0
	var uarm_r_pitch := -78.0
	var uarm_r_yaw := -6.0
	var uarm_r_roll := 0.0
	var larm_r_pitch := -14.0
	var uarm_l_pitch := -64.0
	var uarm_l_yaw := 24.0
	var larm_l_pitch := -36.0

	if action_state == ActionState.EVADE:
		spine_pitch = 24.0
		uarm_r_pitch = 22.0
		uarm_l_pitch = 22.0
		larm_r_pitch = -25.0
		larm_l_pitch = -25.0
	elif action_state == ActionState.THROW:
		var prog := clampf(_state_elapsed / 0.34, 0.0, 1.0)
		uarm_r_pitch = lerpf(-150.0, -52.0, prog)
		spine_yaw = lerpf(-24.0, 26.0, prog)
		uarm_l_pitch = -45.0
	elif action_state == ActionState.RELOAD:
		spine_pitch = 8.0
		uarm_r_pitch = -58.0
		uarm_r_yaw = -24.0
		larm_r_pitch = -48.0
		var wave := sin(_state_elapsed * 6.5) * 18.0
		uarm_l_pitch = -52.0 + wave
		uarm_l_yaw = 32.0
		larm_l_pitch = -58.0
	elif w.kind == WeaponConfig.WeaponKind.RANGED:
		# 枪械瞄准 + 开火手臂后坐力上扬
		var kick := _fire_kick_pose * (24.0 if active_weapon_idx == 2 else 13.0)
		var aim_deg := rad_to_deg(aim_pitch)
		spine_yaw = -10.0 if player.is_focus_zooming else -6.0
		uarm_r_pitch = -86.0 - aim_deg - kick
		uarm_r_yaw = -10.0
		larm_r_pitch = -10.0 - kick * 0.4
		uarm_l_pitch = -78.0 - aim_deg - kick * 0.7
		uarm_l_yaw = 28.0 if active_weapon_idx == 2 else 34.0
		larm_l_pitch = -26.0 if active_weapon_idx == 2 else -44.0
	else:
		# 近战精钢消防斧：架刀格挡 / 三段腰臂连斩 / 过顶重劈
		if is_guarding:
			var rec := 12.0 if _guard_recoil_timer > 0.0 else 0.0
			spine_yaw = 14.0
			spine_pitch = -6.0 - rec * 0.5
			uarm_r_pitch = -76.0 - rec
			uarm_r_yaw = -28.0
			uarm_r_roll = 42.0
			larm_r_pitch = -64.0
			uarm_l_pitch = -66.0
			uarm_l_yaw = 26.0
			larm_l_pitch = -54.0
		elif action_state == ActionState.STARTUP or action_state == ActionState.ACTIVE or action_state == ActionState.RECOVERY:
			var swing_t := 0.0
			if action_state == ActionState.STARTUP:
				swing_t = 0.0
			elif action_state == ActionState.ACTIVE:
				swing_t = 1.0
			else:
				swing_t = clampf(1.0 - _state_elapsed / maxf(0.08, w.recovery_time), 0.0, 1.0)

			if _is_heavy_swing or _combo_index == 2:
				# 过顶双手纵劈！
				spine_pitch = lerpf(-16.0, 26.0, swing_t)
				uarm_r_pitch = lerpf(-156.0, -14.0, swing_t)
				larm_r_pitch = lerpf(-32.0, -8.0, swing_t)
				uarm_l_pitch = lerpf(-142.0, -24.0, swing_t)
				uarm_l_yaw = 18.0
				larm_l_pitch = -24.0
			elif _combo_index == 0:
				# 右斜下斩
				spine_yaw = lerpf(-26.0, 32.0, swing_t)
				spine_pitch = lerpf(-6.0, 12.0, swing_t)
				uarm_r_pitch = lerpf(-124.0, -24.0, swing_t)
				uarm_r_roll = lerpf(-32.0, 40.0, swing_t)
				larm_r_pitch = -22.0
				uarm_l_pitch = -34.0
			else:
				# 左反撩上斩
				spine_yaw = lerpf(28.0, -26.0, swing_t)
				uarm_r_pitch = lerpf(-22.0, -118.0, swing_t)
				uarm_r_roll = lerpf(36.0, -30.0, swing_t)
				larm_r_pitch = -20.0
				uarm_l_pitch = -38.0
		else:
			# 持斧战备架势（右臂略外展抬高，3P 越肩视角清晰可见亮刃消防斧）
			spine_yaw = 16.0
			uarm_r_pitch = -58.0
			uarm_r_yaw = -24.0
			uarm_r_roll = -14.0
			larm_r_pitch = -36.0
			uarm_l_pitch = -34.0
			uarm_l_yaw = 16.0
			larm_l_pitch = -32.0

	if _tp_bone_spine != -1:
		var b := Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, deg_to_rad(spine_pitch * 0.5))
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_spine, b)
	if _tp_bone_chest != -1:
		var b := Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, deg_to_rad(spine_pitch * 0.5))
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_chest, b)
	if _tp_bone_uarm_r != -1:
		var b := Basis(Vector3.UP, deg_to_rad(uarm_r_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(uarm_r_pitch)) * Basis(Vector3.FORWARD, deg_to_rad(uarm_r_roll))
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_uarm_r, b)
	if _tp_bone_larm_r != -1:
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_larm_r, Basis(Vector3.RIGHT, deg_to_rad(larm_r_pitch)))
	if _tp_bone_uarm_l != -1:
		var b := Basis(Vector3.UP, deg_to_rad(uarm_l_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(uarm_l_pitch))
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_uarm_l, b)
	if _tp_bone_larm_l != -1:
		NpcVariantFactory._apply_world_bone_rot(_tp_skel, _tp_bone_larm_l, Basis(Vector3.RIGHT, deg_to_rad(larm_l_pitch)))


func _setup_weapon_visuals() -> void:
	_fp_weapon_meshes.clear()
	_tp_weapon_meshes.clear()

	var cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
	if cam != null:
		_fp_weapon_pivot = Node3D.new()
		_fp_weapon_pivot.name = "CombatFPWeaponPivot"
		_fp_weapon_pivot.position = Vector3(0.24, -0.22, -0.44)
		cam.add_child(_fp_weapon_pivot)

		var fp_pistol := _load_weapon_or_fallback(0)
		var fp_axe := _load_weapon_or_fallback(1)
		var fp_shotgun := _load_weapon_or_fallback(2)
		_fp_weapon_meshes = [fp_pistol, fp_axe, fp_shotgun]
		for wm in _fp_weapon_meshes:
			_fp_weapon_pivot.add_child(wm)

		_muzzle_flash = MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.08
		_muzzle_flash.mesh = fm
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(1.0, 0.88, 0.45)
		fmat.emission_enabled = true
		fmat.emission = Color(1.0, 0.72, 0.25)
		fmat.emission_energy_multiplier = 6.5
		_muzzle_flash.material_override = fmat
		_muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_muzzle_flash.position = Vector3(0.0, 0.04, -0.36)
		_muzzle_flash.visible = false
		_fp_weapon_pivot.add_child(_muzzle_flash)

	# 3P 严格按 Hand.R 实测骨骼基轴挂载（+Y 沿手指方向，-Z 为拇指方向）
	var m26 := player.get_node_or_null("VisualPivot/Model2026")
	var skel := _find_skeleton(m26)
	if skel != null and skel.find_bone("Hand.R") != -1:
		_tp_weapon_attach = BoneAttachment3D.new()
		_tp_weapon_attach.name = "CombatTPHandR"
		_tp_weapon_attach.bone_name = "Hand.R"
		skel.add_child(_tp_weapon_attach)

		var tp_pistol := _load_weapon_or_fallback(0)
		tp_pistol.position = Vector3(-0.02, 0.07, 0.02)
		tp_pistol.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		tp_pistol.scale = Vector3(0.95, 0.95, 0.95)

		var tp_axe := _load_weapon_or_fallback(1)
		tp_axe.position = Vector3(-0.02, 0.08, 0.0)
		tp_axe.basis = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI)
		tp_axe.scale = Vector3(1.12, 1.12, 1.12)

		var tp_shotgun := _load_weapon_or_fallback(2)
		tp_shotgun.position = Vector3(-0.02, 0.06, 0.02)
		tp_shotgun.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		tp_shotgun.scale = Vector3(0.95, 0.95, 0.95)

		_tp_weapon_meshes = [tp_pistol, tp_axe, tp_shotgun]
		for wm in _tp_weapon_meshes:
			_tp_weapon_attach.add_child(wm)

	_sync_weapon_mesh_visibility()


func _load_weapon_or_fallback(idx: int) -> Node3D:
	if idx >= 0 and idx < WEAPON_GLB_PATHS.size() and ResourceLoader.exists(WEAPON_GLB_PATHS[idx]):
		var packed := load(WEAPON_GLB_PATHS[idx]) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				_disable_shadows_recursive(inst)
				return inst
	if idx == 0:
		return _create_pistol_mesh()
	elif idx == 1:
		return _create_fire_axe_mesh()
	return _create_shotgun_mesh()


func _disable_shadows_recursive(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_disable_shadows_recursive(c)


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


## 精细多部件 9mm 旧式手枪（枪口朝 -Z，顶朝 +Y）
func _create_pistol_mesh() -> Node3D:
	var root_n := Node3D.new()
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.18, 0.19, 0.22)
	steel.metallic = 0.80
	steel.roughness = 0.34
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.12, 0.13, 0.15)
	frame_mat.metallic = 0.62
	frame_mat.roughness = 0.48
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.20, 0.11)
	wood.roughness = 0.72
	var sight_mat := StandardMaterial3D.new()
	sight_mat.albedo_color = Color(0.96, 0.88, 0.35)
	sight_mat.emission_enabled = true
	sight_mat.emission = Color(0.96, 0.84, 0.28)
	sight_mat.emission_energy_multiplier = 2.0

	_add_box(root_n, Vector3(0.036, 0.044, 0.25), Vector3(0.0, 0.044, -0.105), steel) # 滑套
	_add_box(root_n, Vector3(0.030, 0.022, 0.22), Vector3(0.0, 0.016, -0.092), frame_mat) # 下机匣
	_add_box(root_n, Vector3(0.020, 0.020, 0.045), Vector3(0.0, 0.044, -0.24), frame_mat) # 枪口管
	_add_box(root_n, Vector3(0.008, 0.014, 0.012), Vector3(0.0, 0.072, -0.215), sight_mat) # 荧光前准星
	_add_box(root_n, Vector3(0.034, 0.115, 0.056), Vector3(0.0, -0.040, -0.015), wood, Vector3(-15.0, 0.0, 0.0)) # 木握把
	_add_box(root_n, Vector3(0.012, 0.032, 0.055), Vector3(0.0, -0.014, -0.072), frame_mat) # 扳机护圈
	return root_n


## 精细多部件老式双管猎枪（枪口朝 -Z，顶朝 +Y）
func _create_shotgun_mesh() -> Node3D:
	var root_n := Node3D.new()
	var gunmetal := StandardMaterial3D.new()
	gunmetal.albedo_color = Color(0.16, 0.17, 0.20)
	gunmetal.metallic = 0.84
	gunmetal.roughness = 0.32
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.76, 0.58, 0.22)
	brass.metallic = 0.85
	brass.roughness = 0.30
	var walnut := StandardMaterial3D.new()
	walnut.albedo_color = Color(0.38, 0.20, 0.10)
	walnut.roughness = 0.68

	# 双并排长枪管
	for bx in [-0.018, 0.018]:
		var barrel := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.015
		cm.bottom_radius = 0.016
		cm.height = 0.58
		barrel.mesh = cm
		barrel.material_override = gunmetal
		barrel.position = Vector3(bx, 0.045, -0.34)
		barrel.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		barrel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(barrel)

	_add_box(root_n, Vector3(0.056, 0.052, 0.14), Vector3(0.0, 0.028, -0.04), brass) # 黄铜机匣
	_add_box(root_n, Vector3(0.058, 0.038, 0.20), Vector3(0.0, 0.018, -0.26), walnut) # 护木
	_add_box(root_n, Vector3(0.044, 0.088, 0.24), Vector3(0.0, -0.025, 0.13), walnut, Vector3(12.0, 0.0, 0.0)) # 胡桃木枪托
	return root_n


## 精细多部件精钢消防斧（柄沿 +Y，斧刃朝 -Z，带热处理亮刃与缠布防滑柄）
func _create_fire_axe_mesh() -> Node3D:
	var root_n := Node3D.new()
	var handle_wood := StandardMaterial3D.new()
	handle_wood.albedo_color = Color(0.46, 0.28, 0.14)
	handle_wood.roughness = 0.78
	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = Color(0.18, 0.16, 0.15)
	wrap_mat.roughness = 0.90
	var axe_red := StandardMaterial3D.new()
	axe_red.albedo_color = Color(0.68, 0.14, 0.10)
	axe_red.metallic = 0.58
	axe_red.roughness = 0.42
	var edge_steel := StandardMaterial3D.new()
	edge_steel.albedo_color = Color(0.88, 0.90, 0.94)
	edge_steel.metallic = 0.92
	edge_steel.roughness = 0.20
	edge_steel.emission_enabled = true
	edge_steel.emission = Color(0.92, 0.72, 0.35)
	edge_steel.emission_energy_multiplier = 0.65

	# 长木柄 + 防滑缠带
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.019
	cm.bottom_radius = 0.022
	cm.height = 0.84
	shaft.mesh = cm
	shaft.material_override = handle_wood
	shaft.position = Vector3(0.0, 0.34, 0.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_n.add_child(shaft)

	_add_box(root_n, Vector3(0.048, 0.20, 0.048), Vector3(0.0, 0.04, 0.0), wrap_mat) # 握把缠带
	_add_box(root_n, Vector3(0.044, 0.12, 0.15), Vector3(0.0, 0.70, -0.055), axe_red) # 红漆斧身
	_add_box(root_n, Vector3(0.018, 0.16, 0.065), Vector3(0.0, 0.70, -0.155), edge_steel) # 锋利精钢斧刃
	_add_box(root_n, Vector3(0.024, 0.036, 0.11), Vector3(0.0, 0.72, 0.075), edge_steel, Vector3(-16.0, 0.0, 0.0)) # 后背破窗镐尖
	return root_n


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _sync_weapon_mesh_visibility() -> void:
	var show_fp: bool = (player != null and not bool(player.is_third_person) and not bool(player.is_photo_mode) and not bool(player.is_inspect_camera))
	if _fp_weapon_pivot != null:
		_fp_weapon_pivot.visible = show_fp
	for i in range(_fp_weapon_meshes.size()):
		if is_instance_valid(_fp_weapon_meshes[i]):
			_fp_weapon_meshes[i].visible = (i == active_weapon_idx)
	for i in range(_tp_weapon_meshes.size()):
		if is_instance_valid(_tp_weapon_meshes[i]):
			_tp_weapon_meshes[i].visible = (i == active_weapon_idx) and not show_fp


func _update_weapon_visuals(delta: float) -> void:
	_sync_weapon_mesh_visibility()
	_weapon_recoil_offset = _weapon_recoil_offset.lerp(Vector3.ZERO, minf(1.0, delta * 14.0))
	_weapon_swing_rot = _weapon_swing_rot.lerp(Vector3.ZERO, minf(1.0, delta * 11.0))

	if _fp_weapon_pivot != null and _fp_weapon_pivot.visible:
		var base_pos := Vector3(0.24, -0.22, -0.44)
		if get_active_weapon().kind == WeaponConfig.WeaponKind.RANGED and player.is_focus_zooming:
			base_pos = Vector3(0.10, -0.15, -0.36)
		elif get_active_weapon().kind == WeaponConfig.WeaponKind.MELEE and is_guarding:
			base_pos = Vector3(0.02, -0.14, -0.34)
		var reload_drop := Vector3(0.0, -0.14, 0.04) if action_state == ActionState.RELOAD else Vector3.ZERO
		_fp_weapon_pivot.position = _fp_weapon_pivot.position.lerp(base_pos + reload_drop + _weapon_recoil_offset, minf(1.0, delta * 14.0))
		var guard_rot := Vector3(deg_to_rad(18.0), deg_to_rad(-28.0), deg_to_rad(56.0)) if is_guarding else Vector3.ZERO
		_fp_weapon_pivot.rotation = _weapon_swing_rot + guard_rot

	if _muzzle_flash != null:
		if _muzzle_flash_timer > 0.0:
			_muzzle_flash_timer -= delta
			_muzzle_flash.visible = true
			_muzzle_flash.position = Vector3(0.0, 0.045, -0.62 if active_weapon_idx == 2 else -0.32)
		else:
			_muzzle_flash.visible = false


func _on_player_died(_last_event: DamageEvent) -> void:
	player_died.emit()
