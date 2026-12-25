## 分支对话界面控制器（支持桌面键鼠/数字键 1-3 与 Android 大按钮触控）
extends CanvasLayer

@onready var root_ctrl: Control = $Root
@onready var speaker_label: Label = $Root/BottomPanel/Margin/VBox/SpeakerLabel
@onready var body_label: RichTextLabel = $Root/BottomPanel/Margin/VBox/BodyLabel
@onready var choices_box: VBoxContainer = $Root/BottomPanel/Margin/VBox/ChoicesBox

var _current_choices_count: int = 0


func _ready() -> void:
	layer = 25
	visible = false
	if speaker_label != null and ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
		var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
		if serif != null:
			speaker_label.add_theme_font_override("font", serif)
	if DialogueManager != null:
		DialogueManager.dialogue_started.connect(_on_dialogue_started)
		DialogueManager.node_changed.connect(_on_node_changed)
		DialogueManager.dialogue_ended.connect(_on_dialogue_ended)


func _on_dialogue_started(_npc_id: String, _dlg_id: String) -> void:
	visible = true
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_node_changed(node_data: Dictionary) -> void:
	if speaker_label != null:
		speaker_label.text = str(node_data.get("speaker", "镇民"))
	if body_label != null:
		body_label.text = str(node_data.get("text", ""))
	_rebuild_choices(node_data.get("choices", []))


func _on_dialogue_ended(_npc_id: String, _dlg_id: String) -> void:
	visible = false
	_clear_choices()
	if not OS.has_feature("android") and not get_tree().paused:
		var hud := _find_hud()
		var overlay_open := hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open"))
		if not overlay_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _rebuild_choices(choices: Array) -> void:
	_clear_choices()
	_current_choices_count = choices.size()
	for i in range(choices.size()):
		var ch: Dictionary = choices[i]
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 48 if OS.has_feature("android") else 38)
		btn.add_theme_font_size_override("font_size", 18 if OS.has_feature("android") else 16)
		var label_text := str(ch.get("label", "继续"))
		btn.text = "%d. %s" % [i + 1, label_text] if not OS.has_feature("android") else label_text
		btn.pressed.connect(func():
			if AudioBus != null:
				AudioBus.play_sfx("ui_click", -6.0)
			DialogueManager.select_choice(i)
		)
		choices_box.add_child(btn)


func _clear_choices() -> void:
	_current_choices_count = 0
	if choices_box == null:
		return
	for child in choices_box.get_children():
		child.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or DialogueManager == null or not DialogueManager.is_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		var kc: Key = kev.keycode
		if kc == KEY_1 or kc == KEY_KP_1:
			if _current_choices_count >= 1:
				DialogueManager.select_choice(0)
				get_viewport().set_input_as_handled()
		elif kc == KEY_2 or kc == KEY_KP_2:
			if _current_choices_count >= 2:
				DialogueManager.select_choice(1)
				get_viewport().set_input_as_handled()
		elif kc == KEY_3 or kc == KEY_KP_3:
			if _current_choices_count >= 3:
				DialogueManager.select_choice(2)
				get_viewport().set_input_as_handled()
		elif (kc == KEY_E or kc == KEY_SPACE or kc == KEY_ENTER) and _current_choices_count == 1:
			DialogueManager.select_choice(0)
			get_viewport().set_input_as_handled()
		elif kc == KEY_ESCAPE:
			DialogueManager.end_dialogue()
			get_viewport().set_input_as_handled()


func _find_hud() -> Node:
	var cur := get_tree().current_scene
	if cur != null:
		return cur.get_node_or_null("HUD")
	return null
