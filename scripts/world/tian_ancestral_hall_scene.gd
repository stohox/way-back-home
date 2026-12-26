## 田六村 · 「田氏宗祠」二进合院室内参观场景（TianAncestralHallScene）
##
## 遵循与 TownMuseumScene 相同的零侵入室内架构：
##   - 南门厅（Z ∈ [+9.5, +13.0]）：朱红双扇正门（按 E 返回田六村宗祠大门石狮前）
##   - 中央露天青石天井（Z ∈ [-1.5, +9.5]）：四水归堂排水石槽、红柱东西游廊、双青石太平缸、抬头可见双年代天光
##   - 西厢廊：《田氏家训》木刻楹联展壁（按 E 研读）
##   - 东厢廊：2008 宗族旧照墙 ↔ 2026 重修功德碑（按 T 实时感受十八年变迁，按 E 瞻读）
##   - 北侧正殿「追远堂」（Z ∈ [-12.0, -1.5]）：三级青石台基、金字堂匾、历代先祖神位牌坊、供案烛台、
##     青铜大香炉（按 E 上香鞠躬）与《田氏宗谱》木雕展台（按 E 翻阅家族史）
class_name TianAncestralHallScene
extends Node3D

const HALL_W := 18.0
const HALL_D := 26.0
const MODULE_KEY := "tian_ancestral_hall"
const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

signal interaction_triggered(kind: String, message: String)

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var player: CharacterBody3D = $Player
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: CanvasLayer = $HUD

var scene_id: String = "tian_ancestral_hall"
var current_era: String = "2008"
var incense_count: int = 0
var read_topics: Array[String] = []

var _env: Environment = null
var _sun: DirectionalLight3D = null
var _serif_font: Font = null
var _east_stele_label: Label3D = null
var _era_2008_nodes: Array[Node3D] = []
var _era_2026_nodes: Array[Node3D] = []
var _candle_lights: Array[OmniLight3D] = []
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	SceneManager.current_scene_id = scene_id
	if ResourceLoader.exists(SERIF_FONT_PATH):
		_serif_font = load(SERIF_FONT_PATH) as Font

	_load_stats()
	_ensure_transition_layer()
	_mount_shared_ui()
	_setup_env_and_lights()
	_build_courtyard_architecture()
	_build_main_hall_sanctuary()
	_build_side_galleries()
	_build_exit_portal()
	_build_lore_toast()

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)
	if hud != null:
		NarrationSystem.register_hud(hud)
		if hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", scene_id, EraController.current_era if EraController != null else "2008")
		if hud.has_method("show_toast"):
			hud.call("show_toast", "步入田氏宗祠 · 中央为露天青石天井，北首为「追远堂」正殿", 3.6)

	var init_era := EraController.current_era if EraController != null else "2008"
	_apply_era(init_era)
	if EraController != null and not EraController.era_changed.is_connected(_apply_era):
		EraController.era_changed.connect(_apply_era)

	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", init_era)

	if player != null:
		player.global_position = Vector3(0.0, 0.05, 10.6)
		player.rotation.y = 0.0

	GameState.on_scene_entered(scene_id)


func _load_stats() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved := GameState.get_module(MODULE_KEY)
	incense_count = maxi(0, int(saved.get("incense_count", 0)))
	read_topics.clear()
	var rt: Variant = saved.get("read_topics", [])
	if rt is Array:
		for t in rt:
			var s := str(t)
			if not s.is_empty() and s not in read_topics:
				read_topics.append(s)


func _save_stats() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "incense_count", incense_count, false)
	GameState.patch_module(MODULE_KEY, "read_topics", read_topics.duplicate(), false)
	GameState.patch_module(MODULE_KEY, "entered_interior", true, true)


func _ensure_transition_layer() -> void:
	if transition_overlay == null:
		return
	if transition_overlay.get_parent() == self:
		var layer := CanvasLayer.new()
		layer.name = "TransitionLayer"
		layer.layer = 30
		add_child(layer)
		remove_child(transition_overlay)
		layer.add_child(transition_overlay)


