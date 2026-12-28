## 借鉴原神 · 左上角圆形实时小地图 & PC Alt 临时调出鼠标插件（TownMinimapPlugin）
##
## 设计边界（零侵入 player.gd / hud.gd）：
##   - 独立 CanvasLayer（UiTokens.LAYER_MINIMAP = 12）
##   - 实时绘制真实蕲水河 S 弯、主干道/张塝大桥、地标点、任务/导航目标（超出雷达边缘自动钉在圆环）与朝向锥
##   - 点击/轻触小地图直接呼出全屏 TownMapUI（open_town_map）
##   - PC 端按住 Alt 键临时释放鼠标（MOUSE_MODE_VISIBLE）点击小地图或右侧切人栏，松开或失焦自动回收
class_name TownMinimapPlugin
extends Node

const RADAR_RADIUS_WORLD := 150.0
const PC_SIZE := 154.0
const MOBILE_SIZE := 136.0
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

## 张塝镇主要干道折线（世界 X, Z 坐标，对齐 town_chunks.json / 205 省道 / 张塝大桥）
const MAIN_ROADS := [
	[Vector2(-170.0, -20.0), Vector2(-60.0, -14.5), Vector2(40.0, -14.5), Vector2(145.0, -14.5)],
	[Vector2(45.0, -460.0), Vector2(45.0, -260.0), Vector2(45.0, -110.0), Vector2(45.0, 110.0)],
	[Vector2(-118.0, -260.0), Vector2(-118.0, -150.0), Vector2(-60.0, -14.5)],
	[Vector2(110.0, -14.5), Vector2(110.0, 95.0)],
]

var _player: Node3D = null
var _layer: CanvasLayer = null
var _radar_ctrl: _RadarCanvas = null
var _hint_lbl: Label = null
var _click_btn: Button = null
var _alt_unlocked_mouse: bool = false
var _alt_held: bool = false
var _river_baked: PackedVector2Array = PackedVector2Array()
var _landmarks: Array[Dictionary] = []
var _hud_shifted: bool = false


func setup(player_node: Node3D) -> void:
	_player = player_node
	_bake_river_and_landmarks()
	if _layer == null:
		_build_ui()
	call_deferred("_reposition_hud_badges")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_alt_cursor_if_owned()


func _exit_tree() -> void:
	_release_alt_cursor_if_owned()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
		_layer = null


func _bake_river_and_landmarks() -> void:
	var rcurve := Curve2D.new()
	rcurve.bake_interval = 14.0
	for i in range(RIVER_CTRL_PTS.size()):
		var prev_p: Vector2 = RIVER_CTRL_PTS[maxi(0, i - 1)]
		var next_p: Vector2 = RIVER_CTRL_PTS[mini(RIVER_CTRL_PTS.size() - 1, i + 1)]
		var t := (next_p - prev_p) * 0.25 if (i > 0 and i < RIVER_CTRL_PTS.size() - 1) else Vector2.ZERO
		rcurve.add_point(RIVER_CTRL_PTS[i], -t, t)
	_river_baked = rcurve.get_baked_points()

	_landmarks.clear()
	var path := "res://data/fast_travel.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or not (json.data is Dictionary):
		return
	for lm_v in (json.data as Dictionary).get("landmarks", []):
		if not (lm_v is Dictionary):
			continue
		var ld := lm_v as Dictionary
		var pos_d: Dictionary = ld.get("position", {})
		_landmarks.append({
			"id": str(ld.get("id", "")),
			"name": str(ld.get("name", "")),
			"pos": Vector2(float(pos_d.get("x", 0.0)), float(pos_d.get("z", 0.0))),
		})


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "TownMinimapLayer"
	_layer.layer = UiTokens.LAYER_MINIMAP
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	var is_mob := PlatformProfile.is_mobile()
	var sz := MOBILE_SIZE if is_mob else PC_SIZE
	var origin := Vector2(46.0, 16.0) if is_mob else Vector2(24.0, 18.0)

	_radar_ctrl = _RadarCanvas.new()
	_radar_ctrl.name = "MinimapRadarCanvas"
	_radar_ctrl.position = origin
	_radar_ctrl.size = Vector2(sz, sz)
	_radar_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar_ctrl.setup_data(_river_baked, _landmarks)
	_layer.add_child(_radar_ctrl)

	# 透明圆形热区按钮（点击小地图直开全屏交互地图）
	_click_btn = Button.new()
	_click_btn.name = "MinimapClickTarget"
	_click_btn.position = origin
	_click_btn.size = Vector2(sz, sz)
	_click_btn.flat = true
	_click_btn.focus_mode = Control.FOCUS_NONE
	_click_btn.tooltip_text = "点击打开张塝镇全屏地图（M）"
	_click_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty_sb := StyleBoxEmpty.new()
	_click_btn.add_theme_stylebox_override("normal", empty_sb)
	_click_btn.add_theme_stylebox_override("hover", UiTokens.make_stylebox(Color(1, 1, 1, 0.08), UiTokens.BRASS_BORDER_BRIGHT, int(sz * 0.5), 2, 0, 0))
	_click_btn.add_theme_stylebox_override("pressed", UiTokens.make_stylebox(UiTokens.GOLD_ACTIVE_BG, UiTokens.BRASS_BORDER_BRIGHT, int(sz * 0.5), 2, 0, 0))
	_click_btn.pressed.connect(_on_minimap_clicked)
	_layer.add_child(_click_btn)

	# 桌面端 Alt 提示小条（仅非移动端显示）
	_hint_lbl = Label.new()
	_hint_lbl.name = "MinimapAltHint"
	_hint_lbl.position = Vector2(origin.x, origin.y + sz + 2.0)
	_hint_lbl.size = Vector2(sz + 40.0, 20.0)
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if not is_mob else HORIZONTAL_ALIGNMENT_LEFT
	_hint_lbl.add_theme_font_size_override("font_size", 11 if not is_mob else 12)
	_hint_lbl.add_theme_color_override("font_color", UiTokens.PAPER_DIM)
	UiTokens.apply_text_shadow(_hint_lbl, 0.90)
	_hint_lbl.text = "点地图开全图 (M)" if is_mob else "[Alt] 鼠标 · 点开全图 (M)"
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_hint_lbl)


