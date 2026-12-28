## 田六村 · 「田氏宗祠」建筑与青石板祠前广场插件（TianAncestralHallPlugin）
##
## 坐落于田六村北首青石高台（坐北朝南，正门朝 +Z 俯瞰全村主街，彻底避让 S205 公路及路缘石）：
##   - 加载轻量化成品 res://assets/models/buildings/bldg_tian_ancestral_hall.glb
##   - 配套全套 PBR 青石板台基与祠前广场（复用 opera_bluestone 贴图 + 世界三平面映射防拉伸）、青石条石镶边、青石望柱与高清金字匾额「田氏宗祠」
##   - 门前石狮台阶处挂物理层 2 交互点（按 E 瞻仰宗祠 / 推门进入室内参观），记录至 GameState.modules["tian_ancestral_hall"]
class_name TianAncestralHallPlugin
extends Node3D

const MODEL_PATH := "res://assets/models/buildings/bldg_tian_ancestral_hall.glb"
const BLUESTONE_ALBEDO := "res://assets/textures/opera_bluestone_albedo.png"
const BLUESTONE_NORMAL := "res://assets/textures/opera_bluestone_normal.png"
const MODULE_KEY := "tian_ancestral_hall"
## 宗祠主体中心：相对原 (-48, -403) 向东北微退至 (-43, -412)，让出 S205 弯道及路肩 >2.3m 净距，完全不影响道路交通
const HALL_CENTER := Vector3(-43.0, 0.02, -412.0)
const HALL_SCALE := 1.12
const BASE_ELEV := 0.16
const FORECOURT_WIDTH := 16.0
const FORECOURT_DEPTH := 8.5
const FORECOURT_Z_CENTER := 13.45
const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

signal hall_inspected(era: String, incense_count: int, lore_text: String)

var current_era: String = "2008"
var incense_count: int = 0
var visited_eras: Array[String] = []
var model_loaded: bool = false

var _hall_root: Node3D = null
var _lantern_lights: Array[OmniLight3D] = []
var _heritage_plaque: Label3D = null
var _toast_layer: CanvasLayer = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	position = HALL_CENTER
	_load_module_stats()
	_build_forecourt_and_incense()
	_build_ancestral_hall_model()
	_build_interact_trigger()
	_build_toast_ui()

	if EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)
	_apply_era(current_era)


func _load_module_stats() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	incense_count = maxi(0, int(saved.get("incense_count", 0)))
	visited_eras.clear()
	var raw_v: Variant = saved.get("visited_eras", [])
	if raw_v is Array:
		for e in raw_v:
			var s := str(e)
			if not s.is_empty() and s not in visited_eras:
				visited_eras.append(s)


func _save_module_stats() -> void:
	if GameState == null or not GameState.has_method("set_module"):
		return
	GameState.set_module(MODULE_KEY, {
		"incense_count": incense_count,
		"visited_eras": visited_eras.duplicate(),
	}, true)


func _build_bluestone_mat(tint: Color, rough: float, tile_scale: float = 0.45) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = rough
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(tile_scale, tile_scale, tile_scale)
	if ResourceLoader.exists(BLUESTONE_ALBEDO):
		m.albedo_texture = load(BLUESTONE_ALBEDO) as Texture2D
	if ResourceLoader.exists(BLUESTONE_NORMAL):
		m.normal_enabled = true
		m.normal_scale = 0.85
		m.normal_texture = load(BLUESTONE_NORMAL) as Texture2D
	return m


