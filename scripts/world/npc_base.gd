## 双年代可交互 NPC 基类
##
## 挂载于物理层 2，复用 player.gd 的 1P/3P 交互检测与移动端按钮。
## 支持 2008 / 2026 模型与台词切换、对话转身朝向玩家、头顶 !/? 任务状态标，
## 以及在尚未放入 Tripo 成品 .glb 时自动提供高辨识度风格化占位外观。
class_name NpcBase
extends Area3D

@export var npc_id: String = ""
@export var display_name: String = "镇民"
@export var interaction_verb: String = "对话"
@export var visible_in_eras: Array[String] = ["2008", "2026"]
@export var dialogue_by_era: Dictionary = {}
@export var model_path_2008: String = ""
@export var model_path_2026: String = ""
@export var use_era_positions: bool = false
@export var position_2008: Vector3 = Vector3.ZERO
@export var position_2026: Vector3 = Vector3.ZERO
@export var accent_color_2008: Color = Color(0.85, 0.45, 0.25)
@export var accent_color_2026: Color = Color(0.28, 0.48, 0.72)

var _visual_root: Node3D = null
var _model_2008: Node3D = null
var _model_2026: Node3D = null
var _marker_label: Label3D = null
var _name_label: Label3D = null
var _default_yaw: float = 0.0
var _config_loaded: bool = false


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("npcs")
	_default_yaw = rotation.y

	_load_npc_config()
	_ensure_collision_shape()
	_ensure_visuals_and_labels()

	if EraController != null:
		EraController.era_changed.connect(_on_era_changed)
		_apply_era(EraController.current_era)
	else:
		_apply_era("2008")

	if QuestManager != null:
		QuestManager.quest_updated.connect(_on_quest_updated)
		QuestManager.quest_completed.connect(_on_quest_updated)
	if DialogueManager != null:
		DialogueManager.dialogue_ended.connect(_on_dialogue_ended)

	_refresh_quest_marker()


func _load_npc_config() -> void:
	if npc_id.is_empty() or _config_loaded:
		return
	var path := "res://data/npcs.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return
	for entry in (json.data as Dictionary).get("npcs", []):
		if entry is Dictionary and str((entry as Dictionary).get("id", "")) == npc_id:
			var cfg := entry as Dictionary
			display_name = str(cfg.get("name", display_name))
			interaction_verb = str(cfg.get("verb", interaction_verb))
			var eras: Variant = cfg.get("visible_in_eras", visible_in_eras)
			if eras is Array:
				visible_in_eras.clear()
				for e in eras:
					visible_in_eras.append(str(e))
			var dlgs: Variant = cfg.get("dialogues", {})
			if dlgs is Dictionary:
				dialogue_by_era = (dlgs as Dictionary).duplicate()
			var models: Variant = cfg.get("models", {})
			if models is Dictionary:
				model_path_2008 = str((models as Dictionary).get("2008", model_path_2008))
				model_path_2026 = str((models as Dictionary).get("2026", model_path_2026))
			var colors: Variant = cfg.get("placeholder_colors", {})
			if colors is Dictionary:
				if (colors as Dictionary).has("2008"):
					accent_color_2008 = Color.from_string(str(colors["2008"]), accent_color_2008)
				if (colors as Dictionary).has("2026"):
					accent_color_2026 = Color.from_string(str(colors["2026"]), accent_color_2026)
			_config_loaded = true
			return


func _ensure_collision_shape() -> void:
	for child in get_children():
		if child is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	cs.name = "InteractCollision"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.50
	cap.height = 1.76
	cs.shape = cap
	cs.position = Vector3(0.0, 0.90, 0.0)
	add_child(cs)


func _ensure_visuals_and_labels() -> void:
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	_model_2008 = _build_era_visual("Model2008", model_path_2008, accent_color_2008, false)
	_model_2026 = _build_era_visual("Model2026", model_path_2026, accent_color_2026, true)

	_name_label = get_node_or_null("NameLabel3D") as Label3D
	if _name_label == null:
		_name_label = Label3D.new()
		_name_label.name = "NameLabel3D"
		_name_label.position = Vector3(0.0, 1.88, 0.0)
		_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_name_label.font_size = 46
		_name_label.pixel_size = 0.0028
		_name_label.outline_size = 6
		_name_label.modulate = Color(0.98, 0.95, 0.86, 0.94)
		_name_label.outline_modulate = Color(0.08, 0.08, 0.12, 0.80)
		add_child(_name_label)
	_name_label.text = display_name

	_marker_label = get_node_or_null("QuestMarker3D") as Label3D
	if _marker_label == null:
		_marker_label = Label3D.new()
		_marker_label.name = "QuestMarker3D"
		_marker_label.position = Vector3(0.0, 2.16, 0.0)
		_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker_label.font_size = 56
		_marker_label.pixel_size = 0.0046
		_marker_label.outline_size = 8
		add_child(_marker_label)


