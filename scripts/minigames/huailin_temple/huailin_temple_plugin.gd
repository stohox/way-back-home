## 田六村西侧山顶 · 「懷林庵」与盘山公路插件（HuailinTemplePlugin）
##
## 插件化规范（零新增 Autoload、零侵入 player.gd）：
##   - 在田六村西侧海拔 36.2m 山顶铺设青石观景平场，挂载轻量化成品 bldg_huailin_temple.glb（坐西朝东俯瞰全村稻田与蕲水河谷）
##   - 从东升驾校西端 (-145, 0.05, -242) 修建 3D 盘山公路（缓坡 S 弯 <=11°，带实心护坡挡墙、路肩护栏与全段可驾车 Trimesh 碰撞）直达山顶广场
##   - 山门红大门挂载物理层 2 交互点（按 E 推门步入三进独立场景 huailin_temple.tscn：天王殿 -> 露天中庭 -> 宏伟大雄宝殿）
##   - 上香祈福统计隔离持久化至 GameState.modules["huailin_temple"]
class_name HuailinTemplePlugin
extends Node3D

const TEMPLE_MODEL_PATH := "res://assets/models/buildings/bldg_huailin_temple.glb"
const TEMPLE_MODEL_MOBILE_PATH := "res://assets/models/buildings/bldg_huailin_temple_mobile.glb"
const BLUESTONE_ALBEDO := "res://assets/textures/opera_bluestone_albedo.png"
const BLUESTONE_NORMAL := "res://assets/textures/opera_bluestone_normal.png"
const ROAD_2026_ALBEDO := "res://assets/textures/hubei_pbr/tex_asphalt_road_2026.png"
const ROAD_2008_ALBEDO := "res://assets/textures/hubei_pbr/tex_rural_cement_road.png"
const BRICK_PLASTER_TEX := "res://assets/textures/hubei_pbr/tex_old_brick_plaster.png"
const CAMPHOR_GLB := "res://assets/models/props_opt/veg_camphor_tree.glb"
const BAMBOO_GLB := "res://assets/models/props_opt/veg_bamboo_clump.glb"
const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"
const MODULE_KEY := "huailin_temple"

## 田六村西侧山顶平场中心与懷林庵本体位置（坐西朝东 +X 俯瞰田六村）
const SUMMIT_CENTER := Vector3(-372.0, 36.2, -354.0)
const TEMPLE_POS := Vector3(-379.5, 36.2, -354.0)
const TEMPLE_TARGET_DEPTH := 21.5
const ROAD_WIDTH := 7.2

## 盘山公路 3D 控制点（严格沿西山东北坡等高线盘旋爬升，并在进入 z=-372 广场北沿前平滑齐平至 y=36.24，彻底消除庙前高差台阶）
const MOUNTAIN_ROAD_CTRL := [
	Vector3(-145.0, 0.02, -242.0),
	Vector3(-196.0, 0.12, -252.0),
	Vector3(-250.0, 0.45, -268.0),
	Vector3(-292.0, 5.80, -286.0),
	Vector3(-314.0, 12.80, -316.0),
	Vector3(-320.0, 17.40, -356.0),
	Vector3(-326.0, 21.40, -394.0),
	Vector3(-336.0, 25.80, -424.0),
	Vector3(-360.0, 30.40, -426.0),
	Vector3(-364.0, 34.10, -400.0),
	Vector3(-360.0, 36.12, -378.0),
	Vector3(-358.5, 36.24, -371.5),
	Vector3(-358.0, 36.24, -365.0),
]

signal temple_incense_offered(era: String, count: int, message: String)

var current_era: String = "2008"
var model_loaded: bool = false
var incense_count: int = 0
var road_point_count: int = 0
var has_chant_bgm: bool = false

const CHANT_DUCK_INNER := 32.0
const CHANT_DUCK_OUTER := 76.0
const CHANT_DUCK_SOURCE := "huailin_temple"

