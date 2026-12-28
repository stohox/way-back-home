## 开放小镇武器栏 & GTA 式打击反馈 / 通缉星级 HUD（TownSandboxHud）
class_name TownSandboxHud
extends CanvasLayer

signal weapon_selected(slot: int)
signal attack_pressed()
signal wanted_exit_pressed()

var _bar: HBoxContainer = null
var _slot_btns: Dictionary = {}
var _attack_btn: Button = null
var _active_slot: int = 0

var _hit_marker: Label = null
var _hit_marker_timer: float = 0.0
var _vignette: ColorRect = null
var _vig_timer: float = 0.0
var _vig_color: Color = Color(1.0, 0.25, 0.20, 0.0)

var _wanted_panel: PanelContainer = null
var _wanted_stars_lbl: Label = null
var _wanted_status_lbl: Label = null
var _wanted_stars: int = 0
var _wanted_evading: bool = false
var _blink_t: float = 0.0

var _busted_panel: PanelContainer = null
var _busted_title: Label = null
var _busted_sub: Label = null
var _busted_timer: float = 0.0


func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


func _build_ui() -> void:
	var root := Control.new()
	root.name = "SandboxRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 屏幕边缘反馈闪烁（受击/红蓝警报/被制服）
	_vignette = ColorRect.new()
	_vignette.name = "SandboxFlashVignette"
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.color = Color(0.0, 0.0, 0.0, 0.0)
	root.add_child(_vignette)

	# 准星命中标记（×）
	_hit_marker = Label.new()
	_hit_marker.name = "HitMarker"
	_hit_marker.text = "✕"
	_hit_marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hit_marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hit_marker.set_anchors_preset(Control.PRESET_CENTER)
	_hit_marker.offset_left = -24.0
	_hit_marker.offset_right = 24.0
	_hit_marker.offset_top = -24.0
	_hit_marker.offset_bottom = 24.0
	_hit_marker.add_theme_font_size_override("font_size", 28)
	_hit_marker.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72, 1.0))
	_hit_marker.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_hit_marker.add_theme_constant_override("outline_size", 4)
	_hit_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hit_marker.visible = false
	root.add_child(_hit_marker)

	# 右上角 GTA 式通缉星级面板（2026 & 2008 追捕状态直观显示）
	_wanted_panel = PanelContainer.new()
	_wanted_panel.name = "GtaWantedPanel"
	_wanted_panel.anchor_left = 1.0
	_wanted_panel.anchor_right = 1.0
	_wanted_panel.offset_left = -310.0
	_wanted_panel.offset_right = -20.0
	_wanted_panel.offset_top = 86.0
	_wanted_panel.offset_bottom = 176.0
	_wanted_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_wanted_panel.visible = false
	var wsb := UiTokens.make_stylebox(UiTokens.INK_PANEL_STRONG, Color(0.95, 0.30, 0.28, 0.88), 10, 2, 12.0, 6.0)
	_wanted_panel.add_theme_stylebox_override("panel", wsb)
	root.add_child(_wanted_panel)

	var wvb := VBoxContainer.new()
	wvb.add_theme_constant_override("separation", 3)
	_wanted_panel.add_child(wvb)

	var top_w := HBoxContainer.new()
	top_w.alignment = BoxContainer.ALIGNMENT_END
	top_w.add_theme_constant_override("separation", 8)
	wvb.add_child(top_w)

	var exit_btn := Button.new()
	exit_btn.name = "ExitWantedBtn"
	exit_btn.text = "退出追捕(F9)"
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.custom_minimum_size = Vector2(96.0, 26.0)
	exit_btn.add_theme_font_size_override("font_size", 11)
	exit_btn.add_theme_stylebox_override("normal", UiTokens.make_hud_capsule(8))
	exit_btn.pressed.connect(func() -> void: wanted_exit_pressed.emit())
	top_w.add_child(exit_btn)

	_wanted_stars_lbl = Label.new()
	_wanted_stars_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wanted_stars_lbl.add_theme_font_size_override("font_size", 22)
	_wanted_stars_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.28, 1.0))
	top_w.add_child(_wanted_stars_lbl)

	_wanted_status_lbl = Label.new()
	_wanted_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wanted_status_lbl.add_theme_font_size_override("font_size", 12)
	_wanted_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0, 0.94))
	wvb.add_child(_wanted_status_lbl)

	# 中央 GTA 式「被制服 / BUSTED」横幅
	_busted_panel = PanelContainer.new()
	_busted_panel.name = "BustedBanner"
	_busted_panel.set_anchors_preset(Control.PRESET_CENTER)
	_busted_panel.offset_left = -260.0
	_busted_panel.offset_right = 260.0
	_busted_panel.offset_top = -62.0
	_busted_panel.offset_bottom = 62.0
	_busted_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busted_panel.visible = false
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.05, 0.06, 0.10, 0.88)
	bsb.border_color = Color(0.95, 0.26, 0.24, 0.92)
	bsb.set_border_width_all(2)
	bsb.set_corner_radius_all(14)
	bsb.content_margin_left = 24.0
	bsb.content_margin_right = 24.0
	bsb.content_margin_top = 14.0
	bsb.content_margin_bottom = 14.0
	_busted_panel.add_theme_stylebox_override("panel", bsb)
	root.add_child(_busted_panel)

	var bvb := VBoxContainer.new()
	bvb.alignment = BoxContainer.ALIGNMENT_CENTER
	bvb.add_theme_constant_override("separation", 6)
	_busted_panel.add_child(bvb)

	_busted_title = Label.new()
	_busted_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_busted_title.add_theme_font_size_override("font_size", 34)
	_busted_title.add_theme_color_override("font_color", Color(1.0, 0.34, 0.30, 1.0))
	bvb.add_child(_busted_title)

	_busted_sub = Label.new()
	_busted_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_busted_sub.add_theme_font_size_override("font_size", 15)
	_busted_sub.add_theme_color_override("font_color", Color(0.92, 0.90, 0.86, 0.95))
	bvb.add_child(_busted_sub)

	# 底部精简武器条
	var is_mob := PlatformProfile.is_mobile()
	var panel := PanelContainer.new()
	panel.name = "WeaponBarPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var half_w := 240.0 if is_mob else 218.0
	panel.offset_left = -half_w
	panel.offset_right = half_w
	panel.offset_bottom = -18.0 if not is_mob else -14.0
	panel.offset_top = -62.0 if not is_mob else -66.0
	var sb := UiTokens.make_stylebox(UiTokens.INK_HUD_BG, UiTokens.BRASS_BORDER, 12, 1, 8.0, 5.0)
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)

	_bar = HBoxContainer.new()
	_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_theme_constant_override("separation", 5)
	panel.add_child(_bar)

	var labels := [
		[0, "0空手"],
		[1, "1斧头"],
		[2, "2菜刀"],
		[3, "3手枪"],
		[4, "4猎枪"],
	]
	for item in labels:
		var slot_i: int = int(item[0])
		var btn := Button.new()
		btn.text = str(item[1])
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(74.0 if not is_mob else 78.0, 32.0 if not is_mob else 40.0)
		btn.add_theme_font_size_override("font_size", 13 if not is_mob else 15)
		btn.pressed.connect(func() -> void: weapon_selected.emit(slot_i))
		_bar.add_child(btn)
		_slot_btns[slot_i] = btn

	if is_mob:
		_attack_btn = Button.new()
		_attack_btn.name = "MobileSandboxAttack"
		_attack_btn.text = "出拳"
		_attack_btn.focus_mode = Control.FOCUS_NONE
		_attack_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_attack_btn.offset_left = -220.0
		_attack_btn.offset_right = -112.0
		_attack_btn.offset_top = -516.0
		_attack_btn.offset_bottom = -436.0
		var asb := StyleBoxFlat.new()
		asb.bg_color = Color(0.58, 0.18, 0.14, 0.80)
		asb.border_color = Color(1.0, 0.72, 0.45, 0.88)
		asb.set_border_width_all(2)
		asb.set_corner_radius_all(40)
		_attack_btn.add_theme_stylebox_override("normal", asb)
		_attack_btn.add_theme_font_size_override("font_size", 22)
		_attack_btn.visible = true
		_attack_btn.pressed.connect(func() -> void: attack_pressed.emit())
		root.add_child(_attack_btn)

	set_active_slot(0)


