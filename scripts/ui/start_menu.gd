## 开始菜单脚本（双时代动态背景 + 存档摘要 + 设置面板接入）
extends Control

@onready var continue_button: Button = $CenterBox/VBoxContainer/ContinueButton
@onready var new_game_button: Button = $CenterBox/VBoxContainer/NewGameButton
@onready var combat_button: Button = $CenterBox/VBoxContainer/CombatModeButton
@onready var settings_button: Button = $CenterBox/VBoxContainer/SettingsButton
@onready var quit_button: Button = $CenterBox/VBoxContainer/QuitButton
@onready var title_label: Label = $CenterBox/TitleLabel
@onready var subtitle_label: Label = $CenterBox/SubtitleLabel
@onready var save_info_label: Label = $CenterBox/SaveInfoLabel
@onready var center_box: VBoxContainer = $CenterBox
@onready var bg_2026: TextureRect = $Bg2026
@onready var era_caption: Label = $EraCaption

@export var force_mobile_layout: bool = false

var _confirm_dialog: ConfirmationDialog = null
var _settings_instance: Node = null
var _bg_tween: Tween = null
var _showing_2026: bool = false
var _is_mobile_layout: bool = false

const SCENE_NAMES := {
	"zhangbang_town": "张塝镇",
	"tianliu_village": "田六村",
	"qiaodong_market": "桥东市场",
	"central_school": "中心小学 / 华毅学校",
}


func _ready() -> void:
	_apply_cinema_serif_fonts()
	_update_continue_button_state()
	if OS.has_feature("android") or force_mobile_layout:
		_apply_mobile_entry_layout()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if AudioBus != null and AudioBus.has_method("ensure_menu_music"):
		AudioBus.call("ensure_menu_music")
	_start_dual_era_cycle()
	if FeatureFlags.is_enabled("update_checker") and get_node_or_null("UpdateChecker") == null:
		var checker := UpdateChecker.new()
		checker.name = "UpdateChecker"
		add_child(checker)
		checker.setup(true)


func _apply_cinema_serif_fonts() -> void:
	if not ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		return
	var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
	if serif == null:
		return
	if title_label != null:
		title_label.add_theme_font_override("font", serif)
	if subtitle_label != null:
		subtitle_label.add_theme_font_override("font", serif)
	if era_caption != null:
		era_caption.add_theme_font_override("font", serif)


func _make_mobile_style(bg_col: Color, border_col: Color, border_w: int = 2, radius: int = 16) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _style_mobile_button(btn: Button, primary: bool, height: float, font_sz: int) -> void:
	btn.custom_minimum_size = Vector2(0.0, height)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_sz)
	if primary:
		btn.add_theme_color_override("font_color", Color(0.12, 0.09, 0.04, 1.0))
		btn.add_theme_stylebox_override("normal", _make_mobile_style(Color(0.95, 0.80, 0.44, 0.96), Color(1.0, 0.94, 0.72, 1.0), 2, 18))
		btn.add_theme_stylebox_override("hover", _make_mobile_style(Color(0.98, 0.85, 0.52, 0.98), Color(1.0, 0.96, 0.80, 1.0), 2, 18))
		btn.add_theme_stylebox_override("pressed", _make_mobile_style(Color(0.84, 0.68, 0.32, 0.98), Color(1.0, 0.92, 0.68, 1.0), 2, 18))
	else:
		btn.add_theme_color_override("font_color", Color(0.96, 0.94, 0.88, 0.98))
		btn.add_theme_stylebox_override("normal", _make_mobile_style(Color(0.11, 0.13, 0.18, 0.78), Color(0.95, 0.88, 0.72, 0.40), 2, 16))
		btn.add_theme_stylebox_override("hover", _make_mobile_style(Color(0.16, 0.19, 0.25, 0.86), Color(0.98, 0.90, 0.70, 0.65), 2, 16))
		btn.add_theme_stylebox_override("pressed", _make_mobile_style(Color(0.22, 0.25, 0.32, 0.92), Color(1.0, 0.90, 0.56, 0.88), 2, 16))
	btn.add_theme_stylebox_override("disabled", _make_mobile_style(Color(0.08, 0.09, 0.12, 0.46), Color(0.60, 0.60, 0.60, 0.22), 1, 16))


