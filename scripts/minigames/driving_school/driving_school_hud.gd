## 东升驾校科目二考核极简 HUD（DrivingSchoolHud）
##
## 默认全部隐藏；仅在考试进行中、结算横幅或 Story C 对话卡展示时可见。
class_name DrivingSchoolHud
extends CanvasLayer

signal retry_requested()
signal close_requested()
signal story_next_requested()

var _controller: Subject2ExamController = null
var _exam_panel: PanelContainer = null
var _stage_label: Label = null
var _score_label: Label = null
var _timer_label: Label = null
var _penalty_label: Label = null
var _cancel_btn: Button = null

var _result_panel: PanelContainer = null
var _result_title: Label = null
var _result_detail: Label = null
var _retry_btn: Button = null
var _close_btn: Button = null

var _story_panel: PanelContainer = null
var _story_title: Label = null
var _story_speaker: Label = null
var _story_text: Label = null
var _story_next_btn: Button = null
var _story_close_btn: Button = null

var _penalty_toast_timer: float = 0.0


func _ready() -> void:
	layer = 15
	_build_ui()
	hide_all()


func bind_controller(ctrl: Subject2ExamController) -> void:
	_controller = ctrl
	if _controller == null:
		return
	if not _controller.exam_started.is_connected(_on_exam_started):
		_controller.exam_started.connect(_on_exam_started)
	if not _controller.stage_changed.is_connected(_on_stage_changed):
		_controller.stage_changed.connect(_on_stage_changed)
	if not _controller.score_changed.is_connected(_on_score_changed):
		_controller.score_changed.connect(_on_score_changed)
	if not _controller.exam_finished.is_connected(_on_exam_finished):
		_controller.exam_finished.connect(_on_exam_finished)
	if not _controller.exam_cancelled.is_connected(_on_exam_cancelled):
		_controller.exam_cancelled.connect(_on_exam_cancelled)


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 顶部右侧考试状态卡
	_exam_panel = PanelContainer.new()
	_exam_panel.anchor_left = 1.0
	_exam_panel.anchor_right = 1.0
	_exam_panel.offset_left = -320.0
	_exam_panel.offset_right = -24.0
	_exam_panel.offset_top = 86.0
	_exam_panel.offset_bottom = 228.0
	_exam_panel.visible = false
	root.add_child(_exam_panel)

	var em := MarginContainer.new()
	em.add_theme_constant_override("margin_left", 14)
	em.add_theme_constant_override("margin_right", 14)
	em.add_theme_constant_override("margin_top", 10)
	em.add_theme_constant_override("margin_bottom", 10)
	_exam_panel.add_child(em)

	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 4)
	em.add_child(ev)

	_stage_label = Label.new()
	_stage_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	_stage_label.add_theme_color_override("font_color", Color(0.76, 0.92, 1.0, 1.0))
	ev.add_child(_stage_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	ev.add_child(row)

	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(18))
	_score_label.add_theme_color_override("font_color", Color(0.60, 0.96, 0.72, 1.0))
	row.add_child(_score_label)

	_timer_label = Label.new()
	_timer_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	_timer_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.90, 0.90))
	row.add_child(_timer_label)

	_penalty_label = Label.new()
	_penalty_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_penalty_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.36, 1.0))
	_penalty_label.visible = false
	ev.add_child(_penalty_label)

	_cancel_btn = Button.new()
	_cancel_btn.text = "退出考核"
	_cancel_btn.custom_minimum_size = Vector2(0.0, PlatformProfile.min_touch_height(34.0, 48.0))
	_cancel_btn.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(15))
	_cancel_btn.pressed.connect(func() -> void:
		close_requested.emit()
	)
	ev.add_child(_cancel_btn)

	# 中央通过/挂科横幅
	_result_panel = PanelContainer.new()
	_result_panel.anchor_left = 0.5
	_result_panel.anchor_right = 0.5
	_result_panel.anchor_top = 0.5
	_result_panel.anchor_bottom = 0.5
	_result_panel.offset_left = -220.0
	_result_panel.offset_right = 220.0
	_result_panel.offset_top = -90.0
	_result_panel.offset_bottom = 90.0
	_result_panel.visible = false
	root.add_child(_result_panel)

	var rm := MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 20)
	rm.add_theme_constant_override("margin_right", 20)
	rm.add_theme_constant_override("margin_top", 16)
	rm.add_theme_constant_override("margin_bottom", 16)
	_result_panel.add_child(rm)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rm.add_child(rv)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 22)
	rv.add_child(_result_title)

	_result_detail = Label.new()
	_result_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_detail.add_theme_font_size_override("font_size", 15)
	rv.add_child(_result_detail)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	rv.add_child(btn_row)

	_retry_btn = Button.new()
	_retry_btn.text = "再考一次"
	_retry_btn.pressed.connect(func() -> void:
		_result_panel.visible = false
		retry_requested.emit()
	)
	btn_row.add_child(_retry_btn)

	_close_btn = Button.new()
	_close_btn.text = "关闭"
	_close_btn.pressed.connect(func() -> void:
		_result_panel.visible = false
		close_requested.emit()
	)
	btn_row.add_child(_close_btn)

	# 底部 Story C 对话卡
	_story_panel = PanelContainer.new()
	_story_panel.anchor_left = 0.5
	_story_panel.anchor_right = 0.5
	_story_panel.anchor_top = 1.0
	_story_panel.anchor_bottom = 1.0
	_story_panel.offset_left = -300.0
	_story_panel.offset_right = 300.0
	_story_panel.offset_top = -188.0
	_story_panel.offset_bottom = -32.0
	_story_panel.visible = false
	root.add_child(_story_panel)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 18)
	sm.add_theme_constant_override("margin_right", 18)
	sm.add_theme_constant_override("margin_top", 12)
	sm.add_theme_constant_override("margin_bottom", 12)
	_story_panel.add_child(sm)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	sm.add_child(sv)

	_story_title = Label.new()
	_story_title.add_theme_font_size_override("font_size", 14)
	_story_title.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0, 0.96))
	sv.add_child(_story_title)

	_story_speaker = Label.new()
	_story_speaker.add_theme_font_size_override("font_size", 15)
	_story_speaker.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56, 1.0))
	sv.add_child(_story_speaker)

	_story_text = Label.new()
	_story_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story_text.add_theme_font_size_override("font_size", 14)
	sv.add_child(_story_text)

	var srow := HBoxContainer.new()
	srow.alignment = BoxContainer.ALIGNMENT_END
	srow.add_theme_constant_override("separation", 12)
	sv.add_child(srow)

	_story_next_btn = Button.new()
	_story_next_btn.text = "继续"
	_story_next_btn.pressed.connect(func() -> void:
		story_next_requested.emit()
	)
	srow.add_child(_story_next_btn)

	_story_close_btn = Button.new()
	_story_close_btn.text = "收起"
	_story_close_btn.pressed.connect(func() -> void:
		_story_panel.visible = false
	)
	srow.add_child(_story_close_btn)


