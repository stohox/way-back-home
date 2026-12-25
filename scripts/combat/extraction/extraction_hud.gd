## 撤离突围战专属战术 HUD（ExtractionHud）
##
## 内容：
## - 左上角紧凑任务卡片（阶段标题 + 目标 + 🔑 车钥匙 / ⛽ 汽油桶 勾选 + 45s 坚守进度条 + 击杀/积分）
## - 顶部中央丧犬突袭红闪警示横幅
## - 结算弹窗（胜利/失败 + S / A / B 评级徽章 + 战绩统计 + 重新撤离 / 返回 按钮）
## - 默认隐藏，仅在撤离模式激活期间显示
class_name ExtractionHud
extends CanvasLayer

signal restart_requested()
signal exit_requested()

const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

var _serif_font: Font = null
var _root: Control = null
var _mission_card: PanelContainer = null
var _stage_badge_label: Label = null
var _objective_label: Label = null
var _key_check_label: Label = null
var _fuel_check_label: Label = null
var _holdout_box: VBoxContainer = null
var _holdout_bar: ProgressBar = null
var _holdout_text: Label = null
var _stats_line_label: Label = null

var _dog_warning_panel: PanelContainer = null
var _dog_warning_timer: float = 0.0

var _result_overlay: Control = null
var _result_title_label: Label = null
var _result_rank_label: Label = null
var _result_stats_label: Label = null
var _is_active: bool = false


func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(SERIF_FONT_PATH):
		_serif_font = load(SERIF_FONT_PATH) as Font
	_build_ui()
	set_hud_active(false)


