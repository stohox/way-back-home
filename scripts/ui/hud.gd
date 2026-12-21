## HUD（抬头显示 + 极简准星 + 年代水印 + Tab 记忆手账）
extends CanvasLayer

@onready var crosshair: ColorRect = $Root/Crosshair
@onready var era_badge: Label = $Root/EraBadge
@onready var memory_badge: Label = $Root/MemoryBadge
@onready var controls_hint: Label = $Root/ControlsHint
@onready var interaction_prompt: Label = $Root/InteractionPrompt
@onready var subtitle_label: Label = $Root/SubtitleLabel
@onready var subtitle_background: ColorRect = $Root/SubtitleBackground
@onready var journal_overlay: Control = $Root/JournalOverlay
@onready var journal_text: RichTextLabel = $Root/JournalOverlay/Panel/Margin/VBox/Scroll/JournalText

const SUBTITLE_FADE_IN := 0.3
const SUBTITLE_FADE_OUT := 0.5

const SCENE_TITLES := {
	"tianliu_village": "田六村",
	"qiaodong_market": "桥东市场",
	"central_school": "中心小学 / 华毅学校",
	"zhangbang_town": "张塝镇",
}

const OBJECT_CATALOG := [
	{"id": "old_camera", "name": "旧胶片相机", "scene": "tianliu_village", "narr": "tianliu_camera_2008"},
	{"id": "water_well", "name": "露天水井", "scene": "tianliu_village", "narr": "tianliu_well_2008"},
	{"id": "calendar_2008", "name": "2008年8月挂历", "scene": "tianliu_village", "narr": "tianliu_calendar_2008"},
	{"id": "radio", "name": "旧收音机", "scene": "tianliu_village", "narr": "tianliu_radio_2008"},
	{"id": "abacus", "name": "木算盘", "scene": "qiaodong_market", "narr": "market_abacus_2008"},
	{"id": "old_freezer", "name": "老冰柜", "scene": "qiaodong_market", "narr": "market_freezer_2008"},
	{"id": "riverside_bike", "name": "桥边旧自行车", "scene": "qiaodong_market", "narr": "market_bike_2008"},
	{"id": "iron_gate", "name": "铁栅栏校门", "scene": "central_school", "narr": "school_gate_2008"},
	{"id": "blackboard", "name": "黑板报", "scene": "central_school", "narr": "school_blackboard_2008"},
	{"id": "bike_shed", "name": "自行车棚", "scene": "central_school", "narr": "school_bikeshed_2008"},
]

const CharacterPreview3D := preload("res://scripts/ui/character_preview_3d.gd")

var _subtitle_tween: Tween = null
var _journal_open: bool = false
var _backpack_open: bool = false
var _photo_mode_active: bool = false
var _toast_label: Label = null
var _toast_tween: Tween = null
var _flash_rect: ColorRect = null
var _photo_bar: PanelContainer = null
var _backpack_overlay: Control = null
var _backpack_char_preview: SubViewportContainer = null
var _backpack_item_preview: SubViewportContainer = null
var _backpack_list_box: VBoxContainer = null
var _backpack_detail_title: Label = null
var _backpack_detail_desc: RichTextLabel = null
var _backpack_count_label: Label = null
var _selected_backpack_id: String = ""
var _town_map_open: bool = false
var _town_map_ui: Node = null
var _quest_panel: PanelContainer = null
var _quest_title_lbl: Label = null
var _quest_step_lbl: Label = null
var _compass_panel: PanelContainer = null
var _compass_lbl: Label = null
var _tracked_world_pos: Vector3 = Vector3.ZERO
var _has_tracked_pos: bool = false
var _has_custom_waypoint: bool = false
var _custom_waypoint_pos: Vector3 = Vector3.ZERO
var _custom_waypoint_label: String = "导航点"


