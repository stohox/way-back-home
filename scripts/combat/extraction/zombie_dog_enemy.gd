## 撤离突围战专属敌人：感染丧犬（ZombieDogEnemy）
##
## 特点：
## - 低矮迅捷的乡村土犬变异体，程序化四足骨骼挂点（躯干/头部/下颌/四肢/尾巴 + 蓄力红眼）
## - 状态机：APPROACH → TELEGRAPH_CROUCH → POUNCE → RECOVER → DEAD
## - 完整兼容战斗层：CombatLayers.ENEMY_BODY / ENEMY_HURTBOX / DamageEvent / float 伤害双入口
## - 支持 interrupt_pounce() 打断前摇/扑击进入硬直，以及确定性 step_ai(delta) 供集成测试驱动
class_name ZombieDogEnemy
extends CharacterBody3D

signal dog_defeated(dog: ZombieDogEnemy, world_pos: Vector3, was_headshot: bool)
signal dog_pounce_telegraphed(dog: ZombieDogEnemy, telegraph_duration: float)
signal dog_pounce_hit(damage: float)

enum DogState {
	APPROACH,
	TELEGRAPH_CROUCH,
	POUNCE,
	RECOVER,
	DEAD,
}

static var _shared_res: Dictionary = {}

@export var max_hp: float = 65.0
@export var max_poise: float = 26.0
@export var move_speed: float = 7.4
@export var pounce_speed: float = 15.0
@export var telegraph_duration: float = 0.55
@export var pounce_damage: float = 18.0
@export var pounce_range: float = 6.5
@export var pounce_min_range: float = 1.8
@export var pounce_duration: float = 0.34
@export var recover_duration: float = 0.72
@export var attack_reach: float = 1.65
@export var interrupt_poise_threshold: float = 18.0
@export var interrupt_damage_threshold: float = 25.0

var state: DogState = DogState.APPROACH
var current_hp: float = 65.0
var current_poise: float = 26.0

var _target: Node3D = null
var _state_timer: float = 0.0
var _pounce_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _pounce_hit_dealt: bool = false
var _interrupted: bool = false
var _hit_flash_timer: float = 0.0
var _gait_phase: float = 0.0
var _last_headshot: bool = false
var _recent_attack_ids: Dictionary = {}
var _attack_cooldown: float = 0.0

## 程序化四足视觉节点
var visual_root: Node3D = null
var body_pivot: Node3D = null
var head_pivot: Node3D = null
var jaw_pivot: Node3D = null
var tail_pivot: Node3D = null
var leg_pivots: Array[Node3D] = []
var eye_light_meshes: Array[MeshInstance3D] = []
var warning_label: Label3D = null
var body_collider: CollisionShape3D = null
var hurtboxes: Array[Hurtbox3D] = []

var _body_meshes: Array[MeshInstance3D] = []
var _coat_mat: StandardMaterial3D = null
var _flash_mat: StandardMaterial3D = null
var _eye_idle_mat: StandardMaterial3D = null
var _eye_telegraph_mat: StandardMaterial3D = null


func _init() -> void:
	collision_layer = CombatLayers.ENEMY_BODY
	collision_mask = CombatLayers.WORLD | CombatLayers.ENEMY_BODY
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.16


func _ready() -> void:
	_ensure_shared_resources()
	_build_rig()
	current_hp = max_hp
	current_poise = max_poise
	add_to_group("extraction_zombie_dogs")