var _player: Node = null
var _chant_audio: AudioStreamPlayer3D = null
var _road_mesh: MeshInstance3D = null
var _road_lines_2026: MeshInstance3D = null
var _road_mat_2008: StandardMaterial3D = null
var _road_mat_2026: StandardMaterial3D = null
var _lantern_lights: Array[OmniLight3D] = []
var _toast_layer: CanvasLayer = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func setup(player_node: Node) -> void:
	_player = player_node


func _ready() -> void:
	_load_stats()
	_build_mountain_road()
	_build_summit_plaza_and_temple()
	_build_interact_triggers()
	_build_chant_audio()
	_build_toast_ui()

	if EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)
	_apply_era(current_era)


func _exit_tree() -> void:
	if EraController != null and EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.disconnect(_on_era_changed)
	if AudioBus != null and AudioBus.has_method("clear_music_duck"):
		AudioBus.call("clear_music_duck", CHANT_DUCK_SOURCE)


func _load_stats() -> void:
	if GameState == null or not GameState.has_method("get_module"):
		return
	var saved: Dictionary = GameState.get_module(MODULE_KEY)
	incense_count = maxi(0, int(saved.get("incense_count", 0)))


func _save_stats() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "incense_count", incense_count, true)


## 供大地图 / 测试读取的 3D 盘山公路平滑采样点
static func sample_mountain_road_points() -> PackedVector3Array:
	var curve := Curve3D.new()
	curve.bake_interval = 3.2
	for i in range(MOUNTAIN_ROAD_CTRL.size()):
		var p: Vector3 = MOUNTAIN_ROAD_CTRL[i]
		var prev_p: Vector3 = MOUNTAIN_ROAD_CTRL[maxi(0, i - 1)]
		var next_p: Vector3 = MOUNTAIN_ROAD_CTRL[mini(MOUNTAIN_ROAD_CTRL.size() - 1, i + 1)]
		var tang := (next_p - prev_p) * 0.26
		if i == 0 or i == MOUNTAIN_ROAD_CTRL.size() - 1:
			tang = Vector3.ZERO
		curve.add_point(p, -tang, tang)
	return curve.get_baked_points()


