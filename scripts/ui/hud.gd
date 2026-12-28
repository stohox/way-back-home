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
	"town_museum": "乡土记忆博物馆",
	"tian_ancestral_hall": "田氏宗祠",
	"huailin_temple": "懷林庵",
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
var _notebook_ui: HomecomingNotebookUI = null
var _backpack_open: bool = false
var _photo_mode_active: bool = false
var _aerial_mode_active: bool = false
var _flight_active: bool = false
var _aerial_bar: PanelContainer = null
var _flight_alt_lbl: Label = null
var _aerial_btn: Button = null
var _flight_btn: Button = null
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
var _time_weather_open: bool = false
var _time_weather_btn: Button = null
var _time_weather_overlay: Control = null
var _tw_status_lbl: Label = null
var _tw_slider: HSlider = null
var _tw_auto_check: CheckButton = null
var _tw_weather_btns: Dictionary = {}
var _tw_syncing_ui: bool = false
var _vehicle_picker_open: bool = false
var _vehicle_picker_btn: Button = null
var _vehicle_picker_overlay: Control = null
var _vehicle_picker_box: VBoxContainer = null


func _ready() -> void:
	if ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
		if serif != null:
			if era_badge != null:
				era_badge.add_theme_font_override("font", serif)
			if subtitle_label != null:
				subtitle_label.add_theme_font_override("font", serif)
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
	_create_aerial_mode_bar()
	_create_backpack_overlay()
	_create_quest_and_compass_ui()
	_create_time_weather_ui()
	_create_vehicle_picker_ui()
	_create_flight_and_aerial_pills()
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
		if _journal_open and _notebook_ui != null and is_instance_valid(_notebook_ui):
			if event.physical_keycode == KEY_1:
				_notebook_ui.set_active_tab("memories")
				get_viewport().set_input_as_handled()
				return
			elif event.physical_keycode == KEY_2:
				_notebook_ui.set_active_tab("dialect")
				get_viewport().set_input_as_handled()
				return
			elif event.physical_keycode == KEY_3:
				_notebook_ui.set_active_tab("quests")
				get_viewport().set_input_as_handled()
				return
			elif event.physical_keycode == KEY_F8:
				if _notebook_ui.get_active_tab() == "dialect":
					close_journal()
				else:
					_notebook_ui.set_active_tab("dialect")
				get_viewport().set_input_as_handled()
				return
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
			if _time_weather_open:
				close_time_weather_panel()
			if _town_map_open:
				close_town_map()
			else:
				open_town_map()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_G or event.physical_keycode == KEY_G:
			if _photo_mode_active or EraController.is_transitioning or NarrationSystem.is_playing:
				return
			if _journal_open:
				close_journal()
			if _backpack_open:
				close_backpack()
			if _town_map_open:
				close_town_map()
			if _vehicle_picker_open:
				close_vehicle_picker()
			if _time_weather_open:
				close_time_weather_panel()
			else:
				open_time_weather_panel()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_R or event.physical_keycode == KEY_R:
			if _photo_mode_active or EraController.is_transitioning or NarrationSystem.is_playing:
				return
			if _journal_open:
				close_journal()
			if _backpack_open:
				close_backpack()
			if _town_map_open:
				close_town_map()
			if _time_weather_open:
				close_time_weather_panel()
			if _vehicle_picker_open:
				close_vehicle_picker()
			else:
				open_vehicle_picker()
			get_viewport().set_input_as_handled()
		elif _vehicle_picker_open and event.keycode in [KEY_1, KEY_2, KEY_3]:
			var idx := 0 if event.keycode == KEY_1 else (1 if event.keycode == KEY_2 else 2)
			_summon_vehicle_by_index(idx)
			get_viewport().set_input_as_handled()
		elif (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE) and (_time_weather_open or _vehicle_picker_open):
			if _time_weather_open:
				close_time_weather_panel()
			if _vehicle_picker_open:
				close_vehicle_picker()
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
	return _journal_open or _backpack_open or _photo_mode_active or _aerial_mode_active or _town_map_open or _time_weather_open or _vehicle_picker_open or dlg_open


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


func _ensure_notebook_ui() -> HomecomingNotebookUI:
	if _notebook_ui != null and is_instance_valid(_notebook_ui):
		return _notebook_ui
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return null
	_notebook_ui = HomecomingNotebookUI.new()
	_notebook_ui.name = "HomecomingNotebookOverlay"
	_notebook_ui.visible = false
	_notebook_ui.setup(OBJECT_CATALOG)
	_notebook_ui.close_requested.connect(close_journal)
	root_ctrl.add_child(_notebook_ui)
	return _notebook_ui


