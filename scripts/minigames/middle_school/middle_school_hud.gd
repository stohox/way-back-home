## 张塝中学极简 HUD（MiddleSchoolHud）
##
## 默认全部隐藏；仅在进行乒乓球对拉节奏游戏或查看 Story B 未寄信/回忆卡片时显示。
class_name MiddleSchoolHud
extends CanvasLayer

signal swing_requested()
signal pingpong_close_requested()
signal story_card_closed()

var _pingpong: PingpongMinigame = null
var _pp_panel: PanelContainer = null
var _pp_stats_label: Label = null
var _pp_quality_label: Label = null
var _pp_track: Control = null
var _pp_sweet_rect: ColorRect = null
var _pp_ball_rect: ColorRect = null
var _swing_btn: Button = null
var _pp_close_btn: Button = null

var _story_panel: PanelContainer = null
var _story_header: Label = null
var _story_title: Label = null
var _story_body: Label = null
var _story_hint: Label = null
var _story_close_btn: Button = null


func _ready() -> void:
	layer = 15
	_build_ui()
	hide_all()


func bind_pingpong(pp: PingpongMinigame) -> void:
	_pingpong = pp
	if _pingpong == null:
		return
	if not _pingpong.rally_started.is_connected(_on_rally_started):
		_pingpong.rally_started.connect(_on_rally_started)
	if not _pingpong.ball_updated.is_connected(_on_ball_updated):
		_pingpong.ball_updated.connect(_on_ball_updated)
	if not _pingpong.hit_result.is_connected(_on_hit_result):
		_pingpong.hit_result.connect(_on_hit_result)
	if not _pingpong.rally_ended.is_connected(_on_rally_ended):
		_pingpong.rally_ended.connect(_on_rally_ended)


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 乒乓球节奏条面板
	_pp_panel = PanelContainer.new()
	_pp_panel.anchor_left = 0.5
	_pp_panel.anchor_right = 0.5
	_pp_panel.anchor_top = 1.0
	_pp_panel.anchor_bottom = 1.0
	_pp_panel.offset_left = -240.0
	_pp_panel.offset_right = 240.0
	_pp_panel.offset_top = -188.0
	_pp_panel.offset_bottom = -36.0
	_pp_panel.visible = false
	root.add_child(_pp_panel)

	var pm := MarginContainer.new()
	pm.add_theme_constant_override("margin_left", 16)
	pm.add_theme_constant_override("margin_right", 16)
	pm.add_theme_constant_override("margin_top", 12)
	pm.add_theme_constant_override("margin_bottom", 12)
	_pp_panel.add_child(pm)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	pm.add_child(pv)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	pv.add_child(top_row)

	_pp_stats_label = Label.new()
	_pp_stats_label.text = "连击：0 · 最佳：0"
	_pp_stats_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(16))
	_pp_stats_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.60, 1.0))
	top_row.add_child(_pp_stats_label)

	_pp_quality_label = Label.new()
	_pp_quality_label.text = ""
	_pp_quality_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	top_row.add_child(_pp_quality_label)

	_pp_track = Control.new()
	_pp_track.custom_minimum_size = Vector2(420.0, 42.0 if PlatformProfile.is_mobile() else 26.0)
	_pp_track.mouse_filter = Control.MOUSE_FILTER_STOP
	_pp_track.gui_input.connect(func(ev: InputEvent) -> void:
		if (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed) or (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
			swing_requested.emit()
	)
	pv.add_child(_pp_track)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.14, 0.18, 0.24, 0.92)
	_pp_track.add_child(bg)

	_pp_sweet_rect = ColorRect.new()
	_pp_sweet_rect.color = Color(0.28, 0.84, 0.44, 0.72)
	_pp_sweet_rect.position = Vector2(142.0, 2.0)
	_pp_sweet_rect.size = Vector2(134.0, 22.0)
	_pp_track.add_child(_pp_sweet_rect)

	_pp_ball_rect = ColorRect.new()
	_pp_ball_rect.color = Color(1.0, 0.66, 0.18, 1.0)
	_pp_ball_rect.position = Vector2(0.0, 3.0)
	_pp_ball_rect.size = Vector2(20.0, 20.0)
	_pp_track.add_child(_pp_ball_rect)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 18)
	pv.add_child(btn_row)

	_swing_btn = Button.new()
	_swing_btn.text = PlatformProfile.format_hint("挥拍击球 (Space)", "挥拍击球")
	_swing_btn.custom_minimum_size = Vector2(200.0 if PlatformProfile.is_mobile() else 150.0, PlatformProfile.min_touch_height(36.0, 56.0))
	_swing_btn.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(16))
	_swing_btn.pressed.connect(func() -> void:
		swing_requested.emit()
	)
	btn_row.add_child(_swing_btn)

	_pp_close_btn = Button.new()
	_pp_close_btn.text = "退出"
	_pp_close_btn.custom_minimum_size = Vector2(108.0 if PlatformProfile.is_mobile() else 76.0, PlatformProfile.min_touch_height(36.0, 56.0))
	_pp_close_btn.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	_pp_close_btn.pressed.connect(func() -> void:
		pingpong_close_requested.emit()
	)
	btn_row.add_child(_pp_close_btn)

	# Story B 信件 / 回忆卡片
	_story_panel = PanelContainer.new()
	_story_panel.anchor_left = 0.5
	_story_panel.anchor_right = 0.5
	_story_panel.anchor_top = 0.5
	_story_panel.anchor_bottom = 0.5
	_story_panel.offset_left = -270.0
	_story_panel.offset_right = 270.0
	_story_panel.offset_top = -125.0
	_story_panel.offset_bottom = 125.0
	_story_panel.visible = false
	root.add_child(_story_panel)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 22)
	sm.add_theme_constant_override("margin_right", 22)
	sm.add_theme_constant_override("margin_top", 18)
	sm.add_theme_constant_override("margin_bottom", 18)
	_story_panel.add_child(sm)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	sm.add_child(sv)

	_story_header = Label.new()
	_story_header.add_theme_font_size_override("font_size", 13)
	_story_header.add_theme_color_override("font_color", Color(0.96, 0.78, 0.44, 0.94))
	sv.add_child(_story_header)

	_story_title = Label.new()
	_story_title.add_theme_font_size_override("font_size", 19)
	_story_title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.86, 1.0))
	sv.add_child(_story_title)

	_story_body = Label.new()
	_story_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story_body.add_theme_font_size_override("font_size", 15)
	_story_body.add_theme_color_override("font_color", Color(0.94, 0.92, 0.86, 0.96))
	sv.add_child(_story_body)

	_story_hint = Label.new()
	_story_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story_hint.add_theme_font_size_override("font_size", 13)
	_story_hint.add_theme_color_override("font_color", Color(0.70, 0.88, 1.0, 0.90))
	sv.add_child(_story_hint)

	_story_close_btn = Button.new()
	_story_close_btn.text = "收起信纸"
	_story_close_btn.pressed.connect(func() -> void:
		_story_panel.visible = false
		story_card_closed.emit()
	)
	sv.add_child(_story_close_btn)


