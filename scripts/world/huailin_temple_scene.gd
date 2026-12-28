## 田六村西山顶 · 「懷林庵」三进佛寺室内外一体参观场景（HuailinTempleScene）
##
## 严格按中国传统三进佛寺规制打造：
##   1. 第一进 · 天王殿（Z ∈ [+14.5, +24.5]，室内挑高 6.4m）：
##      - 中央须弥座供奉 statue_maitreya_weituo.glb（正面笑口弥勒佛迎客，背面韦驮菩萨护法面向大雄宝殿）
##      - 东西两厢台基分列四大天王（加载 statue_tianwang_east.glb，四尊配专属方位名牌与微调神光）
##   2. 第二进 · 露天中庭内景（Z ∈ [-4.5, +14.5]，24m x 19m 完全露天）：
##      - 抬头可见真实天空、双年代日照（2008 夏日朗晴 ↔ 2026 暮色霞光）
##      - 全域 PBR 青石板地面、黄土斑驳围墙 + 黛瓦顶 + 东西红柱游廊 + 中央青铜三足大香炉 + 院中香樟古树与翠竹
##   3. 第三进 · 高大宏伟的大雄宝殿（Z ∈ [-24.0, -4.5]，殿内挑高 10.6m）：
##      - 三级青石宽阶踏上 0.90m 高台，高悬金字匾额「大雄宝殿」
##      - 1.25m 须弥大佛坛上庄严并列三尊宏伟金身大佛（复制 statue_shakyamuni_buddha.glb：居中释迦牟尼 5.2m、左右药师佛/阿弥陀佛 4.5m）
##      - 配暖金佛光、朱红供案、烛台、功德箱与三个红绸拜垫，按 E 上香礼佛持久化至 GameState.modules["huailin_temple"]
class_name HuailinTempleScene
extends Node3D

const HALL_W := 24.0
const MODULE_KEY := "huailin_temple"
const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

const BLUESTONE_ALBEDO := "res://assets/textures/opera_bluestone_albedo.png"
const BLUESTONE_NORMAL := "res://assets/textures/opera_bluestone_normal.png"
const PLASTER_ALBEDO := "res://assets/textures/hubei_pbr/tex_old_brick_plaster.png"
const CAMPHOR_GLB := "res://assets/models/props_opt/veg_camphor_tree.glb"
const BAMBOO_GLB := "res://assets/models/props_opt/veg_bamboo_clump.glb"

const MAITREYA_GLB := "res://assets/models/props/statue_maitreya_weituo.glb"
const MAITREYA_GLB_MOBILE := "res://assets/models/props/statue_maitreya_weituo_mobile.glb"
const TIANWANG_GLB := "res://assets/models/props/statue_tianwang_east.glb"
const TIANWANG_GLB_MOBILE := "res://assets/models/props/statue_tianwang_east_mobile.glb"
const BUDDHA_GLB := "res://assets/models/props/statue_shakyamuni_buddha.glb"
const BUDDHA_GLB_MOBILE := "res://assets/models/props/statue_shakyamuni_buddha_mobile.glb"

signal temple_action_triggered(kind: String, message: String)

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var player: CharacterBody3D = $Player
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: CanvasLayer = $HUD

var scene_id: String = "huailin_temple"
var current_era: String = "2008"
var incense_count: int = 0
var worship_count: int = 0
var loaded_statue_count: int = 0
var daxiong_buddha_count: int = 0
var tianwang_count: int = 0
var has_chant_bgm: bool = false

const CHANT_DUCK_SOURCE := "huailin_temple_interior"

var _env: Environment = null
var _sun: DirectionalLight3D = null
var _serif_font: Font = null
var _chant_player: AudioStreamPlayer = null
var _lights: Array[OmniLight3D] = []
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
	_build_three_courtyard_shell()
	_build_tianwang_hall_statues()
	_build_open_courtyard_garden()
	_build_daxiong_hall_three_buddhas()
	_build_exit_portal()
	_build_lore_toast()

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)
	if hud != null:
		NarrationSystem.register_hud(hud)
		if hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", scene_id, EraController.current_era if EraController != null else "2008")
		if hud.has_method("show_toast"):
			hud.call("show_toast", "步入懷林庵 · 前为天王殿，中为露天清净庭院，后为高大宏伟的大雄宝殿", 4.2)

	var init_era := EraController.current_era if EraController != null else "2008"
	_apply_era(init_era)
	if EraController != null and not EraController.era_changed.is_connected(_apply_era):
		EraController.era_changed.connect(_apply_era)

	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", init_era)
	_start_temple_chant_bgm()

	if player != null:
		player.global_position = Vector3(0.0, 0.08, 22.8)
		player.rotation.y = 0.0

	GameState.on_scene_entered(scene_id)


