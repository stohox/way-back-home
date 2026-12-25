## 物理层 2 可交互「胡闹触发器」（MischiefTrigger）
##
## 遵守既有交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup），
## 可挂载在西瓜田、摔炮堆、鸡窝、逃学墙洞等任意 2008 年点位上，零侵入 player.gd。
class_name MischiefTrigger
extends Area3D

@export var action_id: String = "steal_melon"
@export var prompt_override: String = ""
@export var custom_heat: float = -1.0
@export var active_era: String = "2008"

var _system: WantedStarsSystem = null
var _heist: MelonHeistController = null
var _label: Label3D = null


func bind_heist(heist: MelonHeistController) -> void:
	_heist = heist


func setup(sys: WantedStarsSystem, p_action_id: String, p_pos: Vector3, p_prompt: String = "") -> void:
	_system = sys
	action_id = p_action_id
	position = p_pos
	prompt_override = p_prompt


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("mischief_triggers")
	_ensure_collision()
	_ensure_marker()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.25
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.75, 0.0)
	add_child(cs)


func _ensure_marker() -> void:
	if get_node_or_null("Marker3D") != null:
		return
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "MarkerMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.42
	mesh_inst.mesh = sphere
	mesh_inst.position = Vector3(0.0, 0.22, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.18, 0.56, 0.22) if action_id == "steal_melon" else Color(0.86, 0.34, 0.22)
	mat.roughness = 0.72
	mesh_inst.material_override = mat
	add_child(mesh_inst)

	_label = Label3D.new()
	_label.name = "Marker3D"
	_label.position = Vector3(0.0, 1.32, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 38
	_label.pixel_size = 0.0030
	_label.outline_size = 6
	_label.modulate = Color(1.0, 0.86, 0.46, 0.94)
	_label.text = _get_short_label()
	add_child(_label)


func _get_short_label() -> String:
	if not prompt_override.is_empty():
		return prompt_override
	if _system != null:
		return _system.get_action_label(action_id)
	return action_id


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active := active_era.is_empty() or era == active_era
	visible = active
	collision_layer = 2 if active else 0


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return "按 E %s" % _get_short_label()


func on_interact() -> void:
	if _heist != null and action_id == "steal_melon":
		_heist.start_grab()
		return
	if _system != null:
		_system.report_mischief(action_id, custom_heat)


func on_pickup() -> void:
	on_interact()
