## 张塝镇 Phase 2 场景设计升维管理器（TownSceneryOverhaul）
##
## 非破坏式叠加层（零改动源 GLB 碰撞与任务坐标，Intel Iris Xe 友好低 Draw Call）：
##   1) 为桥东 1F 橱窗（SM_QD_Shell_ShopGlass）挂载 Interior Mapping 视差室内映射 Shader（夜间自动亮暖灯）
##   2) 为远景稻田（SM_Tianliu_PaddyWater / SM_WestBank_Paddies）去反光玻璃板，升级哑光多色熟度稻田 Shader
##   3) 为桥东连排楼背面搭建「红砖院墙 + 铁皮杂物棚 + 菜地 + 后巷」过渡带，消灭“绿桌布摆积木”
##   4) 打造「屠夫铁牛」桥东旧肉铺后巷情境（砖墙 + 锈雨棚 + 暗红挂灯 + 砧板氛围）
##   5) 补齐张塝大桥桥头八字护坡翼墙、防洪块石与芦苇丛，软化河东运动场围网边界
##   6) 新增 3 座鄂东天际线视觉地标（老红砖水塔 / 电信信号铁塔 / 小学屋顶钟楼）
##   7) 桥东夜市上空拉设 2026 暖灯串与 2008 怀旧横幅（“天空框架”强化镜头纵深）
class_name TownSceneryOverhaul
extends Node3D

const INTERIOR_SHADER := preload("res://assets/shaders/interior_shop_window.gdshader")
const DISTANT_PADDY_SHADER := preload("res://assets/shaders/distant_paddy_matte.gdshader")

var _shop_glass_mat: ShaderMaterial = null
var _tower_beacon_mat: StandardMaterial3D = null
var _era_2008_nodes: Array[Node3D] = []
var _era_2026_nodes: Array[Node3D] = []
var _blink_time: float = 0.0
var _current_era: String = "2026"
var _is_night: bool = false


func build_all(world_root: Node3D) -> void:
	_upgrade_shop_windows_interior_mapping(world_root)
	_upgrade_distant_paddies_matte(world_root)
	_build_qiaodong_backyard_transitions()
	_build_butcher_alley_setpiece()
	_build_bridge_wingwalls_and_reeds()
	_build_sports_track_dressing()
	_build_hubei_skyline_landmarks()
	_build_overhead_sky_frames()
	apply_era(_current_era)
	update_night_state(false)


func apply_era(era: String) -> void:
	_current_era = era
	for n in _era_2008_nodes:
		if is_instance_valid(n):
			n.visible = (era == "2008")
	for n in _era_2026_nodes:
		if is_instance_valid(n):
			n.visible = (era == "2026")


func update_night_state(night_on: bool) -> void:
	_is_night = night_on
	if _shop_glass_mat != null:
		_shop_glass_mat.set_shader_parameter("night_factor", 1.0 if night_on else 0.0)


func _process(delta: float) -> void:
	_blink_time += delta
	if _tower_beacon_mat != null:
		var pulse := 1.0 if (fmod(_blink_time, 1.8) < 0.42) else 0.08
		_tower_beacon_mat.emission_energy_multiplier = (3.4 if _is_night else 1.2) * pulse


# ==============================================================================
# 1. 桥东 1F 橱窗 Interior Mapping 视差映射（零新增多边形！）
# ==============================================================================
func _upgrade_shop_windows_interior_mapping(world_root: Node3D) -> void:
	var hub := world_root.find_child("Env_QiaodongHub1to1", true, false)
	if hub == null:
		return
	var glass_mi := hub.find_child("SM_QD_Shell_ShopGlass", true, false) as MeshInstance3D
	if glass_mi == null:
		return
	_shop_glass_mat = ShaderMaterial.new()
	_shop_glass_mat.shader = INTERIOR_SHADER
	_shop_glass_mat.set_shader_parameter("night_factor", 1.0 if _is_night else 0.0)
	glass_mi.material_override = _shop_glass_mat


