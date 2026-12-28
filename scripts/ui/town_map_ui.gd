## 张塝镇精细交互式地形地图（真实河弯/稻田格/建筑轮廓/缩放平移/沿路 GPS 导航/直达传送侧栏/鸟瞰入口）
extends CanvasLayer

const WORLD_MIN := Vector2(-415.0, -495.0)
const WORLD_MAX := Vector2(205.0, 225.0)
const RIVER_CTRL_PTS := [
	Vector2(142.0, -720.0),
	Vector2(112.0, -540.0),
	Vector2(96.0, -440.0),
	Vector2(74.0, -330.0),
	Vector2(56.0, -230.0),
	Vector2(26.0, -120.0),
	Vector2(-16.0, -14.5),
	Vector2(-68.0, 82.0),
	Vector2(-118.0, 185.0),
	Vector2(-185.0, 340.0),
]

const SANDBARS := [
	{"pos": Vector2(-43.0, 30.0), "len": 40.0, "wid": 11.5, "rot": 28.0},
	{"pos": Vector2(5.0, -68.0), "len": 44.0, "wid": 10.5, "rot": 24.0},
	{"pos": Vector2(38.0, -185.0), "len": 56.0, "wid": 12.5, "rot": 16.0},
]

const TownRoadNavigatorScript := preload("res://scripts/world/town_road_navigator.gd")

@onready var map_canvas: Control = $Root/Panel/Margin/VBox/BodyRow/MapCanvas
@onready var info_label: Label = $Root/Panel/Margin/VBox/InfoLabel
@onready var landmark_list: VBoxContainer = $Root/Panel/Margin/VBox/BodyRow/TeleportSidebar/SideMargin/SideVBox/Scroll/LandmarkList
@onready var btn_teleport: Button = $Root/Panel/Margin/VBox/Footer/BtnTeleport
@onready var btn_navigate: Button = $Root/Panel/Margin/VBox/Footer/BtnNavigate
@onready var btn_clear_nav: Button = $Root/Panel/Margin/VBox/Footer/BtnClearNav
@onready var btn_zoom_reset: Button = $Root/Panel/Margin/VBox/HeaderRow/BtnZoomReset

var _road_nav: TownRoadNavigator = null
var _plaza_cache: Dictionary = {}
var _paddy_cells: Array = []
var _river_curve_pts: PackedVector2Array = PackedVector2Array()
var _tree_pts: Array = []
var _shop_footprints: Array[Dictionary] = []

var _selected_landmark_id: String = ""
var _custom_nav_world: Vector3 = Vector3.ZERO
var _has_custom_nav: bool = false
var _nav_route_pts: PackedVector3Array = PackedVector3Array()
var _nav_route_len: float = 0.0
var _last_click_time_ms: int = 0
var _last_click_lm: String = ""

## 缩放与平移状态（默认 1.0x 零偏移，保持 world_to_canvas / canvas_to_world 完全可逆兼容测试）
var _zoom: float = 1.0
var _pan_px: Vector2 = Vector2.ZERO
var _is_panning: bool = false
var _pan_start_mouse: Vector2 = Vector2.ZERO
var _pan_start_offset: Vector2 = Vector2.ZERO
var _route_refresh_timer: float = 0.0


func _ready() -> void:
	layer = 26
	visible = false
	_load_map_geometry()
	if map_canvas != null:
		map_canvas.draw.connect(_on_canvas_draw)
		map_canvas.gui_input.connect(_on_canvas_gui_input)


func open_map() -> void:
	if EraController.is_transitioning or NarrationSystem.is_playing:
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	if _selected_landmark_id.is_empty():
		var cur_scene := get_tree().current_scene
		if cur_scene != null and cur_scene.get("current_district_id") != null:
			_selected_landmark_id = str(cur_scene.get("current_district_id"))
	_rebuild_landmark_sidebar()
	_refresh_nav_route_if_needed()
	_refresh_buttons()
	visible = true
	if map_canvas != null:
		map_canvas.queue_redraw()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_map() -> void:
	visible = false
	_is_panning = false
	if not OS.has_feature("android") and not get_tree().paused:
		var hud := _find_hud()
		var other_open := hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open"))
		if not other_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if not visible:
		return
	if _has_custom_nav:
		_route_refresh_timer += delta
		if _route_refresh_timer >= 0.45:
			_route_refresh_timer = 0.0
			_refresh_nav_route_if_needed()
	if map_canvas != null:
		map_canvas.queue_redraw()