func _start_temple_chant_bgm() -> void:
	if _chant_player == null:
		_chant_player = AudioStreamPlayer.new()
		_chant_player.name = "TempleChantBgm"
		_chant_player.bus = "Music"
		_chant_player.volume_db = -5.5
		add_child(_chant_player)
	var stream: AudioStream = null
	if AudioBus != null and AudioBus.has_method("get_bgm_stream"):
		stream = AudioBus.call("get_bgm_stream", "temple") as AudioStream
	if stream != null:
		_chant_player.stream = stream
		has_chant_bgm = true
		if AudioBus != null and AudioBus.has_method("set_music_duck"):
			AudioBus.call("set_music_duck", CHANT_DUCK_SOURCE, 0.0)
		_chant_player.play()


func _exit_tree() -> void:
	if EraController != null and EraController.era_changed.is_connected(_apply_era):
		EraController.era_changed.disconnect(_apply_era)
	if AudioBus != null and AudioBus.has_method("clear_music_duck"):
		AudioBus.call("clear_music_duck", CHANT_DUCK_SOURCE)


func _load_stats() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved := GameState.get_module(MODULE_KEY)
	incense_count = maxi(0, int(saved.get("incense_count", 0)))
	worship_count = maxi(0, int(saved.get("worship_count", 0)))


func _save_stats() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "incense_count", incense_count, false)
	GameState.patch_module(MODULE_KEY, "worship_count", worship_count, false)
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
	smat.sky_top_color = Color(0.24, 0.44, 0.72)
	smat.sky_horizon_color = Color(0.84, 0.80, 0.68)
	sky.sky_material = smat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.92, 0.86, 0.76)
	_env.ambient_light_energy = 0.68
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	if world_env != null:
		world_env.environment = _env

	_sun = DirectionalLight3D.new()
	_sun.name = "TempleCourtyardSun"
	_sun.light_color = Color(1.0, 0.90, 0.72)
	_sun.light_energy = 1.35
	_sun.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	_sun.shadow_enabled = true
	add_child(_sun)

	# 殿内庄严暖金照明（天王殿 + 大雄宝殿三尊大佛主光 + 侧光）
	for lp in [
		[Vector3(0.0, 5.2, 19.8), Color(1.0, 0.78, 0.42), 2.8, 16.0],
		[Vector3(-7.0, 4.8, 19.2), Color(1.0, 0.74, 0.38), 1.8, 12.0],
		[Vector3(7.0, 4.8, 19.2), Color(1.0, 0.74, 0.38), 1.8, 12.0],
		[Vector3(0.0, 8.6, -14.8), Color(1.0, 0.82, 0.44), 4.6, 24.0],
		[Vector3(-5.8, 7.6, -15.5), Color(1.0, 0.78, 0.40), 3.0, 18.0],
		[Vector3(5.8, 7.6, -15.5), Color(1.0, 0.78, 0.40), 3.0, 18.0],
	]:
		var ol := OmniLight3D.new()
		ol.position = lp[0]
		ol.light_color = lp[1]
		ol.light_energy = lp[2]
		ol.omni_range = lp[3]
		add_child(ol)
		_lights.append(ol)