func get_journal_active_tab() -> String:
	if _notebook_ui != null and is_instance_valid(_notebook_ui):
		return _notebook_ui.get_active_tab()
	return "memories"


func open_journal_tab(tab_id: String) -> void:
	open_journal(tab_id)


func open_journal(initial_tab: String = "memories") -> void:
	_journal_open = true
	AudioBus.play_sfx("ui_click", -6.0)
	_rebuild_journal_content()
	var nb := _ensure_notebook_ui()
	if nb != null:
		journal_overlay.visible = false
		nb.set_active_tab(initial_tab)
		nb.visible = true
	else:
		journal_overlay.visible = true
	crosshair.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_journal() -> void:
	_journal_open = false
	journal_overlay.visible = false
	if _notebook_ui != null and is_instance_valid(_notebook_ui):
		_notebook_ui.visible = false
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

	if not OS.has_feature("android"):
		var album_btn := Button.new()
		album_btn.text = "打开相册"
		album_btn.custom_minimum_size = Vector2(98, 36)
		album_btn.pressed.connect(func():
			PhotoSaver.open_album_folder()
		)
		hbox.add_child(album_btn)

	var exit_btn := Button.new()
	exit_btn.text = "退出 (ESC)"
	exit_btn.custom_minimum_size = Vector2(100, 36)
	exit_btn.pressed.connect(func():
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.has_method("exit_photo_mode"):
			player.call("exit_photo_mode")
	)
	hbox.add_child(exit_btn)


func _create_aerial_mode_bar() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	_aerial_bar = PanelContainer.new()
	_aerial_bar.name = "AerialModeBar"
	_aerial_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_aerial_bar.offset_left = -410.0
	_aerial_bar.offset_top = -90.0
	_aerial_bar.offset_right = 410.0
	_aerial_bar.offset_bottom = -26.0
	_aerial_bar.visible = false
	root_ctrl.add_child(_aerial_bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_aerial_bar.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	margin.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "高空鸟瞰全景 · WASD 平移 · 拖拽旋转 · 滚轮高度"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 14)
	hbox.add_child(lbl)

	var zoom_in_b := Button.new()
	zoom_in_b.text = "拉近"
	zoom_in_b.custom_minimum_size = Vector2(64, 34)
	zoom_in_b.pressed.connect(func():
		var cur := get_tree().current_scene
		if cur != null and cur.has_method("zoom_aerial"):
			cur.call("zoom_aerial", -22.0)
	)
	hbox.add_child(zoom_in_b)

	var zoom_out_b := Button.new()
	zoom_out_b.text = "拉远"
	zoom_out_b.custom_minimum_size = Vector2(64, 34)
	zoom_out_b.pressed.connect(func():
		var cur := get_tree().current_scene
		if cur != null and cur.has_method("zoom_aerial"):
			cur.call("zoom_aerial", 22.0)
	)
	hbox.add_child(zoom_out_b)

	var snap_b := Button.new()
	snap_b.text = "航拍保存 (P)"
	snap_b.custom_minimum_size = Vector2(118, 34)
	snap_b.pressed.connect(func():
		var cur := get_tree().current_scene
		if cur != null and cur.has_method("capture_aerial_photo"):
			cur.call("capture_aerial_photo")
	)
	hbox.add_child(snap_b)

	var exit_b := Button.new()
	exit_b.text = "返回地面 (N)"
	exit_b.custom_minimum_size = Vector2(114, 34)
	exit_b.pressed.connect(func():
		var cur := get_tree().current_scene
		if cur != null and cur.has_method("exit_aerial_overview"):
			cur.call("exit_aerial_overview")
	)
	hbox.add_child(exit_b)


