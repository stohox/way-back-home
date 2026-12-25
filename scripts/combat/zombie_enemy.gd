## 3A 丧尸实体（支持对象池复用、蹒跚者/狂奔者双原型、三部位 Hurtbox、Attack Token 预约、前摇预警、硬直/致残与低成本双射线过坎）
class_name ZombieEnemy
extends CharacterBody3D

signal died_with_pos(zombie: ZombieEnemy, world_pos: Vector3, was_headshot: bool)
signal telegraph_started(zombie: ZombieEnemy, windup_duration: float)
signal attack_strike_requested(zombie: ZombieEnemy, damage: float, reach: float)

enum Archetype {
	SHAMBLER, # 蹒跚者：高血高韧、重扑咬（RE2 经典耐打丧尸）
	RUNNER,   # 狂奔者：低血低韧、快绕侧（TLOU 压迫型丧尸）
}

enum AIState {
	POOLED,     # 对象池休眠
	APPROACH,   # 沿导航逼近/走外圈包抄槽
	WINDUP,     # 清晰前摇预警（举臂 + 眼部红光 + 嘶吼 + 可被打断/完美闪避）
	ATTACK,     # 扑咬判定帧
	RECOVERY,   # 扑咬后摇
	STAGGERED,  # 破韧硬直（可被近战处决）
	DEAD,       # 倒地消散等待回收
}

## 共享网格/材质缓存（降低 Intel Iris Xe Draw Call 与显存开销）
static var _shared_resources: Dictionary = {}
static var _pool_variant_counter: int = 0

var archetype: Archetype = Archetype.SHAMBLER
var ai_state: AIState = AIState.POOLED
var has_attack_token: bool = false
var assigned_slot_angle: float = 0.0
var is_inner_slot: bool = false

## 原型数值
var move_speed: float = 1.95
var attack_damage: float = 22.0
var attack_reach: float = 1.85
var windup_duration: float = 0.48
var recovery_duration: float = 0.72
var attack_cooldown: float = 1.35

## 内部计时与状态
var _state_timer: float = 0.0
var _attack_cd_timer: float = 0.0
var _path_tick_offset: int = 0
var _frame_counter: int = 0
var _knockback_vel: Vector3 = Vector3.ZERO
var _hit_flash_timer: float = 0.0
var _walk_phase: float = 0.0
var _last_headshot: bool = false
var _step_cooldown: float = 0.0
var _director: Node = null
var _target_player: Node3D = null
var _peer_zombies: Array = []

## 子节点引用
var health: HealthPoiseComponent = null
var nav_agent: NavigationAgent3D = null
var body_collider: CollisionShape3D = null
var visual_root: Node3D = null
var torso_pivot: Node3D = null
var head_mesh: MeshInstance3D = null
var left_arm: Node3D = null
var right_arm: Node3D = null
var eye_light_meshes: Array[MeshInstance3D] = []
var stagger_indicator: Label3D = null
var hurtboxes: Array[Hurtbox3D] = []
var _body_meshes: Array[MeshInstance3D] = []
var _base_mat: StandardMaterial3D = null
var _flash_mat: StandardMaterial3D = null
var _telegraph_eye_mat: StandardMaterial3D = null
var _idle_eye_mat: StandardMaterial3D = null

## 派生写实丧尸原型引用（4 套乡村/小镇原型 + 骨骼姿态覆盖）
var _using_rigged_variant: bool = false
var _variant_root: Node3D = null
var _variant_skel: Skeleton3D = null
var _variant_anim_tree: AnimationTree = null
var _variant_playback: Variant = null
var _variant_materials: Array = []
var _variant_head_tilt_sign: float = 1.0
var _variant_current_anim: StringName = &""
var _bone_idx_spine: int = -1
var _bone_idx_chest: int = -1
var _bone_idx_head: int = -1
var _bone_idx_uarm_l: int = -1
var _bone_idx_uarm_r: int = -1


func _init() -> void:
	collision_layer = CombatLayers.ENEMY_BODY
	collision_mask = CombatLayers.WORLD | CombatLayers.ENEMY_BODY
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.18


func _ready() -> void:
	_ensure_shared_resources()
	_build_structure()
	_path_tick_offset = randi() % 10
	set_pooled_inactive()


