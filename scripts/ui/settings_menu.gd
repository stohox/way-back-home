## 设置菜单脚本（音频四轨 + 多档画质预设 + 帧率上限 + 界面字号 + 复古胶片滤镜开关）
extends CanvasLayer

signal closed()

@onready var master_slider: HSlider = $Root/Panel/Margin/VBoxContainer/MasterSlider
@onready var narration_slider: HSlider = $Root/Panel/Margin/VBoxContainer/NarrationSlider
@onready var ambience_slider: HSlider = $Root/Panel/Margin/VBoxContainer/AmbienceSlider
@onready var music_slider: HSlider = $Root/Panel/Margin/VBoxContainer/MusicSlider
@onready var retro_toggle: CheckButton = $Root/Panel/Margin/VBoxContainer/RetroFilterToggle
@onready var panel: PanelContainer = $Root/Panel
@onready var vbox: VBoxContainer = $Root/Panel/Margin/VBoxContainer
@onready var close_button: Button = $Root/Panel/Margin/VBoxContainer/CloseButton

var _quality_id: String = ""
var _fps_cap: int = 60
var _font_scale_id: String = ""

var _quality_desc_label: Label = null
var _quality_buttons: Dictionary = {}
var _fps_buttons: Dictionary = {}
var _font_buttons: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_graphics_controls()
	_load_settings()
	_apply_mobile_sizing()
	if not PlatformProfile.is_mobile():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _apply_mobile_sizing() -> void:
	var is_mob := PlatformProfile.is_mobile()
	var half_w := 390.0 if is_mob else 310.0
	var half_h := 365.0 if is_mob else 330.0
	if panel != null:
		panel.offset_left = -half_w
		panel.offset_right = half_w
		panel.offset_top = -half_h
		panel.offset_bottom = half_h
	if vbox != null:
		vbox.add_theme_constant_override("separation", 10 if is_mob else 8)
	if close_button != null:
		close_button.custom_minimum_size = Vector2(0.0, 54.0 if is_mob else 44.0)
		close_button.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(17))
	if retro_toggle != null:
		retro_toggle.custom_minimum_size = Vector2(0.0, 46.0 if is_mob else 34.0)


func _build_graphics_controls() -> void:
	if vbox == null or retro_toggle == null:
		return
	var insert_idx := retro_toggle.get_index()
	var is_mob := PlatformProfile.is_mobile()
	var btn_h := 48.0 if is_mob else 36.0
	var btn_font := PlatformProfile.scaled_font(15)

	# 分隔线 + 画质档位
	var sep := HSeparator.new()
	vbox.add_child(sep)
	vbox.move_child(sep, insert_idx)
	insert_idx += 1

	var q_title := Label.new()
	q_title.text = "画面质量（降低可减少发热、提升流畅度）"
	q_title.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(16))
	vbox.add_child(q_title)
	vbox.move_child(q_title, insert_idx)
	insert_idx += 1

	var q_row := HBoxContainer.new()
	q_row.name = "QualityRow"
	q_row.add_theme_constant_override("separation", 8)
	for qid in PlatformProfile.QUALITY_ORDER:
		var preset := PlatformProfile.get_quality_preset(qid)
		var b := Button.new()
		b.text = str(preset.get("label", qid))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0.0, btn_h)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", btn_font)
		var picked_id: String = qid
		b.pressed.connect(func() -> void:
			_on_quality_selected(picked_id)
		)
		q_row.add_child(b)
		_quality_buttons[qid] = b
	vbox.add_child(q_row)
	vbox.move_child(q_row, insert_idx)
	insert_idx += 1

	_quality_desc_label = Label.new()
	_quality_desc_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_quality_desc_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.68, 0.90))
	vbox.add_child(_quality_desc_label)
	vbox.move_child(_quality_desc_label, insert_idx)
	insert_idx += 1

	# 帧率上限 + 界面字号（并排/紧致，保证手机 1080p 横屏一屏放得下）
	var fps_label := Label.new()
	fps_label.text = "帧率上限（推荐手机选 30 或 60）"
	fps_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	vbox.add_child(fps_label)
	vbox.move_child(fps_label, insert_idx)
	insert_idx += 1

	var fps_row := HBoxContainer.new()
	fps_row.name = "FpsRow"
	fps_row.add_theme_constant_override("separation", 8)
	for fval in PlatformProfile.FPS_OPTIONS:
		var b := Button.new()
		b.text = "不限" if fval == 0 else ("%d FPS" % fval)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0.0, btn_h)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", btn_font)
		var picked_fps: int = fval
		b.pressed.connect(func() -> void:
			_on_fps_selected(picked_fps)
		)
		fps_row.add_child(b)
		_fps_buttons[fval] = b
	vbox.add_child(fps_row)
	vbox.move_child(fps_row, insert_idx)
	insert_idx += 1

	var font_label := Label.new()
	font_label.text = "界面字号（实时缩放按钮与文字）"
	font_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	vbox.add_child(font_label)
	vbox.move_child(font_label, insert_idx)
	insert_idx += 1

	var font_row := HBoxContainer.new()
	font_row.name = "FontScaleRow"
	font_row.add_theme_constant_override("separation", 8)
	for fid in PlatformProfile.FONT_SCALE_ORDER:
		var fcfg: Dictionary = PlatformProfile.FONT_SCALES[fid]
		var b := Button.new()
		b.text = str(fcfg.get("label", fid))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0.0, btn_h)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", btn_font)
		var picked_fid: String = fid
		b.pressed.connect(func() -> void:
			_on_font_scale_selected(picked_fid)
		)
		font_row.add_child(b)
		_font_buttons[fid] = b
	vbox.add_child(font_row)
	vbox.move_child(font_row, insert_idx)