func _create_flight_and_aerial_pills() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	var is_mobile := OS.has_feature("android")

	_flight_alt_lbl = Label.new()
	_flight_alt_lbl.name = "FlightAltitudeBadge"
	_flight_alt_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_flight_alt_lbl.offset_left = -130.0
	_flight_alt_lbl.offset_top = 104.0
	_flight_alt_lbl.offset_right = 130.0
	_flight_alt_lbl.offset_bottom = 134.0
	_flight_alt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flight_alt_lbl.add_theme_font_size_override("font_size", 16)
	_flight_alt_lbl.add_theme_color_override("font_color", Color(0.55, 0.96, 1.0, 0.96))
	_flight_alt_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_flight_alt_lbl.visible = false
	root_ctrl.add_child(_flight_alt_lbl)

	if is_mobile:
		return

	_flight_btn = Button.new()
	_flight_btn.name = "FlightPill"
	_flight_btn.focus_mode = Control.FOCUS_NONE
	_flight_btn.text = "🪂 飞行 [F]"
	_flight_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_flight_btn.offset_left = -504.0
	_flight_btn.offset_top = 60.0
	_flight_btn.offset_right = -402.0
	_flight_btn.offset_bottom = 96.0
	_flight_btn.add_theme_font_size_override("font_size", 14)
	_flight_btn.pressed.connect(func():
		var p := get_tree().get_first_node_in_group("player")
		if p != null and p.has_method("toggle_flight_mode"):
			p.call("toggle_flight_mode")
	)
	root_ctrl.add_child(_flight_btn)

	_aerial_btn = Button.new()
	_aerial_btn.name = "AerialPill"
	_aerial_btn.focus_mode = Control.FOCUS_NONE
	_aerial_btn.text = "🦅 鸟瞰 [N]"
	_aerial_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_aerial_btn.offset_left = -616.0
	_aerial_btn.offset_top = 60.0
	_aerial_btn.offset_right = -514.0
	_aerial_btn.offset_bottom = 96.0
	_aerial_btn.add_theme_font_size_override("font_size", 14)
	_aerial_btn.pressed.connect(func():
		var cur := get_tree().current_scene
		if cur != null and cur.has_method("enter_aerial_overview"):
			cur.call("enter_aerial_overview")
	)
	root_ctrl.add_child(_aerial_btn)


func set_aerial_mode_ui(active: bool) -> void:
	_aerial_mode_active = active
	if _aerial_bar != null:
		_aerial_bar.visible = active
	if crosshair != null:
		crosshair.visible = not is_any_overlay_open()
	_sync_quest_hud_visibility()


func set_flight_hud_active(active: bool) -> void:
	_flight_active = active
	if _flight_alt_lbl != null:
		_flight_alt_lbl.visible = active
	if _flight_btn != null:
		_flight_btn.modulate = Color(0.55, 0.96, 1.0) if active else Color(1.0, 1.0, 1.0)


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
			var scnt := int(sbp.get("count", 1))
			var cnt_txt := " ×%d" % scnt if scnt > 1 else ""
			var sbtn := Button.new()
			sbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			sbtn.custom_minimum_size = Vector2(0, 34)
			sbtn.text = "★ %s%s  [%s]" % [sname, cnt_txt, str(sbp.get("era", ""))]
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
	var hide_hud := _photo_mode_active or _aerial_mode_active or (DialogueManager != null and DialogueManager.is_active)
	if _quest_panel != null:
		_quest_panel.visible = not hide_hud and QuestManager != null and not QuestManager.get_tracked_objective().is_empty()
	if _compass_panel != null:
		_compass_panel.visible = not hide_hud and (_has_tracked_pos or _has_custom_waypoint)
	if _time_weather_btn != null:
		_time_weather_btn.visible = not hide_hud
	if _vehicle_picker_btn != null:
		_vehicle_picker_btn.visible = not hide_hud and not OS.has_feature("android")
	if _flight_btn != null:
		_flight_btn.visible = not hide_hud and not OS.has_feature("android")
	if _aerial_btn != null:
		_aerial_btn.visible = not hide_hud and not OS.has_feature("android")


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
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if _flight_active and _flight_alt_lbl != null and player != null:
		_flight_alt_lbl.text = "🪂 自由飞行 · 海拔 %d m" % int(round(maxf(0.0, player.global_position.y)))
	if _compass_panel == null or not _compass_panel.visible:
		return
	if not _has_tracked_pos and not _has_custom_waypoint:
		return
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
		var nav_d := flat_dist
		var scene_root := get_tree().current_scene
		if scene_root != null and scene_root.has_method("get_route_distance_to"):
			nav_d = float(scene_root.call("get_route_distance_to", target_pos))
		_compass_lbl.text = "%s %s · 沿路 %d m" % [arrow, _custom_waypoint_label, int(round(nav_d))]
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


