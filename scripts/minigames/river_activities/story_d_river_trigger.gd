## 物理层 2 大河玩法 & Story D 可交互触发器（StoryDRiverTrigger）
##
## 遵守既有交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup / on_interact），
## 支持打水漂点位、钓鱼点位、2008 玩伴小宇与 2026 钓鱼周大爷。
class_name StoryDRiverTrigger
extends Area3D

signal interacted(trigger_id: String, mode: String)

@export var trigger_id: String = "river_trigger"
@export var mode: String = "skipping"
@export var prompt_text: String = "按 E 互动"
@export var label_text: String = "大河"
@export var active_era: String = ""
@export var marker_color: Color = Color(0.32, 0.72, 0.94)

var _interact_callback: Callable = Callable()
var _label: Label3D = null
var _marker_mesh: MeshInstance3D = null


func setup(
	p_trigger_id: String,
	p_mode: String,
	p_pos: Vector3,
	p_prompt: String,
	p_label: String,
	p_active_era: String = "",
	p_color: Color = Color(0.32, 0.72, 0.94),
	p_callback: Callable = Callable()
) -> void:
	trigger_id = p_trigger_id
	mode = p_mode
	position = p_pos
	prompt_text = p_prompt
	label_text = p_label
	active_era = p_active_era
	marker_color = p_color
	_interact_callback = p_callback
	if _label != null:
		_label.text = label_text
	_sync_era(EraController.current_era if EraController != null else "2008")


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("river_activity_triggers")
	_ensure_collision()
	_ensure_marker()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _ensure_collision() -> void:
	for child in get_children():
		if child is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	cs.name = "TriggerCollision"
	var sphere := SphereShape3D.new()
	sphere.radius = 1.45
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.85, 0.0)
	add_child(cs)


func _ensure_marker() -> void:
	if _marker_mesh == null:
		_marker_mesh = MeshInstance3D.new()
		_marker_mesh.name = "MarkerMesh"
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.22
		cyl.bottom_radius = 0.26
		cyl.height = 0.14 if (mode == "skipping" or mode == "fishing") else 1.25
		_marker_mesh.mesh = cyl
		_marker_mesh.position = Vector3(0.0, cyl.height * 0.5 + 0.04, 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = marker_color
		mat.roughness = 0.65
		_marker_mesh.material_override = mat
		add_child(_marker_mesh)

	if _label == null:
		_label = Label3D.new()
		_label.name = "MarkerLabel"
		_label.position = Vector3(0.0, 1.55, 0.0)
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.font_size = 38
		_label.pixel_size = 0.0030
		_label.outline_size = 6
		_label.modulate = Color(0.96, 0.92, 0.72, 0.96)
		_label.text = label_text
		add_child(_label)


func set_era(era: String) -> void:
	_sync_era(era)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active: bool = active_era.is_empty() or era == active_era
	visible = active
	collision_layer = 2 if active else 0


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return prompt_text


func on_interact() -> void:
	interacted.emit(trigger_id, mode)
	if _interact_callback.is_valid():
		_interact_callback.call()


func on_pickup() -> void:
	on_interact()
