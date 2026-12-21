## 张塝镇无缝主世界控制器（TownWorld）
##
## 负责：
##   - 从 data/town_chunks.json 加载田六村、桥东市场、中心小学区块并拼接连续路网底盘
##   - 统一调度唯一 WorldEnvironment、单一主太阳光、Era2008 / Era2026 同步切换
##   - 按玩家距离流式裁剪远端区块细节灯光/粒子，守住 Iris Xe 60 FPS 红线
##   - 实时监测玩家所在区域，刷新 HUD 地名与自动解锁快速传送地标
##   - 支持 M 键小镇地图快速传送（含过渡遮罩与安全地面落点）
class_name TownWorld
extends Node3D

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_2008: DirectionalLight3D = $Sun2008
@onready var sun_2026: DirectionalLight3D = $Sun2026
@onready var chunks_root: Node3D = $ChunksRoot
@onready var roads_root: Node3D = $RoadsRoot
@onready var player: CharacterBody3D = $Player
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: CanvasLayer = $HUD

var scene_id: String = "zhangbang_town"
var current_district_id: String = "tianliu_village"
var detail_cull_radius: float = 125.0

var _env_2008: Environment = null
var _env_2026: Environment = null
var _chunks: Dictionary = {}
var _chunk_order: Array[TownChunk] = []
var _road_mats_2008: Array[StandardMaterial3D] = []
var _road_mats_2026: Array[StandardMaterial3D] = []
var _road_meshes: Array[MeshInstance3D] = []
var _road_lines_2026: Array[MeshInstance3D] = []
var _era_blocks_2008: Array[Node3D] = []
var _era_blocks_2026: Array[Node3D] = []
var _has_blender_valley: bool = false
var _has_blender_bridge: bool = false
var _has_blender_qiaodong: bool = false
var _cull_timer: float = 0.0
const TownVehicleScript := preload("res://scripts/world/town_vehicle.gd")

var _pos_save_timer: float = 0.0
var _is_fast_traveling: bool = false
var _town_map_ui: Node = null
var _waypoint_beacon: MeshInstance3D = null


func _ready() -> void:
	SceneManager.current_scene_id = "zhangbang_town"
	_env_2008 = load("res://assets/era_2008_environment.tres")
	_env_2026 = load("res://assets/era_2026_environment.tres")

	_ensure_transition_layer()
	_mount_shared_ui()
	_load_town_layout()
	_spawn_town_vehicles()
	_apply_initial_player_placement()

	toggle_era(EraController.current_era)

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)
	if hud != null:
		NarrationSystem.register_hud(hud)
		if _town_map_ui != null and hud.has_method("register_town_map_ui"):
			hud.call("register_town_map_ui", _town_map_ui)

	_sync_post_process_visibility()
	GameState.settings_changed.connect(_sync_post_process_visibility)
	EraController.era_changed.connect(_on_era_changed)

	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", EraController.current_era)

	_update_district_and_culling(true)
	GameState.on_scene_entered("zhangbang_town")

	if not GameState.intro_played and EraController.current_era == "2008" and current_district_id == "tianliu_village":
		GameState.intro_played = true
		GameState.save_game()
		_play_intro_deferred()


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
		["TownMapUI", "res://scenes/ui/town_map_ui.tscn"],
	]:
		if get_node_or_null(entry[0]) == null:
			var packed := load(entry[1]) as PackedScene
			if packed != null:
				var inst := packed.instantiate()
				add_child(inst)
				if entry[0] == "MobileControls" and inst.has_method("set_combat_mode"):
					inst.call("set_combat_mode", false)
				elif entry[0] == "TownMapUI":
					_town_map_ui = inst


func _load_town_layout() -> void:
	var path := "res://data/town_chunks.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		GameLogger.error("town_chunks.json 不存在")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		GameLogger.error("town_chunks.json 解析失败")
		return
	var data := json.data as Dictionary
	detail_cull_radius = float(data.get("detail_cull_radius", 125.0))

	for c_def in data.get("chunks", []):
		if not (c_def is Dictionary):
			continue
		var cd := c_def as Dictionary
		var chunk := TownChunk.new()
		chunk.chunk_id = str(cd.get("id", ""))
		chunk.name = "Chunk_" + chunk.chunk_id
		chunk.district_name = str(cd.get("name", chunk.chunk_id))
		chunk.source_scene_path = str(cd.get("scene_file", ""))
		var off: Dictionary = cd.get("offset", {})
		chunk.position = Vector3(float(off.get("x", 0.0)), float(off.get("y", 0.0)), float(off.get("z", 0.0)))
		chunk.rotation.y = deg_to_rad(float(cd.get("rotation_y", 0.0)))
		var bc: Dictionary = cd.get("bounds_center", {})
		chunk.bounds_center_local = Vector3(float(bc.get("x", 0.0)), float(bc.get("y", 0.0)), float(bc.get("z", 0.0))) - chunk.position
		chunk.district_radius = float(cd.get("district_radius", 42.0))
		chunks_root.add_child(chunk)
		chunk.load_chunk()
		_chunks[chunk.chunk_id] = chunk
		_chunk_order.append(chunk)

	_mount_blender_environment_assets()
	if not _has_blender_valley:
		_build_valley_and_distant_hills()
	_build_roads(data.get("roads", []))
	if not _has_blender_valley:
		_build_river_strip(data.get("river", {}))
	if not _has_blender_qiaodong:
		_build_qiaodong_plaza(data.get("plaza", {}))
		_build_qiaodong_starter_street_blocks()
	else:
		_mount_qiaodong_chinese_signs()
	_build_reserved_gates(data.get("reserved_gates", []))