func _load_map_geometry() -> void:
	_road_nav = TownRoadNavigatorScript.new()
	_road_nav.build_from_json("res://data/town_chunks.json")

	var d := _read_json_dict("res://data/town_chunks.json")
	_plaza_cache = d.get("plaza", {})

	var pd := _read_json_dict("res://assets/models/environment/tianliu_paddy_cells.json")
	_paddy_cells = pd.get("cells", [])

	var td := _read_json_dict("res://assets/models/environment/riverbank_trees.json")
	_tree_pts = td.get("trees", [])

	# 从 qiaodong_signs_and_lamps.json 去重提取真实沿街店铺建筑位置与朝向
	var qd := _read_json_dict("res://assets/models/environment/qiaodong_signs_and_lamps.json")
	var seen_keys: Dictionary = {}
	_shop_footprints.clear()
	for s_v in qd.get("signs", []):
		if not (s_v is Dictionary):
			continue
		var sd := s_v as Dictionary
		var p_arr: Array = sd.get("pos", [])
		if p_arr.size() < 3 or int(sd.get("tier", 1)) != 1:
			continue
		var sx := float(p_arr[0])
		var sz := float(p_arr[2])
		var key := "%d_%d" % [int(round(sx / 2.0)), int(round(sz / 2.0))]
		if seen_keys.has(key):
			continue
		seen_keys[key] = true
		var yaw_rad := deg_to_rad(float(sd.get("yaw", 0.0)))
		# 招牌位于正立面外侧，沿法线反方向回退 4.2m 恰好位于房屋屋顶中心
		var cx := sx - sin(yaw_rad) * 4.2
		var cz := sz - cos(yaw_rad) * 4.2
		_shop_footprints.append({
			"pos": Vector2(cx, cz),
			"yaw": yaw_rad,
			"w": 11.2,
			"d": 8.6,
			"color_idx": _shop_footprints.size() % 4,
		})

	# 平滑采样真实蕲水 S 弯中心线
	var rcurve := Curve2D.new()
	rcurve.bake_interval = 12.0
	for i in range(RIVER_CTRL_PTS.size()):
		var prev_p: Vector2 = RIVER_CTRL_PTS[maxi(0, i - 1)]
		var next_p: Vector2 = RIVER_CTRL_PTS[mini(RIVER_CTRL_PTS.size() - 1, i + 1)]
		var t := (next_p - prev_p) * 0.25 if (i > 0 and i < RIVER_CTRL_PTS.size() - 1) else Vector2.ZERO
		rcurve.add_point(RIVER_CTRL_PTS[i], -t, t)
	_river_curve_pts = rcurve.get_baked_points()


func world_to_canvas(world_xz: Vector2) -> Vector2:
	if map_canvas == null:
		return Vector2.ZERO
	var sz := map_canvas.size
	var nx := inverse_lerp(WORLD_MIN.x, WORLD_MAX.x, world_xz.x)
	var ny := inverse_lerp(WORLD_MIN.y, WORLD_MAX.y, world_xz.y)
	var base := Vector2(clampf(nx, 0.0, 1.0) * sz.x, clampf(ny, 0.0, 1.0) * sz.y)
	var center := sz * 0.5
	return center + (base - center) * _zoom + _pan_px


func canvas_to_world(canvas_pos: Vector2) -> Vector3:
	if map_canvas == null or map_canvas.size.x <= 1.0 or map_canvas.size.y <= 1.0:
		return Vector3.ZERO
	var sz := map_canvas.size
	var center := sz * 0.5
	var base := center + (canvas_pos - center - _pan_px) / maxf(0.5, _zoom)
	var wx := lerpf(WORLD_MIN.x, WORLD_MAX.x, clampf(base.x / sz.x, 0.0, 1.0))
	var wz := lerpf(WORLD_MIN.y, WORLD_MAX.y, clampf(base.y / sz.y, 0.0, 1.0))
	return Vector3(wx, 0.0, wz)


func _world_scale_px() -> float:
	if map_canvas == null or map_canvas.size.x <= 1.0:
		return 1.0
	return (map_canvas.size.x / (WORLD_MAX.x - WORLD_MIN.x)) * _zoom


func _is_landmark_teleportable(lm: Dictionary) -> bool:
	var lid := str(lm.get("id", ""))
	return GameState.is_landmark_unlocked(lid) or bool(lm.get("direct_teleport", false))


func _rebuild_landmark_sidebar() -> void:
	if landmark_list == null:
		return
	for ch in landmark_list.get_children():
		ch.queue_free()

	for lm_v in SceneManager.get_all_fast_travel_landmarks():
		if not (lm_v is Dictionary):
			continue
		var d := lm_v as Dictionary
		var lid := str(d.get("id", ""))
		var ok := _is_landmark_teleportable(d)
		var icon := str(d.get("icon", "📍"))
		var bname := str(d.get("name", lid))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		landmark_list.add_child(row)

		var sel_btn := Button.new()
		sel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sel_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sel_btn.custom_minimum_size = Vector2(0, 34)
		sel_btn.add_theme_font_size_override("font_size", 13)
		sel_btn.text = "%s %s" % [icon, bname]
		if lid == _selected_landmark_id:
			sel_btn.modulate = Color(1.0, 0.92, 0.56)
		elif not ok:
			sel_btn.modulate = Color(0.68, 0.68, 0.70)
		var cap_id: String = lid
		sel_btn.pressed.connect(func():
			_selected_landmark_id = cap_id
			var pos_d: Dictionary = d.get("position", {})
			_focus_map_on(Vector2(float(pos_d.get("x", 0.0)), float(pos_d.get("z", 0.0))))
			_refresh_buttons()
			_rebuild_landmark_sidebar()
		)
		row.add_child(sel_btn)

		var go_btn := Button.new()
		go_btn.custom_minimum_size = Vector2(44, 34)
		go_btn.add_theme_font_size_override("font_size", 12)
		go_btn.text = "直达" if ok else "锁"
		go_btn.disabled = not ok
		go_btn.pressed.connect(func():
			_selected_landmark_id = cap_id
			_on_teleport_pressed()
		)
		row.add_child(go_btn)