func _build_ui() -> void:
	if _root != null:
		return

	_root = Control.new()
	_root.name = "ExtractionHudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# 1. 左上角紧凑战术任务卡片
	_mission_card = PanelContainer.new()
	_mission_card.name = "MissionCard"
	_mission_card.position = Vector2(20.0, 20.0)
	_mission_card.custom_minimum_size = Vector2(296.0, 0.0)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.06, 0.08, 0.10, 0.80)
	card_style.border_color = Color(0.95, 0.72, 0.24, 0.65)
	card_style.set_border_width_all(1)
	card_style.border_width_left = 4
	card_style.set_corner_radius_all(6)
	card_style.content_margin_left = 12.0
	card_style.content_margin_right = 12.0
	card_style.content_margin_top = 10.0
	card_style.content_margin_bottom = 10.0
	_mission_card.add_theme_stylebox_override("panel", card_style)
	_root.add_child(_mission_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_mission_card.add_child(vbox)

	var header := Label.new()
	header.text = "撤离突围 · 田六村 → 桥东市场"
	header.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	header.add_theme_color_override("font_color", Color(0.96, 0.78, 0.34))
	vbox.add_child(header)

	_stage_badge_label = Label.new()
	_stage_badge_label.text = "阶段 1/3 · 搜寻撤离物资"
	_stage_badge_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(17))
	_stage_badge_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.98))
	if _serif_font != null:
		_stage_badge_label.add_theme_font_override("font", _serif_font)
	vbox.add_child(_stage_badge_label)

	_objective_label = Label.new()
	_objective_label.text = "目标：收集车钥匙与备用汽油桶"
	_objective_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_objective_label.add_theme_color_override("font_color", Color(0.80, 0.85, 0.90))
	vbox.add_child(_objective_label)

	var supply_row := HBoxContainer.new()
	supply_row.add_theme_constant_override("separation", 16)
	vbox.add_child(supply_row)

	_key_check_label = Label.new()
	_key_check_label.text = "🔑 车钥匙 [ ]"
	_key_check_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_key_check_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	supply_row.add_child(_key_check_label)

	_fuel_check_label = Label.new()
	_fuel_check_label.text = "⛽ 汽油桶 [ ]"
	_fuel_check_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(13))
	_fuel_check_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	supply_row.add_child(_fuel_check_label)

	# 坚守撤离进度条
	_holdout_box = VBoxContainer.new()
	_holdout_box.add_theme_constant_override("separation", 3)
	_holdout_box.visible = false
	vbox.add_child(_holdout_box)

	_holdout_text = Label.new()
	_holdout_text.text = "引擎启动坚守：0.0 / 45.0s"
	_holdout_text.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(12))
	_holdout_text.add_theme_color_override("font_color", Color(0.42, 0.96, 1.0))
	_holdout_box.add_child(_holdout_text)

	_holdout_bar = ProgressBar.new()
	_holdout_bar.min_value = 0.0
	_holdout_bar.max_value = 45.0
	_holdout_bar.value = 0.0
	_holdout_bar.show_percentage = false
	_holdout_bar.custom_minimum_size = Vector2(260.0, 12.0)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.14, 0.18, 0.22, 0.9)
	bg_sb.set_corner_radius_all(4)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = Color(0.22, 0.88, 0.72, 1.0)
	fill_sb.set_corner_radius_all(4)
	_holdout_bar.add_theme_stylebox_override("background", bg_sb)
	_holdout_bar.add_theme_stylebox_override("fill", fill_sb)
	_holdout_box.add_child(_holdout_bar)

	_stats_line_label = Label.new()
	_stats_line_label.text = "丧犬 0  ·  丧尸 0  ·  积分 0"
	_stats_line_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(12))
	_stats_line_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.82))
	vbox.add_child(_stats_line_label)

	# 2. 顶部中央丧犬突袭警示条
	_dog_warning_panel = PanelContainer.new()
	_dog_warning_panel.name = "DogWarningPanel"
	_dog_warning_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_dog_warning_panel.position = Vector2(-150.0, 26.0)
	_dog_warning_panel.custom_minimum_size = Vector2(300.0, 38.0)
	_dog_warning_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dog_warning_panel.visible = false
	var warn_style := StyleBoxFlat.new()
	warn_style.bg_color = Color(0.55, 0.06, 0.05, 0.86)
	warn_style.border_color = Color(1.0, 0.34, 0.22, 0.95)
	warn_style.set_border_width_all(2)
	warn_style.set_corner_radius_all(6)
	warn_style.content_margin_left = 14.0
	warn_style.content_margin_right = 14.0
	warn_style.content_margin_top = 6.0
	warn_style.content_margin_bottom = 6.0
	_dog_warning_panel.add_theme_stylebox_override("panel", warn_style)
	_root.add_child(_dog_warning_panel)

	var warn_label := Label.new()
	warn_label.text = "⚠ 丧犬突袭 · 注意扑击！"
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warn_label.add_theme_font_size_override("font_size", 16)
	warn_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.82))
	_dog_warning_panel.add_child(warn_label)

	# 3. 胜利 / 失败结算卡片
	_result_overlay = Control.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.visible = false
	_root.add_child(_result_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.62)
	_result_overlay.add_child(dim)

	var result_panel := PanelContainer.new()
	result_panel.set_anchors_preset(Control.PRESET_CENTER)
	result_panel.position = Vector2(-210.0, -170.0)
	result_panel.custom_minimum_size = Vector2(420.0, 340.0)
	var rp_style := StyleBoxFlat.new()
	rp_style.bg_color = Color(0.07, 0.09, 0.12, 0.95)
	rp_style.border_color = Color(0.92, 0.74, 0.30, 0.85)
	rp_style.set_border_width_all(2)
	rp_style.set_corner_radius_all(10)
	rp_style.content_margin_left = 24.0
	rp_style.content_margin_right = 24.0
	rp_style.content_margin_top = 20.0
	rp_style.content_margin_bottom = 20.0
	result_panel.add_theme_stylebox_override("panel", rp_style)
	_result_overlay.add_child(result_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 12)
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	result_panel.add_child(rv)

	_result_title_label = Label.new()
	_result_title_label.text = "撤离成功"
	_result_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title_label.add_theme_font_size_override("font_size", 28)
	if _serif_font != null:
		_result_title_label.add_theme_font_override("font", _serif_font)
	rv.add_child(_result_title_label)

	_result_rank_label = Label.new()
	_result_rank_label.text = "评级：S"
	_result_rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_rank_label.add_theme_font_size_override("font_size", 36)
	_result_rank_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	if _serif_font != null:
		_result_rank_label.add_theme_font_override("font", _serif_font)
	rv.add_child(_result_rank_label)

	_result_stats_label = Label.new()
	_result_stats_label.text = ""
	_result_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats_label.add_theme_font_size_override("font_size", 15)
	_result_stats_label.add_theme_color_override("font_color", Color(0.86, 0.90, 0.94))
	rv.add_child(_result_stats_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	rv.add_child(btn_row)

	var btn_restart := Button.new()
	btn_restart.name = "BtnRestart"
	btn_restart.text = "重新撤离"
	btn_restart.custom_minimum_size = Vector2(132.0, 42.0)
	btn_restart.pressed.connect(func() -> void: restart_requested.emit())
	btn_row.add_child(btn_restart)

	var btn_exit := Button.new()
	btn_exit.name = "BtnExit"
	btn_exit.text = "返回"
	btn_exit.custom_minimum_size = Vector2(132.0, 42.0)
	btn_exit.pressed.connect(func() -> void: exit_requested.emit())
	btn_row.add_child(btn_exit)


func _process(delta: float) -> void:
	if not _is_active:
		return
	if _dog_warning_timer > 0.0 and _dog_warning_panel != null:
		_dog_warning_timer = maxf(0.0, _dog_warning_timer - delta)
		_dog_warning_panel.visible = _dog_warning_timer > 0.0
		var pulse: float = 0.72 + 0.28 * absf(sin(_dog_warning_timer * 14.0))
		_dog_warning_panel.modulate = Color(1.0, 1.0, 1.0, pulse)


func set_hud_active(active: bool) -> void:
	_is_active = active
	visible = active
	if not active:
		_dog_warning_timer = 0.0
		if _dog_warning_panel != null:
			_dog_warning_panel.visible = false
		if _result_overlay != null:
			_result_overlay.visible = false


func is_hud_active() -> bool:
	return _is_active and visible


func reset_hud() -> void:
	_dog_warning_timer = 0.0
	if _dog_warning_panel != null:
		_dog_warning_panel.visible = false
	if _result_overlay != null:
		_result_overlay.visible = false
	if _holdout_box != null:
		_holdout_box.visible = false
	if _holdout_bar != null:
		_holdout_bar.value = 0.0
	update_stage("STAGE_1_SUPPLY")
	update_supplies({"car_key": false, "fuel_can": false})


func update_stage(stage_name: String) -> void:
	if _stage_badge_label == null or _objective_label == null:
		return
	match stage_name:
		"STAGE_1_SUPPLY":
			_stage_badge_label.text = "阶段 1/3 · 搜寻撤离物资"
			_objective_label.text = "目标：收集车钥匙与备用汽油桶"
			if _holdout_box != null:
				_holdout_box.visible = false
		"STAGE_2_CROSS_BRIDGE":
			_stage_badge_label.text = "阶段 2/3 · 突围跨桥"
			_objective_label.text = "目标：前往桥东市场撤离车辆信标"
			if _holdout_box != null:
				_holdout_box.visible = false
		"STAGE_3_HOLD_EVAC":
			_stage_badge_label.text = "阶段 3/3 · 坚守撤离点"
			_objective_label.text = "目标：启动引擎并坚守 45 秒"
			if _holdout_box != null:
				_holdout_box.visible = true
		"VICTORY":
			_stage_badge_label.text = "撤离成功"
			_objective_label.text = "全员安全驶离桥东市场"
		"FAILED":
			_stage_badge_label.text = "撤离失败"
			_objective_label.text = "行动中止"


func update_supplies(collected_map: Dictionary) -> void:
	var has_key: bool = bool(collected_map.get("car_key", false))
	var has_fuel: bool = bool(collected_map.get("fuel_can", false))
	if _key_check_label != null:
		_key_check_label.text = "🔑 车钥匙 %s" % ("[✓]" if has_key else "[ ]")
		_key_check_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.56) if has_key else Color(0.92, 0.92, 0.92))
	if _fuel_check_label != null:
		_fuel_check_label.text = "⛽ 汽油桶 %s" % ("[✓]" if has_fuel else "[ ]")
		_fuel_check_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.56) if has_fuel else Color(0.92, 0.92, 0.92))