## 挂载 Blender 5.3 精建的 1:1 河谷地形、微拱张塝大桥、桥东五岔路口及沿街楼群，并接入双年代材质与显隐切换
func _mount_blender_environment_assets() -> void:
	const VALLEY_GLB := "res://assets/models/environment/env_zhangbang_river_valley.glb"
	const BRIDGE_GLB := "res://assets/models/environment/env_zhangbang_bridge.glb"
	const QIAODONG_GLB := "res://assets/models/environment/env_qiaodong_hub.glb"

	if ResourceLoader.exists(VALLEY_GLB):
		var v_packed := load(VALLEY_GLB) as PackedScene
		if v_packed != null:
			var v_inst := v_packed.instantiate() as Node3D
			if v_inst != null:
				v_inst.name = "Env_ZhangbangRiverValley"
				roads_root.add_child(v_inst)
				_has_blender_valley = true

	if ResourceLoader.exists(BRIDGE_GLB):
		var b_packed := load(BRIDGE_GLB) as PackedScene
		if b_packed != null:
			var b_inst := b_packed.instantiate() as Node3D
			if b_inst != null:
				b_inst.name = "Env_ZhangbangBridge"
				roads_root.add_child(b_inst)
				_has_blender_bridge = true
				_wire_blender_era_nodes(b_inst)

	if ResourceLoader.exists(QIAODONG_GLB):
		var q_packed := load(QIAODONG_GLB) as PackedScene
		if q_packed != null:
			var q_inst := q_packed.instantiate() as Node3D
			if q_inst != null:
				q_inst.name = "Env_QiaodongHub1to1"
				roads_root.add_child(q_inst)
				_has_blender_qiaodong = true
				_wire_blender_era_nodes(q_inst)


func _wire_blender_era_nodes(root: Node) -> void:
	for ch in root.get_children():
		var cname := ch.name
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if cname == "SM_Bridge_RoadDeck" or cname == "SM_Qiaodong_PlazaRoad":
				var is_br := (cname == "SM_Bridge_RoadDeck")
				var mat08 := StandardMaterial3D.new()
				mat08.albedo_color = Color(0.62, 0.61, 0.58) if is_br else Color(0.66, 0.65, 0.62)
				mat08.roughness = 0.88
				var mat26 := StandardMaterial3D.new()
				mat26.albedo_color = Color(0.26, 0.28, 0.31) if is_br else Color(0.20, 0.21, 0.24)
				mat26.roughness = 0.84
				_road_mats_2008.append(mat08)
				_road_mats_2026.append(mat26)
				_road_meshes.append(mi)
			elif cname == "SM_Bridge_YellowLines2026":
				_road_lines_2026.append(mi)
			elif cname.begins_with("SM_QD_08"):
				_era_blocks_2008.append(mi)
			elif cname.begins_with("SM_QD_26"):
				_era_blocks_2026.append(mi)
		if ch is Node3D and (cname == "Qiaodong_Era2008" or cname == "Qiaodong_Era2026"):
			if cname == "Qiaodong_Era2008":
				_era_blocks_2008.append(ch as Node3D)
			else:
				_era_blocks_2026.append(ch as Node3D)
		_wire_blender_era_nodes(ch)


## 在 1:1 桥东标志楼立面上挂载清晰的 2008 / 2026 中文招牌文字（与共享楼壳 + 双年代门头板完美契合）
func _mount_qiaodong_chinese_signs() -> void:
	var signs := [
		# 桥头正北 C 位绿标主楼（严格退离门头板 +0.42m 零穿模）
		{"pos": Vector3(25.95, 3.55, 14.58), "yaw": -22.0, "s08": "张塝百货供销社", "s26": "中国邮政 · 农业银行"},
		# 东北沿河街首排红顶楼
		{"pos": Vector3(38.60, 3.55, 7.64), "yaw": -35.0, "s08": "张塝副食百货", "s26": "蜜雪冰城 · 张塝镇店"},
		# 东口大蓝广告牌主楼（高标 + 门头）
		{"pos": Vector3(57.48, 6.45, 26.04), "yaw": -52.0, "s08": "蕲春张塝农贸大市场", "s26": "百事有购物中心 · 海尔"},
		{"pos": Vector3(57.48, 3.55, 26.04), "yaw": -52.0, "s08": "天天网吧 · 2元/小时", "s26": "沙县小吃 · 博雅书店"},
		# 桥南西侧暖黄转角楼
		{"pos": Vector3(4.78, 3.55, 36.55), "yaw": 56.0, "s08": "老王五金家电维修", "s26": "华阳土菜 · 特色早点"},
		# 东南前景大综合楼
		{"pos": Vector3(50.18, 3.55, 51.70), "yaw": -138.0, "s08": "春风理发 · 农资经销", "s26": "张塝综合商贸城 · 特步"},
	]
	for sd in signs:
		for era_idx in [0, 1]:
			var lbl := Label3D.new()
			lbl.text = str(sd["s08"] if era_idx == 0 else sd["s26"])
			lbl.position = sd["pos"]
			lbl.rotation.y = deg_to_rad(float(sd["yaw"]))
			lbl.font_size = 56
			lbl.pixel_size = 0.012
			lbl.outline_size = 12
			lbl.modulate = Color(1.0, 0.96, 0.84) if era_idx == 0 else Color(1.0, 1.0, 1.0)
			roads_root.add_child(lbl)
			if era_idx == 0:
				_era_blocks_2008.append(lbl)
			else:
				_era_blocks_2026.append(lbl)