func _build_mountain_road() -> void:
	var pts := sample_mountain_road_points()
	road_point_count = pts.size()
	if pts.size() < 2:
		return

	var road_root := StaticBody3D.new()
	road_root.name = "HuailinMountainRoad"
	road_root.collision_layer = 1
	add_child(road_root)

	_road_mat_2008 = _make_pbr_mat(Color(0.76, 0.74, 0.68), ROAD_2008_ALBEDO, "", 0.90, 0.14)
	_road_mat_2026 = _make_pbr_mat(Color(0.32, 0.34, 0.36), ROAD_2026_ALBEDO, "", 0.84, 0.14)
	var wall_mat := _make_pbr_mat(Color(0.54, 0.52, 0.48), BRICK_PLASTER_TEX, "", 0.92, 0.22)
	var rail_mat := _make_pbr_mat(Color(0.78, 0.78, 0.75), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.84, 0.45)

	var half_w := ROAD_WIDTH * 0.5
	var deck_st := SurfaceTool.new()
	deck_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var skirt_st := SurfaceTool.new()
	skirt_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var line_st := SurfaceTool.new()
	line_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rail_st := SurfaceTool.new()
	rail_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var col_faces := PackedVector3Array()

	for i in range(pts.size() - 1):
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var t0 := _road_tangent(pts, i)
		var t1 := _road_tangent(pts, i + 1)
		var r0 := Vector3(t0.z, 0.0, -t0.x).normalized() * half_w
		var r1 := Vector3(t1.z, 0.0, -t1.x).normalized() * half_w

		var a0 := p0 - r0
		var b0 := p0 + r0
		var a1 := p1 - r1
		var b1 := p1 + r1

		# 路面（顶面双三角 + 写入 Trimesh 碰撞，使车辆和角色顺滑上山）
		var nrm := (b0 - a0).cross(a1 - a0).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		deck_st.set_normal(nrm); deck_st.add_vertex(a0)
		deck_st.set_normal(nrm); deck_st.add_vertex(b1)
		deck_st.set_normal(nrm); deck_st.add_vertex(a1)
		deck_st.set_normal(nrm); deck_st.add_vertex(a0)
		deck_st.set_normal(nrm); deck_st.add_vertex(b0)
		deck_st.set_normal(nrm); deck_st.add_vertex(b1)

		col_faces.append(a0); col_faces.append(b1); col_faces.append(a1)
		col_faces.append(a0); col_faces.append(b0); col_faces.append(b1)

		# 2026 中央黄色虚线
		if i % 2 == 0:
			var lr0 := r0.normalized() * 0.10
			var lr1 := r1.normalized() * 0.10
			var up_e := Vector3(0.0, 0.04, 0.0)
			line_st.set_normal(nrm); line_st.add_vertex(p0 - lr0 + up_e)
			line_st.set_normal(nrm); line_st.add_vertex(p1 + lr1 + up_e)
			line_st.set_normal(nrm); line_st.add_vertex(p1 - lr1 + up_e)
			line_st.set_normal(nrm); line_st.add_vertex(p0 - lr0 + up_e)
			line_st.set_normal(nrm); line_st.add_vertex(p0 + lr0 + up_e)
			line_st.set_normal(nrm); line_st.add_vertex(p1 + lr1 + up_e)

		# 两侧护坡挡墙裙边（深入山体 16m，彻底杜绝盘山路悬空穿帮）
		var drop := Vector3(0.0, -16.0, 0.0)
		var out_l0 := a0 - r0.normalized() * 0.55
		var out_l1 := a1 - r1.normalized() * 0.55
		var out_r0 := b0 + r0.normalized() * 0.55
		var out_r1 := b1 + r1.normalized() * 0.55

		_append_quad_double(skirt_st, a0, a1, out_l1 + drop, out_l0 + drop)
		_append_quad_double(skirt_st, b1, b0, out_r0 + drop, out_r1 + drop)

		# 爬坡段（海拔 > 1.2m 且尚未进入山顶平场入口 z < -372.5）加装两侧 0.62m 矮石防撞护栏及碰撞
		var in_summit_entry := (p0.z > -372.8 and p0.y > 35.4) or (p1.z > -372.8 and p1.y > 35.4)
		if (p0.y > 1.2 or p1.y > 1.2) and not in_summit_entry:
			var rh := Vector3(0.0, 0.62, 0.0)
			var rw0 := r0.normalized() * 0.34
			var rw1 := r1.normalized() * 0.34
			# 左侧护栏
			_append_quad_double(rail_st, a0, a1, a1 + rh, a0 + rh)
			_append_quad_double(rail_st, a0 + rh, a1 + rh, a1 - rw1 + rh, a0 - rw0 + rh)
			_append_quad_double(rail_st, a0 - rw0, a0 - rw0 + rh, a1 - rw1 + rh, a1 - rw1)
			col_faces.append(a0); col_faces.append(a1 + rh); col_faces.append(a0 + rh)
			col_faces.append(a0); col_faces.append(a1); col_faces.append(a1 + rh)
			# 右侧护栏
			_append_quad_double(rail_st, b1, b0, b0 + rh, b1 + rh)
			_append_quad_double(rail_st, b0 + rh, b0 + rw0 + rh, b1 + rw1 + rh, b1 + rh)
			_append_quad_double(rail_st, b0 + rw0, b1 + rw1, b1 + rw1 + rh, b0 + rw0 + rh)
			col_faces.append(b1); col_faces.append(b0 + rh); col_faces.append(b1 + rh)
			col_faces.append(b1); col_faces.append(b0); col_faces.append(b0 + rh)

	_road_mesh = MeshInstance3D.new()
	_road_mesh.name = "MountainRoadDeck"
	_road_mesh.mesh = deck_st.commit()
	_road_mesh.material_override = _road_mat_2026
	road_root.add_child(_road_mesh)

	var skirt_mi := MeshInstance3D.new()
	skirt_mi.name = "MountainRoadRetainingWalls"
	skirt_mi.mesh = skirt_st.commit()
	skirt_mi.material_override = wall_mat
	road_root.add_child(skirt_mi)

	var rail_mi := MeshInstance3D.new()
	rail_mi.name = "MountainRoadGuardrails"
	rail_mi.mesh = rail_st.commit()
	rail_mi.material_override = rail_mat
	road_root.add_child(rail_mi)

	_road_lines_2026 = MeshInstance3D.new()
	_road_lines_2026.name = "MountainRoadLines2026"
	_road_lines_2026.mesh = line_st.commit()
	var ymat := StandardMaterial3D.new()
	ymat.albedo_color = Color(0.95, 0.80, 0.28)
	ymat.roughness = 0.78
	ymat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_road_lines_2026.material_override = ymat
	road_root.add_child(_road_lines_2026)

	var cs := CollisionShape3D.new()
	cs.name = "MountainRoadTrimesh"
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	cs.shape = shape
	road_root.add_child(cs)

	# 山脚指路石碑（东升驾校路口往西拐上山处）
	var sign_root := Node3D.new()
	sign_root.name = "MountainRoadSignpost"
	sign_root.position = Vector3(-232.0, 0.45, -261.5)
	sign_root.rotation_degrees.y = 75.0
	add_child(sign_root)
	var post := _box_mesh(Vector3(0.28, 2.2, 0.28), rail_mat)
	post.position = Vector3(0.0, 1.1, 0.0)
	sign_root.add_child(post)
	var board := _box_mesh(Vector3(2.4, 0.76, 0.12), _make_solid_mat(Color(0.18, 0.12, 0.08), 0.72))
	board.position = Vector3(0.0, 2.0, 0.0)
	sign_root.add_child(board)
	var slbl := Label3D.new()
	slbl.text = "▲ 懷林庵盘山公路\n西山顶古刹 · 可行车登顶"
	slbl.position = Vector3(0.0, 2.0, 0.08)
	slbl.font_size = 44
	slbl.pixel_size = 0.0034
	slbl.outline_size = 7
	slbl.modulate = Color(0.99, 0.86, 0.40)
	if ResourceLoader.exists(SERIF_FONT_PATH):
		slbl.font = load(SERIF_FONT_PATH) as Font
	sign_root.add_child(slbl)


