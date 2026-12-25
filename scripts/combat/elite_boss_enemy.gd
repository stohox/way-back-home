## 独立生存战斗模式 · 只狼风魂系精英 Boss「张塝杀猪匠 · 铁牛」（EliteBossEnemy）
##
## 视觉与压迫感升级：
## - 精确按 Hand.R 骨骼基轴握持巨型「镇屠血刃」（柄沿拇指侧挺立、血红刃口朝前斩落），二阶段刃口燃起炽红流光
## - 修正眼窝坐标（Head 局部 y=-0.052）杜绝额头漂浮感 + 脚下双层反向旋转暗红符文阵 + 周身余烬煞气粒子光环（零动态光源，保 Iris Xe 60 FPS）
## 只狼对抗感与招式升级（7 招式）：
## - 横扫剁击（! 可弹反/可弹刀 + 巨大猩红刀光）
## - 三连狂剁（只狼打铁连段：前两刀可弹刀打铁，第三刀 ! 可弹反，二阶段延迟 0.85s 变招）
## - 烈焰跳砸（危 + 地面预警环 + 二阶段落地十字裂地冲击）
## - 蛮牛冲撞（危 + 可触发只狼「见切识破」暴削 85 体势 / 撞墙眩晕自损 70 体势）
## - 血刃月牙气斩（中远距离实体猩红剑气波，二阶段双连发，可闪避或右键完美弹刀！）
## - 锁喉擒拿（二阶段危）
## - 屠戮血柱（二阶段终极大招：插刀咆哮，3 处延迟 1.15s 猩红地裂血柱冲天爆发！）
class_name EliteBossEnemy
extends CharacterBody3D

signal boss_stats_changed(hp: float, max_hp: float, posture: float, max_posture: float, phase: int, is_posture_broken: bool)
signal boss_danger_signaled(symbol: String, color: Color, duration: float)
signal boss_phase_shifted(new_phase: int)
signal boss_died(boss: EliteBossEnemy, world_pos: Vector3)
signal boss_attack_hit(boss: EliteBossEnemy, damage: float, knockback_dir: Vector3, knockback_force: float, trauma: float, is_unblockable: bool)
signal boss_slam_visual(world_pos: Vector3, radius: float, color: Color)
signal boss_slash_visual(origin: Vector3, forward: Vector3, is_vertical: bool, is_phase2: bool)
signal boss_blood_wave_requested(boss: EliteBossEnemy, origin: Vector3, direction: Vector3, damage: float, speed: float)
signal boss_pillars_requested(boss: EliteBossEnemy, centers: Array[Vector3], delay: float, radius: float, damage: float)
signal boss_summon_requested(count: int)
signal boss_callout_requested(text: String, color: Color)

const BOSS_DISPLAY_NAME := "张塝杀猪匠 · 铁牛"
const BOSS_SUBTITLE := "田六村残响 · 镇屠凶煞"
const BOSS_CLEAVER_GLB := "res://assets/models/weapons/boss_butcher_cleaver.glb"
const MAX_HP := 720.0
const MAX_POSTURE := 240.0
const POSTURE_REGEN_DELAY := 3.0
const POSTURE_REGEN_P1 := 6.0
const POSTURE_REGEN_P2 := 9.0
const HEADSHOT_MULT_CAP := 1.8
const KNOCKBACK_RESIST := 0.88
const PARRY_BONUS_POSTURE := 45.0
const PARRY_FLINCH_DURATION := 0.75
const MIKIRI_FLINCH_DURATION := 1.25
const POSTURE_BROKEN_DURATION := 2.8
const WALL_STUN_DURATION := 2.2
const WALL_STUN_POSTURE_LOSS := 70.0
const INTRO_DURATION := 1.8
const PHASE_SHIFT_DURATION := 2.0

enum AIState {
	INACTIVE,
	INTRO,
	APPROACH,
	WINDUP,
	ACTIVE,
	COMBO_CHAIN,
	LEAP_AIR,
	CHARGE_RUSH,
	RECOVERY,
	PARRY_FLINCH,
	POSTURE_BROKEN,
	WALL_STUNNED,
	PHASE_SHIFT,
	DEAD,
}

enum MoveId {
	NONE,
	CLEAVE,            # 横扫剁击（可弹反 ! / 可弹刀）
	TRIPLE_CHOP,       # 三连狂剁（可连续弹刀打铁，第三刀 ! 可弹反）
	LEAP_SLAM,         # 烈焰跳砸（危 + 预警圈）
	BULL_CHARGE,       # 蛮牛冲撞（危 + 可见切识破 / 撞墙眩晕）
	CHOKE_GRAB,        # 锁喉擒拿（二阶段危）
	BLOOD_WAVE,        # 血刃月牙气斩（中远距实体剑气，二阶段双连发）
	SLAUGHTER_PILLARS, # 屠戮血柱（二阶段插刀咆哮，3 处延迟血柱爆裂）
}

var ai_state: AIState = AIState.INACTIVE
var current_move: MoveId = MoveId.NONE
var last_move: MoveId = MoveId.NONE
var phase: int = 1
var current_posture: float = MAX_POSTURE

## 内部计时与招式状态
var _state_timer: float = 0.0
var _state_duration: float = 0.5
var _attack_cd_timer: float = 0.8
var _posture_delay_timer: float = 0.0
var _combo_step: int = 0
var _wave_shots_left: int = 0
var _current_move_parryable: bool = false
var _hit_applied_this_step: bool = false
var _glint_fired_this_step: bool = false
var _knockback_vel: Vector3 = Vector3.ZERO
var _hit_flash_timer: float = 0.0
var _walk_phase: float = 0.0
var _aura_spin: float = 0.0
var _frame_counter: int = 0
var _step_cooldown: float = 0.0
var _phase2_triggered: bool = false
var _leap_start_pos: Vector3 = Vector3.ZERO
var _leap_target_pos: Vector3 = Vector3.ZERO
var _charge_dir: Vector3 = Vector3.FORWARD
var _charge_elapsed: float = 0.0
var _charge_hit_player: bool = false

var _director: Node = null
var _target_player: Node3D = null

## 子节点引用
var health: HealthPoiseComponent = null
var nav_agent: NavigationAgent3D = null
var body_collider: CollisionShape3D = null
var visual_root: Node3D = null
var torso_pivot: Node3D = null
var left_arm: Node3D = null
var right_arm: Node3D = null
var eye_light_meshes: Array[MeshInstance3D] = []
var status_indicator: Label3D = null
var deathblow_marker: Label3D = null
var hurtboxes: Array[Hurtbox3D] = []
var _body_meshes: Array[MeshInstance3D] = []
var _leap_ring: MeshInstance3D = null

## 3A Boss 气场组件（Shader Fresnel 暗红轮廓光 + 极细真实余烬火星 + 刀锋弹刀白光 Glint；零廉价脚底圆环）
var _aura_root: Node3D = null
var _aura_particles: GPUParticles3D = null
var _blade_glint: MeshInstance3D = null
var _blade_glint_timer: float = 0.0
var _cleaver_edge_mat: StandardMaterial3D = null

var _base_mat: StandardMaterial3D = null
var _flash_mat: StandardMaterial3D = null
var _eye_idle_mat: StandardMaterial3D = null
var _eye_parry_mat: StandardMaterial3D = null
var _eye_danger_mat: StandardMaterial3D = null

## 派生写实骨骼引用
var _using_rigged_variant: bool = false
var _variant_root: Node3D = null
var _variant_skel: Skeleton3D = null
var _variant_anim_tree: AnimationTree = null
var _variant_playback: Variant = null
var _variant_materials: Array = []
var _variant_current_anim: StringName = &""
var _bone_idx_spine: int = -1
var _bone_idx_chest: int = -1
var _bone_idx_head: int = -1
var _bone_idx_uarm_l: int = -1
var _bone_idx_larm_l: int = -1
var _bone_idx_uarm_r: int = -1
var _bone_idx_larm_r: int = -1


func _init() -> void:
	collision_layer = CombatLayers.ENEMY_BODY
	collision_mask = CombatLayers.WORLD | CombatLayers.ENEMY_BODY
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.18


func _ready() -> void:
	_build_structure()
	deactivate()