func _build_valley_and_distant_hills() -> void:
	# 1. 统一无缝谷地草地底盘（y = -0.025，避免与各个区块局部地面冲突）
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "TownValleyFloor"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(1050.0, 1050.0)
	floor_mi.mesh = pmesh
	floor_mi.position = Vector3(0.0, -0.025, -40.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.28, 0.42, 0.24)
	fmat.roughness = 0.96
	floor_mi.material_override = fmat
	roads_root.add_child(floor_mi)

	# 2. 远处大别山外围环绕群山（R = 420–470m，绝不遮挡镇内街道）
	var hill_mat := StandardMaterial3D.new()
	hill_mat.albedo_color = Color(0.24, 0.38, 0.26)
	hill_mat.roughness = 0.95
	var count := 28
	for i in range(count):
		var ang := (float(i) / float(count)) * TAU
		var radius := 430.0 + sin(float(i) * 1.7) * 32.0
		var hill := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 18.0 + fmod(float(i) * 7.0, 16.0)
		cone.bottom_radius = 78.0 + fmod(float(i) * 11.0, 26.0)
		cone.height = 46.0 + fmod(float(i) * 13.0, 28.0)
		cone.radial_segments = 10
		hill.mesh = cone
		hill.material_override = hill_mat
		hill.position = Vector3(cos(ang) * radius, cone.height * 0.42 - 4.0, sin(ang) * radius - 40.0)
		roads_root.add_child(hill)


func _build_roads(roads: Array) -> void:
	for r_def in roads:
		if not (r_def is Dictionary):
			continue
		var rd := r_def as Dictionary
		var w := float(rd.get("width", 9.0))
		var is_bridge := bool(rd.get("is_bridge", false))
		if is_bridge and _has_blender_bridge:
			continue
		var pts := _sample_smooth_road_points(rd)
		if pts.size() < 2:
			continue

		var mat08 := StandardMaterial3D.new()
		# 2008 年：浅灰白乡村水泥硬化路面与混凝土桥面
		mat08.albedo_color = Color(0.66, 0.65, 0.62) if not is_bridge else Color(0.60, 0.59, 0.56)
		mat08.roughness = 0.88
		var mat26 := StandardMaterial3D.new()
		# 2026 年：深灰黑现代柏油沥青路面
		mat26.albedo_color = Color(0.20, 0.21, 0.24) if not is_bridge else Color(0.28, 0.30, 0.33)
		mat26.roughness = 0.84

		var road_mi := _build_ribbon_mesh(str(rd.get("id", "Road")), pts, w, 0.022 if is_bridge else 0.014)
		_road_mats_2008.append(mat08)
		_road_mats_2026.append(mat26)
		_road_meshes.append(road_mi)
		roads_root.add_child(road_mi)

		# 道路中央虚线（仅 2026 年柏油路显示现代黄标线）
		for i in range(pts.size() - 1):
			if i % 2 == 0:
				var pair: Array[Vector3] = [pts[i], pts[i + 1]]
				var seg_mesh := _build_ribbon_mesh("Line_%d" % i, pair, 0.16, 0.030 if is_bridge else 0.022)
				var lmat := StandardMaterial3D.new()
				lmat.albedo_color = Color(0.92, 0.78, 0.28)
				lmat.roughness = 0.8
				seg_mesh.material_override = lmat
				roads_root.add_child(seg_mesh)
				_road_lines_2026.append(seg_mesh)

		# 两侧人行路肩或大桥护栏
		var side_offset := w * 0.5 + (0.28 if is_bridge else 0.65)
		var rail_w := 0.42 if is_bridge else 1.25
		var rail_h := 0.92 if is_bridge else 0.06
		var curb_mat := StandardMaterial3D.new()
		curb_mat.albedo_color = Color(0.84, 0.84, 0.82) if is_bridge else Color(0.56, 0.54, 0.50)
		curb_mat.roughness = 0.88

		for side in [-1.0, 1.0]:
			var side_pts: Array[Vector3] = []
			for i in range(pts.size()):
				var tangent := _get_tangent(pts, i)
				var right := Vector3(tangent.z, 0.0, -tangent.x).normalized()
				side_pts.append(pts[i] + right * (side * side_offset))
			var curb_mi := _build_wall_ribbon_mesh("Curb_%s" % str(side), side_pts, rail_w, rail_h, 0.0)
			curb_mi.material_override = curb_mat
			roads_root.add_child(curb_mi)