static func _ensure_shared_resources() -> void:
	if not _shared_res.is_empty():
		return

	var coat := StandardMaterial3D.new()
	coat.albedo_color = Color(0.16, 0.13, 0.12)
	coat.roughness = 0.88
	coat.metallic = 0.04

	var belly := StandardMaterial3D.new()
	belly.albedo_color = Color(0.28, 0.17, 0.15)
	belly.roughness = 0.90

	var sore := StandardMaterial3D.new()
	sore.albedo_color = Color(0.42, 0.11, 0.10)
	sore.roughness = 0.72

	var flash := StandardMaterial3D.new()
	flash.albedo_color = Color(1.0, 0.85, 0.70)
	flash.emission_enabled = true
	flash.emission = Color(1.0, 0.48, 0.30)
	flash.emission_energy_multiplier = 1.8

	var eye_idle := StandardMaterial3D.new()
	eye_idle.albedo_color = Color(0.72, 0.28, 0.18)
	eye_idle.emission_enabled = true
	eye_idle.emission = Color(0.65, 0.22, 0.12)
	eye_idle.emission_energy_multiplier = 1.1

	var eye_telegraph := StandardMaterial3D.new()
	eye_telegraph.albedo_color = Color(1.0, 0.08, 0.05)
	eye_telegraph.emission_enabled = true
	eye_telegraph.emission = Color(1.0, 0.10, 0.06)
	eye_telegraph.emission_energy_multiplier = 5.0

	var torso_m := BoxMesh.new()
	torso_m.size = Vector3(0.30, 0.28, 0.76)

	var chest_m := BoxMesh.new()
	chest_m.size = Vector3(0.34, 0.30, 0.34)

	var neck_m := BoxMesh.new()
	neck_m.size = Vector3(0.20, 0.22, 0.24)

	var skull_m := BoxMesh.new()
	skull_m.size = Vector3(0.22, 0.20, 0.26)

	var snout_m := BoxMesh.new()
	snout_m.size = Vector3(0.13, 0.11, 0.24)

	var jaw_m := BoxMesh.new()
	jaw_m.size = Vector3(0.12, 0.06, 0.22)

	var ear_m := BoxMesh.new()
	ear_m.size = Vector3(0.06, 0.15, 0.09)

	var leg_m := BoxMesh.new()
	leg_m.size = Vector3(0.085, 0.38, 0.095)

	var tail_m := BoxMesh.new()
	tail_m.size = Vector3(0.055, 0.055, 0.36)

	var eye_m := SphereMesh.new()
	eye_m.radius = 0.022
	eye_m.height = 0.044

	_shared_res = {
		"mat_coat": coat,
		"mat_belly": belly,
		"mat_sore": sore,
		"mat_flash": flash,
		"mat_eye_idle": eye_idle,
		"mat_eye_telegraph": eye_telegraph,
		"mesh_torso": torso_m,
		"mesh_chest": chest_m,
		"mesh_neck": neck_m,
		"mesh_skull": skull_m,
		"mesh_snout": snout_m,
		"mesh_jaw": jaw_m,
		"mesh_ear": ear_m,
		"mesh_leg": leg_m,
		"mesh_tail": tail_m,
		"mesh_eye": eye_m,
	}


func configure(stats: Dictionary) -> void:
	max_hp = float(stats.get("hp", max_hp))
	max_poise = float(stats.get("poise", max_poise))
	move_speed = float(stats.get("move_speed", move_speed))
	pounce_speed = float(stats.get("pounce_speed", pounce_speed))
	telegraph_duration = float(stats.get("telegraph", telegraph_duration))
	pounce_damage = float(stats.get("pounce_damage", pounce_damage))
	pounce_range = float(stats.get("pounce_range", pounce_range))
	pounce_min_range = float(stats.get("pounce_min_range", pounce_min_range))
	pounce_duration = float(stats.get("pounce_duration", pounce_duration))
	recover_duration = float(stats.get("recover_duration", recover_duration))
	attack_reach = float(stats.get("attack_reach", attack_reach))
	interrupt_poise_threshold = float(stats.get("interrupt_poise_threshold", interrupt_poise_threshold))
	interrupt_damage_threshold = float(stats.get("interrupt_damage_threshold", interrupt_damage_threshold))
	current_hp = max_hp
	current_poise = max_poise


func set_target(target_node: Node3D) -> void:
	_target = target_node


