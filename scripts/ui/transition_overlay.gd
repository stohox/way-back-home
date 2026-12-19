## 穿越过渡覆盖层脚本（胶片曝光 + 年份浮现）
extends ColorRect

signal transition_complete()

var _year_label: Label = null
var _sub_label: Label = null


func _ready() -> void:
	color = Color(0, 0, 0, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_year_labels()


func _build_year_labels() -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -220
	vbox.offset_top = -70
	vbox.offset_right = 220
	vbox.offset_bottom = 70
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)

	_year_label = Label.new()
	_year_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_year_label.add_theme_font_size_override("font_size", 68)
	_year_label.add_theme_color_override("font_color", Color(1, 0.95, 0.82, 0))
	_year_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_year_label)

	_sub_label = Label.new()
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_label.add_theme_font_size_override("font_size", 18)
	_sub_label.add_theme_color_override("font_color", Color(0.92, 0.90, 0.85, 0))
	_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_sub_label)


func play_fade_out(target_era: String, duration: float = 0.42) -> void:
	var is_past := (target_era == "2008")
	var flash_col := Color(0.96, 0.82, 0.56, 0.35) if is_past else Color(0.75, 0.84, 0.98, 0.30)
	var dark_col := Color(0.05, 0.04, 0.03, 1.0) if is_past else Color(0.03, 0.04, 0.07, 1.0)

	_year_label.text = "2 0 0 8" if is_past else "2 0 2 6"
	_sub_label.text = "回到那年夏天" if is_past else "回到此刻"
	var text_col := Color(1.0, 0.90, 0.66, 1.0) if is_past else Color(0.84, 0.92, 1.0, 1.0)
	_year_label.add_theme_color_override("font_color", Color(text_col.r, text_col.g, text_col.b, 0.0))
	_sub_label.add_theme_color_override("font_color", Color(0.90, 0.90, 0.88, 0.0))

	color = Color(flash_col.r, flash_col.g, flash_col.b, 0.0)
	var tw := create_tween()
	tw.tween_property(self, "color", flash_col, duration * 0.35)
	tw.tween_property(self, "color", dark_col, duration * 0.65)
	tw.parallel().tween_property(_year_label, "theme_override_colors/font_color:a", 1.0, duration * 0.6)
	tw.parallel().tween_property(_sub_label, "theme_override_colors/font_color:a", 0.85, duration * 0.6)
	await tw.finished
	await get_tree().create_timer(0.28).timeout


func play_fade_in(duration: float = 0.55) -> void:
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "color:a", 0.0, duration).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_year_label, "theme_override_colors/font_color:a", 0.0, duration * 0.7)
	tw.tween_property(_sub_label, "theme_override_colors/font_color:a", 0.0, duration * 0.7)
	await tw.finished
	transition_complete.emit()