# ==============================================================================
# 2. 远景稻田去“反光玻璃板” + 压低大棚刺眼纯白
# ==============================================================================
func _upgrade_distant_paddies_matte(world_root: Node3D) -> void:
	var valley := world_root.find_child("Env_ZhangbangRiverValley", true, false)
	if valley == null:
		return
	var paddy_mat := ShaderMaterial.new()
	paddy_mat.shader = DISTANT_PADDY_SHADER

	for mname in ["SM_Tianliu_PaddyWater", "SM_WestBank_Paddies"]:
		var mi := valley.find_child(mname, true, false) as MeshInstance3D
		if mi != null:
			mi.material_override = paddy_mat

	var gh_mi := valley.find_child("SM_WestBank_Greenhouses", true, false) as MeshInstance3D
	if gh_mi != null:
		var gh_mat := StandardMaterial3D.new()
		gh_mat.albedo_color = Color(0.76, 0.78, 0.74)
		gh_mat.roughness = 0.82
		gh_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		gh_mat.metallic = 0.0
		gh_mi.material_override = gh_mat


# ==============================================================================
# 3. 桥东楼群背后过渡带（红砖院墙 + 菜地 + 铁皮杂物棚，合并 SurfaceTool 降 Draw Call）
# ==============================================================================
func _build_qiaodong_backyard_transitions() -> void:
	var root := Node3D.new()
	root.name = "QiaodongBackyardTransitions"
	add_child(root)

	var brick_mat := _mat_pbr(Color(0.54, 0.30, 0.24), "res://assets/textures/hubei_pbr/tex_old_brick_plaster.png", 0.90)
	var shed_mat := _mat(Color(0.32, 0.37, 0.42), 0.62, 0.45)
	var soil_mat := _mat(Color(0.24, 0.19, 0.14), 0.96, 0.0)
	var veg_mat := _mat(Color(0.20, 0.36, 0.16), 0.90, 0.0)

	# 沿桥东主街后背布置低矮院墙、铁皮棚与菜圃
	var wall_specs := [
		# [center_pos, size, yaw_deg] — 紧贴桥东街区背墙收边，避免遮挡东侧屠夫后巷入口
		[Vector3(16.0, 0.9, 78.0), Vector3(16.0, 1.8, 0.36), 12.0],
		[Vector3(82.0, 0.9, 14.0), Vector3(16.0, 1.8, 0.36), -8.0],
	]
	var brick_st := SurfaceTool.new()
	brick_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ws in wall_specs:
		var a: Array = ws
		_append_box(brick_st, a[0] as Vector3, a[1] as Vector3, deg_to_rad(float(a[2])))
	_commit_mesh(root, "BackyardBrickWalls", brick_st, brick_mat, true)

	var shed_st := SurfaceTool.new()
	shed_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shed_specs := [
		# 移出古戏台青石广场范围（OperaPlazaPad X∈[96,124], Z∈[51,85]），退至桥东后巷背街区
		[Vector3(74.0, 1.25, 62.0), Vector3(4.8, 2.5, 3.2), -24.0],
		[Vector3(14.5, 1.25, 83.0), Vector3(4.6, 2.5, 3.0), 12.0],
	]
	for ss in shed_specs:
		var sa: Array = ss
		_append_box(shed_st, sa[0] as Vector3, sa[1] as Vector3, deg_to_rad(float(sa[2])))
	_commit_mesh(root, "BackyardIronSheds", shed_st, shed_mat, true)

	var soil_st := SurfaceTool.new()
	soil_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var veg_st := SurfaceTool.new()
	veg_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 清理曾占压古戏台青石广场的菜地 (102, 72) 与南缘压边菜地 (118, 86)，保留街区后背农田菜圃
	var garden_centers := [
		Vector3(136.0, 0.06, 86.0),
		Vector3(22.0, 0.06, 84.0),
		Vector3(-18.0, 0.06, 58.0),
	]
	for gc in garden_centers:
		_append_box(soil_st, gc, Vector3(6.8, 0.14, 4.4), 0.25)
		for row in [-1.2, 0.0, 1.2]:
			_append_box(veg_st, gc + Vector3(0.0, 0.22, float(row)), Vector3(5.6, 0.26, 0.55), 0.25)
	_commit_mesh(root, "BackyardVeggieBeds", soil_st, soil_mat, false)
	_commit_mesh(root, "BackyardVeggieRows", veg_st, veg_mat, false)