func _build_rig() -> void:
	if visual_root != null:
		return

	_coat_mat = _shared_res["mat_coat"] as StandardMaterial3D
	_flash_mat = _shared_res["mat_flash"] as StandardMaterial3D
	_eye_idle_mat = _shared_res["mat_eye_idle"] as StandardMaterial3D
	_eye_telegraph_mat = _shared_res["mat_eye_telegraph"] as StandardMaterial3D
	var sore_mat: StandardMaterial3D = _shared_res["mat_sore"] as StandardMaterial3D
	var belly_mat: StandardMaterial3D = _shared_res["mat_belly"] as StandardMaterial3D

	# 1. 低矮物理碰撞盒（脚底 y=0，逻辑正面朝 -Z）
	body_collider = CollisionShape3D.new()
	body_collider.name = "BodyCollider"
	var box_col := BoxShape3D.new()
	box_col.size = Vector3(0.42, 0.62, 0.96)
	body_collider.shape = box_col
	body_collider.position = Vector3(0.0, 0.31, 0.0)
	add_child(body_collider)

	# 2. 程序化四足模型
	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	add_child(visual_root)

	body_pivot = Node3D.new()
	body_pivot.name = "BodyPivot"
	body_pivot.position = Vector3(0.0, 0.44, 0.0)
	visual_root.add_child(body_pivot)

	var torso := MeshInstance3D.new()
	torso.name = "Torso"
	torso.mesh = _shared_res["mesh_torso"] as Mesh
	torso.material_override = _coat_mat
	body_pivot.add_child(torso)
	_body_meshes.append(torso)

	var chest := MeshInstance3D.new()
	chest.name = "Chest"
	chest.mesh = _shared_res["mesh_chest"] as Mesh
	chest.position = Vector3(0.0, -0.01, -0.24)
	chest.material_override = belly_mat
	body_pivot.add_child(chest)
	_body_meshes.append(chest)

	# 背部感染腐斑
	var patch := MeshInstance3D.new()
	patch.name = "InfectedPatch"
	var pm := BoxMesh.new()
	pm.size = Vector3(0.24, 0.05, 0.32)
	patch.mesh = pm
	patch.position = Vector3(0.03, 0.135, 0.06)
	patch.material_override = sore_mat
	body_pivot.add_child(patch)

	# 颈部与头部
	head_pivot = Node3D.new()
	head_pivot.name = "HeadPivot"
	head_pivot.position = Vector3(0.0, 0.10, -0.40)
	body_pivot.add_child(head_pivot)

	var neck := MeshInstance3D.new()
	neck.name = "Neck"
	neck.mesh = _shared_res["mesh_neck"] as Mesh
	neck.position = Vector3(0.0, 0.02, -0.04)
	neck.rotation.x = deg_to_rad(25.0)
	neck.material_override = _coat_mat
	head_pivot.add_child(neck)
	_body_meshes.append(neck)

	var skull := MeshInstance3D.new()
	skull.name = "Skull"
	skull.mesh = _shared_res["mesh_skull"] as Mesh
	skull.position = Vector3(0.0, 0.08, -0.16)
	skull.material_override = _coat_mat
	head_pivot.add_child(skull)
	_body_meshes.append(skull)

	var snout := MeshInstance3D.new()
	snout.name = "Snout"
	snout.mesh = _shared_res["mesh_snout"] as Mesh
	snout.position = Vector3(0.0, 0.05, -0.34)
	snout.material_override = belly_mat
	head_pivot.add_child(snout)
	_body_meshes.append(snout)

	# 下颌（蓄力/扑咬时张开）
	jaw_pivot = Node3D.new()
	jaw_pivot.name = "JawPivot"
	jaw_pivot.position = Vector3(0.0, -0.01, -0.22)
	head_pivot.add_child(jaw_pivot)

	var jaw := MeshInstance3D.new()
	jaw.name = "Jaw"
	jaw.mesh = _shared_res["mesh_jaw"] as Mesh
	jaw.position = Vector3(0.0, 0.0, -0.11)
	jaw.material_override = sore_mat
	jaw_pivot.add_child(jaw)
	_body_meshes.append(jaw)

	# 双耳
	var ear_offsets: Array[float] = [-0.085, 0.085]
	for i: int in range(ear_offsets.size()):
		var ex: float = ear_offsets[i]
		var ear := MeshInstance3D.new()
		ear.name = "Ear_%d" % i
		ear.mesh = _shared_res["mesh_ear"] as Mesh
		ear.position = Vector3(ex, 0.21, -0.12)
		ear.rotation.z = deg_to_rad(-18.0 if ex < 0.0 else 18.0)
		ear.rotation.x = deg_to_rad(-14.0)
		ear.material_override = _coat_mat
		head_pivot.add_child(ear)
		_body_meshes.append(ear)

	# 发光红眼
	var eye_offsets: Array[float] = [-0.068, 0.068]
	for i: int in range(eye_offsets.size()):
		var ex: float = eye_offsets[i]
		var eye := MeshInstance3D.new()
		eye.name = "Eye_%d" % i
		eye.mesh = _shared_res["mesh_eye"] as Mesh
		eye.material_override = _eye_idle_mat
		eye.position = Vector3(ex, 0.11, -0.29)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head_pivot.add_child(eye)
		eye_light_meshes.append(eye)

	# 四肢
	var leg_positions: Array[Vector3] = [
		Vector3(-0.13, -0.06, -0.27),
		Vector3(0.13, -0.06, -0.27),
		Vector3(-0.13, -0.06, 0.28),
		Vector3(0.13, -0.06, 0.28),
	]
	var leg_names: Array[String] = ["LegFL", "LegFR", "LegBL", "LegBR"]
	for i: int in range(leg_positions.size()):
		var lp := Node3D.new()
		lp.name = leg_names[i]
		lp.position = leg_positions[i]
		body_pivot.add_child(lp)

		var lm := MeshInstance3D.new()
		lm.mesh = _shared_res["mesh_leg"] as Mesh
		lm.position = Vector3(0.0, -0.18, 0.0)
		lm.material_override = _coat_mat
		lp.add_child(lm)
		_body_meshes.append(lm)
		leg_pivots.append(lp)

	# 尾巴
	tail_pivot = Node3D.new()
	tail_pivot.name = "TailPivot"
	tail_pivot.position = Vector3(0.0, 0.09, 0.36)
	tail_pivot.rotation.x = deg_to_rad(32.0)
	body_pivot.add_child(tail_pivot)

	var tail := MeshInstance3D.new()
	tail.name = "Tail"
	tail.mesh = _shared_res["mesh_tail"] as Mesh
	tail.position = Vector3(0.0, 0.0, 0.18)
	tail.material_override = _coat_mat
	tail_pivot.add_child(tail)
	_body_meshes.append(tail)

	# 前摇警告标识
	warning_label = Label3D.new()
	warning_label.name = "WarningLabel"
	warning_label.position = Vector3(0.0, 1.08, -0.15)
	warning_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	warning_label.font_size = 48
	warning_label.outline_size = 10
	warning_label.pixel_size = 0.008
	warning_label.modulate = Color(1.0, 0.18, 0.14)
	warning_label.text = "!"
	warning_label.visible = false
	add_child(warning_label)

	# 3. 部位受击盒（兼容 CombatComponent 枪械与近战判定）
	var hb_head := Hurtbox3D.new()
	hb_head.name = "Hurtbox_Head"
	var head_shape := SphereShape3D.new()
	head_shape.radius = 0.22
	hb_head.setup(self, DamageEvent.HitZone.HEAD, head_shape, Vector3(0.0, 0.56, -0.58))
	add_child(hb_head)
	hurtboxes.append(hb_head)

	var hb_torso := Hurtbox3D.new()
	hb_torso.name = "Hurtbox_Torso"
	var torso_shape := BoxShape3D.new()
	torso_shape.size = Vector3(0.46, 0.44, 0.86)
	hb_torso.setup(self, DamageEvent.HitZone.TORSO, torso_shape, Vector3(0.0, 0.44, 0.0))
	add_child(hb_torso)
	hurtboxes.append(hb_torso)


