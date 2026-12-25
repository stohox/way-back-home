## 2026 东升驾校「重考科目二」交互点（RetakeDeskTrigger）
##
## 遵守物理层 2 交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup）。
class_name RetakeDeskTrigger
extends Area3D

@export var active_era: String = "2026"
var _system: TrafficPoliceSystem = null


func setup(sys: TrafficPoliceSystem, p_pos: Vector3) -> void:
	_system = sys
	position = p_pos


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("traffic_retake_triggers")
	_ensure_collision()
	_ensure_label()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	var init_era := _system.current_era if _system != null else (EraController.current_era if EraController != null else "2008")
	_sync_era(init_era)


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.4
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.9, 0.0)
	add_child(cs)


func _ensure_label() -> void:
	if get_node_or_null("RetakeLabel3D") != null:
		return
	var lbl := Label3D.new()
	lbl.name = "RetakeLabel3D"
	lbl.text = "东升驾校 · 张教练补考处"
	lbl.position = Vector3(0.0, 1.95, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 36
	lbl.pixel_size = 0.0028
	lbl.outline_size = 6
	lbl.modulate = Color(0.56, 0.88, 1.0, 0.94)
	add_child(lbl)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active := active_era.is_empty() or era == active_era
	visible = active
	collision_layer = 2 if active else 0


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	if _system != null and _system.license_suspended:
		return "按 E 找张教练重考科目二（恢复 12 分）"
	return "按 E 东升驾校消分/重考练习"


func on_interact() -> void:
	if _system != null:
		_system.complete_retake()


func on_pickup() -> void:
	on_interact()