func _build_forecourt_and_incense() -> void:
	# 1. 全套 PBR 青石板台基与祠前广场（宽 16.0m x 深 8.5m，Z_local ∈ [+9.2, +17.7]，彻底脱离 S205 路面与路缘石）
	var court := StaticBody3D.new()
	court.name = "AncestralForecourt"
	court.collision_layer = 1
	add_child(court)

	var c_shape := CollisionShape3D.new()
	var c_box := BoxShape3D.new()
	c_box.size = Vector3(FORECOURT_WIDTH, 0.16, FORECOURT_DEPTH)
	c_shape.shape = c_box
	c_shape.position = Vector3(0.0, 0.04, FORECOURT_Z_CENTER)
	court.add_child(c_shape)

	# 宗祠底座青石台基碰撞（与广场形成 4cm 顺滑石阶过渡，高于后侧田埂防穿模）
	var base_cs := CollisionShape3D.new()
	var base_box := BoxShape3D.new()
	base_box.size = Vector3(14.2, 0.22, 19.0)
	base_cs.shape = base_box
	base_cs.position = Vector3(0.0, 0.05, 0.0)
	court.add_child(base_cs)

	var court_mat := _build_bluestone_mat(Color(0.90, 0.92, 0.94), 0.82, 0.45)
	var terrace_mat := _build_bluestone_mat(Color(0.80, 0.83, 0.86), 0.84, 0.45)
	var curb_mat := _build_bluestone_mat(Color(0.68, 0.71, 0.75), 0.80, 0.62)

	# 祠前青石板主广场（顶面 y_local = 0.12 -> y_world = 0.14）
	var slab := _box_mesh(Vector3(FORECOURT_WIDTH, 0.16, FORECOURT_DEPTH), court_mat)
	slab.name = "ForecourtBluestoneSlab"
	slab.position = Vector3(0.0, 0.04, FORECOURT_Z_CENTER)
	court.add_child(slab)

	# 宗祠主体青石高台基（顶面 y_local = 0.16 -> y_world = 0.18，统一青石板 PBR 材质）
	var base_pad := _box_mesh(Vector3(14.2, 0.22, 19.0), terrace_mat)
	base_pad.name = "AncestralHallBasePad"
	base_pad.position = Vector3(0.0, 0.05, 0.0)
	court.add_child(base_pad)

	# 广场南口居中青石引道（宽 5.0m x 长 3.1m，Z_local ∈ [+17.7, +20.8]，自然衔接至路边绿带，绝不侵入 S205 路肩）
	var apron := _box_mesh(Vector3(5.0, 0.10, 3.1), court_mat)
	apron.name = "ForecourtEntranceApron"
	apron.position = Vector3(0.0, 0.03, 19.25)
	court.add_child(apron)

	var apron_cs := CollisionShape3D.new()
	var apron_box := BoxShape3D.new()
	apron_box.size = Vector3(5.0, 0.10, 3.1)
	apron_cs.shape = apron_box
	apron_cs.position = Vector3(0.0, 0.03, 19.25)
	court.add_child(apron_cs)

	# 青石条石镶边（东西两侧 + 南沿两侧，中留 5.2m 敞开主入口）
	for sx in [-7.82, 7.82]:
		var side_curb := _box_mesh(Vector3(0.36, 0.20, FORECOURT_DEPTH), curb_mat)
		side_curb.position = Vector3(sx, 0.06, FORECOURT_Z_CENTER)
		court.add_child(side_curb)
	for sx_s in [-5.3, 5.3]:
		var front_curb := _box_mesh(Vector3(5.4, 0.20, 0.36), curb_mat)
		front_curb.position = Vector3(sx_s, 0.06, 17.52)
		court.add_child(front_curb)

	# 广场东西边缘与入口两侧传统青石望柱（带底座与柱帽，全青石材质；无粗糙方块香炉）
	var post_positions := [
		Vector3(-7.75, 0.12, 10.6),
		Vector3(-7.75, 0.12, 14.0),
		Vector3(-7.75, 0.12, 17.45),
		Vector3(7.75, 0.12, 10.6),
		Vector3(7.75, 0.12, 14.0),
		Vector3(7.75, 0.12, 17.45),
		Vector3(-2.80, 0.12, 17.45),
		Vector3(2.80, 0.12, 17.45),
	]
	for p in post_positions:
		var plinth := _box_mesh(Vector3(0.42, 0.16, 0.42), curb_mat)
		plinth.position = p + Vector3(0.0, 0.08, 0.0)
		court.add_child(plinth)
		var shaft := _box_mesh(Vector3(0.28, 0.66, 0.28), terrace_mat)
		shaft.position = p + Vector3(0.0, 0.49, 0.0)
		court.add_child(shaft)
		var cap := _box_mesh(Vector3(0.36, 0.12, 0.36), curb_mat)
		cap.position = p + Vector3(0.0, 0.88, 0.0)
		court.add_child(cap)


