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

var _subtitle_tween: Tween = null
var _journal_open: bool = false
var _toast_label: Label = null
var _toast_tween: Tween = null
var _flash_rect: ColorRect = null


func _ready() -> void:
	interaction_prompt.visible = false
	subtitle_label.visible = false
	subtitle_background.visible = false
	subtitle_label.modulate.a = 0.0
	subtitle_background.modulate.a = 0.0
	journal_overlay.visible = false

	_refresh_memory_badge()
	GameState.state_changed.connect(_refresh_memory_badge)

	# 7 秒后温和淡出左下角操作指引
	_fade_controls_hint()
	_create_toast_and_flash()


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
			if _journal_open:
				close_journal()
			else:
				open_journal()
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
	memory_badge.text = "记忆 %d / %d   [Tab 手账]" % [cnt, tot]
	if _journal_open:
		_rebuild_journal_content()


func is_journal_open() -> bool:
	return _journal_open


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
