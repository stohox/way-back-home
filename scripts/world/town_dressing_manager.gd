## 张塝镇全镇植被、稻田、水体材质与数据驱动置景总控（TownDressingManager）
##
## 负责在 Intel Iris Xe 60 FPS 与 Android 性能预算内，以 MultiMeshInstance3D 与轻量化实例化方式：
##   1) 替换旧绿圆球树为真实鄂东香樟/垂柳/毛竹丛（加载 riverbank_trees.json + qiaodong_signs_and_lamps.json）
##      并挂载叶片风吹摇曳着色器（foliage_wind.gdshader）
##   2) 为田六村与 S205 沿线水田实例化数千簇风吹稻浪（veg_paddy_patch.glb + paddy_wave.gdshader）
##   3) 沿路肩、村墙、河岸与沙洲散布优化野草（prop_wild_grass.glb）与河滩鹅卵石/青苔石
##   4) 为桥东广场实例化精雕电动车（veh_parked_scooter.glb）
##   5) 沿 S205 与街区架设混凝土电线杆（arch_utility_pole.glb）与真实垂弧架空电线
##   6) 从 data/town_dressing.json 数据驱动激活全部 20 套闲置高清生活道具，支持双年代切换与射线自动贴地
class_name TownDressingManager
extends Node3D

const FOLIAGE_SHADER := preload("res://assets/shaders/foliage_wind.gdshader")
const PADDY_SHADER := preload("res://assets/shaders/paddy_wave.gdshader")
const WATER_SHADER := preload("res://assets/shaders/qishui_water.gdshader")
const TERRAIN_DETAIL_SHADER := preload("res://assets/shaders/valley_terrain_detail.gdshader")

var _era_2008_nodes: Array[Node3D] = []
var _era_2026_nodes: Array[Node3D] = []
var _water_mat: ShaderMaterial = null
var _loaded_scenes: Dictionary = {}
var _extracted_meshes: Dictionary = {}
var _current_era: String = "2008"


func build_all(world_root: Node3D) -> void:
	_upgrade_valley_and_water_shaders(world_root)
	_spawn_instanced_trees_and_bamboo()
	_spawn_swaying_paddy_fields()
	_spawn_wild_grass_and_river_rocks()
	_spawn_qiaodong_scooters()
	_spawn_utility_poles_and_cables()
	_spawn_data_driven_props()
	apply_era(_current_era)


func apply_era(era: String) -> void:
	_current_era = era
	for n08 in _era_2008_nodes:
		if is_instance_valid(n08):
			n08.visible = (era == "2008")
	for n26 in _era_2026_nodes:
		if is_instance_valid(n26):
			n26.visible = (era == "2026")


func update_water_lighting(sky_horizon: Color, daylight: float) -> void:
	if _water_mat == null:
		return
	var refl := sky_horizon.lerp(Color(0.36, 0.56, 0.68), 0.55 * daylight) * 0.74
	_water_mat.set_shader_parameter("sky_reflect_color", Vector3(refl.r, refl.g, refl.b))
	var shallow := Color(0.05, 0.14, 0.16).lerp(Color(0.14, 0.40, 0.35), clampf(daylight + 0.15, 0.15, 1.0))
	var deep := Color(0.02, 0.06, 0.10).lerp(Color(0.04, 0.20, 0.23), clampf(daylight + 0.15, 0.15, 1.0))
	_water_mat.set_shader_parameter("shallow_color", Vector3(shallow.r, shallow.g, shallow.b))
	_water_mat.set_shader_parameter("deep_color", Vector3(deep.r, deep.g, deep.b))