func _process(delta: float) -> void:
	if _hit_marker_timer > 0.0:
		_hit_marker_timer -= delta
		if _hit_marker != null:
			_hit_marker.visible = _hit_marker_timer > 0.0
			var sc := 1.0 + clampf(_hit_marker_timer / 0.18, 0.0, 1.0) * 0.35
			_hit_marker.scale = Vector2(sc, sc)

	if _vig_timer > 0.0 and _vignette != null:
		_vig_timer = maxf(0.0, _vig_timer - delta)
		var a := _vig_color.a * clampf(_vig_timer / 0.28, 0.0, 1.0)
		_vignette.color = Color(_vig_color.r, _vig_color.g, _vig_color.b, a)

	if _busted_timer > 0.0:
		_busted_timer -= delta
		if _busted_timer <= 0.0 and _busted_panel != null:
			_busted_panel.visible = false

	if _wanted_stars > 0 and _wanted_panel != null and _wanted_panel.visible:
		_blink_t += delta * (6.5 if _wanted_evading else 5.0)
		var red_phase := sin(_blink_t) > 0.0
		var wsb := _wanted_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if wsb != null and _wanted_stars >= 2:
			wsb.border_color = Color(1.0, 0.24, 0.24, 0.92) if red_phase else Color(0.24, 0.56, 1.0, 0.92)
		if _wanted_stars_lbl != null:
			_wanted_stars_lbl.modulate.a = (0.35 + 0.65 * absf(sin(_blink_t))) if _wanted_evading else 1.0


