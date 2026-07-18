## 场景抽象基类
##
## 所有核心场景继承此类，提供 Era2008/Era2026/SharedProps 三个子节点容器。[br]
## 设计理由：方案 A——原地切换两个时点的可见性，玩家位置不变。[br]
## 切换时点时翻转 Era2008.visible 与 Era2026.visible，并切换天空盒/光照/环境音。[br]
## [br]
## 节点结构要求：[br]
##   - Era2008 (Node3D)：2008 时点内容容器[br]
##   - Era2026 (Node3D)：2026 时点内容容器[br]
##   - SharedProps (Node3D)：两个时点共享的物件容器[br]
##   - WorldEnvironment (WorldEnvironment，可选)：用于切换环境资源[br]
##   - TransitionOverlay (ColorRect，可选)：穿越过渡覆盖层
extends Node3D

## 2008 时点内容容器
@onready var era_2008: Node3D = $Era2008

## 2026 时点内容容器
@onready var era_2026: Node3D = $Era2026

## 两个时点共享的物件容器（如老物件触发器）
@onready var shared_props: Node3D = $SharedProps

## WorldEnvironment 节点引用（可选，用于切换环境资源）
@onready var world_env: WorldEnvironment = $WorldEnvironment

## 穿越过渡覆盖层引用（可选，用于播放过渡动画）
@onready var transition_overlay: ColorRect = $TransitionOverlay

## HUD 引用（可选，用于交互提示和字幕）
@onready var hud: Node = $HUD

## 2008 环境资源（暖黄胶片感）
var _env_2008: Environment = null

## 2026 环境资源（冷白数字感）
var _env_2026: Environment = null

## 测试键 T 的输入映射名（阶段 2 临时用，阶段 3 后由物件触发替代）
const TEST_TRAVEL_KEY := "ui_text_toggle_era"


func _ready() -> void:
	# 加载两套环境资源
	_env_2008 = load("res://assets/era_2008_environment.tres")
	_env_2026 = load("res://assets/era_2026_environment.tres")

	# 初始显示 2008，隐藏 2026
	toggle_era(EraController.current_era)

	# 注册 TransitionOverlay 到 EraController（用于穿越过渡动画）
	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)

	# 注册 HUD 到 NarrationSystem（用于字幕显示）
	if hud != null:
		NarrationSystem.register_hud(hud)

	# 监听时点切换信号
	EraController.era_changed.connect(_on_era_changed)


func _unhandled_input(event: InputEvent) -> void:
	# 阶段 2 临时：按 T 键测试穿越切换（阶段 3 后由物件触发替代）
	# 使用物理键 T 的 keycode 84（避免依赖未注册的 input action）
	if event is InputEventKey and event.pressed and event.keycode == 84:
		var target_era := "2026" if EraController.current_era == "2008" else "2008"
		GameLogger.info("测试键 T 触发穿越到 %s" % target_era)
		EraController.travel_to(target_era)


## 切换显示指定时点的内容
## 包括：翻转 Era2008/Era2026 可见性 + 切换 WorldEnvironment 环境资源
## [param era] 时点（"2008" 或 "2026"）
func toggle_era(era: String) -> void:
	if era == "2008":
		era_2008.visible = true
		era_2026.visible = false
		if world_env != null and _env_2008 != null:
			world_env.environment = _env_2008
	elif era == "2026":
		era_2008.visible = false
		era_2026.visible = true
		if world_env != null and _env_2026 != null:
			world_env.environment = _env_2026
	GameLogger.debug("场景 %s 切换到时点 %s" % [name, era])


## 获取场景内所有 MemoryObject
## [return] MemoryObject 节点数组
func get_objects() -> Array:
	# TODO: 阶段 3 实现——遍历 Era2008/Era2026/SharedProps 下的 MemoryObject
	return []


## 时点切换信号回调
## [param new_era] 新时点（"2008" 或 "2026"）
func _on_era_changed(new_era: String) -> void:
	toggle_era(new_era)