func _create_time_weather_ui() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null or TimeWeatherManager == null:
		return

	# 右上角时间与天气快捷胶囊按钮（桌面按 G 或点击打开，移动端放大并稳妥避开顶部快捷栏）
	var is_mobile := OS.has_feature("android")
	_time_weather_btn = Button.new()
	_time_weather_btn.name = "TimeWeatherPill"
	_time_weather_btn.focus_mode = Control.FOCUS_NONE
	_time_weather_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_time_weather_btn.offset_left = -264.0 if not is_mobile else -280.0
	_time_weather_btn.offset_top = 60.0 if not is_mobile else 92.0
	_time_weather_btn.offset_right = -24.0
	_time_weather_btn.offset_bottom = _time_weather_btn.offset_top + (36.0 if not is_mobile else 44.0)
	_time_weather_btn.add_theme_font_size_override("font_size", 15 if not is_mobile else 17)
	_time_weather_btn.pressed.connect(func():
		if _time_weather_open:
			close_time_weather_panel()
		else:
			open_time_weather_panel()
	)
	root_ctrl.add_child(_time_weather_btn)

	# 居中的时间与天气选择面板（移动端加宽加大按钮方便拇指点选）
	_time_weather_overlay = Control.new()
	_time_weather_overlay.name = "TimeWeatherOverlay"
	_time_weather_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_time_weather_overlay.visible = false
	root_ctrl.add_child(_time_weather_overlay)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.03, 0.04, 0.07, 0.45)
	_time_weather_overlay.add_child(dimmer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	var half_w := 340.0 if is_mobile else 290.0
	var half_h := 235.0 if is_mobile else 205.0
	panel.offset_left = -half_w
	panel.offset_top = -half_h
	panel.offset_right = half_w
	panel.offset_bottom = half_h
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.10, 0.14, 0.94)
	style.border_color = Color(0.88, 0.76, 0.48, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel", style)
	_time_weather_overlay.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "张塝镇 · 天气与时间控制"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.98, 0.90, 0.66))
	vbox.add_child(title)

	_tw_status_lbl = Label.new()
	_tw_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tw_status_lbl.add_theme_font_size_override("font_size", 15)
	_tw_status_lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	vbox.add_child(_tw_status_lbl)

	# 快捷时刻按钮行
	var preset_lbl := Label.new()
	preset_lbl.text = "快捷时刻（19:00 后路灯与市场广告牌自动亮灯）："
	preset_lbl.add_theme_font_size_override("font_size", 14)
	preset_lbl.add_theme_color_override("font_color", Color(0.80, 0.82, 0.86))
	vbox.add_child(preset_lbl)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	vbox.add_child(preset_row)
	for pr in [
		["清晨 07:00", 7.0],
		["正午 12:00", 12.0],
		["黄昏 17:45", 17.75],
		["夜市 19:30", 19.5],
		["深夜 22:30", 22.5],
	]:
		var b := Button.new()
		b.text = str(pr[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 46 if is_mobile else 34)
		var target_h := float(pr[1])
		b.pressed.connect(func():
			TimeWeatherManager.set_time_of_day(target_h)
		)
		preset_row.add_child(b)

	# 24 小时平滑时间滑块
	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override("separation", 10)
	vbox.add_child(slider_row)
	var s_lbl := Label.new()
	s_lbl.text = "自定义时刻"
	s_lbl.add_theme_font_size_override("font_size", 14)
	slider_row.add_child(s_lbl)
	_tw_slider = HSlider.new()
	_tw_slider.min_value = 0.0
	_tw_slider.max_value = 23.75
	_tw_slider.step = 0.25
	_tw_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tw_slider.value_changed.connect(func(v: float):
		if _tw_syncing_ui:
			return
		TimeWeatherManager.set_time_of_day(v)
	)
	slider_row.add_child(_tw_slider)

	# 天气选择行
	var w_lbl := Label.new()
	w_lbl.text = "天气切换："
	w_lbl.add_theme_font_size_override("font_size", 14)
	w_lbl.add_theme_color_override("font_color", Color(0.80, 0.82, 0.86))
	vbox.add_child(w_lbl)

	var weather_row := HBoxContainer.new()
	weather_row.add_theme_constant_override("separation", 8)
	vbox.add_child(weather_row)
	for wid in TimeWeatherManager.VALID_WEATHERS:
		var wb := Button.new()
		wb.text = "%s %s" % [str(TimeWeatherManager.WEATHER_ICONS[wid]), str(TimeWeatherManager.WEATHER_LABELS[wid])]
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wb.custom_minimum_size = Vector2(0, 48 if is_mobile else 36)
		var w_capture: String = wid
		wb.pressed.connect(func():
			TimeWeatherManager.set_weather(w_capture)
		)
		weather_row.add_child(wb)
		_tw_weather_btns[wid] = wb

	# 自动时间流动开关
	_tw_auto_check = CheckButton.new()
	_tw_auto_check.text = "开启自动昼夜时间流动"
	_tw_auto_check.toggled.connect(func(on: bool):
		if _tw_syncing_ui:
			return
		TimeWeatherManager.set_auto_cycle(on)
	)
	vbox.add_child(_tw_auto_check)

	var close_btn := Button.new()
	close_btn.text = "完成并返回 (G / ESC)"
	close_btn.custom_minimum_size = Vector2(210, 38)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(close_time_weather_panel)
	vbox.add_child(close_btn)

	TimeWeatherManager.time_weather_changed.connect(_on_hud_time_weather_changed)
	_refresh_time_weather_ui()


func _on_hud_time_weather_changed(_hour: float, _weather: String, _night_lights: bool) -> void:
	_refresh_time_weather_ui()


func _refresh_time_weather_ui() -> void:
	if TimeWeatherManager == null:
		return
	if _time_weather_btn != null:
		var key_hint := "" if OS.has_feature("android") else " [G]"
		_time_weather_btn.text = "%s%s" % [TimeWeatherManager.get_hud_summary(), key_hint]
	if _tw_status_lbl != null:
		var lamp_tip := "💡 路灯与市场广告牌：已亮起" if TimeWeatherManager.is_night_lights_on() else "☀ 白昼模式（19:00 自动亮灯）"
		_tw_status_lbl.text = "%s · %s · %s   |   %s" % [
			TimeWeatherManager.get_formatted_time(),
			TimeWeatherManager.get_period_label(),
			TimeWeatherManager.get_weather_label(),
			lamp_tip,
		]
	_tw_syncing_ui = true
	if _tw_slider != null:
		_tw_slider.value = snappedf(TimeWeatherManager.time_of_day, 0.25)
	if _tw_auto_check != null:
		_tw_auto_check.button_pressed = TimeWeatherManager.auto_cycle
	for wid in _tw_weather_btns.keys():
		var wb := _tw_weather_btns[wid] as Button
		if wb != null:
			wb.modulate = Color(1.0, 0.92, 0.62) if wid == TimeWeatherManager.weather else Color(0.84, 0.86, 0.90)
	_tw_syncing_ui = false


func open_time_weather_panel() -> void:
	if _time_weather_overlay == null:
		return
	_time_weather_open = true
	AudioBus.play_sfx("ui_click", -6.0)
	_refresh_time_weather_ui()
	_time_weather_overlay.visible = true
	crosshair.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_time_weather_panel() -> void:
	_time_weather_open = false
	if _time_weather_overlay != null:
		_time_weather_overlay.visible = false
	crosshair.visible = not is_any_overlay_open()
	if not OS.has_feature("android") and not get_tree().paused and not is_any_overlay_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _create_vehicle_picker_ui() -> void:
	var root_ctrl := get_node_or_null("Root")
	if root_ctrl == null:
		return
	var is_mobile := OS.has_feature("android")

	# 桌面端右上角紧凑「座驾 [R]」按钮（移动端已集成到左手摇杆上方专属圆形「座驾」按键）
	_vehicle_picker_btn = Button.new()
	_vehicle_picker_btn.name = "VehicleSummonPill"
	_vehicle_picker_btn.focus_mode = Control.FOCUS_NONE
	_vehicle_picker_btn.text = "🚗 座驾 [R]"
	_vehicle_picker_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_vehicle_picker_btn.offset_left = -392.0
	_vehicle_picker_btn.offset_top = 60.0
	_vehicle_picker_btn.offset_right = -274.0
	_vehicle_picker_btn.offset_bottom = 96.0
	_vehicle_picker_btn.add_theme_font_size_override("font_size", 15)
	_vehicle_picker_btn.visible = not is_mobile
	_vehicle_picker_btn.pressed.connect(func():
		if _vehicle_picker_open:
			close_vehicle_picker()
		else:
			open_vehicle_picker()
	)
	root_ctrl.add_child(_vehicle_picker_btn)

	# 3 种座驾一键选择弹窗（教练车 / 125 摩托 / 二八自行车）
	_vehicle_picker_overlay = Control.new()
	_vehicle_picker_overlay.name = "VehiclePickerOverlay"
	_vehicle_picker_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vehicle_picker_overlay.visible = false
	root_ctrl.add_child(_vehicle_picker_overlay)

	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.03, 0.04, 0.07, 0.48)
	_vehicle_picker_overlay.add_child(dimmer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	var half_w := 310.0 if is_mobile else 260.0
	var half_h := 196.0 if is_mobile else 172.0
	panel.offset_left = -half_w
	panel.offset_top = -half_h
	panel.offset_right = half_w
	panel.offset_bottom = half_h
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.10, 0.14, 0.94)
	style.border_color = Color(0.42, 0.86, 0.94, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	panel.add_theme_stylebox_override("panel", style)
	_vehicle_picker_overlay.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "选择要召唤的座驾"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22 if is_mobile else 20)
	title.add_theme_color_override("font_color", Color(0.98, 0.92, 0.70))
	vbox.add_child(title)

	_vehicle_picker_box = VBoxContainer.new()
	_vehicle_picker_box.add_theme_constant_override("separation", 10)
	vbox.add_child(_vehicle_picker_box)

	var close_btn := Button.new()
	close_btn.text = "取消" if is_mobile else "取消 (R / ESC)"
	close_btn.custom_minimum_size = Vector2(180, 44 if is_mobile else 36)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(close_vehicle_picker)
	vbox.add_child(close_btn)