func _focus_map_on(world_xz: Vector2) -> void:
	if map_canvas == null or _zoom <= 1.01:
		return
	var sz := map_canvas.size
	var nx := inverse_lerp(WORLD_MIN.x, WORLD_MAX.x, world_xz.x)
	var ny := inverse_lerp(WORLD_MIN.y, WORLD_MAX.y, world_xz.y)
	var base := Vector2(clampf(nx, 0.0, 1.0) * sz.x, clampf(ny, 0.0, 1.0) * sz.y)
	_pan_px = -(base - sz * 0.5) * _zoom
	_clamp_pan()


func _clamp_pan() -> void:
	if map_canvas == null:
		return
	var limit := map_canvas.size * maxf(0.0, (_zoom - 1.0) * 0.55)
	_pan_px.x = clampf(_pan_px.x, -limit.x, limit.x)
	_pan_px.y = clampf(_pan_px.y, -limit.y, limit.y)


func _on_zoom_in_pressed() -> void:
	_set_zoom(_zoom * 1.32)


func _on_zoom_out_pressed() -> void:
	_set_zoom(_zoom / 1.32)


func _on_zoom_reset_pressed() -> void:
	_zoom = 1.0
	_pan_px = Vector2.ZERO
	if btn_zoom_reset != null:
		btn_zoom_reset.text = "100%"
	if map_canvas != null:
		map_canvas.queue_redraw()


func _set_zoom(new_z: float) -> void:
	_zoom = clampf(new_z, 1.0, 3.6)
	if _zoom <= 1.02:
		_zoom = 1.0
		_pan_px = Vector2.ZERO
	_clamp_pan()
	if btn_zoom_reset != null:
		btn_zoom_reset.text = "%d%%" % int(round(_zoom * 100.0))
	if map_canvas != null:
		map_canvas.queue_redraw()