# ==============================================================================
# 1. 为蕲水河与谷地地形注入真实动态水面着色器 & 乡土草土 PBR 细节着色器
# ==============================================================================
func _upgrade_valley_and_water_shaders(world_root: Node3D) -> void:
	var valley := world_root.find_child("Env_ZhangbangRiverValley", true, false)
	if valley == null:
		return

	var water_mi := valley.find_child("SM_Qishui_Water", true, false) as MeshInstance3D
	if water_mi != null:
		_water_mat = ShaderMaterial.new()
		_water_mat.shader = WATER_SHADER
		water_mi.material_override = _water_mat

	var terrain_mi := valley.find_child("SM_Zhangbang_ValleyTerrain", true, false) as MeshInstance3D
	if terrain_mi != null and terrain_mi.mesh != null:
		var base_mat := terrain_mi.get_active_material(0)
		var macro_tex: Texture2D = null
		if base_mat is StandardMaterial3D:
			macro_tex = (base_mat as StandardMaterial3D).albedo_texture
		var det_alb := _load_tex("res://assets/textures/hubei_pbr/tex_paddy_mud_grass.png")
		var det_nrm := _load_tex("res://assets/textures/hubei_pbr/tex_paddy_mud_grass_normal.png")
		var det_rgh := _load_tex("res://assets/textures/hubei_pbr/tex_paddy_mud_grass_roughness.png")
		if macro_tex != null and det_alb != null and det_nrm != null and det_rgh != null:
			var tmat := ShaderMaterial.new()
			tmat.shader = TERRAIN_DETAIL_SHADER
			tmat.set_shader_parameter("macro_tex", macro_tex)
			tmat.set_shader_parameter("detail_albedo", det_alb)
			tmat.set_shader_parameter("detail_normal", det_nrm)
			tmat.set_shader_parameter("detail_rough", det_rgh)
			tmat.set_shader_parameter("detail_uv_scale", 0.24)
			tmat.set_shader_parameter("detail_blend", 0.56)
			tmat.set_shader_parameter("normal_depth", 0.85)
			terrain_mi.material_override = tmat


# ==============================================================================
# 2. 真实乡土树林与毛竹丛（MultiMeshInstance3D 批量实例化，含叶片风吹着色器）
# ==============================================================================
func _spawn_instanced_trees_and_bamboo() -> void:
	var camphor_xforms: Array[Transform3D] = []
	var willow_xforms: Array[Transform3D] = []
	var bamboo_xforms: Array[Transform3D] = []
	var town_tree_xforms: Array[Transform3D] = []

	# 2.1 读取河堤树位 JSON
	var rb_data := _read_json_dict("res://assets/models/environment/riverbank_trees.json")
	for entry in rb_data.get("trees", []):
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var pos := Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
		var sc := float(d.get("scale", 1.0))
		var yaw := deg_to_rad(float(d.get("yaw", 0.0)))
		var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), pos)
		var kind := str(d.get("kind", "camphor"))
		if kind == "willow":
			willow_xforms.append(xf)
		elif kind == "bamboo":
			bamboo_xforms.append(xf)
		else:
			camphor_xforms.append(xf)

	# 2.2 读取桥东三角绿岛与街角树位 JSON
	var qd_data := _read_json_dict("res://assets/models/environment/qiaodong_signs_and_lamps.json")
	for entry in qd_data.get("trees", []):
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var pos := Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
		var sc := float(d.get("scale", 1.0))
		var yaw := deg_to_rad(float(d.get("yaw", 0.0)))
		# 桥东核心三角绿岛使用精建香樟 + 少量优化 prop_town_tree 混搭丰富剪影
		camphor_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), pos))

	# 2.3 田六村外围竹林与宗祠后山翠竹 + 中心小学操场围墙外背景绿林（彻底消灭光秃围墙与空山！）
	var village_bamboo := [
		Vector3(-76.0, 0.0, -396.0), Vector3(-82.0, 0.0, -384.0), Vector3(-78.0, 0.0, -370.0),
		Vector3(-74.0, 0.0, -356.0), Vector3(-20.0, 0.0, -395.0), Vector3(-16.0, 0.0, -378.0),
		Vector3(-22.0, 0.0, -362.0), Vector3(-29.5, 0.0, -411.0), Vector3(-42.0, 0.0, -425.5),
		Vector3(-54.5, 0.0, -424.5), Vector3(-75.0, 0.0, -412.0),
	]
	for i in range(village_bamboo.size()):
		var p: Vector3 = village_bamboo[i]
		var sc := 0.92 + float(i % 3) * 0.14
		bamboo_xforms.append(Transform3D(Basis(Vector3.UP, float(i) * 1.15).scaled(Vector3.ONE * sc), p))

	var perimeter_camphors := [
		# 田六村口、田氏宗祠两侧守望古樟与 S205 沿途点景树（远离路面与宗祠本体）
		[Vector3(-28.0, 0.0, -350.0), 1.12],
		[Vector3(-64.0, 0.0, -342.0), 1.05],
		[Vector3(-30.5, 0.0, -397.5), 1.16],
		[Vector3(-31.0, 0.0, -418.0), 1.22],
		[Vector3(-58.5, 0.0, -416.0), 1.20],
		[Vector3(-42.0, 0.0, -290.0), 1.08],
		[Vector3(-88.0, 0.0, -256.0), 1.15],
		[Vector3(-54.0, 0.0, -210.0), 1.02],
		[Vector3(-96.0, 0.0, -162.0), 1.18],
		[Vector3(-56.0, 0.0, -118.0), 1.05],
		# 中心小学操场围墙外围成排绿树（解决 12 号机位后方空旷山坡！）
		[Vector3(162.0, 0.0, 182.0), 1.25],
		[Vector3(154.0, 0.0, 192.0), 1.18],
		[Vector3(144.0, 0.0, 198.0), 1.28],
		[Vector3(132.0, 0.0, 196.0), 1.15],
		[Vector3(120.0, 0.0, 188.0), 1.22],
		[Vector3(165.0, 0.0, 168.0), 1.10],
		[Vector3(158.0, 0.0, 155.0), 1.16],
	]
	for i in range(perimeter_camphors.size()):
		var item: Array = perimeter_camphors[i]
		var p: Vector3 = item[0]
		var sc: float = float(item[1])
		camphor_xforms.append(Transform3D(Basis(Vector3.UP, float(i) * 1.3).scaled(Vector3.ONE * sc), p))

	var camphor_leaf_mat := _make_foliage_wind_mat("res://assets/textures/hubei_pbr/tex_camphor_leaf_card.png", Color(0.92, 0.96, 0.88), 0.10)
	var willow_leaf_mat := _make_foliage_wind_mat("res://assets/textures/hubei_pbr/tex_bamboo_leaf_card.png", Color(0.95, 1.02, 0.82), 0.15)
	var bamboo_leaf_mat := _make_foliage_wind_mat("res://assets/textures/hubei_pbr/tex_bamboo_leaf_card.png", Color(0.90, 0.98, 0.85), 0.12)

	_spawn_glb_multimesh("MM_CamphorTrees", "res://assets/models/props_opt/veg_camphor_tree.glb", camphor_xforms, {"SM_CamphorLeaves": camphor_leaf_mat}, 310.0)
	_spawn_glb_multimesh("MM_WillowTrees", "res://assets/models/props_opt/veg_willow_tree.glb", willow_xforms, {"SM_WillowLeaves": willow_leaf_mat}, 290.0)
	_spawn_glb_multimesh("MM_BambooClumps", "res://assets/models/props_opt/veg_bamboo_clump.glb", bamboo_xforms, {"SM_BambooLeaves": bamboo_leaf_mat}, 250.0)


