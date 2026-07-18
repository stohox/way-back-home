## HUD（抬头显示）脚本
##
## 显示交互提示与旁白字幕。[br]
## 设计理由：步行模拟器 UI 极简，只有交互提示和字幕两元素。[br]
## 字幕规范：底部居中、距底 15% 屏高、白字 + 半透明黑底 + 投影、24 字行长。
extends CanvasLayer

## 交互提示标签
@onready var interaction_prompt: Label = $InteractionPrompt

## 旁白字幕标签
@onready var subtitle_label: Label = $SubtitleLabel


func _ready() -> void:
	interaction_prompt.visible = false
	subtitle_label.visible = false


## 显示交互提示
## [param text] 提示文本（如"按 E 拾起旧相机"）
func show_interaction_prompt(text: String) -> void:
	interaction_prompt.text = text
	interaction_prompt.visible = true


## 隐藏交互提示
func hide_interaction_prompt() -> void:
	interaction_prompt.visible = false


## 显示旁白字幕（淡入）
## [param text] 字幕文本
func show_subtitle(text: String) -> void:
	subtitle_label.text = text
	subtitle_label.visible = true
	# TODO: 阶段 3 实现淡入动画


## 隐藏旁白字幕（淡出）
func hide_subtitle() -> void:
	# TODO: 阶段 3 实现淡出动画
	subtitle_label.visible = false
