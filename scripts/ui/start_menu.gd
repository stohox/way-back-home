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


func _ready() -> void:
	_update_continue_button_state()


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
		# TODO: 阶段 5 加载游戏场景
		GameLogger.info("继续游戏")
	else:
		GameLogger.error("读档失败")


## "新游戏"按钮点击——重置状态并覆盖存档（带二次确认）
func _on_new_game_pressed() -> void:
	# TODO: 阶段 5 弹出二次确认对话框
	GameState.reset_to_initial()
	GameLogger.info("开始新游戏")
	# TODO: 阶段 5 加载田六村场景


## "设置"按钮点击——打开设置面板
func _on_settings_pressed() -> void:
	# TODO: 阶段 5 实现设置面板（音量调节）
	pass


## "退出"按钮点击——退出游戏
func _on_quit_pressed() -> void:
	get_tree().quit()