func _build_three_courtyard_shell() -> void:
	var bluestone := _pbr_mat(Color(0.84, 0.87, 0.90), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.84, 0.42)
	var dark_stone := _pbr_mat(Color(0.58, 0.60, 0.64), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.86, 0.50)
	var ochre_wall := _pbr_mat(Color(0.86, 0.76, 0.54), PLASTER_ALBEDO, "", 0.92, 0.12)
	var sanctuary_wall := _mat(Color(0.42, 0.24, 0.14), 0.90) # 大雄宝殿庄严素雅暗赭墙面，衬托三尊金身大佛不杂乱
	var crimson := _mat(Color(0.44, 0.11, 0.09), 0.58)
	var wood_dark := _mat(Color(0.22, 0.13, 0.08), 0.72)
	var tile_roof := _mat(Color(0.19, 0.21, 0.24), 0.82)

	# 1. 全域青石板地板（Z ∈ [-24.5, +24.8]）
	_add_static_box("TempleBluestoneFloor", Vector3(0.0, -0.15, 0.15), Vector3(HALL_W, 0.30, 49.5), bluestone)

	# 2. 外围斑驳黄土高院墙 + 大雄宝殿素雅庄严内墙
	_add_static_box("SouthOuterWall", Vector3(0.0, 3.2, 24.6), Vector3(HALL_W + 0.6, 6.4, 0.55), ochre_wall)
	_add_static_box("NorthOuterWall", Vector3(0.0, 5.8, -24.2), Vector3(HALL_W + 0.6, 11.6, 0.60), sanctuary_wall)
	_add_static_box("WestOuterWall_Front", Vector3(-HALL_W * 0.5, 3.2, 19.5), Vector3(0.55, 6.4, 10.4), ochre_wall)
	_add_static_box("EastOuterWall_Front", Vector3(HALL_W * 0.5, 3.2, 19.5), Vector3(0.55, 6.4, 10.4), ochre_wall)
	_add_static_box("WestOuterWall_Court", Vector3(-HALL_W * 0.5, 2.6, 5.0), Vector3(0.55, 5.2, 19.2), ochre_wall)
	_add_static_box("EastOuterWall_Court", Vector3(HALL_W * 0.5, 2.6, 5.0), Vector3(0.55, 5.2, 19.2), ochre_wall)
	_add_static_box("WestOuterWall_Daxiong", Vector3(-HALL_W * 0.5, 5.8, -14.3), Vector3(0.60, 11.6, 20.0), sanctuary_wall)
	_add_static_box("EastOuterWall_Daxiong", Vector3(HALL_W * 0.5, 5.8, -14.3), Vector3(0.60, 11.6, 20.0), sanctuary_wall)

	# 院墙顶黛瓦帽檐
	_add_visual_box("WestWallCoping", Vector3(-HALL_W * 0.5, 5.3, 5.0), Vector3(0.95, 0.24, 19.2), tile_roof)
	_add_visual_box("EastWallCoping", Vector3(HALL_W * 0.5, 5.3, 5.0), Vector3(0.95, 0.24, 19.2), tile_roof)

	# 3. 第一进 · 天王殿（Z ∈ [+14.5, +24.5]，北墙留 6.4m 宽大穿堂门直通露天中庭）
	_add_static_box("TianwangNorthWall_L", Vector3(-7.6, 3.2, 14.5), Vector3(8.8, 6.4, 0.50), ochre_wall)
	_add_static_box("TianwangNorthWall_R", Vector3(7.6, 3.2, 14.5), Vector3(8.8, 6.4, 0.50), ochre_wall)
	_add_visual_box("TianwangArchLintel", Vector3(0.0, 5.2, 14.5), Vector3(6.6, 2.4, 0.54), ochre_wall)
	_add_visual_box("TianwangRoof", Vector3(0.0, 6.45, 19.5), Vector3(HALL_W + 0.8, 0.45, 10.6), tile_roof)
	_add_visual_box("TianwangBeam", Vector3(0.0, 5.75, 19.5), Vector3(HALL_W - 0.8, 0.36, 0.36), wood_dark)

	# 天王殿朱红内柱
	for px in [-5.4, 5.4]:
		for pz in [15.4, 23.2]:
			_add_pillar(Vector3(px, 0.0, pz), 6.2, 0.20, crimson, dark_stone)

	# 4. 第二进 · 露天中庭东西游廊（仅覆盖东西边 3.4m，中央 17m x 19m 100% 露天采光！）
	_add_visual_box("WestCloisterRoof", Vector3(-10.2, 4.2, 5.0), Vector3(3.8, 0.32, 19.0), tile_roof)
	_add_visual_box("EastCloisterRoof", Vector3(10.2, 4.2, 5.0), Vector3(3.8, 0.32, 19.0), tile_roof)
	for cz in [12.0, 7.5, 3.0, -1.5]:
		_add_pillar(Vector3(-8.6, 0.0, cz), 4.1, 0.16, crimson, dark_stone)
		_add_pillar(Vector3(8.6, 0.0, cz), 4.1, 0.16, crimson, dark_stone)

	# 5. 第三进 · 高大宏伟的大雄宝殿（Z ∈ [-24.0, -4.5]，室内挑高 10.6m！）
	# 三级青石宽阶缓步踏上 0.90m 高台基
	_add_static_box("DaxiongPlatform", Vector3(0.0, 0.45, -14.2), Vector3(HALL_W - 0.6, 0.90, 19.8), dark_stone)
	_add_static_box("DaxiongStep1", Vector3(0.0, 0.15, -2.55), Vector3(10.4, 0.30, 0.80), bluestone)
	_add_static_box("DaxiongStep2", Vector3(0.0, 0.30, -3.30), Vector3(9.8, 0.60, 0.78), bluestone)
	_add_static_box("DaxiongStep3", Vector3(0.0, 0.45, -4.05), Vector3(9.2, 0.90, 0.78), bluestone)

	# 大雄宝殿前立面（中留 9.6m 宏大敞开正门，加双层黛瓦飞檐，步入即可仰望三尊宏伟金身大佛！）
	_add_static_box("DaxiongFrontWall_L", Vector3(-8.4, 5.8, -4.6), Vector3(7.2, 11.4, 0.56), crimson)
	_add_static_box("DaxiongFrontWall_R", Vector3(8.4, 5.8, -4.6), Vector3(7.2, 11.4, 0.56), crimson)
	_add_visual_box("DaxiongFrontTransom", Vector3(0.0, 9.0, -4.6), Vector3(10.0, 4.6, 0.60), crimson)
	_add_visual_box("DaxiongFrontEave", Vector3(0.0, 10.9, -3.5), Vector3(HALL_W + 2.2, 0.42, 2.8), tile_roof)
	_add_visual_box("DaxiongGrandRoof", Vector3(0.0, 11.45, -14.3), Vector3(HALL_W + 1.2, 0.60, 20.6), tile_roof)

	# 殿内高耸朱红通天大柱 + 粗壮抬梁横木
	for px in [-8.4, -4.6, 4.6, 8.4]:
		_add_pillar(Vector3(px, 0.90, -5.4), 10.4, 0.28, crimson, dark_stone)
	for px in [-8.6, 8.6]:
		for pz in [-10.5, -15.5, -20.5]:
			_add_pillar(Vector3(px, 0.90, pz), 10.4, 0.28, crimson, dark_stone)
	for bz in [-6.5, -11.5, -16.5, -21.0]:
		_add_visual_box("DaxiongTimberBeam", Vector3(0.0, 10.4, bz), Vector3(HALL_W - 1.2, 0.48, 0.44), wood_dark)

	# 高悬金字巨匾「大 雄 宝 殿」
	_add_visual_box("DaxiongPlaqueBoard", Vector3(0.0, 7.1, -4.25), Vector3(5.2, 1.35, 0.18), wood_dark)
	_add_label("大 雄 宝 殿", Vector3(0.0, 7.1, -4.14), 108, 0.0074, Color(0.99, 0.84, 0.34))

	# 檐下暖光红灯笼
	var lan_mat := _mat(Color(0.95, 0.16, 0.14), 0.52)
	lan_mat.emission_enabled = true
	lan_mat.emission = Color(1.0, 0.38, 0.12)
	lan_mat.emission_energy_multiplier = 1.8
	for lp in [
		Vector3(-3.6, 5.8, -3.6), Vector3(3.6, 5.8, -3.6),
		Vector3(-3.0, 4.6, 15.2), Vector3(3.0, 4.6, 15.2),
		Vector3(-2.8, 4.6, 23.4), Vector3(2.8, 4.6, 23.4),
	]:
		var sp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.26
		sm.height = 0.44
		sp.mesh = sm
		sp.material_override = lan_mat
		sp.position = lp
		add_child(sp)