func show_hit_marker(is_heavy: bool = false) -> void:
	if _hit_marker == null:
		return
	_hit_marker_timer = 0.22 if is_heavy else 0.16
	_hit_marker.visible = true
	_hit_marker.add_theme_color_override("font_color", Color(1.0, 0.34, 0.22, 1.0) if is_heavy else Color(1.0, 0.94, 0.72, 1.0))
	if is_heavy:
		flash_screen(Color(1.0, 0.35, 0.18, 0.16), 0.22)


func flash_screen(col: Color, duration: float = 0.24) -> void:
	_vig_color = col
	_vig_timer = duration
	if _vignette != null:
		_vignette.color = col


func set_wanted_state(stars: int, is_evading: bool, status_text: String, top_offset: float = 86.0) -> void:
	_wanted_stars = stars
	_wanted_evading = is_evading
	if _wanted_panel == null:
		return
	_wanted_panel.offset_top = top_offset
	_wanted_panel.offset_bottom = top_offset + 62.0
	_wanted_panel.visible = stars > 0
	if stars > 0:
		if _wanted_stars_lbl != null:
			_wanted_stars_lbl.text = "★".repeat(stars) + "☆".repeat(maxi(0, 5 - stars))
		if _wanted_status_lbl != null:
			_wanted_status_lbl.text = status_text


func show_busted_banner(title: String, subtitle: String) -> void:
	if _busted_panel == null:
		return
	_busted_title.text = title
	_busted_sub.text = subtitle
	_busted_panel.visible = true
	_busted_timer = 3.2
	flash_screen(Color(0.95, 0.18, 0.18, 0.36), 0.65)


func set_active_slot(slot: int) -> void:
	_active_slot = slot
	for k in _slot_btns:
		var btn: Button = _slot_btns[k]
		var active: bool = int(k) == slot
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(7)
		sb.set_border_width_all(1)
		if active:
			sb.bg_color = Color(0.84, 0.64, 0.26, 0.90) if slot > 0 else Color(0.24, 0.28, 0.34, 0.86)
			sb.border_color = Color(1.0, 0.92, 0.66, 0.96) if slot > 0 else Color(0.76, 0.80, 0.84, 0.55)
			btn.add_theme_color_override("font_color", Color(0.10, 0.08, 0.04, 1.0) if slot > 0 else Color(0.94, 0.94, 0.94, 0.95))
		else:
			sb.bg_color = Color(0.12, 0.14, 0.18, 0.58)
			sb.border_color = Color(1.0, 1.0, 1.0, 0.14)
			btn.add_theme_color_override("font_color", Color(0.86, 0.84, 0.78, 0.88))
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
	if _attack_btn != null:
		_attack_btn.visible = true
		_attack_btn.text = "出拳" if slot == 0 else "攻击"


func set_hud_visible(on: bool) -> void:
	visible = on