func _physics_process(delta: float) -> void:
	if state == DogState.DEAD:
		_animate_death(delta)
		return
	step_ai(delta)
	if is_inside_tree():
		move_and_slide()


## 可由物理帧或单元测试确定性驱动的单步 AI 更新
func step_ai(delta: float) -> void:
	if state == DogState.DEAD:
		return

	_tick_hit_flash(delta)
	_tick_attack_ids(delta)
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(0.0, _attack_cooldown - delta)

	var has_target: bool = _target != null and is_instance_valid(_target)
	var flat_to_target: Vector3 = Vector3.ZERO
	var dist: float = 9999.0
	if has_target:
		flat_to_target = _target.global_position - global_position
		flat_to_target.y = 0.0
		dist = flat_to_target.length()

	match state:
		DogState.APPROACH:
			_apply_eye_material(_eye_idle_mat)
			if warning_label != null:
				warning_label.visible = false
			if has_target:
				if dist > 0.01:
					var dir: Vector3 = flat_to_target / dist
					_face_dir(dir, delta * 12.0)
					velocity.x = dir.x * move_speed
					velocity.z = dir.z * move_speed
				else:
					velocity.x = 0.0
					velocity.z = 0.0
				_animate_gallop(delta, move_speed)
				if dist <= pounce_range and dist >= pounce_min_range and _attack_cooldown <= 0.0:
					_enter_telegraph(flat_to_target)
				elif dist < pounce_min_range and _attack_cooldown <= 0.0:
					_enter_telegraph(flat_to_target)
			else:
				velocity.x = 0.0
				velocity.z = 0.0
				_animate_idle(delta)

		DogState.TELEGRAPH_CROUCH:
			_state_timer -= delta
			velocity.x = 0.0
			velocity.z = 0.0
			if has_target and dist > 0.01:
				_pounce_dir = flat_to_target / dist
				_face_dir(_pounce_dir, delta * 16.0)
			_animate_telegraph_crouch()
			if _state_timer <= 0.0:
				_enter_pounce()

		DogState.POUNCE:
			_state_timer -= delta
			velocity.x = _pounce_dir.x * pounce_speed
			velocity.z = _pounce_dir.z * pounce_speed
			_animate_pounce()
			if not _pounce_hit_dealt and has_target and dist <= attack_reach:
				_pounce_hit_dealt = true
				dog_pounce_hit.emit(pounce_damage)
				_enter_recover(false)
				return
			if _state_timer <= 0.0:
				_enter_recover(false)

		DogState.RECOVER:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 22.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 22.0 * delta)
			_animate_recover(delta)
			if _state_timer <= 0.0:
				_interrupted = false
				state = DogState.APPROACH
				_attack_cooldown = 0.55

	if is_inside_tree():
		if not is_on_floor():
			velocity.y -= 14.0 * delta
		elif state != DogState.POUNCE:
			velocity.y = 0.0


