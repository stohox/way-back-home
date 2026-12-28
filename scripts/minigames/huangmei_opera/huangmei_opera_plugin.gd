## 张塝老戏台广场 · 黄梅戏观演插件（HuangmeiOperaPlugin）
##
## 插件化规范：
##   - 非 Autoload，由 FeatureFlags.is_enabled("huangmei_opera") 守卫挂载于 TownWorld
##   - 支持混元 3D 戏台（bldg_opera_stage_2008/2026.glb）、戏曲演员（npc_opera_huadan/xiaosheng.glb）
##     以及真实黄梅戏选段音频（assets/audio/opera/*.ogg/.mp3/.wav）全自动热替换
##   - 未放入外部模型/音频时，自动提供完整传统双年代戏台、水袖绑骨演员与五声戏曲伴奏兜底
##   - 观演记录（已看剧目、累计叫好次数、上次点戏）持久化至 GameState.modules["huangmei_opera"]
class_name HuangmeiOperaPlugin
extends Node3D

const CONFIG_PATH := "res://data/huangmei_opera.json"
const MODULE_KEY := "huangmei_opera"
const FEATURE_ID := "huangmei_opera"

signal repertoire_changed(rep_id: String, title: String)
signal lyric_changed(line_index: int, role_label: String, text: String)
signal watch_mode_changed(watching: bool)
signal applauded(total_applause: int, bark: String)

var current_era: String = "2008"
var is_watching: bool = false
var is_video_overlay_visible: bool = true
var is_paused: bool = false
var current_repertoire_id: String = ""
var playback_time: float = 0.0
var current_line_index: int = -1
var total_applause: int = 0
var watched_repertoires: Array[String] = []
var using_external_stage_2008: bool = false
var using_external_stage_2026: bool = false
var using_external_audio: bool = false
var using_local_video: bool = false
var using_area_bgm: bool = false
var area_bgm_path: String = ""

var _cfg: Dictionary = {}
var _repertoires: Array = []
var _repertoire_map: Dictionary = {}
var _default_repertoire_id: String = "tianxianpei"
var _bgm_duck_inner: float = 30.0
var _bgm_duck_outer: float = 68.0
var _stage_floor_y: float = 0.93
var _player: Node = null
var _prev_camera: Camera3D = null

const CHAIR_MODEL_PATH := "res://assets/models/props/prop_opera_chair.glb"
const BLUESTONE_ALBEDO_PATH := "res://assets/textures/opera_bluestone_albedo.png"
const BLUESTONE_NORMAL_PATH := "res://assets/textures/opera_bluestone_normal.png"
const SEAT_HEIGHT_Y := 0.47

var _stage_2008_root: Node3D = null
var _stage_2026_root: Node3D = null
var _audience_2008_only: Array[Node3D] = []
var _audience_barks: Array[Label3D] = []
var _actors: Dictionary = {}
var _bench_trigger: OperaBenchTrigger = null
var _seat_triggers: Array[OperaBenchTrigger] = []
var _seats_count: int = 0
var _seated_npc_count: int = 0
var _watch_cam: Camera3D = null
var _watch_hud: OperaWatchHud = null
var _area_bgm_audio: AudioStreamPlayer3D = null
var _area_bgm_pos: float = 0.0
var _area_bgm_suspended: bool = false
var _stage_audio: AudioStreamPlayer3D = null
var _applause_audio: AudioStreamPlayer3D = null
var _bark_timer: float = 0.0


func setup(player_node: Node) -> void:
	_player = player_node


func _ready() -> void:
	load_config()
	_load_module_stats()
	_build_plaza_and_stage()
	_build_actors_and_audience()
	_build_camera_and_audio()
	_build_hud()

	if EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)
	_apply_era(current_era)

	var init_rep := str(GameState.get_module_value(MODULE_KEY, "last_repertoire_id", ""))
	if init_rep.is_empty() or not _repertoire_map.has(init_rep):
		if _repertoire_map.has(_default_repertoire_id):
			init_rep = _default_repertoire_id
		elif not _repertoires.is_empty():
			init_rep = str((_repertoires[0] as Dictionary).get("id", "nvfuma"))
	if not init_rep.is_empty():
		select_repertoire(init_rep, false)


func _exit_tree() -> void:
	if AudioBus != null and AudioBus.has_method("set_global_music_scale"):
		AudioBus.call("set_global_music_scale", 1.0)


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	_cfg = json.data as Dictionary
	var orig: Dictionary = _cfg.get("plaza_origin", {})
	position = Vector3(float(orig.get("x", 110.0)), float(orig.get("y", 0.06)), float(orig.get("z", 66.0)))
	_stage_floor_y = float(_cfg.get("stage_floor_height", 0.93))
	_default_repertoire_id = str(_cfg.get("default_repertoire_id", "tianxianpei"))
	area_bgm_path = str(_cfg.get("area_bgm_audio", "res://assets/audio/opera/nvfuma_erhu.ogg"))
	_bgm_duck_inner = float(_cfg.get("bgm_duck_inner_radius", 30.0))
	_bgm_duck_outer = float(_cfg.get("bgm_duck_outer_radius", 68.0))

	_repertoires.clear()
	_repertoire_map.clear()
	for r in _cfg.get("repertoires", []):
		if r is Dictionary:
			var rd := r as Dictionary
			var rid := str(rd.get("id", ""))
			if not rid.is_empty():
				_repertoires.append(rd)
				_repertoire_map[rid] = rd
	return true


