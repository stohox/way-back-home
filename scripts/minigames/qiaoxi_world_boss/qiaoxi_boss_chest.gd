## 桥西地域 Boss 战后实体宝箱（QiaoxiBossChest）
##
## 遵守物理层 2 统一交互契约（零侵入 player.gd）：
##   - 优先加载高精度雕花古风宝箱 prop_boss_treasure_chest.glb（双端自动切换 _mobile.glb）
##   - Boss 击败同秒在擂台中央伴随金白光柱刷出，支持走近按 E 开启
##   - 开箱后释放展开金光并触发电影黑边横排奖品卡（免体力）
class_name QiaoxiBossChest
extends Area3D

const CHEST_MODEL_PATH := "res://assets/models/props/prop_boss_treasure_chest.glb"

signal chest_opened()

var is_opened: bool = false
var _coffer_root: Node3D = null
var _lid: Node3D = null
var _beacon: MeshInstance3D = null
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

	# 宝箱柔和暖金聚光
	_open_light = OmniLight3D.new()
	_open_light.position = Vector3(0.0, 0.95, 0.0)
	_open_light.light_color = Color(1.0, 0.86, 0.46)
	_open_light.light_energy = 1.8
	_open_light.omni_range = 6.5
	add_child(_open_light)

	# 冲天金白指引光柱（对标征讨之花同秒亮起效果）
	_beacon = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.08
	cyl.bottom_radius = 0.72
	cyl.height = 14.0
	cyl.radial_segments = 16
	_beacon.mesh = cyl
	_beacon.position = Vector3(0.0, 7.0, 0.0)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam_mat.albedo_color = Color(1.0, 0.90, 0.56, 0.30)
	_beacon.material_override = beam_mat
	add_child(_beacon)

	_label = Label3D.new()
	_label.text = "✦ 桥西征讨宝匣 · 按 E 开启"
	_label.position = Vector3(0.0, 1.55, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 34
	_label.modulate = Color(1.0, 0.92, 0.62, 1.0)
	_label.outline_size = 6
	add_child(_label)


func _process(delta: float) -> void:
	_t += delta
	if not is_opened:
		if _coffer_root != null and not _using_glb:
			_coffer_root.position.y = sin(_t * 2.6) * 0.05
		if _beacon != null:
			var sc := 0.92 + 0.12 * sin(_t * 4.5)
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
		# 高精度一体宝箱模型：弹性金光震颤反馈
		var tw := create_tween()
		tw.tween_property(_coffer_root, "scale", Vector3(1.12, 1.08, 1.12), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_coffer_root, "scale", Vector3(1.0, 1.0, 1.0), 0.22)
	if _open_light != null:
		var ltw := create_tween()
		ltw.tween_property(_open_light, "light_energy", 6.5, 0.18)
		ltw.tween_property(_open_light, "light_energy", 0.0, 0.65)
	if _beacon != null:
		var btw := create_tween()
		btw.tween_property(_beacon, "scale", Vector3(2.8, 1.4, 2.8), 0.32)
		btw.tween_callback(func() -> void:
			if _beacon != null:
				_beacon.visible = false
		)
	chest_opened.emit()