func _build_tianwang_hall_statues() -> void:
	var wood_red := _mat(Color(0.44, 0.12, 0.09), 0.56)
	var gold_mat := _mat(Color(0.92, 0.74, 0.26), 0.32, 0.58)
	var dark_stone := _pbr_mat(Color(0.56, 0.58, 0.62), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.86, 0.55)

	# 1. 中央须弥座 + 弥勒佛（正面朝南迎客）/ 韦驮菩萨（背面朝北护法大雄宝殿）
	_add_static_box("MaitreyaPedestal", Vector3(0.0, 0.45, 19.4), Vector3(2.8, 0.90, 2.8), wood_red)
	_add_visual_box("MaitreyaGoldTrim", Vector3(0.0, 0.92, 19.4), Vector3(2.96, 0.08, 2.96), gold_mat)
	if _spawn_scaled_glb("Statue_Maitreya_Weituo", MAITREYA_GLB, Vector3(0.0, 0.96, 19.4), 2.35, 0.0) != null:
		loaded_statue_count += 1
	_add_label("弥勒尊佛 · 背龛韦驮", Vector3(0.0, 3.65, 20.4), 38, 0.0028, Color(1.0, 0.88, 0.44), true)
	_spawn_interactable("MaitreyaTrigger", Vector3(0.0, 0.1, 21.3), "按 E 礼拜弥勒尊佛 · 笑口常开", "maitreya")

	# 2. 东西两厢神台 + 四大天王（左右各二尊，威严护法）
	var king_specs := [
		["Tianwang_East", "东方持国天王", Vector3(-8.4, 0.78, 21.0), 90.0],
		["Tianwang_South", "南方增长天王", Vector3(-8.4, 0.78, 17.4), 90.0],
		["Tianwang_West", "西方广目天王", Vector3(8.4, 0.78, 21.0), -90.0],
		["Tianwang_North", "北方多闻天王", Vector3(8.4, 0.78, 17.4), -90.0],
	]
	_add_static_box("TianwangBase_W", Vector3(-8.4, 0.39, 19.2), Vector3(2.8, 0.78, 7.6), dark_stone)
	_add_static_box("TianwangBase_E", Vector3(8.4, 0.39, 19.2), Vector3(2.8, 0.78, 7.6), dark_stone)
	for ks in king_specs:
		var pos: Vector3 = ks[2]
		var yaw_deg: float = float(ks[3])
		if _spawn_scaled_glb(str(ks[0]), TIANWANG_GLB, pos, 3.15, yaw_deg) != null:
			loaded_statue_count += 1
			tianwang_count += 1
		var lbl_off := Vector3(1.1 if pos.x < 0.0 else -1.1, 3.35, 0.0)
		_add_label(str(ks[1]), pos + lbl_off, 36, 0.0027, Color(1.0, 0.88, 0.50), true)

	_spawn_interactable("TianwangTrigger", Vector3(-6.2, 0.1, 19.2), "按 E 瞻仰四大天王护法金身", "tianwang")