func _load_module_stats() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	total_applause = maxi(0, int(saved.get("total_applause", 0)))
	watched_repertoires.clear()
	var raw_w: Variant = saved.get("watched_repertoires", [])
	if raw_w is Array:
		for item in raw_w:
			var s := str(item)
			if not s.is_empty() and s not in watched_repertoires:
				watched_repertoires.append(s)


func _save_module_stats() -> void:
	if GameState == null or not GameState.has_method("set_module"):
		return
	GameState.set_module(MODULE_KEY, {
		"total_applause": total_applause,
		"watched_repertoires": watched_repertoires.duplicate(),
		"last_repertoire_id": current_repertoire_id,
	}, true)


func _build_plaza_and_stage() -> void:
	# 1. 青石板广场地坪（带无缝石板 PBR 纹理 + 周边路沿石收边）
	var pad := StaticBody3D.new()
	pad.name = "OperaPlazaPad"
	pad.collision_layer = 1
	add_child(pad)

	var pad_cs := CollisionShape3D.new()
	var pad_box := BoxShape3D.new()
	pad_box.size = Vector3(28.0, 0.20, 34.0)
	pad_cs.shape = pad_box
	pad_cs.position = Vector3(0.0, -0.10, 2.0)
	pad.add_child(pad_cs)

	var pad_mesh := MeshInstance3D.new()
	pad_mesh.name = "BluestoneSurface"
	var pm := BoxMesh.new()
	pm.size = Vector3(28.0, 0.08, 34.0)
	pad_mesh.mesh = pm
	pad_mesh.position = Vector3(0.0, -0.04, 2.0)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.86, 0.89, 0.92)
	pmat.roughness = 0.88
	if ResourceLoader.exists(BLUESTONE_ALBEDO_PATH):
		pmat.albedo_texture = load(BLUESTONE_ALBEDO_PATH) as Texture2D
		pmat.uv1_scale = Vector3(11.0, 14.0, 1.0)
	if ResourceLoader.exists(BLUESTONE_NORMAL_PATH):
		pmat.normal_enabled = true
		pmat.normal_texture = load(BLUESTONE_NORMAL_PATH) as Texture2D
		pmat.normal_scale = 0.85
	pad_mesh.material_override = pmat
	pad.add_child(pad_mesh)

	# 广场四周青石路沿石收边
	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.42, 0.44, 0.46)
	curb_mat.roughness = 0.86
	for curb_spec in [
		[Vector3(28.6, 0.12, 0.36), Vector3(0.0, 0.04, -15.0)],
		[Vector3(28.6, 0.12, 0.36), Vector3(0.0, 0.04, 19.0)],
		[Vector3(0.36, 0.12, 34.4), Vector3(-14.0, 0.04, 2.0)],
		[Vector3(0.36, 0.12, 34.4), Vector3(14.0, 0.04, 2.0)],
	]:
		var curb := _box_mesh(curb_spec[0] as Vector3, curb_mat)
		curb.position = curb_spec[1] as Vector3
		pad.add_child(curb)

	# 2. 双年代戏台外观（优先热加载古戏台 .glb，否则程序化搭建传统戏台）
	var stage_models: Dictionary = _cfg.get("stage_models", {})
	var banners: Dictionary = _cfg.get("era_banners", {})

	var built_2008 := _build_stage_variant(
		"Stage2008",
		str(stage_models.get("2008", "")),
		str(banners.get("2008", "张塝老戏台")),
		false
	)
	_stage_2008_root = built_2008["root"] as Node3D
	using_external_stage_2008 = bool(built_2008["external"])
	add_child(_stage_2008_root)

	var built_2026 := _build_stage_variant(
		"Stage2026",
		str(stage_models.get("2026", "")),
		str(banners.get("2026", "张塝文化惠民大舞台")),
		true
	)
	_stage_2026_root = built_2026["root"] as Node3D
	using_external_stage_2026 = bool(built_2026["external"])
	add_child(_stage_2026_root)

	# 3. 戏台可站立台面 + 正面大阶梯坡道 + 东侧阶梯坡道 + 后殿与石栏碰撞体
	_build_stage_walkable_collisions(using_external_stage_2008 or using_external_stage_2026)