func _rebuild_vehicle_picker_list() -> void:
	if _vehicle_picker_box == null:
		return
	for ch in _vehicle_picker_box.get_children():
		ch.queue_free()

	var is_mobile := OS.has_feature("android")
	var items: Array = []
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("get_available_vehicles"):
		items = cur.call("get_available_vehicles")
	if items.is_empty():
		items = [
			{"id": "car_driving_school", "name": "东升教练车", "icon": "🚗", "desc": "稳重四轮 · 适合长途兜风"},
			{"id": "moto_village", "name": "125 跨骑摩托", "icon": "🏍", "desc": "灵巧提速 · 穿越稻田乡道"},
			{"id": "bike_qiaodong", "name": "二八大杠自行车", "icon": "🚲", "desc": "2008 怀旧 · 慢逛桥东老街"},
		]

	for i in range(items.size()):
		var vd: Dictionary = items[i]
		var vid := str(vd.get("id", ""))
		var key_prefix := "" if is_mobile else ("[%d] " % (i + 1))
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 56 if is_mobile else 46)
		btn.add_theme_font_size_override("font_size", 19 if is_mobile else 16)
		btn.text = "  %s%s %s   —   %s" % [key_prefix, str(vd.get("icon", "🚗")), str(vd.get("name", vid)), str(vd.get("desc", ""))]
		var cap_id: String = vid
		btn.pressed.connect(func():
			_summon_vehicle_by_id(cap_id)
		)
		_vehicle_picker_box.add_child(btn)


