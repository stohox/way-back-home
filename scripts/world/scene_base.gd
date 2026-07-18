## 场景抽象基类
##
## 所有核心场景继承此类，提供 Era2008/Era2026/SharedProps 三个子节点容器。[br]
## 设计理由：方案 A——原地切换两个时点的可见性，玩家位置不变。[br]
## 切换时点时翻转 Era2008.visible 与 Era2026.visible，并切换天空盒/光照/环境音。
extends Node3D

## 2008 时点内容容器
@onready var era_2008: Node3D = $Era2008

## 2026 时点内容容器
@onready var era_2026: Node3D = $Era2026

## 两个时点共享的物件容器（如老物件触发器）
@onready var shared_props: Node3D = $SharedProps


func _ready() -> void:
	# 初始显示 2008，隐藏 2026
	toggle_era(EraController.current_era)
	# 监听时点切换信号
	EraController.era_changed.connect(_on_era_changed)


## 切换显示指定时点的内容
## [param era] 时点（"2008" 或 "2026"）
func toggle_era(era: String) -> void:
	if era == "2008":
		era_2008.visible = true
		era_2026.visible = false
	elif era == "2026":
		era_2008.visible = false
		era_2026.visible = true
	GameLogger.debug("场景 %s 切换到时点 %s" % [name, era])


## 获取场景内所有 MemoryObject
## [return] MemoryObject 节点数组
func get_objects() -> Array:
	# TODO: 阶段 3 实现——遍历 Era2008/Era2026/SharedProps 下的 MemoryObject
	return []


## 时点切换信号回调
func _on_era_changed(new_era: String) -> void:
	toggle_era(new_era)