func _sample_smooth_road_points(rd: Dictionary) -> Array[Vector3]:
	var raw_pts: Array[Vector3] = []
	if rd.has("points"):
		for p in rd.get("points", []):
			if p is Dictionary:
				raw_pts.append(Vector3(float(p.get("x", 0.0)), 0.0, float(p.get("z", 0.0))))
	elif rd.has("from") and rd.has("to"):
		raw_pts.append(Vector3(float(rd["from"].get("x", 0.0)), 0.0, float(rd["from"].get("z", 0.0))))
		raw_pts.append(Vector3(float(rd["to"].get("x", 0.0)), 0.0, float(rd["to"].get("z", 0.0))))
	if raw_pts.size() < 2:
		return raw_pts

	var curve := Curve3D.new()
	curve.bake_interval = 4.0
	for i in range(raw_pts.size()):
		var prev_p := raw_pts[maxi(0, i - 1)]
		var next_p := raw_pts[mini(raw_pts.size() - 1, i + 1)]
		var tangent := (next_p - prev_p) * 0.28
		if i == 0 or i == raw_pts.size() - 1:
			tangent = Vector3.ZERO
		curve.add_point(raw_pts[i], -tangent, tangent)

	var baked := curve.get_baked_points()
	var out: Array[Vector3] = []
	for bp in baked:
		out.append(bp)
	return out


func _get_tangent(pts: Array[Vector3], idx: int) -> Vector3:
	if idx == 0:
		return (pts[1] - pts[0]).normalized()
	elif idx == pts.size() - 1:
		return (pts[idx] - pts[idx - 1]).normalized()
	return (pts[idx + 1] - pts[idx - 1]).normalized()


