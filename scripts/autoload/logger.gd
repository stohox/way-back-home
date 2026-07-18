## 日志系统 autoload 单例
##
## 提供 DEBUG/INFO/WARNING/ERROR 四级日志。[br]
## DEBUG 级别仅在 debug build 下输出。[br]
## 发布版关闭 error toast，只写入日志文件 user://logs/game.log。[br]
## 设计理由：统一日志出口，便于调试与问题排查。
extends Node

## 日志级别枚举
enum LogLevel { DEBUG, INFO, WARNING, ERROR }

## 日志文件路径（发布版写入）
const LOG_FILE_PATH := "user://logs/game.log"

var _log_file: FileAccess = null


func _ready() -> void:
	if not OS.is_debug_build():
		_ensure_log_dir()
		_log_file = FileAccess.open(LOG_FILE_PATH, FileAccess.WRITE_READ)


## 确保日志目录存在
func _ensure_log_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("logs"):
		dir.make_dir("logs")


## DEBUG 级日志，仅 debug build 输出
func debug(msg: String) -> void:
	if OS.is_debug_build():
		print("[DEBUG] ", msg)


## INFO 级日志
func info(msg: String) -> void:
	print("[INFO] ", msg)
	_write_to_file("[INFO] ", msg)


## WARNING 级日志
func warning(msg: String) -> void:
	push_warning("[WARN] ", msg)
	print("[WARN] ", msg)
	_write_to_file("[WARN] ", msg)


## ERROR 级日志
func error(msg: String) -> void:
	push_error("[ERROR] ", msg)
	print("[ERROR] ", msg)
	_write_to_file("[ERROR] ", msg)


## 写入日志文件（发布版）
func _write_to_file(prefix: String, msg: String) -> void:
	if _log_file != null:
		var timestamp := Time.get_datetime_string_from_system()
		_log_file.store_line("%s %s %s" % [timestamp, prefix, msg])
		_log_file.flush()
