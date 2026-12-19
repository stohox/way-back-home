## 时点环境过滤器——按名称前缀隐藏旧时点建筑
##
## 用于 2026 时点复用 2008 村庄环境（草地/稻田/山峦/树木保留），
## 只把老房子与院墙藏起来，再摆上新建小楼。
extends Node3D

## 需要隐藏的节点名前缀
@export var hide_prefixes: Array[String] = []


func _ready() -> void:
	_apply(self)


func _apply(node: Node) -> void:
	for child in node.get_children():
		var hidden := false
		for prefix in hide_prefixes:
			if child.name.begins_with(prefix):
				child.visible = false
				hidden = true
				break
		if not hidden:
			_apply(child)