func _ready() -> void:
	interaction_prompt.visible = false
	subtitle_label.visible = false
	subtitle_background.visible = false
	subtitle_label.modulate.a = 0.0
	subtitle_background.modulate.a = 0.0
	journal_overlay.visible = false

	_refresh_memory_badge()
	GameState.state_changed.connect(_refresh_memory_badge)
	GameState.backpack_updated.connect(_refresh_backpack_ui)

	if OS.has_feature("android"):
		# Android 上将记忆计数移至左上角年代下方，彻底避开右上角触控快捷栏；并隐藏桌面键鼠提示
		if memory_badge != null:
			memory_badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
			memory_badge.offset_left = 26.0
			memory_badge.offset_top = 60.0
			memory_badge.offset_right = 380.0
			memory_badge.offset_bottom = 90.0
			memory_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		if controls_hint != null:
			controls_hint.visible = false
	else:
		# 7 秒后温和淡出左下角操作指引
		_fade_controls_hint()
	_create_toast_and_flash()
	_create_photo_mode_bar()
	_create_backpack_overlay()
	_create_quest_and_compass_ui()
	_connect_quest_signals()


func _create_toast_and_flash() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	_flash_rect = ColorRect.new()
	_flash_rect.name = "PhotoFlash"
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(1.0, 0.98, 0.92, 0.0)
	_flash_rect.visible = false
	root_ctrl.add_child(_flash_rect)

	_toast_label = Label.new()
	_toast_label.name = "ToastLabel"
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.offset_left = -260.0
	_toast_label.offset_top = 64.0
	_toast_label.offset_right = 260.0
	_toast_label.offset_bottom = 98.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.84, 0.96))
	_toast_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_toast_label.add_theme_constant_override("shadow_offset_x", 1)
	_toast_label.add_theme_constant_override("shadow_offset_y", 2)
	_toast_label.add_theme_font_size_override("font_size", 18)
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.visible = false
	root_ctrl.add_child(_toast_label)


func show_toast(text: String, duration: float = 2.0) -> void:
	if _toast_label == null:
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_label.text = text
	_toast_label.modulate.a = 0.0
	_toast_label.visible = true
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_label, "modulate:a", 1.0, 0.16)
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(func(): _toast_label.visible = false)


func play_photo_flash() -> void:
	if _flash_rect == null:
		return
	_flash_rect.color = Color(1.0, 0.98, 0.92, 0.72)
	_flash_rect.visible = true
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.0, 0.24)
	tw.tween_callback(func(): _flash_rect.visible = false)


func _fade_controls_hint() -> void:
	var tw := create_tween()
	tw.tween_interval(7.5)
	tw.tween_property(controls_hint, "modulate:a", 0.0, 1.5)
	tw.tween_callback(func(): controls_hint.visible = false)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB:
			if _photo_mode_active:
				return
			if _backpack_open:
				close_backpack()
			if _town_map_open:
				close_town_map()
			if _journal_open:
				close_journal()
			else:
				open_journal()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("backpack") or event.keycode == KEY_B or event.physical_keycode == KEY_B:
			if _photo_mode_active:
				return
			if _journal_open:
				close_journal()
			if _town_map_open:
				close_town_map()
			if _backpack_open:
				close_backpack()
			else:
				open_backpack()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("open_map") or event.keycode == KEY_M or event.physical_keycode == KEY_M:
			if _photo_mode_active or EraController.is_transitioning or NarrationSystem.is_playing:
				return
			if _journal_open:
				close_journal()
			if _backpack_open:
				close_backpack()
			if _town_map_open:
				close_town_map()
			else:
				open_town_map()
			get_viewport().set_input_as_handled()


func set_location_and_era(scene_id: String, era: String) -> void:
	var loc_name: String = SCENE_TITLES.get(scene_id, "田六村")
	if scene_id == "central_school":
		loc_name = "中心小学" if era == "2008" else "华毅学校"
	era_badge.text = "%s · %s" % [loc_name, era]
	if era == "2008":
		era_badge.add_theme_color_override("font_color", Color(1.0, 0.90, 0.68, 0.96))
	else:
		era_badge.add_theme_color_override("font_color", Color(0.84, 0.92, 1.0, 0.96))


func _refresh_memory_badge() -> void:
	var cnt := GameState.triggered_objects.size()
	var tot := GameState.ALL_OBJECTS.size()
	var bp_cnt := GameState.get_backpack_count()
	if OS.has_feature("android"):
		memory_badge.text = "记忆 %d/%d · 背包 %d/%d" % [cnt, tot, bp_cnt, tot]
	else:
		memory_badge.text = "记忆 %d/%d · 背包 %d/%d  [B 背包] [Tab 手账]" % [cnt, tot, bp_cnt, tot]
	if _journal_open:
		_rebuild_journal_content()
	if _backpack_open:
		_refresh_backpack_ui()