func _process(delta: float) -> void:
	if _penalty_toast_timer > 0.0:
		_penalty_toast_timer -= delta
		if _penalty_toast_timer <= 0.0 and _penalty_label != null:
			_penalty_label.visible = false
	if _controller != null and _controller.is_active and _exam_panel != null and _exam_panel.visible:
		var secs: int = int(floor(_controller.elapsed_time))
		_timer_label.text = "%02d:%02d" % [secs / 60, secs % 60]


func hide_all() -> void:
	if _exam_panel != null:
		_exam_panel.visible = false
	if _result_panel != null:
		_result_panel.visible = false
	if _story_panel != null:
		_story_panel.visible = false


func show_story_card(title: String, speaker: String, text: String, has_next: bool) -> void:
	if _story_panel == null:
		return
	_story_title.text = title
	_story_speaker.text = speaker
	_story_text.text = text
	_story_next_btn.visible = has_next
	_story_panel.visible = true


func is_any_visible() -> bool:
	return (_exam_panel != null and _exam_panel.visible) or (_result_panel != null and _result_panel.visible) or (_story_panel != null and _story_panel.visible)


func _on_exam_started() -> void:
	if _result_panel != null:
		_result_panel.visible = false
	if _exam_panel != null:
		_exam_panel.visible = true
	if _penalty_label != null:
		_penalty_label.visible = false


func _on_stage_changed(stage_index: int, stage_name: String, _cp_index: int, cp_label: String) -> void:
	if _stage_label == null or _controller == null:
		return
	var total: int = _controller.get_stage_count()
	_stage_label.text = "项目 %d/%d：%s · %s" % [stage_index + 1, total, stage_name, cp_label]


func _on_score_changed(new_score: int, penalty_label: String, penalty_points: int) -> void:
	if _score_label != null:
		_score_label.text = "得分：%d" % new_score
		var col: Color = Color(0.60, 0.96, 0.72, 1.0) if new_score >= 80 else Color(1.0, 0.42, 0.34, 1.0)
		_score_label.add_theme_color_override("font_color", col)
	if not penalty_label.is_empty() and penalty_points > 0 and _penalty_label != null:
		_penalty_label.text = "%s -%d 分！" % [penalty_label, penalty_points]
		_penalty_label.visible = true
		_penalty_toast_timer = 2.6


func _on_exam_finished(did_pass: bool, final_score: int, elapsed: float, msg: String) -> void:
	if _exam_panel != null:
		_exam_panel.visible = false
	if _result_panel == null:
		return
	_result_title.text = "科目二合格！" if did_pass else "科目二未通过"
	_result_title.add_theme_color_override("font_color", Color(0.56, 0.96, 0.66, 1.0) if did_pass else Color(1.0, 0.46, 0.38, 1.0))
	_result_detail.text = "得分：%d 分 · 用时 %.1f 秒\n%s" % [final_score, elapsed, msg]
	_result_panel.visible = true


func _on_exam_cancelled() -> void:
	if _exam_panel != null:
		_exam_panel.visible = false
