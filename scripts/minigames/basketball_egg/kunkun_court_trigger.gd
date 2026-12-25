## 校园篮球场「坤坤」1v1 投篮触发器（KunkunCourtTrigger）
##
## 遵守物理层 2 既有交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup / on_interact），
## 零侵入 player.gd。
class_name KunkunCourtTrigger
extends Area3D

@export var prompt_override: String = ""

var _controller: BasketballDuelController = null
var _label: Label3D = null


func setup(controller: BasketballDuelController, p_pos: Vector3, p_prompt: String = "") -> void:
	_controller = controller
	position = p_pos
	prompt_override = p_prompt


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("kunkun_court_triggers")
	_ensure_collision()
	_ensure_marker()


func _ensure_collision() -> void:
	for child: Node in get_children():
		if child is CollisionShape3D:
			return
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 1.65
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.85, 0.0)
	add_child(cs)


func _ensure_marker() -> void:
	if get_node_or_null("CourtRing") != null:
		return
	var ring_inst: MeshInstance3D = MeshInstance3D.new()
	ring_inst.name = "CourtRing"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.62
	torus.outer_radius = 0.72
	torus.rings = 24
	torus.ring_segments = 12
	ring_inst.mesh = torus
	ring_inst.position = Vector3(0.0, 0.06, 0.0)
	var ring_mat: StandardMaterial3D = StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.98, 0.56, 0.14, 0.92)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.98, 0.50, 0.10)
	ring_mat.emission_energy_multiplier = 0.85
	ring_mat.roughness = 0.45
	ring_inst.material_override = ring_mat
	add_child(ring_inst)

	_label = Label3D.new()
	_label.name = "PromptLabel"
	_label.position = Vector3(0.0, 1.55, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 38
	_label.pixel_size = 0.0032
	_label.outline_size = 6
	_label.modulate = Color(1.0, 0.88, 0.44, 0.96)
	_label.text = "1v1 投篮挑战"
	add_child(_label)


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	if _controller != null and _controller.is_duel_active():
		return "投篮对决进行中…"
	if not prompt_override.is_empty():
		return prompt_override
	return "按 E 挑战坤坤 1v1 投篮"


func on_interact() -> void:
	if _controller == null:
		return
	if _controller.is_duel_active():
		return
	_controller.start_duel()


func on_pickup() -> void:
	on_interact()