static func _ensure_shared_resources() -> void:
	if not _shared_resources.is_empty():
		return
	var torso_m := CapsuleMesh.new()
	torso_m.radius = 0.23
	torso_m.height = 0.88
	var head_m := SphereMesh.new()
	head_m.radius = 0.165
	var limb_m := BoxMesh.new()
	limb_m.size = Vector3(0.12, 0.56, 0.12)
	var leg_m := BoxMesh.new()
	leg_m.size = Vector3(0.14, 0.68, 0.14)
	var eye_m := SphereMesh.new()
	eye_m.radius = 0.014
	eye_m.height = 0.028

	var mat_shambler := StandardMaterial3D.new()
	mat_shambler.albedo_color = Color(0.32, 0.37, 0.30)
	mat_shambler.roughness = 0.88

	var mat_runner := StandardMaterial3D.new()
	mat_runner.albedo_color = Color(0.42, 0.25, 0.22)
	mat_runner.roughness = 0.82

	var mat_flash := StandardMaterial3D.new()
	mat_flash.albedo_color = Color(1.0, 0.86, 0.72)
	mat_flash.emission_enabled = true
	mat_flash.emission = Color(1.0, 0.52, 0.35)
	mat_flash.emission_energy_multiplier = 1.6

	var mat_eye_idle := StandardMaterial3D.new()
	mat_eye_idle.albedo_color = Color(0.75, 0.68, 0.25)
	mat_eye_idle.emission_enabled = true
	mat_eye_idle.emission = Color(0.75, 0.62, 0.18)
	mat_eye_idle.emission_energy_multiplier = 1.2

	var mat_eye_telegraph := StandardMaterial3D.new()
	mat_eye_telegraph.albedo_color = Color(1.0, 0.12, 0.08)
	mat_eye_telegraph.emission_enabled = true
	mat_eye_telegraph.emission = Color(1.0, 0.15, 0.08)
	mat_eye_telegraph.emission_energy_multiplier = 4.2

	_shared_resources = {
		"torso_mesh": torso_m,
		"head_mesh": head_m,
		"arm_mesh": limb_m,
		"leg_mesh": leg_m,
		"eye_mesh": eye_m,
		"mat_shambler": mat_shambler,
		"mat_runner": mat_runner,
		"mat_flash": mat_flash,
		"mat_eye_idle": mat_eye_idle,
		"mat_eye_telegraph": mat_eye_telegraph,
	}