# ==============================================================================
# 4. 「屠夫铁牛」桥东旧肉铺后巷情境（64, 0.05, 58）
# ==============================================================================
func _build_butcher_alley_setpiece() -> void:
	var root := Node3D.new()
	root.name = "ButcherAlleySetpiece"
	# 向西退让至 X=82，彻底离开古戏台青石广场西边界（X=95.7）近 9m，不再侵入戏台广场西北角
	root.position = Vector3(82.0, 0.0, 58.0)
	add_child(root)

	var wall_mat := _mat_pbr(Color(0.38, 0.26, 0.24), "res://assets/textures/hubei_pbr/tex_old_brick_plaster.png", 0.92)
	var roof_mat := _mat(Color(0.28, 0.17, 0.15), 0.72, 0.35)
	var floor_mat := _mat(Color(0.20, 0.18, 0.17), 0.42, 0.0) # 潮湿水渍水泥地
	var wood_mat := _mat(Color(0.34, 0.22, 0.14), 0.85, 0.0)

	var brick_st := SurfaceTool.new()
	brick_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_box(brick_st, Vector3(-4.2, 1.7, 0.0), Vector3(0.45, 3.4, 7.6), 0.0)
	_append_box(brick_st, Vector3(4.2, 1.7, 0.0), Vector3(0.45, 3.4, 7.6), 0.0)
	_append_box(brick_st, Vector3(0.0, 1.85, -3.8), Vector3(8.8, 3.7, 0.45), 0.0)
	_commit_mesh(root, "AlleyWalls", brick_st, wall_mat, true)

	var awning_mi := _single_box(root, "RustAwning", Vector3(8.9, 0.14, 4.4), Vector3(0.0, 3.35, -1.7), roof_mat)
	awning_mi.rotation_degrees.x = 9.0
	_single_box(root, "DampAlleyFloor", Vector3(8.2, 0.06, 7.6), Vector3(0.0, 0.02, 0.0), floor_mat)
	# 旧肉铺厚木案板与桩墩
	_single_box(root, "ChoppingBlockBase", Vector3(1.8, 0.82, 0.82), Vector3(-2.1, 0.41, -2.5), wood_mat)

	# 悬垂暗红灯泡（低开销发光球，不额外加实时 OmniLight 保 60 FPS）
	var bulb_mi := MeshInstance3D.new()
	bulb_mi.name = "ButcherRedBulb"
	var sp := SphereMesh.new()
	sp.radius = 0.16
	sp.height = 0.32
	bulb_mi.mesh = sp
	bulb_mi.position = Vector3(0.0, 2.75, -1.5)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.95, 0.18, 0.14)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.16, 0.10)
	bmat.emission_energy_multiplier = 3.2
	bulb_mi.material_override = bmat
	root.add_child(bulb_mi)


# ==============================================================================
# 5. 张塝大桥桥头八字护坡翼墙、防洪块石与芦苇丛
# ==============================================================================
func _build_bridge_wingwalls_and_reeds() -> void:
	var root := Node3D.new()
	root.name = "BridgeWingwallsAndReeds"
	add_child(root)

	var conc_mat := _mat(Color(0.56, 0.55, 0.52), 0.90, 0.0)
	var rock_mat := _mat(Color(0.30, 0.29, 0.27), 0.94, 0.0)
	var reed_mat := _mat(Color(0.38, 0.42, 0.20), 0.88, 0.0)
	reed_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var wall_st := SurfaceTool.new()
	wall_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rock_st := SurfaceTool.new()
	rock_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var reed_st := SurfaceTool.new()
	reed_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 西桥头与东桥头八字护坡挡墙
	var wing_specs := [
		[Vector3(-53.5, -0.7, -51.0), Vector3(6.8, 2.6, 0.75), -0.35],
		[Vector3(-42.5, -0.7, -59.5), Vector3(6.8, 2.6, 0.75), 0.52],
		[Vector3(10.5, -0.6, 29.0), Vector3(6.2, 2.4, 0.75), 0.52],
		[Vector3(21.5, -0.6, 22.0), Vector3(6.2, 2.4, 0.75), -0.35],
	]
	for ws in wing_specs:
		var a: Array = ws
		_append_box(wall_st, a[0] as Vector3, a[1] as Vector3, float(a[2]))
	_commit_mesh(root, "BridgeWingwalls", wall_st, conc_mat, true)

	# 沿河护坡防洪块石 + 摇曳芦苇簇
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080818
	var reed_anchors: Array[Vector3] = [
		Vector3(-54.0, -1.8, -42.0), Vector3(-56.0, -1.6, -34.0), Vector3(-51.0, -1.9, -46.0),
		Vector3(-39.0, -1.8, -62.0), Vector3(-34.0, -1.7, -68.0),
		Vector3(6.0, -1.8, 34.0), Vector3(2.0, -1.7, 40.0), Vector3(24.0, -1.8, 16.0),
	]
	for ra in reed_anchors:
		_append_box(rock_st, ra + Vector3(0.0, 0.15, 0.0), Vector3(rng.randf_range(1.4, 2.6), rng.randf_range(0.6, 1.1), rng.randf_range(1.2, 2.2)), rng.randf_range(0.0, PI))
		for k in range(7):
			var off := Vector3(rng.randf_range(-1.6, 1.6), 0.0, rng.randf_range(-1.6, 1.6))
			var h := rng.randf_range(1.4, 2.4)
			_append_box(reed_st, ra + off + Vector3(0.0, h * 0.5, 0.0), Vector3(0.08, h, 0.08), rng.randf_range(0.0, PI))
	_commit_mesh(root, "BridgeRipRapRocks", rock_st, rock_mat, false)
	_commit_mesh(root, "RiversideReeds", reed_st, reed_mat, false)


