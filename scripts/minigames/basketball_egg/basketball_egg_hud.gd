## 校园篮球场「坤坤」1v1 投篮极简运动风 HUD（BasketballEggHud）
##
## 默认全隐藏，仅在对决进行或结算卡片展示时显示。
## 含记分牌（玩家 vs 坤坤）、60s 倒计时、带绿色甜点区的蓄力条、空心/打铁弹窗、
## 坤坤彩蛋台词字幕、徽章结算卡片与触屏友好的「长按蓄力投篮」「退出」按钮。
class_name BasketballEggHud
extends CanvasLayer

var _controller: BasketballDuelController = null

var _root: Control = null
var _playing_layer: Control = null
var _score_player_label: Label = null
var _score_kunkun_label: Label = null
var _timer_label: Label = null
var _mode_button: Button = null
var _exit_button: Button = null

var _charge_panel: PanelContainer = null
var _charge_track: Control = null
var _green_zone_rect: ColorRect = null
var _make_zone_rect: ColorRect = null
var _charge_fill: ColorRect = null
var _charge_needle: ColorRect = null
var _charge_hint_label: Label = null

var _shoot_button: Button = null

var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0

var _quip_panel: PanelContainer = null
var _quip_label: Label = null
var _quip_timer: float = 0.0

var _result_panel: PanelContainer = null
var _result_title_label: Label = null
var _result_score_label: Label = null
var _result_detail_label: Label = null
var _result_badge_label: Label = null
var _rematch_button: Button = null
var _close_button: Button = null


func _ready() -> void:
	layer = 16
	_build_ui()
	_refresh_visibility()


func bind_controller(controller: BasketballDuelController) -> void:
	_controller = controller
	if _controller == null:
		return
	if not _controller.duel_state_changed.is_connected(_on_duel_state_changed):
		_controller.duel_state_changed.connect(_on_duel_state_changed)
	if not _controller.score_updated.is_connected(_on_score_updated):
		_controller.score_updated.connect(_on_score_updated)
	if not _controller.charge_updated.is_connected(_on_charge_updated):
		_controller.charge_updated.connect(_on_charge_updated)
	if not _controller.shot_evaluated.is_connected(_on_shot_evaluated):
		_controller.shot_evaluated.connect(_on_shot_evaluated)
	if not _controller.quip_triggered.is_connected(_on_quip_triggered):
		_controller.quip_triggered.connect(_on_quip_triggered)
	if not _controller.duel_finished.is_connected(_on_duel_finished):
		_controller.duel_finished.connect(_on_duel_finished)
	if not _controller.duel_cancelled.is_connected(_on_duel_cancelled):
		_controller.duel_cancelled.connect(_on_duel_cancelled)
	_sync_zone_visuals()
	_refresh_visibility()


func _unhandled_input(event: InputEvent) -> void:
	if _controller == null or not _controller.is_duel_active():
		return
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.echo:
			return
		if key_ev.keycode == KEY_SPACE or key_ev.keycode == KEY_E:
			if key_ev.pressed:
				_controller.begin_charge()
			else:
				if _controller.is_charging():
					_controller.release_shot()
			get_viewport().set_input_as_handled()
		elif key_ev.pressed and (key_ev.keycode == KEY_Q or key_ev.keycode == KEY_TAB):
			_controller.toggle_three_point_mode()
			get_viewport().set_input_as_handled()
		elif key_ev.pressed and key_ev.keycode == KEY_ESCAPE:
			_controller.cancel_duel()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
	if _quip_timer > 0.0:
		_quip_timer -= delta
		if _quip_timer <= 0.0 and _quip_panel != null:
			_quip_panel.visible = false


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_playing_layer = Control.new()
	_playing_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_playing_layer)

	_build_scoreboard(_playing_layer)
	_build_exit_button(_playing_layer)
	_build_toast(_playing_layer)
	_build_quip_bar(_playing_layer)
	_build_charge_gauge(_playing_layer)
	_build_touch_shoot_button(_playing_layer)
	_build_result_card(_root)