func _build_structure() -> void:
	if health != null:
		return

	health = HealthPoiseComponent.new()
	health.name = "BossHealthPoise"
	health.max_hp = MAX_HP
	health.max_poise = MAX_POSTURE
	health.poise_regen_per_sec = 0.0
	add_child(health)
	health.died.connect(_on_died)

	body_collider = CollisionShape3D.new()
	body_collider.name = "BossBodyCollider"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 2.15
	body_collider.shape = cap
	body_collider.position.y = 1.075
	add_child(body_collider)

	nav_agent = NavigationAgent3D.new()
	nav_agent.name = "NavigationAgent3D"
	nav_agent.radius = 0.38
	nav_agent.height = 2.15
	nav_agent.path_desired_distance = 0.65
	nav_agent.target_desired_distance = 1.65
	nav_agent.navigation_layers = CombatLayers.NAV_ERA_2026
	add_child(nav_agent)

	_init_materials()

	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	add_child(visual_root)

	torso_pivot = Node3D.new()
	torso_pivot.name = "TorsoPivot"
	torso_pivot.position = Vector3(0.0, 0.90, 0.0)
	visual_root.add_child(torso_pivot)

	left_arm = Node3D.new()
	left_arm.position = Vector3(-0.42, 0.68, 0.0)
	torso_pivot.add_child(left_arm)

	right_arm = Node3D.new()
	right_arm.position = Vector3(0.42, 0.68, 0.0)
	torso_pivot.add_child(right_arm)

	if not _try_build_rigged_brute():
		_build_fallback_brute_mesh()

	# Boss 专属领域光环（双层暗红/熔金旋转地环 + 余烬煞气粒子，无动态光源保 60 FPS）
	_build_boss_aura()

	# 头顶状态指示器
	status_indicator = Label3D.new()
	status_indicator.position = Vector3(0.0, 2.58, 0.0)
	status_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	status_indicator.font_size = 56
	status_indicator.outline_size = 12
	status_indicator.pixel_size = 0.0085
	status_indicator.visible = false
	add_child(status_indicator)

	# 只狼风胸口猩红「忍杀」纯圆光点（不挂丑陋黑体字）
	deathblow_marker = Label3D.new()
	deathblow_marker.text = "●"
	deathblow_marker.position = Vector3(0.0, 1.38, -0.46)
	deathblow_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	deathblow_marker.no_depth_test = true
	deathblow_marker.font_size = 96
	deathblow_marker.outline_size = 16
	deathblow_marker.outline_modulate = Color(1.0, 0.65, 0.25)
	deathblow_marker.pixel_size = 0.0085
	deathblow_marker.modulate = Color(1.0, 0.10, 0.08)
	deathblow_marker.visible = false
	add_child(deathblow_marker)

	# 刀锋弹刀白光一闪（Glint）：落地前 0.30s 瞬闪提示最佳弹刀时机！
	_blade_glint = MeshInstance3D.new()
	_blade_glint.name = "BossBladeGlint"
	var gm := QuadMesh.new()
	gm.size = Vector2(0.75, 0.75)
	_blade_glint.mesh = gm
	var gtex := _make_glint_star_texture()
	var gmat := StandardMaterial3D.new()
	gmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gmat.no_depth_test = true
	gmat.albedo_texture = gtex
	gmat.albedo_color = Color(1.0, 0.96, 0.80, 1.0)
	gmat.emission_enabled = true
	gmat.emission_texture = gtex
	gmat.emission = Color(1.0, 0.92, 0.62)
	gmat.emission_energy_multiplier = 6.5
	_blade_glint.material_override = gmat
	_blade_glint.position = Vector3(0.35, 1.75, -0.65)
	_blade_glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blade_glint.visible = false
	add_child(_blade_glint)

	# 跳砸地面预警环
	_leap_ring = MeshInstance3D.new()
	_leap_ring.name = "LeapTelegraphRing"
	var tm := TorusMesh.new()
	tm.inner_radius = 3.05
	tm.outer_radius = 3.40
	_leap_ring.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(1.0, 0.36, 0.08, 0.82)
	rmat.emission_enabled = true
	rmat.emission = Color(1.0, 0.32, 0.06)
	rmat.emission_energy_multiplier = 3.8
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_leap_ring.material_override = rmat
	_leap_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leap_ring.top_level = true
	_leap_ring.visible = false
	add_child(_leap_ring)

	# 同步放大 1.25x 的三部位 Hurtbox
	var h_head := Hurtbox3D.new()
	h_head.name = "Hurtbox_Head"
	var s_head := SphereShape3D.new()
	s_head.radius = 0.25
	h_head.setup(self, DamageEvent.HitZone.HEAD, s_head, Vector3(0.0, 1.95, -0.05))
	add_child(h_head)
	hurtboxes.append(h_head)

	var h_torso := Hurtbox3D.new()
	h_torso.name = "Hurtbox_Torso"
	var s_torso := CapsuleShape3D.new()
	s_torso.radius = 0.35
	s_torso.height = 0.88
	h_torso.setup(self, DamageEvent.HitZone.TORSO, s_torso, Vector3(0.0, 1.30, 0.0))
	add_child(h_torso)
	hurtboxes.append(h_torso)

	var h_legs := Hurtbox3D.new()
	h_legs.name = "Hurtbox_Legs"
	var s_legs := CapsuleShape3D.new()
	s_legs.radius = 0.32
	s_legs.height = 0.82
	h_legs.setup(self, DamageEvent.HitZone.LEGS, s_legs, Vector3(0.0, 0.50, 0.0))
	add_child(h_legs)
	hurtboxes.append(h_legs)


func _init_materials() -> void:
	_base_mat = StandardMaterial3D.new()
	_base_mat.albedo_color = Color(0.28, 0.16, 0.15)
	_base_mat.roughness = 0.84

	_flash_mat = StandardMaterial3D.new()
	_flash_mat.albedo_color = Color(1.0, 0.86, 0.72)
	_flash_mat.emission_enabled = true
	_flash_mat.emission = Color(1.0, 0.52, 0.35)
	_flash_mat.emission_energy_multiplier = 1.8

	_eye_idle_mat = StandardMaterial3D.new()
	_eye_idle_mat.albedo_color = Color(0.95, 0.22, 0.10)
	_eye_idle_mat.emission_enabled = true
	_eye_idle_mat.emission = Color(0.95, 0.18, 0.08)
	_eye_idle_mat.emission_energy_multiplier = 2.6

	_eye_parry_mat = StandardMaterial3D.new()
	_eye_parry_mat.albedo_color = Color(1.0, 0.12, 0.10)
	_eye_parry_mat.emission_enabled = true
	_eye_parry_mat.emission = Color(1.0, 0.14, 0.10)
	_eye_parry_mat.emission_energy_multiplier = 5.2

	_eye_danger_mat = StandardMaterial3D.new()
	_eye_danger_mat.albedo_color = Color(1.0, 0.48, 0.05)
	_eye_danger_mat.emission_enabled = true
	_eye_danger_mat.emission = Color(1.0, 0.44, 0.05)
	_eye_danger_mat.emission_energy_multiplier = 5.4

	_cleaver_edge_mat = StandardMaterial3D.new()
	_cleaver_edge_mat.albedo_color = Color(0.92, 0.26, 0.14)
	_cleaver_edge_mat.metallic = 0.78
	_cleaver_edge_mat.roughness = 0.26
	_cleaver_edge_mat.emission_enabled = true
	_cleaver_edge_mat.emission = Color(1.0, 0.22, 0.08)
	_cleaver_edge_mat.emission_energy_multiplier = 1.8


func _build_boss_aura() -> void:
	_aura_root = Node3D.new()
	_aura_root.name = "BossAuraRoot"
	_aura_root.position = Vector3(0.0, 0.10, 0.0)
	add_child(_aura_root)

	# 3A 魂系极细微热火星（米粒尺寸 0.045m，低密度缓慢升腾，零页游圆环/大光球感！）
	_aura_particles = GPUParticles3D.new()
	_aura_particles.name = "BossEmberParticles"
	_aura_particles.position = Vector3(0.0, 0.85, 0.0)
	_aura_particles.amount = 24
	_aura_particles.lifetime = 1.65
	_aura_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pmat.emission_ring_radius = 0.72
	pmat.emission_ring_inner_radius = 0.25
	pmat.emission_ring_height = 1.65
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 30.0
	pmat.initial_velocity_min = 0.35
	pmat.initial_velocity_max = 1.05
	pmat.gravity = Vector3(0.0, 0.18, 0.0)
	pmat.scale_min = 0.45
	pmat.scale_max = 1.0
	pmat.color = Color(1.0, 0.34, 0.10, 0.88)
	_aura_particles.process_material = pmat

	var soft_tex := _make_soft_ember_texture()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	var qmat := StandardMaterial3D.new()
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qmat.albedo_texture = soft_tex
	qmat.albedo_color = Color(1.0, 0.42, 0.14, 0.85)
	qmat.emission_enabled = true
	qmat.emission_texture = soft_tex
	qmat.emission = Color(1.0, 0.32, 0.08)
	qmat.emission_energy_multiplier = 3.2
	quad.material = qmat
	_aura_particles.draw_pass_1 = quad
	_aura_root.add_child(_aura_particles)


static func _make_glint_star_texture() -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half := float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var d := sqrt(dx * dx + dy * dy)
			var core := clampf(pow(maxf(0.0, 1.0 - d * 2.2), 2.5), 0.0, 1.0)
			var h_ray := clampf(1.0 - absf(dy) * 14.0, 0.0, 1.0) * clampf(1.0 - absf(dx), 0.0, 1.0)
			var v_ray := clampf(1.0 - absf(dx) * 14.0, 0.0, 1.0) * clampf(1.0 - absf(dy) * 1.4, 0.0, 1.0)
			var a := clampf(core + (h_ray + v_ray) * 0.72, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.95, 0.78, a))
	return ImageTexture.create_from_image(img)