func _on_canvas_draw() -> void:
	if map_canvas == null:
		return
	var sz := map_canvas.size
	var font := ThemeDB.fallback_font
	var is_2026 := (EraController != null and EraController.current_era == "2026")
	var px_per_m := _world_scale_px()

	# 1. 细腻地形底色 + 微弱经纬方格（营造手绘航空测绘图质感）
	var bg_col := Color(0.45, 0.57, 0.40, 1.0) if not is_2026 else Color(0.36, 0.46, 0.36, 1.0)
	map_canvas.draw_rect(Rect2(Vector2.ZERO, sz), bg_col)
	for gx in range(-150, 200, 50):
		var a := world_to_canvas(Vector2(float(gx), WORLD_MIN.y))
		var b := world_to_canvas(Vector2(float(gx), WORLD_MAX.y))
		map_canvas.draw_line(a, b, Color(1.0, 1.0, 1.0, 0.06), 1.0)
	for gz in range(-450, 250, 50):
		var a := world_to_canvas(Vector2(WORLD_MIN.x, float(gz)))
		var b := world_to_canvas(Vector2(WORLD_MAX.x, float(gz)))
		map_canvas.draw_line(a, b, Color(1.0, 1.0, 1.0, 0.06), 1.0)

	# 2. 真实田六村与 S205 沿线水田田格（读取 tianliu_paddy_cells.json！）
	for pc_v in _paddy_cells:
		if not (pc_v is Dictionary):
			continue
		var pc := pc_v as Dictionary
		var cx := float(pc.get("cx", 0.0))
		var cz := float(pc.get("cz", 0.0))
		var pw := float(pc.get("w", 20.0)) * 0.5
		var pd := float(pc.get("d", 16.0)) * 0.5
		var p_tl := world_to_canvas(Vector2(cx - pw, cz - pd))
		var p_br := world_to_canvas(Vector2(cx + pw, cz + pd))
		var r := Rect2(p_tl, p_br - p_tl)
		var pcol := Color(0.51, 0.68, 0.36, 0.85) if int(pc.get("variant", 0)) == 0 else Color(0.62, 0.72, 0.38, 0.85)
		map_canvas.draw_rect(r, pcol)
		map_canvas.draw_rect(r, Color(0.32, 0.40, 0.24, 0.45), false, 1.0)

	# 3. 真实 S 弯蕲水河道 + 护坡绿带 + 3 座金色沙洲
	if _river_curve_pts.size() >= 2:
		var rpts := PackedVector2Array()
		for wp in _river_curve_pts:
			rpts.append(world_to_canvas(wp))
		var rw := maxf(24.0, 44.0 * px_per_m)
		map_canvas.draw_polyline(rpts, Color(0.30, 0.50, 0.32, 0.90), rw + 10.0 * _zoom)
		map_canvas.draw_polyline(rpts, Color(0.18, 0.58, 0.64, 0.96), rw)
		map_canvas.draw_polyline(rpts, Color(0.34, 0.76, 0.78, 0.55), rw * 0.46)

		for sb in SANDBARS:
			var sp := world_to_canvas(sb["pos"])
			var rx := maxf(5.0, float(sb["wid"]) * 0.5 * px_per_m)
			var ry := maxf(10.0, float(sb["len"]) * 0.5 * px_per_m)
			_draw_rotated_ellipse(sp, rx, ry, deg_to_rad(float(sb["rot"])), Color(0.86, 0.77, 0.52, 0.95))

	# 4. 沿河树林小圆点（读取 riverbank_trees.json）
	var tr_rad := maxf(2.0, 2.8 * px_per_m)
	for tr_v in _tree_pts:
		if not (tr_v is Dictionary):
			continue
		var td := tr_v as Dictionary
		var tp := world_to_canvas(Vector2(float(td.get("x", 0.0)), float(td.get("z", 0.0))))
		map_canvas.draw_circle(tp, tr_rad, Color(0.16, 0.38, 0.16, 0.72))

	# 5. 平滑曲线路网与张塝大桥
	if _road_nav != null:
		for poly_d in _road_nav.get_road_polylines():
			var pts3: PackedVector3Array = poly_d["points"]
			var cpts := PackedVector2Array()
			for p3 in pts3:
				cpts.append(world_to_canvas(Vector2(p3.x, p3.z)))
			var is_br := bool(poly_d["is_bridge"])
			var rw_px := maxf(6.0, float(poly_d["width"]) * px_per_m * 0.85)
			map_canvas.draw_polyline(cpts, Color(0.18, 0.19, 0.20, 0.92), rw_px + 3.0)
			var fill_col := (Color(0.86, 0.85, 0.80) if not is_2026 else Color(0.32, 0.35, 0.40)) if is_br else (Color(0.76, 0.72, 0.64) if not is_2026 else Color(0.24, 0.26, 0.30))
			map_canvas.draw_polyline(cpts, fill_col, rw_px)
			if is_br:
				map_canvas.draw_polyline(cpts, Color(0.95, 0.82, 0.36, 0.90), maxf(1.5, 2.0 * _zoom * 0.65))
				# 白色桥栏边缘线
				map_canvas.draw_polyline(cpts, Color(0.96, 0.96, 0.94, 0.50), rw_px + 1.0)
				map_canvas.draw_polyline(cpts, fill_col, maxf(3.0, rw_px - 2.0))
			elif is_2026:
				map_canvas.draw_polyline(cpts, Color(0.92, 0.78, 0.32, 0.65), 1.0)

	# 5.5 田六村西山「懷林庵盘山公路」曲线
	if FeatureFlags.is_enabled("huailin_temple"):
		var mpts3 := HuailinTemplePlugin.sample_mountain_road_points()
		if mpts3.size() >= 2:
			var mcpts := PackedVector2Array()
			for mp3 in mpts3:
				mcpts.append(world_to_canvas(Vector2(mp3.x, mp3.z)))
			var mrw := maxf(4.5, 7.2 * px_per_m * 0.85)
			map_canvas.draw_polyline(mcpts, Color(0.18, 0.16, 0.14, 0.92), mrw + 2.5)
			map_canvas.draw_polyline(mcpts, Color(0.76, 0.72, 0.62) if not is_2026 else Color(0.30, 0.32, 0.36), mrw)
			if is_2026:
				map_canvas.draw_polyline(mcpts, Color(0.95, 0.82, 0.34, 0.72), 1.0)

	# 6. 桥东中心三角绿岛与公园小径
	var plaza_pts: Array = _plaza_cache.get("points", [])
	if plaza_pts.size() >= 3:
		var poly := PackedVector2Array()
		for pp in plaza_pts:
			poly.append(world_to_canvas(Vector2(float(pp.get("x", 0.0)), float(pp.get("z", 0.0)))))
		map_canvas.draw_colored_polygon(poly, Color(0.24, 0.60, 0.30, 0.98))
		map_canvas.draw_polyline(poly, Color(0.92, 0.90, 0.84, 0.85), 1.5)

	# 7. 真实沿街建筑屋顶轮廓（qiaodong_signs_and_lamps.json + 田六村院落 + 中心小学操场）
	var roof_palette := [
		Color(0.74, 0.35, 0.28, 0.92),
		Color(0.30, 0.50, 0.70, 0.92),
		Color(0.56, 0.58, 0.62, 0.92),
		Color(0.76, 0.66, 0.52, 0.92),
	]
	for fp in _shop_footprints:
		_draw_rotated_rect_world(fp["pos"], float(fp["w"]), float(fp["d"]), float(fp["yaw"]), roof_palette[int(fp["color_idx"])])

	# 田六村核心民居示意
	for tl_b in [Vector2(-56.0, -384.0), Vector2(-40.0, -384.0), Vector2(-56.0, -369.0), Vector2(-40.0, -369.0)]:
		_draw_rotated_rect_world(tl_b, 9.5, 6.2, 0.0, Color(0.74, 0.48, 0.32, 0.92) if not is_2026 else Color(0.84, 0.86, 0.88, 0.92))

	# 中心小学教学楼与塑胶操场
	_draw_rotated_rect_world(Vector2(138.0, 174.0), 22.0, 14.0, deg_to_rad(-35.0), Color(0.80, 0.42, 0.30, 0.90))
	_draw_rotated_rect_world(Vector2(96.0, -76.0), 34.0, 19.0, deg_to_rad(-35.0), Color(0.68, 0.32, 0.26, 0.82))

	# 8. 道路名称标签（放大后更清晰）
	var road_labels := [
		[Vector2(-74.0, -185.0), "S205 省道"],
		[Vector2(-16.0, -14.5), "张塝大桥"],
		[Vector2(86.0, 108.0), "S236 省道"],
		[Vector2(106.0, 36.0), "东市场大街"],
		[Vector2(76.0, -8.0), "沿河街"],
		[Vector2(-22.0, 86.0), "政府路"],
		[Vector2(16.0, -110.0), "蕲 水"],
		[Vector2(-315.0, -328.0), "懷林庵盘山路"],
	]
	for rl in road_labels:
		var rp := world_to_canvas(rl[0])
		var txt := str(rl[1])
		map_canvas.draw_string(font, rp + Vector2(-24, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.06, 0.08, 0.10, 0.85))
		map_canvas.draw_string(font, rp + Vector2(-25, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.94, 0.84, 0.92))

	# 9. 沿马路 GPS 导航高亮路线（动画流动效果！）
	if _has_custom_nav and _nav_route_pts.size() >= 2:
		var nav_cpts := PackedVector2Array()
		for p3 in _nav_route_pts:
			nav_cpts.append(world_to_canvas(Vector2(p3.x, p3.z)))
		map_canvas.draw_polyline(nav_cpts, Color(0.04, 0.28, 0.36, 0.92), 7.5)
		map_canvas.draw_polyline(nav_cpts, Color(0.22, 0.94, 1.0, 0.96), 4.0)
		var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008)
		var np := world_to_canvas(Vector2(_custom_nav_world.x, _custom_nav_world.z))
		map_canvas.draw_circle(np, 10.0 + pulse * 5.0, Color(0.16, 0.92, 1.0, 0.32))
		map_canvas.draw_circle(np, 5.5, Color(0.32, 0.98, 1.0, 1.0))
		var dist_tag := "沿路 %d m" % int(round(_nav_route_len))
		map_canvas.draw_string(font, np + Vector2(11, 5), dist_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.04, 0.08, 0.12, 0.95))
		map_canvas.draw_string(font, np + Vector2(10, 4), dist_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.98, 1.0))

	# 10. 载具实时图标
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v is Node3D:
			var vp := world_to_canvas(Vector2((v as Node3D).global_position.x, (v as Node3D).global_position.z))
			var vtype := str(v.get("vehicle_type"))
			var vcol := Color(0.22, 0.68, 1.0) if vtype == "car" else (Color(0.98, 0.52, 0.22) if vtype == "moto" else Color(0.36, 0.90, 0.48))
			map_canvas.draw_circle(vp, 6.0, Color(0.08, 0.10, 0.14, 0.92))
			map_canvas.draw_circle(vp, 4.0, vcol)

	# 11. 传送地标点位（含直达传送点与剧情核心地标）
	var tracked := QuestManager.get_tracked_objective() if QuestManager != null else {}
	var tracked_lm := str(tracked.get("target_landmark", ""))
	for lm_v in SceneManager.get_all_fast_travel_landmarks():
		if not (lm_v is Dictionary):
			continue
		var d := lm_v as Dictionary
		var lid := str(d.get("id", ""))
		var pos_d: Dictionary = d.get("position", {})
		var lp := world_to_canvas(Vector2(float(pos_d.get("x", 0.0)), float(pos_d.get("z", 0.0))))
		var teleport_ok := _is_landmark_teleportable(d)
		var is_sel := (lid == _selected_landmark_id)

		if is_sel:
			map_canvas.draw_circle(lp, 15.0, Color(1.0, 0.92, 0.35, 0.34))
			map_canvas.draw_arc(lp, 14.0, 0.0, TAU, 24, Color(1.0, 0.88, 0.22, 0.95), 2.4)
		var badge_col := Color(0.98, 0.78, 0.22) if teleport_ok else Color(0.54, 0.56, 0.58)
		map_canvas.draw_circle(lp, 7.2, Color(0.08, 0.09, 0.12, 0.95))
		map_canvas.draw_circle(lp, 5.2, badge_col)

		var title := str(d.get("name", lid))
		if lid == tracked_lm:
			title = "★ " + title
		# 根据方位错开文字避免相邻地标重叠
		var lbl_off := Vector2(10, 5)
		if lid in ["dongsheng_junction", "qiaoxi_riverbank"]:
			lbl_off = Vector2(-92, 4)
		elif lid == "s205_paddy_lookout":
			lbl_off = Vector2(10, -8)
		elif lid == "zhangbang_bridge_top":
			lbl_off = Vector2(8, 18)
		elif lid == "qiaodong_plaza":
			lbl_off = Vector2(10, -8)
		map_canvas.draw_string(font, lp + lbl_off + Vector2(1, 1), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.06, 0.08, 0.08, 0.95))
		map_canvas.draw_string(font, lp + lbl_off, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.98, 0.90) if teleport_ok else Color(0.84, 0.84, 0.82))

	# 11.5 地域 Boss 专属双圈圆形头像标（支持实时刷新倒计时显示）
	if FeatureFlags.is_enabled("qiaoxi_world_boss"):
		var bp := world_to_canvas(Vector2(-100.0, -60.0))
		var pulse_b := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
		var b_defeats := int(GameState.get_module_value("qiaoxi_world_boss", "defeats", 0)) if GameState != null else 0
		var respawn_s := 0.0
		var cur_sc := get_tree().current_scene
		if cur_sc != null:
			var bplug := cur_sc.find_child("QiaoxiWorldBossPlugin", true, false)
			if bplug != null and bplug.has_method("get_respawn_remaining"):
				respawn_s = float(bplug.call("get_respawn_remaining"))
		var on_respawn := respawn_s > 0.5
		var ring_col := Color(0.62, 0.66, 0.70, 0.86) if on_respawn else (Color(0.95, 0.78, 0.34, 0.96) if b_defeats > 0 else Color(0.28, 0.94, 1.0, 0.96))
		if not on_respawn:
			map_canvas.draw_circle(bp, 14.0 + pulse_b * 3.0, Color(ring_col.r, ring_col.g, ring_col.b, 0.22))
		map_canvas.draw_circle(bp, 11.5, Color(0.08, 0.11, 0.15, 0.96))
		map_canvas.draw_arc(bp, 11.5, 0.0, TAU, 32, ring_col, 2.2)
		map_canvas.draw_arc(bp, 8.2, 0.0, TAU, 24, Color(0.95, 0.92, 0.84, 0.90), 1.4)
		map_canvas.draw_string(font, bp + Vector2(-5.0, 4.5), "鬼", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ring_col)
		var blbl := ("⏳ 桥西剑鬼 (刷新 %ds)" % int(ceilf(respawn_s))) if on_respawn else ("⚔ 桥西剑鬼" + (" ✓" if b_defeats > 0 else "（地域BOSS）"))
		map_canvas.draw_string(font, bp + Vector2(-46, -16) + Vector2(1, 1), blbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.04, 0.06, 0.08, 0.95))
		map_canvas.draw_string(font, bp + Vector2(-46, -16), blbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ring_col)

	# 12. 玩家实时位置与朝向箭头
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		var pp := world_to_canvas(Vector2(player.global_position.x, player.global_position.z))
		var fwd := -player.global_transform.basis.z
		var dir2 := Vector2(fwd.x, fwd.z).normalized()
		if dir2.length_squared() < 0.001:
			dir2 = Vector2(0, -1)
		var perp := Vector2(-dir2.y, dir2.x)
		var tip := pp + dir2 * 13.0
		var left := pp - dir2 * 6.5 + perp * 6.5
		var right := pp - dir2 * 6.5 - perp * 6.5
		map_canvas.draw_circle(pp, 13.0, Color(0.20, 0.98, 0.52, 0.28))
		map_canvas.draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(0.15, 0.96, 0.48, 1.0))
		map_canvas.draw_polyline(PackedVector2Array([tip, left, right, tip]), Color(0.04, 0.18, 0.10, 1.0), 1.6)

	# 13. 指北针与图例（固定角标，不随缩放漂移）
	_draw_compass_and_legend(sz, font, px_per_m)