func _make_card_style(bg: Color, border: Color, radius: int = 12, border_w: int = 2) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_w)
	style.set_corner_radius_all(radius)
	return style


func _build_scoreboard(parent: Control) -> void:
	var board: PanelContainer = PanelContainer.new()
	board.anchor_left = 0.5
	board.anchor_right = 0.5
	board.offset_left = -225.0
	board.offset_right = 225.0
	board.offset_top = 20.0
	board.offset_bottom = 94.0
	board.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.11, 0.16, 0.90), Color(0.96, 0.56, 0.14, 0.95), 14, 2))
	parent.add_child(board)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	board.add_child(margin)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	margin.add_child(row)

	_score_player_label = Label.new()
	_score_player_label.text = "玩家  0"
	_score_player_label.add_theme_font_size_override("font_size", 24)
	_score_player_label.add_theme_color_override("font_color", Color(0.42, 0.92, 0.68, 1.0))
	row.add_child(_score_player_label)

	var center_box: VBoxContainer = VBoxContainer.new()
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 1)
	row.add_child(center_box)

	_timer_label = Label.new()
	_timer_label.text = "60.0s"
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 22)
	_timer_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.40, 1.0))
	center_box.add_child(_timer_label)

	var tag_lbl: Label = Label.new()
	tag_lbl.text = "1v1 投篮"
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_lbl.add_theme_font_size_override("font_size", 11)
	tag_lbl.add_theme_color_override("font_color", Color(0.86, 0.88, 0.92, 0.80))
	center_box.add_child(tag_lbl)

	_score_kunkun_label = Label.new()
	_score_kunkun_label.text = "0  坤坤"
	_score_kunkun_label.add_theme_font_size_override("font_size", 24)
	_score_kunkun_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.28, 1.0))
	row.add_child(_score_kunkun_label)

	_mode_button = Button.new()
	_mode_button.text = PlatformProfile.format_hint("中投 (2分) · Q切换", "中投 (2分) · 点此切换")
	_mode_button.anchor_left = 0.5
	_mode_button.anchor_right = 0.5
	_mode_button.offset_left = -125.0 if PlatformProfile.is_mobile() else -95.0
	_mode_button.offset_right = 125.0 if PlatformProfile.is_mobile() else 95.0
	_mode_button.offset_top = 104.0
	_mode_button.offset_bottom = 152.0 if PlatformProfile.is_mobile() else 138.0
	_mode_button.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(14))
	_mode_button.pressed.connect(_on_mode_button_pressed)
	parent.add_child(_mode_button)


func _build_exit_button(parent: Control) -> void:
	_exit_button = Button.new()
	_exit_button.text = "退出"
	_exit_button.anchor_left = 1.0
	_exit_button.anchor_right = 1.0
	_exit_button.offset_left = -126.0
	_exit_button.offset_right = -24.0
	_exit_button.offset_top = 24.0
	_exit_button.offset_bottom = 70.0
	_exit_button.add_theme_font_size_override("font_size", 18)
	_exit_button.pressed.connect(_on_exit_pressed)
	parent.add_child(_exit_button)


func _build_toast(parent: Control) -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -190.0
	_toast_panel.offset_right = 190.0
	_toast_panel.offset_top = 152.0
	_toast_panel.offset_bottom = 204.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_toast_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.10, 0.12, 0.15, 0.88), Color(1.0, 0.78, 0.25, 0.90), 10, 2))
	parent.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 22)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55, 1.0))
	_toast_panel.add_child(_toast_label)


func _build_quip_bar(parent: Control) -> void:
	_quip_panel = PanelContainer.new()
	_quip_panel.anchor_left = 0.5
	_quip_panel.anchor_right = 0.5
	_quip_panel.anchor_top = 1.0
	_quip_panel.anchor_bottom = 1.0
	_quip_panel.offset_left = -280.0
	_quip_panel.offset_right = 280.0
	_quip_panel.offset_top = -182.0
	_quip_panel.offset_bottom = -138.0
	_quip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quip_panel.visible = false
	_quip_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.08, 0.12, 0.84), Color(0.95, 0.65, 0.28, 0.70), 10, 1))
	parent.add_child(_quip_panel)

	_quip_label = Label.new()
	_quip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_quip_label.add_theme_font_size_override("font_size", 16)
	_quip_label.add_theme_color_override("font_color", Color(0.98, 0.92, 0.80, 0.98))
	_quip_panel.add_child(_quip_label)