func hide_all() -> void:
	if _pp_panel != null:
		_pp_panel.visible = false
	if _story_panel != null:
		_story_panel.visible = false


func show_story_card(header: String, title: String, body: String, hint: String = "") -> void:
	if _story_panel == null:
		return
	_story_header.text = header
	_story_title.text = title
	_story_body.text = body
	_story_hint.text = hint
	_story_hint.visible = not hint.is_empty()
	_story_panel.visible = true


func is_any_visible() -> bool:
	return (_pp_panel != null and _pp_panel.visible) or (_story_panel != null and _story_panel.visible)


func _on_rally_started() -> void:
	if _pp_panel != null:
		_pp_panel.visible = true
	if _pp_quality_label != null:
		_pp_quality_label.text = "看准绿区挥拍！"
		_pp_quality_label.add_theme_color_override("font_color", Color(0.84, 0.92, 0.98, 1.0))
	if _pingpong != null and _pp_stats_label != null:
		_pp_stats_label.text = "连击：0 · 最佳：%d" % _pingpong.best_rally


func _on_ball_updated(bpos: float, _speed: float, sweet_center: float, good_win: float) -> void:
	if _pp_track == null or _pp_ball_rect == null or _pp_sweet_rect == null:
		return
	var track_w: float = maxf(200.0, _pp_track.size.x if _pp_track.size.x > 10.0 else _pp_track.custom_minimum_size.x)
	var ball_w: float = _pp_ball_rect.size.x
	_pp_ball_rect.position.x = clampf(bpos * (track_w - ball_w), 0.0, track_w - ball_w)
	var sweet_left: float = clampf(sweet_center - good_win, 0.0, 1.0) * track_w
	var sweet_right: float = clampf(sweet_center + good_win, 0.0, 1.0) * track_w
	_pp_sweet_rect.position.x = sweet_left
	_pp_sweet_rect.size.x = maxf(8.0, sweet_right - sweet_left)


func _on_hit_result(quality: String, rally: int, best: int, _offset: float) -> void:
	if _pp_stats_label != null:
		_pp_stats_label.text = "连击：%d · 最佳：%d" % [rally, best]
	if _pp_quality_label == null:
		return
	match quality:
		"perfect":
			_pp_quality_label.text = "PERFECT! 好球！"
			_pp_quality_label.add_theme_color_override("font_color", Color(0.46, 0.98, 0.62, 1.0))
		"good":
			_pp_quality_label.text = "GOOD! 稳住！"
			_pp_quality_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.42, 1.0))
		_:
			_pp_quality_label.text = "MISS! 漏球了"
			_pp_quality_label.add_theme_color_override("font_color", Color(1.0, 0.44, 0.36, 1.0))


func _on_rally_ended(final_rally: int, best: int, grade: String) -> void:
	if _pp_stats_label != null:
		_pp_stats_label.text = "本局：%d 拍（%s）· 最佳：%d" % [final_rally, grade, best]
