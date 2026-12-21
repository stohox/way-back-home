## 开始菜单脚本（双时代动态背景 + 存档摘要 + 设置面板接入）
extends Control

@onready var continue_button: Button = $CenterBox/VBoxContainer/ContinueButton
@onready var new_game_button: Button = $CenterBox/VBoxContainer/NewGameButton
@onready var save_info_label: Label = $CenterBox/SaveInfoLabel
@onready var bg_2026: TextureRect = $Bg2026
@onready var era_caption: Label = $EraCaption

var _confirm_dialog: ConfirmationDialog = null
var _settings_instance: Node = null
var _bg_tween: Tween = null
var _showing_2026: bool = false

const SCENE_NAMES := {
	"zhangbang_town": "张塝镇",
	"tianliu_village": "田六村",
	"qiaodong_market": "桥东市场",
	"central_school": "中心小学 / 华毅学校",
}


func _ready() -> void:
	_update_continue_button_state()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if AudioBus != null and AudioBus.has_method("ensure_menu_music"):
		AudioBus.call("ensure_menu_music")
	_start_dual_era_cycle()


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


func _on_combat_mode_pressed() -> void:
	GameLogger.info("进入独立生存战斗模式（田六村，零存档污染）")
	GameState.is_combat_session = true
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
	GameState.reset_to_initial()
	GameState.current_scene_id = "zhangbang_town"
	GameLogger.info("开始新游戏（无缝张塝镇）")
	_load_game_scene()


func _load_game_scene() -> void:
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
	EraController.current_era = GameState.current_era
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
