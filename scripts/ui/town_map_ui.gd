## 张塝镇手绘鸟瞰风格交互地图（实时定位 + 点击导航 + 标记传送 + 载具显示）
extends CanvasLayer

const WORLD_MIN := Vector2(-190.0, -490.0)
const WORLD_MAX := Vector2(205.0, 225.0)

@onready var map_canvas: Control = $Root/Panel/Margin/VBox/MapCanvas
@onready var info_label: Label = $Root/Panel/Margin/VBox/InfoLabel
@onready var btn_teleport: Button = $Root/Panel/Margin/VBox/Footer/BtnTeleport
@onready var btn_navigate: Button = $Root/Panel/Margin/VBox/Footer/BtnNavigate
@onready var btn_clear_nav: Button = $Root/Panel/Margin/VBox/Footer/BtnClearNav

var _roads_cache: Array = []
var _river_cache: Dictionary = {}
var _plaza_cache: Dictionary = {}
var _reserved_cache: Array = []
var _selected_landmark_id: String = ""
var _custom_nav_world: Vector3 = Vector3.ZERO
var _has_custom_nav: bool = false
var _last_click_time_ms: int = 0
var _last_click_lm: String = ""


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
	_refresh_buttons()
	visible = true
	if map_canvas != null:
		map_canvas.queue_redraw()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_map() -> void:
	visible = false
	if not OS.has_feature("android") and not get_tree().paused:
		var hud := _find_hud()
		var other_open := hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open"))
		if not other_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(_delta: float) -> void:
	if visible and map_canvas != null:
		map_canvas.queue_redraw()


func _load_map_geometry() -> void:
	var path := "res://data/town_chunks.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return
	var d := json.data as Dictionary
	_roads_cache = d.get("roads", [])
	_river_cache = d.get("river", {})
	_plaza_cache = d.get("plaza", {})
	_reserved_cache = d.get("reserved_gates", [])


func world_to_canvas(world_xz: Vector2) -> Vector2:
	if map_canvas == null:
		return Vector2.ZERO
	var sz := map_canvas.size
	var nx := inverse_lerp(WORLD_MIN.x, WORLD_MAX.x, world_xz.x)
	var ny := inverse_lerp(WORLD_MIN.y, WORLD_MAX.y, world_xz.y)
	return Vector2(clampf(nx, 0.02, 0.98) * sz.x, clampf(ny, 0.02, 0.98) * sz.y)


func canvas_to_world(canvas_pos: Vector2) -> Vector3:
	if map_canvas == null or map_canvas.size.x <= 1.0 or map_canvas.size.y <= 1.0:
		return Vector3.ZERO
	var sz := map_canvas.size
	var wx := lerpf(WORLD_MIN.x, WORLD_MAX.x, clampf(canvas_pos.x / sz.x, 0.0, 1.0))
	var wz := lerpf(WORLD_MIN.y, WORLD_MAX.y, clampf(canvas_pos.y / sz.y, 0.0, 1.0))
	return Vector3(wx, 0.0, wz)