func _build_charge_gauge(parent: Control) -> void:
	_charge_panel = PanelContainer.new()
	_charge_panel.anchor_left = 0.5
	_charge_panel.anchor_right = 0.5
	_charge_panel.anchor_top = 1.0
	_charge_panel.anchor_bottom = 1.0
	_charge_panel.offset_left = -220.0
	_charge_panel.offset_right = 220.0
	_charge_panel.offset_top = -124.0
	_charge_panel.offset_bottom = -42.0
	_charge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_charge_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.07, 0.09, 0.13, 0.90), Color(0.90, 0.92, 0.96, 0.35), 12, 1))
	parent.add_child(_charge_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_charge_panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	_charge_hint_label = Label.new()
	_charge_hint_label.text = PlatformProfile.format_hint("长按空格 / 按钮蓄力，在绿色甜点区松手触发完美空心！", "长按右侧橙色按钮蓄力，绿区松手完美空心！")
	_charge_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_charge_hint_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_charge_hint_label.add_theme_color_override("font_color", Color(0.90, 0.94, 0.92, 0.92))
	vbox.add_child(_charge_hint_label)

	_charge_track = Control.new()
	_charge_track.custom_minimum_size = Vector2(396.0, 26.0)
	vbox.add_child(_charge_track)

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.16, 0.18, 0.22, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_charge_track.add_child(bg)

	_make_zone_rect = ColorRect.new()
	_make_zone_rect.color = Color(0.95, 0.68, 0.22, 0.55)
	_make_zone_rect.anchor_top = 0.0
	_make_zone_rect.anchor_bottom = 1.0
	_charge_track.add_child(_make_zone_rect)

	_green_zone_rect = ColorRect.new()
	_green_zone_rect.color = Color(0.18, 0.86, 0.42, 0.92)
	_green_zone_rect.anchor_top = 0.0
	_green_zone_rect.anchor_bottom = 1.0
	_charge_track.add_child(_green_zone_rect)

	_charge_fill = ColorRect.new()
	_charge_fill.color = Color(1.0, 0.96, 0.85, 0.28)
	_charge_fill.anchor_top = 0.0
	_charge_fill.anchor_bottom = 1.0
	_charge_fill.anchor_left = 0.0
	_charge_fill.anchor_right = 0.0
	_charge_track.add_child(_charge_fill)

	_charge_needle = ColorRect.new()
	_charge_needle.color = Color(1.0, 1.0, 1.0, 1.0)
	_charge_needle.custom_minimum_size = Vector2(6.0, 32.0)
	_charge_needle.offset_left = -3.0
	_charge_needle.offset_right = 3.0
	_charge_needle.offset_top = -3.0
	_charge_needle.offset_bottom = 29.0
	_charge_needle.anchor_left = 0.0
	_charge_needle.anchor_right = 0.0
	_charge_track.add_child(_charge_needle)

	_sync_zone_visuals()


func _build_touch_shoot_button(parent: Control) -> void:
	_shoot_button = Button.new()
	_shoot_button.text = "长按蓄力投篮"
	_shoot_button.anchor_left = 1.0
	_shoot_button.anchor_right = 1.0
	_shoot_button.anchor_top = 1.0
	_shoot_button.anchor_bottom = 1.0
	_shoot_button.offset_left = -268.0 if PlatformProfile.is_mobile() else -224.0
	_shoot_button.offset_right = -30.0
	_shoot_button.offset_top = -156.0 if PlatformProfile.is_mobile() else -132.0
	_shoot_button.offset_bottom = -44.0
	_shoot_button.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(22))
	_shoot_button.add_theme_stylebox_override("normal", _make_card_style(Color(0.92, 0.44, 0.12, 0.94), Color(1.0, 0.86, 0.48, 0.95), 18, 2))
	_shoot_button.add_theme_stylebox_override("pressed", _make_card_style(Color(0.20, 0.78, 0.40, 0.96), Color(0.92, 1.0, 0.85, 1.0), 18, 3))
	_shoot_button.button_down.connect(_on_shoot_button_down)
	_shoot_button.button_up.connect(_on_shoot_button_up)
	parent.add_child(_shoot_button)