func is_journal_open() -> bool:
	return _journal_open


func is_backpack_open() -> bool:
	return _backpack_open


func is_any_overlay_open() -> bool:
	var dlg_open := DialogueManager != null and DialogueManager.is_active
	return _journal_open or _backpack_open or _photo_mode_active or _town_map_open or dlg_open


func register_town_map_ui(map_ui: Node) -> void:
	_town_map_ui = map_ui


func open_town_map() -> void:
	if _town_map_ui != null and _town_map_ui.has_method("open_map"):
		_town_map_open = true
		crosshair.visible = false
		_town_map_ui.call("open_map")
	else:
		show_toast("当前仅在张塝镇主世界支持 M 键快速传送地图", 2.0)


func close_town_map() -> void:
	_town_map_open = false
	if _town_map_ui != null and _town_map_ui.has_method("close_map"):
		_town_map_ui.call("close_map")
	crosshair.visible = not is_any_overlay_open()
	if not OS.has_feature("android") and not get_tree().paused and not is_any_overlay_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func open_journal() -> void:
	_journal_open = true
	AudioBus.play_sfx("ui_click", -6.0)
	_rebuild_journal_content()
	journal_overlay.visible = true
	crosshair.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_journal() -> void:
	_journal_open = false
	journal_overlay.visible = false
	crosshair.visible = true
	if not OS.has_feature("android") and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _rebuild_journal_content() -> void:
	var groups := [
		["tianliu_village", "一、田六村"],
		["qiaodong_market", "二、桥东市场"],
		["central_school", "三、中心小学 / 华毅学校"],
	]
	var lines: PackedStringArray = []
	for g in groups:
		var sid: String = g[0]
		var title: String = g[1]
		lines.append("[b][color=#f6d798]%s[/color][/b]" % title)
		for item in OBJECT_CATALOG:
			if item["scene"] != sid:
				continue
			var oid: String = item["id"]
			var oname: String = item["name"]
			if oid in GameState.triggered_objects:
				var narr := NarrationSystem.get_narration(item["narr"])
				var excerpt: String = narr.get("text", "")
				lines.append("  [color=#a8e6a3]✦ %s[/color]  [color=#d8d4c8]%s[/color]" % [oname, excerpt])
			else:
				lines.append("  [color=#8c8a86]○ %s（尚未触碰这段记忆）[/color]" % oname)
		lines.append("")
	journal_text.text = "\n".join(lines)


func show_interaction_prompt(text: String) -> void:
	if interaction_prompt.text != text or not interaction_prompt.visible:
		interaction_prompt.text = text
		interaction_prompt.visible = true
	crosshair.color = Color(1.0, 0.90, 0.52, 0.98)
	crosshair.scale = Vector2(1.6, 1.6)


func hide_interaction_prompt() -> void:
	interaction_prompt.visible = false
	crosshair.color = Color(1.0, 1.0, 1.0, 0.70)
	crosshair.scale = Vector2(1.0, 1.0)


func show_subtitle(text: String) -> void:
	if _subtitle_tween != null and _subtitle_tween.is_valid():
		_subtitle_tween.kill()

	subtitle_label.text = text
	subtitle_label.visible = true
	subtitle_background.visible = true

	_subtitle_tween = create_tween()
	_subtitle_tween.set_parallel(true)
	_subtitle_tween.tween_property(subtitle_label, "modulate:a", 1.0, SUBTITLE_FADE_IN)
	_subtitle_tween.tween_property(subtitle_background, "modulate:a", 1.0, SUBTITLE_FADE_IN)


func hide_subtitle() -> void:
	if _subtitle_tween != null and _subtitle_tween.is_valid():
		_subtitle_tween.kill()

	_subtitle_tween = create_tween()
	_subtitle_tween.set_parallel(true)
	_subtitle_tween.tween_property(subtitle_label, "modulate:a", 0.0, SUBTITLE_FADE_OUT)
	_subtitle_tween.tween_property(subtitle_background, "modulate:a", 0.0, SUBTITLE_FADE_OUT)
	_subtitle_tween.chain().tween_callback(func():
		subtitle_label.visible = false
		subtitle_background.visible = false
	)


