## 第一人称玩家控制脚本
##
## CharacterBody3D + 第一人称相机 + WASD 移动 + 鼠标视角。[br]
## 设计理由：步行模拟器节奏慢，移动速度 3.0 m/s 沉浸感最强。[br]
## 状态机：空闲/移动 ←→ 穿越过渡中 ←→ 旁白播放中（input_locked 控制锁定）。
extends CharacterBody3D

## 行走速度（m/s），步行模拟器节奏
@export var walk_speed: float = 3.0

## 鼠标视角灵敏度（rad/像素）
@export var mouse_sensitivity: float = 0.003

## 视角上下限（弧度），俯仰各 85°
@export var look_limit: float = deg_to_rad(85.0)

## 移动加速度（m/s²），带阻尼平滑避免瞬移感
@export var acceleration: float = 8.0

## 重力（从项目设置读取）
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

## 输入锁定（穿越过渡/旁白播放期间为 true）
var input_locked: bool = false

## 当前 RayCast 命中的 MemoryObject（用于交互）
var pending_object: Node = null

## Head 节点引用（挂载 Camera3D）
@onready var head: Node3D = $Head

## Camera3D 节点引用
@onready var camera: Camera3D = $Head/Camera3D

## InteractionRayCast 节点引用
@onready var interaction_ray: RayCast3D = $Head/InteractionRayCast


func _ready() -> void:
	# 桌面端锁定鼠标
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# 连接穿越与旁白信号锁定输入
	EraController.transition_started.connect(_on_transition_started)
	EraController.transition_ended.connect(_on_transition_ended)
	NarrationSystem.playback_started.connect(_on_narration_started)
	NarrationSystem.playback_ended.connect(_on_narration_ended)


func _input(event: InputEvent) -> void:
	if input_locked:
		return
	# 桌面端：鼠标控制视角
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(head.rotation_x, -look_limit, look_limit)
	# ESC 释放鼠标
	if event.is_action_pressed("pause") and not OS.has_feature("android"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	if input_locked:
		velocity = Vector3.ZERO
		move_and_slide()
		return

	# 重力
	if not is_on_floor():
		velocity.y -= gravity * delta

	# 移动输入
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if direction != Vector3.ZERO:
		velocity.x = direction.x * walk_speed
		velocity.z = direction.z * walk_speed
	else:
		# 阻尼平滑
		velocity.x = move_toward(velocity.x, 0, acceleration * delta)
		velocity.z = move_toward(velocity.z, 0, acceleration * delta)

	move_and_slide()

	# 掉出场景自动恢复
	if global_position.y < -10.0:
		_respawn_at_entry()


func _process(_delta: float) -> void:
	if input_locked:
		return
	_update_interaction_detection()


## 更新交互检测（RayCast 命中 MemoryObject 时显示提示）
func _update_interaction_detection() -> void:
	# TODO: 阶段 3 实现 HUD 提示，当前仅 log
	if interaction_ray.is_colliding():
		var collider := interaction_ray.get_collider()
		if collider != null and collider.has_method("on_pickup"):
			pending_object = collider
			# TODO: HUD 显示"按 E 拾起 [物件名]"
		else:
			pending_object = null
	else:
		pending_object = null

	# 按 E 交互
	if pending_object != null and Input.is_action_just_pressed("interact"):
		pending_object.on_pickup()


## 穿越过渡开始——锁定输入
func _on_transition_started() -> void:
	input_locked = true


## 穿越过渡结束——解锁输入
func _on_transition_ended() -> void:
	input_locked = false


## 旁白播放开始——锁定输入
func _on_narration_started() -> void:
	input_locked = true


## 旁白播放结束——解锁输入
func _on_narration_ended() -> void:
	input_locked = false


## 玩家掉出场景时自动传送回入口
func _respawn_at_entry() -> void:
	var entry := SceneManager.get_entry_point(SceneManager.current_scene_id)
	if not entry.is_empty():
		global_position = Vector3(entry.get("x", 0.0), entry.get("y", 0.0), entry.get("z", 0.0))
		rotation.y = deg_to_rad(entry.get("rotation_y", 0.0))
	GameLogger.warning("玩家掉出场景，已传送回入口")