func _draw_rotated_rect_world(center_xz: Vector2, w_m: float, d_m: float, yaw_rad: float, col: Color) -> void:
	var c := cos(yaw_rad)
	var s := sin(yaw_rad)
	var hw := w_m * 0.5
	var hd := d_m * 0.5
	var corners := PackedVector2Array()
	for loc_v in [Vector2(-hw, -hd), Vector2(hw, -hd), Vector2(hw, hd), Vector2(-hw, hd)]:
		var loc: Vector2 = loc_v
		var wx: float = center_xz.x + loc.x * c + loc.y * s
		var wz: float = center_xz.y - loc.x * s + loc.y * c
		corners.append(world_to_canvas(Vector2(wx, wz)))
	map_canvas.draw_colored_polygon(corners, col)
	corners.append(corners[0])
	map_canvas.draw_polyline(corners, Color(0.16, 0.14, 0.12, 0.72), 1.0)


func _draw_rotated_ellipse(center: Vector2, rx: float, ry: float, rot_rad: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var ca := cos(rot_rad)
	var sa := sin(rot_rad)
	for i in range(18):
		var a := float(i) * TAU / 18.0
		var lx := cos(a) * rx
		var ly := sin(a) * ry
		pts.append(center + Vector2(lx * ca - ly * sa, lx * sa + ly * ca))
	map_canvas.draw_colored_polygon(pts, col)


func _draw_compass_and_legend(sz: Vector2, font: Font, px_per_m: float) -> void:
	# 指北针（右上角）
	var nc := Vector2(sz.x - 36.0, 36.0)
	map_canvas.draw_circle(nc, 22.0, Color(0.06, 0.08, 0.12, 0.72))
	map_canvas.draw_arc(nc, 22.0, 0.0, TAU, 24, Color(0.92, 0.84, 0.56, 0.78), 1.5)
	map_canvas.draw_colored_polygon(PackedVector2Array([nc + Vector2(0, -14), nc + Vector2(-5, 2), nc + Vector2(5, 2)]), Color(0.92, 0.30, 0.24))
	map_canvas.draw_colored_polygon(PackedVector2Array([nc + Vector2(0, 14), nc + Vector2(-5, 2), nc + Vector2(5, 2)]), Color(0.88, 0.88, 0.84))
	map_canvas.draw_string(font, nc + Vector2(-5, -16), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.94, 0.72))

	# 比例尺（右下角）
	var bar_m := 50.0 if _zoom >= 1.6 else 100.0
	var bar_px := clampf(bar_m * px_per_m, 40.0, 180.0)
	var b0 := Vector2(sz.x - 20.0 - bar_px, sz.y - 20.0)
	var b1 := Vector2(sz.x - 20.0, sz.y - 20.0)
	map_canvas.draw_rect(Rect2(b0 - Vector2(8, 22), Vector2(bar_px + 16, 28)), Color(0.06, 0.08, 0.12, 0.65))
	map_canvas.draw_line(b0, b1, Color(1.0, 0.96, 0.84), 2.5)
	map_canvas.draw_line(b0, b0 - Vector2(0, 6), Color(1.0, 0.96, 0.84), 2.0)
	map_canvas.draw_line(b1, b1 - Vector2(0, 6), Color(1.0, 0.96, 0.84), 2.0)
	map_canvas.draw_string(font, b0 + Vector2(bar_px * 0.5 - 16, -6), "%dm" % int(bar_m), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.96, 0.84))

	# 简洁图例（左下角）
	map_canvas.draw_rect(Rect2(10, sz.y - 32, 300, 24), Color(0.06, 0.08, 0.12, 0.68))
	map_canvas.draw_circle(Vector2(24, sz.y - 20), 4.5, Color(0.15, 0.96, 0.48))
	map_canvas.draw_string(font, Vector2(32, sz.y - 16), "玩家", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	map_canvas.draw_circle(Vector2(76, sz.y - 20), 4.5, Color(0.98, 0.78, 0.22))
	map_canvas.draw_string(font, Vector2(84, sz.y - 16), "传送点", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	map_canvas.draw_circle(Vector2(142, sz.y - 20), 4.0, Color(0.22, 0.68, 1.0))
	map_canvas.draw_string(font, Vector2(150, sz.y - 16), "载具", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	map_canvas.draw_line(Vector2(194, sz.y - 20), Vector2(216, sz.y - 20), Color(0.22, 0.94, 1.0), 3.0)
	map_canvas.draw_string(font, Vector2(222, sz.y - 16), "沿路导航线", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _is_panning:
		_pan_px += (event as InputEventMouseMotion).position - _pan_start_mouse
		_pan_start_mouse = (event as InputEventMouseMotion).position
		_clamp_pan()
		if map_canvas != null:
			map_canvas.queue_redraw()
		return

	var tap_pos := Vector2.ZERO
	var is_right_click := false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_set_zoom(_zoom * 1.18)
			return
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_set_zoom(_zoom / 1.18)
			return
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_is_panning = true
				_pan_start_mouse = mb.position
				_pan_start_offset = _pan_px
			else:
				_is_panning = false
				if mb.position.distance_to(_pan_start_mouse) < 6.0 and _pan_px.distance_to(_pan_start_offset) < 6.0:
					_set_custom_nav_at_canvas(mb.position, "沿路导航点")
			return
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = mb.pressed
			_pan_start_mouse = mb.position
			_pan_start_offset = _pan_px
			return
		elif mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		tap_pos = mb.position
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not st.pressed:
			return
		tap_pos = st.position
	else:
		return

	if is_right_click:
		_set_custom_nav_at_canvas(tap_pos, "沿路导航点")
		return

	var hit_lm := ""
	var best_d := 44.0 if OS.has_feature("android") else 24.0
	for lm_v in SceneManager.get_all_fast_travel_landmarks():
		if not (lm_v is Dictionary):
			continue
		var d := lm_v as Dictionary
		var pos_d: Dictionary = d.get("position", {})
		var lp := world_to_canvas(Vector2(float(pos_d.get("x", 0.0)), float(pos_d.get("z", 0.0))))
		var dist := tap_pos.distance_to(lp)
		if dist < best_d:
			best_d = dist
			hit_lm = str(d.get("id", ""))

	if not hit_lm.is_empty():
		var now_ms := Time.get_ticks_msec()
		var is_double := (hit_lm == _last_click_lm and (now_ms - _last_click_time_ms) < 420)
		_last_click_lm = hit_lm
		_last_click_time_ms = now_ms
		_selected_landmark_id = hit_lm
		_refresh_buttons()
		_rebuild_landmark_sidebar()
		var lm_def := SceneManager.get_fast_travel_target(hit_lm)
		if is_double and _is_landmark_teleportable(lm_def):
			_on_teleport_pressed()
		elif AudioBus != null:
			AudioBus.play_sfx("ui_click", -7.0)
	else:
		_set_custom_nav_at_canvas(tap_pos, "地图标点")


func _set_custom_nav_at_canvas(cpos: Vector2, label: String) -> void:
	var wpos := canvas_to_world(cpos)
	_custom_nav_world = wpos
	_has_custom_nav = true
	_refresh_nav_route_if_needed()
	var hud := _find_hud()
	if hud != null and hud.has_method("set_custom_waypoint"):
		hud.call("set_custom_waypoint", wpos, label)
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("set_waypoint_beacon"):
		cur.call("set_waypoint_beacon", wpos)
	_refresh_buttons()
	if map_canvas != null:
		map_canvas.queue_redraw()


func _refresh_nav_route_if_needed() -> void:
	if not _has_custom_nav or _road_nav == null:
		_nav_route_pts = PackedVector3Array()
		_nav_route_len = 0.0
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	_nav_route_pts = _road_nav.compute_route(player.global_position, _custom_nav_world)
	_nav_route_len = TownRoadNavigatorScript.compute_route_length(_nav_route_pts)


func _refresh_buttons() -> void:
	var has_sel := not _selected_landmark_id.is_empty()
	var lm := SceneManager.get_fast_travel_target(_selected_landmark_id) if has_sel else {}
	var teleport_ok := has_sel and _is_landmark_teleportable(lm)
	var lm_name := str(lm.get("name", ""))

	if btn_teleport != null:
		btn_teleport.disabled = not teleport_ok
		btn_teleport.text = ("🚀 传送至 %s" % lm_name) if teleport_ok else ("未探索 (走近解锁)" if has_sel else "🚀 请先选择点位")
	if btn_navigate != null:
		btn_navigate.disabled = not has_sel
		btn_navigate.text = ("🧭 沿路导航至 %s" % lm_name) if has_sel else "🧭 沿路导航"
	if btn_clear_nav != null:
		btn_clear_nav.disabled = not _has_custom_nav

	if info_label != null:
		if _has_custom_nav and _nav_route_len > 1.0:
			info_label.text = "沿马路导航已开启（全长约 %d m） · 滚轮缩放 / 右键拖拽平移" % int(round(_nav_route_len))
		elif has_sel:
			info_label.text = "%s · %s（左侧点「直达」直接传送 · 点击地图任意处沿路导航）" % [lm_name, str(lm.get("subtitle", ""))]
		else:
			info_label.text = "点击地图任意位置沿马路导航 · 滚轮缩放 / 右键拖拽平移 · 左侧点位一键直达传送"


func _on_teleport_pressed() -> void:
	if _selected_landmark_id.is_empty():
		return
	var lm := SceneManager.get_fast_travel_target(_selected_landmark_id)
	if not _is_landmark_teleportable(lm):
		return
	var target := _selected_landmark_id
	_on_close_pressed()
	SceneManager.request_fast_travel(target)


func _on_navigate_pressed() -> void:
	if _selected_landmark_id.is_empty():
		return
	var lm := SceneManager.get_fast_travel_target(_selected_landmark_id)
	if lm.is_empty():
		return
	var pd: Dictionary = lm.get("position", {})
	var wpos := Vector3(float(pd.get("x", 0.0)), 0.0, float(pd.get("z", 0.0)))
	_custom_nav_world = wpos
	_has_custom_nav = true
	_refresh_nav_route_if_needed()
	var hud := _find_hud()
	if hud != null and hud.has_method("set_custom_waypoint"):
		hud.call("set_custom_waypoint", wpos, str(lm.get("name", "目标地点")))
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("set_waypoint_beacon"):
		cur.call("set_waypoint_beacon", wpos)
	_refresh_buttons()


func _on_aerial_pressed() -> void:
	_on_close_pressed()
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("enter_aerial_overview"):
		cur.call("enter_aerial_overview")


func _on_clear_nav_pressed() -> void:
	_has_custom_nav = false
	_nav_route_pts = PackedVector3Array()
	_nav_route_len = 0.0
	var hud := _find_hud()
	if hud != null and hud.has_method("clear_custom_waypoint"):
		hud.call("clear_custom_waypoint")
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("clear_waypoint_beacon"):
		cur.call("clear_waypoint_beacon")
	_refresh_buttons()


func _on_close_pressed() -> void:
	var hud := _find_hud()
	if hud != null and hud.has_method("close_town_map"):
		hud.call("close_town_map")
	else:
		close_map()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE or kev.keycode == KEY_M or kev.physical_keycode == KEY_M:
			_on_close_pressed()
			get_viewport().set_input_as_handled()


func _find_hud() -> Node:
	var cur := get_tree().current_scene
	if cur != null:
		return cur.get_node_or_null("HUD")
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
