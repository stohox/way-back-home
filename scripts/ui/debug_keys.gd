## 调试快捷键管理器
##
## 开发期调试快捷键（仅 debug 构建启用）。[br]
## 快捷键：[br]
##   F1：切换 FPS 显示[br]
##   F2：显示玩家坐标[br]
##   F3：直接切换时点（跳过过渡）[br]
##   F4：显示所有物件位置[br]
##   F5：直接触发结局
extends CanvasLayer

## 是否为 debug 构建
var _is_debug: bool = false

## FPS 标签
var _fps_label: Label = null

## 坐标标签
var _coord_label: Label = null

## 物件位置标签
var _objects_label: Label = null

## FPS 显示是否启用
var _fps_visible: bool = false

## 坐标显示是否启用
var _coord_visible: bool = false

## 物件位置显示是否启用
var _objects_visible: bool = false


func _ready() -> void:
	_is_debug = OS.is_debug_build()
	if not _is_debug:
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED
		return

	_create_debug_labels()


func _process(_delta: float) -> void:
	if not _is_debug:
		return

	# 更新 FPS 显示
	if _fps_visible and _fps_label != null:
		var fps := Engine.get_frames_per_second()
		_fps_label.text = "FPS: %d" % fps

	# 更新坐标显示
	if _coord_visible and _coord_label != null:
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			_coord_label.text = "Pos: (%.1f, %.1f, %.1f)" % [player.position.x, player.position.y, player.position.z]

	# 更新物件位置显示
	if _objects_visible and _objects_label != null:
		_update_objects_display()


## 创建调试标签
func _create_debug_labels() -> void:
	_fps_label = Label.new()
	_fps_label.position = Vector2(10, 10)
	_fps_label.add_theme_color_override("font_color", Color.YELLOW)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 2)
	_fps_label.visible = false
	add_child(_fps_label)

	_coord_label = Label.new()
	_coord_label.position = Vector2(10, 30)
	_coord_label.add_theme_color_override("font_color", Color.CYAN)
	_coord_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_coord_label.add_theme_constant_override("outline_size", 2)
	_coord_label.visible = false
	add_child(_coord_label)

	_objects_label = Label.new()
	_objects_label.position = Vector2(10, 50)
	_objects_label.size = Vector2(400, 300)
	_objects_label.add_theme_color_override("font_color", Color.GREEN)
	_objects_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_objects_label.add_theme_constant_override("outline_size", 2)
	_objects_label.visible = false
	add_child(_objects_label)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_debug:
		return

	if event.is_action_pressed("debug_fps"):
		_fps_visible = not _fps_visible
		_fps_label.visible = _fps_visible
	elif event.is_action_pressed("debug_coord"):
		_coord_visible = not _coord_visible
		_coord_label.visible = _coord_visible
	elif event.is_action_pressed("debug_switch_era"):
		_direct_switch_era()
	elif event.is_action_pressed("debug_objects"):
		_objects_visible = not _objects_visible
		_objects_label.visible = _objects_visible
	elif event.is_action_pressed("debug_ending"):
		_trigger_ending()


## 直接切换时点（跳过过渡）
func _direct_switch_era() -> void:
	var new_era := "2026" if EraController.current_era == "2008" else "2008"
	EraController.current_era = new_era
	EraController.era_changed.emit(new_era)
	GameLogger.info("[调试] 直接切换时点到 %s" % new_era)


## 直接触发结局
func _trigger_ending() -> void:
	GameLogger.info("[调试] 直接触发结局")
	GameState.ending_condition_met.emit()


## 更新物件位置显示
func _update_objects_display() -> void:
	var text := "物件位置（时点 %s）：\\n" % EraController.current_era
	var objects := get_tree().get_nodes_in_group("memory_object")
	for obj in objects:
		if obj is MemoryObject:
			var visible_in_era: bool = obj.visible_in_eras.has(EraController.current_era)
			var state := "可见" if visible_in_era else "幽灵"
			text += "  %s [%s] at (%.1f, %.1f, %.1f)\\n" % [
				obj.object_id, state, obj.position.x, obj.position.y, obj.position.z
			]
	_objects_label.text = text