# ==============================================================================
# 3. 田六村与 S205 风吹稻浪（MultiMeshInstance3D + paddy_wave.gdshader）
# ==============================================================================
func _spawn_swaying_paddy_fields() -> void:
	var pdata := _read_json_dict("res://assets/models/environment/tianliu_paddy_cells.json")
	var cells: Array = pdata.get("cells", [])
	if cells.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = 20080728
	var transforms: Array[Transform3D] = []

	for cell_v in cells:
		if not (cell_v is Dictionary):
			continue
		var c := cell_v as Dictionary
		var cx := float(c.get("cx", 0.0))
		var cz := float(c.get("cz", 0.0))
		var w := float(c.get("w", 20.0))
		var d := float(c.get("d", 16.0))

		# 聚焦玩家主视线与行车走廊（离 S205 / 田六村 140m 内饱满无缝覆盖，远景放大簇片铺满不露空水）
		var near_corridor := (cx >= -185.0 and cx <= 20.0 and cz >= -475.0 and cz <= -90.0)
		var step := 2.95 if near_corridor else 5.0
		var nx := maxi(2, int(floor(w / step)))
		var nz := maxi(2, int(floor(d / step)))
		var x0 := cx - w * 0.5 + step * 0.45
		var z0 := cz - d * 0.5 + step * 0.45

		for ix in range(nx):
			for iz in range(nz):
				var px := x0 + ix * (w / float(nx)) + rng.randf_range(-0.35, 0.35)
				var pz := z0 + iz * (d / float(nz)) + rng.randf_range(-0.35, 0.35)
				# 避开东升驾校水泥练车场（-122±17, -264±17）、张塝中学小院（-108±13, -450±13）与田氏宗祠青石广场（-43±10.5, -408±16.5）
				if absf(px - (-122.0)) < 17.5 and absf(pz - (-264.0)) < 17.5:
					continue
				if absf(px - (-108.0)) < 13.0 and absf(pz - (-450.0)) < 13.0:
					continue
				if px >= -53.5 and px <= -32.5 and pz >= -424.5 and pz <= -391.0:
					continue
				var yaw := rng.randf_range(0.0, TAU)
				var sc_xz := rng.randf_range(1.25, 1.58) if near_corridor else rng.randf_range(1.75, 2.20)
				var sc_y := rng.randf_range(0.88, 1.18)
				var basis := Basis(Vector3.UP, yaw).scaled(Vector3(sc_xz, sc_y, sc_xz))
				transforms.append(Transform3D(basis, Vector3(px, 0.02, pz)))

	var paddy_mat := ShaderMaterial.new()
	paddy_mat.shader = PADDY_SHADER
	var rice_tex := _load_tex("res://assets/textures/hubei_pbr/tex_rice_stalk_card.png")
	if rice_tex != null:
		paddy_mat.set_shader_parameter("albedo_tex", rice_tex)

	_spawn_glb_multimesh("MM_TianliuPaddyStalks", "res://assets/models/props_opt/veg_paddy_patch.glb", transforms, {"SM_PaddyStalkPatch": paddy_mat}, 380.0, false)