func _build_summit_plaza_and_temple() -> void:
	var summit := StaticBody3D.new()
	summit.name = "HuailinSummitPlaza"
	summit.collision_layer = 1
	summit.position = SUMMIT_CENTER
	add_child(summit)

	var bluestone_mat := _make_pbr_mat(Color(0.86, 0.89, 0.92), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.84, 0.42)
	var stone_wall_mat := _make_pbr_mat(Color(0.56, 0.55, 0.52), BRICK_PLASTER_TEX, "", 0.92, 0.20)
	var curb_mat := _make_pbr_mat(Color(0.68, 0.71, 0.75), BLUESTONE_ALBEDO, BLUESTONE_NORMAL, 0.80, 0.62)

	# 1. 山顶 46m x 36m 青石平场 + 深入山体 22m 实心石基座（杜绝山顶边缘悬空）
	var top_cs := CollisionShape3D.new()
	var top_box := BoxShape3D.new()
	top_box.size = Vector3(46.0, 0.40, 36.0)
	top_cs.shape = top_box
	top_cs.position = Vector3(0.0, -0.20, 0.0)
	summit.add_child(top_cs)

	var top_slab := _box_mesh(Vector3(46.0, 0.40, 36.0), bluestone_mat)
	top_slab.name = "SummitBluestoneSurface"
	top_slab.position = Vector3(0.0, -0.20, 0.0)
	summit.add_child(top_slab)

	var foundation := _box_mesh(Vector3(47.6, 22.0, 37.6), stone_wall_mat)
	foundation.name = "SummitStoneFoundation"
	foundation.position = Vector3(0.0, -11.4, 0.0)
	summit.add_child(foundation)

	# 2. 东侧观景台青石矮护栏（可俯瞰田六村全景与蕲水河谷，北侧留口接盘山公路）
	for seg in [
		[Vector3(0.45, 0.86, 36.0), Vector3(22.75, 0.43, 0.0)],
		[Vector3(46.0, 0.86, 0.45), Vector3(0.0, 0.43, 17.75)],
		[Vector3(24.0, 0.86, 0.45), Vector3(-11.0, 0.43, -17.75)],
		[Vector3(0.45, 0.86, 36.0), Vector3(-22.75, 0.43, 0.0)],
	]:
		var sz: Vector3 = seg[0]
		var pos: Vector3 = seg[1]
		var rmi := _box_mesh(sz, curb_mat)
		rmi.position = pos
		summit.add_child(rmi)
		var rcs := CollisionShape3D.new()
		var rbox := BoxShape3D.new()
		rbox.size = sz
		rcs.shape = rbox
		rcs.position = pos
		summit.add_child(rcs)

	# 观景台青石望柱装饰
	for zp in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		var post := _box_mesh(Vector3(0.56, 1.18, 0.56), curb_mat)
		post.position = Vector3(22.75, 0.59, float(zp))
		summit.add_child(post)

	# 3. 挂载你生成的「懷林庵」高清外观 GLB（坐西朝东，正门面向 +X 广场）
	var temple_root := Node3D.new()
	temple_root.name = "HuailinTempleExterior"
	temple_root.position = TEMPLE_POS
	temple_root.rotation.y = PI * 0.5 # 模型正面 +Z 旋至 +X（坐西朝东）
	add_child(temple_root)

	var model_path := resolve_temple_model_path()
	if not model_path.is_empty():
		var packed := load(model_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				# 实测 GLB 深度约 0.94m -> 放大至 ~21.5m 真实古刹体量
				var sc := TEMPLE_TARGET_DEPTH / 0.94
				inst.scale = Vector3.ONE * sc
				temple_root.add_child(inst)
				model_loaded = true

	# 寺庙主体防穿墙碰撞体（留出正门台阶前方供玩家近距离按 E 推门入内）
	var body := StaticBody3D.new()
	body.name = "HuailinTempleCollider"
	body.collision_layer = 1
	temple_root.add_child(body)
	var bcs := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(17.8, 8.6, 19.6)
	bcs.shape = bbox
	bcs.position = Vector3(0.0, 4.3, -0.4)
	body.add_child(bcs)

	# 仅在未加载外部高清外观 GLB 时补挂程序化匾额（成品 GLB 门楣已自带高清「懷林庵」木匾，避免双匾重叠）
	if not model_loaded:
		var plaque_bg := _box_mesh(Vector3(2.8, 0.84, 0.14), _make_solid_mat(Color(0.14, 0.08, 0.05), 0.62))
		plaque_bg.name = "HuailinPlaqueBoard"
		plaque_bg.position = Vector3(0.0, 3.85, 9.75)
		temple_root.add_child(plaque_bg)

		var plaque := Label3D.new()
		plaque.name = "HuailinPlaque3D"
		plaque.text = "懷 林 庵"
		plaque.position = Vector3(0.0, 3.85, 9.84)
		plaque.font_size = 76
		plaque.pixel_size = 0.0052
		plaque.outline_size = 10
		plaque.modulate = Color(0.99, 0.84, 0.34, 1.0)
		plaque.outline_modulate = Color(0.18, 0.06, 0.02, 0.96)
		if ResourceLoader.exists(SERIF_FONT_PATH):
			plaque.font = load(SERIF_FONT_PATH) as Font
		temple_root.add_child(plaque)

	# 山门双红灯笼暖光
	for lx in [-2.3, 2.3]:
		var ol := OmniLight3D.new()
		ol.position = Vector3(lx, 3.2, 10.3)
		ol.light_color = Color(1.0, 0.66, 0.30)
		ol.light_energy = 2.0
		ol.omni_range = 11.0
		temple_root.add_child(ol)
		_lantern_lights.append(ol)

	# 山顶古树与翠竹点缀（绕寺庙南北两侧与观景台一角，营造深山古刹意境）
	_spawn_summit_trees()


func _spawn_summit_trees() -> void:
	var camphor_packed := load(CAMPHOR_GLB) as PackedScene if ResourceLoader.exists(CAMPHOR_GLB) else null
	var bamboo_packed := load(BAMBOO_GLB) as PackedScene if ResourceLoader.exists(BAMBOO_GLB) else null

	if camphor_packed != null:
		for spec in [
			[Vector3(-361.0, 36.2, -368.0), 1.15, 0.4],
			[Vector3(-361.0, 36.2, -339.5), 1.25, 2.1],
			[Vector3(-391.0, 36.2, -366.5), 1.32, 1.2],
			[Vector3(-391.0, 36.2, -341.0), 1.20, 3.5],
		]:
			var inst := camphor_packed.instantiate() as Node3D
			if inst != null:
				inst.position = spec[0]
				inst.scale = Vector3.ONE * float(spec[1])
				inst.rotation.y = float(spec[2])
				add_child(inst)

	if bamboo_packed != null:
		for spec in [
			[Vector3(-384.0, 36.2, -368.5), 1.05, 0.8],
			[Vector3(-384.0, 36.2, -339.0), 1.12, 2.6],
			[Vector3(-354.5, 36.2, -340.0), 0.96, 1.5],
		]:
			var inst := bamboo_packed.instantiate() as Node3D
			if inst != null:
				inst.position = spec[0]
				inst.scale = Vector3.ONE * float(spec[1])
				inst.rotation.y = float(spec[2])
				add_child(inst)


func _build_interact_triggers() -> void:
	# 1. 山门红大门入口（按 E 步入三进独立室内：天王殿 -> 露天中庭 -> 大雄宝殿）
	var door := Area3D.new()
	door.name = "HuailinDoorPortal"
	door.collision_layer = 2
	door.collision_mask = 0
	door.position = TEMPLE_POS + Vector3(11.3, 0.4, 0.0)
	door.set_script(_make_trigger_script("enter_temple_interior", "按 E 推开山门 · 步入懷林庵（天王殿 / 中庭 / 大雄宝殿）"))
	door.set("_plugin", self)
	add_child(door)

	var dcs := CollisionShape3D.new()
	var dbox := BoxShape3D.new()
	dbox.size = Vector3(3.4, 2.8, 4.4)
	dcs.shape = dbox
	dcs.position = Vector3(0.0, 1.2, 0.0)
	door.add_child(dcs)

	var hint := Label3D.new()
	hint.name = "EnterTempleHint3D"
	hint.text = "步入懷林庵（按 E）"
	hint.position = Vector3(0.0, 2.35, 0.0)
	hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hint.font_size = 38
	hint.pixel_size = 0.0028
	hint.outline_size = 7
	hint.modulate = Color(1.0, 0.90, 0.48, 0.96)
	door.add_child(hint)

	# 2. 山顶东崖观景台眺望点
	var vista := Area3D.new()
	vista.name = "HuailinVistaInteract"
	vista.collision_layer = 2
	vista.collision_mask = 0
	vista.position = SUMMIT_CENTER + Vector3(20.5, 0.2, 0.0)
	vista.set_script(_make_trigger_script("admire_summit_vista", "按 E 登高远眺 · 俯瞰田六村与蕲水河谷"))
	vista.set("_plugin", self)
	add_child(vista)

	var vcs := CollisionShape3D.new()
	var vsp := SphereShape3D.new()
	vsp.radius = 2.4
	vcs.shape = vsp
	vcs.position = Vector3(0.0, 1.0, 0.0)
	vista.add_child(vcs)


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


func resolve_temple_model_path(force_mobile: Variant = null) -> String:
	return PlatformProfile.resolve_model_path(TEMPLE_MODEL_PATH, force_mobile)


func enter_temple_interior() -> void:
	if SceneManager != null:
		SceneManager.load_scene("huailin_temple")


func admire_summit_vista() -> String:
	incense_count += 1
	_save_stats()
	if AudioBus != null and AudioBus.has_method("play_sfx"):
		AudioBus.play_sfx("temple_bell", -4.0, 1.0)
	var msg := (
		"【2008 · 懷林庵山顶】晨钟穿透西山薄雾，山下田六村稻浪翻涌，张塝大桥如一弯新月横卧蕲水之上。"
		if current_era == "2008"
		else "【2026 · 懷林庵山顶】盘山水泥路修到了山门前，新瓦白墙散落稻田间，唯有这方西山古刹依旧静守乡愁。"
	)
	if _toast_panel != null and _toast_label != null:
		_toast_label.text = msg
		_toast_panel.visible = true
		_toast_timer = 5.0
	temple_incense_offered.emit(current_era, incense_count, msg)
	return msg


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
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72, 1.0))
	m.add_child(_toast_label)


