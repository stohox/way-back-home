## HUD（抬头显示）脚本
##
## 显示交互提示与旁白字幕。[br]
## 设计理由：步行模拟器 UI 极简，只有交互提示和字幕两元素。[br]
## [br]
## 字幕规范（spec narration-system）：[br]
##   - 底部居中、距底 15% 屏高[br]
##   - 白字 + 半透明黑底 + 投影[br]
##   - 24 字行长自动换行[br]
##   - 淡入 0.3s → 显示 → 淡出 0.5s
extends CanvasLayer

## 交互提示标签
@onready var interaction_prompt: Label = $InteractionPrompt

## 旁白字幕标签
@onready var subtitle_label: Label = $SubtitleLabel

## 字幕背景框
@onready var subtitle_background: ColorRect = $SubtitleBackground

## 字幕淡入时长（秒）
const SUBTITLE_FADE_IN := 0.3

## 字幕淡出时长（秒）
const SUBTITLE_FADE_OUT := 0.5

## 当前字幕 Tween（用于取消上一个动画）
var _subtitle_tween: Tween = null


func _ready() -> void:
	interaction_prompt.visible = false
	subtitle_label.visible = false
	subtitle_background.visible = false
	# 设置字幕初始透明度
	subtitle_label.modulate.a = 0.0
	subtitle_background.modulate.a = 0.0


## 显示交互提示
## [param text] 提示文本（如"按 E 拾起旧相机"）
func show_interaction_prompt(text: String) -> void:
	if interaction_prompt.text != text or not interaction_prompt.visible:
		interaction_prompt.text = text
		interaction_prompt.visible = true


## 隐藏交互提示
func hide_interaction_prompt() -> void:
	interaction_prompt.visible = false


## 显示旁白字幕（淡入）
## [param text] 字幕文本
func show_subtitle(text: String) -> void:
	# 取消上一个字幕动画
	if _subtitle_tween != null and _subtitle_tween.is_valid():
		_subtitle_tween.kill()

	subtitle_label.text = text
	subtitle_label.visible = true
	subtitle_background.visible = true

	# 淡入动画：字幕和背景同时淡入
	_subtitle_tween = create_tween()
	_subtitle_tween.set_parallel(true)
	_subtitle_tween.tween_property(subtitle_label, "modulate:a", 1.0, SUBTITLE_FADE_IN)
	_subtitle_tween.tween_property(subtitle_background, "modulate:a", 1.0, SUBTITLE_FADE_IN)


## 隐藏旁白字幕（淡出）
func hide_subtitle() -> void:
	if _subtitle_tween != null and _subtitle_tween.is_valid():
		_subtitle_tween.kill()

	_subtitle_tween = create_tween()
	_subtitle_tween.set_parallel(true)
	_subtitle_tween.tween_property(subtitle_label, "modulate:a", 0.0, SUBTITLE_FADE_OUT)
	_subtitle_tween.tween_property(subtitle_background, "modulate:a", 0.0, SUBTITLE_FADE_OUT)
	# 淡出完成后隐藏
	_subtitle_tween.chain().tween_callback(func():
		subtitle_label.visible = false
		subtitle_background.visible = false
	)