func _reposition_hud_badges() -> void:
	## 若存在主 HUD，把左上角地名/任务卡平滑下移至小地图正下方，避免重叠
	if _hud_shifted:
		return
	var hud := _find_hud()
	if hud == null:
		return
	var is_mob := PlatformProfile.is_mobile()
	var sz := MOBILE_SIZE if is_mob else PC_SIZE
	var top_below := (16.0 if is_mob else 18.0) + sz + 22.0
	var left_x := 46.0 if is_mob else 24.0

	var era_badge := hud.get_node_or_null("Root/EraBadge") as Label
	if era_badge != null:
		era_badge.offset_left = left_x
		era_badge.offset_top = top_below
		era_badge.offset_right = left_x + 320.0
		era_badge.offset_bottom = top_below + 34.0
		era_badge.add_theme_font_size_override("font_size", 19 if not is_mob else 21)

	if is_mob:
		var mem_badge := hud.get_node_or_null("Root/MemoryBadge") as Label
		if mem_badge != null:
			mem_badge.offset_left = left_x
			mem_badge.offset_top = top_below + 34.0
			mem_badge.offset_right = left_x + 320.0
			mem_badge.offset_bottom = top_below + 60.0

	var quest_panel := hud.get_node_or_null("Root/QuestTrackerPanel") as Control
	if quest_panel != null:
		var q_top := top_below + (64.0 if is_mob else 36.0)
		quest_panel.offset_left = left_x
		quest_panel.offset_top = q_top
		quest_panel.offset_right = left_x + 310.0
		quest_panel.offset_bottom = q_top + 74.0
		if quest_panel is PanelContainer:
			(quest_panel as PanelContainer).add_theme_stylebox_override("panel", UiTokens.make_hud_capsule(10))

	_hud_shifted = true


func _input(event: InputEvent) -> void:
	if OS.has_feature("android"):
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.physical_keycode == KEY_ALT or ke.keycode == KEY_ALT:
			if ke.pressed and not ke.echo:
				_alt_held = true
				_try_engage_alt_cursor()
			elif not ke.pressed:
				_alt_held = false
				_release_alt_cursor_if_owned()


func _try_engage_alt_cursor() -> void:
	if _is_blocked_by_ui():
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_alt_unlocked_mouse = true
		if _hint_lbl != null:
			_hint_lbl.text = "● 鼠标已调出：点击地图 / 切人"
			_hint_lbl.add_theme_color_override("font_color", UiTokens.BRASS_BORDER_BRIGHT)


func _release_alt_cursor_if_owned() -> void:
	if not _alt_unlocked_mouse:
		return
	_alt_unlocked_mouse = false
	if _hint_lbl != null:
		_hint_lbl.text = "[Alt] 鼠标 · 点开全图 (M)"
		_hint_lbl.add_theme_color_override("font_color", UiTokens.PAPER_DIM)
	if not OS.has_feature("android") and not _is_blocked_by_ui():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_alt_cursor_active() -> bool:
	return _alt_unlocked_mouse


