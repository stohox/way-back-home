## 田六村 · 「田氏宗祠」建筑与祠前广场插件（TianAncestralHallPlugin）
##
## 坐落于重新规划后的田六村最北端中轴（坐北朝南，正门朝 +Z 俯瞰全村主街）：
##   - 加载轻量化成品 res://assets/models/buildings/bldg_tian_ancestral_hall.glb
##   - 配套青石祠前广场、石香炉、石柱围栏、高清金字匾额「田氏宗祠」与双年代氛围灯光
##   - 门前石狮处挂物理层 2 交互点（按 E 瞻仰宗祠 / 上香祈福），记录至 GameState.modules["tian_ancestral_hall"]
class_name TianAncestralHallPlugin
extends Node3D

const MODEL_PATH := "res://assets/models/buildings/bldg_tian_ancestral_hall.glb"
const MODULE_KEY := "tian_ancestral_hall"
const HALL_CENTER := Vector3(-48.0, 0.02, -403.0)
const HALL_SCALE := 1.12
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


func _build_forecourt_and_incense() -> void:
	# 1. 青石板祠前广场（宽 19m x 深 13m，延伸至宗祠南侧 Z_local ∈ [+8.5, +21.5]）
	var court := StaticBody3D.new()
	court.name = "AncestralForecourt"
	court.collision_layer = 1
	add_child(court)

	var c_shape := CollisionShape3D.new()
	var c_box := BoxShape3D.new()
	c_box.size = Vector3(19.0, 0.16, 13.0)
	c_shape.shape = c_box
	c_shape.position = Vector3(0.0, -0.06, 14.5)
	court.add_child(c_shape)

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.55, 0.54, 0.51)
	stone_mat.roughness = 0.88

	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.42, 0.41, 0.39)
	curb_mat.roughness = 0.85

	var slab := _box_mesh(Vector3(19.0, 0.06, 13.0), stone_mat)
	slab.position = Vector3(0.0, 0.01, 14.5)
	court.add_child(slab)

	# 宗祠地坪石台底座
	var base_pad := _box_mesh(Vector3(14.0, 0.08, 19.2), curb_mat)
	base_pad.position = Vector3(0.0, 0.02, 0.0)
	court.add_child(base_pad)

	# 广场东西两侧石柱围栏（保留南口完全敞开迎街）
	for sx in [-9.1, 9.1]:
		for bz in [9.5, 13.0, 16.5, 20.0]:
			var post := _box_mesh(Vector3(0.34, 0.92, 0.34), curb_mat)
			post.position = Vector3(sx, 0.48, bz)
			court.add_child(post)

	# 2. 祠前青铜/石雕香炉（居中位于广场前部 Z_local = +13.2，远离台阶踏步）
	var bronze_mat := StandardMaterial3D.new()
	bronze_mat.albedo_color = Color(0.28, 0.25, 0.21)
	bronze_mat.metallic = 0.42
	bronze_mat.roughness = 0.55

	var burner := Node3D.new()
	burner.name = "StoneIncenseBurner"
	burner.position = Vector3(0.0, 0.04, 13.2)
	add_child(burner)

	var pedestal := _box_mesh(Vector3(1.15, 0.55, 0.82), curb_mat)
	pedestal.position = Vector3(0.0, 0.275, 0.0)
	burner.add_child(pedestal)

	var bowl := _box_mesh(Vector3(1.02, 0.48, 0.68), bronze_mat)
	bowl.position = Vector3(0.0, 0.78, 0.0)
	burner.add_child(bowl)

	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(0.95, 0.38, 0.16)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.42, 0.14)
	ember_mat.emission_energy_multiplier = 1.6
	for ix in [-0.18, 0.0, 0.18]:
		var stick := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.012
		cyl.bottom_radius = 0.012
		cyl.height = 0.34
		stick.mesh = cyl
		stick.position = Vector3(ix, 1.15, 0.0)
		stick.material_override = ember_mat
		burner.add_child(stick)


func _build_ancestral_hall_model() -> void:
	_hall_root = Node3D.new()
	_hall_root.name = "TianAncestralHallModel"
	add_child(_hall_root)

	if ResourceLoader.exists(MODEL_PATH):
		var packed := load(MODEL_PATH) as PackedScene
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
	cs.position = Vector3(0.0, 3.4, -1.50)
	body.add_child(cs)

	# 门前青石台阶简易可行走垫高碰撞（与模型石阶贴合，顺滑走上廊台）
	var step_cs := CollisionShape3D.new()
	var step_box := BoxShape3D.new()
	step_box.size = Vector3(5.6, 0.36, 2.2)
	step_cs.shape = step_box
	step_cs.position = Vector3(0.0, 0.18, 6.9)
	body.add_child(step_cs)

	# 高清金字木匾「田 氏 宗 祠」（严格按 Blender 实测门廊原匾坐标 Z = 5.859 * 1.12 = 6.56 贴合不悬空！）
	var plaque_board := _box_mesh(Vector3(2.86, 0.88, 0.12), _make_mat(Color(0.14, 0.09, 0.06), 0.65))
	plaque_board.name = "AncestralPlaqueBoard"
	plaque_board.position = Vector3(0.0, 3.58, 6.54)
	add_child(plaque_board)

	var plaque := Label3D.new()
	plaque.name = "AncestralPlaque3D"
	plaque.text = "田 氏 宗 祠"
	plaque.position = Vector3(0.0, 3.58, 6.61)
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
	_heritage_plaque.position = Vector3(4.2, 1.95, 6.42)
	_heritage_plaque.font_size = 30
	_heritage_plaque.pixel_size = 0.0026
	_heritage_plaque.outline_size = 6
	_heritage_plaque.modulate = Color(0.95, 0.91, 0.80, 0.94)
	add_child(_heritage_plaque)

	# 门廊双灯笼暖光（对齐模型两只红灯笼坐标）
	for lx in [-2.25, 2.25]:
		var light := OmniLight3D.new()
		light.position = Vector3(lx, 2.75, 6.45)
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
	door_trigger.position = Vector3(0.0, 0.36, 6.45)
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

	# 2. 祠前香炉瞻仰点
	var trigger := Area3D.new()
	trigger.name = "AncestralHallInteract"
	trigger.collision_layer = 2
	trigger.collision_mask = 0
	trigger.position = Vector3(0.0, 0.0, 13.2)
	trigger.set_script(_make_trigger_script("inspect_hall", "按 E 祠前上香 · 瞻仰田氏宗祠"))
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