func _mount_shared_ui() -> void:
	for entry in [
		["PauseMenu", "res://scenes/ui/pause_menu.tscn"],
		["DebugKeys", "res://scenes/ui/debug_keys.tscn"],
		["MobileControls", "res://scenes/ui/mobile_controls.tscn"],
		["DialogueUI", "res://scenes/ui/dialogue_ui.tscn"],
	]:
		if get_node_or_null(entry[0]) == null:
			var packed := load(entry[1]) as PackedScene
			if packed != null:
				var inst := packed.instantiate()
				add_child(inst)
				if entry[0] == "MobileControls" and inst.has_method("set_combat_mode"):
					inst.call("set_combat_mode", false)


func _setup_env_and_lights() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var smat := ProceduralSkyMaterial.new()
	smat.sky_top_color = Color(0.28, 0.46, 0.72)
	smat.sky_horizon_color = Color(0.84, 0.78, 0.66)
	sky.sky_material = smat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.92, 0.84, 0.72)
	_env.ambient_light_energy = 0.65
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	if world_env != null:
		world_env.environment = _env

	_sun = DirectionalLight3D.new()
	_sun.name = "CourtyardSun"
	_sun.light_color = Color(1.0, 0.88, 0.68)
	_sun.light_energy = 1.25
	_sun.rotation_degrees = Vector3(-56.0, 26.0, 0.0)
	_sun.shadow_enabled = true
	add_child(_sun)

	for lp in [
		[Vector3(0.0, 4.6, -7.2), Color(1.0, 0.74, 0.36), 2.8, 14.0],
		[Vector3(-4.2, 4.2, -5.0), Color(1.0, 0.78, 0.44), 1.8, 12.0],
		[Vector3(4.2, 4.2, -5.0), Color(1.0, 0.78, 0.44), 1.8, 12.0],
		[Vector3(0.0, 4.0, 10.6), Color(1.0, 0.72, 0.38), 1.8, 11.0],
	]:
		var ol := OmniLight3D.new()
		ol.position = lp[0]
		ol.light_color = lp[1]
		ol.light_energy = lp[2]
		ol.omni_range = lp[3]
		add_child(ol)
		_candle_lights.append(ol)


