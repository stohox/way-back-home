## 2026 测速抓拍路段视觉标牌（SpeedCameraArea）
##
## 仅在 2026 年显示，标注限速值；实际测速判定由 TrafficPoliceSystem 统一执行。
class_name SpeedCameraArea
extends Node3D

@export var sign_label: String = "限速 30"
@export var active_era: String = "2026"


func setup(p_label: String, p_pos: Vector3) -> void:
	sign_label = p_label
	position = p_pos


func _ready() -> void:
	_build_sign()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _build_sign() -> void:
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.06
	cyl.height = 3.2
	pole.mesh = cyl
	pole.position = Vector3(0.0, 1.6, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.78, 0.80)
	mat.metallic = 0.55
	mat.roughness = 0.45
	pole.material_override = mat
	add_child(pole)

	var lbl := Label3D.new()
	lbl.text = sign_label
	lbl.position = Vector3(0.0, 3.55, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 42
	lbl.pixel_size = 0.0032
	lbl.outline_size = 7
	lbl.modulate = Color(1.0, 0.36, 0.30, 0.96)
	add_child(lbl)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	visible = active_era.is_empty() or era == active_era