func _build_stage_walkable_collisions(is_ancient_glb: bool) -> void:
	var stage_body := StaticBody3D.new()
	stage_body.name = "OperaStageDeckCollider"
	stage_body.collision_layer = 1
	add_child(stage_body)

	if is_ancient_glb:
		# 主台面（实测古戏台 GLB 台面顶标高 0.93m，宽 10.6m，连接正阶与东侧阶梯）
		var deck_cs := CollisionShape3D.new()
		deck_cs.name = "MainDeckShape"
		var deck_box := BoxShape3D.new()
		deck_box.size = Vector3(10.6, _stage_floor_y, 5.4)
		deck_cs.shape = deck_box
		deck_cs.position = Vector3(0.0, _stage_floor_y * 0.5, -0.5)
		stage_body.add_child(deck_cs)

		# 正面大台阶顺滑斜坡（+Z 方向：Z=4.25, Y=0.0 -> Z=2.20, Y=0.93，宽 3.5m）
		var f_run := 2.05
		var f_rise := _stage_floor_y
		var f_len := sqrt(f_run * f_run + f_rise * f_rise)
		var f_pitch := atan2(f_rise, f_run)
		var f_thick := 0.16
		var f_ramp := CollisionShape3D.new()
		f_ramp.name = "FrontStairsRamp"
		var f_box := BoxShape3D.new()
		f_box.size = Vector3(3.5, f_thick, f_len)
		f_ramp.shape = f_box
		f_ramp.position = Vector3(
			0.0,
			f_rise * 0.5 - cos(f_pitch) * (f_thick * 0.5),
			3.225 - sin(f_pitch) * (f_thick * 0.5)
		)
		f_ramp.rotation.x = f_pitch
		stage_body.add_child(f_ramp)

		# 东侧（+X）台阶顺滑斜坡（X=7.25, Y=0.0 -> X=5.00, Y=0.93，Z=-2.25，宽 1.8m）
		var s_run := 2.25
		var s_rise := _stage_floor_y
		var s_len := sqrt(s_run * s_run + s_rise * s_rise)
		var s_roll := atan2(s_rise, s_run)
		var s_thick := 0.16
		var s_ramp := CollisionShape3D.new()
		s_ramp.name = "SideStairsRamp"
		var s_box := BoxShape3D.new()
		s_box.size = Vector3(s_len, s_thick, 1.8)
		s_ramp.shape = s_box
		s_ramp.position = Vector3(
			6.125 - sin(s_roll) * (s_thick * 0.5),
			s_rise * 0.5 - cos(s_roll) * (s_thick * 0.5),
			-2.25
		)
		s_ramp.rotation.z = -s_roll
		stage_body.add_child(s_ramp)

		# 后殿实体阻挡（避免穿进木雕后台墙与二层楼体）
		var back_cs := CollisionShape3D.new()
		back_cs.name = "BackHallCollider"
		var back_box := BoxShape3D.new()
		back_box.size = Vector3(14.2, 5.5, 6.8)
		back_cs.shape = back_box
		back_cs.position = Vector3(0.0, 2.75, -6.6)
		stage_body.add_child(back_cs)

		# 前侧左右白石栏杆低矮阻挡（引导玩家从正面或东侧阶梯上台）
		for side in [-1.0, 1.0]:
			var rail_cs := CollisionShape3D.new()
			var rail_box := BoxShape3D.new()
			rail_box.size = Vector3(3.45, 0.78, 0.24)
			rail_cs.shape = rail_box
			rail_cs.position = Vector3(side * 3.575, _stage_floor_y + 0.39, 2.20)
			stage_body.add_child(rail_cs)

		var left_rail := CollisionShape3D.new()
		var lr_box := BoxShape3D.new()
		lr_box.size = Vector3(0.24, 0.78, 5.4)
		left_rail.shape = lr_box
		left_rail.position = Vector3(-5.3, _stage_floor_y + 0.39, -0.5)
		stage_body.add_child(left_rail)

		var right_front_rail := CollisionShape3D.new()
		var rf_box := BoxShape3D.new()
		rf_box.size = Vector3(0.24, 0.78, 3.55)
		right_front_rail.shape = rf_box
		right_front_rail.position = Vector3(5.3, _stage_floor_y + 0.39, 0.425)
		stage_body.add_child(right_front_rail)
	else:
		var deck_cs := CollisionShape3D.new()
		var deck_box := BoxShape3D.new()
		deck_box.size = Vector3(9.2, _stage_floor_y, 6.2)
		deck_cs.shape = deck_box
		deck_cs.position = Vector3(0.0, _stage_floor_y * 0.5, -0.5)
		stage_body.add_child(deck_cs)