func _create_photo_mode_bar() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	_photo_bar = PanelContainer.new()
	_photo_bar.name = "PhotoModeBar"
	_photo_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_photo_bar.offset_left = -360.0
	_photo_bar.offset_top = -92.0
	_photo_bar.offset_right = 360.0
	_photo_bar.offset_bottom = -28.0
	_photo_bar.visible = false
	root_ctrl.add_child(_photo_bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_photo_bar.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	margin.add_child(hbox)

	var hint := Label.new()
	hint.text = "拍照观察视角 · 左键拖拽旋转 · 滚轮缩放"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", 15)
	hbox.add_child(hint)

	var snap_btn := Button.new()
	snap_btn.text = "快门留念 (P / Space)"
	snap_btn.custom_minimum_size = Vector2(165, 36)
	snap_btn.pressed.connect(func():
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.has_method("take_photo"):
			await player.call("take_photo")
			if player.has_method("exit_photo_mode"):
				player.call("exit_photo_mode")
	)
	hbox.add_child(snap_btn)

	var exit_btn := Button.new()
	exit_btn.text = "退出 (ESC)"
	exit_btn.custom_minimum_size = Vector2(105, 36)
	exit_btn.pressed.connect(func():
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.has_method("exit_photo_mode"):
			player.call("exit_photo_mode")
	)
	hbox.add_child(exit_btn)


func set_photo_mode_ui(active: bool) -> void:
	_photo_mode_active = active
	if _photo_bar != null:
		_photo_bar.visible = active
	if crosshair != null:
		crosshair.visible = not is_any_overlay_open()
	_sync_quest_hud_visibility()


func _create_backpack_overlay() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	_backpack_overlay = Control.new()
	_backpack_overlay.name = "BackpackOverlay"
	_backpack_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backpack_overlay.visible = false
	root_ctrl.add_child(_backpack_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.03, 0.05, 0.80)
	_backpack_overlay.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -460.0
	panel.offset_top = -290.0
	panel.offset_right = 460.0
	panel.offset_bottom = 290.0
	_backpack_overlay.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(main_vbox)

	var header_hbox := HBoxContainer.new()
	main_vbox.add_child(header_hbox)

	var title := Label.new()
	title.text = "主角随身背包"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 24)
	header_hbox.add_child(title)

	_backpack_count_label = Label.new()
	_backpack_count_label.text = "已收集 0 / 10"
	_backpack_count_label.add_theme_color_override("font_color", Color(0.96, 0.86, 0.58, 1.0))
	_backpack_count_label.add_theme_font_size_override("font_size", 18)
	header_hbox.add_child(_backpack_count_label)

	var body_hbox := HBoxContainer.new()
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 18)
	main_vbox.add_child(body_hbox)

	# 左侧：主角 3D 建模展示
	var left_vbox := VBoxContainer.new()
	left_vbox.custom_minimum_size = Vector2(300, 0)
	left_vbox.add_theme_constant_override("separation", 6)
	body_hbox.add_child(left_vbox)

	var char_title := Label.new()
	char_title.text = "主角模型（左键拖拽旋转 · 滚轮缩放）"
	char_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	char_title.add_theme_font_size_override("font_size", 14)
	char_title.add_theme_color_override("font_color", Color(0.84, 0.82, 0.76, 0.95))
	left_vbox.add_child(char_title)

	_backpack_char_preview = CharacterPreview3D.new()
	_backpack_char_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vbox.add_child(_backpack_char_preview)

	# 右侧：收集物品列表 + 选中物件详情与 3D 预览
	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 10)
	body_hbox.add_child(right_vbox)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_child(scroll)

	_backpack_list_box = VBoxContainer.new()
	_backpack_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_backpack_list_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_backpack_list_box)

	var detail_panel := PanelContainer.new()
	detail_panel.custom_minimum_size = Vector2(0, 155)
	right_vbox.add_child(detail_panel)

	var detail_margin := MarginContainer.new()
	detail_margin.add_theme_constant_override("margin_left", 12)
	detail_margin.add_theme_constant_override("margin_right", 12)
	detail_margin.add_theme_constant_override("margin_top", 10)
	detail_margin.add_theme_constant_override("margin_bottom", 10)
	detail_panel.add_child(detail_margin)

	var detail_hbox := HBoxContainer.new()
	detail_hbox.add_theme_constant_override("separation", 12)
	detail_margin.add_child(detail_hbox)

	_backpack_item_preview = CharacterPreview3D.new()
	_backpack_item_preview.default_model_path = ""
	_backpack_item_preview.target_model_height = 0.9
	_backpack_item_preview.custom_minimum_size = Vector2(130, 130)
	detail_hbox.add_child(_backpack_item_preview)

	var detail_text_vbox := VBoxContainer.new()
	detail_text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_text_vbox.add_theme_constant_override("separation", 4)
	detail_hbox.add_child(detail_text_vbox)

	_backpack_detail_title = Label.new()
	_backpack_detail_title.text = "点击左侧列表查看已收集物件"
	_backpack_detail_title.add_theme_font_size_override("font_size", 17)
	_backpack_detail_title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.62, 1.0))
	detail_text_vbox.add_child(_backpack_detail_title)

	_backpack_detail_desc = RichTextLabel.new()
	_backpack_detail_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_backpack_detail_desc.bbcode_enabled = true
	_backpack_detail_desc.text = "在张塝镇各处探索并按 [E] 拾起记忆物件，它们将自动收入主角背包。"
	detail_text_vbox.add_child(_backpack_detail_desc)

	var close_btn := Button.new()
	close_btn.text = "收起背包 (B / ESC)"
	close_btn.custom_minimum_size = Vector2(200, 38)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(close_backpack)
	main_vbox.add_child(close_btn)


