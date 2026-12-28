## 原地图「张塝杀猪匠 · 铁牛」Boss 战接近触发插件（ButcherBossPlugin）
##
## 遵守插件化五条铁律：非 Autoload、由 data/features.json 的 butcher_boss_encounter 控制、
## 进入 Boss 战时置 GameState.is_combat_session = true 并通过 CombatArenaScene 静态路由直达决战，零探索存档污染。
class_name ButcherBossPlugin
extends Node3D

const CONFIG_PATH := "res://data/butcher_boss_encounter.json"

var trigger: ButcherBossTrigger = null
var _config: Dictionary = {}
var _banner_layer: CanvasLayer = null
var _banner_label: Label = null
var _player_ref: CharacterBody3D = null
var _arena_scene: String = "res://scenes/combat/tianliu_combat.tscn"
var _return_scene: String = "res://scenes/world/zhangbang_town.tscn"
var _last_launch_meta: Dictionary = {}


func setup(p_player: CharacterBody3D = null) -> void:
	_player_ref = p_player
	load_config(CONFIG_PATH)
	_arena_scene = str(_config.get("arena_scene", _arena_scene))
	_return_scene = str(_config.get("return_scene", _return_scene))

	if trigger == null:
		trigger = ButcherBossTrigger.new()
		trigger.name = "ButcherBossTrigger"
		var loc_raw: Variant = _config.get("location", {})
		var pos := Vector3(64.0, 0.05, 58.0)
		if loc_raw is Dictionary:
			var arr: Variant = (loc_raw as Dictionary).get("position", [64.0, 0.05, 58.0])
			if arr is Array and (arr as Array).size() >= 3:
				var a: Array = arr as Array
				pos = Vector3(float(a[0]), float(a[1]), float(a[2]))
		trigger.position = pos
		add_child(trigger)
		trigger.setup(_config, _player_ref)
		trigger.player_warned.connect(_on_player_warned)
		trigger.player_left_zone.connect(_on_player_left_zone)
		trigger.boss_challenge_requested.connect(_on_boss_challenge_requested)

	_build_banner_hud()


func load_config(path: String = CONFIG_PATH) -> bool:
	_config.clear()
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var json := JSON.new()
	var err: int = json.parse(f.get_as_text())
	f.close()
	if err != OK or not (json.data is Dictionary):
		return false
	_config = json.data as Dictionary
	return true


func get_config() -> Dictionary:
	return _config.duplicate(true)


func get_last_launch_meta() -> Dictionary:
	return _last_launch_meta.duplicate(true)


func _build_banner_hud() -> void:
	if _banner_layer != null:
		return
	_banner_layer = CanvasLayer.new()
	_banner_layer.name = "ButcherBossWarnHud"
	_banner_layer.layer = 18
	_banner_layer.visible = false
	add_child(_banner_layer)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.14
	panel.anchor_bottom = 0.14
	panel.offset_left = -300.0
	panel.offset_right = 300.0
	panel.offset_top = 0.0
	panel.offset_bottom = 46.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.04, 0.04, 0.88)
	sb.border_color = Color(0.88, 0.24, 0.20, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_banner_layer.add_child(panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.80))
	_banner_label.add_theme_font_size_override("font_size", 18)
	panel.add_child(_banner_label)


func _on_player_warned(text: String) -> void:
	if _banner_label != null:
		_banner_label.text = text
	if _banner_layer != null:
		_banner_layer.visible = true


func _on_player_left_zone() -> void:
	if _banner_layer != null:
		_banner_layer.visible = false


## 准备启动 Boss 决战（测试环境下传 change_scene=false 仅校验路由元数据）
func launch_boss_arena(change_scene: bool = true) -> Dictionary:
	CombatArenaScene.pending_launch_mode = "boss"
	CombatArenaScene.return_scene_path = _return_scene
	GameState.is_combat_session = true
	_last_launch_meta = {
		"pending_launch_mode": CombatArenaScene.pending_launch_mode,
		"return_scene_path": CombatArenaScene.return_scene_path,
		"arena_scene": _arena_scene,
	}
	if change_scene and is_inside_tree():
		if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
			SceneManager.load_scene_file_async(_arena_scene, "正在进入 · 决战擂台", EraController.current_era)
		else:
			get_tree().change_scene_to_file(_arena_scene)
	return _last_launch_meta.duplicate(true)


func _on_boss_challenge_requested() -> void:
	if _banner_layer != null:
		_banner_layer.visible = false
	launch_boss_arena(true)