func _build_stage_variant(node_name: String, glb_path: String, banner_text: String, is_modern: bool) -> Dictionary:
	var root := Node3D.new()
	root.name = node_name
	root.position = Vector3(0.0, 0.0, -0.5)

	var resolved_glb := PlatformProfile.resolve_model_path(glb_path)
	if not resolved_glb.is_empty():
		var packed := load(resolved_glb) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				# 古戏台 GLB 已将台面中心对齐至原点 (0,0)，无需偏移也无需再叠放浮空文字牌匾
				root.position = Vector3.ZERO
				root.add_child(inst)
				var stage_light := OmniLight3D.new()
				stage_light.position = Vector3(0.0, _stage_floor_y + 3.2, 1.8)
				stage_light.light_color = Color(1.0, 0.88, 0.64) if not is_modern else Color(0.98, 0.95, 1.0)
				stage_light.light_energy = 2.2 if not is_modern else 2.6
				stage_light.omni_range = 14.0
				root.add_child(stage_light)
				return {"root": root, "external": true}

	# 程序化高辨识度乡村传统戏台（红柱黛瓦飞檐 + 红绒大幕 + 暖黄灯笼/LED 横幅）
	var brick_mat := StandardMaterial3D.new()
	brick_mat.albedo_color = Color(0.45, 0.42, 0.39) if not is_modern else Color(0.58, 0.56, 0.54)
	brick_mat.roughness = 0.88

	var wood_deck_mat := StandardMaterial3D.new()
	wood_deck_mat.albedo_color = Color(0.44, 0.28, 0.16)
	wood_deck_mat.roughness = 0.80

	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.64, 0.14, 0.13) if not is_modern else Color(0.72, 0.16, 0.16)
	pillar_mat.roughness = 0.58

	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.18, 0.20, 0.24)
	roof_mat.roughness = 0.78

	var curtain_mat := StandardMaterial3D.new()
	curtain_mat.albedo_color = Color(0.56, 0.09, 0.11)
	curtain_mat.roughness = 0.82

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.88, 0.68, 0.24)
	gold_mat.metallic = 0.45
	gold_mat.roughness = 0.38

	# 台基 + 木板台面
	var base := _box_mesh(Vector3(9.2, _stage_floor_y - 0.10, 6.2), brick_mat)
	base.position = Vector3(0.0, (_stage_floor_y - 0.10) * 0.5, 0.0)
	root.add_child(base)

	var deck := _box_mesh(Vector3(9.4, 0.10, 6.4), wood_deck_mat)
	deck.position = Vector3(0.0, _stage_floor_y - 0.05, 0.0)
	root.add_child(deck)

	# 两侧上台台阶
	for side in [-1.0, 1.0]:
		for step_i in range(3):
			var st := _box_mesh(Vector3(1.1, 0.36, 1.4), brick_mat)
			st.position = Vector3(side * (4.9 + float(step_i) * 0.45), 0.18 + float(2 - step_i) * 0.34, 1.8)
			root.add_child(st)

	# 四根大红立柱
	var pillar_h := 4.4
	for px in [-4.1, 4.1]:
		for pz in [-2.6, 2.6]:
			var pil := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.18
			cyl.bottom_radius = 0.20
			cyl.height = pillar_h
			pil.mesh = cyl
			pil.material_override = pillar_mat
			pil.position = Vector3(px, _stage_floor_y + pillar_h * 0.5, pz)
			root.add_child(pil)

	# 飞檐歇山顶（双坡黛瓦 + 檐口金边）
	var roof_y := _stage_floor_y + pillar_h
	var eave := _box_mesh(Vector3(10.8, 0.28, 7.6), roof_mat)
	eave.position = Vector3(0.0, roof_y + 0.14, 0.0)
	root.add_child(eave)

	var ridge := _box_mesh(Vector3(9.6, 0.92, 5.2), roof_mat)
	ridge.position = Vector3(0.0, roof_y + 0.72, 0.0)
	root.add_child(ridge)

	var cap_beam := _box_mesh(Vector3(10.0, 0.20, 0.32), gold_mat)
	cap_beam.position = Vector3(0.0, roof_y + 1.24, 0.0)
	root.add_child(cap_beam)

	# 戏台后幕布 & 两侧帷幕（守旧/出将入相背景）
	var backdrop := _box_mesh(Vector3(8.0, 4.1, 0.16), curtain_mat)
	backdrop.position = Vector3(0.0, _stage_floor_y + 2.05, -2.55)
	root.add_child(backdrop)

	for sx in [-3.4, 3.4]:
		var wing := _box_mesh(Vector3(1.1, 4.1, 0.24), curtain_mat)
		wing.position = Vector3(sx, _stage_floor_y + 2.05, 2.45)
		root.add_child(wing)

	# 红灯笼与 2008 暖黄灯泡 / 2026 舞台灯
	var lantern_mat := StandardMaterial3D.new()
	lantern_mat.albedo_color = Color(0.95, 0.18, 0.14)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.42, 0.16)
	lantern_mat.emission_energy_multiplier = 1.6
	for lx in [-3.8, -1.9, 1.9, 3.8]:
		var lan := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.24
		sp.height = 0.42
		lan.mesh = sp
		lan.material_override = lantern_mat
		lan.position = Vector3(lx, roof_y - 0.42, 2.95)
		root.add_child(lan)

	var stage_light := OmniLight3D.new()
	stage_light.position = Vector3(0.0, roof_y - 0.5, 1.2)
	stage_light.light_color = Color(1.0, 0.84, 0.56) if not is_modern else Color(0.96, 0.94, 1.0)
	stage_light.light_energy = 2.4 if not is_modern else 3.0
	stage_light.omni_range = 14.0
	root.add_child(stage_light)

	_add_stage_plaque(root, banner_text, is_modern)
	return {"root": root, "external": false}


func _add_stage_plaque(root: Node3D, banner_text: String, is_modern: bool) -> void:
	var plaque := Label3D.new()
	plaque.name = "StagePlaque3D"
	plaque.text = banner_text
	plaque.position = Vector3(0.0, _stage_floor_y + 4.46, 3.45)
	plaque.font_size = 54
	plaque.pixel_size = 0.0050
	plaque.outline_size = 9
	plaque.modulate = Color(1.0, 0.86, 0.36, 1.0) if not is_modern else Color(1.0, 0.95, 0.82, 1.0)
	plaque.outline_modulate = Color(0.32, 0.06, 0.06, 0.95) if not is_modern else Color(0.10, 0.14, 0.28, 0.95)
	root.add_child(plaque)


