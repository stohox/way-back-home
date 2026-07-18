## 设置菜单脚本
##
## 提供音量调节（主/旁白/环境/音乐四轨）。[br]
## 设计理由：MVP 仅做音量调节，后续可扩展画质、控制方案。[br]
## 音量值以 dB 为单位（-40 到 0），通过 AudioServer 直接设置 bus 音量。
extends Control

## 主音量滑块
@onready var master_slider: HSlider = $VBoxContainer/MasterSlider

## 旁白音量滑块
@onready var narration_slider: HSlider = $VBoxContainer/NarrationSlider

## 环境音量滑块
@onready var ambience_slider: HSlider = $VBoxContainer/AmbienceSlider

## 音乐音量滑块
@onready var music_slider: HSlider = $VBoxContainer/MusicSlider


func _ready() -> void:
	# 加载已保存的音量设置
	_load_settings()
	# 释放鼠标
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## 加载已保存的音量设置
## 从 ProjectSettings 或存档读取，应用到滑块和 bus
func _load_settings() -> void:
	# 从 ProjectSettings 读取（运行时持久化）
	master_slider.value = float(ProjectSettings.get_setting("audio/volume_master", 0.0))
	narration_slider.value = float(ProjectSettings.get_setting("audio/volume_narration", 0.0))
	ambience_slider.value = float(ProjectSettings.get_setting("audio/volume_ambience", 0.0))
	music_slider.value = float(ProjectSettings.get_setting("audio/volume_music", 0.0))

	# 应用到 AudioServer
	_apply_bus_volume("Master", master_slider.value)
	_apply_bus_volume("Narration", narration_slider.value)
	_apply_bus_volume("Ambience", ambience_slider.value)
	_apply_bus_volume("Music", music_slider.value)


## 应用音量到指定 bus
## [param bus_name] bus 名称
## [param volume_db] 音量（dB）
func _apply_bus_volume(bus_name: String, volume_db: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx != -1:
		AudioServer.set_bus_volume_db(bus_idx, volume_db)
		# -40 dB 以下视为静音
		AudioServer.set_bus_mute(bus_idx, volume_db <= -40.0)


## 保存音量设置到 ProjectSettings
func _save_settings() -> void:
	ProjectSettings.set_setting("audio/volume_master", master_slider.value)
	ProjectSettings.set_setting("audio/volume_narration", narration_slider.value)
	ProjectSettings.set_setting("audio/volume_ambience", ambience_slider.value)
	ProjectSettings.set_setting("audio/volume_music", music_slider.value)
	# 保存到 settings.cfg（Godot 自动持久化）
	ProjectSettings.save_custom("user://settings.cfg")
	GameLogger.info("音量设置已保存")


## 主音量滑块变化
## [param value] 音量（dB）
func _on_master_slider_changed(value: float) -> void:
	_apply_bus_volume("Master", value)


## 旁白音量滑块变化
## [param value] 音量（dB）
func _on_narration_slider_changed(value: float) -> void:
	_apply_bus_volume("Narration", value)


## 环境音量滑块变化
## [param value] 音量（dB）
func _on_ambience_slider_changed(value: float) -> void:
	_apply_bus_volume("Ambience", value)


## 音乐音量滑块变化
## [param value] 音量（dB）
func _on_music_slider_changed(value: float) -> void:
	_apply_bus_volume("Music", value)


## 关闭按钮——保存设置并返回
func _on_close_pressed() -> void:
	_save_settings()
	# 返回上一级（开始菜单或恢复游戏）
	var parent_scene := get_tree().current_scene
	if parent_scene != null and parent_scene.has_node("StartMenu"):
		# 从开始菜单进入，返回开始菜单
		queue_free()
	else:
		# 从暂停菜单进入，恢复游戏
		get_tree().paused = false
		queue_free()
