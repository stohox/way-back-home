## 结局画面脚本
##
## 结局旁白播放完成后显示，提供"继续探索 / 回到主菜单"选项。[br]
## 设计理由：MVP 单结局，玩家可选择继续在田六村自由探索或退出。[br]
## 由 EndingManager 在结局旁白播放完成后实例化并显示。
extends Control

## 结局标题（可被外部设置）
@onready var title_label: Label = $VBoxContainer/TitleLabel

## 结局副标题（可被外部设置）
@onready var subtitle_label: Label = $VBoxContainer/SubtitleLabel


func _ready() -> void:
	# 释放鼠标
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 从 narration.json 读取结局文案
	_load_ending_text()


## 从 narration.json 加载结局文案
func _load_ending_text() -> void:
	var ending_meta := NarrationSystem.get_narration_meta("ending_tianliu")
	if not ending_meta.is_empty():
		var title: String = ending_meta.get("title", "归途")
		var subtitle: String = ending_meta.get("subtitle", "你回到了家。")
		title_label.text = title
		subtitle_label.text = subtitle


## "继续探索"按钮——关闭结局画面，玩家回到游戏世界
func _on_continue_pressed() -> void:
	queue_free()
	# 恢复鼠标锁定
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## "回到主菜单"按钮——保存进度并切换到开始菜单
func _on_return_menu_pressed() -> void:
	GameState.save_game()
	get_tree().change_scene_to_file("res://scenes/ui/start_menu.tscn")