# ==============================================================================
# 6. 河东运动场围网立柱与步道衔接（消除孤立粉绿矩形）
# ==============================================================================
func _build_sports_track_dressing() -> void:
	var root := Node3D.new()
	root.name = "SportsTrackDressing"
	add_child(root)

	var post_mat := _mat(Color(0.24, 0.34, 0.28), 0.55, 0.45)
	var path_mat := _mat(Color(0.56, 0.52, 0.46), 0.94, 0.0)
	var post_st := SurfaceTool.new()
	post_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 运动场大致位于桥东东北侧 (116, 0, -48) 附近；补齐低开销围柱与连接砂石路
	var tc := Vector3(116.0, 0.0, -48.0)
	for x_off_v in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		var x_off := float(x_off_v)
		_append_box(post_st, tc + Vector3(x_off, 1.35, -13.5), Vector3(0.14, 2.7, 0.14), 0.0)
		_append_box(post_st, tc + Vector3(x_off, 1.35, 13.5), Vector3(0.14, 2.7, 0.14), 0.0)
	_commit_mesh(root, "TrackFencePosts", post_st, post_mat, false)
	_single_box(root, "TrackConnectorPath", Vector3(4.2, 0.05, 16.0), Vector3(106.0, 0.03, -28.0), path_mat)