func _build_structure() -> void:
	if health != null:
		return

	# 1. 生命与韧性组件
	health = HealthPoiseComponent.new()
	health.name = "HealthPoise"
	add_child(health)
	health.damaged.connect(_on_damaged)
	health.staggered.connect(_on_staggered)
	health.crippled.connect(_on_crippled)
	health.died.connect(_on_died)

	# 2. 物理胶囊体（脚底归零于 y=0）
	body_collider = CollisionShape3D.new()
	body_collider.name = "BodyCollider"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.72
	body_collider.shape = cap
	body_collider.position.y = 0.86
	add_child(body_collider)

	# 3. 导航代理（默认 Era 2026 层）
	nav_agent = NavigationAgent3D.new()
	nav_agent.name = "NavigationAgent3D"
	nav_agent.radius = 0.34
	nav_agent.height = 1.72
	nav_agent.path_desired_distance = 0.55
	nav_agent.target_desired_distance = 1.15
	nav_agent.navigation_layers = CombatLayers.NAV_ERA_2026
	add_child(nav_agent)

	# 4. 关节化丧尸视觉模型（共享 Mesh/Material，保证 Iris Xe 帧率）
	_flash_mat = _shared_resources["mat_flash"]
	_idle_eye_mat = _shared_resources["mat_eye_idle"]
	_telegraph_eye_mat = _shared_resources["mat_eye_telegraph"]

	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	add_child(visual_root)

	torso_pivot = Node3D.new()
	torso_pivot.name = "TorsoPivot"
	torso_pivot.position = Vector3(0.0, 0.72, 0.0)
	visual_root.add_child(torso_pivot)

	left_arm = Node3D.new()
	left_arm.position = Vector3(-0.29, 0.56, 0.0)
	torso_pivot.add_child(left_arm)

	right_arm = Node3D.new()
	right_arm.position = Vector3(0.29, 0.56, 0.0)
	torso_pivot.add_child(right_arm)

	if not _try_build_rigged_variant():
		# 兜底：若原型尚未导入，回退为轻量几何块占位
		for lx in [-0.14, 0.14]:
			var leg := MeshInstance3D.new()
			leg.mesh = _shared_resources["leg_mesh"]
			leg.position = Vector3(lx, 0.35, 0.0)
			visual_root.add_child(leg)
			_body_meshes.append(leg)

		var torso := MeshInstance3D.new()
		torso.mesh = _shared_resources["torso_mesh"]
		torso.position = Vector3(0.0, 0.32, 0.0)
		torso_pivot.add_child(torso)
		_body_meshes.append(torso)

		head_mesh = MeshInstance3D.new()
		head_mesh.mesh = _shared_resources["head_mesh"]
		head_mesh.position = Vector3(0.0, 0.84, -0.04)
		torso_pivot.add_child(head_mesh)
		_body_meshes.append(head_mesh)

		for ex in [-0.055, 0.055]:
			var eye := MeshInstance3D.new()
			eye.mesh = _shared_resources["eye_mesh"]
			eye.material_override = _idle_eye_mat
			eye.position = Vector3(ex, 0.03, -0.14)
			eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			head_mesh.add_child(eye)
			eye_light_meshes.append(eye)

		var la_m := MeshInstance3D.new()
		la_m.mesh = _shared_resources["arm_mesh"]
		la_m.position = Vector3(0.0, -0.24, -0.14)
		la_m.rotation.x = deg_to_rad(55.0)
		left_arm.add_child(la_m)
		_body_meshes.append(la_m)

		var ra_m := MeshInstance3D.new()
		ra_m.mesh = _shared_resources["arm_mesh"]
		ra_m.position = Vector3(0.0, -0.24, -0.14)
		ra_m.rotation.x = deg_to_rad(55.0)
		right_arm.add_child(ra_m)
		_body_meshes.append(ra_m)

	# 破韧可处决 / 前摇视觉提示标签（无文字说明也能直觉读懂状态）
	stagger_indicator = Label3D.new()
	stagger_indicator.position = Vector3(0.0, 2.02, 0.0)
	stagger_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stagger_indicator.font_size = 46
	stagger_indicator.outline_size = 10
	stagger_indicator.pixel_size = 0.008
	stagger_indicator.visible = false
	add_child(stagger_indicator)

	# 5. 三部位 Hurtbox（头/躯干/腿，独立 Layer 6）
	var h_head := Hurtbox3D.new()
	h_head.name = "Hurtbox_Head"
	var s_head := SphereShape3D.new()
	s_head.radius = 0.21
	h_head.setup(self, DamageEvent.HitZone.HEAD, s_head, Vector3(0.0, 1.56, -0.04))
	add_child(h_head)
	hurtboxes.append(h_head)

	var h_torso := Hurtbox3D.new()
	h_torso.name = "Hurtbox_Torso"
	var s_torso := CapsuleShape3D.new()
	s_torso.radius = 0.27
	s_torso.height = 0.68
	h_torso.setup(self, DamageEvent.HitZone.TORSO, s_torso, Vector3(0.0, 1.04, 0.0))
	add_child(h_torso)
	hurtboxes.append(h_torso)

	var h_legs := Hurtbox3D.new()
	h_legs.name = "Hurtbox_Legs"
	var s_legs := CapsuleShape3D.new()
	s_legs.radius = 0.24
	s_legs.height = 0.66
	h_legs.setup(self, DamageEvent.HitZone.LEGS, s_legs, Vector3(0.0, 0.40, 0.0))
	add_child(h_legs)
	hurtboxes.append(h_legs)