func _build_open_courtyard_garden() -> void:
	var dark_stone := _pbr_mat(Color(0.52, 0.54, 0.58), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.84, 0.55)
	var bronze := _mat(Color(0.28, 0.23, 0.16), 0.44, 0.56)
	var gold_mat := _mat(Color(0.88, 0.70, 0.26), 0.36, 0.52)

	# 1. 露天中庭正中：青石八角基座 + 古铜大香炉（可上香祈福）
	_add_static_box("CourtyardBurnerPad", Vector3(0.0, 0.16, 5.4), Vector3(3.2, 0.32, 3.2), dark_stone)

	var legs := [Vector3(-0.55, 0.55, -0.45), Vector3(0.55, 0.55, -0.45), Vector3(0.0, 0.55, 0.55)]
	for lp in legs:
		var leg := MeshInstance3D.new()
		var lm := CylinderMesh.new()
		lm.top_radius = 0.09
		lm.bottom_radius = 0.11
		lm.height = 0.50
		leg.mesh = lm
		leg.material_override = bronze
		leg.position = Vector3(0.0, 0.0, 5.4) + lp
		add_child(leg)

	var belly := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.86
	bm.bottom_radius = 0.72
	bm.height = 0.76
	belly.mesh = bm
	belly.material_override = bronze
	belly.position = Vector3(0.0, 1.08, 5.4)
	add_child(belly)

	var rim := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.74
	rm.outer_radius = 0.94
	rim.mesh = rm
	rim.material_override = gold_mat
	rim.position = Vector3(0.0, 1.46, 5.4)
	add_child(rim)

	var ember_mat := _mat(Color(1.0, 0.42, 0.14), 0.5)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.42, 0.12)
	ember_mat.emission_energy_multiplier = 2.0
	for ix in [-0.24, -0.08, 0.08, 0.24]:
		var stk := MeshInstance3D.new()
		var sc := CylinderMesh.new()
		sc.top_radius = 0.012
		sc.bottom_radius = 0.012
		sc.height = 0.42
		stk.mesh = sc
		stk.material_override = ember_mat
		stk.position = Vector3(ix, 1.62, 5.4)
		add_child(stk)

	_add_label("露天中庭 · 宝鼎香炉", Vector3(0.0, 2.35, 5.4), 34, 0.0026, Color(1.0, 0.90, 0.54), true)
	_spawn_interactable("CourtyardIncenseTrigger", Vector3(0.0, 0.1, 7.4), "按 E 在露天中庭焚香祈愿", "courtyard_incense")

	# 2. 院中古香樟与翠竹树池（还原参考图院内绿树伸出屋檐的意境）
	_add_static_box("TreePlanter_E", Vector3(5.6, 0.24, 6.8), Vector3(2.8, 0.48, 2.8), dark_stone)
	if ResourceLoader.exists(CAMPHOR_GLB):
		var cp := load(CAMPHOR_GLB) as PackedScene
		if cp != null:
			var tree := cp.instantiate() as Node3D
			if tree != null:
				tree.position = Vector3(5.6, 0.42, 6.8)
				tree.scale = Vector3.ONE * 0.88
				add_child(tree)

	_add_static_box("BambooPlanter_W", Vector3(-5.8, 0.22, 6.6), Vector3(2.4, 0.44, 2.4), dark_stone)
	if ResourceLoader.exists(BAMBOO_GLB):
		var bp := load(BAMBOO_GLB) as PackedScene
		if bp != null:
			var bam := bp.instantiate() as Node3D
			if bam != null:
				bam.position = Vector3(-5.8, 0.38, 6.6)
				bam.scale = Vector3.ONE * 0.82
				add_child(bam)


