## 2008 熊孩子「大人警觉星级」极简 HUD 插件（WantedStarsHud）
##
## 默认全隐藏（0 星或 2026 年不占任何屏幕空间），有警觉星级时于右上角显示星级条、
## 当前追捕者提示、消星进度与喜剧“挨训”短提示。
class_name WantedStarsHud
extends CanvasLayer

var _system: WantedStarsSystem = null
var _heist: MelonHeistController = null
var _panel: PanelContainer = null
var _stars_label: Label = null
var _title_label: Label = null
var _alert_label: Label = null
var _heat_bar: ProgressBar = null
var _objective_panel: PanelContainer = null
var _objective_label: Label = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _blink_accum: float = 0.0


func _ready() -> void:
	layer = 14
	_build_ui()
	_refresh_visibility()


func bind_system(sys: WantedStarsSystem) -> void:
	_system = sys
	if _system == null:
		return
	if not _system.stars_changed.is_connected(_on_stars_changed):
		_system.stars_changed.connect(_on_stars_changed)
	if not _system.state_changed.is_connected(_on_state_changed):
		_system.state_changed.connect(_on_state_changed)
	if not _system.mischief_reported.is_connected(_on_mischief_reported):
		_system.mischief_reported.connect(_on_mischief_reported)
	if not _system.safe_zone_changed.is_connected(_on_safe_zone_changed):
		_system.safe_zone_changed.connect(_on_safe_zone_changed)
	if not _system.player_caught.is_connected(_on_player_caught):
		_system.player_caught.connect(_on_player_caught)
	if not _system.escaped.is_connected(_on_escaped):
		_system.escaped.connect(_on_escaped)
	if not _system.custom_notice.is_connected(_on_custom_notice):
		_system.custom_notice.connect(_on_custom_notice)
	_refresh_visibility()


func bind_heist(heist: MelonHeistController) -> void:
	_heist = heist
	if _heist == null:
		return
	if not _heist.phase_changed.is_connected(_on_heist_phase_changed):
		_heist.phase_changed.connect(_on_heist_phase_changed)
	_refresh_objective_banner()


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -310.0
	_panel.offset_right = -24.0
	_panel.offset_top = 86.0
	_panel.offset_bottom = 178.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	margin.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	vbox.add_child(top_row)

	_stars_label = Label.new()
	_stars_label.add_theme_font_size_override("font_size", 22)
	_stars_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.28, 1.0))
	top_row.add_child(_stars_label)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 15)
	_title_label.add_theme_color_override("font_color", Color(0.98, 0.90, 0.74, 0.96))
	top_row.add_child(_title_label)

	_alert_label = Label.new()
	_alert_label.add_theme_font_size_override("font_size", 13)
	_alert_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80, 0.88))
	_alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_alert_label)

	_heat_bar = ProgressBar.new()
	_heat_bar.max_value = 100.0
	_heat_bar.show_percentage = false
	_heat_bar.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(_heat_bar)

	_objective_panel = PanelContainer.new()
	_objective_panel.anchor_left = 1.0
	_objective_panel.anchor_right = 1.0
	_objective_panel.offset_left = -330.0
	_objective_panel.offset_right = -24.0
	_objective_panel.offset_top = 186.0
	_objective_panel.offset_bottom = 228.0
	_objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective_panel.visible = false
	root.add_child(_objective_panel)

	var om := MarginContainer.new()
	om.add_theme_constant_override("margin_left", 12)
	om.add_theme_constant_override("margin_right", 12)
	om.add_theme_constant_override("margin_top", 6)
	om.add_theme_constant_override("margin_bottom", 6)
	_objective_panel.add_child(om)

	_objective_label = Label.new()
	_objective_label.add_theme_font_size_override("font_size", 14)
	_objective_label.add_theme_color_override("font_color", Color(0.68, 0.96, 0.62, 1.0))
	om.add_child(_objective_label)

	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -260.0
	_toast_panel.offset_right = 260.0
	_toast_panel.offset_top = 128.0
	_toast_panel.offset_bottom = 178.0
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
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.65, 1.0))
	tm.add_child(_toast_label)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	if _system != null and _panel != null and _panel.visible and _stars_label != null:
		if _system.current_state == WantedStarsSystem.STATE_HIDING:
			_blink_accum += delta * 4.5
			_stars_label.modulate.a = 0.45 + 0.55 * absf(sin(_blink_accum))
		else:
			_stars_label.modulate.a = 1.0


func _on_stars_changed(new_stars: int, heat: float, max_stars: int) -> void:
	if _stars_label != null:
		var filled := "★".repeat(new_stars)
		var empty := "☆".repeat(maxi(0, max_stars - new_stars))
		_stars_label.text = filled + empty
	if _heat_bar != null:
		_heat_bar.value = heat
	if _system != null:
		var info := _system.get_current_level_info()
		if _title_label != null:
			var prefix := "躲藏中 · " if _system.current_state == WantedStarsSystem.STATE_HIDING else ""
			_title_label.text = prefix + str(info.get("title", ""))
		if _alert_label != null:
			_alert_label.text = str(info.get("alert_text", ""))
	_refresh_visibility()


func _on_state_changed(_new_state: String) -> void:
	_refresh_visibility()


func _on_mischief_reported(_action_id: String, _heat_added: float, bark: String) -> void:
	_show_toast(bark, 2.8)


func _on_safe_zone_changed(_zone_id: String, _label: String, bark: String) -> void:
	if _system != null and (_system.stars > 0 or "奶奶" in bark):
		_show_toast(bark, 3.2)


func _on_player_caught(_role: String, message: String, penalty_coins: int) -> void:
	var suffix := ("（零花钱 -%d 毛）" % penalty_coins) if penalty_coins > 0 else ""
	_show_toast(message + suffix, 4.2)


func _on_escaped(previous_stars: int) -> void:
	_show_toast("甩掉了 %d 星大人警觉！" % previous_stars, 2.8)


func _on_custom_notice(text: String) -> void:
	_show_toast(text, 3.6)


func _on_heist_phase_changed(_new_phase: String, _objective_text: String) -> void:
	_refresh_objective_banner()


func _refresh_objective_banner() -> void:
	if _objective_panel == null or _objective_label == null:
		return
	if _heist == null or _system == null or _system.current_state == WantedStarsSystem.STATE_SUSPENDED:
		_objective_panel.visible = false
		return
	var text := _heist.get_objective_text()
	_objective_label.text = text
	_objective_panel.visible = not text.is_empty()


func _show_toast(text: String, duration: float = 2.6) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_timer = duration


func _refresh_visibility() -> void:
	if _panel == null:
		return
	if _system == null:
		_panel.visible = false
		return
	var active := _system.stars > 0 and _system.current_state != WantedStarsSystem.STATE_SUSPENDED
	_panel.visible = active
	_refresh_objective_banner()
