## 张塝镇路网拓扑与沿路 GPS 导航寻路器（TownRoadNavigator）
##
## 直接从 data/town_chunks.json 构建平滑道路图，自动合并桥东五岔路口与村口衔接点，
## 支持从任意起点到任意终点的最短沿路路径计算（Dijkstra）与 3D 贴地拱桥高度采样。
class_name TownRoadNavigator
extends RefCounted

const BRIDGE_EAST := Vector2(16.0, 26.0)
const BRIDGE_WEST := Vector2(-48.0, -55.0)
const BRIDGE_ARCH_HEIGHT := 1.65

var _nodes: Array[Vector3] = []
var _adj: Array[Array] = [] # Array of Array[Dictionary { "to": int, "cost": float }]
var _segments: Array[Dictionary] = [] # { "a": int, "b": int, "pa": Vector3, "pb": Vector3, "len": float, "road_id": String }
var _road_polylines: Array[Dictionary] = [] # { "id": String, "is_bridge": bool, "width": float, "points": PackedVector3Array }


func build_from_json(path: String = "res://data/town_chunks.json") -> bool:
	_nodes.clear()
	_adj.clear()
	_segments.clear()
	_road_polylines.clear()

	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	var roads: Array = (j.data as Dictionary).get("roads", [])
	build_from_roads_array(roads)
	return not _nodes.is_empty()


func build_from_roads_array(roads: Array) -> void:
	_nodes.clear()
	_adj.clear()
	_segments.clear()
	_road_polylines.clear()

	var road_endpoints: Array[int] = []
	for rd_v in roads:
		if not (rd_v is Dictionary):
			continue
		var rd := rd_v as Dictionary
		var rid := str(rd.get("id", "road"))
		var width := float(rd.get("width", 9.0))
		var is_bridge := bool(rd.get("is_bridge", false))
		var pts := _sample_road_curve(rd, is_bridge)
		if pts.size() < 2:
			continue

		_road_polylines.append({
			"id": rid,
			"is_bridge": is_bridge,
			"width": width,
			"points": pts,
		})

		var prev_idx := -1
		for i in range(pts.size()):
			var idx := _get_or_add_node(pts[i], 1.2)
			if i == 0 or i == pts.size() - 1:
				road_endpoints.append(idx)
			if prev_idx != -1 and prev_idx != idx:
				var seg_len := _flat_dist(_nodes[prev_idx], _nodes[idx])
				_add_edge(prev_idx, idx, seg_len)
				_segments.append({
					"a": prev_idx,
					"b": idx,
					"pa": _nodes[prev_idx],
					"pb": _nodes[idx],
					"len": seg_len,
					"road_id": rid,
				})
			prev_idx = idx

	# 自动连接桥东五岔路口广场中心枢纽与田六村口衔接段（道路末端之间 <= 56m 的广场/村口互通）
	var plaza_center := Vector3(29.0, 0.06, 38.0)
	var plaza_idx := _get_or_add_node(plaza_center, 0.5)
	for ep in road_endpoints:
		var dp := _flat_dist(_nodes[ep], plaza_center)
		if dp <= 36.0 and ep != plaza_idx:
			_add_edge(ep, plaza_idx, dp)

	# 任意两条不同道路末端若在 42m 内（例如田六村北口 s205_qiaoxi_to_tianliu ↔ s205_tianliu_to_middle_school），自动直连
	for i in range(road_endpoints.size()):
		for k in range(i + 1, road_endpoints.size()):
			var a := road_endpoints[i]
			var b := road_endpoints[k]
			if a == b:
				continue
			var d := _flat_dist(_nodes[a], _nodes[b])
			if d <= 42.0:
				_add_edge(a, b, d)


func get_road_polylines() -> Array[Dictionary]:
	return _road_polylines