func _build_daxiong_hall_three_buddhas() -> void:
	var wood_red := _mat(Color(0.46, 0.11, 0.08), 0.50)
	var gold_mat := _mat(Color(0.95, 0.78, 0.28), 0.28, 0.62)
	var dark_stone := _pbr_mat(Color(0.50, 0.52, 0.56), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.84, 0.55)
	var cushion_mat := _mat(Color(0.68, 0.16, 0.14), 0.86)

	# 1. 宏伟须弥大佛坛（长 16.4m x 深 4.6m x 高 1.35m，位于台基 0.90m 上 -> 顶面 y = 2.25m）
	_add_static_box("GrandBuddhaAltarBase", Vector3(0.0, 1.575, -19.2), Vector3(16.4, 1.35, 4.6), dark_stone)
	_add_visual_box("GrandBuddhaAltarFront", Vector3(0.0, 1.575, -16.86), Vector3(16.2, 1.20, 0.14), wood_red)
	_add_visual_box("GrandBuddhaAltarGoldTrim", Vector3(0.0, 2.27, -19.2), Vector3(16.6, 0.10, 4.75), gold_mat)

	# 2. 复制三尊高大宏伟金身大佛（居中释迦牟尼 5.8m、左右药师佛/阿弥陀佛 5.0m，连台基总高逾 8m 巍峨震撼！）
	var buddha_specs := [
		["DaxiongBuddha_Center", "释迦牟尼佛", Vector3(0.0, 2.30, -19.1), 5.80],
		["DaxiongBuddha_West", "阿弥陀佛", Vector3(-5.05, 2.30, -18.7), 5.00],
		["DaxiongBuddha_East", "药师琉璃光佛", Vector3(5.05, 2.30, -18.7), 5.00],
	]
	for bs in buddha_specs:
		var pos: Vector3 = bs[2]
		var target_h: float = float(bs[3])
		if _spawn_scaled_glb(str(bs[0]), BUDDHA_GLB, pos, target_h, 0.0) != null:
			loaded_statue_count += 1
			daxiong_buddha_count += 1
		_add_label(str(bs[1]), pos + Vector3(0.0, target_h + 0.45, 0.6), 42, 0.0032, Color(1.0, 0.88, 0.42), true)

	# 3. 佛前长条朱红供案 + 红烛 + 功德箱 + 三席红绸拜垫
	_add_static_box("DaxiongOfferTable", Vector3(0.0, 1.50, -14.2), Vector3(8.2, 1.20, 1.35), wood_red)
	_add_visual_box("DaxiongOfferTrim", Vector3(0.0, 2.12, -14.2), Vector3(8.35, 0.06, 1.45), gold_mat)
	for cx in [-3.2, -1.6, 1.6, 3.2]:
		var cdl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.07
		cm.height = 0.52
		cdl.mesh = cm
		cdl.material_override = _mat(Color(0.90, 0.14, 0.12), 0.48)
		cdl.position = Vector3(cx, 2.38, -14.2)
		add_child(cdl)

	# 功德箱
	_add_static_box("MeritBox", Vector3(5.6, 1.42, -12.6), Vector3(1.1, 1.05, 0.72), wood_red)
	_add_label("功德箱", Vector3(5.6, 2.18, -12.6), 34, 0.0026, Color(1.0, 0.86, 0.38), true)

	# 三个红绸拜垫
	for kx in [-2.2, 0.0, 2.2]:
		_add_visual_box("WorshipCushion", Vector3(kx, 0.96, -11.6), Vector3(1.35, 0.12, 0.85), cushion_mat)

	_spawn_interactable("DaxiongWorshipTrigger", Vector3(0.0, 0.95, -11.8), "按 E 礼拜大雄宝殿三世大佛 · 诚心祈福", "daxiong_worship")