func _build_ancestral_hall_model() -> void:
	_hall_root = Node3D.new()
	_hall_root.name = "TianAncestralHallModel"
	_hall_root.position = Vector3(0.0, BASE_ELEV, 0.0)
	add_child(_hall_root)

	var packed := PlatformProfile.load_model_scene(MODEL_PATH)
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			inst.scale = Vector3.ONE * HALL_SCALE
			_hall_root.add_child(inst)
			model_loaded = true

	# 建筑主体碰撞体退至大门木门内侧（Z_front = 5.75），让玩家可以顺着石阶走近双扇正门推门入内！
	var body := StaticBody3D.new()
	body.name = "AncestralHallCollider"
	body.collision_layer = 1
	add_child(body)

	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12.2, 6.8, 14.5)
	cs.shape = box
	cs.position = Vector3(0.0, BASE_ELEV + 3.4, -1.50)
	body.add_child(cs)

	# 门前青石台阶简易可行走垫高碰撞（与模型石阶贴合，顺滑走上廊台）
	var step_cs := CollisionShape3D.new()
	var step_box := BoxShape3D.new()
	step_box.size = Vector3(5.6, 0.36, 2.2)
	step_cs.shape = step_box
	step_cs.position = Vector3(0.0, BASE_ELEV + 0.18, 6.9)
	body.add_child(step_cs)

	# 高清金字木匾「田 氏 宗 祠」（严格按 Blender 实测门廊原匾坐标 Z = 5.859 * 1.12 = 6.56 贴合不悬空！）
	var plaque_board := _box_mesh(Vector3(2.86, 0.88, 0.12), _make_mat(Color(0.14, 0.09, 0.06), 0.65))
	plaque_board.name = "AncestralPlaqueBoard"
	plaque_board.position = Vector3(0.0, BASE_ELEV + 3.58, 6.54)
	add_child(plaque_board)

	var plaque := Label3D.new()
	plaque.name = "AncestralPlaque3D"
	plaque.text = "田 氏 宗 祠"
	plaque.position = Vector3(0.0, BASE_ELEV + 3.58, 6.61)
	plaque.font_size = 76
	plaque.pixel_size = 0.0054
	plaque.outline_size = 10
	plaque.modulate = Color(0.98, 0.82, 0.34, 1.0)
	plaque.outline_modulate = Color(0.16, 0.07, 0.03, 0.95)
	if ResourceLoader.exists(SERIF_FONT_PATH):
		plaque.font = load(SERIF_FONT_PATH) as Font
	add_child(plaque)

	# 2026 修缮文保铭牌（紧贴东侧白墙立面）
	_heritage_plaque = Label3D.new()
	_heritage_plaque.name = "HeritageMarker3D"
	_heritage_plaque.text = "田六村 · 田氏宗祠\n（2022 年重修落成）"
	_heritage_plaque.position = Vector3(4.2, BASE_ELEV + 1.95, 6.42)
	_heritage_plaque.font_size = 30
	_heritage_plaque.pixel_size = 0.0026
	_heritage_plaque.outline_size = 6
	_heritage_plaque.modulate = Color(0.95, 0.91, 0.80, 0.94)
	add_child(_heritage_plaque)

	# 门廊双灯笼暖光（对齐模型两只红灯笼坐标）
	for lx in [-2.25, 2.25]:
		var light := OmniLight3D.new()
		light.position = Vector3(lx, BASE_ELEV + 2.75, 6.45)
		light.light_color = Color(1.0, 0.66, 0.34)
		light.light_energy = 1.6
		light.omni_range = 8.5
		add_child(light)
		_lantern_lights.append(light)


