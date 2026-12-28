## 桥西地域 Boss 战后实体宝箱（QiaoxiBossChest）
##
## 遵守物理层 2 统一交互契约（零侵入 player.gd）：
##   - 优先加载高精度雕花古风宝箱 prop_boss_treasure_chest.glb（双端自动切换 _mobile.glb）
##   - 3A 四层东方宝光：贴地流金回纹光阵 + 反向菲涅尔/深度软接触中空光幕 + 极细白金光芯 + 上升金尘粒子（绝不糊住宝箱雕花）
##   - 开箱后释放贴地金波扩散 + 金屑爆发并触发电影黑边横排奖品卡（免体力）
class_name QiaoxiBossChest
extends Area3D

const CHEST_MODEL_PATH := "res://assets/models/props/prop_boss_treasure_chest.glb"
const LOOT_BEAM_SHADER_PATH := "res://assets/shaders/vfx_loot_beam.gdshader"
const SPARK_SHADER_PATH := "res://assets/shaders/vfx_spark_particle.gdshader"

signal chest_opened()

var is_opened: bool = false
var _coffer_root: Node3D = null
var _lid: Node3D = null
var _beacon: MeshInstance3D = null
var _core_ray: MeshInstance3D = null
var _ground_halo: MeshInstance3D = null
var _halo_mat: ShaderMaterial = null
var _beam_mat: ShaderMaterial = null
var _core_mat: ShaderMaterial = null
var _embers: GPUParticles3D = null
var _open_light: OmniLight3D = null
var _label: Label3D = null
var _t: float = 0.0
var _using_glb: bool = false


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	monitoring = false
	monitorable = true
	_build_visuals()
	_build_collider()


func _build_collider() -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 2.0, 2.2)
	cs.shape = box
	cs.position = Vector3(0.0, 1.0, 0.0)
	add_child(cs)