func _build_era_visual(node_name: String, glb_path: String, shirt_color: Color, is_modern: bool) -> Node3D:
	var existing := _visual_root.get_node_or_null(node_name) as Node3D
	if existing != null:
		return existing

	if not glb_path.is_empty() and ResourceLoader.exists(glb_path):
		var packed := load(glb_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = node_name
				_visual_root.add_child(inst)
				_play_idle_if_present(inst)
				return inst

	# 若尚未配置专属成品 GLB，优先通过 NpcVariantFactory 实例化真实骨骼动画镇民（告别胶囊雪人占位！）
	var seed_val := absi((npc_id + ("_26" if is_modern else "_08")).hash())
	var recipe := NpcVariantFactory.build_random_recipe(seed_val, ["uncle"], false)
	var built := NpcVariantFactory.instantiate_variant(recipe, node_name)
	if bool(built.get("ok", false)):
		var vroot := built["root"] as Node3D
		if vroot != null:
			vroot.name = node_name
			_visual_root.add_child(vroot)
			return vroot

	# 极端兜底：仅在所有基础原型均不可用时使用极简占位
	var rig := Node3D.new()
	rig.name = node_name

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = shirt_color
	body_mat.roughness = 0.82

	var pants_mat := StandardMaterial3D.new()
	pants_mat.albedo_color = Color(0.18, 0.21, 0.26) if is_modern else Color(0.24, 0.23, 0.20)
	pants_mat.roughness = 0.88

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.86, 0.70, 0.56)
	skin_mat.roughness = 0.76

	var legs := MeshInstance3D.new()
	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.16
	leg_mesh.height = 0.86
	legs.mesh = leg_mesh
	legs.material_override = pants_mat
	legs.position = Vector3(0.0, 0.43, 0.0)
	rig.add_child(legs)

	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.21
	torso_mesh.height = 0.72
	torso.mesh = torso_mesh
	torso.material_override = body_mat
	torso.position = Vector3(0.0, 1.06, 0.0)
	rig.add_child(torso)

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.34
	head.mesh = head_mesh
	head.material_override = skin_mat
	head.position = Vector3(0.0, 1.56, 0.0)
	rig.add_child(head)

	# 若是新疆羊肉串大叔占位，戴上标志性花帽
	if "uyghur" in npc_id:
		var cap := MeshInstance3D.new()
		var cap_mesh := CylinderMesh.new()
		cap_mesh.top_radius = 0.13
		cap_mesh.bottom_radius = 0.155
		cap_mesh.height = 0.09
		cap.mesh = cap_mesh
		var cap_mat := StandardMaterial3D.new()
		cap_mat.albedo_color = Color(0.14, 0.16, 0.22)
		cap_mat.roughness = 0.75
		cap.material_override = cap_mat
		cap.position = Vector3(0.0, 1.71, 0.0)
		rig.add_child(cap)

	_visual_root.add_child(rig)
	return rig


func _play_idle_if_present(root: Node) -> void:
	var ap := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var skel := root.find_child("Skeleton3D", true, false) as Skeleton3D
	if ap != null:
		for candidate in ["Idle", "idle"]:
			if ap.has_animation(candidate):
				var anim := ap.get_animation(candidate)
				if anim != null:
					anim.loop_mode = Animation.LOOP_LINEAR
				ap.play(candidate)
				if skel != null:
					NpcVariantFactory.attach_natural_arm_relax(ap, skel)
				return


func _apply_era(era: String) -> void:
	var active := era in visible_in_eras
	visible = active
	monitorable = active
	monitoring = active

	if _model_2008 != null:
		_model_2008.visible = (era == "2008")
	if _model_2026 != null:
		_model_2026.visible = (era == "2026")
	if use_era_positions:
		position = position_2026 if era == "2026" else position_2008

	_refresh_quest_marker()


func _refresh_quest_marker() -> void:
	if _marker_label == null:
		return
	var era := EraController.current_era if EraController != null else "2008"
	var marker := ""
	if QuestManager != null and visible:
		marker = QuestManager.get_npc_marker(npc_id, era)
	_marker_label.text = marker
	_marker_label.visible = not marker.is_empty()
	if marker == "!":
		_marker_label.modulate = Color(1.0, 0.85, 0.22, 1.0)
	elif marker == "?":
		_marker_label.modulate = Color(0.45, 0.94, 1.0, 1.0)


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return "按 E 与 %s %s" % [display_name, interaction_verb]


func on_pickup() -> void:
	on_interact()


func on_interact() -> void:
	if not visible:
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	if EraController != null and EraController.is_transitioning:
		return

	_face_player()
	var era := EraController.current_era if EraController != null else "2008"
	var dlg_id := str(dialogue_by_era.get(era, dialogue_by_era.get("default", "")))
	if DialogueManager != null:
		DialogueManager.start_dialogue(dlg_id, npc_id, "%s · %s" % [display_name, era])


func _face_player() -> void:
	var tree := get_tree()
	if tree == null or _visual_root == null:
		return
	var player := tree.get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var to_p := player.global_position - global_position
	to_p.y = 0.0
	if to_p.length_squared() < 0.001:
		return
	var target_yaw := atan2(to_p.x, to_p.z) - rotation.y
	var tw := create_tween()
	tw.tween_property(_visual_root, "rotation:y", target_yaw, 0.22).set_trans(Tween.TRANS_SINE)


func _on_era_changed(new_era: String) -> void:
	_apply_era(new_era)


func _on_quest_updated(_quest_id: String) -> void:
	_refresh_quest_marker()


func _on_dialogue_ended(ended_npc: String, _dlg_id: String) -> void:
	if ended_npc == npc_id and _visual_root != null:
		var tw := create_tween()
		tw.tween_property(_visual_root, "rotation:y", 0.0, 0.35).set_trans(Tween.TRANS_SINE)
	_refresh_quest_marker()