func _enter_telegraph(flat_to_target: Vector3) -> void:
	state = DogState.TELEGRAPH_CROUCH
	_state_timer = maxf(0.05, telegraph_duration)
	_interrupted = false
	if flat_to_target.length_squared() > 0.0001:
		_pounce_dir = flat_to_target.normalized()
	else:
		var fwd: Vector3 = -global_transform.basis.z
		fwd.y = 0.0
		_pounce_dir = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)
	_apply_eye_material(_eye_telegraph_mat)
	if warning_label != null:
		warning_label.text = "!"
		warning_label.modulate = Color(1.0, 0.16, 0.12)
		warning_label.visible = true
	CombatSfxSynth.play("zombie_telegraph", -5.0, 1.38)
	dog_pounce_telegraphed.emit(self, telegraph_duration)


func _enter_pounce() -> void:
	state = DogState.POUNCE
	_state_timer = maxf(0.05, pounce_duration)
	_pounce_hit_dealt = false
	velocity.x = _pounce_dir.x * pounce_speed
	velocity.z = _pounce_dir.z * pounce_speed
	if is_inside_tree() and is_on_floor():
		velocity.y = 3.2
	_apply_eye_material(_eye_telegraph_mat)
	CombatSfxSynth.play("dodge_whoosh", -4.0, 1.25)


func _enter_recover(from_interrupt: bool) -> void:
	state = DogState.RECOVER
	_interrupted = from_interrupt
	_state_timer = recover_duration * (1.35 if from_interrupt else 1.0)
	_attack_cooldown = 0.90 if from_interrupt else 0.55
	_apply_eye_material(_eye_idle_mat)
	if warning_label != null:
		if from_interrupt:
			warning_label.text = "打断!"
			warning_label.modulate = Color(1.0, 0.86, 0.25)
			warning_label.visible = true
		else:
			warning_label.visible = false


## 打断前摇或扑击，使丧犬陷入短暂硬直
func interrupt_pounce() -> bool:
	if state == DogState.TELEGRAPH_CROUCH or state == DogState.POUNCE:
		velocity.x = 0.0
		velocity.z = 0.0
		_enter_recover(true)
		CombatSfxSynth.play("stagger_break", -5.0, 1.15)
		return true
	return false