func _build_visuals() -> void:
	_coffer_root = Node3D.new()
	_coffer_root.name = "CofferMeshRoot"
	add_child(_coffer_root)

	var chest_packed := PlatformProfile.load_model_scene(CHEST_MODEL_PATH)
	if chest_packed != null:
		var inst := chest_packed.instantiate() as Node3D
		if inst != null:
			inst.name = "BossTreasureChestModel"
			_coffer_root.add_child(inst)
			_using_glb = true
	else:
		# 缺模时的极简兜底
		var body_mat := StandardMaterial3D.new()
		body_mat.albedo_color = Color(0.18, 0.12, 0.09)
		body_mat.metallic = 0.35
		body_mat.roughness = 0.42
		var base := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(1.10, 0.56, 0.72)
		base.mesh = bmesh
		base.position = Vector3(0.0, 0.30, 0.0)
		base.material_override = body_mat
		_coffer_root.add_child(base)

		_lid = Node3D.new()
		_lid.position = Vector3(0.0, 0.58, -0.36)
		_coffer_root.add_child(_lid)
		var lid_mesh := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(1.14, 0.20, 0.76)
		lid_mesh.mesh = lm
		lid_mesh.position = Vector3(0.0, 0.10, 0.36)
		lid_mesh.material_override = body_mat
		_lid.add_child(lid_mesh)

	# 宝箱柔和暖金聚光（提亮金属龙纹高光并温暖周边青石）
	_open_light = OmniLight3D.new()
	_open_light.position = Vector3(0.0, 1.05, 0.25)
	_open_light.light_color = Color(1.0, 0.80, 0.38)
	_open_light.light_energy = 2.0
	_open_light.omni_range = 7.5
	add_child(_open_light)

	var beam_shader := load(LOOT_BEAM_SHADER_PATH) as Shader if ResourceLoader.exists(LOOT_BEAM_SHADER_PATH) else null

	# 1. 底层：贴地流金回纹光阵（绕箱脚下铺开，彻底不遮盖宝箱雕花）
	_ground_halo = MeshInstance3D.new()
	_ground_halo.name = "ChestGroundHalo"
	var hq := QuadMesh.new()
	hq.size = Vector2(3.15, 3.15)
	hq.orientation = PlaneMesh.FACE_Y
	_ground_halo.mesh = hq
	_ground_halo.position = Vector3(0.0, 0.035, 0.0)
	if beam_shader != null:
		_halo_mat = ShaderMaterial.new()
		_halo_mat.shader = beam_shader
		_halo_mat.set_shader_parameter("u_mode", 1)
		_halo_mat.set_shader_parameter("u_intensity", 1.65)
		_halo_mat.set_shader_parameter("u_alpha", 0.92)
		_ground_halo.material_override = _halo_mat
	add_child(_ground_halo)

	# 2. 中层：无盖中空反向菲涅尔 + 深度软接触 + 流动灵气光幕（从宝箱肩部轻柔升腾，正面通透不糊模型）
	_beacon = MeshInstance3D.new()
	_beacon.name = "ChestVolumetricCurtain"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.96
	cyl.height = 11.5
	cyl.radial_segments = 32
	cyl.rings = 8
	cyl.cap_top = false
	cyl.cap_bottom = false
	_beacon.mesh = cyl
	_beacon.position = Vector3(0.0, 5.78, 0.0)
	if beam_shader != null:
		_beam_mat = ShaderMaterial.new()
		_beam_mat.shader = beam_shader
		_beam_mat.set_shader_parameter("u_mode", 0)
		_beam_mat.set_shader_parameter("u_intensity", 1.15)
		_beam_mat.set_shader_parameter("u_scroll_speed", 0.48)
		_beam_mat.set_shader_parameter("u_depth_fade_dist", 0.85)
		_beam_mat.set_shader_parameter("u_alpha", 0.78)
		_beacon.material_override = _beam_mat
	add_child(_beacon)

	# 3. 内芯：从宝匣顶盖上方升起的一缕细锐白金光束（HDR > 2.0 触发电影级克制 Bloom，远距醒目近距雅致）
	_core_ray = MeshInstance3D.new()
	_core_ray.name = "ChestCoreFilament"
	var core_cyl := CylinderMesh.new()
	core_cyl.top_radius = 0.04
	core_cyl.bottom_radius = 0.14
	core_cyl.height = 12.5
	core_cyl.radial_segments = 20
	core_cyl.cap_top = false
	core_cyl.cap_bottom = false
	_core_ray.mesh = core_cyl
	_core_ray.position = Vector3(0.0, 0.88 + 6.25, 0.0)
	if beam_shader != null:
		_core_mat = ShaderMaterial.new()
		_core_mat.shader = beam_shader
		_core_mat.set_shader_parameter("u_mode", 2)
		_core_mat.set_shader_parameter("u_intensity", 1.55)
		_core_mat.set_shader_parameter("u_scroll_speed", 0.95)
		_core_mat.set_shader_parameter("u_depth_fade_dist", 0.40)
		_core_mat.set_shader_parameter("u_alpha", 0.90)
		_core_ray.material_override = _core_mat
	add_child(_core_ray)

	# 4. 粒子：缓慢螺旋上升的暖金星尘 / 金箔粒子（移动端自动减半省性能）
	_embers = _create_gold_embers(16 if PlatformProfile.is_mobile() else 36, false)
	_embers.name = "ChestGoldEmbers"
	_embers.position = Vector3(0.0, 0.45, 0.0)
	add_child(_embers)

	_label = Label3D.new()
	_label.text = "✦ 桥西征讨宝匣 · 按 E 开启"
	_label.position = Vector3(0.0, 1.66, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 34
	_label.modulate = Color(1.0, 0.93, 0.68, 1.0)
	_label.outline_size = 8
	_label.outline_modulate = Color(0.10, 0.06, 0.02, 0.96)
	add_child(_label)


func _create_gold_embers(amount: int, one_shot: bool) -> GPUParticles3D:
	var gp := GPUParticles3D.new()
	gp.amount = amount
	gp.one_shot = one_shot
	gp.explosiveness = 0.88 if one_shot else 0.0
	gp.lifetime = 1.15 if one_shot else 2.8
	gp.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 12.0, 8.0))

	var pm := ParticleProcessMaterial.new()
	if one_shot:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.45
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 58.0
		pm.initial_velocity_min = 3.2
		pm.initial_velocity_max = 6.8
		pm.gravity = Vector3(0.0, -5.2, 0.0)
		pm.damping_min = 1.4
		pm.damping_max = 2.6
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
		pm.emission_ring_height = 0.35
		pm.emission_ring_radius = 1.15
		pm.emission_ring_inner_radius = 0.42
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 14.0
		pm.initial_velocity_min = 0.85
		pm.initial_velocity_max = 1.95
		pm.gravity = Vector3(0.0, 0.18, 0.0)
		pm.tangential_accel_min = 0.55
		pm.tangential_accel_max = 1.10
		pm.damping_min = 0.25
		pm.damping_max = 0.45

	pm.scale_min = 0.45
	pm.scale_max = 1.15
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.18, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.80, 0.0),
		Color(1.0, 0.88, 0.46, 1.0),
		Color(1.0, 0.62, 0.16, 0.85),
		Color(0.85, 0.32, 0.05, 0.0),
	])
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	pm.color_ramp = gtex
	gp.process_material = pm

	var qm := QuadMesh.new()
	qm.size = Vector2(0.16, 0.20) if not one_shot else Vector2(0.14, 0.24)
	var sp_sh := load(SPARK_SHADER_PATH) as Shader if ResourceLoader.exists(SPARK_SHADER_PATH) else null
	if sp_sh != null:
		var smat := ShaderMaterial.new()
		smat.shader = sp_sh
		smat.set_shader_parameter("u_spark_style", 0 if not one_shot else 1)
		smat.set_shader_parameter("u_hdr_boost", 2.4)
		qm.material = smat
	else:
		var dmat := StandardMaterial3D.new()
		dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		dmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dmat.vertex_color_use_as_albedo = true
		qm.material = dmat
	gp.draw_pass_1 = qm
	return gp


