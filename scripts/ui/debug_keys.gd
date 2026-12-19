## 调试快捷键管理器（仅 debug 构建启用）
## F1: FPS | F2: 坐标 | F3: 切时点 | F4: 物件列表 | F5: 触发结局
extends CanvasLayer

var _is_debug: bool = false
var _fps_label: Label = null
var _coord_label: Label = null
var _objects_label: Label = null
var _fps_visible: bool = false
var _coord_visible: bool = false
var _objects_visible: bool = false


func _ready() -> void:
	layer = 50
	_is_debug = OS.is_debug_build()
	if not _is_debug:
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	_create_debug_labels()


func _process(_delta: float) -> void:
	if not _is_debug:
		return
	if _fps_visible and _fps_label != null:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()
	if _coord_visible and _coord_label != null:
		var player := get_tree().get_first_node_in_group("player")
		if player == null and get_tree().current_scene != null:
			player = get_tree().current_scene.get_node_or_null("Player")
		if player is Node3D:
			var p: Vector3 = (player as Node3D).global_position
			_coord_label.text = "Pos: (%.1f, %.1f, %.1f)" % [p.x, p.y, p.z]
	if _objects_visible and _objects_label != null:
		_update_objects_display()


func _create_debug_labels() -> void:
	_fps_label = _make_label(Vector2(14, 72), Color.YELLOW)
	_coord_label = _make_label(Vector2(14, 96), Color.CYAN)
	_objects_label = _make_label(Vector2(14, 120), Color.GREEN)
	_objects_label.size = Vector2(460, 320)


func _make_label(pos: Vector2, col: Color) -> Label:
	var lb := Label.new()
	lb.position = pos
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", Color.BLACK)
	lb.add_theme_constant_override("outline_size", 2)
	lb.visible = false
	add_child(lb)
	return lb


func _unhandled_input(event: InputEvent) -> void:
	if not _is_debug:
		return
	if event.is_action_pressed("debug_fps"):
		_fps_visible = not _fps_visible
		_fps_label.visible = _fps_visible
	elif event.is_action_pressed("debug_coord"):
		_coord_visible = not _coord_visible
		_coord_label.visible = _coord_visible
	elif event.is_action_pressed("debug_objects"):
		_objects_visible = not _objects_visible
		_objects_label.visible = _objects_visible
	elif event.is_action_pressed("debug_ending"):
		GameLogger.info("[调试] F5 直接触发结局")
		GameState.ending_condition_met.emit()


func _update_objects_display() -> void:
	var lines: PackedStringArray = ["物件状态（时点 %s | 已收集 %d/%d）：" % [
		EraController.current_era, GameState.triggered_objects.size(), GameState.ALL_OBJECTS.size()
	]]
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("get_objects"):
		for obj in scene.call("get_objects"):
			var oid := str(obj.get("object_id"))
			var is_ghost := bool(obj.get("is_ghost"))
			if is_ghost:
				continue
			var done := "✓" if oid in GameState.triggered_objects else "·"
			var p: Vector3 = obj.global_position
			lines.append("  [%s] %s @ (%.1f, %.1f, %.1f)" % [done, oid, p.x, p.y, p.z])
	_objects_label.text = "\n".join(lines)