## 手机端专属横屏分栏入口布局（避开刘海/挖孔安全区 + 左侧大标题/存档卡片 + 右侧右手拇指大按钮操作卡）
func _apply_mobile_entry_layout() -> void:
	_is_mobile_layout = true
	if center_box == null:
		return

	var safe_pad_x := 64.0
	var safe_pad_y := 40.0
	if OS.has_feature("android"):
		var safe := DisplayServer.get_display_safe_area()
		var win_sz := DisplayServer.window_get_size()
		if win_sz.x > 0 and safe.size.x > 0:
			var left_inset := float(safe.position.x)
			var right_inset := float(win_sz.x - (safe.position.x + safe.size.x))
			var scale_x := 1920.0 / float(win_sz.x)
			safe_pad_x = maxf(64.0, maxf(left_inset, right_inset) * scale_x + 28.0)

	var mobile_root := HBoxContainer.new()
	mobile_root.name = "MobileEntryLayout"
	mobile_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	mobile_root.offset_left = safe_pad_x
	mobile_root.offset_right = -safe_pad_x
	mobile_root.offset_top = safe_pad_y
	mobile_root.offset_bottom = -safe_pad_y
	mobile_root.add_theme_constant_override("separation", 48)
	add_child(mobile_root)

	# 左侧：标题与氛围文案区（占宽阔视觉面，不遮挡中景建筑）
	var left_col := VBoxContainer.new()
	left_col.name = "MobileBrandColumn"
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	left_col.add_theme_constant_override("separation", 14)
	mobile_root.add_child(left_col)

	title_label.reparent(left_col)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title_label.add_theme_font_size_override("font_size", 104)

	subtitle_label.reparent(left_col)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	subtitle_label.add_theme_font_size_override("font_size", 24)

	var info_card := PanelContainer.new()
	info_card.name = "MobileSaveCard"
	info_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info_card.add_theme_stylebox_override("panel", _make_mobile_style(Color(0.06, 0.08, 0.12, 0.68), Color(0.95, 0.85, 0.60, 0.42), 2, 14))
	left_col.add_child(info_card)

	var info_margin := MarginContainer.new()
	info_margin.add_theme_constant_override("margin_left", 20)
	info_margin.add_theme_constant_override("margin_right", 20)
	info_margin.add_theme_constant_override("margin_top", 12)
	info_margin.add_theme_constant_override("margin_bottom", 12)
	info_card.add_child(info_margin)

	save_info_label.reparent(info_margin)
	save_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	save_info_label.add_theme_font_size_override("font_size", 20)

	var touch_hint := Label.new()
	touch_hint.name = "MobileTouchHint"
	touch_hint.text = "✦ 已开启触控手柄模式 · 左摇杆移动 · 右滑视野 · 支持自定义按键布局"
	touch_hint.add_theme_font_size_override("font_size", 17)
	touch_hint.add_theme_color_override("font_color", Color(0.90, 0.88, 0.80, 0.84))
	touch_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	touch_hint.add_theme_constant_override("shadow_offset_x", 1)
	touch_hint.add_theme_constant_override("shadow_offset_y", 1)
	left_col.add_child(touch_hint)

	# 右侧：拇指友好毛玻璃操作面板（主操作置顶放大，次级按钮双列整齐排布）
	var right_card := PanelContainer.new()
	right_card.name = "MobileActionCard"
	right_card.custom_minimum_size = Vector2(440.0, 0.0)
	right_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_card.add_theme_stylebox_override("panel", _make_mobile_style(Color(0.06, 0.08, 0.12, 0.78), Color(0.95, 0.84, 0.58, 0.52), 2, 22))
	mobile_root.add_child(right_card)

	var card_margin := MarginContainer.new()
	card_margin.add_theme_constant_override("margin_left", 24)
	card_margin.add_theme_constant_override("margin_right", 24)
	card_margin.add_theme_constant_override("margin_top", 24)
	card_margin.add_theme_constant_override("margin_bottom", 24)
	right_card.add_child(card_margin)

	var action_vbox := VBoxContainer.new()
	action_vbox.add_theme_constant_override("separation", 14)
	card_margin.add_child(action_vbox)

	var has_save := not continue_button.disabled
	if has_save:
		continue_button.reparent(action_vbox)
		new_game_button.reparent(action_vbox)
		_style_mobile_button(continue_button, true, 68.0, 26)
		_style_mobile_button(new_game_button, false, 58.0, 22)
	else:
		new_game_button.reparent(action_vbox)
		continue_button.reparent(action_vbox)
		_style_mobile_button(new_game_button, true, 68.0, 26)
		_style_mobile_button(continue_button, false, 54.0, 21)

	combat_button.reparent(action_vbox)
	_style_mobile_button(combat_button, false, 58.0, 22)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 12)
	action_vbox.add_child(sub_row)

	settings_button.reparent(sub_row)
	quit_button.reparent(sub_row)
	_style_mobile_button(settings_button, false, 54.0, 21)
	_style_mobile_button(quit_button, false, 54.0, 21)

	# 时代角标移至左下安全区，避开右侧按钮卡片
	era_caption.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	era_caption.offset_left = safe_pad_x
	era_caption.offset_right = safe_pad_x + 360.0
	era_caption.offset_top = -54.0
	era_caption.offset_bottom = -20.0
	era_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	era_caption.add_theme_font_size_override("font_size", 20)

	center_box.visible = false