static func _make_soft_ember_texture() -> ImageTexture:
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half := float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var d := sqrt(dx * dx + dy * dy)
			var a := clampf(pow(maxf(0.0, 1.0 - d), 2.2), 0.0, 1.0)
			var core := clampf(pow(maxf(0.0, 1.0 - d * 1.4), 2.0), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.55 + 0.45 * core, 0.20 + 0.65 * core, a))
	return ImageTexture.create_from_image(img)


func _try_build_rigged_brute() -> bool:
	var recipe := {
		"proto_id": "uncle",
		"upper_tint": Color(0.28, 0.12, 0.11),
		"upper_blend": 0.86,
		"lower_tint": Color(0.14, 0.14, 0.17),
		"lower_blend": 0.84,
		"hair_tint": Color(0.50, 0.48, 0.46),
		"skin_warmth": 0.82,
		"scale": Vector3(1.28, 1.25, 1.28),
		"accessory": "none",
		"infection_amount": 1.0,
		"grime_tint": Color(0.24, 0.09, 0.08),
	}
	var built := NpcVariantFactory.instantiate_variant(recipe, "elite_boss_butcher")
	if not bool(built.get("ok", false)):
		return false

	_using_rigged_variant = true
	_variant_root = built["root"] as Node3D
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
		_bone_idx_larm_l = _variant_skel.find_bone("LowerArm.L")
		_bone_idx_uarm_r = _variant_skel.find_bone("UpperArm.R")
		_bone_idx_larm_r = _variant_skel.find_bone("LowerArm.R")

		# 精确贴合眼窝（Head 骨原点在 y=1.634 发际线处，真实眼窝在其下方 -0.052m！）
		if _bone_idx_head != -1:
			var ba_head := BoneAttachment3D.new()
			ba_head.name = "BossEyeAttach"
			ba_head.bone_name = "Head"
			_variant_skel.add_child(ba_head)
			var eye_m := SphereMesh.new()
			eye_m.radius = 0.011
			eye_m.height = 0.022
			for ex in [-0.034, 0.034]:
				var eye := MeshInstance3D.new()
				eye.mesh = eye_m
				eye.material_override = _eye_idle_mat
				eye.position = Vector3(ex, -0.052, 0.095)
				eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				ba_head.add_child(eye)
				eye_light_meshes.append(eye)

		# 严格按实测 Hand.R 骨骼基轴握持巨型血刃大刀：
		# 刀身沿局部 +Y、刃口朝局部 -Z -> 先绕 Y 180° 使刃口朝 +Z，再绕 X -90°：
		# 刀身沿骨 -Z（拇指侧）挺立、刃口沿骨 +Y 朝正前方斩落！
		if _variant_skel.find_bone("Hand.R") != -1:
			var ba_hand := BoneAttachment3D.new()
			ba_hand.name = "BossCleaverAttach"
			ba_hand.bone_name = "Hand.R"
			_variant_skel.add_child(ba_hand)
			var cleaver := _load_cleaver_glb_or_fallback()
			# 精确收紧至 Hand.R 掌心正中，贴合手指不悬空！
			cleaver.position = Vector3(-0.012, 0.042, -0.014)
			cleaver.basis = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI)
			cleaver.scale = Vector3(0.86, 0.86, 0.86)
			ba_hand.add_child(cleaver)

	if _variant_anim_tree != null and _variant_anim_tree.has_signal("mixer_applied"):
		_variant_anim_tree.mixer_applied.connect(_apply_boss_bone_posture)

	return true


func _build_fallback_brute_mesh() -> void:
	var leg_m := BoxMesh.new()
	leg_m.size = Vector3(0.20, 0.85, 0.20)
	for lx in [-0.20, 0.20]:
		var leg := MeshInstance3D.new()
		leg.mesh = leg_m
		leg.position = Vector3(lx, 0.43, 0.0)
		leg.material_override = _base_mat
		visual_root.add_child(leg)
		_body_meshes.append(leg)

	var torso := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.34
	tm.height = 1.05
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.42, 0.0)
	torso.material_override = _base_mat
	torso_pivot.add_child(torso)
	_body_meshes.append(torso)

	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.21
	head.mesh = hm
	head.position = Vector3(0.0, 1.05, -0.05)
	head.material_override = _base_mat
	torso_pivot.add_child(head)
	_body_meshes.append(head)

	var arm_m := BoxMesh.new()
	arm_m.size = Vector3(0.18, 0.72, 0.18)
	for arm_node in [left_arm, right_arm]:
		var am := MeshInstance3D.new()
		am.mesh = arm_m
		am.position = Vector3(0.0, -0.32, -0.16)
		am.rotation.x = deg_to_rad(52.0)
		am.material_override = _base_mat
		arm_node.add_child(am)
		_body_meshes.append(am)

	var cleaver := _create_butcher_cleaver_mesh()
	cleaver.position = Vector3(0.0, -0.58, -0.42)
	right_arm.add_child(cleaver)


func _load_cleaver_glb_or_fallback() -> Node3D:
	if ResourceLoader.exists(BOSS_CLEAVER_GLB):
		var packed := load(BOSS_CLEAVER_GLB) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				return inst
	return _create_butcher_cleaver_mesh()


## 精细多部件巨型「镇屠血刃」（GLB 未导入时的程序化兜底）
func _create_butcher_cleaver_mesh() -> Node3D:
	var root_n := Node3D.new()
	root_n.name = "ButcherCleaver"

	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = Color(0.24, 0.13, 0.08)
	wrap_mat.roughness = 0.88

	var iron_mat := StandardMaterial3D.new()
	iron_mat.albedo_color = Color(0.22, 0.21, 0.22)
	iron_mat.metallic = 0.84
	iron_mat.roughness = 0.40

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.34, 0.31, 0.30)
	blade_mat.metallic = 0.80
	blade_mat.roughness = 0.36

	# 缠布长握柄 + 尾端铁环配重
	var handle := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 0.024
	hc.bottom_radius = 0.028
	hc.height = 0.38
	handle.mesh = hc
	handle.material_override = wrap_mat
	handle.position = Vector3(0.0, 0.06, 0.0)
	root_n.add_child(handle)

	var pommel := MeshInstance3D.new()
	var pt := TorusMesh.new()
	pt.inner_radius = 0.025
	pt.outer_radius = 0.044
	pommel.mesh = pt
	pommel.material_override = iron_mat
	pommel.position = Vector3(0.0, -0.15, 0.0)
	pommel.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	root_n.add_child(pommel)

	# 重铁护手
	var guard := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.09, 0.036, 0.22)
	guard.mesh = gb
	guard.material_override = iron_mat
	guard.position = Vector3(0.0, 0.24, -0.04)
	root_n.add_child(guard)

	# 厚重铸铁刀背 + 主刀身（上宽下窄呈压迫屠刀轮廓）
	var spine_bar := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(0.036, 0.72, 0.048)
	spine_bar.mesh = sb
	spine_bar.material_override = iron_mat
	spine_bar.position = Vector3(0.0, 0.62, 0.03)
	root_n.add_child(spine_bar)

	var blade_low := MeshInstance3D.new()
	var bl := BoxMesh.new()
	bl.size = Vector3(0.020, 0.38, 0.16)
	blade_low.mesh = bl
	blade_low.material_override = blade_mat
	blade_low.position = Vector3(0.0, 0.46, -0.055)
	root_n.add_child(blade_low)

	var blade_tip := MeshInstance3D.new()
	var bt := BoxMesh.new()
	bt.size = Vector3(0.020, 0.36, 0.22)
	blade_tip.mesh = bt
	blade_tip.material_override = blade_mat
	blade_tip.position = Vector3(0.0, 0.80, -0.085)
	root_n.add_child(blade_tip)

	# 炽红血钢开刃面（二阶段强化流光！）
	var edge := MeshInstance3D.new()
	var eb := BoxMesh.new()
	eb.size = Vector3(0.014, 0.70, 0.044)
	edge.mesh = eb
	edge.material_override = _cleaver_edge_mat
	edge.position = Vector3(0.0, 0.63, -0.195)
	edge.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
	root_n.add_child(edge)

	return root_n