func _build_courtyard_architecture() -> void:
	var stone_mat := _mat(Color(0.46, 0.45, 0.43), 0.88)
	var dark_stone := _mat(Color(0.32, 0.31, 0.30), 0.85)
	var wall_mat := _mat(Color(0.84, 0.81, 0.75), 0.90)
	var crimson_mat := _mat(Color(0.56, 0.14, 0.12), 0.56)
	var wood_dark := _mat(Color(0.24, 0.14, 0.09), 0.72)
	var roof_mat := _mat(Color(0.20, 0.22, 0.25), 0.82)

	# 1. 整体青石地面与四面院墙碰撞
	_add_static_box("CourtyardFloor", Vector3(0.0, -0.1, 0.0), Vector3(HALL_W, 0.2, HALL_D), stone_mat)
	_add_static_box("NorthWall", Vector3(0.0, 3.2, -HALL_D * 0.5), Vector3(HALL_W + 0.6, 6.4, 0.5), wall_mat)
	_add_static_box("SouthWall", Vector3(0.0, 2.8, HALL_D * 0.5), Vector3(HALL_W + 0.6, 5.6, 0.5), wall_mat)
	_add_static_box("WestWall", Vector3(-HALL_W * 0.5, 2.8, 0.0), Vector3(0.5, 5.6, HALL_D), wall_mat)
	_add_static_box("EastWall", Vector3(HALL_W * 0.5, 2.8, 0.0), Vector3(0.5, 5.6, HALL_D), wall_mat)

	# 2. 中央露天青石天井（四水归堂凹槽边框）
	for edge in [
		[Vector3(0.0, 0.03, 0.4), Vector3(8.6, 0.08, 0.28)],
		[Vector3(0.0, 0.03, 7.6), Vector3(8.6, 0.08, 0.28)],
		[Vector3(-4.2, 0.03, 4.0), Vector3(0.28, 0.08, 7.2)],
		[Vector3(4.2, 0.03, 4.0), Vector3(0.28, 0.08, 7.2)],
	]:
		_add_visual_box("TianjingCurb", edge[0], edge[1], dark_stone)

	# 3. 屋顶结构（南门厅屋顶 + 东西游廊屋檐 + 北正殿高顶，中央天井露天采光！）
	_add_visual_box("SouthGateRoof", Vector3(0.0, 5.1, 10.6), Vector3(HALL_W, 0.35, 5.0), roof_mat)
	_add_visual_box("MainHallRoof", Vector3(0.0, 6.2, -7.2), Vector3(HALL_W, 0.42, 11.6), roof_mat)
	_add_visual_box("WestCorridorRoof", Vector3(-6.8, 4.4, 3.6), Vector3(4.6, 0.30, 10.4), roof_mat)
	_add_visual_box("EastCorridorRoof", Vector3(6.8, 4.4, 3.6), Vector3(4.6, 0.30, 10.4), roof_mat)

	# 4. 朱红梁柱与石柱础（东西游廊 + 正殿前柱）
	var pillar_positions := [
		Vector3(-4.8, 0.0, 8.4), Vector3(4.8, 0.0, 8.4),
		Vector3(-4.8, 0.0, 4.0), Vector3(4.8, 0.0, 4.0),
		Vector3(-4.8, 0.0, -0.6), Vector3(4.8, 0.0, -0.6),
		Vector3(-6.8, 0.0, -2.2), Vector3(-2.6, 0.0, -2.2),
		Vector3(2.6, 0.0, -2.2), Vector3(6.8, 0.0, -2.2),
		Vector3(-6.8, 0.0, -8.5), Vector3(6.8, 0.0, -8.5),
	]
	for pp in pillar_positions:
		var h := 5.8 if pp.z <= -2.0 else 4.3
		var base_pl := _add_visual_box("PillarBase", Vector3(pp.x, 0.14, pp.z), Vector3(0.46, 0.28, 0.46), dark_stone)
		base_pl.visible = true
		var cyl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16
		cm.bottom_radius = 0.18
		cm.height = h
		cyl.mesh = cm
		cyl.material_override = crimson_mat
		cyl.position = Vector3(pp.x, h * 0.5 + 0.1, pp.z)
		add_child(cyl)

	# 5. 天井两侧青石太平缸 + 檐下红灯笼
	for sx in [-3.4, 3.4]:
		var vat := MeshInstance3D.new()
		var vmesh := CylinderMesh.new()
		vmesh.top_radius = 0.56
		vmesh.bottom_radius = 0.42
		vmesh.height = 0.88
		vat.mesh = vmesh
		vat.material_override = dark_stone
		vat.position = Vector3(sx, 0.44, 6.5)
		add_child(vat)

	var lantern_mat := _mat(Color(0.95, 0.16, 0.14), 0.55)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.36, 0.12)
	lantern_mat.emission_energy_multiplier = 1.6
	for lp in [Vector3(-3.2, 4.2, -1.6), Vector3(3.2, 4.2, -1.6), Vector3(-2.2, 3.8, 9.2), Vector3(2.2, 3.8, 9.2)]:
		var lan := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.22
		sp.height = 0.38
		lan.mesh = sp
		lan.material_override = lantern_mat
		lan.position = lp
		add_child(lan)

	# 6. 正殿台基缓坡台阶（三步缓台，角色顺滑走上正殿！）
	_add_static_box("MainHallDeck", Vector3(0.0, 0.18, -7.2), Vector3(17.4, 0.36, 10.6), dark_stone)
	_add_static_box("MainHallStep1", Vector3(0.0, 0.06, -1.35), Vector3(6.8, 0.12, 0.55), stone_mat)
	_add_static_box("MainHallStep2", Vector3(0.0, 0.12, -1.75), Vector3(6.4, 0.24, 0.45), stone_mat)

	# 顶部横梁装饰
	_add_visual_box("FrontBeam", Vector3(0.0, 4.7, -2.2), Vector3(16.0, 0.34, 0.34), wood_dark)


