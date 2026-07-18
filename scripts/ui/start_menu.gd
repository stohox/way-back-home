## 开始菜单脚本
##
## 提供"新游戏 / 继续 / 设置 / 退出"选项。[br]
## "继续"按钮根据存档状态启用或禁用。[br]
## "新游戏"覆盖存档前弹出二次确认。
extends Control

## 继续按钮
@onready var continue_button: Button = $VBoxContainer/ContinueButton

## 新游戏按钮
@onready var new_game_button: Button = $VBoxContainer/NewGameButton

## 确认对话框
var _confirm_dialog: ConfirmationDialog = null


func _ready() -> void:
	_update_continue_button_state()
	# 释放鼠标
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## 根据存档状态更新"继续"按钮
func _update_continue_button_state() -> void:
	var status := GameState.check_save_status()
	match status:
		0:
			continue_button.disabled = true
			GameLogger.info("无存档，继续按钮禁用")
		1:
			continue_button.disabled = false
			GameLogger.info("存档有效，继续按钮启用")
		2:
			continue_button.disabled = true
			GameLogger.warning("存档损坏，继续按钮禁用")


## "继续"按钮点击——读取存档并进入游戏
func _on_continue_pressed() -> void:
	if GameState.load_game():
		GameLogger.info("继续游戏：场景=%s 时点=%s" % [GameState.current_scene_id, GameState.current_era])
		_load_game_scene()
	else:
		GameLogger.error("读档失败")


## "新游戏"按钮点击——重置状态并覆盖存档（带二次确认）
func _on_new_game_pressed() -> void:
	# 检查是否有现有存档
	var has_save := GameState.check_save_status() > 0
	if has_save:
		_show_confirm_dialog()
	else:
		_start_new_game()


## 显示二次确认对话框
func _show_confirm_dialog() -> void:
	if _confirm_dialog == null:
		_confirm_dialog = ConfirmationDialog.new()
		_confirm_dialog.dialog_text = "将覆盖现有存档，确认？"
		_confirm_dialog.confirmed.connect(_start_new_game)
		add_child(_confirm_dialog)
	_confirm_dialog.popup_centered()


## 开始新游戏
func _start_new_game() -> void:
	GameState.reset_to_initial()
	GameLogger.info("开始新游戏")
	_load_game_scene()


## 加载游戏场景
func _load_game_scene() -> void:
	# 根据存档中的场景 ID 加载对应场景
	var scene_id: String = GameState.current_scene_id
	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		GameLogger.error("存档场景 ID 无效: " + scene_id + "，加载默认田六村")
		get_tree().change_scene_to_file("res://scenes/locations/tianliu_village.tscn")
		return

	var scene_file: String = scene_meta.get("scene_file", "")
	if scene_file.is_empty():
		GameLogger.error("场景文件路径为空，加载默认田六村")
		get_tree().change_scene_to_file("res://scenes/locations/tianliu_village.tscn")
		return

	# 设置 EraController 时点（在场景加载前）
	EraController.current_era = GameState.current_era
	get_tree().change_scene_to_file(scene_file)


## 按 ID 查找场景元数据
## [param scene_id] 场景 ID
## [return] 场景元数据字典
func _find_scene_by_id(scene_id: String) -> Dictionary:
	# SceneManager 已加载 scenes.json，直接查询
	if SceneManager != null:
		return SceneManager._find_scene_by_id(scene_id)
	return {}


## "设置"按钮点击——打开设置面板
func _on_settings_pressed() -> void:
	# TODO: 阶段 5 后续实现设置面板（音量调节）
	pass


## "退出"按钮点击——退出游戏
func _on_quit_pressed() -> void:
	get_tree().quit()