func spawn_boss(spawn_pos: Vector3, director: Node, player: Node3D, nav_layer: int, skip_intro: bool = false) -> void:
	_director = director
	_target_player = player
	phase = 1
	_phase2_triggered = false
	current_move = MoveId.NONE
	last_move = MoveId.NONE
	_combo_step = 0
	_wave_shots_left = 0
	_current_move_parryable = false
	_hit_applied_this_step = false
	_knockback_vel = Vector3.ZERO
	_hit_flash_timer = 0.0
	_posture_delay_timer = 0.0
	_attack_cd_timer = 0.55

	health.max_hp = MAX_HP
	health.max_poise = MAX_POSTURE
	health.reset_full()
	current_posture = MAX_POSTURE

	global_position = spawn_pos
	velocity = Vector3.ZERO
	nav_agent.navigation_layers = nav_layer
	body_collider.disabled = false
	for hb in hurtboxes:
		hb.monitorable = true

	_apply_body_material(_base_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)
	_set_eye_material(_eye_idle_mat)
	_sync_aura_for_phase(1)
	visual_root.rotation = Vector3.ZERO
	torso_pivot.rotation = Vector3.ZERO
	left_arm.rotation = Vector3.ZERO
	right_arm.rotation = Vector3.ZERO
	status_indicator.visible = false
	deathblow_marker.visible = false
	_leap_ring.visible = false
	if _aura_root != null:
		_aura_root.visible = true
	if _aura_particles != null:
		_aura_particles.emitting = true
	visible = true

	if _target_player != null and is_instance_valid(_target_player):
		_face_towards(_target_player.global_position, 1.0)

	if _variant_anim_tree != null:
		_variant_anim_tree.active = true
		_set_variant_anim(&"Idle")

	if skip_intro:
		ai_state = AIState.APPROACH
		_state_timer = 0.0
		_set_variant_anim(&"Walk")
	else:
		ai_state = AIState.INTRO
		_state_timer = INTRO_DURATION
		_state_duration = INTRO_DURATION
		CombatSfxSynth.play("boss_roar", -2.5, 0.92)
		boss_slam_visual.emit(global_position + Vector3(0.0, 0.25, 0.0), 4.5, Color(0.95, 0.16, 0.10))
		boss_callout_requested.emit("【精英头目】%s 登场！（持斧右键可格挡/弹刀！）" % BOSS_DISPLAY_NAME, Color(1.0, 0.36, 0.24))

	set_physics_process(true)
	_emit_stats()


func deactivate() -> void:
	ai_state = AIState.INACTIVE
	current_move = MoveId.NONE
	_current_move_parryable = false
	visible = false
	velocity = Vector3.ZERO
	if _leap_ring != null:
		_leap_ring.visible = false
	if status_indicator != null:
		status_indicator.visible = false
	if deathblow_marker != null:
		deathblow_marker.visible = false
	if _aura_root != null:
		_aura_root.visible = false
	if _aura_particles != null:
		_aura_particles.emitting = false
	if _variant_anim_tree != null:
		_variant_anim_tree.active = false
	if body_collider != null:
		body_collider.disabled = true
	for hb in hurtboxes:
		hb.monitorable = false
	set_physics_process(false)
	if is_inside_tree():
		global_position = Vector3(0.0, -45.0, 0.0)
	else:
		position = Vector3(0.0, -45.0, 0.0)


func _sync_aura_for_phase(p: int) -> void:
	# 3A Fresnel 边缘暗红轮廓光（一阶段暗沉煞气 0.85，二阶段炽红燃起 1.65）
	if p >= 2:
		NpcVariantFactory.set_boss_aura(_variant_materials, 1.65, Color(1.0, 0.20, 0.06))
	else:
		NpcVariantFactory.set_boss_aura(_variant_materials, 0.85, Color(0.78, 0.12, 0.08))
	if _cleaver_edge_mat != null:
		_cleaver_edge_mat.emission_energy_multiplier = 4.5 if p >= 2 else 1.8


func is_boss() -> bool:
	return true


func is_active() -> bool:
	return ai_state != AIState.INACTIVE and ai_state != AIState.DEAD


func is_winding_up() -> bool:
	return ai_state == AIState.WINDUP


func is_parryable_windup() -> bool:
	return ai_state == AIState.WINDUP and _current_move_parryable


## 只狼「见切 / 识破（Mikiri）」窗口：冲撞冲刺期迎面闪避可踩断暴削 85 体势！
func is_mikiri_counterable() -> bool:
	return ai_state == AIState.CHARGE_RUSH and current_move == MoveId.BULL_CHARGE


func is_staggered() -> bool:
	return ai_state == AIState.POSTURE_BROKEN or ai_state == AIState.WALL_STUNNED


func is_busy_attacking() -> bool:
	return ai_state in [
		AIState.INTRO,
		AIState.WINDUP,
		AIState.ACTIVE,
		AIState.COMBO_CHAIN,
		AIState.LEAP_AIR,
		AIState.CHARGE_RUSH,
		AIState.PHASE_SHIFT,
	]


func set_nav_era_layer(nav_layer: int) -> void:
	if nav_agent != null:
		nav_agent.navigation_layers = nav_layer


func ensure_not_stuck_in_world() -> bool:
	if not is_active() or not is_inside_tree():
		return true
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 2.05
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = CombatLayers.WORLD
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.transform = Transform3D.IDENTITY.translated(global_position + Vector3(0.0, 1.05, 0.0))
	if space.intersect_shape(q, 8).is_empty():
		return true
	for dist in [1.1, 2.2, 3.4, 4.6]:
		for k in range(8):
			var ang := float(k) * PI * 0.25
			var cand := global_position + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
			q.transform = Transform3D.IDENTITY.translated(cand + Vector3(0.0, 1.05, 0.0))
			if space.intersect_shape(q, 8).is_empty():
				global_position = cand
				return true
	return false


func apply_damage(event: DamageEvent) -> Dictionary:
	if not is_active() or event == null:
		return {"applied": false, "blocked_reason": "inactive"}
	if ai_state == AIState.INTRO or ai_state == AIState.PHASE_SHIFT:
		return {"applied": false, "blocked_reason": "boss_invulnerable"}

	var filtered := DamageEvent.new()
	filtered.base_damage = event.base_damage
	filtered.zone = event.zone
	filtered.zone_multiplier = minf(event.zone_multiplier, HEADSHOT_MULT_CAP) if event.zone == DamageEvent.HitZone.HEAD else event.zone_multiplier
	filtered.poise_damage = 0.0
	filtered.knockback_impulse = event.knockback_impulse * (1.0 - KNOCKBACK_RESIST)
	filtered.hitstop_duration = event.hitstop_duration
	filtered.causes_cripple = event.causes_cripple
	filtered.cripple_duration = event.cripple_duration * 0.5
	filtered.is_finisher = event.is_finisher and is_staggered()
	filtered.is_stagger_counter = false
	filtered.hit_position = event.hit_position
	filtered.hit_normal = event.hit_normal
	filtered.source = event.source
	filtered.attack_id = event.attack_id

	var res := health.apply_damage(filtered)
	if not res.get("applied", false):
		return res

	_hit_flash_timer = 0.09
	_apply_body_material(_flash_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 1.0)
	if filtered.knockback_impulse.length() > 0.01:
		_knockback_vel += filtered.knockback_impulse

	if res.get("killed", false):
		_emit_stats()
		return res

	if filtered.is_finisher:
		_consume_stagger_by_finisher()
	else:
		if event.poise_damage > 0.0 and not is_staggered():
			var broke := _damage_posture(event.poise_damage)
			res["broke_poise"] = broke

	if not _phase2_triggered and health.current_hp <= health.max_hp * 0.5:
		_enter_phase_two()

	_emit_stats()
	return res


## 只狼完美弹刀反震（玩家右键架刀 240ms 完美弹刀命中时调用）
func apply_deflect_recoil(posture_loss: float, _attacker: Node) -> Dictionary:
	if not is_active():
		return {"applied": false}
	_hit_flash_timer = 0.10
	health.apply_hitstop(0.060)
	var broke := _damage_posture(posture_loss)
	# 横扫斩或三连最后一刀被完美弹刀时，震退进入短踉跄；三连前两刀则允许继续连招打铁（叮-叮-铛！）
	if not broke and (current_move == MoveId.CLEAVE or (current_move == MoveId.TRIPLE_CHOP and _combo_step >= 2)):
		_clear_attack_visuals()
		current_move = MoveId.NONE
		_combo_step = 0
		ai_state = AIState.PARRY_FLINCH
		_state_timer = PARRY_FLINCH_DURATION
		_state_duration = PARRY_FLINCH_DURATION
		status_indicator.text = "弹刀破势"
		status_indicator.modulate = Color(1.0, 0.90, 0.30)
		status_indicator.visible = true
	_emit_stats()
	return {"applied": true, "broke_poise": broke}


## 只狼「见切 / 识破（Mikiri）」冲撞反制
func apply_mikiri_counter(posture_loss: float, attacker: Node) -> Dictionary:
	if not is_active() or not is_mikiri_counterable():
		return {"countered": false}
	_clear_attack_visuals()
	current_move = MoveId.NONE
	_combo_step = 0
	velocity = Vector3.ZERO
	CombatSfxSynth.play("boss_parried", -1.5, 0.88)
	boss_slam_visual.emit(global_position + Vector3(0.0, 0.6, 0.0), 3.0, Color(1.0, 0.86, 0.22))
	var dmg_ev := DamageEvent.new()
	dmg_ev.base_damage = 24.0
	dmg_ev.poise_damage = 0.0
	dmg_ev.hitstop_duration = 0.075
	dmg_ev.source = attacker
	var res := health.apply_damage(dmg_ev)
	var broke := false
	if not res.get("killed", false):
		broke = _damage_posture(posture_loss)
		if not broke:
			ai_state = AIState.PARRY_FLINCH
			_state_timer = MIKIRI_FLINCH_DURATION
			_state_duration = MIKIRI_FLINCH_DURATION
			status_indicator.text = "识破踉跄"
			status_indicator.modulate = Color(1.0, 0.88, 0.24)
			status_indicator.visible = true
		if not _phase2_triggered and health.current_hp <= health.max_hp * 0.5:
			_enter_phase_two()
	_emit_stats()
	return {"countered": true, "broke_poise": broke}