func _on_minimap_clicked() -> void:
	var hud := _find_hud()
	if hud == null:
		return
	if EraController != null and EraController.is_transitioning:
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	if hud.has_method("open_town_map"):
		# 交由全屏地图接管可见鼠标态
		_alt_unlocked_mouse = false
		if _hint_lbl != null:
			_hint_lbl.text = "[Alt] 鼠标 · 点开全图 (M)"
			_hint_lbl.add_theme_color_override("font_color", UiTokens.PAPER_DIM)
		hud.call("open_town_map")


func _process(_delta: float) -> void:
	if _layer == null:
		return
	var blocked := _is_blocked_by_ui()
	if blocked and _alt_unlocked_mouse:
		_alt_unlocked_mouse = false
	_layer.visible = not blocked
	if not _layer.visible or _radar_ctrl == null:
		return
	var ppos := Vector2.ZERO
	var pyaw := 0.0
	if _player != null and is_instance_valid(_player):
		ppos = Vector2(_player.global_position.x, _player.global_position.z)
		pyaw = _player.global_rotation.y
	var wp_valid := false
	var wp_pos := Vector2.ZERO
	if QuestManager != null and QuestManager.has_method("get_tracked_waypoint"):
		var wp: Dictionary = QuestManager.call("get_tracked_waypoint")
		if not wp.is_empty():
			var pos_v = wp.get("position", wp.get("world_pos", null))
			if pos_v is Vector3:
				wp_valid = true
				wp_pos = Vector2((pos_v as Vector3).x, (pos_v as Vector3).z)
			elif pos_v is Dictionary:
				wp_valid = true
				wp_pos = Vector2(float(pos_v.get("x", 0.0)), float(pos_v.get("z", 0.0)))
	var era_str := EraController.current_era if EraController != null else "2008"
	var boss_respawn := 0.0
	if get_tree() != null and get_tree().current_scene != null:
		var bp := get_tree().current_scene.find_child("QiaoxiWorldBossPlugin", true, false)
		if bp != null and bp.has_method("get_respawn_remaining"):
			boss_respawn = float(bp.call("get_respawn_remaining"))
	_radar_ctrl.update_state(ppos, pyaw, wp_valid, wp_pos, era_str, boss_respawn)


func _is_blocked_by_ui() -> bool:
	if get_tree() != null and get_tree().paused:
		return true
	if DialogueManager != null and DialogueManager.is_active:
		return true
	var hud := _find_hud()
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return true
	if _player != null and is_instance_valid(_player) and _player.get("is_photo_mode") == true:
		return true
	return false


func _find_hud() -> Node:
	if get_tree() == null:
		return null
	var cur := get_tree().current_scene
	if cur != null and cur.has_node("HUD"):
		return cur.get_node("HUD")
	return null