func update_holdout(elapsed: float, duration: float) -> void:
	if _holdout_box != null:
		_holdout_box.visible = true
	if _holdout_bar != null:
		_holdout_bar.max_value = maxf(1.0, duration)
		_holdout_bar.value = clampf(elapsed, 0.0, duration)
	if _holdout_text != null:
		_holdout_text.text = "引擎启动坚守：%.1f / %.1fs" % [elapsed, duration]


func update_stats(summary: Dictionary) -> void:
	var dogs: int = int(summary.get("dog_kills", 0))
	var zombies: int = int(summary.get("zombie_kills", 0))
	var score: int = int(summary.get("score", 0))
	if _stats_line_label != null:
		_stats_line_label.text = "丧犬 %d  ·  丧尸 %d  ·  积分 %d" % [dogs, zombies, score]


func trigger_dog_warning(duration: float = 2.0) -> void:
	if not _is_active or _dog_warning_panel == null:
		return
	_dog_warning_timer = maxf(_dog_warning_timer, duration)
	_dog_warning_panel.visible = true


func show_result(victory: bool, rank: String, summary: Dictionary) -> void:
	if _result_overlay == null:
		return
	_dog_warning_timer = 0.0
	if _dog_warning_panel != null:
		_dog_warning_panel.visible = false
	_result_overlay.visible = true

	if victory:
		_result_title_label.text = "撤离成功"
		_result_title_label.add_theme_color_override("font_color", Color(0.34, 1.0, 0.62))
		_result_rank_label.text = "评级：%s" % rank
		match rank:
			"S":
				_result_rank_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.20))
			"A":
				_result_rank_label.add_theme_color_override("font_color", Color(0.45, 0.92, 1.0))
			_:
				_result_rank_label.add_theme_color_override("font_color", Color(0.82, 0.86, 0.90))
	else:
		_result_title_label.text = "撤离失败"
		_result_title_label.add_theme_color_override("font_color", Color(1.0, 0.30, 0.26))
		_result_rank_label.text = "未撤离"
		_result_rank_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36))

	var elapsed: float = float(summary.get("elapsed_time", 0.0))
	var dogs: int = int(summary.get("dog_kills", 0))
	var zombies: int = int(summary.get("zombie_kills", 0))
	var headshots: int = int(summary.get("headshots", 0))
	var dodges: int = int(summary.get("perfect_dodges", 0))
	var score: int = int(summary.get("score", 0))
	_result_stats_label.text = "用时：%.1fs\n丧犬击杀：%d   丧尸击杀：%d\n爆头：%d   完美闪避：%d\n总积分：%d" % [
		elapsed, dogs, zombies, headshots, dodges, score
	]
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_result_visible() -> bool:
	return _result_overlay != null and _result_overlay.visible