func _start_dual_era_cycle() -> void:
	_bg_tween = create_tween().set_loops()
	_bg_tween.tween_interval(5.0)
	_bg_tween.tween_callback(func(): era_caption.text = "田六村 · 2026")
	_bg_tween.tween_property(bg_2026, "modulate:a", 1.0, 2.2).set_trans(Tween.TRANS_SINE)
	_bg_tween.tween_interval(5.0)
	_bg_tween.tween_callback(func(): era_caption.text = "田六村 · 2008")
	_bg_tween.tween_property(bg_2026, "modulate:a", 0.0, 2.2).set_trans(Tween.TRANS_SINE)


func _update_continue_button_state() -> void:
	var status := GameState.check_save_status()
	match status:
		0:
			continue_button.disabled = true
			save_info_label.text = "十八年光阴，从村口出发"
			GameLogger.info("无存档，继续按钮禁用")
		1:
			continue_button.disabled = false
			var preview := GameState.get_save_preview()
			var loc: String = SCENE_NAMES.get(preview.get("current_scene_id", "tianliu_village"), "田六村")
			var era: String = str(preview.get("current_era", "2008"))
			var cnt: int = int(preview.get("triggered_count", 0))
			var tot: int = int(preview.get("total_count", 10))
			save_info_label.text = "上次进度：%s · %s · 已找回 %d/%d 段记忆" % [loc, era, cnt, tot]
			GameLogger.info("存档有效，继续按钮启用")
		2:
			continue_button.disabled = true
			save_info_label.text = "存档文件异常，请开始新游戏"
			GameLogger.warning("存档损坏，继续按钮禁用")


func _on_continue_pressed() -> void:
	if GameState.load_game():
		GameLogger.info("继续游戏：场景=%s 时点=%s" % [GameState.current_scene_id, GameState.current_era])
		_load_game_scene()
	else:
		GameLogger.error("读档失败")


