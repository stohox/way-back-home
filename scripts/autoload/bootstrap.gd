## Bootstrap 节点——应用启动时初始化
##
## 检查存档存在性与完整性，将结果传递给开始菜单。[br]
## 设计理由：集中处理启动逻辑，避免开始菜单重复检查。
extends Node


func _ready() -> void:
	# 检查存档状态
	var save_status := GameState.check_save_status()
	match save_status:
		0:
			GameLogger.info("Bootstrap: 无存档")
		1:
			GameLogger.info("Bootstrap: 存档有效")
		2:
			GameLogger.warning("Bootstrap: 存档损坏")

	# 设置 EraController 初始时点
	EraController.current_era = GameState.current_era

	# 如果有有效存档，预加载存档数据到 GameState（不自动进入游戏）
	if save_status == 1:
		# 仅检查，不实际加载（等用户点"继续"）
		pass
