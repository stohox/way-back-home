## 结局画面脚本
extends Control

@onready var title_label: Label = $VBoxContainer/TitleLabel
@onready var subtitle_label: Label = $VBoxContainer/SubtitleLabel
@onready var spacer_label: Label = $VBoxContainer/SpacerLabel


func _ready() -> void:
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
		if serif != null:
			if title_label != null:
				title_label.add_theme_font_override("font", serif)
			if subtitle_label != null:
				subtitle_label.add_theme_font_override("font", serif)
	_load_ending_text()
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.8)


func _load_ending_text() -> void:
	var ending_meta := NarrationSystem.get_narration_meta("ending_tianliu")
	if not ending_meta.is_empty():
		title_label.text = ending_meta.get("title", "归途")
		subtitle_label.text = ending_meta.get("subtitle", "十八年了。变的是桥，是学校，是算盘。没变的是，这里是我的家。")
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	spacer_label.text = "已找回 %d / %d 段记忆 · 穿越时空 %d 次" % [
		GameState.triggered_objects.size(),
		GameState.ALL_OBJECTS.size(),
		GameState.travel_count,
	]
	spacer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _on_continue_pressed() -> void:
	var p := get_parent()
	if p is CanvasLayer and p.name == "EndingLayer":
		p.queue_free()
	else:
		queue_free()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_return_menu_pressed() -> void:
	GameState.save_game()
	if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
		SceneManager.load_scene_file_async("res://scenes/ui/start_menu.tscn", "正在返回 · 归乡", GameState.current_era)
	else:
		get_tree().change_scene_to_file("res://scenes/ui/start_menu.tscn")
