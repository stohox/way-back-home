## 音频总线 autoload 单例
##
## 三轨音频路由：Narration（旁白）、Ambience（环境音）、Music（背景音乐）。[br]
## 每个 bus 独立音量控制与淡入淡出，穿越时统一调度。[br]
## 设计理由：分离三类音频便于独立控制与穿越时切换。[br]
## [br]
## bus 结构（在 default_bus_layout.tres 定义）：[br]
##   Master[br]
##   ├── Narration（旁白轨）[br]
##   ├── Ambience（环境音轨）[br]
##   └── Music（背景音乐轨）
extends Node

## 三轨 bus 名称常量
const BUS_NARRATION := "Narration"
const BUS_AMBIENCE := "Ambience"
const BUS_MUSIC := "Music"

## 当前环境音播放器
var _current_ambience: AudioStreamPlayer = null

## 当前音乐播放器
var _current_music: AudioStreamPlayer = null

## 环境音播放器列表（按场景时点索引）
var _ambience_players: Dictionary = {}


func _ready() -> void:
	# 确保三个 bus 存在
	_ensure_audio_buses()
	# 连接穿越信号
	EraController.transition_started.connect(_on_travel_started)
	EraController.era_changed.connect(_on_era_changed)


## 确保三个 bus 存在
## 设计理由：bus 布局已在 project.godot 注册，这里做运行时验证
func _ensure_audio_buses() -> void:
	var bus_indices := {
		BUS_NARRATION: AudioServer.get_bus_index(BUS_NARRATION),
		BUS_AMBIENCE: AudioServer.get_bus_index(BUS_AMBIENCE),
		BUS_MUSIC: AudioServer.get_bus_index(BUS_MUSIC),
	}
	for bus_name in bus_indices:
		if bus_indices[bus_name] == -1:
			GameLogger.warning("音频 bus 不存在: " + bus_name + "，将创建")
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.get_bus_count() - 1, bus_name)
			AudioServer.set_bus_send(AudioServer.get_bus_count() - 1, "Master")
		else:
			GameLogger.debug("音频 bus 已存在: " + bus_name)


## 播放环境音
## [param stream] 环境音频流
## [param fade_duration] 淡入时长（秒）
func play_ambience(stream: AudioStream, fade_duration: float = 0.5) -> void:
	if stream == null:
		GameLogger.warning("play_ambience: stream 为 null")
		return

	# 停止当前环境音
	if _current_ambience != null:
		_fade_out_and_stop(_current_ambience, fade_duration)

	# 创建新播放器
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_AMBIENCE
	add_child(player)
	player.play()
	_current_ambience = player

	# 淡入
	_fade_in_bus(BUS_AMBIENCE, fade_duration)
	GameLogger.info("播放环境音: %s" % stream.resource_path)


## 播放背景音乐
## [param stream] 音乐流
## [param fade_duration] 淡入时长（秒）
func play_music(stream: AudioStream, fade_duration: float = 0.5) -> void:
	if stream == null:
		GameLogger.warning("play_music: stream 为 null")
		return

	# 停止当前音乐
	if _current_music != null:
		_fade_out_and_stop(_current_music, fade_duration)

	# 创建新播放器
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_MUSIC
	add_child(player)
	player.play()
	_current_music = player

	# 淡入
	_fade_in_bus(BUS_MUSIC, fade_duration)
	GameLogger.info("播放背景音乐: %s" % stream.resource_path)


## 淡出环境音
## [param fade_duration] 淡出时长（秒）
func fade_out_ambience(fade_duration: float = 0.3) -> void:
	if _current_ambience != null:
		_fade_out_and_stop(_current_ambience, fade_duration)


## 淡出音乐
## [param fade_duration] 淡出时长（秒）
func fade_out_music(fade_duration: float = 0.3) -> void:
	if _current_music != null:
		_fade_out_and_stop(_current_music, fade_duration)


## 穿越时音频过渡
## 顺序：旧环境音淡出 → 旧音乐淡出 → 新音轨淡入
func travel_transition() -> void:
	GameLogger.info("穿越音频过渡开始")
	# 淡出当前环境音和音乐
	fade_out_ambience(0.3)
	fade_out_music(0.3)


## 穿越开始回调——淡出当前音频
func _on_travel_started() -> void:
	travel_transition()


## 时点切换回调——加载新时点的环境音
## [param new_era] 新时点
func _on_era_changed(new_era: String) -> void:
	# TODO: 阶段 4 内容填充后，根据场景+时点加载对应环境音
	# 当前占位——等待音频资源就绪后完善
	GameLogger.debug("时点切换到 %s，等待环境音加载" % new_era)


## 淡入 bus 音量
## [param bus_name] bus 名称
## [param duration] 淡入时长（秒）
func _fade_in_bus(bus_name: String, duration: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return
	var tween := create_tween()
	AudioServer.set_bus_volume_db(bus_idx, -40.0)
	tween.tween_method(
		func(v: float): AudioServer.set_bus_volume_db(bus_idx, v),
		-40.0, 0.0, duration
	)


## 淡出并停止播放器
## [param player] AudioStreamPlayer
## [param duration] 淡出时长（秒）
func _fade_out_and_stop(player: AudioStreamPlayer, duration: float) -> void:
	var tween := create_tween()
	tween.tween_property(player, "volume_db", -40.0, duration)
	tween.tween_callback(player.queue_free)