func _build_exit_portal() -> void:
	var door_mat := _mat(Color(0.50, 0.13, 0.09), 0.58)
	_add_visual_box("TempleSouthExitDoor", Vector3(0.0, 1.8, 24.28), Vector3(3.6, 3.6, 0.18), door_mat)
	var lbl := _add_label("走出懷林庵 · 返回西山顶广场", Vector3(0.0, 4.0, 24.12), 44, 0.0034, Color(1.0, 0.90, 0.56))
	lbl.rotation_degrees.y = 180.0
	_spawn_interactable("ExitTempleTrigger", Vector3(0.0, 0.1, 23.4), "按 E 走出山门（返回西山顶懷林庵广场）", "exit")


func resolve_statue_path(pc_path: String, _mobile_path: String, force_mobile: Variant = null) -> String:
	return PlatformProfile.resolve_model_path(pc_path, force_mobile)


func _spawn_scaled_glb(node_name: String, glb_path: String, world_pos: Vector3, target_height: float, yaw_deg: float) -> Node3D:
	var mobile_path := glb_path.replace(".glb", "_mobile.glb")
	var chosen := resolve_statue_path(glb_path, mobile_path)
	if chosen.is_empty():
		return null
	var packed := load(chosen) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = world_pos
	holder.rotation.y = deg_to_rad(yaw_deg)
	holder.add_child(inst)
	add_child(holder)

	# 精准按局部网格高度缩放，确保佛像严丝合缝坐落于台基上且比例宏伟
	var aabb := AABB()
	var first := true
	for m in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var b := mi.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	var raw_h := maxf(0.05, aabb.size.y)
	var sc := target_height / raw_h
	inst.scale = Vector3.ONE * sc
	inst.position.y = -aabb.position.y * sc
	return holder


func trigger_temple_action(kind: String) -> String:
	var msg := ""
	match kind:
		"maitreya":
			worship_count += 1
			msg = "【天王殿 · 弥勒尊佛】大肚能容，容天下难容之事；绕至佛龛背后，韦驮尊天菩萨正肃立护持大雄宝殿。"
		"tianwang":
			msg = "【天王殿 · 四大天王】持国、增长、广目、多闻四尊天王分镇殿宇东西，风调雨顺，佑护田六村一方水土。"
		"courtyard_incense":
			incense_count += 1
			msg = "【露天中庭 · 焚香祈福】三柱清香随山风袅袅升入蓝天，愿家人平安顺遂。（累计上香 %d 次）" % incense_count
		"daxiong_worship":
			worship_count += 1
			msg = "【大雄宝殿 · 礼拜三世大佛】仰望三尊宏伟金身大佛，静心合十礼拜，浮躁尽散。（累计礼佛 %d 次）" % worship_count
		"exit":
			_save_stats()
			if SceneManager != null:
				SceneManager.load_scene("zhangbang_town", "from_huailin_temple")
			return "走出懷林庵"
	_save_stats()
	if AudioBus != null and AudioBus.has_method("play_sfx"):
		AudioBus.play_sfx("temple_bell", -4.0, 0.96 if kind == "daxiong_worship" else 1.04)
	_show_toast(msg)
	temple_action_triggered.emit(kind, msg)
	return msg