func apply_parry_shove(event: DamageEvent) -> Dictionary:
	if not is_active():
		return {"applied": false, "parried": false}
	if not is_parryable_windup():
		var chip := DamageEvent.new()
		chip.base_damage = 4.0
		chip.poise_damage = 6.0
		chip.attack_id = event.attack_id if event != null else 0
		chip.source = event.source if event != null else null
		var chip_res := apply_damage(chip)
		chip_res["parried"] = false
		return chip_res

	var dmg_ev := DamageEvent.new()
	dmg_ev.base_damage = event.base_damage if event != null else 10.0
	dmg_ev.poise_damage = 0.0
	dmg_ev.hitstop_duration = event.hitstop_duration if event != null else 0.055
	dmg_ev.attack_id = event.attack_id if event != null else 0
	dmg_ev.source = event.source if event != null else null

	var res := health.apply_damage(dmg_ev)
	_hit_flash_timer = 0.12
	_apply_body_material(_flash_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 1.0)
	_clear_attack_visuals()
	_current_move_parryable = false
	current_move = MoveId.NONE
	_combo_step = 0

	CombatSfxSynth.play("boss_parried", -2.5, randf_range(0.96, 1.05))
	var broke := false
	if not res.get("killed", false):
		broke = _damage_posture(PARRY_BONUS_POSTURE)
		if not broke:
			ai_state = AIState.PARRY_FLINCH
			_state_timer = PARRY_FLINCH_DURATION
			_state_duration = PARRY_FLINCH_DURATION
			status_indicator.text = "弹反踉跄"
			status_indicator.modulate = Color(0.45, 0.96, 1.0)
			status_indicator.visible = true
		if not _phase2_triggered and health.current_hp <= health.max_hp * 0.5:
			_enter_phase_two()

	res["parried"] = true
	res["broke_poise"] = broke
	_emit_stats()
	return res


func apply_chrono_shockwave(event: DamageEvent) -> Dictionary:
	if not is_active() or event == null:
		return {"applied": false}
	var ev := DamageEvent.new()
	ev.base_damage = event.base_damage * 0.65
	ev.poise_damage = event.poise_damage * 0.50
	ev.knockback_impulse = event.knockback_impulse
	ev.hitstop_duration = 0.03
	ev.is_stagger_counter = false
	ev.attack_id = event.attack_id
	ev.source = event.source
	return apply_damage(ev)


func force_start_move(move: MoveId) -> void:
	if not is_active():
		return
	_start_move(move)


func _damage_posture(amount: float) -> bool:
	if amount <= 0.0 or is_staggered():
		return false
	current_posture = maxf(0.0, current_posture - amount)
	_posture_delay_timer = POSTURE_REGEN_DELAY
	if current_posture <= 0.0:
		_enter_posture_broken()
		return true
	return false


func _enter_posture_broken() -> void:
	_clear_attack_visuals()
	_current_move_parryable = false
	current_move = MoveId.NONE
	_combo_step = 0
	ai_state = AIState.POSTURE_BROKEN
	_state_timer = POSTURE_BROKEN_DURATION
	_state_duration = POSTURE_BROKEN_DURATION
	status_indicator.text = "体势崩溃 · 忍杀处决!"
	status_indicator.modulate = Color(1.0, 0.86, 0.22)
	status_indicator.visible = true
	deathblow_marker.visible = true
	CombatSfxSynth.play("stagger_break", -2.0, 0.78)
	boss_callout_requested.emit("★ Boss 体势崩溃！快贴身按左键 / [E] 忍杀处决！", Color(1.0, 0.88, 0.24))
	_emit_stats()


func _enter_wall_stunned() -> void:
	_clear_attack_visuals()
	_current_move_parryable = false
	current_move = MoveId.NONE
	_combo_step = 0
	current_posture = maxf(0.0, current_posture - WALL_STUN_POSTURE_LOSS)
	_posture_delay_timer = POSTURE_REGEN_DELAY
	ai_state = AIState.WALL_STUNNED
	_state_timer = WALL_STUN_DURATION
	_state_duration = WALL_STUN_DURATION
	velocity = Vector3.ZERO
	status_indicator.text = "撞墙眩晕 · 忍杀处决!"
	status_indicator.modulate = Color(1.0, 0.86, 0.22)
	status_indicator.visible = true
	deathblow_marker.visible = true
	CombatSfxSynth.play("boss_wall_stun", -2.0, 1.0)
	boss_slam_visual.emit(global_position + Vector3(0.0, 0.9, 0.0), 2.4, Color(1.0, 0.72, 0.25))
	boss_callout_requested.emit("冲撞撞墙眩晕！自损 70 体势 · 快贴身处决！", Color(1.0, 0.84, 0.28))
	_emit_stats()


func _consume_stagger_by_finisher() -> void:
	current_posture = MAX_POSTURE
	_posture_delay_timer = 1.2
	status_indicator.visible = false
	deathblow_marker.visible = false
	ai_state = AIState.RECOVERY
	_state_timer = 0.65
	_state_duration = 0.65
	_attack_cd_timer = 0.85 if phase == 1 else 0.55
	_emit_stats()


func _enter_phase_two() -> void:
	_phase2_triggered = true
	phase = 2
	_clear_attack_visuals()
	_current_move_parryable = false
	current_move = MoveId.NONE
	_combo_step = 0
	ai_state = AIState.PHASE_SHIFT
	_state_timer = PHASE_SHIFT_DURATION
	_state_duration = PHASE_SHIFT_DURATION
	velocity = Vector3.ZERO
	_set_eye_material(_eye_danger_mat)
	_sync_aura_for_phase(2)
	status_indicator.text = "狂暴二阶段 · 血刃燃起!"
	status_indicator.modulate = Color(1.0, 0.24, 0.14)
	status_indicator.visible = true
	CombatSfxSynth.play("boss_roar", -1.5, 0.78)
	boss_slam_visual.emit(global_position + Vector3(0.0, 0.8, 0.0), 5.6, Color(1.0, 0.22, 0.10))
	boss_callout_requested.emit("铁牛血刃燃烧！二阶段解锁【屠戮血柱】与【双发血刃】！", Color(1.0, 0.30, 0.18))
	if _target_player != null and is_instance_valid(_target_player):
		var diff := _target_player.global_position - global_position
		diff.y = 0.0
		if diff.length() <= 4.2:
			var push_dir := diff.normalized() if diff.length() > 0.05 else -global_transform.basis.z
			boss_attack_hit.emit(self, 8.0, push_dir, 9.5, 0.55, true)
	boss_phase_shifted.emit(2)
	boss_summon_requested.emit(3)
	_emit_stats()


func _physics_process(delta: float) -> void:
	if ai_state == AIState.INACTIVE:
		return
	var time_scale := 1.0
	if _director != null and _director.has_method("get_enemy_time_scale"):
		time_scale = float(_director.call("get_enemy_time_scale"))
	delta *= time_scale

	_frame_counter += 1
	_step_cooldown = maxf(0.0, _step_cooldown - delta)

	# 刀锋弹刀白光一闪衰减
	if _blade_glint_timer > 0.0 and _blade_glint != null:
		_blade_glint_timer -= delta
		if _blade_glint_timer <= 0.0:
			_blade_glint.visible = false
		else:
			var sc := lerpf(1.45, 0.4, 1.0 - _blade_glint_timer / 0.22)
			_blade_glint.scale = Vector3(sc, sc, sc)

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0 and ai_state != AIState.DEAD:
			_apply_body_material(_base_mat)
			NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)

	if ai_state == AIState.DEAD:
		_state_timer -= delta
		_set_variant_anim(&"Idle")
		visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-88.0), minf(1.0, delta * 6.5))
		return

	health.tick(delta)
	if health.is_in_hitstop():
		return

	if _posture_delay_timer > 0.0:
		_posture_delay_timer = maxf(0.0, _posture_delay_timer - delta)
	elif current_posture < MAX_POSTURE and not is_staggered():
		var regen := POSTURE_REGEN_P2 if phase >= 2 else POSTURE_REGEN_P1
		current_posture = minf(MAX_POSTURE, current_posture + regen * delta)
		if _frame_counter % 6 == 0:
			_emit_stats()

	_attack_cd_timer = maxf(0.0, _attack_cd_timer - delta)
	_knockback_vel = _knockback_vel.move_toward(Vector3.ZERO, 18.0 * delta)

	var target_valid := _target_player != null and is_instance_valid(_target_player)
	var player_phased := false
	if _director != null and _director.has_method("is_player_phased"):
		player_phased = bool(_director.call("is_player_phased"))

	match ai_state:
		AIState.INTRO:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			if target_valid:
				_face_towards(_target_player.global_position, delta * 6.0)
			velocity = Vector3(0.0, velocity.y, 0.0)
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				ai_state = AIState.APPROACH
				_set_variant_anim(&"Walk")

		AIState.PHASE_SHIFT:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			if target_valid:
				_face_towards(_target_player.global_position, delta * 5.0)
			velocity = Vector3(0.0, velocity.y, 0.0)
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				status_indicator.visible = false
				ai_state = AIState.APPROACH
				_attack_cd_timer = 0.45
				_set_variant_anim(&"Run")

		AIState.POSTURE_BROKEN, AIState.WALL_STUNNED:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-24.0), minf(1.0, delta * 10.0))
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				current_posture = MAX_POSTURE
				status_indicator.visible = false
				deathblow_marker.visible = false
				visual_root.rotation.x = 0.0
				ai_state = AIState.APPROACH
				_attack_cd_timer = 0.65 if phase == 1 else 0.42
				_emit_stats()

		AIState.PARRY_FLINCH:
			_state_timer -= delta
			_set_variant_anim(&"Idle")
			visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-14.0), minf(1.0, delta * 12.0))
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				status_indicator.visible = false
				visual_root.rotation.x = 0.0
				ai_state = AIState.APPROACH
				_attack_cd_timer = 0.55 if phase == 1 else 0.35

		AIState.APPROACH:
			_tick_approach(delta, target_valid, player_phased)

		AIState.WINDUP:
			_tick_windup(delta, target_valid, player_phased)

		AIState.ACTIVE:
			_tick_active(delta)

		AIState.COMBO_CHAIN:
			_tick_combo_chain(delta, target_valid, player_phased)

		AIState.LEAP_AIR:
			_tick_leap_air(delta)

		AIState.CHARGE_RUSH:
			_tick_charge_rush(delta, target_valid, player_phased)

		AIState.RECOVERY:
			_state_timer -= delta
			visual_root.rotation.x = lerpf(visual_root.rotation.x, 0.0, minf(1.0, delta * 9.0))
			torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, 0.0, minf(1.0, delta * 9.0))
			velocity.x = _knockback_vel.x
			velocity.z = _knockback_vel.z
			_apply_gravity(delta)
			move_and_slide()
			if _state_timer <= 0.0:
				ai_state = AIState.APPROACH
				_set_variant_anim(&"Run" if phase >= 2 else &"Walk")