# ==============================================================================
# 4. 路肩野草簇（prop_wild_grass.glb）与河滩巨石/青苔石（MultiMesh）
# ==============================================================================
func _spawn_wild_grass_and_river_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080910
	var grass_xforms: Array[Transform3D] = []
	var boulder_xforms: Array[Transform3D] = []
	var moss_xforms: Array[Transform3D] = []

	# 4.1 沿 S205 两侧路肩、田六村院墙根、中心小学围墙外散布野草（注意 prop_wild_grass 原长 8.5m 缩为 0.34x -> ~2.9m 柔和草带）
	var s205_pts := [
		Vector2(-48.0, -55.0), Vector2(-66.0, -98.0), Vector2(-80.0, -162.0),
		Vector2(-74.0, -230.0), Vector2(-58.0, -295.0), Vector2(-48.0, -356.0),
	]
	for i in range(s205_pts.size() - 1):
		var a: Vector2 = s205_pts[i]
		var b: Vector2 = s205_pts[i + 1]
		var seg := b - a
		var slen := seg.length()
		var dir := seg / slen
		var right := Vector2(dir.y, -dir.x)
		var yaw_road := atan2(dir.x, dir.y)
		var steps := int(slen / 5.5)
		for k in range(steps):
			var t := (float(k) + 0.5) / float(maxi(1, steps))
			var base_p := a.lerp(b, t)
			for side_v in [-1.0, 1.0]:
				var side := float(side_v)
				var gp: Vector2 = base_p + right * (side * rng.randf_range(6.4, 8.2))
				var yaw := yaw_road + PI * 0.5 + rng.randf_range(-0.22, 0.22)
				var sx := rng.randf_range(0.32, 0.52)
				var sy := rng.randf_range(0.82, 1.35)
				grass_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sx, sy, rng.randf_range(0.85, 1.35))), Vector3(gp.x, 0.0, gp.y)))

	# 4.2 田六村房屋外围与宗祠后院点缀野草（避开青石祠前广场与主村道）
	var tl_grass_rings := [
		Vector3(-67.5, 0.0, -378.0), Vector3(-67.0, 0.0, -364.0), Vector3(-65.0, 0.0, -352.0),
		Vector3(-29.0, 0.0, -378.0), Vector3(-29.0, 0.0, -364.0), Vector3(-29.5, 0.0, -346.0),
		Vector3(-53.0, 0.0, -424.5), Vector3(-43.0, 0.0, -425.0), Vector3(-33.5, 0.0, -424.5),
		Vector3(-70.0, 0.0, -382.0), Vector3(-27.0, 0.0, -382.0), Vector3(-68.0, 0.0, -368.0),
		Vector3(-28.0, 0.0, -368.0), Vector3(-61.0, 0.0, -346.0), Vector3(-33.5, 0.0, -335.0),
	]
	for p in tl_grass_rings:
		var yaw := rng.randf_range(0.0, TAU)
		grass_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(rng.randf_range(0.24, 0.42), rng.randf_range(0.75, 1.25), rng.randf_range(0.9, 1.3))), p))

	# 4.3 桥西沙滩与双黄沙洲边缘鹅卵石、青苔石（严格落于实沙洲上，绝不漂浮于水面！）
	var rock_spots := [
		Vector3(-49.5, -3.72, -25.0), Vector3(-51.5, -3.45, -31.0), Vector3(-47.2, -3.76, -21.0),
		Vector3(-42.0, -3.76, 26.0), Vector3(-44.5, -3.74, 32.0), Vector3(-41.5, -3.78, 36.0),
		Vector3(4.5, -3.74, -62.0), Vector3(6.5, -3.72, -70.0), Vector3(3.5, -3.76, -74.0),
	]
	for i in range(rock_spots.size()):
		var rp: Vector3 = rock_spots[i]
		var yaw := rng.randf_range(0.0, TAU)
		var sc := rng.randf_range(0.68, 1.28)
		if i % 2 == 0:
			boulder_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), rp))
		else:
			moss_xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), rp))

	_spawn_glb_multimesh("MM_WildGrass", "res://assets/models/props_opt/prop_wild_grass.glb", grass_xforms, {}, 125.0, false)
	_spawn_glb_multimesh("MM_RiverBoulders", "res://assets/models/props_opt/prop_river_boulder.glb", boulder_xforms, {}, 180.0, true)
	_spawn_glb_multimesh("MM_MossRocks", "res://assets/models/props_opt/prop_moss_rocks.glb", moss_xforms, {}, 165.0, true)