func activate_from_pool(spawn_pos: Vector3, kind: Archetype, director: Node, player: Node3D, nav_layer: int, peers: Array) -> void:
	archetype = kind
	_director = director
	_target_player = player
	_peer_zombies = peers
	has_attack_token = false
	_knockback_vel = Vector3.ZERO
	_hit_flash_timer = 0.0
	_attack_cd_timer = randf_range(0.25, 0.65)
	_last_headshot = false
	_state_timer = 0.0

	if archetype == Archetype.SHAMBLER:
		health.max_hp = 100.0
		health.max_poise = 45.0
		health.stagger_duration = 1.45
		move_speed = 1.85
		attack_damage = 24.0
		attack_reach = 1.85
		windup_duration = 0.48
		recovery_duration = 0.75
		attack_cooldown = 1.45
		_base_mat = _shared_resources["mat_shambler"]
		visual_root.scale = Vector3(1.02, 1.02, 1.02)
	else:
		health.max_hp = 65.0
		health.max_poise = 24.0
		health.stagger_duration = 1.35
		move_speed = 3.25
		attack_damage = 16.0
		attack_reach = 1.75
		windup_duration = 0.42
		recovery_duration = 0.62
		attack_cooldown = 1.15
		_base_mat = _shared_resources["mat_runner"]
		visual_root.scale = Vector3(0.94, 0.96, 0.94)

	health.reset_full()
	_apply_body_material(_base_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)
	_set_eye_material(_idle_eye_mat)
	stagger_indicator.visible = false
	visual_root.rotation = Vector3.ZERO
	torso_pivot.rotation = Vector3.ZERO
	left_arm.rotation = Vector3.ZERO
	right_arm.rotation = Vector3.ZERO

	global_position = spawn_pos
	velocity = Vector3.ZERO
	nav_agent.navigation_layers = nav_layer
	body_collider.disabled = false
	for hb in hurtboxes:
		hb.monitorable = true
	visible = true
	ai_state = AIState.APPROACH
	if _variant_anim_tree != null:
		_variant_anim_tree.active = true
		_set_variant_anim(&"Run" if archetype == Archetype.RUNNER else &"Walk")
	set_physics_process(true)


func set_pooled_inactive() -> void:
	_release_token_if_held()
	ai_state = AIState.POOLED
	visible = false
	velocity = Vector3.ZERO
	if _variant_anim_tree != null:
		_variant_anim_tree.active = false
	if body_collider != null:
		body_collider.disabled = true
	for hb in hurtboxes:
		hb.monitorable = false
	if stagger_indicator != null:
		stagger_indicator.visible = false
	set_physics_process(false)
	if is_inside_tree():
		global_position = Vector3(0.0, -40.0, 0.0)
	else:
		position = Vector3(0.0, -40.0, 0.0)


func is_active() -> bool:
	return ai_state != AIState.POOLED and ai_state != AIState.DEAD


func is_winding_up() -> bool:
	return ai_state == AIState.WINDUP


func is_parryable_windup() -> bool:
	return ai_state == AIState.WINDUP


func is_boss() -> bool:
	return false


func is_staggered() -> bool:
	return ai_state == AIState.STAGGERED or (health != null and health.is_staggered())


func set_nav_era_layer(nav_layer: int) -> void:
	if nav_agent != null:
		nav_agent.navigation_layers = nav_layer


func apply_damage(event: DamageEvent) -> Dictionary:
	if not is_active():
		return {"applied": false, "blocked_reason": "inactive"}
	_last_headshot = (event.zone == DamageEvent.HitZone.HEAD)
	var res := health.apply_damage(event)
	if res.get("applied", false):
		_hit_flash_timer = 0.10
		_apply_body_material(_flash_mat)
		NpcVariantFactory.set_hit_flash(_variant_materials, 1.0)
		if event.knockback_impulse.length() > 0.01:
			_knockback_vel += event.knockback_impulse
	return res


## 切年代后防卡入新墙体自愈（与 EraController 保持一致的物理检测）
func ensure_not_stuck_in_world() -> bool:
	if not is_active() or not is_inside_tree():
		return true
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.27
	cap.height = 1.66
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = CombatLayers.WORLD
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.transform = Transform3D.IDENTITY.translated(global_position + Vector3(0.0, 0.90, 0.0))
	if space.intersect_shape(q, 8).is_empty():
		return true
	for dist in [0.9, 1.8, 2.8, 4.0]:
		for k in range(8):
			var ang := float(k) * PI * 0.25
			var cand := global_position + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
			q.transform = Transform3D.IDENTITY.translated(cand + Vector3(0.0, 0.90, 0.0))
			if space.intersect_shape(q, 8).is_empty():
				global_position = cand
				return true
	return false