func _on_canvas_draw() -> void:
	if map_canvas == null:
		return
	var sz := map_canvas.size
	var font := ThemeDB.fallback_font

	# 1. 概念图同款阳光田野与远山底色
	map_canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.55, 0.72, 0.45, 1.0))
	# 农田拼块装饰
	for cell in [
		Rect2(sz.x * 0.04, sz.y * 0.12, sz.x * 0.24, sz.y * 0.18),
		Rect2(sz.x * 0.06, sz.y * 0.46, sz.x * 0.28, sz.y * 0.22),
		Rect2(sz.x * 0.72, sz.y * 0.08, sz.x * 0.22, sz.y * 0.24),
		Rect2(sz.x * 0.08, sz.y * 0.74, sz.x * 0.22, sz.y * 0.20),
	]:
		map_canvas.draw_rect(cell, Color(0.47, 0.65, 0.37, 0.75))
		map_canvas.draw_rect(cell, Color(0.64, 0.78, 0.50, 0.45), false, 1.5)

	# 2. 蕲水 / 张塝大河（东北 -> 西南）与沙洲浅滩
	if not _river_cache.is_empty():
		var r1 := world_to_canvas(Vector2(float(_river_cache.get("from", {}).get("x", 150.0)), float(_river_cache.get("from", {}).get("z", -240.0))))
		var r2 := world_to_canvas(Vector2(float(_river_cache.get("to", {}).get("x", -150.0)), float(_river_cache.get("to", {}).get("z", 220.0))))
		var rw := maxf(32.0, sz.x * 0.095)
		map_canvas.draw_line(r1, r2, Color(0.40, 0.66, 0.42, 0.85), rw + 10.0)
		map_canvas.draw_line(r1, r2, Color(0.22, 0.68, 0.73, 0.96), rw)
		map_canvas.draw_line(r1, r2, Color(0.38, 0.80, 0.83, 0.45), rw * 0.42)

		for sb in [Vector2(12.0, -55.0), Vector2(-48.0, 46.0)]:
			var sbp := world_to_canvas(sb)
			map_canvas.draw_circle(sbp, 12.0, Color(0.88, 0.79, 0.54, 0.95))

	# 3. 道路网与张塝大桥
	for rd in _roads_cache:
		if not (rd is Dictionary):
			continue
		var raw_pts: Array = (rd as Dictionary).get("points", [])
		if raw_pts.size() < 2:
			continue
		var cpts := PackedVector2Array()
		for p in raw_pts:
			if p is Dictionary:
				cpts.append(world_to_canvas(Vector2(float(p.get("x", 0.0)), float(p.get("z", 0.0)))))
		var is_bridge := bool((rd as Dictionary).get("is_bridge", false))
		var rw_px := 15.0 if is_bridge else 11.5
		map_canvas.draw_polyline(cpts, Color(0.26, 0.25, 0.23, 0.92), rw_px + 3.0)
		var fill_col := Color(0.84, 0.84, 0.80) if is_bridge else Color(0.76, 0.72, 0.63)
		map_canvas.draw_polyline(cpts, fill_col, rw_px)
		if is_bridge:
			map_canvas.draw_polyline(cpts, Color(0.95, 0.82, 0.36, 0.85), 2.0)

	# 4. 桥东中心三角绿岛
	var plaza_pts: Array = _plaza_cache.get("points", [])
	if plaza_pts.size() >= 3:
		var poly := PackedVector2Array()
		for pp in plaza_pts:
			poly.append(world_to_canvas(Vector2(float(pp.get("x", 0.0)), float(pp.get("z", 0.0)))))
		map_canvas.draw_colored_polygon(poly, Color(0.26, 0.62, 0.32, 0.96))

	# 5. 沿街屋顶小建筑块装饰（还原鸟瞰手绘图质感）
	for blk in [
		[Vector2(44.0, 56.0), Vector2(18, 10), Color(0.78, 0.38, 0.30)],
		[Vector2(64.0, 74.0), Vector2(18, 10), Color(0.32, 0.52, 0.74)],
		[Vector2(50.0, 82.0), Vector2(16, 10), Color(0.74, 0.66, 0.54)],
		[Vector2(134.0, 168.0), Vector2(24, 16), Color(0.82, 0.42, 0.34)],
		[Vector2(-48.0, -208.0), Vector2(20, 14), Color(0.68, 0.46, 0.34)],
	]:
		var bp := world_to_canvas(blk[0])
		var bsz: Vector2 = blk[1]
		map_canvas.draw_rect(Rect2(bp - bsz * 0.5, bsz), blk[2])
		map_canvas.draw_rect(Rect2(bp - bsz * 0.5, bsz), Color(0.18, 0.16, 0.14, 0.7), false, 1.0)

	# 6. 载具实时位置图标
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v is Node3D:
			var vp := world_to_canvas(Vector2((v as Node3D).global_position.x, (v as Node3D).global_position.z))
			var vtype := str(v.get("vehicle_type"))
			var vcol := Color(0.22, 0.64, 0.98) if vtype == "car" else (Color(0.96, 0.48, 0.22) if vtype == "moto" else Color(0.32, 0.88, 0.46))
			map_canvas.draw_circle(vp, 6.5, Color(0.08, 0.10, 0.14, 0.9))
			map_canvas.draw_circle(vp, 4.5, vcol)

	# 7. 地标节点（可点击选中）
	var tracked := QuestManager.get_tracked_objective() if QuestManager != null else {}
	var tracked_lm := str(tracked.get("target_landmark", ""))
	for lm in SceneManager.get_all_fast_travel_landmarks():
		if not (lm is Dictionary):
			continue
		var d := lm as Dictionary
		var lid := str(d.get("id", ""))
		var pos_d: Dictionary = d.get("position", {})
		var lp := world_to_canvas(Vector2(float(pos_d.get("x", 0.0)), float(pos_d.get("z", 0.0))))
		var unlocked := GameState.is_landmark_unlocked(lid)
		var is_sel := (lid == _selected_landmark_id)

		if is_sel:
			map_canvas.draw_circle(lp, 16.0, Color(1.0, 0.92, 0.35, 0.35))
			map_canvas.draw_arc(lp, 15.0, 0.0, TAU, 24, Color(1.0, 0.88, 0.22, 0.95), 2.5)
		var badge_col := Color(0.98, 0.78, 0.22) if unlocked else Color(0.52, 0.54, 0.56)
		map_canvas.draw_circle(lp, 8.5, Color(0.08, 0.09, 0.12, 0.95))
		map_canvas.draw_circle(lp, 6.2, badge_col)

		var title := str(d.get("name", lid))
		if lid == tracked_lm:
			title = "★ " + title
		elif not unlocked:
			title += " (未解锁)"
		map_canvas.draw_string(font, lp + Vector2(12, 5), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.08, 0.10, 0.08, 0.95))
		map_canvas.draw_string(font, lp + Vector2(11, 4), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.98, 0.90) if unlocked else Color(0.84, 0.84, 0.82))

	# 8. 预留 Phase 2-3 地点标签
	for res_info in [
		[Vector2(-44.0, -48.0), "桥西 · 大河浅滩(P2)"],
		[Vector2(-115.0, -165.0), "东升驾校(P3)"],
		[Vector2(-118.0, -308.0), "张塝中学(P3)"],
	]:
		var rp := world_to_canvas(res_info[0])
		map_canvas.draw_circle(rp, 4.0, Color(0.95, 0.65, 0.20, 0.85))
		map_canvas.draw_string(font, rp + Vector2(8, 4), str(res_info[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.98, 0.94, 0.78, 0.92))

	# 9. 自定义导航路线与标点
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if _has_custom_nav:
		var np := world_to_canvas(Vector2(_custom_nav_world.x, _custom_nav_world.z))
		if player != null:
			var pp := world_to_canvas(Vector2(player.global_position.x, player.global_position.z))
			map_canvas.draw_dashed_line(pp, np, Color(0.22, 0.92, 1.0, 0.90), 2.5, 6.0)
		map_canvas.draw_circle(np, 9.0, Color(0.10, 0.90, 1.0, 0.35))
		map_canvas.draw_circle(np, 5.0, Color(0.25, 0.96, 1.0, 1.0))
		map_canvas.draw_string(font, np + Vector2(10, 4), "导航终点", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.98, 1.0))

	# 10. 玩家实时位置与朝向箭头
	if player != null:
		var pp := world_to_canvas(Vector2(player.global_position.x, player.global_position.z))
		var fwd := -player.global_transform.basis.z
		var dir2 := Vector2(fwd.x, fwd.z).normalized()
		if dir2.length_squared() < 0.001:
			dir2 = Vector2(0, -1)
		var perp := Vector2(-dir2.y, dir2.x)
		var tip := pp + dir2 * 14.0
		var left := pp - dir2 * 7.0 + perp * 7.0
		var right := pp - dir2 * 7.0 - perp * 7.0
		map_canvas.draw_circle(pp, 14.0, Color(0.20, 0.98, 0.52, 0.25))
		map_canvas.draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(0.15, 0.96, 0.48, 1.0))
		map_canvas.draw_polyline(PackedVector2Array([tip, left, right, tip]), Color(0.05, 0.20, 0.10, 1.0), 1.8)


