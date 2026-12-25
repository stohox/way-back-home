## 全镇自动化空间 QA 巡检 + 12 机位 D3D12 视觉验收脚本
## 用法：
##   Godot_v4.7.1-stable_win64_console.exe --path D:\devkit\Godot\way-back-home -s res://tools/spatial_qa_audit.gd -- --tag=before --out-dir=...
extends SceneTree

var _tag: String = "before"
var _out_dir: String = "C:/Users/stohox/.gemini/antigravity/brain/e88e5c4d-bcee-4b5e-8abd-7acf2b8fe826/scratch"
var _no_render: bool = false
var _roads: Array = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			_tag = arg.substr(6)
		elif arg.begins_with("--out-dir="):
			_out_dir = arg.substr(10)
		elif arg == "--no-render":
			_no_render = true
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run_audit")


func _load_roads() -> void:
	var f := FileAccess.open("res://data/town_chunks.json", FileAccess.READ)
	if f == null:
		return
	var j := JSON.new()
	if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
		_roads = (j.data as Dictionary).get("roads", [])


func _run_audit() -> void:
	_load_roads()

	# 防止开场旁白与存档污染
	var gs := root.get_node_or_null("/root/GameState")
	if gs != null:
		gs.set("intro_played", true)
		gs.set("is_combat_session", true)
	var ec := root.get_node_or_null("/root/EraController")
	if ec != null:
		ec.set("current_era", "2008")
		ec.set("is_transitioning", false)
	var twm := root.get_node_or_null("/root/TimeWeatherManager")
	if twm != null and twm.has_method("set_time_and_weather"):
		twm.call("set_time_and_weather", 15.0, "sunny")

	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	if packed == null:
		printerr("[SpatialQA] Failed to load zhangbang_town.tscn")
		quit(1)
		return

	var town := packed.instantiate() as Node3D
	root.add_child(town)
	current_scene = town

	# 隐藏 HUD 避免遮挡场景构图
	var hud := town.get_node_or_null("HUD")
	if hud != null:
		hud.set("visible", false)
	var mc := town.get_node_or_null("MobileControls")
	if mc != null:
		mc.set("visible", false)

	for _i in range(5):
		await physics_frame
		await process_frame

	var report := {
		"tag": _tag,
		"eras": {},
		"summary": {},
	}

	var total_issues := 0
	var total_floating := 0
	var total_buried := 0
	var total_wall_clip := 0
	var total_road_block := 0

	for era in ["2008", "2026"]:
		if ec != null:
			ec.set("current_era", era)
		if town.has_method("toggle_era"):
			town.call("toggle_era", era)
		for _j in range(4):
			await physics_frame
			await process_frame

		var era_res := _audit_current_era(town, era)
		report["eras"][era] = era_res
		total_issues += int(era_res["issue_count"])
		total_floating += int(era_res["floating_count"])
		total_buried += int(era_res["buried_count"])
		total_wall_clip += int(era_res["wall_clip_count"])
		total_road_block += int(era_res["road_block_count"])

	report["summary"] = {
		"total_issues": total_issues,
		"floating": total_floating,
		"buried": total_buried,
		"wall_clip": total_wall_clip,
		"road_block": total_road_block,
	}

	var out_json := _out_dir.path_join("spatial_qa_%s.json" % _tag)
	var jf := FileAccess.open(out_json, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(report, "  "))
		jf.close()
	print("[SpatialQA] Report saved -> %s" % out_json)
	print("[SpatialQA] Summary (%s): total=%d | floating=%d | buried=%d | wall_clip=%d | road_block=%d" % [
		_tag, total_issues, total_floating, total_buried, total_wall_clip, total_road_block
	])

	if not _no_render:
		await _capture_12_cameras(town, ec)

		# 顺带测量真实 D3D12 连续渲染帧率（桥东五岔路口最复杂视锥 45 帧实测，排除 PNG 磁盘写入耗时）
		var fps_cam := town.get_node_or_null("SpatialQACamera") as Camera3D
		if fps_cam != null:
			fps_cam.look_at_from_position(Vector3(56.0, 2.7, 73.5), Vector3(49.5, 1.2, 85.0), Vector3.UP)
		for _w in range(10):
			await process_frame
		var t0 := Time.get_ticks_usec()
		var sample_frames := 45
		for _sf in range(sample_frames):
			await process_frame
		var elapsed_s := float(Time.get_ticks_usec() - t0) / 1000000.0
		var avg_fps := float(sample_frames) / maxf(0.001, elapsed_s)
		print("[SpatialQA] Live D3D12 Iris Xe FPS (Qiaodong Nightmarket Street): %.1f FPS (%.2f ms/frame)" % [avg_fps, 1000.0 / maxf(1.0, avg_fps)])

	quit(0)