func _build_ribbon_mesh(mname: String, pts: Array[Vector3], width: float, y_elev: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	for i in range(pts.size() - 1):
		var t0 := _get_tangent(pts, i)
		var t1 := _get_tangent(pts, i + 1)
		var r0 := Vector3(t0.z, 0.0, -t0.x).normalized() * half_w
		var r1 := Vector3(t1.z, 0.0, -t1.x).normalized() * half_w
		var p0_l := pts[i] - r0 + Vector3(0.0, y_elev, 0.0)
		var p0_r := pts[i] + r0 + Vector3(0.0, y_elev, 0.0)
		var p1_l := pts[i + 1] - r1 + Vector3(0.0, y_elev, 0.0)
		var p1_r := pts[i + 1] + r1 + Vector3(0.0, y_elev, 0.0)

		st.set_normal(Vector3.UP)
		st.add_vertex(p0_l)
		st.add_vertex(p1_l)
		st.add_vertex(p1_r)

		st.set_normal(Vector3.UP)
		st.add_vertex(p0_l)
		st.add_vertex(p1_r)
		st.add_vertex(p0_r)

	var mi := MeshInstance3D.new()
	mi.name = mname
	mi.mesh = st.commit()
	return mi


func _build_wall_ribbon_mesh(mname: String, pts: Array[Vector3], width: float, height: float, y_base: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	for i in range(pts.size() - 1):
		var t0 := _get_tangent(pts, i)
		var t1 := _get_tangent(pts, i + 1)
		var r0 := Vector3(t0.z, 0.0, -t0.x).normalized() * half_w
		var r1 := Vector3(t1.z, 0.0, -t1.x).normalized() * half_w

		var b0_l := pts[i] - r0 + Vector3(0.0, y_base, 0.0)
		var b0_r := pts[i] + r0 + Vector3(0.0, y_base, 0.0)
		var b1_l := pts[i + 1] - r1 + Vector3(0.0, y_base, 0.0)
		var b1_r := pts[i + 1] + r1 + Vector3(0.0, y_base, 0.0)

		var u0_l := b0_l + Vector3(0.0, height, 0.0)
		var u0_r := b0_r + Vector3(0.0, height, 0.0)
		var u1_l := b1_l + Vector3(0.0, height, 0.0)
		var u1_r := b1_r + Vector3(0.0, height, 0.0)

		# 顶面
		st.set_normal(Vector3.UP)
		st.add_vertex(u0_l); st.add_vertex(u1_l); st.add_vertex(u1_r)
		st.add_vertex(u0_l); st.add_vertex(u1_r); st.add_vertex(u0_r)
		# 左侧面
		st.add_vertex(b0_l); st.add_vertex(b1_l); st.add_vertex(u1_l)
		st.add_vertex(b0_l); st.add_vertex(u1_l); st.add_vertex(u0_l)
		# 右侧面
		st.add_vertex(b0_r); st.add_vertex(u1_r); st.add_vertex(b1_r)
		st.add_vertex(b0_r); st.add_vertex(u0_r); st.add_vertex(u1_r)

	var mi := MeshInstance3D.new()
	mi.name = mname
	mi.mesh = st.commit()
	return mi


func _build_qiaodong_plaza(plaza_def: Dictionary) -> void:
	var raw_pts: Array = plaza_def.get("points", [])
	if raw_pts.size() < 3:
		return
	var p0 := Vector3(float(raw_pts[0].get("x", 0.0)), 0.08, float(raw_pts[0].get("z", 0.0)))
	var p1 := Vector3(float(raw_pts[1].get("x", 0.0)), 0.08, float(raw_pts[1].get("z", 0.0)))
	var p2 := Vector3(float(raw_pts[2].get("x", 0.0)), 0.08, float(raw_pts[2].get("z", 0.0)))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "QiaodongTriangularPlaza"
	plaza_mi.mesh = st.commit()
	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.24, 0.50, 0.25)
	grass_mat.roughness = 0.88
	plaza_mi.material_override = grass_mat
	roads_root.add_child(plaza_mi)

	# 广场中心景观树
	var center := (p0 + p1 + p2) / 3.0
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.22; tm.bottom_radius = 0.30; tm.height = 3.2
	trunk.mesh = tm
	trunk.position = center + Vector3(0.0, 1.6, 0.0)
	var tmat := StandardMaterial3D.new(); tmat.albedo_color = Color(0.36, 0.25, 0.16)
	trunk.material_override = tmat
	roads_root.add_child(trunk)

	var crown := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 2.4; cm.height = 3.8
	crown.mesh = cm
	crown.position = center + Vector3(0.0, 3.8, 0.0)
	var cmat := StandardMaterial3D.new(); cmat.albedo_color = Color(0.20, 0.48, 0.22)
	crown.material_override = cmat
	roads_root.add_child(crown)


## 沿桥东多岔路口与 236 省道两侧放置全新模块化沿街建筑地块（共享楼壳 + 双年代换底商招牌，绝不遮挡新路网）
func _build_qiaodong_starter_street_blocks() -> void:
	var shops := [
		{"pos": Vector3(56.4, 0.0, 54.9), "yaw": -49.7, "size": Vector3(11.0, 8.2, 6.0), "roof": Color(0.68, 0.28, 0.24), "s08": "张塝副食百货 · 2008", "c08": Color(0.86, 0.24, 0.20), "s26": "蜜雪冰城 · 张塝镇店", "c26": Color(0.94, 0.22, 0.24)},
		{"pos": Vector3(72.4, 0.0, 73.9), "yaw": -49.7, "size": Vector3(11.0, 8.5, 6.0), "roof": Color(0.28, 0.42, 0.62), "s08": "天天网吧 · 2元/小时", "c08": Color(0.22, 0.48, 0.82), "s26": "百事有购物中心", "c26": Color(0.24, 0.45, 0.78)},
		{"pos": Vector3(39.6, 0.0, 69.1), "yaw": 130.3, "size": Vector3(11.0, 7.8, 6.0), "roof": Color(0.58, 0.34, 0.26), "s08": "老王五金家电维修", "c08": Color(0.75, 0.42, 0.18), "s26": "沙县小吃 · 中国邮政", "c26": Color(0.18, 0.56, 0.34)},
		{"pos": Vector3(55.6, 0.0, 88.1), "yaw": 130.3, "size": Vector3(11.0, 8.2, 6.0), "roof": Color(0.32, 0.48, 0.58), "s08": "春风理发店 · 农资站", "c08": Color(0.72, 0.32, 0.44), "s26": "华阳土菜 · 农业银行", "c26": Color(0.18, 0.52, 0.46)},
	]
	for i in range(shops.size()):
		var sd: Dictionary = shops[i]
		var sz: Vector3 = sd["size"]
		var block := Node3D.new()
		block.name = "QiaodongBlock_%d" % i
		block.position = sd["pos"]
		block.rotation.y = deg_to_rad(float(sd["yaw"]))
		roads_root.add_child(block)

		# 共享楼壳（2008 & 2026 不变的主体与碰撞）
		var sb := StaticBody3D.new()
		sb.collision_layer = 1; sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new(); bs.size = sz
		cs.shape = bs; cs.position = Vector3(0.0, sz.y * 0.5, 0.0)
		sb.add_child(cs)
		block.add_child(sb)

		var wall := MeshInstance3D.new()
		var wm := BoxMesh.new(); wm.size = sz
		wall.mesh = wm; wall.position = Vector3(0.0, sz.y * 0.5, 0.0)
		var wmat := StandardMaterial3D.new()
		wmat.albedo_color = Color(0.84, 0.81, 0.76); wmat.roughness = 0.86
		wall.material_override = wmat
		block.add_child(wall)

		var roof := MeshInstance3D.new()
		var rm := BoxMesh.new(); rm.size = Vector3(sz.x + 0.4, 0.55, sz.z + 0.4)
		roof.mesh = rm; roof.position = Vector3(0.0, sz.y + 0.25, 0.0)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = sd["roof"]; rmat.roughness = 0.78
		roof.material_override = rmat
		block.add_child(roof)

		# 2008 底商招牌（复古喷绘布质感）
		var front08 := _make_storefront_addon(sz, sd["s08"], sd["c08"], false)
		block.add_child(front08)
		_era_blocks_2008.append(front08)

		# 2026 底商招牌（自发光亚克力灯箱）
		var front26 := _make_storefront_addon(sz, sd["s26"], sd["c26"], true)
		block.add_child(front26)
		_era_blocks_2026.append(front26)


func _make_storefront_addon(sz: Vector3, sign_text: String, accent: Color, lit: bool) -> Node3D:
	var root := Node3D.new()
	var z_face := sz.z * 0.5 + 0.08
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(sz.x * 0.90, 1.05, 0.14)
	board.mesh = bm; board.position = Vector3(0.0, 3.65, z_face)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = accent; bmat.roughness = 0.45 if lit else 0.82
	if lit:
		bmat.emission_enabled = true
		bmat.emission = accent
		bmat.emission_energy_multiplier = 0.55
	board.material_override = bmat
	root.add_child(board)

	var lbl := Label3D.new()
	lbl.text = sign_text
	lbl.position = Vector3(0.0, 3.65, z_face + 0.10)
	lbl.font_size = 54
	lbl.pixel_size = 0.011
	lbl.outline_size = 10
	lbl.modulate = Color(1.0, 0.98, 0.90)
	root.add_child(lbl)

	var awning := MeshInstance3D.new()
	var am := BoxMesh.new(); am.size = Vector3(sz.x * 0.88, 0.16, 1.35)
	awning.mesh = am; awning.position = Vector3(0.0, 2.95, z_face + 0.65)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = accent.darkened(0.25); amat.roughness = 0.78
	awning.material_override = amat
	root.add_child(awning)
	return root


func _build_river_strip(river_def: Dictionary) -> void:
	if river_def.is_empty():
		return
	var p1 := Vector3(float(river_def.get("from", {}).get("x", 0.0)), 0.0, float(river_def.get("from", {}).get("z", 0.0)))
	var p2 := Vector3(float(river_def.get("to", {}).get("x", 0.0)), 0.0, float(river_def.get("to", {}).get("z", 0.0)))
	var diff := p2 - p1
	var length := diff.length()
	if length < 1.0:
		return
	var water := MeshInstance3D.new()
	water.name = "QishuiRiverPreview"
	var wbox := BoxMesh.new()
	wbox.size = Vector3(float(river_def.get("width", 52.0)), 0.02, length)
	water.mesh = wbox
	water.position = (p1 + p2) * 0.5 + Vector3(0.0, -0.015, 0.0)
	water.rotation.y = atan2(diff.x, diff.z)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.18, 0.54, 0.58, 0.94)
	wmat.roughness = 0.16
	water.material_override = wmat
	roads_root.add_child(water)

	# 河道内浅滩沙洲（对齐卫星图与概念图中的黄沙洲）
	var sand_mat := StandardMaterial3D.new()
	sand_mat.albedo_color = Color(0.76, 0.68, 0.48)
	sand_mat.roughness = 0.95
	for sb_pos in [Vector3(12.0, -0.002, -55.0), Vector3(-48.0, -0.002, 46.0)]:
		var sb := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 9.0; sm.bottom_radius = 12.0; sm.height = 0.08
		sb.mesh = sm
		sb.scale = Vector3(0.8, 1.0, 2.8)
		sb.rotation.y = water.rotation.y
		sb.position = sb_pos
		sb.material_override = sand_mat
		roads_root.add_child(sb)


