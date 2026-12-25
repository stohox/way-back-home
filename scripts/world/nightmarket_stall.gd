## 桥东夜市模块化摊位控制器（烧烤摊 / 新疆羊肉串摊）
##
## 支持：
##   - 2008 / 2026 双年代外观与招牌切换（有成品 .glb 自动热替换，未放入时提供风格化占位）
##   - 简化 BoxShape3D 碰撞（严禁高模 Trimesh）
##   - 炭火暖光、轻量烟雾粒子与点串/吃串日常互动反馈
class_name NightmarketStall
extends Area3D

@export var stall_id: String = "stall_bbq"
@export var stall_name: String = "炭火烧烤摊"
@export var model_path_2008: String = ""
@export var model_path_2026: String = ""
@export var sign_text_2008: String = "老王炭火烧烤 · 5毛一串"
@export var sign_text_2026: String = "老王无烟烧烤 · 欢迎扫码"
@export var collider_size: Vector3 = Vector3(2.5, 1.4, 1.0)
@export var smoke_origin: Vector3 = Vector3(0.0, 1.05, 0.0)

var _visual_2008: Node3D = null
var _visual_2026: Node3D = null
var _sign_label: Label3D = null
var _smoke_particles: GPUParticles3D = null
var _warm_light: OmniLight3D = null
var _order_count: int = 0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("nightmarket_stalls")

	_ensure_interact_area_shape()
	_ensure_solid_collider()
	_build_dual_era_visuals()
	_build_sign_and_vfx()

	if EraController != null:
		EraController.era_changed.connect(_on_era_changed)
		_apply_era(EraController.current_era)
	else:
		_apply_era("2008")


func _ensure_interact_area_shape() -> void:
	for ch in get_children():
		if ch is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	cs.name = "InteractRange"
	var box := BoxShape3D.new()
	box.size = Vector3(collider_size.x + 1.1, 2.0, collider_size.z + 1.2)
	cs.shape = box
	cs.position = Vector3(0.0, 1.0, 0.0)
	add_child(cs)


func _ensure_solid_collider() -> void:
	if get_node_or_null("SolidBody") != null:
		return
	var sb := StaticBody3D.new()
	sb.name = "SolidBody"
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = collider_size
	cs.shape = box
	cs.position = Vector3(0.0, collider_size.y * 0.5, 0.0)
	sb.add_child(cs)
	add_child(sb)


func _build_dual_era_visuals() -> void:
	_visual_2008 = _instantiate_or_placeholder("Visual2008", model_path_2008, false)
	_visual_2026 = _instantiate_or_placeholder("Visual2026", model_path_2026, true)


func _instantiate_or_placeholder(node_name: String, glb_path: String, is_modern: bool) -> Node3D:
	var existing := get_node_or_null(node_name) as Node3D
	if existing != null:
		return existing
	if not glb_path.is_empty() and ResourceLoader.exists(glb_path):
		var packed := load(glb_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = node_name
				add_child(inst)
				return inst

	# 模块化热替换占位模型（尺寸对齐真实摊位，未来直接覆盖 .glb 即可升级）
	var root := Node3D.new()
	root.name = node_name

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.76, 0.78, 0.80) if is_modern else Color(0.32, 0.24, 0.20)
	body_mat.roughness = 0.45 if is_modern else 0.78
	body_mat.metallic = 0.55 if is_modern else 0.25

	var counter := MeshInstance3D.new()
	var box_m := BoxMesh.new()
	box_m.size = Vector3(collider_size.x * 0.92, 0.88, collider_size.z * 0.82)
	counter.mesh = box_m
	counter.material_override = body_mat
	counter.position = Vector3(0.0, 0.44, 0.0)
	root.add_child(counter)

	# 炭槽/烤架细节
	var ember := MeshInstance3D.new()
	var ember_m := BoxMesh.new()
	ember_m.size = Vector3(collider_size.x * 0.78, 0.06, collider_size.z * 0.46)
	ember.mesh = ember_m
	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(0.18, 0.08, 0.05)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.32, 0.08)
	ember_mat.emission_energy_multiplier = 1.6 if not is_modern else 0.9
	ember.material_override = ember_mat
	ember.position = Vector3(0.0, 0.90, 0.0)
	root.add_child(ember)

	# 摊位遮阳棚顶（2008 红白旧棚 / 2026 亮色招牌框）
	var canopy := MeshInstance3D.new()
	var can_m := BoxMesh.new()
	can_m.size = Vector3(collider_size.x * 0.96, 0.14, collider_size.z * 0.96)
	canopy.mesh = can_m
	var can_mat := StandardMaterial3D.new()
	can_mat.albedo_color = Color(0.68, 0.14, 0.12) if stall_id == "stall_xinjiang_kebab" else Color(0.74, 0.28, 0.16)
	can_mat.roughness = 0.72
	canopy.material_override = can_mat
	canopy.position = Vector3(0.0, 2.02, 0.0)
	root.add_child(canopy)

	for lx in [-collider_size.x * 0.42, collider_size.x * 0.42]:
		var pole := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.025
		pm.bottom_radius = 0.025
		pm.height = 1.15
		pole.mesh = pm
		pole.material_override = body_mat
		pole.position = Vector3(lx, 1.44, -collider_size.z * 0.36)
		root.add_child(pole)

	add_child(root)
	return root


