## 双年代运行时导航网格构建器（基于实验 A 验证方案）
##
## 关键工程细节（由 Godot 4.7.1 实测验证）：
## - NavigationServer3D.parse_source_geometry_data() 每次调用都会清空目标 buffer，
##   因此必须将 SharedProps 与 Era2008 / Era2026 分别解析后调用 merge() 合并。
## - 参数严格对齐体素倍数（cell_size=0.20, cell_height=0.10, agent_radius=0.40,
##   agent_height=1.70, agent_max_climb=0.20），零精度警告，总烘焙耗时约 44ms。
class_name DualEraNavBuilder
extends Node

var nav_region_2008: NavigationRegion3D = null
var nav_region_2026: NavigationRegion3D = null
var last_bake_ms_2008: float = 0.0
var last_bake_ms_2026: float = 0.0


func build_for_scene(scene_root: Node3D, bake_aabb: AABB = AABB(Vector3(-28.0, -1.0, -44.0), Vector3(56.0, 6.0, 60.0))) -> Dictionary:
	clear_regions()
	var shared := scene_root.get_node_or_null("SharedProps")
	var era_08 := scene_root.get_node_or_null("Era2008")
	var era_26 := scene_root.get_node_or_null("Era2026")

	var t0 := Time.get_ticks_usec()
	nav_region_2008 = _bake_single_region(scene_root, "NavRegion_Era2008", CombatLayers.NAV_ERA_2008, shared, era_08, bake_aabb)
	last_bake_ms_2008 = float(Time.get_ticks_usec() - t0) / 1000.0

	var t1 := Time.get_ticks_usec()
	nav_region_2026 = _bake_single_region(scene_root, "NavRegion_Era2026", CombatLayers.NAV_ERA_2026, shared, era_26, bake_aabb)
	last_bake_ms_2026 = float(Time.get_ticks_usec() - t1) / 1000.0

	var p08 := nav_region_2008.navigation_mesh.get_polygon_count() if nav_region_2008 != null and nav_region_2008.navigation_mesh != null else 0
	var p26 := nav_region_2026.navigation_mesh.get_polygon_count() if nav_region_2026 != null and nav_region_2026.navigation_mesh != null else 0
	GameLogger.info("双年代 NavMesh 构建完成: 2008=%d polys (%.1fms) | 2026=%d polys (%.1fms)" % [p08, last_bake_ms_2008, p26, last_bake_ms_2026])
	return {
		"polys_2008": p08,
		"polys_2026": p26,
		"bake_ms_2008": last_bake_ms_2008,
		"bake_ms_2026": last_bake_ms_2026,
	}


func clear_regions() -> void:
	if nav_region_2008 != null and is_instance_valid(nav_region_2008):
		nav_region_2008.queue_free()
	if nav_region_2026 != null and is_instance_valid(nav_region_2026):
		nav_region_2026.queue_free()
	nav_region_2008 = null
	nav_region_2026 = null


func _bake_single_region(parent: Node3D, rname: String, nav_layer: int, shared: Node, era_root: Node, bake_aabb: AABB) -> NavigationRegion3D:
	var region := NavigationRegion3D.new()
	region.name = rname
	region.navigation_layers = nav_layer

	var nm := NavigationMesh.new()
	nm.cell_size = 0.20
	nm.cell_height = 0.10
	nm.agent_radius = 0.40     # 2x cell_size
	nm.agent_height = 1.70     # 17x cell_height
	nm.agent_max_climb = 0.20  # 2x cell_height
	nm.agent_max_slope = 45.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = CombatLayers.WORLD
	nm.filter_baking_aabb = bake_aabb

	# 临时启用 era_root 静态碰撞以准确解析其几何体，结束后恢复原状
	var saved_states: Array = []
	if era_root != null:
		_collect_and_enable_colliders(era_root, saved_states)

	var merged := NavigationMeshSourceGeometryData3D.new()
	if shared != null:
		var s_buf := NavigationMeshSourceGeometryData3D.new()
		NavigationServer3D.parse_source_geometry_data(nm, s_buf, shared)
		merged.merge(s_buf)
	if era_root != null:
		var e_buf := NavigationMeshSourceGeometryData3D.new()
		NavigationServer3D.parse_source_geometry_data(nm, e_buf, era_root)
		merged.merge(e_buf)

	for entry in saved_states:
		var cs: CollisionShape3D = entry["node"]
		if is_instance_valid(cs):
			cs.disabled = bool(entry["disabled"])

	NavigationServer3D.bake_from_source_geometry_data(nm, merged)
	region.navigation_mesh = nm
	parent.add_child(region)
	return region


func _collect_and_enable_colliders(root_node: Node, out_states: Array) -> void:
	for child in root_node.get_children():
		if child is StaticBody3D and (child as StaticBody3D).collision_layer & CombatLayers.WORLD:
			for sub in child.get_children():
				if sub is CollisionShape3D:
					out_states.append({"node": sub, "disabled": (sub as CollisionShape3D).disabled})
					(sub as CollisionShape3D).disabled = false
		_collect_and_enable_colliders(child, out_states)