# ==============================================================================
# 7. 3 座鄂东天际线视觉地标（Leading Lines & 远距方位识别）
# ==============================================================================
func _build_hubei_skyline_landmarks() -> void:
	var root := Node3D.new()
	root.name = "HubeiSkylineLandmarks"
	add_child(root)

	# 7.1 桥东老红砖水塔（约 21m 高）
	var tower_pos := Vector3(78.0, 0.0, 12.0)
	var brick_mat := _mat_pbr(Color(0.56, 0.28, 0.22), "res://assets/textures/hubei_pbr/tex_old_brick_plaster.png", 0.90)
	var conc_mat := _mat(Color(0.62, 0.61, 0.58), 0.88, 0.0)
	var wt := Node3D.new()
	wt.name = "Landmark_WaterTower"
	wt.position = tower_pos
	root.add_child(wt)

	var base_mi := MeshInstance3D.new()
	var base_cyl := CylinderMesh.new()
	base_cyl.top_radius = 2.0
	base_cyl.bottom_radius = 2.6
	base_cyl.height = 14.5
	base_cyl.radial_segments = 12
	base_mi.mesh = base_cyl
	base_mi.position = Vector3(0.0, 7.25, 0.0)
	base_mi.material_override = brick_mat
	wt.add_child(base_mi)

	var tank_mi := MeshInstance3D.new()
	var tank_cyl := CylinderMesh.new()
	tank_cyl.top_radius = 3.2
	tank_cyl.bottom_radius = 3.0
	tank_cyl.height = 4.6
	tank_cyl.radial_segments = 14
	tank_mi.mesh = tank_cyl
	tank_mi.position = Vector3(0.0, 16.5, 0.0)
	tank_mi.material_override = conc_mat
	wt.add_child(tank_mi)

	var cap_mi := MeshInstance3D.new()
	var cap_cone := CylinderMesh.new()
	cap_cone.top_radius = 0.2
	cap_cone.bottom_radius = 3.5
	cap_cone.height = 2.2
	cap_cone.radial_segments = 14
	cap_mi.mesh = cap_cone
	cap_mi.position = Vector3(0.0, 19.8, 0.0)
	cap_mi.material_override = brick_mat
	wt.add_child(cap_mi)

	# 7.2 张塝电信信号铁塔（约 28m 高，带夜间闪烁航标灯）
	var radio_pos := Vector3(170.0, 0.0, -24.0)
	var steel_mat := _mat(Color(0.58, 0.60, 0.62), 0.50, 0.72)
	var rt := Node3D.new()
	rt.name = "Landmark_TelecomTower"
	rt.position = radio_pos
	root.add_child(rt)
	var tr_st := SurfaceTool.new()
	tr_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lx_v in [-1.0, 1.0]:
		for lz_v in [-1.0, 1.0]:
			var lx := float(lx_v)
			var lz := float(lz_v)
			_append_box(tr_st, Vector3(lx * 1.1, 13.5, lz * 1.1), Vector3(0.24, 27.0, 0.24), 0.0)
	for h_v in [5.0, 10.0, 15.0, 20.0, 25.0]:
		var h := float(h_v)
		_append_box(tr_st, Vector3(0.0, h, 0.0), Vector3(2.4, 0.18, 2.4), 0.0)
	_commit_mesh(rt, "TowerLattice", tr_st, steel_mat, false)

	var beacon := MeshInstance3D.new()
	beacon.name = "AviationBeacon"
	var bsp := SphereMesh.new()
	bsp.radius = 0.35
	bsp.height = 0.7
	beacon.mesh = bsp
	beacon.position = Vector3(0.0, 27.6, 0.0)
	_tower_beacon_mat = StandardMaterial3D.new()
	_tower_beacon_mat.albedo_color = Color(1.0, 0.15, 0.12)
	_tower_beacon_mat.emission_enabled = true
	_tower_beacon_mat.emission = Color(1.0, 0.14, 0.10)
	_tower_beacon_mat.emission_energy_multiplier = 2.4
	beacon.material_override = _tower_beacon_mat
	rt.add_child(beacon)

	# 7.3 中心小学教学楼屋顶钟楼（约 15m 高）
	var ct := Node3D.new()
	ct.name = "Landmark_SchoolClocktower"
	ct.position = Vector3(154.0, 0.0, 180.0)
	root.add_child(ct)
	_single_box(ct, "ClockBase", Vector3(3.4, 11.5, 3.4), Vector3(0.0, 5.75, 0.0), conc_mat)
	_single_box(ct, "ClockRoof", Vector3(4.2, 1.8, 4.2), Vector3(0.0, 12.4, 0.0), brick_mat)
	var spire := _single_box(ct, "ClockSpire", Vector3(0.28, 2.8, 0.28), Vector3(0.0, 14.5, 0.0), steel_mat)
	spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ==============================================================================