## 兼容 DamageEvent 与纯数值伤害双入口
func apply_damage(amount_or_event: Variant) -> Dictionary:
	if is_dead():
		return {
			"applied": false,
			"final_damage": 0.0,
			"broke_poise": false,
			"killed": false,
			"blocked_reason": "dead",
		}

	var dmg: float = 0.0
	var poise_dmg: float = 0.0
	var is_headshot: bool = false
	var attack_id: int = -1
	var is_counter: bool = false

	if amount_or_event is DamageEvent:
		var ev: DamageEvent = amount_or_event as DamageEvent
		attack_id = ev.attack_id
		if attack_id > 0 and _recent_attack_ids.has(attack_id):
			return {
				"applied": false,
				"final_damage": 0.0,
				"broke_poise": false,
				"killed": false,
				"blocked_reason": "duplicate_attack_id",
			}
		if attack_id > 0:
			_recent_attack_ids[attack_id] = 0.55
		dmg = maxf(0.0, ev.get_final_damage())
		poise_dmg = maxf(0.0, ev.poise_damage)
		is_headshot = (ev.zone == DamageEvent.HitZone.HEAD)
		is_counter = ev.is_stagger_counter
	elif amount_or_event is float or amount_or_event is int:
		dmg = maxf(0.0, float(amount_or_event))
		poise_dmg = dmg * 0.5
	else:
		return {
			"applied": false,
			"final_damage": 0.0,
			"broke_poise": false,
			"killed": false,
			"blocked_reason": "invalid_damage_type",
		}

	_last_headshot = is_headshot
	current_hp = maxf(0.0, current_hp - dmg)
	current_poise = maxf(0.0, current_poise - poise_dmg)
	_hit_flash_timer = 0.10
	_apply_body_material(_flash_mat)

	var broke_poise: bool = false
	if current_hp <= 0.0:
		_die()
		return {
			"applied": true,
			"final_damage": dmg,
			"broke_poise": true,
			"killed": true,
			"blocked_reason": "",
		}

	if is_counter or current_poise <= 0.0 or poise_dmg >= interrupt_poise_threshold or dmg >= interrupt_damage_threshold:
		if state == DogState.TELEGRAPH_CROUCH or state == DogState.POUNCE:
			interrupt_pounce()
			broke_poise = true
		elif current_poise <= 0.0:
			_enter_recover(true)
			broke_poise = true
		current_poise = max_poise

	return {
		"applied": true,
		"final_damage": dmg,
		"broke_poise": broke_poise,
		"killed": false,
		"blocked_reason": "",
	}


func _die() -> void:
	state = DogState.DEAD
	current_hp = 0.0
	velocity = Vector3.ZERO
	_apply_eye_material(_eye_idle_mat)
	if warning_label != null:
		warning_label.visible = false
	if body_collider != null:
		body_collider.set_deferred("disabled", true)
	for hb: Hurtbox3D in hurtboxes:
		if is_instance_valid(hb):
			hb.set_deferred("monitorable", false)
	dog_defeated.emit(self, global_position, _last_headshot)


func is_dead() -> bool:
	return state == DogState.DEAD or current_hp <= 0.0


func is_active() -> bool:
	return not is_dead()


func is_winding_up() -> bool:
	return state == DogState.TELEGRAPH_CROUCH


func is_parryable_windup() -> bool:
	return state == DogState.TELEGRAPH_CROUCH


func is_boss() -> bool:
	return false


func is_staggered() -> bool:
	return state == DogState.RECOVER and _interrupted


func _face_dir(dir: Vector3, weight: float) -> void:
	if dir.length_squared() < 0.0001:
		return
	var target_yaw: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _tick_hit_flash(delta: float) -> void:
	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0 and not is_dead():
			_apply_body_material(_coat_mat)


func _tick_attack_ids(delta: float) -> void:
	if _recent_attack_ids.is_empty():
		return
	var expired: Array = []
	for aid: Variant in _recent_attack_ids.keys():
		var left: float = float(_recent_attack_ids[aid]) - delta
		_recent_attack_ids[aid] = left
		if left <= 0.0:
			expired.append(aid)
	for aid: Variant in expired:
		_recent_attack_ids.erase(aid)