func _summon_vehicle_by_index(idx: int) -> void:
	var cur := get_tree().current_scene
	var ids := ["car_driving_school", "moto_village", "bike_qiaodong"]
	if cur != null and cur.has_method("get_available_vehicles"):
		var avail: Array = cur.call("get_available_vehicles")
		if idx >= 0 and idx < avail.size():
			_summon_vehicle_by_id(str((avail[idx] as Dictionary).get("id", "")))
			return
	if idx >= 0 and idx < ids.size():
		_summon_vehicle_by_id(ids[idx])


func _summon_vehicle_by_id(vehicle_id: String) -> void:
	close_vehicle_picker()
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("summon_vehicle_by_id"):
		cur.call("summon_vehicle_by_id", vehicle_id)
	else:
		show_toast("当前场景不支持召唤座驾，请在张塝镇主世界使用", 2.2)


func open_vehicle_picker() -> void:
	if _vehicle_picker_overlay == null:
		return
	var cur := get_tree().current_scene
	if cur == null or not cur.has_method("summon_vehicle_by_id"):
		show_toast("仅在张塝镇主世界可召唤座驾", 2.0)
		return
	_vehicle_picker_open = true
	AudioBus.play_sfx("ui_click", -6.0)
	_rebuild_vehicle_picker_list()
	_vehicle_picker_overlay.visible = true
	crosshair.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_vehicle_picker() -> void:
	_vehicle_picker_open = false
	if _vehicle_picker_overlay != null:
		_vehicle_picker_overlay.visible = false
	crosshair.visible = not is_any_overlay_open()
	if not OS.has_feature("android") and not get_tree().paused and not is_any_overlay_open():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