func _on_canvas_gui_input(event: InputEvent) -> void:
	var tap_pos := Vector2.ZERO
	var is_right_click := false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			is_right_click = true
		elif mb.button_index != MOUSE_BUTTON_LEFT:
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
		_set_custom_nav_at_canvas(tap_pos, "自定义导航点")
		return

	# 先检测是否点中了某个地标（移动端触控放宽至 44px，键鼠 24px）
	var hit_lm := ""
	var best_d := 44.0 if OS.has_feature("android") else 24.0
	for lm in SceneManager.get_all_fast_travel_landmarks():
		if not (lm is Dictionary):
			continue
		var d := lm as Dictionary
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
		if is_double and GameState.is_landmark_unlocked(hit_lm):
			_on_teleport_pressed()
		elif AudioBus != null:
			AudioBus.play_sfx("ui_click", -7.0)
	else:
		_set_custom_nav_at_canvas(tap_pos, "地图标点")


func _set_custom_nav_at_canvas(cpos: Vector2, label: String) -> void:
	var wpos := canvas_to_world(cpos)
	_custom_nav_world = wpos
	_has_custom_nav = true
	var hud := _find_hud()
	if hud != null and hud.has_method("set_custom_waypoint"):
		hud.call("set_custom_waypoint", wpos, label)
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("set_waypoint_beacon"):
		cur.call("set_waypoint_beacon", wpos)
	_refresh_buttons()
	if map_canvas != null:
		map_canvas.queue_redraw()