func _build_actors_and_audience() -> void:
	# 1. 台上黄梅戏演员（花旦 + 小生，站在正中两根红柱内侧清晰台面）
	var z_base := 0.0 if (using_external_stage_2008 or using_external_stage_2026) else -0.5
	var actor_cfgs: Dictionary = _cfg.get("actors", {})
	for aid in ["huadan", "xiaosheng"]:
		var acfg: Dictionary = actor_cfgs.get(aid, {})
		var hoff: Dictionary = acfg.get("home_offset", {})
		var stage_pos := Vector3(float(hoff.get("x", 0.0)), _stage_floor_y, z_base + float(hoff.get("z", 0.0)))
		var actor := OperaPerformer.new()
		actor.setup(aid, acfg, stage_pos)
		add_child(actor)
		_actors[aid] = actor

	if _actors.has("huadan") and _actors.has("xiaosheng"):
		(_actors["huadan"] as OperaPerformer).partner_ref = _actors["xiaosheng"] as OperaPerformer
		(_actors["xiaosheng"] as OperaPerformer).partner_ref = _actors["huadan"] as OperaPerformer

	# 2. 移除旧木长凳，改放 3 排 × 6 把官帽雕花座椅（中间留 3.4m 宽中轴走道直望古戏台）
	var seats_root := Node3D.new()
	seats_root.name = "OperaSeatsRoot"
	add_child(seats_root)

	var chair_packed: PackedScene = PlatformProfile.load_model_scene(CHAIR_MODEL_PATH)

	var seat_body := StaticBody3D.new()
	seat_body.name = "OperaSeatsCollider"
	seat_body.collision_layer = 1
	seats_root.add_child(seat_body)

	var row_zs := [6.2, 8.1, 10.0]
	var col_xs := [-4.10, -2.90, -1.70, 1.70, 2.90, 4.10]

	# 入座 NPC 排布（key = "row_col"，其余座椅全部空置供玩家落座看戏）
	var occupied_map := {
		"0_0": {"proto": "uncle", "only_2008": false},
		"0_2": {"proto": "aunt", "only_2008": false},
		"0_4": {"proto": "uncle", "only_2008": false},
		"1_1": {"proto": "youth_female", "only_2008": true},
		"1_3": {"proto": "youth_male", "only_2008": true},
		"1_5": {"proto": "aunt", "only_2008": true},
		"2_0": {"proto": "uncle", "only_2008": true},
		"2_4": {"proto": "youth_male", "only_2008": true},
	}

	# 优先开放给玩家按 E 落座的前排与二排空椅（第一项命名 OperaBenchTrigger 兼容既有引用）
	var interactive_empty_keys := ["0_1", "0_3", "0_5", "1_0", "1_2", "1_4"]

	_seat_triggers.clear()
	_seats_count = 0
	_seated_npc_count = 0
	var fallback_chair_mat := StandardMaterial3D.new()
	fallback_chair_mat.albedo_color = Color(0.28, 0.14, 0.10)
	fallback_chair_mat.roughness = 0.72

	for r_idx in range(row_zs.size()):
		for c_idx in range(col_xs.size()):
			var seat_key := "%d_%d" % [r_idx, c_idx]
			var sp := Vector3(float(col_xs[c_idx]), 0.0, float(row_zs[r_idx]))
			_seats_count += 1

			# 座椅实例（面向 -Z 古戏台）
			var chair_holder := Node3D.new()
			chair_holder.name = "OperaChair_%s" % seat_key
			chair_holder.position = sp
			chair_holder.rotation.y = PI
			seats_root.add_child(chair_holder)
			if chair_packed != null:
				var cinst := chair_packed.instantiate() as Node3D
				if cinst != null:
					chair_holder.add_child(cinst)
			else:
				var fb := _box_mesh(Vector3(0.62, SEAT_HEIGHT_Y, 0.56), fallback_chair_mat)
				fb.position = Vector3(0.0, SEAT_HEIGHT_Y * 0.5, 0.0)
				chair_holder.add_child(fb)

			# 座椅实体防穿模碰撞
			var scs := CollisionShape3D.new()
			var sbox := BoxShape3D.new()
			sbox.size = Vector3(0.62, SEAT_HEIGHT_Y, 0.56)
			scs.shape = sbox
			scs.position = Vector3(sp.x, SEAT_HEIGHT_Y * 0.5, sp.z)
			seat_body.add_child(scs)

			if occupied_map.has(seat_key):
				var occ: Dictionary = occupied_map[seat_key]
				var holder := Node3D.new()
				holder.name = "OperaAudience_%d" % _seated_npc_count
				holder.position = sp
				holder.rotation.y = PI # 面向 -Z 戏台
				add_child(holder)

				var recipe := NpcVariantFactory.build_random_recipe(20080 + _seated_npc_count * 19, [str(occ["proto"])], false)
				var built := NpcVariantFactory.instantiate_variant(recipe, "aud_%d" % _seated_npc_count)
				if bool(built.get("ok", false)) and built.get("root") is Node3D:
					var nroot := built["root"] as Node3D
					# 精确将臀部落座于 0.47m 红锦座垫上（稍微靠向椅背 -Z 本地方向）
					nroot.position = Vector3(0.0, -0.34, -0.05)
					holder.add_child(nroot)
					_apply_seated_pose(built.get("anim_tree") as AnimationTree, built.get("skeleton") as Skeleton3D)

				var bark_lbl := Label3D.new()
				bark_lbl.position = Vector3(0.0, 1.56, 0.0)
				bark_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				bark_lbl.font_size = 34
				bark_lbl.pixel_size = 0.0024
				bark_lbl.outline_size = 6
				bark_lbl.modulate = Color(1.0, 0.90, 0.50, 1.0)
				bark_lbl.visible = false
				holder.add_child(bark_lbl)
				_audience_barks.append(bark_lbl)

				if bool(occ["only_2008"]):
					_audience_2008_only.append(holder)
				_seated_npc_count += 1
			elif seat_key in interactive_empty_keys:
				var trig := OperaBenchTrigger.new()
				var is_primary := (seat_key == "0_1")
				trig.name = "OperaBenchTrigger" if is_primary else ("OperaSeatTrigger_%s" % seat_key)
				trig.setup(self, sp, is_primary, _seat_triggers.size())
				add_child(trig)
				_seat_triggers.append(trig)
				if is_primary:
					_bench_trigger = trig