func _build_interact_trigger() -> void:
	# 1. 正门双扇木门入口（按 E 推门进入田氏宗祠内部参观）
	var door_trigger := Area3D.new()
	door_trigger.name = "AncestralDoorPortal"
	door_trigger.collision_layer = 2
	door_trigger.collision_mask = 0
	door_trigger.position = Vector3(0.0, BASE_ELEV + 0.36, 6.45)
	door_trigger.set_script(_make_trigger_script("enter_interior_scene", "按 E 推开正门 · 进入田氏宗祠参观"))
	door_trigger.set("_plugin", self)
	add_child(door_trigger)

	var dcs := CollisionShape3D.new()
	var dbox := BoxShape3D.new()
	dbox.size = Vector3(3.4, 2.6, 2.2)
	dcs.shape = dbox
	dcs.position = Vector3(0.0, 1.2, 0.0)
	door_trigger.add_child(dcs)

	var door_hint := Label3D.new()
	door_hint.name = "DoorEnterHint3D"
	door_hint.text = "推门参观（按 E）"
	door_hint.position = Vector3(0.0, 1.85, 0.55)
	door_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	door_hint.font_size = 34
	door_hint.pixel_size = 0.0026
	door_hint.outline_size = 6
	door_hint.modulate = Color(1.0, 0.92, 0.58, 0.94)
	door_trigger.add_child(door_hint)

	# 2. 石狮阶前瞻仰点（原粗糙方块香炉已清理，改设于门前青石广场中央偏北）
	var trigger := Area3D.new()
	trigger.name = "AncestralHallInteract"
	trigger.collision_layer = 2
	trigger.collision_mask = 0
	trigger.position = Vector3(0.0, 0.12, 10.6)
	trigger.set_script(_make_trigger_script("inspect_hall", "按 E 瞻仰田氏宗祠 · 敬祈家安"))
	trigger.set("_plugin", self)
	add_child(trigger)

	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 2.0
	cs.shape = sp
	cs.position = Vector3(0.0, 1.0, 0.0)
	trigger.add_child(cs)


func _make_trigger_script(method_name: String, prompt_text: String) -> GDScript:
	var src := """extends Area3D
var _plugin: Node = null
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return "%s"
func on_interact() -> void:
	if _plugin != null and _plugin.has_method("%s"):
		_plugin.call("%s")
func on_pickup() -> void:
	on_interact()
""" % [prompt_text, method_name, method_name]
	var script := GDScript.new()
	script.source_code = src
	script.reload()
	return script


func enter_interior_scene() -> void:
	if SceneManager != null:
		SceneManager.load_scene("tian_ancestral_hall")


func _build_toast_ui() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 15
	add_child(_toast_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_layer.add_child(root)

	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 1.0
	_toast_panel.anchor_bottom = 1.0
	_toast_panel.offset_left = -360.0
	_toast_panel.offset_right = 360.0
	_toast_panel.offset_top = -132.0
	_toast_panel.offset_bottom = -64.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	root.add_child(_toast_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	_toast_panel.add_child(m)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72, 1.0))
	m.add_child(_toast_label)


func _on_era_changed(new_era: String) -> void:
	_apply_era(new_era)


func _apply_era(era: String) -> void:
	current_era = era
	if _heritage_plaque != null:
		_heritage_plaque.visible = (era != "2008")
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.light_energy = 1.65 if era == "2008" else 2.25


func inspect_hall() -> String:
	incense_count += 1
	if current_era not in visited_eras:
		visited_eras.append(current_era)
	_save_module_stats()

	var lore := (
		"【2008 · 田氏宗祠】腊月里全村人在祠前贴春联、挂红灯，太公的族谱就供在正堂案上。（已上香 %d 次）" % incense_count
		if current_era == "2008"
		else "【2026 · 田氏宗祠】老屋翻了一茬又一茬，唯有村头的田氏宗祠青瓦依旧，石狮静静守着回家的路。（已上香 %d 次）" % incense_count
	)
	if _toast_panel != null and _toast_label != null:
		_toast_label.text = lore
		_toast_panel.visible = true
		_toast_timer = 4.6
	hall_inspected.emit(current_era, incense_count, lore)
	return lore


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _box_mesh(sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	return mi
