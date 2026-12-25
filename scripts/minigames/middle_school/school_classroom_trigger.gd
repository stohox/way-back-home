## 张塝中学交互触发器（SchoolClassroomTrigger）
##
## 支持乒乓球开局与 Story B《张塝中学的未寄信》跨年代步骤（物理层 2 交互契约）。
class_name SchoolClassroomTrigger
extends Area3D

@export var trigger_kind: String = "pingpong"
@export var active_era: String = ""
@export var display_label: String = ""

var _plugin: MiddleSchoolPlugin = null


func setup(plugin: MiddleSchoolPlugin, kind: String, p_pos: Vector3, p_era: String = "", p_label: String = "") -> void:
	_plugin = plugin
	trigger_kind = kind
	position = p_pos
	active_era = p_era
	display_label = p_label


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("middle_school_triggers")
	_ensure_collision()
	_ensure_visuals()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	var init_era: String = _plugin.current_era if _plugin != null else (EraController.current_era if EraController != null else "2008")
	_sync_era(init_era)


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.45
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.85, 0.0)
	add_child(cs)


func _ensure_visuals() -> void:
	if get_node_or_null("SchoolLabel3D") != null:
		return
	var marker := MeshInstance3D.new()
	marker.name = "MarkerGlow"
	var sph := SphereMesh.new()
	sph.radius = 0.22
	sph.height = 0.44
	marker.mesh = sph
	marker.position = Vector3(0.0, 1.05, 0.0)
	var mat := StandardMaterial3D.new()
	match trigger_kind:
		"pingpong":
			mat.albedo_color = Color(0.98, 0.62, 0.18)
		"note_2026":
			mat.albedo_color = Color(0.95, 0.90, 0.64)
		"clue_2008":
			mat.albedo_color = Color(0.92, 0.36, 0.32)
		"bridge_sunset":
			mat.albedo_color = Color(1.0, 0.56, 0.36)
		_:
			mat.albedo_color = Color(0.72, 0.88, 1.0)
	mat.roughness = 0.45
	mat.emission_enabled = true
	mat.emission = mat.albedo_color * 0.45
	marker.material_override = mat
	add_child(marker)

	var lbl := Label3D.new()
	lbl.name = "SchoolLabel3D"
	lbl.position = Vector3(0.0, 1.68, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 34
	lbl.pixel_size = 0.0029
	lbl.outline_size = 6
	lbl.modulate = Color(1.0, 0.92, 0.74, 0.95)
	lbl.text = display_label if not display_label.is_empty() else _default_label()
	add_child(lbl)


func _default_label() -> String:
	match trigger_kind:
		"pingpong":
			return "水泥乒乓球台"
		"note_2026":
			return "教室课桌缝隙（2026）"
		"clue_2008":
			return "月考荣誉榜（2008）"
		"bridge_sunset":
			return "桥头晚霞 · 未寄信终章"
		_:
			return "教室旧物"


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active: bool = active_era.is_empty() or era == active_era
	visible = active
	collision_layer = 2 if active else 0


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	match trigger_kind:
		"pingpong":
			return "按 E 来一局乒乓球对拉"
		"note_2026":
			return "按 E 查看课桌缝里的半张字条"
		"clue_2008":
			return "按 E 查看 2008 荣誉榜旁线索"
		"bridge_sunset":
			return "按 E 拼合《未寄信》读完回信"
		"flashback":
			return "按 E 回忆张塝中学旧时光"
		_:
			return "按 E 互动"


func on_interact() -> void:
	if _plugin == null:
		return
	match trigger_kind:
		"pingpong":
			_plugin.start_pingpong()
		"note_2026", "clue_2008", "bridge_sunset":
			_plugin.interact_story_step(trigger_kind)
		"flashback":
			_plugin.show_next_flashback()


func on_pickup() -> void:
	on_interact()