func _on_era_changed(new_era: String) -> void:
	_apply_era(new_era)


func _apply_era(era: String) -> void:
	current_era = era
	if _road_mesh != null:
		_road_mesh.material_override = _road_mat_2008 if era == "2008" else _road_mat_2026
	if _road_lines_2026 != null:
		_road_lines_2026.visible = (era != "2008")
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.light_energy = 1.8 if era == "2008" else 2.4


func _build_chant_audio() -> void:
	_chant_audio = AudioStreamPlayer3D.new()
	_chant_audio.name = "HuailinChantBgm3D"
	_chant_audio.position = TEMPLE_POS + Vector3(6.0, 3.2, 0.0)
	_chant_audio.unit_size = 24.0
	_chant_audio.max_distance = CHANT_DUCK_OUTER + 12.0
	_chant_audio.volume_db = -3.0
	_chant_audio.bus = "Music"
	add_child(_chant_audio)
	var stream: AudioStream = null
	if AudioBus != null and AudioBus.has_method("get_bgm_stream"):
		stream = AudioBus.call("get_bgm_stream", "temple") as AudioStream
	if stream != null:
		_chant_audio.stream = stream
		has_chant_bgm = true
		if is_inside_tree():
			_chant_audio.play()


func compute_bgm_duck_scale(dist_to_temple: float) -> float:
	if dist_to_temple <= CHANT_DUCK_INNER:
		return 0.0
	if dist_to_temple >= CHANT_DUCK_OUTER:
		return 1.0
	return clampf((dist_to_temple - CHANT_DUCK_INNER) / maxf(0.1, CHANT_DUCK_OUTER - CHANT_DUCK_INNER), 0.0, 1.0)


