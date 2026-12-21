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
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB or event.physical_keycode == KEY_TAB:
			if _backpack_open:
				close_backpack()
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
			if _backpack_open:
				close_backpack()
			else:
				open_backpack()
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
	return _journal_open or _backpack_open or _photo_mode_active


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
		crosshair.visible = not active and not _journal_open and not _backpack_open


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
		_backpack_detail_desc.text = narr_text if not narr_text.is_empty() else "已收入主角背包的珍贵记忆物件。"
	if _backpack_item_preview != null and _backpack_item_preview.has_method("load_model"):
		var model_path := str(meta.get("model", ""))
		_backpack_item_preview.call("load_model", model_path)
