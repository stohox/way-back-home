## 桥西 & 张塝大河玩法极简 HUD（RiverActivitiesHud）
##
## 默认全隐藏；仅在打水漂、垂钓、阅读 Story D《大河边的夏天》卡片或弹出短提示时显示。
class_name RiverActivitiesHud
extends CanvasLayer

signal close_requested()
signal skip_charge_requested()
signal skip_release_requested()
signal fishing_action_requested()
signal story_advance_requested()
signal story_close_requested()

var _skip_panel: PanelContainer = null
var _skip_title: Label = null
var _skip_stats: Label = null
var _skip_bar: ProgressBar = null
var _skip_hint: Label = null

var _fish_panel: PanelContainer = null
var _fish_title: Label = null
var _fish_status: Label = null
var _fish_dex_label: Label = null
var _fish_action_btn: Button = null

var _story_panel: PanelContainer = null
var _story_title: Label = null
var _story_speaker: Label = null
var _story_body: Label = null
var _story_badge: Label = null
var _story_next_btn: Button = null

var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _is_bite_flashing: bool = false
var _flash_accum: float = 0.0


func _ready() -> void:
	layer = 15
	_build_ui()


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_skip_panel(root)
	_build_fishing_panel(root)
	_build_story_panel(root)
	_build_toast_panel(root)


func _build_skip_panel(root: Control) -> void:
	_skip_panel = PanelContainer.new()
	_skip_panel.anchor_left = 0.5
	_skip_panel.anchor_right = 0.5
	_skip_panel.anchor_top = 1.0
	_skip_panel.anchor_bottom = 1.0
	_skip_panel.offset_left = -210.0
	_skip_panel.offset_right = 210.0
	_skip_panel.offset_top = -148.0
	_skip_panel.offset_bottom = -28.0
	_skip_panel.visible = false
	root.add_child(_skip_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_skip_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vbox.add_child(top)

	_skip_title = Label.new()
	_skip_title.text = "桥西打水漂"
	_skip_title.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(16))
	_skip_title.add_theme_color_override("font_color", Color(0.98, 0.90, 0.72, 1.0))
	_skip_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_skip_title)

	_skip_stats = Label.new()
	_skip_stats.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_skip_stats.add_theme_color_override("font_color", Color(0.76, 0.94, 1.0, 0.95))
	top.add_child(_skip_stats)

	var close_btn := Button.new()
	close_btn.text = "退出"
	close_btn.custom_minimum_size = Vector2(88.0, PlatformProfile.min_touch_height(34.0, 48.0))
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	top.add_child(close_btn)

	_skip_bar = ProgressBar.new()
	_skip_bar.min_value = 0.0
	_skip_bar.max_value = 100.0
	_skip_bar.value = 0.0
	_skip_bar.show_percentage = false
	_skip_bar.custom_minimum_size = Vector2(0.0, 18.0 if PlatformProfile.is_mobile() else 14.0)
	vbox.add_child(_skip_bar)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	vbox.add_child(bottom)

	_skip_hint = Label.new()
	_skip_hint.text = PlatformProfile.format_hint("按住 空格/鼠标 蓄力（最佳约 74%），松开出手 · Esc 退出", "按住右侧按钮蓄力（最佳约 74%），松开出手")
	_skip_hint.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(12))
	_skip_hint.add_theme_color_override("font_color", Color(0.90, 0.90, 0.88, 0.88))
	_skip_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_skip_hint)

	var throw_btn := Button.new()
	throw_btn.text = "按住蓄力出手"
	throw_btn.custom_minimum_size = Vector2(168.0 if PlatformProfile.is_mobile() else 128.0, PlatformProfile.min_touch_height(36.0, 56.0))
	throw_btn.button_down.connect(func() -> void: skip_charge_requested.emit())
	throw_btn.button_up.connect(func() -> void: skip_release_requested.emit())
	bottom.add_child(throw_btn)


func _build_fishing_panel(root: Control) -> void:
	_fish_panel = PanelContainer.new()
	_fish_panel.anchor_left = 0.5
	_fish_panel.anchor_right = 0.5
	_fish_panel.anchor_top = 1.0
	_fish_panel.anchor_bottom = 1.0
	_fish_panel.offset_left = -210.0
	_fish_panel.offset_right = 210.0
	_fish_panel.offset_top = -142.0
	_fish_panel.offset_bottom = -28.0
	_fish_panel.visible = false
	root.add_child(_fish_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_fish_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vbox.add_child(top)

	_fish_title = Label.new()
	_fish_title.text = "大河垂钓"
	_fish_title.add_theme_font_size_override("font_size", 16)
	_fish_title.add_theme_color_override("font_color", Color(0.84, 0.96, 0.84, 1.0))
	_fish_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_fish_title)

	_fish_dex_label = Label.new()
	_fish_dex_label.add_theme_font_size_override("font_size", 13)
	_fish_dex_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.65, 0.95))
	top.add_child(_fish_dex_label)

	var close_btn := Button.new()
	close_btn.text = "收竿退出"
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	top.add_child(close_btn)

	_fish_status = Label.new()
	_fish_status.text = "准备甩竿…"
	_fish_status.add_theme_font_size_override("font_size", 15)
	_fish_status.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88, 1.0))
	_fish_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_fish_status)

	_fish_action_btn = Button.new()
	_fish_action_btn.text = "甩竿"
	_fish_action_btn.custom_minimum_size = Vector2(0.0, PlatformProfile.min_touch_height(38.0, 56.0))
	_fish_action_btn.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(16))
	_fish_action_btn.pressed.connect(func() -> void: fishing_action_requested.emit())
	vbox.add_child(_fish_action_btn)


