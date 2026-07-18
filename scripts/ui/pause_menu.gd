## 暂停菜单脚本
##
## 提供暂停时"继续 / 保存并退出"选项。[br]
## 设计理由：步行模拟器无死亡，暂停主要用于休息或退出。[br]
## 暂停时游戏时间停止，鼠标释放。
extends Control

## 暂停状态
var _is_paused: bool = false


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _is_paused:
			resume_game()
		else:
			pause_game()


## 暂停游戏
func pause_game() -> void:
	_is_paused = true
	get_tree().paused = true
	visible = true
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameLogger.info("游戏暂停")


## 继续游戏
func resume_game() -> void:
	_is_paused = false
	get_tree().paused = false
	visible = false
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	GameLogger.info("游戏继续")


## "继续"按钮
func _on_resume_pressed() -> void:
	resume_game()


## "保存并退出"按钮
func _on_save_quit_pressed() -> void:
	var success := GameState.save_game()
	if success:
		GameLogger.info("保存成功，退出到主菜单")
	else:
		GameLogger.error("保存失败，仍将退出")
	# 切换到开始菜单
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/ui/start_menu.tscn")