func _tick_approach(delta: float, target_valid: bool, player_phased: bool) -> void:
	if not target_valid:
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_gravity(delta)
		move_and_slide()
		return

	var to_player := _target_player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	var base_spd := (3.2 if phase >= 2 else 2.5) * (0.75 if health.is_crippled() else 1.0)

	if player_phased:
		if phase == 1:
			var wander := Vector3(sin(float(_frame_counter) * 0.025), 0.0, cos(float(_frame_counter) * 0.025)).normalized()
			velocity.x = wander.x * (base_spd * 0.35) + _knockback_vel.x
			velocity.z = wander.z * (base_spd * 0.35) + _knockback_vel.z
		else:
			var stalk_dir := to_player.normalized() if dist > 1.8 else Vector3.ZERO
			velocity.x = stalk_dir.x * (base_spd * 0.55) + _knockback_vel.x
			velocity.z = stalk_dir.z * (base_spd * 0.55) + _knockback_vel.z
			if dist > 0.2:
				_face_towards(_target_player.global_position, delta * 4.5)
		_apply_gravity(delta)
		move_and_slide()
		_set_variant_anim(&"Walk")
		return

	if _attack_cd_timer <= 0.0:
		var picked := _choose_move(dist)
		if picked != MoveId.NONE:
			_start_move(picked)
			return

	if _frame_counter % 8 == 0:
		nav_agent.target_position = _target_player.global_position

	var desired_dir := Vector3.ZERO
	if not nav_agent.is_navigation_finished():
		var next_pt := nav_agent.get_next_path_position()
		var d := next_pt - global_position
		d.y = 0.0
		if d.length() > 0.08:
			desired_dir = d.normalized()
	elif dist > 1.6:
		desired_dir = to_player.normalized()

	velocity.x = desired_dir.x * base_spd + _knockback_vel.x
	velocity.z = desired_dir.z * base_spd + _knockback_vel.z
	_apply_gravity(delta)
	move_and_slide()

	if is_on_wall() and is_on_floor() and _step_cooldown <= 0.0 and desired_dir.length() > 0.1:
		_try_ray_step_assist(desired_dir)

	if desired_dir.length() > 0.1:
		_face_towards(global_position + desired_dir, delta * 6.5)

	_walk_phase += delta * (base_spd * 2.4)
	visual_root.rotation.z = sin(_walk_phase) * 0.055
	visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(-4.0), minf(1.0, delta * 6.0))
	_set_variant_anim(&"Run" if (phase >= 2 and not health.is_crippled()) else &"Walk")


func _choose_move(dist: float) -> MoveId:
	var candidates: Array[Dictionary] = []
	if dist <= 2.9:
		candidates.append({"move": MoveId.CLEAVE, "weight": 32.0})
	if dist <= 2.6:
		candidates.append({"move": MoveId.TRIPLE_CHOP, "weight": 36.0})
	if phase >= 2 and dist <= 2.3:
		candidates.append({"move": MoveId.CHOKE_GRAB, "weight": 22.0})
	if dist >= 2.2 and dist <= 7.5:
		candidates.append({"move": MoveId.LEAP_SLAM, "weight": 26.0})
	if dist >= 4.2 and dist <= 18.0:
		candidates.append({"move": MoveId.BLOOD_WAVE, "weight": 34.0})
	if dist >= 5.5 and dist <= 22.0:
		candidates.append({"move": MoveId.BULL_CHARGE, "weight": 28.0})
	if phase >= 2 and dist >= 3.0 and dist <= 16.0:
		candidates.append({"move": MoveId.SLAUGHTER_PILLARS, "weight": 28.0})

	if candidates.is_empty():
		return MoveId.NONE

	var total_w := 0.0
	for c in candidates:
		if int(c["move"]) == last_move:
			c["weight"] = float(c["weight"]) * 0.35
		total_w += float(c["weight"])

	var roll := randf() * total_w
	var acc := 0.0
	for c in candidates:
		acc += float(c["weight"])
		if roll <= acc:
			return int(c["move"]) as MoveId
	return int(candidates[0]["move"]) as MoveId


func _start_move(move: MoveId) -> void:
	current_move = move
	last_move = move
	_combo_step = 0
	_wave_shots_left = 2 if (move == MoveId.BLOOD_WAVE and phase >= 2) else 1
	_hit_applied_this_step = false
	_charge_hit_player = false
	_charge_elapsed = 0.0

	var spd_mul := 0.85 if phase >= 2 else 1.0
	var windup := 0.72
	_current_move_parryable = false

	match move:
		MoveId.CLEAVE:
			windup = 0.82 * spd_mul
			_current_move_parryable = true
		MoveId.TRIPLE_CHOP:
			windup = 0.62 * spd_mul
			_current_move_parryable = false
		MoveId.LEAP_SLAM:
			windup = 0.58 * spd_mul
			_current_move_parryable = false
			if _target_player != null and is_instance_valid(_target_player):
				_leap_target_pos = _target_player.global_position
				_leap_target_pos.y = global_position.y
			else:
				_leap_target_pos = global_position - global_transform.basis.z * 4.5
			_leap_ring.global_position = _leap_target_pos + Vector3(0.0, 0.08, 0.0)
			_leap_ring.visible = true
		MoveId.BULL_CHARGE:
			windup = 0.96 * spd_mul
			_current_move_parryable = false
		MoveId.CHOKE_GRAB:
			windup = 0.68 * spd_mul
			_current_move_parryable = false
		MoveId.BLOOD_WAVE:
			windup = 0.74 * spd_mul
			_current_move_parryable = true
		MoveId.SLAUGHTER_PILLARS:
			windup = 0.85 * spd_mul
			_current_move_parryable = false

	_enter_windup_phase(windup, _current_move_parryable)


func _enter_windup_phase(duration: float, parryable: bool) -> void:
	ai_state = AIState.WINDUP
	_state_timer = duration
	_state_duration = maxf(0.05, duration)
	_current_move_parryable = parryable
	_hit_applied_this_step = false
	_glint_fired_this_step = false

	# 3A 洁净画面：不再在 Boss 头顶挂丑陋文字标签，统一由刀锋白光 Glint + 书法 HUD「危」提示！
	status_indicator.visible = false
	if parryable:
		_set_eye_material(_eye_parry_mat)
		CombatSfxSynth.play("zombie_telegraph", -3.5, 0.76)
		boss_danger_signaled.emit("破", Color(1.0, 0.86, 0.34), duration)
	elif current_move == MoveId.TRIPLE_CHOP:
		_set_eye_material(_eye_parry_mat)
		CombatSfxSynth.play("zombie_telegraph", -5.0, 0.92)
	else:
		_set_eye_material(_eye_danger_mat)
		CombatSfxSynth.play("boss_danger", -3.0, 1.0)
		boss_danger_signaled.emit("危", Color(0.95, 0.16, 0.10), duration)