func open_backpack() -> void:
	if _backpack_overlay == null:
		return
	_backpack_open = true
	AudioBus.play_sfx("ui_click", -6.0)
	_refresh_backpack_ui()
	_backpack_overlay.visible = true
	if _backpack_char_preview != null:
		if _backpack_char_preview.has_method("load_model"):
			var era_model := "res://assets/models/characters/protagonist_custom_2026.glb" if EraController.current_era == "2026" else "res://assets/models/characters/protagonist_custom_2008.glb"
			_backpack_char_preview.call("load_model", era_model)
		if _backpack_char_preview.has_method("reset_view"):
			_backpack_char_preview.call("reset_view")
	crosshair.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_backpack() -> void:
	_backpack_open = false
	if _backpack_overlay != null:
		_backpack_overlay.visible = false
	crosshair.visible = not _journal_open and not _photo_mode_active
	if not OS.has_feature("android") and not get_tree().paused and not _journal_open and not _photo_mode_active:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _refresh_backpack_ui() -> void:
	if _backpack_list_box == null:
		return
	for child in _backpack_list_box.get_children():
		child.queue_free()

	var bp_count := GameState.get_backpack_count()
	if _backpack_count_label != null:
		_backpack_count_label.text = "已收集 %d / %d" % [bp_count, GameState.ALL_OBJECTS.size()]

	var first_collected := ""
	for item in OBJECT_CATALOG:
		var oid: String = item["id"]
		var oname: String = item["name"]
		var loc_name: String = SCENE_TITLES.get(item["scene"], item["scene"])
		var collected := GameState.has_backpack_item(oid)
		if collected and first_collected.is_empty():
			first_collected = oid

		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 36)
		if collected:
			btn.text = "✦ %s  [%s]" % [oname, loc_name]
			btn.pressed.connect(_select_backpack_item.bind(oid))
		else:
			btn.text = "○ ？？？  [%s · 未收集]" % loc_name
			btn.disabled = true
		_backpack_list_box.add_child(btn)

	if not _selected_backpack_id.is_empty() and GameState.has_backpack_item(_selected_backpack_id):
		_select_backpack_item(_selected_backpack_id)
	elif not first_collected.is_empty():
		_select_backpack_item(first_collected)

	# 附加展示故事线纪念信物（如 2008 铁皮孜然罐、夜市老照片等）
	var core_ids: Array[String] = []
	for ci in OBJECT_CATALOG:
		core_ids.append(str(ci["id"]))
	var story_items: Array[Dictionary] = []
	for bp in GameState.get_backpack_items():
		var bid := str(bp.get("id", ""))
		if not bid.is_empty() and bid not in core_ids:
			story_items.append(bp)
	if not story_items.is_empty():
		var sep := Label.new()
		sep.text = "—— 小镇故事信物 ——"
		sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sep.add_theme_color_override("font_color", Color(0.95, 0.84, 0.56, 0.9))
		sep.add_theme_font_size_override("font_size", 14)
		_backpack_list_box.add_child(sep)
		for sbp in story_items:
			var sid := str(sbp.get("id", ""))
			var sname := str(sbp.get("name", sid))
			var sbtn := Button.new()
			sbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			sbtn.custom_minimum_size = Vector2(0, 34)
			sbtn.text = "★ %s  [%s]" % [sname, str(sbp.get("era", ""))]
			sbtn.pressed.connect(_select_backpack_item.bind(sid))
			_backpack_list_box.add_child(sbtn)