func _audit_current_era(town: Node3D, era: String) -> Dictionary:
	var targets: Array[Dictionary] = []
	_collect_audit_targets(town, targets)

	var space := town.get_world_3d().direct_space_state
	var items_out: Array = []
	var issues: Array = []
	var floating_cnt := 0
	var buried_cnt := 0
	var clip_cnt := 0
	var road_cnt := 0

	for t in targets:
		var node: Node3D = t["node"]
		var kind: String = t["kind"]
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue

		var pos := node.global_position
		var aabb_info := _compute_visual_bounds(node)
		var min_y: float = float(aabb_info["min_y"]) if bool(aabb_info["has_mesh"]) else pos.y
		var max_y: float = float(aabb_info["max_y"]) if bool(aabb_info["has_mesh"]) else pos.y + 1.2
		var cx: float = float(aabb_info["cx"]) if bool(aabb_info["has_mesh"]) else pos.x
		var cz: float = float(aabb_info["cz"]) if bool(aabb_info["has_mesh"]) else pos.z

		var self_rids: Array[RID] = []
		_collect_self_rids(node, self_rids)

		# 向下射线测支撑面
		var ray_from := Vector3(cx, maxf(min_y + 0.85, pos.y + 1.15), cz)
		var ray_to := Vector3(cx, min_y - 25.0, cz)
		var rq := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
		rq.exclude = self_rids
		var hit := space.intersect_ray(rq)
		var ground_y := -999.0
		var hit_name := "NONE"
		var clearance := 999.0
		if not hit.is_empty():
			ground_y = (hit["position"] as Vector3).y
			var col_obj: Object = hit.get("collider")
			hit_name = str(col_obj.name) if col_obj is Node else "PhysicsBody"
			clearance = min_y - ground_y

		# 建筑穿模检查（在物件腰部高度放小半径球体检测是否嵌入非地面静态体）
		var wall_clip := false
		var clip_with := ""
		if kind in ["stall", "npc", "table", "memory_obj", "pickup", "dressed_prop", "gate"]:
			var sq := PhysicsShapeQueryParameters3D.new()
			var sp := SphereShape3D.new()
			sp.radius = 0.22
			sq.shape = sp
			sq.collision_mask = 1
			sq.exclude = self_rids
			var check_y := maxf(min_y + 0.55, ground_y + 0.65) if ground_y > -100.0 else pos.y + 0.75
			sq.transform = Transform3D.IDENTITY.translated(Vector3(cx, check_y, cz))
			var overlaps := space.intersect_shape(sq, 8)
			for ov in overlaps:
				var cobj: Object = ov.get("collider")
				var cname: String = str(cobj.name) if cobj is Node else ""
				if "Terrain" in cname or "Ground" in cname or "Deck" in cname:
					continue
				wall_clip = true
				clip_with = cname
				break

		# 堵路检测（非载具、非移动路人是否占据主干道机动车道核心）
		var road_block := false
		var road_id := ""
		var road_dist := 999.0
		if kind in ["stall", "npc", "table", "memory_obj", "pickup", "dressed_prop"]:
			var rchk := _check_road_intrusion(Vector2(cx, cz))
			if bool(rchk["blocked"]):
				road_block = true
				road_id = str(rchk["road_id"])
				road_dist = float(rchk["dist"])

		var flags: Array[String] = []
		# 挂墙物（如挂历）允许略高于地面，其他物件严格检查 >0.08m 悬空
		var is_wall_hung := ("Calendar" in node.name)
		if ground_y <= -100.0:
			flags.append("NO_GROUND")
			floating_cnt += 1
		elif clearance > 0.08 and not is_wall_hung:
			flags.append("FLOATING")
			floating_cnt += 1
		elif clearance < -0.18:
			flags.append("BURIED")
			buried_cnt += 1

		if wall_clip:
			flags.append("WALL_CLIP")
			clip_cnt += 1
		if road_block:
			flags.append("ROAD_BLOCK")
			road_cnt += 1

		var rec := {
			"path": str(town.get_path_to(node)),
			"name": node.name,
			"kind": kind,
			"pos": [snapped(pos.x, 0.01), snapped(pos.y, 0.01), snapped(pos.z, 0.01)],
			"min_y": snapped(min_y, 0.01),
			"max_y": snapped(max_y, 0.01),
			"ground_y": snapped(ground_y, 0.01),
			"clearance": snapped(clearance, 0.01),
			"ground_hit": hit_name,
			"wall_clip": wall_clip,
			"clip_with": clip_with,
			"road_block": road_block,
			"road_id": road_id,
			"road_dist": snapped(road_dist, 0.01),
			"flags": flags,
		}
		items_out.append(rec)
		if not flags.is_empty():
			issues.append(rec)
			print("  [%s ISSUE] %s (%s) pos=%s min_y=%.2f gnd=%.2f clr=%.2f flags=%s clip=%s road=%s(d=%.2f)" % [
				era, node.name, kind, str(rec["pos"]), min_y, ground_y, clearance, str(flags), clip_with, road_id, road_dist
			])

	return {
		"era": era,
		"checked_count": items_out.size(),
		"issue_count": issues.size(),
		"floating_count": floating_cnt,
		"buried_count": buried_cnt,
		"wall_clip_count": clip_cnt,
		"road_block_count": road_cnt,
		"issues": issues,
		"all_items": items_out,
	}


