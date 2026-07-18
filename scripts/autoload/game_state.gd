## 游戏全局状态 autoload 单例
##
## 维护当前场景、时点、已触发物件、穿越次数、结局状态。[br]
## 负责存档/读档（单槽位 JSON）。[br]
## 设计理由：全局状态集中管理，autoload 单例保证跨场景持久化。
extends Node

## 当前场景 ID
var current_scene_id: String = "tianliu_village"

## 当前时点
var current_era: String = "2008"

## 已触发物件 ID 列表
var triggered_objects: Array[String] = []

## 穿越次数
var travel_count: int = 0

## 是否已触发结局
var ending_triggered: bool = false

## 存档版本
const SAVE_VERSION := 1

## 存档文件路径
const SAVE_PATH := "user://saves/save_slot_1.json"

## 全部 10 个物件 ID（用于结局条件判定）
const ALL_OBJECTS: Array[String] = [
	"old_camera", "water_well", "calendar_2008", "radio",
	"abacus", "old_freezer", "riverside_bike",
	"iron_gate", "blackboard", "bike_shed"
]

## 状态变化信号
signal state_changed()

## 结局条件满足信号
signal ending_condition_met()


## 标记物件已触发
## [param object_id] 物件 ID
func mark_object_triggered(object_id: String) -> void:
	if object_id not in triggered_objects:
		triggered_objects.append(object_id)
		state_changed.emit()
		GameLogger.info("物件已触发: %s（已触发 %d/%d）" % [object_id, triggered_objects.size(), ALL_OBJECTS.size()])
		_check_ending_condition()


## 检查结局触发条件
## 条件：所有 10 个物件都触发过 + 当前场景为田六村
func _check_ending_condition() -> void:
	if triggered_objects.size() >= ALL_OBJECTS.size() and current_scene_id == "tianliu_village":
		if not ending_triggered:
			ending_triggered = true
			ending_condition_met.emit()
			GameLogger.info("结局条件满足")


## 存档
## [return] 是否成功
func save_game() -> bool:
	var save_data := {
		"save_version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"current_scene_id": current_scene_id,
		"current_era": current_era,
		"triggered_objects": triggered_objects,
		"travel_count": travel_count,
		"ending_triggered": ending_triggered,
	}

	# 确保存档目录存在
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		GameLogger.error("存档写入失败: " + str(FileAccess.get_open_error()))
		return false

	file.store_string(JSON.stringify(save_data, "  "))
	file.close()
	GameLogger.info("存档成功")
	return true


## 读档
## [return] 是否成功（存档不存在或损坏返回 false）
func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		GameLogger.info("无存档文件")
		return false

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		GameLogger.error("无法打开存档文件")
		return false

	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		GameLogger.error("存档 JSON 解析失败: " + json.get_error_message())
		return false

	var data: Dictionary = json.data
	# 字段缺失时用默认值填充
	current_scene_id = data.get("current_scene_id", "tianliu_village")
	current_era = data.get("current_era", "2008")
	var objects: Array = data.get("triggered_objects", [])
	triggered_objects.clear()
	for obj in objects:
		triggered_objects.append(obj)
	travel_count = data.get("travel_count", 0)
	ending_triggered = data.get("ending_triggered", false)

	GameLogger.info("读档成功: 场景=%s 时点=%s 已触发=%d" % [current_scene_id, current_era, triggered_objects.size()])
	return true


## 检查存档是否存在且有效
## [return] 存档状态：0=不存在, 1=有效, 2=损坏
func check_save_status() -> int:
	if not FileAccess.file_exists(SAVE_PATH):
		return 0
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return 2
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return 2
	return 1


## 重置到初始状态（新游戏时调用）
func reset_to_initial() -> void:
	current_scene_id = "tianliu_village"
	current_era = "2008"
	triggered_objects.clear()
	travel_count = 0
	ending_triggered = false
	state_changed.emit()