func _build_main_hall_sanctuary() -> void:
	var wood_red := _mat(Color(0.42, 0.11, 0.09), 0.52)
	var wood_dark := _mat(Color(0.18, 0.10, 0.06), 0.62)
	var gold_mat := _mat(Color(0.92, 0.74, 0.26), 0.32, 0.58)
	var bronze_mat := _mat(Color(0.30, 0.24, 0.16), 0.48, 0.45)

	# 1. 正殿高悬金字堂匾「追 远 堂」
	_add_visual_box("HallPlaqueBoard", Vector3(0.0, 4.75, -2.0), Vector3(3.8, 1.05, 0.14), wood_dark)
	_add_label("追 远 堂", Vector3(0.0, 4.75, -1.91), 92, 0.0062, Color(0.99, 0.84, 0.36))

	# 2. 正中先祖神位龛与历代神主牌坊
	_add_static_box("AltarShrine", Vector3(0.0, 2.05, -10.8), Vector3(5.6, 3.4, 1.4), wood_red)
	_add_visual_box("ShrineTopTrim", Vector3(0.0, 3.85, -10.7), Vector3(6.0, 0.26, 1.6), gold_mat)
	_add_label("田氏历代先祖神位", Vector3(0.0, 3.25, -10.02), 54, 0.0044, Color(1.0, 0.86, 0.38))

	for px in [-1.5, -0.75, 0.0, 0.75, 1.5]:
		var tablet := _add_visual_box("AncestorTablet", Vector3(px, 2.05, -10.0), Vector3(0.32, 0.92, 0.08), wood_dark)
		tablet.visible = true
		_add_visual_box("TabletGoldBorder", Vector3(px, 2.05, -9.95), Vector3(0.24, 0.76, 0.02), gold_mat)

	# 3. 八仙长条朱红供案 + 红烛 + 青铜大香炉
	_add_static_box("AltarTable", Vector3(0.0, 0.96, -8.4), Vector3(4.6, 1.18, 1.25), wood_red)
	_add_visual_box("IncenseBurner", Vector3(0.0, 1.78, -8.3), Vector3(0.86, 0.46, 0.56), bronze_mat)
	for cx in [-1.6, 1.6]:
		var cdl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.06
		cm.height = 0.42
		cdl.mesh = cm
		cdl.material_override = _mat(Color(0.86, 0.14, 0.12), 0.5)
		cdl.position = Vector3(cx, 1.76, -8.3)
		add_child(cdl)

	# 4. 案前跪垫 + 上香交互点（物理层 2）
	_add_visual_box("KneelMat", Vector3(0.0, 0.42, -6.9), Vector3(1.2, 0.10, 0.72), _mat(Color(0.62, 0.18, 0.14), 0.85))
	_spawn_interactable(
		"InteriorIncenseTrigger",
		Vector3(0.0, 0.40, -7.2),
		"按 E 在追远堂敬香鞠躬",
		"incense"
	)

	# 5. 正殿东侧《田氏宗谱》木雕展台
	_add_static_box("GenealogyDesk", Vector3(4.4, 0.88, -6.8), Vector3(1.8, 1.05, 1.1), wood_dark)
	_add_visual_box("GenealogyBook", Vector3(4.4, 1.44, -6.8), Vector3(0.85, 0.08, 0.58), _mat(Color(0.86, 0.80, 0.65), 0.78))
	_add_label("《田氏宗谱》", Vector3(4.4, 2.05, -6.8), 38, 0.0030, Color(1.0, 0.88, 0.52), true)
	_spawn_interactable(
		"GenealogyTrigger",
		Vector3(4.4, 0.40, -6.4),
		"按 E 翻阅《田氏宗谱》",
		"genealogy"
	)