func _create_quest_and_compass_ui() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return

	_quest_panel = PanelContainer.new()
	_quest_panel.name = "QuestTrackerPanel"
	_quest_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_quest_panel.offset_left = 24.0
	_quest_panel.offset_top = 96.0 if OS.has_feature("android") else 66.0
	_quest_panel.offset_right = 370.0
	_quest_panel.offset_bottom = _quest_panel.offset_top + 78.0
	_quest_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quest_panel.visible = false
	root_ctrl.add_child(_quest_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quest_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vbox)

	_quest_title_lbl = Label.new()
	_quest_title_lbl.add_theme_font_size_override("font_size", 15)
	_quest_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45, 1.0))
	vbox.add_child(_quest_title_lbl)

	_quest_step_lbl = Label.new()
	_quest_step_lbl.add_theme_font_size_override("font_size", 13)
	_quest_step_lbl.add_theme_color_override("font_color", Color(0.94, 0.94, 0.90, 0.95))
	_quest_step_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_quest_step_lbl)

	_compass_panel = PanelContainer.new()
	_compass_panel.name = "CompassPanel"
	_compass_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_panel.offset_left = -180.0
	_compass_panel.offset_top = 18.0
	_compass_panel.offset_right = 180.0
	_compass_panel.offset_bottom = 52.0
	_compass_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.visible = false
	root_ctrl.add_child(_compass_panel)

	_compass_lbl = Label.new()
	_compass_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_compass_lbl.add_theme_font_size_override("font_size", 15)
	_compass_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56, 1.0))
	_compass_panel.add_child(_compass_lbl)


func _connect_quest_signals() -> void:
	if QuestManager != null:
		QuestManager.quest_updated.connect(_on_quest_changed)
		QuestManager.tracked_quest_changed.connect(_on_quest_changed)
		QuestManager.quest_completed.connect(_on_quest_completed)
	if DialogueManager != null:
		DialogueManager.dialogue_started.connect(func(_a, _b): _sync_quest_hud_visibility())
		DialogueManager.dialogue_ended.connect(func(_a, _b): _sync_quest_hud_visibility())
	if EraController != null:
		EraController.era_changed.connect(func(_e): _refresh_quest_tracker())
	_refresh_quest_tracker()


func _on_quest_changed(_quest_id: String) -> void:
	_refresh_quest_tracker()


func _on_quest_completed(quest_id: String) -> void:
	var def := QuestManager.get_quest_def(quest_id) if QuestManager != null else {}
	var title := str(def.get("title", quest_id))
	show_toast("✦ 故事线完成：%s" % title, 3.0)
	_refresh_quest_tracker()


func _refresh_quest_tracker() -> void:
	if _quest_panel == null or QuestManager == null:
		return
	var obj := QuestManager.get_tracked_objective()
	if obj.is_empty():
		_quest_panel.visible = false
		if _compass_panel != null:
			_compass_panel.visible = false
		_has_tracked_pos = false
		return

	var st := str(obj.get("status", ""))
	var prefix := "【可接】" if st == QuestManager.STATUS_AVAILABLE else "【追踪】"
	_quest_title_lbl.text = "%s%s" % [prefix, str(obj.get("title", ""))]
	_quest_step_lbl.text = str(obj.get("summary", ""))

	var pos_dict: Variant = obj.get("target_pos", {})
	if pos_dict is Dictionary and not (pos_dict as Dictionary).is_empty():
		var pd := pos_dict as Dictionary
		_tracked_world_pos = Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.0)), float(pd.get("z", 0.0)))
		var scene_root := get_tree().current_scene
		if scene_root != null and scene_root.has_method("resolve_landmark_world_pos"):
			var landmark := str(obj.get("target_landmark", ""))
			_tracked_world_pos = scene_root.call("resolve_landmark_world_pos", landmark, _tracked_world_pos)
		_has_tracked_pos = true
	else:
		_has_tracked_pos = false

	_sync_quest_hud_visibility()