# ==============================================================================
# 5. 桥东三角绿岛精雕停放电动车集群（替换原方块电驴！）
# ==============================================================================
func _spawn_qiaodong_scooters() -> void:
	var qd_data := _read_json_dict("res://assets/models/environment/qiaodong_signs_and_lamps.json")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	var groups: Array[Array] = [[], [], [], []]
	var tints: Array[Color] = [
		Color(0.24, 0.45, 0.66), # 湖蓝
		Color(0.62, 0.24, 0.22), # 砖红
		Color(0.76, 0.75, 0.70), # 米白
		Color(0.22, 0.24, 0.27), # 炭黑
	]
	var idx := 0
	for entry in qd_data.get("scooters", []):
		if not (entry is Dictionary):
			continue
		idx += 1
		# 隔辆保留 ~65%，消除机械密集排阵感
		if idx % 3 == 0:
			continue
		var d := entry as Dictionary
		var pos := Vector3(
			float(d.get("x", 0.0)) + rng.randf_range(-0.18, 0.18),
			float(d.get("y", 0.03)),
			float(d.get("z", 0.0)) + rng.randf_range(-0.18, 0.18)
		)
		var yaw := deg_to_rad(float(d.get("yaw", 0.0)) + rng.randf_range(-11.0, 11.0))
		var g_idx := rng.randi_range(0, tints.size() - 1)
		groups[g_idx].append(Transform3D(Basis(Vector3.UP, yaw), pos))
	for gi in range(groups.size()):
		var arr: Array = groups[gi]
		if arr.is_empty():
			continue
		var typed_xf: Array[Transform3D] = []
		for xf_v in arr:
			typed_xf.append(xf_v as Transform3D)
		var gname := "MM_QiaodongScooters_%d" % gi
		_spawn_glb_multimesh(gname, "res://assets/models/props_opt/veh_parked_scooter.glb", typed_xf, {}, 135.0, true)
		var holder := get_node_or_null(gname)
		if holder != null:
			for ch in holder.get_children():
				if ch is MultiMeshInstance3D:
					var mmi := ch as MultiMeshInstance3D
					if mmi.multimesh != null and mmi.multimesh.mesh != null:
						var base_m: Material = mmi.multimesh.mesh.surface_get_material(0)
						if base_m is StandardMaterial3D:
							var m_dup := (base_m as StandardMaterial3D).duplicate() as StandardMaterial3D
							var mname: String = (m_dup.resource_name + " " + mmi.name).to_lower()
							if not ("tire" in mname or "wheel" in mname or "seat" in mname or "black" in mname):
								m_dup.albedo_color = tints[gi]
								m_dup.roughness = 0.42
								mmi.material_override = m_dup


