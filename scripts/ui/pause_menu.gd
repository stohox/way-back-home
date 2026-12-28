## 暂停菜单脚本（CanvasLayer + PROCESS_MODE_ALWAYS）
extends CanvasLayer

var _is_paused: bool = false
var _settings_instance: Node = null
var _touch_layout_btn: Button = null
var _switch_char_btn: Button = null

@onready var root_control: Control = $Root
@onready var status_label: Label = $Root/Panel/Margin/VBoxContainer/StatusLabel

const SCENE_NAMES := {
	"tianliu_village": "田六村",
	"qiaodong_market": "桥东市场",
	"central_school": "中心小学 / 华毅学校",
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	root_control.visible = false
	if ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
		var title_lbl := get_node_or_null("Root/Panel/Margin/VBoxContainer/TitleLabel") as Label
		if serif != null and title_lbl != null:
			title_lbl.add_theme_font_override("font", serif)
	_ensure_switch_character_button()
	_ensure_touch_layout_button()
	_apply_mobile_button_sizing()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_pause_request()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		handle_pause_request()
		get_viewport().set_input_as_handled()


## 统一处理暂停键 / 移动端 || 键 / Android 系统返回手势
func handle_pause_request() -> void:
	# 若设置面板打开中，优先关闭设置面板
	if _settings_instance != null and is_instance_valid(_settings_instance):
		_settings_instance.call("close_menu")
		return
	# 若探索界面的各类弹层打开中，交由 HUD 优先关闭
	var scene := get_tree().current_scene
	if scene != null and scene.has_node("HUD"):
		var hud := scene.get_node("HUD")
		if hud.has_method("is_backpack_open") and hud.call("is_backpack_open"):
			hud.call("close_backpack")
			return
		if hud.has_method("is_journal_open") and hud.call("is_journal_open"):
			hud.call("close_journal")
			return
		if hud.has_method("close_town_map") and "_town_map_open" in hud and bool(hud.get("_town_map_open")):
			hud.call("close_town_map")
			return
		if hud.has_method("close_time_weather_panel") and "_time_weather_open" in hud and bool(hud.get("_time_weather_open")):
			hud.call("close_time_weather_panel")
			return
		if hud.has_method("close_vehicle_picker") and "_vehicle_picker_open" in hud and bool(hud.get("_vehicle_picker_open")):
			hud.call("close_vehicle_picker")
			return
	if _is_paused:
		resume_game()
	else:
		pause_game()


func pause_game() -> void:
	_is_paused = true
	get_tree().paused = true
	if GameState.is_combat_session:
		status_label.text = "独立生存战斗模式 · 田六村（不影响归乡探索存档）"
	else:
		var loc: String = SCENE_NAMES.get(GameState.current_scene_id, GameState.current_scene_id)
		status_label.text = "%s · %s · 记忆 %d/%d · 背包 %d/%d" % [
			loc, EraController.current_era,
			GameState.triggered_objects.size(), GameState.ALL_OBJECTS.size(),
			GameState.get_backpack_count(), GameState.ALL_OBJECTS.size()
		]
	root_control.visible = true
	if _switch_char_btn != null and GameState != null:
		_switch_char_btn.text = "切换主角：%s" % GameState.get_character_label()
	_refresh_character_preview()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameLogger.info("游戏暂停")


func resume_game() -> void:
	_is_paused = false
	get_tree().paused = false
	root_control.visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	GameLogger.info("游戏继续")


func _on_resume_pressed() -> void:
	resume_game()


func _on_backpack_pressed() -> void:
	resume_game()
	var scene := get_tree().current_scene
	if scene != null and scene.has_node("HUD"):
		var hud := scene.get_node("HUD")
		if hud.has_method("open_backpack"):
			hud.call("open_backpack")


func _on_settings_pressed() -> void:
	if _settings_instance != null and is_instance_valid(_settings_instance):
		return
	var packed := load("res://scenes/ui/settings_menu.tscn") as PackedScene
	if packed == null:
		return
	_settings_instance = packed.instantiate()
	add_child(_settings_instance)
	root_control.visible = false
	if _settings_instance.has_signal("closed"):
		_settings_instance.closed.connect(_on_settings_closed)


func _on_settings_closed() -> void:
	_settings_instance = null
	if _is_paused:
		root_control.visible = true


func _ensure_switch_character_button() -> void:
	var vbox := get_node_or_null("Root/Panel/Margin/VBoxContainer") as VBoxContainer
	if vbox == null or _switch_char_btn != null:
		return
	_switch_char_btn = Button.new()
	_switch_char_btn.name = "SwitchCharacterButton"
	_switch_char_btn.custom_minimum_size = Vector2(260, 44)
	_switch_char_btn.text = "切换主角：%s" % (GameState.get_character_label() if GameState != null else "默认（双年代）")
	_switch_char_btn.pressed.connect(_on_switch_character_pressed)
	vbox.add_child(_switch_char_btn)
	var settings_btn := vbox.get_node_or_null("SettingsButton")
	if settings_btn != null:
		vbox.move_child(_switch_char_btn, settings_btn.get_index())


func _on_switch_character_pressed() -> void:
	if GameState == null:
		return
	GameState.cycle_selected_character()
	if _switch_char_btn != null:
		_switch_char_btn.text = "切换主角：%s" % GameState.get_character_label()
	_refresh_character_preview()


func _refresh_character_preview() -> void:
	var preview := get_node_or_null("Root/PreviewPanel/Margin/VBox/CharacterPreview")
	if preview == null:
		return
	var model_path := "res://assets/models/characters/protagonist_custom_2026.glb" if EraController.current_era == "2026" else "res://assets/models/characters/protagonist_custom_2008.glb"
	if GameState != null:
		match GameState.selected_character_id:
			"xiaoying":
				model_path = "res://assets/models/characters/protagonist_xiaoying.glb"
			"kunkun":
				model_path = "res://assets/models/npcs/npc_kunkun_basketball.glb"
	var resolved := PlatformProfile.resolve_model_path(model_path)
	if resolved.is_empty():
		model_path = PlatformProfile.resolve_model_path("res://assets/models/characters/protagonist_custom_2026.glb" if EraController.current_era == "2026" else "res://assets/models/characters/protagonist_custom_2008.glb")
	else:
		model_path = resolved
	if preview.has_method("load_model"):
		preview.call("load_model", model_path)
	if preview.has_method("reset_view"):
		preview.call("reset_view")


func _ensure_touch_layout_button() -> void:
	if not PlatformProfile.is_mobile():
		return
	var vbox := get_node_or_null("Root/Panel/Margin/VBoxContainer") as VBoxContainer
	if vbox == null or _touch_layout_btn != null:
		return
	_touch_layout_btn = Button.new()
	_touch_layout_btn.name = "TouchLayoutButton"
	_touch_layout_btn.custom_minimum_size = Vector2(260, 52)
	_touch_layout_btn.text = "自定义触控布局"
	_touch_layout_btn.pressed.connect(_on_touch_layout_pressed)
	vbox.add_child(_touch_layout_btn)
	var sq_idx := vbox.get_node("SaveQuitButton").get_index()
	vbox.move_child(_touch_layout_btn, sq_idx)


func _apply_mobile_button_sizing() -> void:
	if not PlatformProfile.is_mobile():
		return
	var vbox := get_node_or_null("Root/Panel/Margin/VBoxContainer") as VBoxContainer
	if vbox == null:
		return
	for child in vbox.get_children():
		if child is Button:
			var btn := child as Button
			btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, 52.0)
			btn.focus_mode = Control.FOCUS_NONE


func _on_touch_layout_pressed() -> void:
	var mc := get_tree().get_first_node_in_group("mobile_controls")
	if mc == null or not mc.has_method("enter_layout_editor"):
		return
	root_control.visible = false
	if not mc.is_connected("layout_editor_closed", _on_touch_layout_closed):
		mc.connect("layout_editor_closed", _on_touch_layout_closed)
	mc.call("enter_layout_editor")


func _on_touch_layout_closed() -> void:
	if _is_paused:
		root_control.visible = true


func _on_save_quit_pressed() -> void:
	if not GameState.is_combat_session:
		GameState.save_game()
	else:
		GameState.is_combat_session = false
	_is_paused = false
	get_tree().paused = false
	if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
		SceneManager.load_scene_file_async("res://scenes/ui/start_menu.tscn", "正在返回 · 归乡", GameState.current_era)
	else:
		get_tree().change_scene_to_file("res://scenes/ui/start_menu.tscn")
