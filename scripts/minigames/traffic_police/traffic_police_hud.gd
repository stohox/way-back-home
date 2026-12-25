## 2026 乡镇交警极简 HUD（TrafficPoliceHud）
##
## 仅在 2026 年开车时、分数不满 12 或驾照暂扣时显示；2008 年自动彻底隐藏。
class_name TrafficPoliceHud
extends CanvasLayer

var _system: TrafficPoliceSystem = null
var _panel: PanelContainer = null
var _score_label: Label = null
var _speed_label: Label = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	layer = 14
	_build_ui()
	_refresh()


func bind_system(sys: TrafficPoliceSystem) -> void:
	_system = sys
	if _system == null:
		return
	if not _system.points_changed.is_connected(_on_points_changed):
		_system.points_changed.connect(_on_points_changed)
	if not _system.violation_recorded.is_connected(_on_violation):
		_system.violation_recorded.connect(_on_violation)
	if not _system.license_suspended_triggered.is_connected(_on_suspended):
		_system.license_suspended_triggered.connect(_on_suspended)
	if not _system.retake_completed.is_connected(_on_retake):
		_system.retake_completed.connect(_on_retake)
	if not _system.state_changed.is_connected(_on_state_changed):
		_system.state_changed.connect(_on_state_changed)
	_refresh()


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -280.0
	_panel.offset_right = -24.0
	_panel.offset_top = 86.0
	_panel.offset_bottom = 152.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	margin.add_child(vbox)

	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", 16)
	vbox.add_child(_score_label)

	_speed_label = Label.new()
	_speed_label.add_theme_font_size_override("font_size", 13)
	_speed_label.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96, 0.90))
	vbox.add_child(_speed_label)

	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -280.0
	_toast_panel.offset_right = 280.0
	_toast_panel.offset_top = 128.0
	_toast_panel.offset_bottom = 180.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	root.add_child(_toast_panel)

	var tm := MarginContainer.new()
	tm.add_theme_constant_override("margin_left", 16)
	tm.add_theme_constant_override("margin_right", 16)
	tm.add_theme_constant_override("margin_top", 8)
	tm.add_theme_constant_override("margin_bottom", 8)
	_toast_panel.add_child(tm)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.52, 1.0))
	tm.add_child(_toast_label)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
	_refresh()


func _on_points_changed(_pts: int, _max_pts: int, _suspended: bool) -> void:
	_refresh()


func _on_violation(_id: String, _label: String, _pts: int, _fine: int, msg: String) -> void:
	_show_toast(msg, 3.8)


func _on_suspended(msg: String) -> void:
	_show_toast(msg, 4.8)


func _on_retake(_new_pts: int) -> void:
	if _system != null:
		_show_toast(_system.get_retake_message(), 4.2)


func _on_state_changed(_new_state: String) -> void:
	_refresh()


func _show_toast(text: String, duration: float = 3.2) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_timer = duration


func _refresh() -> void:
	if _panel == null or _system == null:
		return
	if _system.current_state == TrafficPoliceSystem.STATE_SUSPENDED:
		_panel.visible = false
		return
	var should_show := _system.is_driving or _system.license_suspended or _system.points_left < _system.max_points
	_panel.visible = should_show
	if not should_show:
		return
	if _system.license_suspended:
		_score_label.text = "驾照已暂扣 · 0/%d 分" % _system.max_points
		_score_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.30, 1.0))
		_speed_label.text = "请回东升驾校找张教练重考科目二"
	else:
		_score_label.text = "驾照分：%d / %d" % [_system.points_left, _system.max_points]
		var col := Color(0.62, 0.94, 0.72, 1.0) if _system.points_left >= 6 else Color(1.0, 0.74, 0.28, 1.0)
		_score_label.add_theme_color_override("font_color", col)
		_speed_label.text = ("车速：%d km/h · 累计罚款 ¥%d" % [roundi(_system.live_speed_kmh), _system.total_fines]) if _system.is_driving else ("累计罚款 ¥%d" % _system.total_fines)