func _refresh_buttons() -> void:
	var has_sel := not _selected_landmark_id.is_empty()
	var unlocked := has_sel and GameState.is_landmark_unlocked(_selected_landmark_id)
	var lm := SceneManager.get_fast_travel_target(_selected_landmark_id) if has_sel else {}
	var lm_name := str(lm.get("name", ""))

	if btn_teleport != null:
		btn_teleport.disabled = not unlocked
		btn_teleport.text = ("🚀 传送至 %s" % lm_name) if unlocked else ("未探索 (走近即可解锁)" if has_sel else "🚀 请先点击地标")
	if btn_navigate != null:
		btn_navigate.disabled = not has_sel
		btn_navigate.text = ("🧭 导航至 %s" % lm_name) if has_sel else "🧭 设为导航"
	if btn_clear_nav != null:
		btn_clear_nav.disabled = not _has_custom_nav

	if info_label != null:
		if has_sel:
			info_label.text = "%s · %s（左键点击地图任意位置可设导航 · 双击已解锁地标直接传送）" % [lm_name, str(lm.get("subtitle", ""))]
		else:
			info_label.text = "绿点为你的实时位置与朝向 · 点击任意位置设置导航点 · 点击地标可传送或导航"


func _on_teleport_pressed() -> void:
	if _selected_landmark_id.is_empty() or not GameState.is_landmark_unlocked(_selected_landmark_id):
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
	var hud := _find_hud()
	if hud != null and hud.has_method("set_custom_waypoint"):
		hud.call("set_custom_waypoint", wpos, str(lm.get("name", "目标地点")))
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("set_waypoint_beacon"):
		cur.call("set_waypoint_beacon", wpos)
	_refresh_buttons()


func _on_summon_vehicle_pressed() -> void:
	var cur := get_tree().current_scene
	_on_close_pressed()
	if cur != null and cur.has_method("summon_nearest_vehicle"):
		cur.call("summon_nearest_vehicle")


func _on_clear_nav_pressed() -> void:
	_has_custom_nav = false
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
