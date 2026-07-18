## 移动端虚拟控件
##
## Android 平台的虚拟摇杆 + 视角拖动 + 交互按钮。[br]
## 设计理由：桌面端用键鼠，移动端需要触屏控件。[br]
## [br]
## 控件布局：[br]
##   - 左下：虚拟摇杆（移动）[br]
##   - 右半屏：拖动控制视角[br]
##   - 屏幕中央：交互按钮（动态显示）[br]
##   - 右上角：暂停按钮
extends CanvasLayer

## 虚拟摇杆基础位置（左下角）
const JOYSTICK_BASE_POS := Vector2(150, -150)

## 虚拟摇杆最大半径
const JOYSTICK_RADIUS := 80.0

## 摇杆基础节点
var _joystick_base: Panel = null

## 摇杆手柄节点
var _joystick_stick: Panel = null

## 交互按钮
var _interact_button: Button = null

## 暂停按钮
var _pause_button: Button = null

## 摇杆当前向量（-1 到 1）
var _joystick_vector: Vector2 = Vector2.ZERO

## 摇杆激活的触摸索引
var _joystick_touch_idx: int = -1

## 视角拖动的触摸索引
var _look_touch_idx: int = -1

## 上次视角拖动位置
var _look_last_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	# 只在 Android 平台启用
	if not OS.has_feature("android"):
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED
		return

	_create_joystick()
	_create_interact_button()
	_create_pause_button()


## 创建虚拟摇杆
func _create_joystick() -> void:
	_joystick_base = Panel.new()
	_joystick_base.size = Vector2(160, 160)
	_joystick_base.position = JOYSTICK_BASE_POS
	_joystick_base.anchors_preset = Control.PRESET_BOTTOM_LEFT
	_joystick_base.modulate.a = 0.5
	add_child(_joystick_base)

	_joystick_stick = Panel.new()
	_joystick_stick.size = Vector2(60, 60)
	_joystick_stick.position = Vector2(50, 50)
	_joystick_stick.modulate.a = 0.7
	_joystick_base.add_child(_joystick_stick)


## 创建交互按钮
func _create_interact_button() -> void:
	_interact_button = Button.new()
	_interact_button.text = "E"
	_interact_button.size = Vector2(80, 80)
	_interact_button.position = Vector2(-100, -100)
	_interact_button.anchors_preset = Control.PRESET_CENTER
	_interact_button.visible = false
	_interact_button.pressed.connect(_on_interact_pressed)
	add_child(_interact_button)


## 创建暂停按钮
func _create_pause_button() -> void:
	_pause_button = Button.new()
	_pause_button.text = "||"
	_pause_button.size = Vector2(60, 60)
	_pause_button.position = Vector2(-70, 10)
	_pause_button.anchors_preset = Control.PRESET_TOP_RIGHT
	_pause_button.pressed.connect(_on_pause_pressed)
	add_child(_pause_button)


func _input(event: InputEvent) -> void:
	if not visible:
		return

	# 处理触摸事件
	if event is InputEventScreenTouch:
		_handle_touch(event)
	elif event is InputEventScreenDrag:
		_handle_drag(event)


## 处理触摸开始/结束
func _handle_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		# 新触摸点
		if _joystick_touch_idx == -1 and event.position.x < DisplayServer.screen_get_size().x / 2:
			# 左半屏——摇杆
			_joystick_touch_idx = event.index
		elif _look_touch_idx == -1 and event.position.x >= DisplayServer.screen_get_size().x / 2:
			# 右半屏——视角
			_look_touch_idx = event.index
			_look_last_pos = event.position
	else:
		# 触摸结束
		if event.index == _joystick_touch_idx:
			_joystick_touch_idx = -1
			_joystick_vector = Vector2.ZERO
			_joystick_stick.position = Vector2(50, 50)
		elif event.index == _look_touch_idx:
			_look_touch_idx = -1


## 处理拖动
func _handle_drag(event: InputEventScreenDrag) -> void:
	if event.index == _joystick_touch_idx:
		# 摇杆拖动
		var base_center := _joystick_base.position + _joystick_base.size / 2
		var delta := event.position - base_center
		if delta.length() > JOYSTICK_RADIUS:
			delta = delta.normalized() * JOYSTICK_RADIUS
		_joystick_vector = delta / JOYSTICK_RADIUS
		_joystick_stick.position = Vector2(50, 50) + delta
	elif event.index == _look_touch_idx:
		# 视角拖动
		var look_delta := event.position - _look_last_pos
		_look_last_pos = event.position
		# 模拟鼠标移动
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.has_method("_handle_mobile_look"):
			player.call("_handle_mobile_look", look_delta)


## 获取摇杆向量（用于玩家移动）
## [return] 摇杆向量（-1 到 1）
func get_joystick_vector() -> Vector2:
	return _joystick_vector


## 显示交互按钮
func show_interact_button() -> void:
	if _interact_button != null:
		_interact_button.visible = true


## 隐藏交互按钮
func hide_interact_button() -> void:
	if _interact_button != null:
		_interact_button.visible = false


## 交互按钮点击
func _on_interact_pressed() -> void:
	# 模拟 interact input action
	Input.action_press("interact")
	await get_tree().process_frame
	Input.action_release("interact")


## 暂停按钮点击
func _on_pause_pressed() -> void:
	Input.action_press("pause")
	await get_tree().process_frame
	Input.action_release("pause")
