## 设置菜单脚本（音频四轨 + 复古胶片滤镜开关）
extends CanvasLayer

signal closed()

@onready var master_slider: HSlider = $Root/Panel/Margin/VBoxContainer/MasterSlider
@onready var narration_slider: HSlider = $Root/Panel/Margin/VBoxContainer/NarrationSlider
@onready var ambience_slider: HSlider = $Root/Panel/Margin/VBoxContainer/AmbienceSlider
@onready var music_slider: HSlider = $Root/Panel/Margin/VBoxContainer/MusicSlider
@onready var retro_toggle: CheckButton = $Root/Panel/Margin/VBoxContainer/RetroFilterToggle


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _load_settings() -> void:
	var cfg := GameState.get_audio_settings()
	master_slider.value = cfg.get("master", 0.0)
	narration_slider.value = cfg.get("narration", 0.0)
	ambience_slider.value = cfg.get("ambience", -4.0)
	music_slider.value = cfg.get("music", -6.0)
	retro_toggle.button_pressed = bool(cfg.get("retro_filter", true))


func _apply_bus_volume(bus_name: String, volume_db: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx != -1:
		AudioServer.set_bus_volume_db(bus_idx, volume_db)
		AudioServer.set_bus_mute(bus_idx, volume_db <= -40.0)


func _on_master_slider_changed(value: float) -> void:
	_apply_bus_volume("Master", value)


func _on_narration_slider_changed(value: float) -> void:
	_apply_bus_volume("Narration", value)


func _on_ambience_slider_changed(value: float) -> void:
	_apply_bus_volume("Ambience", value)


func _on_music_slider_changed(value: float) -> void:
	_apply_bus_volume("Music", value)


func _on_retro_filter_toggled(toggled_on: bool) -> void:
	GameState.retro_filter_enabled = toggled_on
	GameState.settings_changed.emit()


func close_menu() -> void:
	GameState.save_user_settings(
		master_slider.value,
		narration_slider.value,
		ambience_slider.value,
		music_slider.value,
		retro_toggle.button_pressed
	)
	closed.emit()
	queue_free()


func _on_close_pressed() -> void:
	close_menu()