func _build_result_card(parent: Control) -> void:
	_result_panel = PanelContainer.new()
	_result_panel.anchor_left = 0.5
	_result_panel.anchor_right = 0.5
	_result_panel.anchor_top = 0.5
	_result_panel.anchor_bottom = 0.5
	_result_panel.offset_left = -260.0
	_result_panel.offset_right = 260.0
	_result_panel.offset_top = -180.0
	_result_panel.offset_bottom = 180.0
	_result_panel.visible = false
	_result_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.10, 0.15, 0.96), Color(0.98, 0.62, 0.16, 1.0), 18, 3))
	parent.add_child(_result_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	_result_panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	_result_title_label = Label.new()
	_result_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title_label.add_theme_font_size_override("font_size", 32)
	_result_title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34, 1.0))
	vbox.add_child(_result_title_label)

	_result_score_label = Label.new()
	_result_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_score_label.add_theme_font_size_override("font_size", 26)
	_result_score_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98, 1.0))
	vbox.add_child(_result_score_label)

	_result_detail_label = Label.new()
	_result_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_detail_label.add_theme_font_size_override("font_size", 16)
	_result_detail_label.add_theme_color_override("font_color", Color(0.82, 0.86, 0.90, 0.95))
	vbox.add_child(_result_detail_label)

	_result_badge_label = Label.new()
	_result_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_badge_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_badge_label.add_theme_font_size_override("font_size", 17)
	_result_badge_label.add_theme_color_override("font_color", Color(0.38, 0.96, 0.56, 1.0))
	vbox.add_child(_result_badge_label)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	_rematch_button = Button.new()
	_rematch_button.text = "再来一局"
	_rematch_button.custom_minimum_size = Vector2(150.0, 48.0)
	_rematch_button.add_theme_font_size_override("font_size", 18)
	_rematch_button.pressed.connect(_on_rematch_pressed)
	btn_row.add_child(_rematch_button)

	_close_button = Button.new()
	_close_button.text = "返回校园"
	_close_button.custom_minimum_size = Vector2(150.0, 48.0)
	_close_button.add_theme_font_size_override("font_size", 18)
	_close_button.pressed.connect(_on_exit_pressed)
	btn_row.add_child(_close_button)


func _sync_zone_visuals() -> void:
	if _controller == null or _make_zone_rect == null or _green_zone_rect == null:
		return
	var mw: Vector2 = _controller.get_make_window()
	var gz: Vector2 = _controller.get_green_zone()
	_make_zone_rect.anchor_left = clampf(mw.x, 0.0, 1.0)
	_make_zone_rect.anchor_right = clampf(mw.y, 0.0, 1.0)
	_green_zone_rect.anchor_left = clampf(gz.x, 0.0, 1.0)
	_green_zone_rect.anchor_right = clampf(gz.y, 0.0, 1.0)


func _refresh_visibility() -> void:
	if _playing_layer == null or _result_panel == null:
		return
	if _controller == null:
		_playing_layer.visible = false
		_result_panel.visible = false
		return
	_playing_layer.visible = _controller.state == BasketballDuelController.STATE_PLAYING
	_result_panel.visible = _controller.state == BasketballDuelController.STATE_FINISHED


func _on_duel_state_changed(_new_state: String) -> void:
	_sync_zone_visuals()
	_refresh_visibility()