func _build_reserved_gates(gates: Array) -> void:
	for g_def in gates:
		if not (g_def is Dictionary):
			continue
		var gd := g_def as Dictionary
		var pos_d: Dictionary = gd.get("position", {})
		var gate_root := Node3D.new()
		gate_root.name = str(gd.get("id", "Gate"))
		gate_root.position = Vector3(float(pos_d.get("x", 0.0)), float(pos_d.get("y", 0.0)), float(pos_d.get("z", 0.0)))
		gate_root.rotation.y = deg_to_rad(float(gd.get("rotation_y", 0.0)))

		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = Vector3(8.4, 2.2, 0.8)
		cs.shape = box_shape
		cs.position = Vector3(0.0, 1.1, 0.0)
		sb.add_child(cs)
		gate_root.add_child(sb)

		var bar := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(7.6, 0.95, 0.28)
		bar.mesh = bmesh
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.84, 0.56, 0.14)
		bmat.roughness = 0.72
		bar.material_override = bmat
		bar.position = Vector3(0.0, 0.65, 0.0)
		gate_root.add_child(bar)

		var lbl := Label3D.new()
		lbl.text = str(gd.get("label", "前方建设中"))
		lbl.position = Vector3(0.0, 1.85, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 40
		lbl.pixel_size = 0.011
		lbl.outline_size = 10
		lbl.modulate = Color(1.0, 0.90, 0.52, 1.0)
		gate_root.add_child(lbl)
		roads_root.add_child(gate_root)


func _apply_initial_player_placement() -> void:
	if player == null:
		return
	if not SceneManager.pending_fast_travel_id.is_empty():
		var lid := SceneManager.pending_fast_travel_id
		SceneManager.pending_fast_travel_id = ""
		var lm := SceneManager.get_fast_travel_target(lid)
		if not lm.is_empty():
			var pd: Dictionary = lm.get("position", {})
			player.global_position = Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.02)), float(pd.get("z", 90.0)))
			player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))
			return

	var spawn := SceneManager.consume_pending_spawn("zhangbang_town")
	if not spawn.is_empty():
		player.global_position = Vector3(float(spawn.get("x", 0.0)), float(spawn.get("y", 0.02)), float(spawn.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(spawn.get("rotation_y", 0.0)))
		return

	if not GameState.town_player_pos.is_empty():
		var tp := GameState.town_player_pos
		player.global_position = Vector3(float(tp.get("x", 0.0)), maxf(0.02, float(tp.get("y", 0.02))), float(tp.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(tp.get("rotation_y", 0.0)))
		return

	# 默认出生在田六村村口
	var tianliu_lm := SceneManager.get_fast_travel_target("tianliu_village")
	if not tianliu_lm.is_empty():
		var pd: Dictionary = tianliu_lm.get("position", {})
		player.global_position = Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.02)), float(pd.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))


