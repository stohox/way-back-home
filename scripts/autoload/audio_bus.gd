## 音频总线 autoload 单例
##
## 三轨音频路由：Narration（旁白）、Ambience（环境音）、Music（背景音乐）。[br]
## 每个 bus 独立音量控制与淡入淡出，穿越时统一调度。[br]
## 设计理由：分离三类音频便于独立控制与穿越时切换。
extends Node

## 三轨 bus 名称常量
const BUS_NARRATION := "Narration"
const BUS_AMBIENCE := "Ambience"
const BUS_MUSIC := "Music"

## 当前环境音流（用于切换，阶段 4 实现）
@warning_ignore("unused_private_class_variable")
var _current_ambience: AudioStreamPlayer = null

## 当前音乐流（用于切换，阶段 4 实现）
@warning_ignore("unused_private_class_variable")
var _current_music: AudioStreamPlayer = null


func _ready() -> void:
	_ensure_audio_buses()


## 确保三个 bus 存在
## 设计理由：Godot 默认只有 Master bus，需程序化创建子 bus
func _ensure_audio_buses() -> void:
	# TODO: 阶段 4 在 project.godot 配置 bus，或在此程序化创建
	# 当前占位，待 Godot 项目创建后完善
	pass


## 播放环境音
## [param _stream] 环境音频流（阶段 4 实现）
## [param _fade_duration] 淡入时长（秒，阶段 4 实现）
func play_ambience(_stream: AudioStream, _fade_duration: float = 0.5) -> void:
	# TODO: 阶段 4 实现
	GameLogger.info("播放环境音（占位实现）")


## 播放背景音乐
## [param _stream] 音乐流（阶段 4 实现）
## [param _fade_duration] 淡入时长（秒，阶段 4 实现）
func play_music(_stream: AudioStream, _fade_duration: float = 0.5) -> void:
	# TODO: 阶段 4 实现
	GameLogger.info("播放背景音乐（占位实现）")


## 淡出环境音
## [param _fade_duration] 淡出时长（秒，阶段 4 实现）
func fade_out_ambience(_fade_duration: float = 0.3) -> void:
	# TODO: 阶段 4 实现
	pass


## 淡出音乐
## [param _fade_duration] 淡出时长（秒，阶段 4 实现）
func fade_out_music(_fade_duration: float = 0.3) -> void:
	# TODO: 阶段 4 实现
	pass


## 穿越时音频过渡
## 顺序：旧环境音淡出 → 旧音乐淡出 → 穿越主题短乐句 → 新音轨淡入
func travel_transition() -> void:
	# TODO: 阶段 4 实现
	GameLogger.info("穿越音频过渡（占位实现）")