func _apply_era(era: String) -> void:
	current_era = "2026" if era == "2026" else "2008"
	if _sun != null:
		_sun.light_color = Color(1.0, 0.90, 0.72) if current_era == "2008" else Color(1.0, 0.74, 0.50)
		_sun.light_energy = 1.42 if current_era == "2008" else 1.15
	if _env != null and _env.sky != null and _env.sky.sky_material is ProceduralSkyMaterial:
		var sm := _env.sky.sky_material as ProceduralSkyMaterial
		sm.sky_top_color = Color(0.24, 0.46, 0.76) if current_era == "2008" else Color(0.20, 0.28, 0.48)
		sm.sky_horizon_color = Color(0.86, 0.82, 0.70) if current_era == "2008" else Color(0.92, 0.64, 0.44)
	for ol in _lights:
		if is_instance_valid(ol):
			ol.light_energy = ol.light_energy * (0.95 if current_era == "2008" else 1.05)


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
	_toast_panel.offset_left = -390.0
	_toast_panel.offset_right = 390.0
	_toast_panel.offset_top = -140.0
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
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72, 1.0))
	m.add_child(_toast_label)


func _show_toast(text: String) -> void:
	if _toast_panel != null and _toast_label != null:
		_toast_label.text = text
		_toast_panel.visible = true
		_toast_timer = 5.0


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func _spawn_interactable(node_name: String, pos: Vector3, prompt: String, kind: String) -> void:
	var a := Area3D.new()
	a.name = node_name
	a.collision_layer = 2
	a.collision_mask = 0
	a.position = pos
	var src := """extends Area3D
var _host: Node = null
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return "%s"
func on_interact() -> void:
	if _host != null and _host.has_method("trigger_temple_action"):
		_host.call("trigger_temple_action", "%s")
func on_pickup() -> void:
	on_interact()
""" % [prompt, kind]
	var sc := GDScript.new()
	sc.source_code = src
	sc.reload()
	a.set_script(sc)
	a.set("_host", self)
	add_child(a)
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 2.4
	cs.shape = sp
	cs.position = Vector3(0.0, 1.0, 0.0)
	a.add_child(cs)


func _add_pillar(base_pos: Vector3, h: float, radius: float, mat: Material, base_mat: Material) -> void:
	_add_visual_box("PillarStoneBase", base_pos + Vector3(0.0, 0.16, 0.0), Vector3(radius * 2.6, 0.32, radius * 2.6), base_mat)
	var cyl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.92
	cm.bottom_radius = radius
	cm.height = h
	cyl.mesh = cm
	cyl.material_override = mat
	cyl.position = base_pos + Vector3(0.0, h * 0.5 + 0.1, 0.0)
	add_child(cyl)


func _add_static_box(bname: String, pos: Vector3, sz: Vector3, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = bname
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


func _add_visual_box(bname: String, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = bname
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _add_label(txt: String, pos: Vector3, fsz: int, px_sz: float, col: Color, bb: bool = false) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.position = pos
	l.font_size = fsz
	l.pixel_size = px_sz
	l.outline_size = 9
	l.modulate = col
	l.outline_modulate = Color(0.14, 0.06, 0.02, 0.95)
	if bb:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if _serif_font != null:
		l.font = _serif_font
	add_child(l)
	return l


func _mat(col: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _pbr_mat(tint: Color, alb_path: String, nrm_path: String, rough: float, uv_scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = rough
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	if not alb_path.is_empty() and ResourceLoader.exists(alb_path):
		m.albedo_texture = load(alb_path) as Texture2D
	if not nrm_path.is_empty() and ResourceLoader.exists(nrm_path):
		m.normal_enabled = true
		m.normal_scale = 0.85
		m.normal_texture = load(nrm_path) as Texture2D
	return m