func _process(delta: float) -> void:
	_cull_timer += delta
	if _cull_timer >= 0.25:
		_cull_timer = 0.0
		_update_district_and_culling(false)

	_pos_save_timer += delta
	if _pos_save_timer >= 2.0 and player != null:
		_pos_save_timer = 0.0
		GameState.set_town_player_pos(player.global_position, player.rotation.y)


func _update_district_and_culling(force: bool) -> void:
	if player == null or _chunk_order.is_empty():
		return
	var ppos := player.global_position
	var best_chunk: TownChunk = null
	var best_dist := INF
	for chunk in _chunk_order:
		var center := chunk.get_bounds_center_world()
		var dist := Vector2(ppos.x - center.x, ppos.z - center.z).length()
		chunk.set_detail_active(dist <= detail_cull_radius)
		if dist < best_dist:
			best_dist = dist
			best_chunk = chunk

	if best_chunk != null and (force or best_chunk.chunk_id != current_district_id):
		var prev_district := current_district_id
		current_district_id = best_chunk.chunk_id
		if hud != null and hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", current_district_id, EraController.current_era)
		if not GameState.is_landmark_unlocked(current_district_id):
			GameState.unlock_landmark(current_district_id)
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "✦ 已解锁地标：%s（按 M 可快速传送）" % best_chunk.district_name, 2.8)
		# 若集齐 10 件老物件后走回田六村，兼容触发原版归乡结局
		if current_district_id == "tianliu_village" and prev_district != "tianliu_village":
			if GameState.triggered_objects.size() >= GameState.ALL_OBJECTS.size() and not GameState.ending_triggered:
				GameState.ending_triggered = true
				GameState.save_game()
				GameState.ending_condition_met.emit()


func toggle_era(era: String) -> void:
	if sun_2008 != null:
		sun_2008.visible = (era == "2008")
	if sun_2026 != null:
		sun_2026.visible = (era == "2026")
	if world_env != null:
		world_env.environment = _env_2008 if era == "2008" else _env_2026
	for i in range(_road_meshes.size()):
		_road_meshes[i].material_override = _road_mats_2008[i] if era == "2008" else _road_mats_2026[i]
	for lm in _road_lines_2026:
		lm.visible = (era == "2026")
	for b08 in _era_blocks_2008:
		b08.visible = (era == "2008")
	for b26 in _era_blocks_2026:
		b26.visible = (era == "2026")
	for chunk in _chunk_order:
		chunk.toggle_era(era)
	if hud != null and hud.has_method("set_location_and_era"):
		hud.call("set_location_and_era", current_district_id, era)


func teleport_to_landmark(landmark_id: String) -> bool:
	if _is_fast_traveling or EraController.is_transitioning or NarrationSystem.is_playing:
		return false
	if DialogueManager != null and DialogueManager.is_active:
		return false
	if not GameState.is_landmark_unlocked(landmark_id):
		return false
	var target := SceneManager.get_fast_travel_target(landmark_id)
	if target.is_empty():
		return false

	# 若正在驾驶载具，先安全下车再传送
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v.get("is_occupied") == true and v.has_method("dismount_driver"):
			v.call("dismount_driver")

	_teleport_async(target)
	return true


func _spawn_town_vehicles() -> void:
	var specs := [
		{
			"id": "car_driving_school",
			"name": "东升教练车",
			"type": "car",
			"model": "res://assets/models/vehicles/veh_driving_school_car_2026.glb",
			"pos": Vector3(-43.5, 0.02, -198.0),
			"rot_y": 180.0,
			"yaw_offset": 180.0,
			"max_speed": 19.0,
			"turn_speed": 62.0,
			"box": Vector3(1.75, 1.42, 4.30),
			"cam_dist": 6.2,
			"cam_h": 2.4,
			"seat_offset": Vector3(0.0, 0.45, 0.10),
		},
		{
			"id": "moto_village",
			"name": "125 跨骑摩托",
			"type": "moto",
			"model": "res://assets/models/vehicles/veh_motorcycle_2008.glb",
			"pos": Vector3(-43.5, 0.02, -191.0),
			"rot_y": 180.0,
			"yaw_offset": 90.0,
			"max_speed": 15.5,
			"turn_speed": 78.0,
			"box": Vector3(0.84, 1.25, 2.05),
			"cam_dist": 4.2,
			"cam_h": 1.9,
			"seat_offset": Vector3(0.0, 0.46, 0.18),
		},
		{
			"id": "bike_qiaodong",
			"name": "二八大杠自行车",
			"type": "bike",
			"model": "res://assets/models/vehicles/veh_bicycle_2008.glb",
			"pos": Vector3(20.5, 0.05, 48.0),
			"rot_y": -145.0,
			"yaw_offset": 90.0,
			"max_speed": 9.5,
			"turn_speed": 84.0,
			"box": Vector3(0.55, 1.05, 1.75),
			"cam_dist": 3.6,
			"cam_h": 1.7,
			"seat_offset": Vector3(0.0, 0.48, 0.14),
		},
	]
	for sp in specs:
		var veh := TownVehicleScript.new()
		veh.name = "Vehicle_" + str(sp["id"])
		veh.vehicle_id = str(sp["id"])
		veh.vehicle_name = str(sp["name"])
		veh.vehicle_type = str(sp["type"])
		veh.model_path = str(sp["model"])
		veh.model_yaw_offset_deg = float(sp["yaw_offset"])
		veh.max_forward_speed = float(sp["max_speed"])
		veh.turn_speed_deg = float(sp["turn_speed"])
		veh.collider_size = sp["box"]
		veh.cam_distance_3p = float(sp["cam_dist"])
		veh.cam_height_3p = float(sp["cam_h"])
		veh.seat_offset = sp["seat_offset"]
		veh.position = sp["pos"]
		veh.rotation.y = deg_to_rad(float(sp["rot_y"]))
		roads_root.add_child(veh)