func _sync_quest_hud_visibility() -> void:
	var hide_hud := _photo_mode_active or (DialogueManager != null and DialogueManager.is_active)
	if _quest_panel != null:
		_quest_panel.visible = not hide_hud and QuestManager != null and not QuestManager.get_tracked_objective().is_empty()
	if _compass_panel != null:
		_compass_panel.visible = not hide_hud and (_has_tracked_pos or _has_custom_waypoint)


func set_custom_waypoint(world_pos: Vector3, label: String = "导航点") -> void:
	_has_custom_waypoint = true
	_custom_waypoint_pos = world_pos
	_custom_waypoint_label = label
	_sync_quest_hud_visibility()
	show_toast("🧭 已设置导航：%s" % label, 2.2)


func clear_custom_waypoint(silent: bool = false) -> void:
	if not _has_custom_waypoint:
		return
	_has_custom_waypoint = false
	_sync_quest_hud_visibility()
	if not silent:
		show_toast("已清除地图导航标记", 1.8)


func _process(_delta: float) -> void:
	if _compass_panel == null or not _compass_panel.visible:
		return
	if not _has_tracked_pos and not _has_custom_waypoint:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var target_pos := _custom_waypoint_pos if _has_custom_waypoint else _tracked_world_pos
	var to_target := target_pos - player.global_position
	var flat_dist := Vector2(to_target.x, to_target.z).length()
	if _has_custom_waypoint and flat_dist < 8.0:
		clear_custom_waypoint(true)
		var scene_root := get_tree().current_scene
		if scene_root != null and scene_root.has_method("clear_waypoint_beacon"):
			scene_root.call("clear_waypoint_beacon")
		show_toast("✦ 已抵达导航点：%s" % _custom_waypoint_label, 2.4)
		return

	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	var dir_2d := Vector2(to_target.x, to_target.z).normalized()
	var fwd_2d := Vector2(fwd.x, fwd.z).normalized()
	var angle := fwd_2d.angle_to(dir_2d) if dir_2d.length_squared() > 0.001 and fwd_2d.length_squared() > 0.001 else 0.0
	var arrow := "▲"
	if angle < -0.55:
		arrow = "◄"
	elif angle > 0.55:
		arrow = "►"
	elif absf(angle) > 2.2:
		arrow = "▼"

	if _has_custom_waypoint:
		_compass_lbl.text = "%s %s · %d m" % [arrow, _custom_waypoint_label, int(round(flat_dist))]
	else:
		var obj := QuestManager.get_tracked_objective() if QuestManager != null else {}
		var req_era := str(obj.get("required_era", ""))
		var era_hint := ""
		if not req_era.is_empty() and EraController != null and EraController.current_era != req_era:
			era_hint = " · 请切至 %s 年" % req_era
		_compass_lbl.text = "%s 目标 %d m%s" % [arrow, int(round(flat_dist)), era_hint]


func _select_backpack_item(item_id: String) -> void:
	_selected_backpack_id = item_id
	var catalog := GameState.get_object_catalog()
	var meta: Dictionary = catalog.get(item_id, {})
	var oname := str(meta.get("name", item_id))
	var scene_name: String = SCENE_TITLES.get(str(meta.get("scene_id", "")), "")

	var narr_text := ""
	for cat_item in OBJECT_CATALOG:
		if cat_item["id"] == item_id:
			var narr := NarrationSystem.get_narration(cat_item["narr"])
			narr_text = str(narr.get("text", ""))
			break

	if _backpack_detail_title != null:
		_backpack_detail_title.text = "%s · %s" % [oname, scene_name]
	if _backpack_detail_desc != null:
		var fallback_desc := str(meta.get("description", "已收入主角背包的珍贵记忆物件。"))
		_backpack_detail_desc.text = narr_text if not narr_text.is_empty() else fallback_desc
	if _backpack_item_preview != null and _backpack_item_preview.has_method("load_model"):
		var model_path := str(meta.get("model", ""))
		_backpack_item_preview.call("load_model", model_path)