func _build_side_galleries() -> void:
	var wood_dark := _mat(Color(0.18, 0.11, 0.07), 0.65)
	var stone_stele := _mat(Color(0.28, 0.29, 0.31), 0.74)

	# 西厢廊：《田氏家训》木刻楹联展壁
	var west_board := _add_visual_box("MottoBoard", Vector3(-8.55, 2.2, 3.6), Vector3(0.14, 2.3, 4.8), wood_dark)
	west_board.visible = true
	var motto_lbl := _add_label(
		"【田氏家训】\n耕读传家久 · 诗书继世长\n孝悌敦宗睦邻 · 勤俭克己持家",
		Vector3(-8.44, 2.2, 3.6),
		42,
		0.0034,
		Color(0.98, 0.86, 0.44)
	)
	motto_lbl.rotation_degrees.y = 90.0
	_spawn_interactable("MottoTrigger", Vector3(-7.4, 0.05, 3.6), "按 E 研读《田氏家训》", "motto")

	# 东厢廊：2008 宗族旧照墙 ↔ 2026 修祠功德碑
	var east_board := _add_visual_box("HistoryStele", Vector3(8.55, 2.2, 3.6), Vector3(0.18, 2.4, 4.6), stone_stele)
	east_board.visible = true
	_east_stele_label = _add_label("", Vector3(8.42, 2.2, 3.6), 40, 0.0033, Color(0.96, 0.92, 0.82))
	_east_stele_label.rotation_degrees.y = -90.0
	_spawn_interactable("SteleTrigger", Vector3(7.4, 0.05, 3.6), "按 E 瞻读宗祠碑记", "stele")

	# 2008 专属：腊月祭祖木长桌与大红绸布；2026 专属：文保修缮铜牌
	var table_2008 := _add_visual_box("Table2008", Vector3(-4.4, 0.84, -6.8), Vector3(1.8, 0.96, 1.1), _mat(Color(0.54, 0.16, 0.12), 0.72))
	_era_2008_nodes.append(table_2008)

	var plaque_2026 := _add_visual_box("HeritagePlaque2026", Vector3(-4.4, 1.25, -6.8), Vector3(1.2, 1.5, 0.16), _mat(Color(0.74, 0.58, 0.26), 0.38, 0.5))
	_era_2026_nodes.append(plaque_2026)


func _build_exit_portal() -> void:
	var door_mat := _mat(Color(0.48, 0.14, 0.10), 0.62)
	_add_visual_box("SouthExitDoor", Vector3(0.0, 1.65, 12.68), Vector3(3.2, 3.3, 0.18), door_mat)
	var lbl := _add_label("走出田氏宗祠 · 返回田六村", Vector3(0.0, 3.6, 12.52), 42, 0.0034, Color(1.0, 0.90, 0.56))
	lbl.rotation_degrees.y = 180.0
	_spawn_interactable("ExitHallTrigger", Vector3(0.0, 0.05, 12.0), "按 E 走出田氏宗祠（返回田六村）", "exit")


func _build_lore_toast() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 16
	add_child(layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 1.0
	_toast_panel.anchor_bottom = 1.0
	_toast_panel.offset_left = -380.0
	_toast_panel.offset_right = 380.0
	_toast_panel.offset_top = -136.0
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
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.74, 1.0))
	m.add_child(_toast_label)