func summon_nearest_vehicle() -> void:
	if player == null:
		return
	var target_veh: Node3D = null
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v is Node3D and str(v.get("vehicle_type")) == "car":
			target_veh = v as Node3D
			break
	if target_veh == null:
		return
	if target_veh.get("is_occupied") == true and target_veh.has_method("dismount_driver"):
		target_veh.call("dismount_driver")
	var right_dir := player.global_transform.basis.x
	right_dir.y = 0.0
	var dest := player.global_position + right_dir.normalized() * 3.5
	dest.y = 0.05
	target_veh.global_position = dest
	target_veh.rotation.y = player.rotation.y
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "🚗 已将「%s」召唤到身旁，按 E 即可上车驾驶" % str(target_veh.get("vehicle_name")), 2.5)


func set_waypoint_beacon(world_pos: Vector3) -> void:
	clear_waypoint_beacon()
	_waypoint_beacon = MeshInstance3D.new()
	_waypoint_beacon.name = "WaypointSkyBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.85
	cyl.height = 65.0
	_waypoint_beacon.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.18, 0.90, 1.0, 0.32)
	mat.emission_enabled = true
	mat.emission = Color(0.22, 0.92, 1.0)
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_waypoint_beacon.material_override = mat
	_waypoint_beacon.position = Vector3(world_pos.x, 32.5, world_pos.z)
	roads_root.add_child(_waypoint_beacon)


func clear_waypoint_beacon() -> void:
	if _waypoint_beacon != null and is_instance_valid(_waypoint_beacon):
		_waypoint_beacon.queue_free()
	_waypoint_beacon = null


func _teleport_async(target: Dictionary) -> void:
	_is_fast_traveling = true
	if player != null:
		player.set("input_locked", true)

	if transition_overlay != null:
		var tw := transition_overlay.create_tween()
		tw.tween_property(transition_overlay, "color:a", 1.0, 0.25)
		await tw.finished

	var pd: Dictionary = target.get("position", {})
	if player != null:
		player.global_position = Vector3(float(pd.get("x", 0.0)), maxf(0.02, float(pd.get("y", 0.02))), float(pd.get("z", 0.0)))
		player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))
		GameState.set_town_player_pos(player.global_position, player.rotation.y)
		GameState.save_game()

	_update_district_and_culling(true)
	await get_tree().physics_frame

	if transition_overlay != null:
		var tw2 := transition_overlay.create_tween()
		tw2.tween_property(transition_overlay, "color:a", 0.0, 0.35)
		await tw2.finished

	if player != null:
		player.set("input_locked", false)
	_is_fast_traveling = false
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已抵达：%s" % str(target.get("name", "")), 2.0)


func resolve_landmark_world_pos(landmark_id: String, local_pos: Vector3) -> Vector3:
	if _chunks.has(landmark_id):
		return (_chunks[landmark_id] as TownChunk).to_global(local_pos)
	return local_pos


func get_chunk(chunk_id: String) -> TownChunk:
	return _chunks.get(chunk_id, null) as TownChunk


func _unhandled_input(event: InputEvent) -> void:
	if DialogueManager != null and DialogueManager.is_active:
		return
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return
	var trigger_era := false
	if event.is_action_pressed("debug_switch_era"):
		trigger_era = true
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T or event.physical_keycode == KEY_T:
			trigger_era = true
	if trigger_era:
		var target_era := "2026" if EraController.current_era == "2008" else "2008"
		EraController.travel_to(target_era)


func _on_era_changed(new_era: String) -> void:
	toggle_era(new_era)


func _sync_post_process_visibility() -> void:
	var pp := get_node_or_null("PostProcessLayer")
	if pp != null:
		pp.visible = GameState.retro_filter_enabled
		if pp is CanvasLayer:
			(pp as CanvasLayer).layer = 1


func _play_intro_deferred() -> void:
	await get_tree().create_timer(1.0).timeout
	if is_inside_tree() and not NarrationSystem.is_playing and not EraController.is_transitioning:
		NarrationSystem.play("intro_tianliu_2008")