func _build_sign_and_vfx() -> void:
	_sign_label = Label3D.new()
	_sign_label.name = "StallSignLabel"
	_sign_label.position = Vector3(0.0, 2.38, 0.0)
	_sign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign_label.font_size = 36
	_sign_label.pixel_size = 0.0044
	_sign_label.outline_size = 8
	_sign_label.modulate = Color(1.0, 0.94, 0.68, 0.95)
	_sign_label.outline_modulate = Color(0.08, 0.06, 0.04, 0.88)
	add_child(_sign_label)

	_warm_light = OmniLight3D.new()
	_warm_light.name = "GrillWarmLight"
	_warm_light.position = Vector3(0.0, 1.75, 0.2)
	_warm_light.light_color = Color(1.0, 0.68, 0.34)
	_warm_light.light_energy = 1.9
	_warm_light.omni_range = 7.5
	add_child(_warm_light)

	_smoke_particles = GPUParticles3D.new()
	_smoke_particles.name = "CharcoalSmoke"
	_smoke_particles.position = smoke_origin
	_smoke_particles.amount = 14
	_smoke_particles.lifetime = 1.8
	_smoke_particles.preprocess = 0.6
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 18.0
	pmat.initial_velocity_min = 0.35
	pmat.initial_velocity_max = 0.70
	pmat.gravity = Vector3(0.08, 0.12, 0.0)
	pmat.scale_min = 0.22
	pmat.scale_max = 0.55
	pmat.color = Color(0.86, 0.84, 0.82, 0.26)
	_smoke_particles.process_material = pmat

	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	var smat := StandardMaterial3D.new()
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.albedo_color = Color(0.88, 0.86, 0.84, 0.22)
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sphere.material = smat
	_smoke_particles.draw_pass_1 = sphere
	add_child(_smoke_particles)


func _apply_era(era: String) -> void:
	if _visual_2008 != null:
		_visual_2008.visible = (era == "2008")
	if _visual_2026 != null:
		_visual_2026.visible = (era == "2026")
	if _sign_label != null:
		_sign_label.text = sign_text_2008 if era == "2008" else sign_text_2026
	if _smoke_particles != null:
		_smoke_particles.emitting = (era == "2008") or (GameState != null and bool(GameState.get_npc_flag("story_a_reunion", false)))
	if _warm_light != null:
		_warm_light.light_color = Color(1.0, 0.64, 0.28) if era == "2008" else Color(1.0, 0.84, 0.62)


func set_detail_active(active: bool) -> void:
	if _warm_light != null:
		_warm_light.visible = active
	if _smoke_particles != null:
		_smoke_particles.visible = active


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return "按 E 在%s点串" % stall_name


func on_pickup() -> void:
	on_interact()


func on_interact() -> void:
	var era := EraController.current_era if EraController != null else "2008"
	var dish := "%s_%s" % [stall_id, era]
	serve_order(dish)


func serve_order(dish: String = "") -> void:
	_order_count += 1
	var era := EraController.current_era if EraController != null else "2008"
	if AudioBus != null:
		AudioBus.play_sfx("pickup", -4.0, randf_range(1.12, 1.25))
	if GameState != null:
		GameState.set_npc_flag("ate_%s_%s" % [stall_id, era], true)

	var msg := ""
	if stall_id == "stall_xinjiang_kebab":
		msg = "滋啦——1元一串的现穿炭烤羊肉串，孜然香直冲天灵盖！" if era == "2008" else "滋啦——正宗红柳大串外焦里嫩，十八年了还是那个味儿！"
	else:
		msg = "刷上蒜蓉辣酱的烤面筋和脆骨，五毛钱快乐拉满！" if era == "2008" else "老王递来一把热腾腾的烧烤，夜市烟火气又回来了！"

	var hud := _find_hud()
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", msg, 2.8)


func _on_era_changed(new_era: String) -> void:
	_apply_era(new_era)


func _find_hud() -> Node:
	var cur := get_tree().current_scene
	if cur != null:
		return cur.get_node_or_null("HUD")
	return null