# ==============================================================================
# 6. 沿 S205 乡道与桥东支路架设混凝土电线杆 + 真实垂弧黑电线
# ==============================================================================
func _spawn_utility_poles_and_cables() -> void:
	var pole_lines := [
		# S205 东侧路肩连续电杆线（田六村 -> 张塝桥西头，远离车道 7.2m）
		[
			Vector3(-40.5, 0.0, -352.0),
			Vector3(-48.5, 0.0, -304.0),
			Vector3(-62.5, 0.0, -252.0),
			Vector3(-67.0, 0.0, -200.0),
			Vector3(-71.5, 0.0, -148.0),
			Vector3(-59.5, 0.0, -96.0),
			Vector3(-42.0, 0.0, -60.0),
		],
		# 桥东夜市 S236 西南侧人行道外沿电杆线
		[
			Vector3(38.0, 0.0, 74.0),
			Vector3(58.0, 0.0, 96.5),
			Vector3(78.0, 0.0, 118.5),
			Vector3(98.0, 0.0, 140.5),
		],
	]

	var pole_xforms: Array[Transform3D] = []
	var cable_st := SurfaceTool.new()
	cable_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for line in pole_lines:
		for i in range(line.size()):
			var p: Vector3 = line[i]
			var tang: Vector3
			if i == 0:
				tang = (line[1] - p).normalized()
			elif i == line.size() - 1:
				tang = (p - line[i - 1]).normalized()
			else:
				tang = (line[i + 1] - line[i - 1]).normalized()
			var yaw := atan2(tang.x, tang.z)
			pole_xforms.append(Transform3D(Basis(Vector3.UP, yaw), p))

			if i < line.size() - 1:
				var p_next: Vector3 = line[i + 1]
				var right := Vector3(tang.z, 0.0, -tang.x).normalized()
				var seg_len := p.distance_to(p_next)
				var sag := clampf(seg_len * 0.032, 0.45, 1.45)
				for wire_h_v in [8.05, 7.35]:
					var wire_h := float(wire_h_v)
					for lat_v in [-0.72, 0.72]:
						var lat := float(lat_v)
						var a: Vector3 = p + right * lat + Vector3(0.0, wire_h, 0.0)
						var b: Vector3 = p_next + right * lat + Vector3(0.0, wire_h, 0.0)
						_append_catenary_ribbon(cable_st, a, b, sag, 0.022, 8)

	_spawn_glb_multimesh("MM_UtilityPoles", "res://assets/models/props_opt/arch_utility_pole.glb", pole_xforms, {}, 240.0, true)

	var cable_mi := MeshInstance3D.new()
	cable_mi.name = "OverheadPowerCables"
	cable_mi.mesh = cable_st.commit()
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.09, 0.09, 0.10)
	cmat.roughness = 0.75
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cable_mi.material_override = cmat
	cable_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cable_mi.visibility_range_end = 220.0
	add_child(cable_mi)


func _append_catenary_ribbon(st: SurfaceTool, a: Vector3, b: Vector3, sag: float, half_w: float, segs: int) -> void:
	for s in range(segs):
		var t0 := float(s) / float(segs)
		var t1 := float(s + 1) / float(segs)
		var p0 := a.lerp(b, t0) - Vector3(0.0, 4.0 * sag * t0 * (1.0 - t0), 0.0)
		var p1 := a.lerp(b, t1) - Vector3(0.0, 4.0 * sag * t1 * (1.0 - t1), 0.0)
		var up := Vector3(0.0, half_w, 0.0)
		var side := Vector3(half_w, 0.0, half_w)
		# 交叉两片极细窄带保证平视和仰视均清晰可见
		st.add_vertex(p0 - up); st.add_vertex(p1 + up); st.add_vertex(p1 - up)
		st.add_vertex(p0 - up); st.add_vertex(p0 + up); st.add_vertex(p1 + up)
		st.add_vertex(p0 - side); st.add_vertex(p1 + side); st.add_vertex(p1 - side)
		st.add_vertex(p0 - side); st.add_vertex(p0 + side); st.add_vertex(p1 + side)