func _update_chant_ducking() -> void:
	if AudioBus == null or not AudioBus.has_method("set_music_duck"):
		return
	if _player == null or not (_player is Node3D) or not is_inside_tree() or not has_chant_bgm:
		return
	var ppos := (_player as Node3D).global_position
	var dist := Vector2(ppos.x - TEMPLE_POS.x, ppos.z - TEMPLE_POS.z).length()
	AudioBus.call("set_music_duck", CHANT_DUCK_SOURCE, compute_bgm_duck_scale(dist))


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
	_update_chant_ducking()


func _road_tangent(pts: PackedVector3Array, idx: int) -> Vector3:
	if idx == 0:
		return (pts[1] - pts[0]).normalized()
	elif idx == pts.size() - 1:
		return (pts[idx] - pts[idx - 1]).normalized()
	return (pts[idx + 1] - pts[idx - 1]).normalized()


func _append_quad_double(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	var n := (v1 - v0).cross(v2 - v0).normalized()
	st.set_normal(n); st.add_vertex(v0); st.add_vertex(v1); st.add_vertex(v2)
	st.set_normal(n); st.add_vertex(v0); st.add_vertex(v2); st.add_vertex(v3)
	st.set_normal(-n); st.add_vertex(v0); st.add_vertex(v2); st.add_vertex(v1)
	st.set_normal(-n); st.add_vertex(v0); st.add_vertex(v3); st.add_vertex(v2)


func _make_pbr_mat(tint: Color, alb_path: String, nrm_path: String, rough: float, uv_scale: float) -> StandardMaterial3D:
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


func _make_solid_mat(col: Color, rough: float) -> StandardMaterial3D:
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