func _apply_body_material(mat: Material) -> void:
	if mat == null:
		return
	for m: MeshInstance3D in _body_meshes:
		if is_instance_valid(m):
			m.material_override = mat


func _apply_eye_material(mat: Material) -> void:
	if mat == null:
		return
	for e: MeshInstance3D in eye_light_meshes:
		if is_instance_valid(e):
			e.material_override = mat


func _animate_idle(delta: float) -> void:
	if body_pivot == null:
		return
	body_pivot.position.y = lerpf(body_pivot.position.y, 0.44, minf(1.0, delta * 10.0))
	body_pivot.rotation.x = lerpf(body_pivot.rotation.x, 0.0, minf(1.0, delta * 10.0))
	if jaw_pivot != null:
		jaw_pivot.rotation.x = lerpf(jaw_pivot.rotation.x, deg_to_rad(-6.0), minf(1.0, delta * 10.0))


func _animate_gallop(delta: float, speed: float) -> void:
	if body_pivot == null or leg_pivots.size() < 4:
		return
	_gait_phase += delta * speed * 2.2
	body_pivot.position.y = 0.44 + absf(sin(_gait_phase)) * 0.045
	body_pivot.rotation.x = sin(_gait_phase) * 0.09
	leg_pivots[0].rotation.x = sin(_gait_phase) * 0.65
	leg_pivots[1].rotation.x = sin(_gait_phase + 0.45) * 0.65
	leg_pivots[2].rotation.x = -sin(_gait_phase) * 0.65
	leg_pivots[3].rotation.x = -sin(_gait_phase + 0.45) * 0.65
	if jaw_pivot != null:
		jaw_pivot.rotation.x = deg_to_rad(-12.0)
	if tail_pivot != null:
		tail_pivot.rotation.y = sin(_gait_phase * 1.5) * 0.32


func _animate_telegraph_crouch() -> void:
	if body_pivot == null or leg_pivots.size() < 4:
		return
	body_pivot.position.y = 0.27
	body_pivot.rotation.x = deg_to_rad(14.0)
	leg_pivots[0].rotation.x = deg_to_rad(42.0)
	leg_pivots[1].rotation.x = deg_to_rad(42.0)
	leg_pivots[2].rotation.x = deg_to_rad(-48.0)
	leg_pivots[3].rotation.x = deg_to_rad(-48.0)
	if jaw_pivot != null:
		jaw_pivot.rotation.x = deg_to_rad(-34.0)
	if tail_pivot != null:
		tail_pivot.rotation.x = deg_to_rad(6.0)


func _animate_pounce() -> void:
	if body_pivot == null or leg_pivots.size() < 4:
		return
	body_pivot.position.y = 0.56
	body_pivot.rotation.x = deg_to_rad(-18.0)
	leg_pivots[0].rotation.x = deg_to_rad(-65.0)
	leg_pivots[1].rotation.x = deg_to_rad(-65.0)
	leg_pivots[2].rotation.x = deg_to_rad(68.0)
	leg_pivots[3].rotation.x = deg_to_rad(68.0)
	if jaw_pivot != null:
		jaw_pivot.rotation.x = deg_to_rad(-42.0)


func _animate_recover(delta: float) -> void:
	if body_pivot == null or leg_pivots.size() < 4:
		return
	var target_y: float = 0.36 if _interrupted else 0.42
	body_pivot.position.y = lerpf(body_pivot.position.y, target_y, minf(1.0, delta * 9.0))
	body_pivot.rotation.x = lerpf(body_pivot.rotation.x, deg_to_rad(-8.0 if _interrupted else 0.0), minf(1.0, delta * 9.0))
	for lp: Node3D in leg_pivots:
		lp.rotation.x = lerpf(lp.rotation.x, 0.0, minf(1.0, delta * 10.0))
	if jaw_pivot != null:
		jaw_pivot.rotation.x = lerpf(jaw_pivot.rotation.x, deg_to_rad(-10.0), minf(1.0, delta * 8.0))


func _animate_death(delta: float) -> void:
	if visual_root != null:
		visual_root.rotation.z = lerpf(visual_root.rotation.z, deg_to_rad(88.0), minf(1.0, delta * 8.0))
		visual_root.position.y = lerpf(visual_root.position.y, -0.14, minf(1.0, delta * 8.0))
