## 全局错误上报 autoload 单例
##
## 收集所有非致命错误，统一显示。[br]
## 开发期通过 toast 在屏幕顶部短暂显示（3 秒消失），不阻塞游戏。[br]
## 发布版关闭 toast，只通过 Logger 写入日志文件。[br]
## 设计理由：资源缺失等错误不应让游戏崩溃，但需要开发者可见。
extends Node

var pending_errors: Array[String] = []


## 上报一个错误
## [param level] 日志级别（GameLogger.LogLevel）
## [param msg] 错误消息
func report(level: int, msg: String) -> void:
	match level:
		GameLogger.LogLevel.ERROR:
			GameLogger.error(msg)
			pending_errors.append(msg)
			_show_error_toast(msg)
		GameLogger.LogLevel.WARNING:
			GameLogger.warning(msg)
		_:
			GameLogger.info(msg)


## 显示错误 toast（开发期）
## [param msg] 错误消息
func _show_error_toast(msg: String) -> void:
	if OS.is_debug_build():
		# TODO: 阶段 5 实现 UI toast，当前仅控制台输出
		print("[TOAST] ", msg)


## 清空已收集的错误列表
func clear() -> void:
	pending_errors.clear()