func _process(delta: float) -> void:
	_t += delta
	if not is_opened:
		if _coffer_root != null and not _using_glb:
			_coffer_root.position.y = sin(_t * 2.6) * 0.05
		if _beacon != null:
			var sc := 0.97 + 0.04 * sin(_t * 2.4)
			_beacon.scale = Vector3(sc, 1.0, sc)


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return "" if is_opened else "按 E 开启「桥西征讨宝匣」"


func on_pickup() -> void:
	on_interact()


func on_interact() -> void:
	if is_opened:
		return
	is_opened = true
	if _label != null:
		_label.visible = false
	if _lid != null:
		var tw := create_tween()
		tw.tween_property(_lid, "rotation_degrees:x", -98.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif _coffer_root != null:
		var tw := create_tween()
		tw.tween_property(_coffer_root, "scale", Vector3(1.10, 1.06, 1.10), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_coffer_root, "scale", Vector3(1.0, 1.0, 1.0), 0.22)
	if _open_light != null:
		var ltw := create_tween()
		ltw.tween_property(_open_light, "light_energy", 8.0, 0.14)
		ltw.tween_property(_open_light, "light_energy", 0.0, 0.72)

	# 开箱瞬间：喷涌金屑爆发 + 贴地金波扫过 + 光幕优雅消隐
	if _embers != null:
		_embers.emitting = false
	var burst := _create_gold_embers(24 if PlatformProfile.is_mobile() else 52, true)
	burst.position = Vector3(0.0, 0.75, 0.0)
	add_child(burst)
	burst.emitting = true

	var vtw := create_tween()
	vtw.set_parallel(true)
	if _halo_mat != null:
		vtw.tween_method(func(v: float) -> void: _halo_mat.set_shader_parameter("u_burst", v), 0.05, 1.0, 0.48)
		vtw.tween_method(func(v: float) -> void: _halo_mat.set_shader_parameter("u_alpha", v), 0.92, 0.0, 0.75)
	if _beam_mat != null:
		vtw.tween_method(func(v: float) -> void: _beam_mat.set_shader_parameter("u_alpha", v), 0.78, 0.0, 0.42)
	if _core_mat != null:
		vtw.tween_method(func(v: float) -> void: _core_mat.set_shader_parameter("u_alpha", v), 0.90, 0.0, 0.35)
	if _beacon != null:
		vtw.tween_property(_beacon, "scale", Vector3(1.6, 1.2, 1.6), 0.42)
	vtw.chain().tween_callback(func() -> void:
		if _beacon != null:
			_beacon.visible = false
		if _core_ray != null:
			_core_ray.visible = false
		if _ground_halo != null:
			_ground_halo.visible = false
	)
	chest_opened.emit()