## 为入座观众施加自然坐姿骨骼偏移（大腿前平放坐垫、小腿垂地、双手搭扶手）
func _apply_seated_pose(anim_tree: AnimationTree, skel: Skeleton3D) -> void:
	if anim_tree == null or skel == null or not anim_tree.has_signal("mixer_applied"):
		return
	var uleg_l := skel.find_bone("UpperLeg.L")
	var uleg_r := skel.find_bone("UpperLeg.R")
	var lleg_l := skel.find_bone("LowerLeg.L")
	var lleg_r := skel.find_bone("LowerLeg.R")
	var uarm_l := skel.find_bone("UpperArm.L")
	var uarm_r := skel.find_bone("UpperArm.R")
	var larm_l := skel.find_bone("LowerArm.L")
	var larm_r := skel.find_bone("LowerArm.R")
	anim_tree.mixer_applied.connect(func() -> void:
		if not is_instance_valid(skel):
			return
		NpcVariantFactory._apply_world_bone_rot(skel, uleg_l, Basis(Vector3.RIGHT, deg_to_rad(-84.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, uleg_r, Basis(Vector3.RIGHT, deg_to_rad(-84.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, lleg_l, Basis(Vector3.RIGHT, deg_to_rad(84.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, lleg_r, Basis(Vector3.RIGHT, deg_to_rad(84.0)))
		# 双臂轻垂落向扶手/膝侧（避免抬平像伸手）
		NpcVariantFactory._apply_world_bone_rot(skel, uarm_l, Basis(Vector3.RIGHT, deg_to_rad(14.0)) * Basis(Vector3.BACK, deg_to_rad(-6.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, uarm_r, Basis(Vector3.RIGHT, deg_to_rad(14.0)) * Basis(Vector3.BACK, deg_to_rad(6.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, larm_l, Basis(Vector3.RIGHT, deg_to_rad(-22.0)))
		NpcVariantFactory._apply_world_bone_rot(skel, larm_r, Basis(Vector3.RIGHT, deg_to_rad(-22.0)))
	)


func _build_camera_and_audio() -> void:
	_watch_cam = Camera3D.new()
	_watch_cam.name = "OperaWatchCamera"
	_watch_cam.fov = 52.0
	add_child(_watch_cam)
	_apply_watch_camera_pose()

	_area_bgm_audio = AudioStreamPlayer3D.new()
	_area_bgm_audio.name = "OperaAreaBgm3D"
	_area_bgm_audio.position = Vector3(0.0, _stage_floor_y + 2.0, 0.0)
	_area_bgm_audio.unit_size = 24.0
	_area_bgm_audio.max_distance = 86.0
	_area_bgm_audio.volume_db = -1.5
	_area_bgm_audio.bus = "Music"
	add_child(_area_bgm_audio)
	_load_area_bgm()

	_stage_audio = AudioStreamPlayer3D.new()
	_stage_audio.name = "OperaStageAudio3D"
	_stage_audio.position = Vector3(0.0, _stage_floor_y + 2.0, 0.0)
	_stage_audio.unit_size = 24.0
	_stage_audio.max_distance = 86.0
	_stage_audio.volume_db = 0.0
	_stage_audio.bus = "Music"
	add_child(_stage_audio)


func _load_area_bgm() -> void:
	using_area_bgm = false
	if _area_bgm_audio == null or area_bgm_path.is_empty():
		return
	if ResourceLoader.exists(area_bgm_path) or FileAccess.file_exists(area_bgm_path):
		var loaded := ResourceLoader.load(area_bgm_path) as AudioStream
		if loaded != null:
			if loaded is AudioStreamOggVorbis:
				(loaded as AudioStreamOggVorbis).loop = true
			elif loaded is AudioStreamMP3:
				(loaded as AudioStreamMP3).loop = true
			elif loaded is AudioStreamWAV:
				(loaded as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			_area_bgm_audio.stream = loaded
			using_area_bgm = true
			if is_inside_tree() and not is_watching:
				_area_bgm_audio.play()

	_applause_audio = AudioStreamPlayer3D.new()
	_applause_audio.name = "OperaApplauseAudio3D"
	_applause_audio.position = Vector3(0.0, 1.6, 6.8)
	_applause_audio.unit_size = 18.0
	_applause_audio.max_distance = 45.0
	_applause_audio.volume_db = -2.0
	add_child(_applause_audio)


func _build_hud() -> void:
	_watch_hud = OperaWatchHud.new()
	_watch_hud.name = "OperaWatchHud"
	add_child(_watch_hud)
	_watch_hud.populate_repertoires(_repertoires)
	_watch_hud.repertoire_requested.connect(func(rid: String) -> void: select_repertoire(rid, true))
	_watch_hud.applause_requested.connect(func() -> void: applaud())
	_watch_hud.video_toggle_requested.connect(func() -> void: toggle_video_overlay())
	_watch_hud.play_pause_requested.connect(func() -> void: toggle_play_pause())
	_watch_hud.exit_requested.connect(func() -> void: exit_watch_mode())


func _on_era_changed(new_era: String) -> void:
	_apply_era(new_era)


func _apply_era(era: String) -> void:
	current_era = era
	if _stage_2008_root != null:
		_stage_2008_root.visible = (era == "2008")
	if _stage_2026_root != null:
		_stage_2026_root.visible = (era != "2008")
	for aud in _audience_2008_only:
		if is_instance_valid(aud):
			aud.visible = (era == "2008")
	_refresh_hud_header()


func select_repertoire(rep_id: String, save_now: bool = true) -> bool:
	if not _repertoire_map.has(rep_id):
		return false
	current_repertoire_id = rep_id
	playback_time = 0.0
	current_line_index = -1

	var rdef: Dictionary = _repertoire_map[rep_id]
	is_paused = false

	var audio_info := OperaAudioSynth.get_repertoire_stream(rdef)
	using_external_audio = bool(audio_info.get("is_external", false))
	if _stage_audio != null and audio_info.get("stream") is AudioStream:
		_stage_audio.stream = audio_info["stream"] as AudioStream
		_stage_audio.stream_paused = false
		if is_inside_tree() and is_watching:
			_stage_audio.play(0.0)
		else:
			_stage_audio.stop()

	if _watch_hud != null:
		using_local_video = _watch_hud.load_video_for_repertoire(rdef, is_watching)
	else:
		using_local_video = false

	if rep_id not in watched_repertoires and is_watching:
		watched_repertoires.append(rep_id)
	if save_now:
		_save_module_stats()

	_refresh_hud_header()
	_sync_line_for_time()
	repertoire_changed.emit(rep_id, str(rdef.get("title", rep_id)))
	return true


func toggle_play_pause() -> void:
	is_paused = not is_paused
	if _stage_audio != null:
		_stage_audio.stream_paused = is_paused
	if _watch_hud != null:
		_watch_hud.set_video_paused(is_paused)


func toggle_video_overlay() -> void:
	is_video_overlay_visible = not is_video_overlay_visible
	if _watch_hud != null:
		_watch_hud.set_video_overlay_visible(is_video_overlay_visible)


func enter_watch_mode() -> bool:
	if is_watching:
		return false
	is_watching = true
	is_paused = false
	is_video_overlay_visible = true
	_apply_watch_camera_pose()

	if _player != null and "input_locked" in _player:
		_player.set("input_locked", true)
	if get_viewport() != null:
		_prev_camera = get_viewport().get_camera_3d()
	if _watch_cam != null:
		_watch_cam.current = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if not current_repertoire_id.is_empty() and current_repertoire_id not in watched_repertoires:
		watched_repertoires.append(current_repertoire_id)
		_save_module_stats()

	if _area_bgm_audio != null:
		_area_bgm_pos = _area_bgm_audio.get_playback_position()
		_area_bgm_audio.stop()
		_area_bgm_suspended = true

	if _stage_audio != null:
		_stage_audio.stream_paused = false
		_stage_audio.volume_db = 0.0
		if _stage_audio.stream != null and is_inside_tree():
			_stage_audio.play(0.0) # 与内置视频从 0.0s 严格同时起播，零音画偏移！
	if AudioBus != null and AudioBus.has_method("fade_out_music"):
		AudioBus.call("fade_out_music", 0.5)

	for t in _seat_triggers:
		if is_instance_valid(t):
			t.visible = false
	if _watch_hud != null:
		_watch_hud.set_video_paused(false)
		_watch_hud.set_video_overlay_visible(true)
		_watch_hud.set_watch_visible(true)
	_refresh_hud_header()
	_sync_line_for_time()
	watch_mode_changed.emit(true)
	return true


func exit_watch_mode() -> bool:
	if not is_watching:
		return false
	is_watching = false
	is_paused = false

	for t in _seat_triggers:
		if is_instance_valid(t):
			t.visible = true

	if _watch_cam != null:
		_watch_cam.current = false
	if _prev_camera != null and is_instance_valid(_prev_camera):
		_prev_camera.current = true
	if _player != null and "input_locked" in _player:
		_player.set("input_locked", false)
	if not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if _stage_audio != null:
		_stage_audio.stop()
		_stage_audio.stream_paused = false

	if _area_bgm_audio != null and using_area_bgm:
		_area_bgm_suspended = false
		_area_bgm_audio.stream_paused = false
		if is_inside_tree() and not _area_bgm_audio.playing:
			_area_bgm_audio.play(_area_bgm_pos)
	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", current_era)
	_update_area_bgm_ducking()

	if _watch_hud != null:
		_watch_hud.set_watch_visible(false)
	watch_mode_changed.emit(false)
	return true


## 使用局部空间 Transform3D.looking_at 对准整座古戏台中心，绝不使用全局坐标的 look_at_from_position！
func _apply_watch_camera_pose() -> void:
	if _watch_cam == null:
		return
	_watch_cam.fov = 58.0
	var local_pos := Vector3(0.0, 3.35, 13.8)
	var local_target := Vector3(0.0, 4.25, 0.0)
	var xform := Transform3D().looking_at(local_target - local_pos, Vector3.UP)
	xform.origin = local_pos
	_watch_cam.transform = xform


func get_watch_camera_local_transform() -> Transform3D:
	return _watch_cam.transform if _watch_cam != null else Transform3D.IDENTITY


func applaud() -> String:
	total_applause += 1
	_save_module_stats()

	var barks: Array = _cfg.get("applause_barks", ["好——！唱得真地道！"])
	var bark := str(barks[total_applause % max(1, barks.size())])

	for aid in _actors.keys():
		var act := _actors[aid] as OperaPerformer
		if act != null:
			act.trigger_acknowledge()

	for lbl in _audience_barks:
		if is_instance_valid(lbl):
			lbl.text = bark
			lbl.visible = true
	_bark_timer = 2.4

	if _applause_audio != null and is_inside_tree():
		_applause_audio.stream = OperaAudioSynth.get_applause_sfx()
		_applause_audio.play()

	if _watch_hud != null:
		_watch_hud.show_toast("👏 %s（已叫好 %d 次）" % [bark, total_applause], 2.4)

	applauded.emit(total_applause, bark)
	return bark


func _unhandled_input(event: InputEvent) -> void:
	if not is_watching:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).alt_pressed:
			return
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE or kc == KEY_E:
			exit_watch_mode()
			get_viewport().set_input_as_handled()
		elif kc == KEY_SPACE:
			applaud()
			get_viewport().set_input_as_handled()
		elif kc == KEY_V:
			toggle_video_overlay()
			get_viewport().set_input_as_handled()
		elif kc == KEY_P:
			toggle_play_pause()
			get_viewport().set_input_as_handled()
		elif kc == KEY_1 and _repertoires.size() >= 1:
			select_repertoire(str((_repertoires[0] as Dictionary).get("id", "")), true)
			get_viewport().set_input_as_handled()
		elif kc == KEY_2 and _repertoires.size() >= 2:
			select_repertoire(str((_repertoires[1] as Dictionary).get("id", "")), true)
			get_viewport().set_input_as_handled()
		elif kc == KEY_3 and _repertoires.size() >= 3:
			select_repertoire(str((_repertoires[2] as Dictionary).get("id", "")), true)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	tick_performance(delta)
	_update_area_bgm_ducking()


## 计算戏台附近区域的全局 BGM 压低系数（靠近戏台平滑淡出小镇 BGM，让黄梅戏清晰独响）
func compute_bgm_duck_scale(dist_to_stage: float) -> float:
	if is_watching or dist_to_stage <= _bgm_duck_inner:
		return 0.0
	if dist_to_stage >= _bgm_duck_outer:
		return 1.0
	return clampf((dist_to_stage - _bgm_duck_inner) / maxf(0.1, _bgm_duck_outer - _bgm_duck_inner), 0.0, 1.0)


func _update_area_bgm_ducking() -> void:
	if AudioBus == null or not AudioBus.has_method("set_global_music_scale"):
		return
	if _player == null or not (_player is Node3D) or not is_inside_tree():
		return
	var ppos := (_player as Node3D).global_position
	var spos := global_position
	var dist := Vector2(ppos.x - spos.x, ppos.z - spos.z).length()
	AudioBus.call("set_global_music_scale", compute_bgm_duck_scale(dist))


## 确定性演出时间步进（可供单元测试直接驱动）
func tick_performance(delta: float) -> void:
	if delta <= 0.0:
		return
	if _bark_timer > 0.0:
		_bark_timer -= delta
		if _bark_timer <= 0.0:
			for lbl in _audience_barks:
				if is_instance_valid(lbl):
					lbl.visible = false

	var rdef: Dictionary = _repertoire_map.get(current_repertoire_id, {})
	if rdef.is_empty():
		return

	var total_dur := _get_repertoire_duration(rdef)
	if total_dur > 0.0:
		playback_time = fmod(playback_time + delta, total_dur)
		_sync_line_for_time()

	for aid in _actors.keys():
		var act := _actors[aid] as OperaPerformer
		if act != null:
			act.step_performance(delta)


func _get_repertoire_duration(rdef: Dictionary) -> float:
	var lines: Array = rdef.get("lines", [])
	if lines.is_empty():
		return 0.0
	var last: Dictionary = lines[lines.size() - 1]
	return float(last.get("t", 0.0)) + float(last.get("duration", 4.0))


func _sync_line_for_time() -> void:
	var rdef: Dictionary = _repertoire_map.get(current_repertoire_id, {})
	var lines: Array = rdef.get("lines", [])
	if lines.is_empty():
		return
	var total_dur := _get_repertoire_duration(rdef)
	var active_idx := 0
	for i in range(lines.size()):
		var ld: Dictionary = lines[i]
		if playback_time >= float(ld.get("t", 0.0)):
			active_idx = i

	var cur_line: Dictionary = lines[active_idx]
	var progress_pct := (playback_time / maxf(0.01, total_dur)) * 100.0
	var role_lbl := str(cur_line.get("role_label", ""))
	var text := str(cur_line.get("text", ""))
	if _watch_hud != null:
		_watch_hud.update_lyric(role_lbl, text, progress_pct)

	if active_idx != current_line_index:
		current_line_index = active_idx
		var singer := str(cur_line.get("singer", "huadan"))
		var pose := str(cur_line.get("pose", OperaPerformer.POSE_SLEEVE_WAVE))
		if _actors.has("huadan"):
			(_actors["huadan"] as OperaPerformer).set_cue(singer == "huadan" or singer == "duet", pose, role_lbl if singer == "huadan" else "")
		if _actors.has("xiaosheng"):
			(_actors["xiaosheng"] as OperaPerformer).set_cue(singer == "xiaosheng" or singer == "duet", pose, role_lbl if singer == "xiaosheng" else "")
		lyric_changed.emit(active_idx, role_lbl, text)


func _refresh_hud_header() -> void:
	if _watch_hud == null:
		return
	var rdef: Dictionary = _repertoire_map.get(current_repertoire_id, {})
	var era_notes: Dictionary = _cfg.get("era_notes", {})
	var audio_hint := ""
	if using_local_video and using_external_audio:
		audio_hint = "🎬 正在播放内置黄梅戏视频与原声 · 背景为张塝老戏台实景（按 V 可只看戏台）"
	elif using_external_audio:
		audio_hint = "🎵 正在播放内置实录黄梅戏音频"
	else:
		audio_hint = "🎵 五声戏曲伴奏（当前剧目待放入本地视频）"
	_watch_hud.update_header(
		str(rdef.get("title", "黄梅戏")),
		str(rdef.get("excerpt", "")),
		str(era_notes.get(current_era, "")),
		audio_hint
	)


func get_repertoire_ids() -> Array[String]:
	var ids: Array[String] = []
	for r in _repertoires:
		ids.append(str((r as Dictionary).get("id", "")))
	return ids


func get_actor(actor_id: String) -> OperaPerformer:
	return _actors.get(actor_id, null) as OperaPerformer


func _box_mesh(sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	return mi