func _build_story_panel(root: Control) -> void:
	_story_panel = PanelContainer.new()
	_story_panel.anchor_left = 0.5
	_story_panel.anchor_right = 0.5
	_story_panel.anchor_top = 1.0
	_story_panel.anchor_bottom = 1.0
	_story_panel.offset_left = -280.0
	_story_panel.offset_right = 280.0
	_story_panel.offset_top = -220.0
	_story_panel.offset_bottom = -32.0
	_story_panel.visible = false
	root.add_child(_story_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_story_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	vbox.add_child(top)

	_story_title = Label.new()
	_story_title.add_theme_font_size_override("font_size", 15)
	_story_title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.50, 1.0))
	_story_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_story_title)

	_story_badge = Label.new()
	_story_badge.add_theme_font_size_override("font_size", 12)
	_story_badge.add_theme_color_override("font_color", Color(0.62, 0.96, 0.78, 1.0))
	_story_badge.visible = false
	top.add_child(_story_badge)

	_story_speaker = Label.new()
	_story_speaker.add_theme_font_size_override("font_size", 14)
	_story_speaker.add_theme_color_override("font_color", Color(0.84, 0.92, 1.0, 0.96))
	vbox.add_child(_story_speaker)

	_story_body = Label.new()
	_story_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story_body.add_theme_font_size_override("font_size", 14)
	_story_body.add_theme_color_override("font_color", Color(0.96, 0.94, 0.88, 1.0))
	_story_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_story_body)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	_story_next_btn = Button.new()
	_story_next_btn.text = "记住了"
	_story_next_btn.pressed.connect(func() -> void: story_advance_requested.emit())
	btn_row.add_child(_story_next_btn)

	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.pressed.connect(func() -> void: story_close_requested.emit())
	btn_row.add_child(close_btn)


func _build_toast_panel(root: Control) -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -260.0
	_toast_panel.offset_right = 260.0
	_toast_panel.offset_top = 116.0
	_toast_panel.offset_bottom = 166.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	root.add_child(_toast_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_toast_panel.add_child(margin)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.68, 1.0))
	margin.add_child(_toast_label)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	if _is_bite_flashing and _fish_status != null and _fish_panel != null and _fish_panel.visible:
		_flash_accum += delta * 10.0
		_fish_status.modulate = Color(1.0, 0.42 + 0.48 * absf(sin(_flash_accum)), 0.24, 1.0)
	elif _fish_status != null:
		_fish_status.modulate = Color(1.0, 1.0, 1.0, 1.0)


func show_skipping(best_skips: int, total_skips: int) -> void:
	if _skip_panel == null:
		return
	hide_fishing()
	hide_story_card()
	_skip_panel.visible = true
	if _skip_stats != null:
		_skip_stats.text = "最佳 %d 漂 · 累计 %d" % [best_skips, total_skips]
	if _skip_bar != null:
		_skip_bar.value = 0.0


func update_skipping_charge(power_01: float, charging: bool, last_skips: int, best_skips: int, total_skips: int) -> void:
	if _skip_bar != null:
		_skip_bar.value = clampf(power_01, 0.0, 1.0) * 100.0
	if _skip_stats != null:
		_skip_stats.text = "最佳 %d 漂 · 累计 %d" % [best_skips, total_skips]
	if _skip_hint != null:
		if charging:
			_skip_hint.text = "蓄力中：%d%%（松开出手）" % int(round(clampf(power_01, 0.0, 1.0) * 100.0))
		elif last_skips >= 0:
			_skip_hint.text = "上一掷：%d 漂！按住空格再来一次 · Esc 退出" % last_skips
		else:
			_skip_hint.text = "按住 空格/鼠标 蓄力（最佳约 74%），松开出手 · Esc 退出"


func hide_skipping() -> void:
	if _skip_panel != null:
		_skip_panel.visible = false


func show_fishing(state_label: String, fish_dex_count: int, total_fish_types: int, is_bite: bool = false, action_text: String = "甩竿") -> void:
	if _fish_panel == null:
		return
	hide_skipping()
	hide_story_card()
	_fish_panel.visible = true
	update_fishing_state(state_label, fish_dex_count, total_fish_types, is_bite, action_text)


func update_fishing_state(state_label: String, fish_dex_count: int, total_fish_types: int, is_bite: bool = false, action_text: String = "甩竿") -> void:
	if _fish_status != null:
		_fish_status.text = state_label
	if _fish_dex_label != null:
		_fish_dex_label.text = "图鉴 %d/%d" % [fish_dex_count, total_fish_types]
	if _fish_action_btn != null:
		_fish_action_btn.text = action_text
	_is_bite_flashing = is_bite


func hide_fishing() -> void:
	_is_bite_flashing = false
	if _fish_panel != null:
		_fish_panel.visible = false


func show_story_card(title: String, speaker: String, era: String, body: String, can_advance: bool, marble_collected: bool) -> void:
	if _story_panel == null:
		return
	hide_skipping()
	hide_fishing()
	_story_panel.visible = true
	if _story_title != null:
		_story_title.text = "《%s》 · %s" % [title, era]
	if _story_speaker != null:
		_story_speaker.text = speaker
	if _story_body != null:
		_story_body.text = body
	if _story_badge != null:
		_story_badge.visible = marble_collected
		_story_badge.text = "已找回 2008 玻璃弹珠"
	if _story_next_btn != null:
		_story_next_btn.visible = can_advance


func hide_story_card() -> void:
	if _story_panel != null:
		_story_panel.visible = false


func show_toast(text: String, duration: float = 2.8) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_timer = maxf(0.5, duration)


func is_any_panel_visible() -> bool:
	var s: bool = _skip_panel != null and _skip_panel.visible
	var f: bool = _fish_panel != null and _fish_panel.visible
	var d: bool = _story_panel != null and _story_panel.visible
	return s or f or d