func _apply_era(era: String) -> void:
	current_era = era
	var is_2008 := (era == "2008")
	for n in _era_2008_nodes:
		if is_instance_valid(n):
			n.visible = is_2008
	for n in _era_2026_nodes:
		if is_instance_valid(n):
			n.visible = not is_2008
	if _sun != null:
		_sun.light_color = Color(1.0, 0.88, 0.66) if is_2008 else Color(0.95, 0.82, 0.70)
		_sun.light_energy = 1.35 if is_2008 else 1.05
	if _east_stele_label != null:
		_east_stele_label.text = (
			"【2008 · 宗祠岁时记】\n清明祭祖 · 冬至修谱 · 除夕挂红灯\n田六村男女老幼齐聚天井看戏叙旧"
			if is_2008
			else "【2026 · 重修田氏宗祠功德碑】\n壬寅年乡贤集资重修青瓦飞檐与青石天井\n无论走多远，田六村永远是根"
		)
	if hud != null and hud.has_method("set_location_and_era"):
		hud.call("set_location_and_era", scene_id, era)


func trigger_interior_action(kind: String) -> String:
	if kind == "exit":
		if SceneManager != null:
			SceneManager.load_scene("zhangbang_town", "from_ancestral_hall")
		return "exit"

	var msg := ""
	match kind:
		"incense":
			incense_count += 1
			msg = "在追远堂先祖神位前敬上三炷清香，祈愿家人平安顺遂。（累计敬香 %d 次）" % incense_count
		"genealogy":
			msg = "【《田氏宗谱》】明末清初田氏先祖自江西迁入鄂东蕲春张塝田六村，距今已历十余世；末页还留着你 2008 年那代孩子们的名字。"
		"motto":
			msg = "【田氏家训】“耕读传家久，诗书继世长。”小时候看不懂牌匾上的字，长大后每次回来念一遍，心里反而格外踏实。"
		"stele":
			msg = (
				"【2008 岁时记】墙上贴着泛黄的冬至祭祖名单，爷爷的名字排在第三排最显眼的位置。"
				if current_era == "2008"
				else "【2026 重修功德碑】石碑上刻着全村在外打拼的乡亲名字——大家各奔东西，却把老家的宗祠修得比当年还亮堂。"
			)
		_:
			msg = "静静瞻仰田氏宗祠。"

	if kind not in read_topics:
		read_topics.append(kind)
	_save_stats()

	if _toast_panel != null and _toast_label != null:
		_toast_label.text = msg
		_toast_panel.visible = true
		_toast_timer = 4.8
	interaction_triggered.emit(kind, msg)
	return msg


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func _spawn_interactable(n_name: String, pos: Vector3, prompt: String, kind: String) -> Area3D:
	var area := Area3D.new()
	area.name = n_name
	area.position = pos
	area.collision_layer = 2
	area.collision_mask = 0

	var src := """extends Area3D
var _scene: Node = null
var _prompt: String = ""
var _kind: String = ""
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return _prompt
func on_interact() -> void:
	if _scene != null and _scene.has_method("trigger_interior_action"):
		_scene.call("trigger_interior_action", _kind)
func on_pickup() -> void:
	on_interact()
"""
	var sc := GDScript.new()
	sc.source_code = src
	sc.reload()
	area.set_script(sc)
	area.set("_scene", self)
	area.set("_prompt", prompt)
	area.set("_kind", kind)
	add_child(area)

	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 1.9
	cs.shape = sp
	cs.position = Vector3(0.0, 1.0, 0.0)
	area.add_child(cs)
	return area


func _mat(col: Color, rough: float, met: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m


func _add_visual_box(n_name: String, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _add_static_box(n_name: String, pos: Vector3, sz: Vector3, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = n_name
	sb.collision_layer = 1
	sb.position = pos
	add_child(sb)

	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = sz
	cs.shape = bx
	sb.add_child(cs)

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	return sb


func _add_label(txt: String, pos: Vector3, fsize: int, psize: float, col: Color, billboard: bool = false) -> Label3D:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.position = pos
	lbl.font_size = fsize
	lbl.pixel_size = psize
	lbl.outline_size = 8
	lbl.modulate = col
	lbl.outline_modulate = Color(0.14, 0.07, 0.03, 0.94)
	if billboard:
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if _serif_font != null:
		lbl.font = _serif_font
	add_child(lbl)
	return lbl