class _RadarCanvas extends Control:
	var _river: PackedVector2Array = PackedVector2Array()
	var _landmarks: Array[Dictionary] = []
	var _player_xz: Vector2 = Vector2.ZERO
	var _player_yaw: float = 0.0
	var _has_wp: bool = false
	var _wp_xz: Vector2 = Vector2.ZERO
	var _era: String = "2008"
	var _boss_respawn_s: float = 0.0

	func setup_data(river_pts: PackedVector2Array, lms: Array[Dictionary]) -> void:
		_river = river_pts
		_landmarks = lms

	func update_state(pos: Vector2, yaw: float, has_wp: bool, wp: Vector2, era: String, boss_respawn_s: float = 0.0) -> void:
		_player_xz = pos
		_player_yaw = yaw
		_has_wp = has_wp
		_wp_xz = wp
		_era = era
		_boss_respawn_s = boss_respawn_s
		queue_redraw()

	func _world_to_radar(wxz: Vector2, center: Vector2, radius: float) -> Vector2:
		var rel := (wxz - _player_xz) / RADAR_RADIUS_WORLD
		return center + rel * radius

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0

		# 1. 圆形底盘（2008 暖翠绿田野感 / 2026 暮色沉青石感）
		var bg_col := Color(0.16, 0.24, 0.18, 0.80) if _era == "2008" else Color(0.11, 0.14, 0.16, 0.82)
		draw_circle(c, r, bg_col)
		draw_circle(c, r * 0.66, Color(1.0, 1.0, 1.0, 0.04))

		# 2. 蕲水河 S 弯（仅绘制落入雷达圆内的线段）
		var river_col := Color(0.24, 0.56, 0.72, 0.86) if _era == "2008" else Color(0.18, 0.44, 0.58, 0.88)
		for i in range(_river.size() - 1):
			var p0 := _world_to_radar(_river[i], c, r - 4.0)
			var p1 := _world_to_radar(_river[i + 1], c, r - 4.0)
			if p0.distance_to(c) <= r - 4.0 and p1.distance_to(c) <= r - 4.0:
				draw_line(p0, p1, river_col, 7.0, true)

		# 3. 主要干道与张塝大桥
		var road_col := Color(0.76, 0.70, 0.58, 0.68) if _era == "2008" else Color(0.62, 0.62, 0.60, 0.70)
		for road in MAIN_ROADS:
			var pts: Array = road
			for i in range(pts.size() - 1):
				var p0 := _world_to_radar(pts[i], c, r - 4.0)
				var p1 := _world_to_radar(pts[i + 1], c, r - 4.0)
				var d0 := p0 - c
				var d1 := p1 - c
				if d0.length() > r - 4.0 and d1.length() > r - 4.0:
					continue
				if d0.length() > r - 4.0:
					p0 = c + d0.normalized() * (r - 4.0)
				if d1.length() > r - 4.0:
					p1 = c + d1.normalized() * (r - 4.0)
				draw_line(p0, p1, road_col, 3.0, true)

		# 4. 地标圆点
		for lm in _landmarks:
			var lp := _world_to_radar(lm["pos"], c, r - 6.0)
			if lp.distance_to(c) <= r - 8.0:
				draw_circle(lp, 3.2, Color(0.95, 0.90, 0.76, 0.88))
				draw_circle(lp, 1.4, Color(0.24, 0.18, 0.12, 0.95))

		# 4.5 桥西地域 Boss 专属霜青双圈图标（位于桥西古渡坪 -100, -60）
		if FeatureFlags.is_enabled("qiaoxi_world_boss"):
			var brel := _world_to_radar(Vector2(-100.0, -60.0), c, r - 6.0) - c
			if brel.length() <= r * 1.6:
				if brel.length() > r - 8.0:
					brel = brel.normalized() * (r - 8.0)
				var bp := c + brel
				var on_cd := _boss_respawn_s > 0.5
				var ring_col := Color(0.55, 0.60, 0.64, 0.72) if on_cd else Color(0.30, 0.94, 1.0, 0.96)
				var core_col := Color(0.64, 0.66, 0.68, 0.72) if on_cd else Color(0.96, 0.90, 0.68, 0.96)
				draw_circle(bp, 6.2, Color(0.08, 0.11, 0.15, 0.90))
				draw_arc(bp, 6.2, 0.0, TAU, 20, ring_col, 1.8, true)
				draw_circle(bp, 2.2, core_col)

		# 5. 任务 / 导航目标金菱形（超出范围时吸附在圆环边缘）
		if _has_wp:
			var wrel := _world_to_radar(_wp_xz, c, r - 6.0) - c
			if wrel.length() > r - 8.0:
				wrel = wrel.normalized() * (r - 8.0)
			var wp := c + wrel
			var diamond := PackedVector2Array([
				wp + Vector2(0, -5.5),
				wp + Vector2(5.5, 0),
				wp + Vector2(0, 5.5),
				wp + Vector2(-5.5, 0),
			])
			draw_colored_polygon(diamond, Color(1.0, 0.84, 0.30, 0.98))

		# 6. 玩家视野锥 + 方向三角箭头
		# Godot -Z 为正前，绕 Y 轴逆时针为正：前向 XZ = (-sin(yaw), -cos(yaw))
		var fwd := Vector2(-sin(_player_yaw), -cos(_player_yaw)).normalized()
		var right := Vector2(-fwd.y, fwd.x)
		var cone := PackedVector2Array([
			c,
			c + (fwd * 0.86 - right * 0.50) * 26.0,
			c + (fwd * 0.86 + right * 0.50) * 26.0,
		])
		draw_colored_polygon(cone, Color(0.97, 0.92, 0.74, 0.20))

		var arrow := PackedVector2Array([
			c + fwd * 8.5,
			c - fwd * 5.5 + right * 5.5,
			c - fwd * 2.5,
			c - fwd * 5.5 - right * 5.5,
		])
		draw_colored_polygon(arrow, UiTokens.PAPER_WHITE)
		draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), Color(0.14, 0.11, 0.08, 0.95), 1.4, true)

		# 7. 旧黄铜外圈与顶部 N 指北标
		draw_arc(c, r, 0.0, TAU, 64, UiTokens.BRASS_BORDER_BRIGHT, 2.2, true)
		draw_arc(c, r + 2.0, 0.0, TAU, 64, Color(0.06, 0.05, 0.04, 0.72), 1.8, true)
		var n_pos := c + Vector2(0.0, -r)
		draw_circle(n_pos, 8.5, Color(0.10, 0.08, 0.06, 0.92))
		draw_arc(n_pos, 8.5, 0.0, TAU, 24, UiTokens.BRASS_BORDER, 1.2, true)
		var font := ThemeDB.fallback_font
		if font != null:
			draw_string(font, n_pos + Vector2(-4.0, 4.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTokens.PAPER_WHITE)
