## 东升驾校「张教练科目二考核」物理层 2 交互触发器（CoachExamTrigger）
##
## 遵守既有交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup / on_interact），
## 附带程序化张教练立像与驾校指示牌。
class_name CoachExamTrigger
extends Area3D

@export var active_era: String = ""
var _plugin: DrivingSchoolPlugin = null


func setup(plugin: DrivingSchoolPlugin, p_pos: Vector3) -> void:
	_plugin = plugin
	position = p_pos


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("driving_school_triggers")
	_ensure_collision()
	_ensure_visuals()


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.6
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.9, 0.0)
	add_child(cs)


func _ensure_visuals() -> void:
	if get_node_or_null("CoachMarkerRoot") != null:
		return
	var root := Node3D.new()
	root.name = "CoachMarkerRoot"
	add_child(root)

	# 简模躯干（教练蓝白马甲）
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.24
	cap.height = 0.95
	body.mesh = cap
	body.position = Vector3(0.0, 0.85, 0.0)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.16, 0.42, 0.78)
	body_mat.roughness = 0.7
	body.material_override = body_mat
	root.add_child(body)

	# 头部
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.16
	sph.height = 0.32
	head.mesh = sph
	head.position = Vector3(0.0, 1.56, 0.0)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.92, 0.74, 0.60)
	head_mat.roughness = 0.65
	head.material_override = head_mat
	root.add_child(head)

	# 遮阳帽
	var brim := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.17
	cyl.bottom_radius = 0.20
	cyl.height = 0.08
	brim.mesh = cyl
	brim.position = Vector3(0.0, 1.69, 0.04)
	var brim_mat := StandardMaterial3D.new()
	brim_mat.albedo_color = Color(0.12, 0.22, 0.42)
	brim.material_override = brim_mat
	root.add_child(brim)

	# 考场指示牌
	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.04
	pole_mesh.bottom_radius = 0.04
	pole_mesh.height = 1.6
	pole.mesh = pole_mesh
	pole.position = Vector3(0.75, 0.8, 0.0)
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.75, 0.78, 0.82)
	pole.material_override = pole_mat
	root.add_child(pole)

	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.95, 0.52, 0.06)
	board.mesh = bm
	board.position = Vector3(0.75, 1.62, 0.0)
	var board_mat := StandardMaterial3D.new()
	board_mat.albedo_color = Color(0.14, 0.46, 0.84)
	board_mat.roughness = 0.55
	board.material_override = board_mat
	root.add_child(board)

	var lbl := Label3D.new()
	lbl.name = "CoachLabel3D"
	lbl.text = "东升驾校 · 张教练\n科目二考核"
	lbl.position = Vector3(0.0, 2.15, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 34
	lbl.pixel_size = 0.0030
	lbl.outline_size = 6
	lbl.modulate = Color(0.68, 0.90, 1.0, 0.96)
	root.add_child(lbl)


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	if _plugin != null:
		var state: Dictionary = _plugin.get_module_state()
		if _plugin.get_exam_controller() != null and _plugin.get_exam_controller().is_active:
			return "按 E 放弃当前科目二考核"
		if bool(state.get("exam_passed", false)):
			return "按 E 与张教练聊聊 / 重刷科目二"
	return "按 E 找张教练参加科目二考核"


func on_interact() -> void:
	if _plugin != null:
		_plugin.open_coach_interaction()


func on_pickup() -> void:
	on_interact()