func _set_menu_buttons_disabled(disabled: bool) -> void:
	if continue_button != null:
		continue_button.disabled = disabled or GameState.check_save_status() != 1
	if new_game_button != null:
		new_game_button.disabled = disabled
	if combat_button != null:
		combat_button.disabled = disabled
	if settings_button != null:
		settings_button.disabled = disabled


func _on_combat_mode_pressed() -> void:
	GameLogger.info("进入独立生化危机 · 撤离突围模式（零存档污染）")
	CombatArenaScene.pending_launch_mode = "extraction" if FeatureFlags.is_enabled("extraction_combat_mode") else ""
	CombatArenaScene.return_scene_path = ""
	GameState.is_combat_session = true
	_set_menu_buttons_disabled(true)
	if _confirm_dialog != null and is_instance_valid(_confirm_dialog):
		_confirm_dialog.hide()
	if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
		SceneManager.load_scene_file_async("res://scenes/combat/tianliu_combat.tscn", "正在前往 · 生化危机撤离突围", "2026", "tianliu_combat")
	else:
		get_tree().change_scene_to_file("res://scenes/combat/tianliu_combat.tscn")


func _on_new_game_pressed() -> void:
	if GameState.check_save_status() > 0:
		_show_confirm_dialog()
	else:
		_start_new_game()


func _show_confirm_dialog() -> void:
	if _confirm_dialog == null:
		_confirm_dialog = ConfirmationDialog.new()
		_confirm_dialog.title = "开始新游戏"
		_confirm_dialog.dialog_text = "将覆盖现有存档，确认重新开始归乡之旅？"
		_confirm_dialog.ok_button_text = "确认"
		_confirm_dialog.cancel_button_text = "取消"
		_confirm_dialog.confirmed.connect(_start_new_game)
		add_child(_confirm_dialog)
	_confirm_dialog.popup_centered()


func _start_new_game() -> void:
	if _confirm_dialog != null and is_instance_valid(_confirm_dialog):
		_confirm_dialog.hide()
	_set_menu_buttons_disabled(true)
	GameState.reset_to_initial()
	GameState.current_scene_id = "zhangbang_town"
	GameLogger.info("开始新游戏（无缝张塝镇）")
	_load_game_scene()


func _load_game_scene() -> void:
	if _confirm_dialog != null and is_instance_valid(_confirm_dialog):
		_confirm_dialog.hide()
	_set_menu_buttons_disabled(true)
	var scene_id: String = GameState.current_scene_id
	if scene_id in ["tianliu_village", "qiaodong_market", "central_school"]:
		# 兼容 v1 旧存档或按区域进入无缝主世界并落在对应地标
		if SceneManager != null:
			SceneManager.pending_fast_travel_id = scene_id
		scene_id = "zhangbang_town"
	var scene_meta := _find_scene_by_id(scene_id)
	var scene_file: String = scene_meta.get("scene_file", "res://scenes/world/zhangbang_town.tscn")
	if scene_file.is_empty():
		scene_file = "res://scenes/world/zhangbang_town.tscn"
	var sname: String = str(scene_meta.get("name", SCENE_NAMES.get(scene_id, "张塝镇")))
	EraController.current_era = GameState.current_era
	if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
		SceneManager.load_scene_file_async(scene_file, "正在前往 · %s · %s" % [sname, GameState.current_era], GameState.current_era, scene_id)
	else:
		get_tree().change_scene_to_file(scene_file)


func _find_scene_by_id(scene_id: String) -> Dictionary:
	if SceneManager != null:
		return SceneManager._find_scene_by_id(scene_id)
	return {}


func _on_settings_pressed() -> void:
	if _settings_instance != null and is_instance_valid(_settings_instance):
		return
	var packed := load("res://scenes/ui/settings_menu.tscn") as PackedScene
	if packed == null:
		return
	_settings_instance = packed.instantiate()
	add_child(_settings_instance)
	if _settings_instance.has_signal("closed"):
		_settings_instance.closed.connect(func(): _settings_instance = null)


func _on_quit_pressed() -> void:
	get_tree().quit()