func _on_score_updated(p_score: int, k_score: int, remaining: float) -> void:
	if _score_player_label != null:
		_score_player_label.text = "玩家  %d" % p_score
	if _score_kunkun_label != null:
		_score_kunkun_label.text = "%d  坤坤" % k_score
	if _timer_label != null:
		_timer_label.text = "%.1fs" % maxf(0.0, remaining)


func _on_charge_updated(charge_01: float, _charging: bool, is_three: bool) -> void:
	var c: float = clampf(charge_01, 0.0, 1.0)
	if _charge_fill != null:
		_charge_fill.anchor_right = c
	if _charge_needle != null:
		_charge_needle.anchor_left = c
		_charge_needle.anchor_right = c
	if _mode_button != null:
		_mode_button.text = PlatformProfile.format_hint("三分线 (3分) · Q切换", "三分线 (3分) · 点此切换") if is_three else PlatformProfile.format_hint("中投 (2分) · Q切换", "中投 (2分) · 点此切换")


func _on_shot_evaluated(_shooter: String, made: bool, swish: bool, _points: int, label: String) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = label
	if swish:
		_toast_label.add_theme_color_override("font_color", Color(0.32, 1.0, 0.56, 1.0))
	elif made:
		_toast_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42, 1.0))
	else:
		_toast_label.add_theme_color_override("font_color", Color(1.0, 0.52, 0.42, 1.0))
	_toast_panel.visible = true
	_toast_timer = 1.65


func _on_quip_triggered(speaker: String, text: String) -> void:
	if _quip_panel == null or _quip_label == null:
		return
	_quip_label.text = "%s：“%s”" % [speaker, text]
	_quip_panel.visible = true
	_quip_timer = 3.2


func _on_duel_finished(result: Dictionary) -> void:
	if _result_panel == null:
		return
	var winner: String = str(result.get("winner", "draw"))
	var p_score: int = int(result.get("player_score", 0))
	var k_score: int = int(result.get("kunkun_score", 0))
	var swishes: int = int(result.get("perfect_swishes", 0))
	var high: int = int(result.get("high_score", 0))
	var badge_name: String = str(result.get("badge_name", "练习两年半纪念篮球徽章"))
	var newly_unlocked: bool = bool(result.get("newly_unlocked", false))
	var badge_unlocked: bool = bool(result.get("badge_unlocked", false))

	if winner == "player":
		_result_title_label.text = "胜利！称霸校园球场"
		_result_title_label.add_theme_color_override("font_color", Color(0.36, 0.98, 0.58, 1.0))
	elif winner == "kunkun":
		_result_title_label.text = "惜败 · 坤坤守擂成功"
		_result_title_label.add_theme_color_override("font_color", Color(1.0, 0.58, 0.34, 1.0))
	else:
		_result_title_label.text = "平局 · 棋逢对手"
		_result_title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42, 1.0))

	_result_score_label.text = "玩家  %d  :  %d  坤坤" % [p_score, k_score]
	_result_detail_label.text = "完美空心 %d 次  |  历史最高 %d 分" % [swishes, high]

	if newly_unlocked:
		_result_badge_label.text = "★ 新解锁徽章：《%s》 ★" % badge_name
		_result_badge_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.60, 1.0))
	elif badge_unlocked:
		_result_badge_label.text = "已持有徽章：《%s》" % badge_name
		_result_badge_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42, 1.0))
	else:
		_result_badge_label.text = "击败坤坤即可解锁《%s》" % badge_name
		_result_badge_label.add_theme_color_override("font_color", Color(0.76, 0.80, 0.86, 0.88))

	_refresh_visibility()


func _on_duel_cancelled() -> void:
	_refresh_visibility()


func _on_shoot_button_down() -> void:
	if _controller != null:
		_controller.begin_charge()


func _on_shoot_button_up() -> void:
	if _controller != null and _controller.is_charging():
		_controller.release_shot()


func _on_mode_button_pressed() -> void:
	if _controller != null:
		_controller.toggle_three_point_mode()


func _on_rematch_pressed() -> void:
	if _controller != null:
		_controller.start_duel()


func _on_exit_pressed() -> void:
	if _controller != null:
		_controller.cancel_duel()