func _tick_windup(delta: float, target_valid: bool, player_phased: bool) -> void:
	_state_timer -= delta
	_set_variant_anim(&"Idle")

	# 刀锋落前 0.30s 触发清晰白金闪光（Glint），直观提示只狼弹刀时机！
	if not _glint_fired_this_step and _state_timer <= 0.30:
		if _current_move_parryable or current_move == MoveId.TRIPLE_CHOP:
			_glint_fired_this_step = true
			if _blade_glint != null:
				_blade_glint.visible = true
				_blade_glint_timer = 0.22
			CombatSfxSynth.play("pickup_ammo", -8.0, 1.75)

	if target_valid and not player_phased:
		# 前 55% 追踪朝向，后 45% 锁定方向——真正奖励玩家侧翻绕背！
		if _state_timer > _state_duration * 0.45:
			_face_towards(_target_player.global_position, delta * 7.5)
			if current_move == MoveId.LEAP_SLAM:
				_leap_target_pos = _leap_target_pos.lerp(Vector3(_target_player.global_position.x, global_position.y, _target_player.global_position.z), minf(1.0, delta * 4.5))
				_leap_ring.global_position = _leap_target_pos + Vector3(0.0, 0.08, 0.0)

	velocity.x = _knockback_vel.x
	velocity.z = _knockback_vel.z
	_apply_gravity(delta)
	move_and_slide()

	if player_phased and phase == 1:
		_clear_attack_visuals()
		_current_move_parryable = false
		ai_state = AIState.APPROACH
		return

	if _state_timer <= 0.0:
		_launch_current_move()


func _launch_current_move() -> void:
	_current_move_parryable = false
	status_indicator.visible = false
	_set_eye_material(_eye_idle_mat if phase == 1 else _eye_danger_mat)

	match current_move:
		MoveId.LEAP_SLAM:
			_leap_start_pos = global_position
			var to_t := _leap_target_pos - _leap_start_pos
			to_t.y = 0.0
			if to_t.length() > 7.8:
				_leap_target_pos = _leap_start_pos + to_t.normalized() * 7.8
			_leap_ring.global_position = _leap_target_pos + Vector3(0.0, 0.08, 0.0)
			ai_state = AIState.LEAP_AIR
			_state_duration = 0.48 * (0.88 if phase >= 2 else 1.0)
			_state_timer = _state_duration
			CombatSfxSynth.play("dodge_whoosh", -3.0, 0.65)

		MoveId.BULL_CHARGE:
			_charge_dir = -global_transform.basis.z
			_charge_dir.y = 0.0
			if _charge_dir.length_squared() < 0.01:
				_charge_dir = Vector3.FORWARD
			_charge_dir = _charge_dir.normalized()
			_charge_elapsed = 0.0
			_charge_hit_player = false
			ai_state = AIState.CHARGE_RUSH
			_state_duration = 1.40
			_state_timer = _state_duration
			_set_variant_anim(&"Run")
			CombatSfxSynth.play("boss_roar", -4.0, 1.05)

		MoveId.BLOOD_WAVE:
			ai_state = AIState.ACTIVE
			_state_duration = 0.22
			_state_timer = _state_duration
			var fwd := -global_transform.basis.z
			fwd.y = 0.0
			if fwd.length_squared() < 0.001:
				fwd = Vector3.FORWARD
			fwd = fwd.normalized()
			CombatSfxSynth.play("blood_wave", -2.0, randf_range(0.92, 1.06))
			boss_slash_visual.emit(global_position + Vector3(0.0, 1.25, 0.0) + fwd * 1.1, fwd, true, phase >= 2)
			boss_blood_wave_requested.emit(self, global_position + Vector3(0.0, 1.05, 0.0) + fwd * 1.1, fwd, 26.0, 14.5 if phase >= 2 else 12.8)
			_wave_shots_left -= 1

		MoveId.SLAUGHTER_PILLARS:
			ai_state = AIState.ACTIVE
			_state_duration = 0.30
			_state_timer = _state_duration
			CombatSfxSynth.play("boss_slam", -1.5, 0.72)
			boss_slam_visual.emit(global_position + Vector3(0.0, 0.2, 0.0), 4.2, Color(1.0, 0.16, 0.10))
			var centers: Array[Vector3] = []
			var base_p := _target_player.global_position if (_target_player != null and is_instance_valid(_target_player)) else (global_position - global_transform.basis.z * 5.0)
			centers.append(Vector3(base_p.x, global_position.y, base_p.z))
			for k in range(2):
				var ang := randf() * TAU
				var offset := Vector3(cos(ang), 0.0, sin(ang)) * randf_range(2.8, 4.4)
				centers.append(Vector3(base_p.x + offset.x, global_position.y, base_p.z + offset.z))
			boss_pillars_requested.emit(self, centers, 1.15, 2.25, 34.0)
			boss_callout_requested.emit("【危】屠戮血柱锁地！快移出红圈并趁机反攻！", Color(1.0, 0.42, 0.12))

		_:
			ai_state = AIState.ACTIVE
			_state_duration = 0.16
			_state_timer = _state_duration
			var fwd := -global_transform.basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.01:
				velocity.x = fwd.normalized().x * 4.2
				velocity.z = fwd.normalized().z * 4.2
				boss_slash_visual.emit(global_position + Vector3(0.0, 1.25, 0.0) + fwd.normalized() * 1.15, fwd.normalized(), current_move == MoveId.TRIPLE_CHOP and _combo_step == 2, phase >= 2)
			CombatSfxSynth.play("melee_swing", -2.5, 0.62)
			_execute_directional_strike()


func _execute_directional_strike() -> void:
	if _hit_applied_this_step or _target_player == null or not is_instance_valid(_target_player):
		return
	_hit_applied_this_step = true

	var reach := 2.7
	var half_angle_deg := 55.0
	var dmg := 30.0
	var kb_force := 6.0
	var trauma := 0.58
	var unblockable := false

	match current_move:
		MoveId.CLEAVE:
			reach = 2.7
			half_angle_deg = 55.0
			dmg = 30.0
			kb_force = 6.5
			trauma = 0.60
			unblockable = false
		MoveId.TRIPLE_CHOP:
			reach = 2.4
			half_angle_deg = 45.0
			dmg = 18.0
			kb_force = 4.2 if _combo_step < 2 else 7.2
			trauma = 0.45 if _combo_step < 2 else 0.66
			unblockable = false # 三连全段支持只狼式「叮叮铛」连续弹刀打铁！
		MoveId.CHOKE_GRAB:
			reach = 2.0
			half_angle_deg = 35.0
			dmg = 40.0
			kb_force = 11.5
			trauma = 0.82
			unblockable = true

	var to_p := _target_player.global_position - global_position
	to_p.y = 0.0
	var dist := to_p.length()
	if dist > reach:
		return

	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	if dist > 0.25 and fwd.dot(to_p.normalized()) < cos(deg_to_rad(half_angle_deg)):
		return

	var kb_dir := to_p.normalized() if dist > 0.05 else fwd
	boss_attack_hit.emit(self, dmg, kb_dir, kb_force, trauma, unblockable)


func _tick_active(delta: float) -> void:
	_state_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
	_apply_gravity(delta)
	move_and_slide()

	if _state_timer <= 0.0:
		if current_move == MoveId.TRIPLE_CHOP and _combo_step < 2:
			_combo_step += 1
			ai_state = AIState.COMBO_CHAIN
			_state_timer = 0.08
		elif current_move == MoveId.BLOOD_WAVE and _wave_shots_left > 0:
			ai_state = AIState.COMBO_CHAIN
			_state_timer = 0.14
		else:
			_enter_move_recovery()


func _tick_combo_chain(delta: float, target_valid: bool, player_phased: bool) -> void:
	_state_timer -= delta
	if target_valid and not player_phased:
		_face_towards(_target_player.global_position, delta * 10.0)
	velocity.x = 0.0
	velocity.z = 0.0
	_apply_gravity(delta)
	move_and_slide()

	if _state_timer <= 0.0:
		var spd_mul := 0.85 if phase >= 2 else 1.0
		if current_move == MoveId.BLOOD_WAVE:
			_enter_windup_phase(0.42, true)
		elif _combo_step == 1:
			_enter_windup_phase(0.36 * spd_mul, false)
		else:
			var third_windup := 0.85 if phase >= 2 else 0.50
			_enter_windup_phase(third_windup, true)


func _tick_leap_air(delta: float) -> void:
	_state_timer -= delta
	var prog := clampf(1.0 - _state_timer / maxf(0.05, _state_duration), 0.0, 1.0)
	var flat_pos := _leap_start_pos.lerp(_leap_target_pos, prog)
	var arc_y := sin(prog * PI) * 2.45
	global_position = Vector3(flat_pos.x, _leap_start_pos.y + arc_y, flat_pos.z)

	if _state_timer <= 0.0:
		global_position = Vector3(_leap_target_pos.x, _leap_start_pos.y, _leap_target_pos.z)
		_leap_ring.visible = false
		ensure_not_stuck_in_world()
		CombatSfxSynth.play("boss_slam", -1.5, 0.92)
		boss_slam_visual.emit(global_position + Vector3(0.0, 0.15, 0.0), 3.4, Color(1.0, 0.42, 0.10))
		if phase >= 2:
			# 二阶段落地向正前方额外震出一道低矮血刃波！
			var fwd := -global_transform.basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.01:
				boss_blood_wave_requested.emit(self, global_position + Vector3(0.0, 0.85, 0.0) + fwd.normalized() * 0.9, fwd.normalized(), 22.0, 13.0)
		if _target_player != null and is_instance_valid(_target_player):
			var diff := _target_player.global_position - global_position
			diff.y = 0.0
			if diff.length() <= 3.4:
				var push := diff.normalized() if diff.length() > 0.05 else -global_transform.basis.z
				boss_attack_hit.emit(self, 38.0, push, 9.0, 0.78, true)
		_enter_move_recovery()