func _physics_process(delta: float) -> void:
	if ai_state == AIState.POOLED:
		return
	if _director != null and _director.has_method("get_enemy_time_scale"):
		delta *= float(_director.call("get_enemy_time_scale"))
	_frame_counter += 1
	_step_cooldown = maxf(0.0, _step_cooldown - delta)

	# 受击闪白衰减
	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0 and ai_state != AIState.DEAD:
			_apply_body_material(_base_mat)
			NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)

	# 死亡倒地过渡与自动回池
	if ai_state == AIState.DEAD:
		_state_timer -= delta
		_set_variant_anim(&"Idle")
		visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-86.0), minf(1.0, delta * 9.0))
		if _state_timer <= 0.0:
			set_pooled_inactive()
		return

	health.tick(delta)
	if health.is_in_hitstop():
		return # 局部顿帧：仅定格受击丧尸本身，不卡死物理引擎或其它实体

	_attack_cd_timer = maxf(0.0, _attack_cd_timer - delta)
	_knockback_vel = _knockback_vel.move_toward(Vector3.ZERO, 16.0 * delta)

	var target_valid := _target_player != null and is_instance_valid(_target_player)
	var player_phased := false
	if _director != null and _director.has_method("is_player_phased"):
		player_phased = bool(_director.call("is_player_phased"))

	match ai_state:
		AIState.STAGGERED:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, deg_to_rad(28.0), minf(1.0, delta * 12.0))
			if _using_rigged_variant:
				visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-22.0), minf(1.0, delta * 12.0))
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				ai_state = AIState.APPROACH
				stagger_indicator.visible = false
				torso_pivot.rotation.x = 0.0
				visual_root.rotation.x = 0.0
				_set_variant_anim(&"Run" if archetype == Archetype.RUNNER else &"Walk")

		AIState.WINDUP:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			if target_valid and not player_phased:
				_face_towards(_target_player.global_position, delta * 9.0)
			# 前摇高举双臂 + 躯干后仰蓄力（极强视觉可读性）
			var prog := clampf(1.0 - _state_timer / maxf(0.05, windup_duration), 0.0, 1.0)
			left_arm.rotation.x = lerpf(0.0, deg_to_rad(68.0), prog)
			right_arm.rotation.x = lerpf(0.0, deg_to_rad(68.0), prog)
			torso_pivot.rotation.x = lerpf(0.0, deg_to_rad(18.0), prog)
			if _using_rigged_variant:
				visual_root.rotation.x = lerpf(0.0, deg_to_rad(10.0), prog)
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if player_phased:
				_cancel_windup_to_approach()
			elif _state_timer <= 0.0:
				ai_state = AIState.ATTACK
				_state_timer = 0.14
				# 前扑短冲刺并触发伤害判定
				var lunge_dir := -global_transform.basis.z
				lunge_dir.y = 0.0
				if lunge_dir.length() > 0.01:
					velocity.x = lunge_dir.normalized().x * 4.4
					velocity.z = lunge_dir.normalized().z * 4.4
				left_arm.rotation.x = deg_to_rad(-28.0)
				right_arm.rotation.x = deg_to_rad(-28.0)
				torso_pivot.rotation.x = deg_to_rad(-20.0)
				if _using_rigged_variant:
					visual_root.rotation.x = deg_to_rad(-16.0)
				attack_strike_requested.emit(self, attack_damage, attack_reach)

		AIState.ATTACK:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				_release_token_if_held()
				_set_eye_material(_idle_eye_mat)
				stagger_indicator.visible = false
				ai_state = AIState.RECOVERY
				_state_timer = recovery_duration
				_attack_cd_timer = attack_cooldown

		AIState.RECOVERY:
			_state_timer -= delta
			left_arm.rotation.x = lerpf(left_arm.rotation.x, 0.0, minf(1.0, delta * 8.0))
			right_arm.rotation.x = lerpf(right_arm.rotation.x, 0.0, minf(1.0, delta * 8.0))
			torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, 0.0, minf(1.0, delta * 8.0))
			if _using_rigged_variant:
				visual_root.rotation.x = lerpf(visual_root.rotation.x, 0.0, minf(1.0, delta * 8.0))
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				ai_state = AIState.APPROACH
				_set_variant_anim(&"Run" if archetype == Archetype.RUNNER else &"Walk")

		AIState.APPROACH:
			_process_approach(delta, target_valid, player_phased)