## 计算两点间沿着真实道路网的最短路径
func compute_route(from_world: Vector3, to_world: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if _segments.is_empty():
		out.append(from_world)
		out.append(to_world)
		return out

	var direct_dist := _flat_dist(from_world, to_world)
	if direct_dist <= 18.0:
		out.append(Vector3(from_world.x, eval_road_y(from_world), from_world.z))
		out.append(Vector3(to_world.x, eval_road_y(to_world), to_world.z))
		return out

	var start_snap := _find_nearest_segment_point(from_world)
	var end_snap := _find_nearest_segment_point(to_world)

	# 临时扩展两个虚拟接入节点（绝不污染常驻拓扑）
	var base_n := _nodes.size()
	var adj_ext: Array[Array] = []
	adj_ext.resize(base_n + 2)
	for i in range(base_n):
		adj_ext[i] = _adj[i].duplicate()
	adj_ext[base_n] = []
	adj_ext[base_n + 1] = []

	var nodes_ext: Array[Vector3] = _nodes.duplicate()
	nodes_ext.append(start_snap["pos"])
	nodes_ext.append(end_snap["pos"])

	# 连接起点/终点到所属线段两端
	_connect_temp_edge(adj_ext, base_n, int(start_snap["a"]), _flat_dist(start_snap["pos"], _nodes[int(start_snap["a"])]))
	_connect_temp_edge(adj_ext, base_n, int(start_snap["b"]), _flat_dist(start_snap["pos"], _nodes[int(start_snap["b"])]))
	_connect_temp_edge(adj_ext, base_n + 1, int(end_snap["a"]), _flat_dist(end_snap["pos"], _nodes[int(end_snap["a"])]))
	_connect_temp_edge(adj_ext, base_n + 1, int(end_snap["b"]), _flat_dist(end_snap["pos"], _nodes[int(end_snap["b"])]))

	# 同段直连
	if int(start_snap["seg_idx"]) == int(end_snap["seg_idx"]):
		_connect_temp_edge(adj_ext, base_n, base_n + 1, _flat_dist(start_snap["pos"], end_snap["pos"]))

	# Dijkstra 最短路径
	var dist_arr := PackedFloat32Array()
	var prev_arr := PackedInt32Array()
	var visited := PackedByteArray()
	dist_arr.resize(base_n + 2)
	prev_arr.resize(base_n + 2)
	visited.resize(base_n + 2)
	for i in range(base_n + 2):
		dist_arr[i] = INF
		prev_arr[i] = -1
		visited[i] = 0
	dist_arr[base_n] = 0.0

	for _step in range(base_n + 2):
		var u := -1
		var best := INF
		for i in range(base_n + 2):
			if visited[i] == 0 and dist_arr[i] < best:
				best = dist_arr[i]
				u = i
		if u == -1 or u == base_n + 1:
			break
		visited[u] = 1
		for e in adj_ext[u]:
			var v := int(e["to"])
			var nd := dist_arr[u] + float(e["cost"])
			if nd < dist_arr[v]:
				dist_arr[v] = nd
				prev_arr[v] = u

	if dist_arr[base_n + 1] >= INF * 0.5:
		out.append(from_world)
		out.append(to_world)
		return out

	# 回溯路径节点
	var rev_idx: Array[int] = []
	var cur := base_n + 1
	while cur != -1:
		rev_idx.append(cur)
		cur = prev_arr[cur]
	rev_idx.reverse()

	out.append(Vector3(from_world.x, maxf(from_world.y, eval_road_y(from_world)), from_world.z))
	for idx in rev_idx:
		var pt := nodes_ext[idx]
		if out.is_empty() or _flat_dist(out[out.size() - 1], pt) > 1.2:
			out.append(Vector3(pt.x, eval_road_y(pt), pt.z))
	if _flat_dist(out[out.size() - 1], to_world) > 1.2:
		out.append(Vector3(to_world.x, maxf(to_world.y, eval_road_y(to_world)), to_world.z))
	return out


static func compute_route_length(route: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(route.size() - 1):
		total += _flat_dist(route[i], route[i + 1])
	return total


static func eval_road_y(pt: Vector3) -> float:
	var p2 := Vector2(pt.x, pt.z)
	var ab := BRIDGE_WEST - BRIDGE_EAST
	var len_sq := ab.length_squared()
	var t := clampf((p2 - BRIDGE_EAST).dot(ab) / len_sq, 0.0, 1.0)
	var closest := BRIDGE_EAST + ab * t
	if p2.distance_to(closest) <= 7.2 and t > 0.005 and t < 0.995:
		return BRIDGE_ARCH_HEIGHT * pow(sin(PI * t), 1.15) + 0.08
	return 0.06


func _sample_road_curve(rd: Dictionary, is_bridge: bool) -> PackedVector3Array:
	var raw_pts: Array[Vector3] = []
	if rd.has("points"):
		for p in rd.get("points", []):
			if p is Dictionary:
				raw_pts.append(Vector3(float(p.get("x", 0.0)), 0.0, float(p.get("z", 0.0))))
	if raw_pts.size() < 2:
		return PackedVector3Array()

	var curve := Curve3D.new()
	curve.bake_interval = 6.0
	for i in range(raw_pts.size()):
		var prev_p := raw_pts[maxi(0, i - 1)]
		var next_p := raw_pts[mini(raw_pts.size() - 1, i + 1)]
		var tang := (next_p - prev_p) * 0.28
		if i == 0 or i == raw_pts.size() - 1:
			tang = Vector3.ZERO
		curve.add_point(raw_pts[i], -tang, tang)

	var baked := curve.get_baked_points()
	var out := PackedVector3Array()
	for bp in baked:
		var y := eval_road_y(bp) if is_bridge else 0.06
		out.append(Vector3(bp.x, y, bp.z))
	return out


func _get_or_add_node(pt: Vector3, merge_radius: float) -> int:
	for i in range(_nodes.size()):
		if _flat_dist(_nodes[i], pt) <= merge_radius:
			return i
	var idx := _nodes.size()
	_nodes.append(pt)
	_adj.append([])
	return idx


func _add_edge(a: int, b: int, cost: float) -> void:
	for e in _adj[a]:
		if int(e["to"]) == b:
			return
	_adj[a].append({"to": b, "cost": cost})
	_adj[b].append({"to": a, "cost": cost})


func _connect_temp_edge(adj_ext: Array[Array], a: int, b: int, cost: float) -> void:
	adj_ext[a].append({"to": b, "cost": cost})
	adj_ext[b].append({"to": a, "cost": cost})


func _find_nearest_segment_point(pt: Vector3) -> Dictionary:
	var best_idx := 0
	var best_d := INF
	var best_proj := _segments[0]["pa"] as Vector3
	var p2 := Vector2(pt.x, pt.z)
	for i in range(_segments.size()):
		var seg: Dictionary = _segments[i]
		var pa: Vector3 = seg["pa"]
		var pb: Vector3 = seg["pb"]
		var a2 := Vector2(pa.x, pa.z)
		var b2 := Vector2(pb.x, pb.z)
		var ab := b2 - a2
		var l2 := ab.length_squared()
		var t := clampf((p2 - a2).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0001 else 0.0
		var proj2 := a2 + ab * t
		var d := p2.distance_to(proj2)
		if d < best_d:
			best_d = d
			best_idx = i
			best_proj = pa.lerp(pb, t)
	var s_best: Dictionary = _segments[best_idx]
	return {"seg_idx": best_idx, "a": s_best["a"], "b": s_best["b"], "pos": best_proj, "dist": best_d}


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