# 8. 空中“天空框架”：2026 夜市暖灯串 / 2008 怀旧红横幅
# ==============================================================================
func _build_overhead_sky_frames() -> void:
	# 2026 夜市暖黄串灯（跨街吊挂）
	var lanterns_26 := Node3D.new()
	lanterns_26.name = "NightmarketLanterns2026"
	add_child(lanterns_26)
	_era_2026_nodes.append(lanterns_26)

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.95, 0.42, 0.22)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.68, 0.26)
	bulb_mat.emission_energy_multiplier = 2.6 if _is_night else 0.35
	var wire_mat := _mat(Color(0.10, 0.10, 0.11), 0.85, 0.0)
	var wire_st := SurfaceTool.new()
	wire_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var spans := [
		[Vector3(46.0, 5.1, 70.0), Vector3(58.0, 5.1, 62.0)],
		[Vector3(52.0, 5.1, 78.0), Vector3(64.0, 5.1, 70.0)],
		[Vector3(58.0, 5.1, 86.0), Vector3(70.0, 5.1, 78.0)],
	]
	var lantern_mesh := SphereMesh.new()
	lantern_mesh.radius = 0.19
	lantern_mesh.height = 0.28
	lantern_mesh.radial_segments = 10
	lantern_mesh.rings = 6
	var lantern_mm := MultiMesh.new()
	lantern_mm.transform_format = MultiMesh.TRANSFORM_3D
	lantern_mm.mesh = lantern_mesh
	lantern_mm.instance_count = spans.size() * 7
	var l_idx := 0
	for sp in spans:
		var a: Vector3 = (sp as Array)[0]
		var b: Vector3 = (sp as Array)[1]
		for s in range(8):
			var t0 := float(s) / 8.0
			var t1 := float(s + 1) / 8.0
			var p0 := a.lerp(b, t0) - Vector3(0.0, 4.0 * 0.55 * t0 * (1.0 - t0), 0.0)
			var p1 := a.lerp(b, t1) - Vector3(0.0, 4.0 * 0.55 * t1 * (1.0 - t1), 0.0)
			var mid := (p0 + p1) * 0.5
			var seg_len := p0.distance_to(p1)
			var yaw_w := atan2(p1.x - p0.x, p1.z - p0.z)
			_append_box(wire_st, mid, Vector3(0.03, 0.03, seg_len), yaw_w)
		for k in range(7):
			var t := float(k + 1) / 8.0
			var p := a.lerp(b, t) - Vector3(0.0, 4.0 * 0.55 * t * (1.0 - t), 0.0)
			lantern_mm.set_instance_transform(l_idx, Transform3D(Basis.IDENTITY, p - Vector3(0.0, 0.16, 0.0)))
			l_idx += 1
	_commit_mesh(lanterns_26, "LanternStringWires", wire_st, wire_mat, false)
	var l_mmi := MultiMeshInstance3D.new()
	l_mmi.name = "LanternStringBulbs"
	l_mmi.multimesh = lantern_mm
	l_mmi.material_override = bulb_mat
	l_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lanterns_26.add_child(l_mmi)

	# 2008 怀旧红底横幅
	var banner_08 := Node3D.new()
	banner_08.name = "WelcomeBanner2008"
	add_child(banner_08)
	_era_2008_nodes.append(banner_08)

	var red_mat := _mat(Color(0.76, 0.14, 0.12), 0.82, 0.0)
	var b_mi := _single_box(banner_08, "RedClothBanner", Vector3(9.6, 0.92, 0.08), Vector3(52.0, 5.6, 67.5), red_mat)
	b_mi.rotation_degrees.y = -36.0


# ==============================================================================
# 工具函数
# ==============================================================================
func _append_box(st: SurfaceTool, center: Vector3, size: Vector3, yaw_rad: float) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), center)
	var v: Array[Vector3] = [
		xf * Vector3(-hx, -hy, -hz), xf * Vector3(hx, -hy, -hz),
		xf * Vector3(hx, hy, -hz), xf * Vector3(-hx, hy, -hz),
		xf * Vector3(-hx, -hy, hz), xf * Vector3(hx, -hy, hz),
		xf * Vector3(hx, hy, hz), xf * Vector3(-hx, hy, hz),
	]
	var faces := [
		[0, 1, 2, 0, 2, 3],
		[5, 4, 7, 5, 7, 6],
		[4, 0, 3, 4, 3, 7],
		[1, 5, 6, 1, 6, 2],
		[3, 2, 6, 3, 6, 7],
		[4, 5, 1, 4, 1, 0],
	]
	for f_v in faces:
		var f: Array = f_v
		for idx_v in f:
			st.add_vertex(v[int(idx_v)])


func _commit_mesh(parent: Node3D, mname: String, st: SurfaceTool, mat: Material, cast_shadow: bool) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = mname
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _single_box(parent: Node3D, mname: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mname
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _mat_pbr(tint: Color, tex_path: String, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = rough
	if ResourceLoader.exists(tex_path):
		m.albedo_texture = load(tex_path) as Texture2D
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(0.32, 0.32, 0.32)
	return m