func _process_approach(delta: float, target_valid: bool, player_phased: bool) -> void:
	if not target_valid:
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_gravity(delta)
		move_and_slide()
		return

	var to_player := _target_player.global_position - global_position
	to_player.y = 0.0
	var dist_to_player := to_player.length()

	# 玩家处于 2008 时空闪切异位面时：失去锁定，原地徘徊
	if player_phased:
		_release_token_if_held()
		var wander_dir := Vector3(sin(float(_frame_counter) * 0.02 + assigned_slot_angle), 0.0, cos(float(_frame_counter) * 0.02 + assigned_slot_angle)).normalized()
		velocity.x = wander_dir.x * (move_speed * 0.45) + _knockback_vel.x
		velocity.z = wander_dir.z * (move_speed * 0.45) + _knockback_vel.z
		_apply_gravity(delta)
		move_and_slide()
		return

	# 若进入攻击距离且冷却结束：向 CombatDirector 申请 Attack Token
	if dist_to_player <= attack_reach * 0.92 and _attack_cd_timer <= 0.0:
		if not has_attack_token and _director != null and _director.has_method("request_attack_token"):
			has_attack_token = bool(_director.call("request_attack_token", self))
		if has_attack_token:
			_enter_windup()
			return

	# 计算导航目标（内圈槽 vs 外圈游荡包抄槽，防止叠罗汉）
	var slot_radius := 1.45 if (has_attack_token or is_inner_slot) else 3.25
	var goal_pos := _target_player.global_position + Vector3(cos(assigned_slot_angle), 0.0, sin(assigned_slot_angle)) * slot_radius

	# 错峰更新寻路路径（每 10 物理帧更新一次，显著降低 CPU 峰值）
	if (_frame_counter + _path_tick_offset) % 10 == 0:
		nav_agent.target_position = goal_pos

	var desired_dir := Vector3.ZERO
	if not nav_agent.is_navigation_finished():
		var next_pt := nav_agent.get_next_path_position()
		var d := next_pt - global_position
		d.y = 0.0
		if d.length() > 0.08:
			desired_dir = d.normalized()
	elif dist_to_player > 1.2:
		desired_dir = to_player.normalized()

	# 轻量群体分离力（配合 Ring Slot，实验 A 验证可将扎堆率压至 <0.2%）
	var sep := Vector3.ZERO
	for peer in _peer_zombies:
		if peer == self or not is_instance_valid(peer) or not peer.is_active():
			continue
		var diff: Vector3 = global_position - peer.global_position
		diff.y = 0.0
		var d := diff.length()
		if d > 0.001 and d < 0.95:
			sep += diff.normalized() * ((0.95 - d) / 0.95)
	if sep.length() > 0.01:
		desired_dir = (desired_dir + sep * 1.35).normalized()

	# 腿部致残时移速降至 48%（RE2 经典控场收益）
	var spd := move_speed * (0.48 if health.is_crippled() else 1.0)
	if not is_inner_slot and dist_to_player < 3.6:
		spd *= 0.72 # 外圈丧尸放缓踱步，把舞台留给持 Token 的攻击者

	velocity.x = desired_dir.x * spd + _knockback_vel.x
	velocity.z = desired_dir.z * spd + _knockback_vel.z
	_apply_gravity(delta)
	move_and_slide()

	# 低成本双射线过坎辅助（替代昂贵的 ConcavePolygon Capsule test_move）
	if is_on_wall() and is_on_floor() and _step_cooldown <= 0.0 and desired_dir.length() > 0.1:
		_try_ray_step_assist(desired_dir)

	# 朝向与步伐摇摆动画
	if desired_dir.length() > 0.1:
		_face_towards(global_position + desired_dir, delta * 7.5)
	_walk_phase += delta * (spd * 3.1)
	var limp := 0.24 if health.is_crippled() else 0.06
	torso_pivot.rotation.z = sin(_walk_phase) * limp
	torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, deg_to_rad(-10.0), minf(1.0, delta * 6.0))
	left_arm.rotation.x = sin(_walk_phase) * 0.22
	right_arm.rotation.x = -sin(_walk_phase) * 0.22
	if _using_rigged_variant:
		visual_root.rotation.z = sin(_walk_phase) * limp
		visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-6.0), minf(1.0, delta * 6.0))
		_set_variant_anim(&"Run" if (archetype == Archetype.RUNNER and not health.is_crippled()) else &"Walk")


