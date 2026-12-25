## 轻量启动更新提示弹窗（UpdatePromptUI）
##
## 暗墨暖金风格，兼容 PC 桌面与 Android 触控（大尺寸按钮）。
## 仅在 UpdateChecker 检测到新版本且未被跳过时显示。
class_name UpdatePromptUI
extends CanvasLayer

signal download_requested(url: String)
signal skip_version_requested(version_str: String)
signal dismissed()

var _overlay: ColorRect = null
var _title_label: Label = null
var _meta_label: Label = null
var _notes_label: RichTextLabel = null
var _current_info: Dictionary = {}


func _ready() -> void:
	layer = 40
	visible = false
	_build_ui()


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "UpdateBackdrop"
	_overlay.color = Color(0.04, 0.03, 0.02, 0.68)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560.0, 360.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.08, 0.07, 0.96)
	sb.border_color = Color(0.84, 0.68, 0.36, 0.92)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 24.0
	sb.content_margin_right = 24.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 24)
	_title_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.56))
	if ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
		if serif != null:
			_title_label.add_theme_font_override("font", serif)
	vbox.add_child(_title_label)

	_meta_label = Label.new()
	_meta_label.add_theme_font_size_override("font_size", 14)
	_meta_label.add_theme_color_override("font_color", Color(0.78, 0.75, 0.68))
	vbox.add_child(_meta_label)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 175.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_notes_label = RichTextLabel.new()
	_notes_label.fit_content = true
	_notes_label.scroll_active = false
	_notes_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notes_label.add_theme_font_size_override("normal_font_size", 14)
	_notes_label.add_theme_color_override("default_color", Color(0.92, 0.90, 0.86))
	scroll.add_child(_notes_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var skip_btn := Button.new()
	skip_btn.text = "跳过此版本"
	skip_btn.custom_minimum_size = Vector2(118.0, 44.0)
	skip_btn.pressed.connect(func() -> void:
		var ver: String = str(_current_info.get("latest_version", ""))
		visible = false
		skip_version_requested.emit(ver)
	)
	btn_row.add_child(skip_btn)

	var later_btn := Button.new()
	later_btn.text = "稍后再说"
	later_btn.custom_minimum_size = Vector2(108.0, 44.0)
	later_btn.pressed.connect(func() -> void:
		visible = false
		dismissed.emit()
	)
	btn_row.add_child(later_btn)

	var dl_btn := Button.new()
	dl_btn.text = "立即下载更新"
	dl_btn.custom_minimum_size = Vector2(148.0, 44.0)
	var dl_sb := StyleBoxFlat.new()
	dl_sb.bg_color = Color(0.76, 0.56, 0.24, 0.96)
	dl_sb.set_corner_radius_all(8)
	dl_btn.add_theme_stylebox_override("normal", dl_sb)
	dl_btn.add_theme_color_override("font_color", Color(0.10, 0.08, 0.05))
	dl_btn.pressed.connect(func() -> void:
		var url: String = str(_current_info.get("download_url", _current_info.get("release_url", "")))
		visible = false
		download_requested.emit(url)
	)
	btn_row.add_child(dl_btn)


func show_update(info: Dictionary) -> void:
	_current_info = info.duplicate(true)
	var latest: String = str(info.get("latest_version", ""))
	var current: String = str(info.get("current_version", ""))
	_title_label.text = "发现新版本 %s" % latest

	var parts: Array[String] = ["当前版本 v%s" % current]
	var size_b: int = int(info.get("size_bytes", 0))
	if size_b > 0:
		parts.append("安装包 %.1f MB" % (float(size_b) / 1048576.0))
	var sha: String = str(info.get("sha256", ""))
	if not sha.is_empty():
		parts.append("SHA-256: %s…" % sha.substr(0, mini(10, sha.length())))
	_meta_label.text = " · ".join(parts)

	var body: String = str(info.get("body", "")).strip_edges()
	if body.is_empty():
		body = "前往发布页查看完整更新内容并下载安装包。"
	_notes_label.text = body
	visible = true


func hide_prompt() -> void:
	visible = false
