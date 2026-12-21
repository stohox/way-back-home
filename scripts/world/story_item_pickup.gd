## 剧情/任务物品拾取器（不触发时空穿越，仅收入背包并推进任务）
class_name StoryItemPickup
extends Area3D

@export var item_id: String = "vintage_cumin_jar"
@export var item_name: String = "2008 铁皮孜然罐"
@export var visible_in_eras: Array[String] = ["2008"]
@export var accent_color: Color = Color(0.86, 0.28, 0.16)

var _mesh_root: Node3D = null


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	_ensure_collision()
	_ensure_visual()

	if EraController != null:
		EraController.era_changed.connect(_on_era_changed)
	if GameState != null:
		GameState.backpack_updated.connect(_refresh_state)
	_refresh_state()


func _ensure_collision() -> void:
	for ch in get_children():
		if ch is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.72
	cs.shape = sp
	add_child(cs)


func _ensure_visual() -> void:
	if get_node_or_null("Visual") != null:
		return
	_mesh_root = Node3D.new()
	_mesh_root.name = "Visual"
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.11
	cyl.bottom_radius = 0.11
	cyl.height = 0.24
	mi.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = accent_color
	mat.roughness = 0.45
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.78, 0.35)
	mat.emission_energy_multiplier = 0.45
	mi.material_override = mat
	mi.position = Vector3(0.0, 0.12, 0.0)
	_mesh_root.add_child(mi)
	add_child(_mesh_root)


func _refresh_state() -> void:
	var era := EraController.current_era if EraController != null else "2008"
	var collected := GameState != null and GameState.has_backpack_item(item_id)
	var show := (era in visible_in_eras) and not collected
	visible = show
	monitorable = show
	monitoring = show


func get_interaction_prompt() -> String:
	return "按 E 拾起 %s" % item_name


func on_pickup() -> void:
	if not visible:
		return
	var era := EraController.current_era if EraController != null else "2008"
	if AudioBus != null:
		AudioBus.play_sfx("pickup", -2.0)
	if GameState != null:
		GameState.collect_item(item_id, era)
	var cur := get_tree().current_scene
	var hud := cur.get_node_or_null("HUD") if cur != null else null
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已收入背包：%s" % item_name, 2.4)
	_refresh_state()


func _on_era_changed(_new_era: String) -> void:
	_refresh_state()