func _collect_audit_targets(node: Node, out: Array[Dictionary]) -> void:
	if node is Node3D:
		var n3 := node as Node3D
		var scr: Variant = n3.get_script()
		var spath: String = scr.resource_path if (scr is Script) else ""
		if spath.ends_with("memory_object.gd"):
			if not bool(n3.get("is_ghost")):
				out.append({"node": n3, "kind": "memory_obj"})
				return
		elif spath.ends_with("nightmarket_stall.gd"):
			out.append({"node": n3, "kind": "stall"})
			return
		elif spath.ends_with("npc_base.gd"):
			out.append({"node": n3, "kind": "npc"})
			return
		elif spath.ends_with("story_item_pickup.gd"):
			out.append({"node": n3, "kind": "pickup"})
			return
		elif n3.is_in_group("town_vehicles"):
			out.append({"node": n3, "kind": "vehicle"})
			return
		elif n3.is_in_group("town_residents"):
			out.append({"node": n3, "kind": "resident"})
			return
		elif n3.is_in_group("town_dressed_props"):
			out.append({"node": n3, "kind": "dressed_prop"})
			return
		elif n3.name.begins_with("NightmarketTableSet") or n3.name.begins_with("PingPongTable"):
			out.append({"node": n3, "kind": "table"})
			return
		elif n3.name.begins_with("gate_"):
			out.append({"node": n3, "kind": "gate"})
			return
	for ch in node.get_children():
		_collect_audit_targets(ch, out)


func _collect_self_rids(node: Node, rids: Array[RID]) -> void:
	if node is CollisionObject3D:
		rids.append((node as CollisionObject3D).get_rid())
	for ch in node.get_children():
		_collect_self_rids(ch, rids)


func _compute_visual_bounds(node: Node3D) -> Dictionary:
	var has_mesh := false
	var min_p := Vector3(INF, INF, INF)
	var max_p := Vector3(-INF, -INF, -INF)
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.visible and mi.mesh != null:
				var aabb := mi.get_aabb()
				var xf := mi.global_transform
				for ix in [0, 1]:
					for iy in [0, 1]:
						for iz in [0, 1]:
							var corner := xf * Vector3(
								aabb.position.x + aabb.size.x * ix,
								aabb.position.y + aabb.size.y * iy,
								aabb.position.z + aabb.size.z * iz
							)
							min_p = min_p.min(corner)
							max_p = max_p.max(corner)
							has_mesh = true
		for ch in cur.get_children():
			stack.append(ch)
	if not has_mesh:
		return {"has_mesh": false, "min_y": node.global_position.y, "max_y": node.global_position.y + 1.0, "cx": node.global_position.x, "cz": node.global_position.z}
	return {
		"has_mesh": true,
		"min_y": min_p.y,
		"max_y": max_p.y,
		"cx": (min_p.x + max_p.x) * 0.5,
		"cz": (min_p.z + max_p.z) * 0.5,
	}