func _load_settings() -> void:
	var cfg := GameState.get_audio_settings()
	master_slider.value = cfg.get("master", 0.0)
	narration_slider.value = cfg.get("narration", 0.0)
	ambience_slider.value = cfg.get("ambience", -4.0)
	music_slider.value = cfg.get("music", -6.0)
	retro_toggle.button_pressed = bool(cfg.get("retro_filter", true))

	var gcfg := GameState.get_graphics_settings()
	_quality_id = PlatformProfile.normalize_quality_id(str(gcfg.get("quality_preset", PlatformProfile.default_quality_preset())))
	_fps_cap = PlatformProfile.normalize_fps_cap(int(gcfg.get("fps_cap", PlatformProfile.default_fps_cap())))
	_font_scale_id = PlatformProfile.normalize_font_scale_id(str(gcfg.get("ui_font_scale", PlatformProfile.default_font_scale_id())))
	_refresh_selection_visuals()


func _style_option_btn(btn: Button, active: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(2 if active else 1)
	if active:
		sb.bg_color = Color(0.86, 0.66, 0.28, 0.94)
		sb.border_color = Color(1.0, 0.92, 0.68, 1.0)
		btn.add_theme_color_override("font_color", Color(0.10, 0.08, 0.04, 1.0))
	else:
		sb.bg_color = Color(0.12, 0.13, 0.16, 0.88)
		sb.border_color = Color(0.68, 0.58, 0.40, 0.42)
		btn.add_theme_color_override("font_color", Color(0.94, 0.92, 0.86, 0.96))
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)


func _refresh_selection_visuals() -> void:
	for qid in _quality_buttons:
		var btn: Button = _quality_buttons[qid]
		_style_option_btn(btn, str(qid) == _quality_id)
	if _quality_desc_label != null:
		var p := PlatformProfile.get_quality_preset(_quality_id)
		_quality_desc_label.text = str(p.get("desc", ""))
	for fval in _fps_buttons:
		var btn: Button = _fps_buttons[fval]
		_style_option_btn(btn, int(fval) == _fps_cap)
	for fid in _font_buttons:
		var btn: Button = _font_buttons[fid]
		_style_option_btn(btn, str(fid) == _font_scale_id)


func _on_quality_selected(qid: String) -> void:
	_quality_id = PlatformProfile.normalize_quality_id(qid)
	var p := PlatformProfile.get_quality_preset(_quality_id)
	if _quality_id == "eco":
		_fps_cap = 30
	elif _quality_id == "ultra" and not PlatformProfile.is_mobile():
		_fps_cap = 0
	elif _fps_cap == 0 and PlatformProfile.is_mobile():
		_fps_cap = int(p.get("default_fps", 60))
	PlatformProfile.apply_graphics(get_tree(), _quality_id, _fps_cap)
	_refresh_selection_visuals()


func _on_fps_selected(fps_val: int) -> void:
	_fps_cap = PlatformProfile.normalize_fps_cap(fps_val)
	PlatformProfile.apply_graphics(get_tree(), _quality_id, _fps_cap)
	_refresh_selection_visuals()


func _on_font_scale_selected(fid: String) -> void:
	_font_scale_id = PlatformProfile.normalize_font_scale_id(fid)
	PlatformProfile.apply_theme_font_scale(_font_scale_id)
	_refresh_selection_visuals()


func _apply_bus_volume(bus_name: String, volume_db: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx != -1:
		AudioServer.set_bus_volume_db(bus_idx, volume_db)
		AudioServer.set_bus_mute(bus_idx, volume_db <= -40.0)


func _on_master_slider_changed(value: float) -> void:
	_apply_bus_volume("Master", value)


func _on_narration_slider_changed(value: float) -> void:
	_apply_bus_volume("Narration", value)


func _on_ambience_slider_changed(value: float) -> void:
	_apply_bus_volume("Ambience", value)


func _on_music_slider_changed(value: float) -> void:
	_apply_bus_volume("Music", value)


func _on_retro_filter_toggled(toggled_on: bool) -> void:
	GameState.retro_filter_enabled = toggled_on
	GameState.settings_changed.emit()


func close_menu() -> void:
	GameState.save_graphics_settings(_quality_id, _fps_cap, _font_scale_id)
	GameState.save_user_settings(
		master_slider.value,
		narration_slider.value,
		ambience_slider.value,
		music_slider.value,
		retro_toggle.button_pressed
	)
	closed.emit()
	queue_free()


func _on_close_pressed() -> void:
	close_menu()