func _tick_charge_rush(delta: float, target_valid: bool, player_phased: bool) -> void:
	_state_timer -= delta
	_charge_elapsed += delta

	if target_valid and not player_phased and _charge_elapsed < 0.35:
		var to_p := _target_player.global_position - global_position
		to_p.y = 0.0
		if to_p.length() > 0.5:
			_charge_dir = _charge_dir.lerp(to_p.normalized(), minf(1.0, delta * 1.4)).normalized()

	var rush_speed := 10.5 if phase >= 2 else 9.2
	velocity.x = _charge_dir.x * rush_speed
	velocity.z = _charge_dir.z * rush_speed
	_face_towards(global_position + _charge_dir, delta * 12.0)
	_apply_gravity(delta)
	move_and_slide()

	if not _charge_hit_player and target_valid and not player_phased:
		var to_p := _target_player.global_position - global_position
		to_p.y = 0.0
		if to_p.length() <= 1.35:
			_charge_hit_player = true
			boss_attack_hit.emit(self, 34.0, _charge_dir, 10.5, 0.72, true)

	if _charge_elapsed >= 0.20 and _did_hit_world_wall():
		_enter_wall_stunned()
		return

	if _state_timer <= 0.0:
		_enter_move_recovery()


func _did_hit_world_wall() -> bool:
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		if col == null:
			continue
		var normal := col.get_normal()
		if absf(normal.y) >= 0.45:
			continue
		var obj := col.get_collider()
		if obj is CharacterBody3D:
			continue
		if obj is CollisionObject3D:
			var co := obj as CollisionObject3D
			if (co.collision_layer & CombatLayers.WORLD) != 0:
				return true
	return false


func _enter_move_recovery() -> void:
	_clear_attack_visuals()
	var rec_mul := 0.80 if phase >= 2 else 1.0
	var rec := 0.82
	match current_move:
		MoveId.CLEAVE:
			rec = 0.95 * rec_mul
		MoveId.TRIPLE_CHOP:
			rec = 1.15 * rec_mul
		MoveId.LEAP_SLAM:
			rec = 1.25 * rec_mul
		MoveId.BULL_CHARGE:
			rec = 1.10 * rec_mul
		MoveId.CHOKE_GRAB:
			rec = 1.05 * rec_mul
		MoveId.BLOOD_WAVE:
			rec = 1.00 * rec_mul
		MoveId.SLAUGHTER_PILLARS:
			rec = 1.25

	current_move = MoveId.NONE
	_combo_step = 0
	ai_state = AIState.RECOVERY
	_state_timer = rec
	_state_duration = rec
	_attack_cd_timer = 1.05 if phase >= 2 else 1.55


func _clear_attack_visuals() -> void:
	if _leap_ring != null:
		_leap_ring.visible = false
	if status_indicator != null:
		status_indicator.visible = false
	if deathblow_marker != null:
		deathblow_marker.visible = false
	_set_eye_material(_eye_idle_mat if phase == 1 else _eye_danger_mat)


func _try_ray_step_assist(dir: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var low_from := global_position + Vector3(0.0, 0.06, 0.0)
	var low_to := low_from + dir * 0.52
	var high_from := global_position + Vector3(0.0, 0.22, 0.0)
	var high_to := high_from + dir * 0.56
	var q_low := PhysicsRayQueryParameters3D.create(low_from, low_to, CombatLayers.WORLD)
	var q_high := PhysicsRayQueryParameters3D.create(high_from, high_to, CombatLayers.WORLD)
	if not space.intersect_ray(q_low).is_empty() and space.intersect_ray(q_high).is_empty():
		global_position.y += 0.12
		global_position += dir * 0.10
		_step_cooldown = 0.12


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


func _set_variant_anim(anim_name: StringName) -> void:
	if not _using_rigged_variant or _variant_playback == null:
		return
	if _variant_current_anim == anim_name:
		return
	_variant_current_anim = anim_name
	_variant_playback.travel(anim_name)


func _apply_boss_bone_posture() -> void:
	if not _using_rigged_variant or _variant_skel == null:
		return
	if ai_state == AIState.INACTIVE or ai_state == AIState.DEAD:
		return

	# 默认持巨刃战姿：右手自然垂握微抬、手肘微屈，血刃斜指前方地面（极强压迫感）
	var spine_pitch := deg_to_rad(8.0)
	var spine_yaw := 0.0
	var arm_l_pitch := -24.0
	var arm_r_pitch := -38.0
	var larm_r_pitch := -24.0

	match ai_state:
		AIState.INTRO, AIState.PHASE_SHIFT:
			spine_pitch = deg_to_rad(-16.0)
			arm_l_pitch = -112.0
			arm_r_pitch = -132.0
			larm_r_pitch = -18.0
		AIState.WINDUP:
			var prog := clampf(1.0 - _state_timer / maxf(0.05, _state_duration), 0.0, 1.0)
			if current_move == MoveId.CLEAVE:
				spine_yaw = lerpf(0.0, -34.0, prog)
				arm_r_pitch = lerpf(-45.0, -108.0, prog)
				larm_r_pitch = -14.0
			elif current_move == MoveId.SLAUGHTER_PILLARS:
				spine_pitch = lerpf(0.0, -20.0, prog)
				arm_r_pitch = lerpf(-60.0, -162.0, prog)
				arm_l_pitch = lerpf(-40.0, -140.0, prog)
			else:
				spine_pitch = lerpf(deg_to_rad(6.0), deg_to_rad(-20.0), prog)
				arm_r_pitch = lerpf(-48.0, -152.0, prog)
				arm_l_pitch = lerpf(-28.0, -92.0, prog)
				larm_r_pitch = -16.0
		AIState.ACTIVE:
			if current_move == MoveId.CLEAVE:
				spine_yaw = 36.0
				spine_pitch = deg_to_rad(18.0)
				arm_r_pitch = -22.0
			else:
				spine_pitch = deg_to_rad(28.0)
				arm_r_pitch = -10.0
				larm_r_pitch = -6.0
		AIState.LEAP_AIR:
			spine_pitch = deg_to_rad(-12.0)
			arm_l_pitch = -135.0
			arm_r_pitch = -160.0
		AIState.CHARGE_RUSH:
			spine_pitch = deg_to_rad(30.0)
			arm_l_pitch = -68.0
			arm_r_pitch = -58.0
		AIState.POSTURE_BROKEN, AIState.WALL_STUNNED:
			spine_pitch = deg_to_rad(36.0)
			arm_l_pitch = -6.0
			arm_r_pitch = -4.0
			larm_r_pitch = -8.0
		AIState.PARRY_FLINCH:
			spine_pitch = deg_to_rad(-16.0)
			spine_yaw = -24.0
			arm_r_pitch = -98.0

	if _bone_idx_spine != -1:
		var b := Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, spine_pitch * 0.55)
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, _bone_idx_spine, b)
	if _bone_idx_chest != -1:
		var b := Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, spine_pitch * 0.45)
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, _bone_idx_chest, b)
	if _bone_idx_uarm_l != -1:
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, _bone_idx_uarm_l, Basis(Vector3.RIGHT, deg_to_rad(arm_l_pitch)) * Basis(Vector3.BACK, deg_to_rad(14.0)))
	if _bone_idx_uarm_r != -1:
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, _bone_idx_uarm_r, Basis(Vector3.RIGHT, deg_to_rad(arm_r_pitch)) * Basis(Vector3.BACK, deg_to_rad(-14.0)))
	if _bone_idx_larm_r != -1:
		NpcVariantFactory._apply_world_bone_rot(_variant_skel, _bone_idx_larm_r, Basis(Vector3.RIGHT, deg_to_rad(larm_r_pitch)))


func _on_died(_last_event: DamageEvent) -> void:
	_clear_attack_visuals()
	_current_move_parryable = false
	ai_state = AIState.DEAD
	_state_timer = 2.4
	if _aura_particles != null:
		_aura_particles.emitting = false
	if _aura_root != null:
		_aura_root.visible = false
	if _blade_glint != null:
		_blade_glint.visible = false
	NpcVariantFactory.set_boss_aura(_variant_materials, 0.0)
	body_collider.disabled = true
	for hb in hurtboxes:
		hb.monitorable = false
	_apply_body_material(_base_mat)
	NpcVariantFactory.set_hit_flash(_variant_materials, 0.0)
	_set_variant_anim(&"Idle")
	CombatSfxSynth.play("boss_roar", -1.5, 0.56)
	_emit_stats()
	boss_died.emit(self, global_position)


func _emit_stats() -> void:
	if health == null:
		return
	boss_stats_changed.emit(health.current_hp, health.max_hp, current_posture, MAX_POSTURE, phase, is_staggered())