func _check_road_intrusion(pt: Vector2) -> Dictionary:
	for rd_v in _roads:
		if not (rd_v is Dictionary):
			continue
		var rd := rd_v as Dictionary
		var w := float(rd.get("width", 9.0))
		var half_clear := w * 0.42
		var pts_raw: Array = rd.get("points", [])
		if pts_raw.size() < 2:
			continue
		for i in range(pts_raw.size() - 1):
			var a := Vector2(float(pts_raw[i].get("x", 0.0)), float(pts_raw[i].get("z", 0.0)))
			var b := Vector2(float(pts_raw[i + 1].get("x", 0.0)), float(pts_raw[i + 1].get("z", 0.0)))
			var d := _dist_point_segment(pt, a, b)
			if d < half_clear:
				return {"blocked": true, "road_id": str(rd.get("id", "")), "dist": d}
	return {"blocked": false, "road_id": "", "dist": 999.0}


func _dist_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _capture_12_cameras(town: Node3D, ec: Node) -> void:
	var cam := Camera3D.new()
	cam.name = "SpatialQACamera"
	cam.fov = 58.0
	cam.far = 900.0
	town.add_child(cam)
	cam.make_current()

	# 12 机位全景巡检（覆盖田六村/稻田/S205/张塝大桥/蕲水河滩/桥东广场/桥东街景/桥东夜市/中心小学）
	var shots := [
		{"file": "01_tianliu_village_2008.png", "era": "2008", "pos": Vector3(-48.0, 3.2, -393.0), "target": Vector3(-48.0, 1.8, -368.0)},
		{"file": "02_tianliu_village_2026.png", "era": "2026", "pos": Vector3(-48.0, 3.2, -393.0), "target": Vector3(-48.0, 1.8, -368.0)},
		{"file": "03_tianliu_paddies_closeup.png", "era": "2008", "pos": Vector3(-76.0, 2.4, -310.0), "target": Vector3(-118.0, 0.5, -280.0)},
		{"file": "04_s205_country_road.png", "era": "2008", "pos": Vector3(-69.0, 3.6, -248.0), "target": Vector3(-76.0, 1.4, -182.0)},
		{"file": "05_zhangbang_bridge_west.png", "era": "2008", "pos": Vector3(-56.0, 6.0, -64.0), "target": Vector3(0.0, 1.0, 8.0)},
		{"file": "06_qishui_river_water_bank.png", "era": "2008", "pos": Vector3(-56.0, 1.4, -22.0), "target": Vector3(-16.0, -3.5, -14.0)},
		{"file": "07_qiaodong_plaza_overview.png", "era": "2026", "pos": Vector3(68.0, 36.0, 88.0), "target": Vector3(22.0, 2.0, 24.0)},
		{"file": "08_qiaodong_street_2008.png", "era": "2008", "pos": Vector3(34.0, 2.6, 52.0), "target": Vector3(26.0, 3.5, 16.0)},
		{"file": "09_qiaodong_nightmarket_2008.png", "era": "2008", "pos": Vector3(56.0, 2.7, 73.5), "target": Vector3(49.5, 1.2, 85.0)},
		{"file": "10_qiaodong_nightmarket_2026.png", "era": "2026", "pos": Vector3(56.0, 2.7, 73.5), "target": Vector3(49.5, 1.2, 85.0)},
		{"file": "11_qiaodong_props_closeup.png", "era": "2008", "pos": Vector3(53.5, 2.0, 79.0), "target": Vector3(45.5, 1.0, 80.0)},
		{"file": "12_central_school_2008.png", "era": "2008", "pos": Vector3(122.0, 3.6, 152.0), "target": Vector3(138.0, 2.2, 174.0)},
	]

	var cur_era := ""
	for sh in shots:
		var req_era: String = sh["era"]
		if req_era != cur_era:
			cur_era = req_era
			if ec != null:
				ec.set("current_era", cur_era)
			if town.has_method("toggle_era"):
				town.call("toggle_era", cur_era)
			for _k in range(4):
				await physics_frame
				await process_frame

		cam.look_at_from_position(sh["pos"], sh["target"], Vector3.UP)
		for _f in range(3):
			await process_frame
		var img := root.get_viewport().get_texture().get_image()
		if img != null:
			var out_png := _out_dir.path_join("qa_%s_%s" % [_tag, sh["file"]])
			img.save_png(out_png)
			print("[SpatialQA] Captured -> %s" % out_png)