func _try_ray_step_assist(dir: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var low_from := global_position + Vector3(0.0, 0.05, 0.0)
	var low_to := low_from + dir * 0.42
	var high_from := global_position + Vector3(0.0, 0.19, 0.0)
	var high_to := high_from + dir * 0.46
	var q_low := PhysicsRayQueryParameters3D.create(low_from, low_to, CombatLayers.WORLD)
	var q_high := PhysicsRayQueryParameters3D.create(high_from, high_to, CombatLayers.WORLD)
	if not space.intersect_ray(q_low).is_empty() and space.intersect_ray(q_high).is_empty():
		global_position.y += 0.11
		global_position += dir * 0.08
		_step_cooldown = 0.12


func _enter_windup() -> void:
	ai_state = AIState.WINDUP
	_state_timer = windup_duration
	_set_eye_material(_telegraph_eye_mat)
	stagger_indicator.text = "!"
	stagger_indicator.modulate = Color(1.0, 0.22, 0.16)
	stagger_indicator.visible = true
	CombatSfxSynth.play("zombie_telegraph", -6.0, randf_range(0.88, 1.15))
	telegraph_started.emit(self, windup_duration)


func _cancel_windup_to_approach() -> void:
	_release_token_if_held()
	_set_eye_material(_idle_eye_mat)
	stagger_indicator.visible = false
	left_arm.rotation.x = 0.0
	right_arm.rotation.x = 0.0
	torso_pivot.rotation.x = 0.0
	visual_root.rotation.x = 0.0
	ai_state = AIState.APPROACH
	_set_variant_anim(&"Run" if archetype == Archetype.RUNNER else &"Walk")


func _release_token_if_held() -> void:
	if has_attack_token:
		has_attack_token = false
		if _director != null and _director.has_method("release_attack_token"):
			_director.call("release_attack_token", self)


func _face_towards(world_pt: Vector3, weight: float) -> void:
	var dir := world_pt - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0004:
		return
	var target_yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0.0


func _apply_body_material(mat: Material) -> void:
	for m in _body_meshes:
		if is_instance_valid(m):
			m.material_override = mat


func _set_eye_material(mat: Material) -> void:
	for e in eye_light_meshes:
		if is_instance_valid(e):
			e.material_override = mat


func _on_damaged(_event: DamageEvent, _dmg: float, _rem: float) -> void:
	pass


func _on_staggered(duration: float, knockback: Vector3) -> void:
	_release_token_if_held()
	_set_eye_material(_idle_eye_mat)
	ai_state = AIState.STAGGERED
	_state_timer = duration
	_knockback_vel = knockback
	stagger_indicator.text = "硬直 · 可处决"
	stagger_indicator.modulate = Color(1.0, 0.85, 0.25)
	stagger_indicator.visible = true
	CombatSfxSynth.play("stagger_break", -5.5, randf_range(0.95, 1.08))


func _on_crippled(_duration: float) -> void:
	if ai_state == AIState.APPROACH:
		stagger_indicator.text = "致残减速"
		stagger_indicator.modulate = Color(0.95, 0.55, 0.22)
		stagger_indicator.visible = true


func _on_died(_last_event: DamageEvent) -> void:
	_release_token_if_held()
	_set_eye_material(_idle_eye_mat)
	ai_state = AIState.DEAD
	_state_timer = 1.65
	stagger_indicator.visible = false
	body_collider.disabled = true
	for hb in hurtboxes:
		hb.monitorable = false
	_apply_body_material(_base_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)
	_set_variant_anim(&"Idle")
	died_with_pos.emit(self, global_position, _last_headshot)


func _try_build_rigged_variant() -> bool:
	var keys := NpcVariantFactory.get_prototype_keys()
	var proto_pick: String = keys[_pool_variant_counter % keys.size()]
	_pool_variant_counter += 1
	_variant_head_tilt_sign = 1.0 if (_pool_variant_counter % 2 == 0) else -1.0

	var recipe := NpcVariantFactory.build_random_recipe(7000 + _pool_variant_counter * 37, [proto_pick], true)
	var built := NpcVariantFactory.instantiate_variant(recipe, "zombie_%d" % _pool_variant_counter)
	if not bool(built.get("ok", false)):
		return false

	_using_rigged_variant = true
	_variant_root = built["root"] as Node3D
	# Blender 导出正面朝 +Z，ZombieEnemy 逻辑正面朝 -Z，旋转 180° 对齐
	_variant_root.rotation.y = PI
	visual_root.add_child(_variant_root)

	_variant_skel = built.get("skeleton") as Skeleton3D
	_variant_anim_tree = built.get("anim_tree") as AnimationTree
	_variant_playback = built.get("playback")
	_variant_materials = built.get("materials", [])

	if _variant_skel != null:
		_bone_idx_spine = _variant_skel.find_bone("Spine")
		_bone_idx_chest = _variant_skel.find_bone("Chest")
		_bone_idx_head = _variant_skel.find_bone("Head")
		_bone_idx_uarm_l = _variant_skel.find_bone("UpperArm.L")
		_bone_idx_uarm_r = _variant_skel.find_bone("UpperArm.R")

		# 将发光眼珠挂到 Head 骨骼随头部动作同步摆动
		if _bone_idx_head != -1:
			var ba := BoneAttachment3D.new()
			ba.name = "ZombieEyeAttach"
			ba.bone_name = "Head"
			_variant_skel.add_child(ba)
			for ex in [-0.032, 0.032]:
				var eye := MeshInstance3D.new()
				eye.mesh = _shared_resources["eye_mesh"]
				eye.material_override = _idle_eye_mat
				eye.position = Vector3(ex, 0.025, 0.102)
				eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				ba.add_child(eye)
				eye_light_meshes.append(eye)

	if _variant_anim_tree != null and _variant_anim_tree.has_signal("mixer_applied"):
		_variant_anim_tree.mixer_applied.connect(_apply_zombie_bone_posture)

	return true


func _set_variant_anim(anim_name: StringName) -> void:
	if not _using_rigged_variant or _variant_playback == null:
		return
	if _variant_current_anim == anim_name:
		return
	_variant_current_anim = anim_name
	_variant_playback.travel(anim_name)


func _apply_zombie_bone_posture() -> void:
	if not _using_rigged_variant or _variant_skel == null:
		return
	if ai_state == AIState.POOLED or ai_state == AIState.DEAD:
		return

	var spine_pitch := deg_to_rad(12.0 if archetype == Archetype.SHAMBLER else 16.0)
	var arm_reach_deg := -62.0
	var head_tilt := deg_to_rad(13.0 * _variant_head_tilt_sign)

	match ai_state:
		AIState.WINDUP:
			var prog := clampf(1.0 - _state_timer / maxf(0.05, windup_duration), 0.0, 1.0)
			spine_pitch = lerpf(deg_to_rad(10.0), deg_to_rad(-12.0), prog)
			arm_reach_deg = lerpf(-65.0, -116.0, prog)
		AIState.ATTACK:
			spine_pitch = deg_to_rad(24.0)
			arm_reach_deg = -42.0
		AIState.STAGGERED:
			spine_pitch = deg_to_rad(26.0)
			arm_reach_deg = -18.0
			head_tilt = deg_to_rad(22.0 * _variant_head_tilt_sign)
		AIState.RECOVERY:
			spine_pitch = deg_to_rad(14.0)
			arm_reach_deg = -46.0

	if _bone_idx_spine != -1:
		var r := _variant_skel.get_bone_pose_rotation(_bone_idx_spine)
		_variant_skel.set_bone_pose_rotation(_bone_idx_spine, Quaternion(Vector3.RIGHT, spine_pitch * 0.55) * r)
	if _bone_idx_chest != -1:
		var r := _variant_skel.get_bone_pose_rotation(_bone_idx_chest)
		_variant_skel.set_bone_pose_rotation(_bone_idx_chest, Quaternion(Vector3.RIGHT, spine_pitch * 0.45) * r)
	if _bone_idx_head != -1:
		var r := _variant_skel.get_bone_pose_rotation(_bone_idx_head)
		_variant_skel.set_bone_pose_rotation(_bone_idx_head, Quaternion(Vector3.FORWARD, head_tilt) * r)

	var arm_idx_pair := [[_bone_idx_uarm_l, 1.0], [_bone_idx_uarm_r, -1.0]]
	for pair in arm_idx_pair:
		var arm_idx: int = pair[0]
		var side_sign: float = pair[1]
		if arm_idx == -1:
			continue
		var arm_delta_basis := Basis(Vector3.RIGHT, deg_to_rad(arm_reach_deg)) * Basis(Vector3.BACK, deg_to_rad(14.0 * side_sign))
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, arm_idx, arm_delta_basis)