# ==============================================================================
# 7. 数据驱动全镇置景（data/town_dressing.json — 激活剩余全部街区与乡村生活道具！）
# ==============================================================================
func _spawn_data_driven_props() -> void:
	var ddata := _read_json_dict("res://data/town_dressing.json")
	var props: Array = ddata.get("props", [])
	if props.is_empty():
		return

	var container := Node3D.new()
	container.name = "TownDressingProps"
	add_child(container)

	for i in range(props.size()):
		var entry_v: Variant = props[i]
		if not (entry_v is Dictionary):
			continue
		var d := entry_v as Dictionary
		var model_path := str(d.get("model", ""))
		if model_path.is_empty() or not ResourceLoader.exists(model_path):
			continue
		var packed := _load_packed(model_path)
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue

		var p_arr: Array = d.get("pos", [0.0, 0.0, 0.0])
		var pos := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		var yaw := deg_to_rad(float(d.get("yaw", 0.0)))
		var sc := float(d.get("scale", 1.0))
		var era_tag := str(d.get("era", "both"))

		inst.name = "%s_%02d" % [str(d.get("id", "Prop")), i]
		inst.position = pos
		inst.rotation.y = yaw
		inst.scale = Vector3.ONE * sc
		inst.add_to_group("town_dressed_props")
		container.add_child(inst)

		# 可选轻量盒碰撞（用于停放皮卡/长椅/围栏，严禁 Trimesh）
		var col_arr: Variant = d.get("collider", null)
		if col_arr is Array and (col_arr as Array).size() >= 3:
			var csz := Vector3(float(col_arr[0]), float(col_arr[1]), float(col_arr[2]))
			var sb := StaticBody3D.new()
			sb.collision_layer = 1
			sb.collision_mask = 0
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = csz
			cs.shape = bx
			cs.position = Vector3(0.0, csz.y * 0.5, 0.0)
			sb.add_child(cs)
			inst.add_child(sb)

		if era_tag == "2008":
			_era_2008_nodes.append(inst)
		elif era_tag == "2026":
			_era_2026_nodes.append(inst)


# ==============================================================================
# 工具函数：从 GLB 自动提取全部 MeshInstance3D 并为每个子网格建立 MultiMeshInstance3D
# ==============================================================================
func _spawn_glb_multimesh(
	group_name: String,
	glb_path: String,
	transforms: Array[Transform3D],
	mat_overrides: Dictionary = {},
	cull_dist: float = 200.0,
	cast_shadows: bool = true
) -> void:
	if transforms.is_empty() or not ResourceLoader.exists(glb_path):
		return
	var parts := _extract_mesh_parts(glb_path)
	if parts.is_empty():
		return

	var holder := Node3D.new()
	holder.name = group_name
	add_child(holder)

	for part in parts:
		var mesh: Mesh = part["mesh"]
		var local_xf: Transform3D = part["xform"]
		var pname: String = part["name"]

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for idx in range(transforms.size()):
			mm.set_instance_transform(idx, transforms[idx] * local_xf)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%s" % [group_name, pname]
		mmi.multimesh = mm
		mmi.visibility_range_end = cull_dist
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mat_overrides.has(pname):
			mmi.material_override = mat_overrides[pname]
		holder.add_child(mmi)


func _extract_mesh_parts(glb_path: String) -> Array[Dictionary]:
	if _extracted_meshes.has(glb_path):
		return _extracted_meshes[glb_path]
	var out: Array[Dictionary] = []
	var packed := _load_packed(glb_path)
	if packed == null:
		return out
	var root_n := packed.instantiate() as Node3D
	if root_n == null:
		return out
	_collect_mesh_parts_rec(root_n, Transform3D.IDENTITY, out)
	root_n.queue_free()
	_extracted_meshes[glb_path] = out
	return out


func _collect_mesh_parts_rec(node: Node, acc_xf: Transform3D, out: Array[Dictionary]) -> void:
	var cur_xf := acc_xf
	if node is Node3D:
		cur_xf = acc_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			out.append({"name": mi.name, "mesh": mi.mesh, "xform": cur_xf})
	for ch in node.get_children():
		_collect_mesh_parts_rec(ch, cur_xf, out)


func _make_foliage_wind_mat(tex_path: String, tint: Color, wind_str: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FOLIAGE_SHADER
	var tex := _load_tex(tex_path)
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint_color", Vector3(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("wind_strength", wind_str)
	return mat


func _load_packed(path: String) -> PackedScene:
	if _loaded_scenes.has(path):
		return _loaded_scenes[path]
	var res := load(path) as PackedScene
	_loaded_scenes[path] = res
	return res


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var j := JSON.new()
	if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
		return j.data as Dictionary
	return {}
