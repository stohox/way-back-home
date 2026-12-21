## 游戏全局状态 autoload 单例
##
## 维护当前场景、时点、已触发物件、穿越次数、结局状态与用户偏好设置。
extends Node

var current_scene_id: String = "tianliu_village"
var current_era: String = "2008"
var triggered_objects: Array[String] = []
var backpack_items: Array[Dictionary] = []
var travel_count: int = 0
var ending_triggered: bool = false
var intro_played: bool = false
var retro_filter_enabled: bool = true
## 默认视角偏好（true = 第三人称越肩视角，false = 第一人称见身视角），跨场景与重启保持不变
var prefer_third_person: bool = true
## 独立战斗模式会话隔离标记：为 true 时严禁读写原版探索存档或触发归乡结局
var is_combat_session: bool = false

var _object_catalog_cache: Dictionary = {}

const SAVE_VERSION := 1
const SAVE_PATH := "user://saves/save_slot_1.json"
const SETTINGS_PATH := "user://settings.cfg"

const ALL_OBJECTS: Array[String] = [
	"old_camera", "water_well", "calendar_2008", "radio",
	"abacus", "old_freezer", "riverside_bike",
	"iron_gate", "blackboard", "bike_shed"
]

signal state_changed()
signal backpack_updated()
signal ending_condition_met()
signal settings_changed()


func _ready() -> void:
	load_user_settings()
	if EraController != null:
		EraController.era_changed.connect(_on_era_changed)


func _on_era_changed(new_era: String) -> void:
	if is_combat_session:
		return
	current_era = new_era
	travel_count = EraController.travel_count
	state_changed.emit()
	save_game()


## 场景进入时同步状态、补检结局条件并自动存档
func on_scene_entered(scene_id: String) -> void:
	if is_combat_session:
		return
	if not scene_id.is_empty():
		current_scene_id = scene_id
	current_era = EraController.current_era
	state_changed.emit()
	save_game()
	_check_ending_condition()


func mark_object_triggered(object_id: String) -> void:
	var changed := false
	if object_id not in triggered_objects:
		triggered_objects.append(object_id)
		changed = true
	if _add_backpack_item_internal(object_id, current_era):
		changed = true
	if changed:
		state_changed.emit()
		backpack_updated.emit()
		GameLogger.info("物件已触发并收入背包: %s（已触发 %d/%d）" % [object_id, triggered_objects.size(), ALL_OBJECTS.size()])
		save_game()
		_check_ending_condition()


## 将物件收入主角背包（幂等，不重复添加）
func collect_item(item_id: String, era: String = "") -> bool:
	var target_era := era if not era.is_empty() else current_era
	if _add_backpack_item_internal(item_id, target_era):
		backpack_updated.emit()
		state_changed.emit()
		save_game()
		GameLogger.info("背包收集新物件: %s（当前 %d 件）" % [item_id, backpack_items.size()])
		return true
	return false


func has_backpack_item(item_id: String) -> bool:
	for item in backpack_items:
		if str(item.get("id", "")) == item_id:
			return true
	return false


func get_backpack_items() -> Array[Dictionary]:
	return backpack_items.duplicate(true)


func get_backpack_count() -> int:
	return backpack_items.size()


func get_object_catalog() -> Dictionary:
	if not _object_catalog_cache.is_empty():
		return _object_catalog_cache
	var path := "res://data/objects.json"
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			var json := JSON.new()
			if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
				for obj in (json.data as Dictionary).get("objects", []):
					var oid := str(obj.get("id", ""))
					if not oid.is_empty():
						_object_catalog_cache[oid] = obj
	return _object_catalog_cache


func _add_backpack_item_internal(item_id: String, era: String) -> bool:
	if item_id.is_empty() or has_backpack_item(item_id):
		return false
	var catalog := get_object_catalog()
	var meta: Dictionary = catalog.get(item_id, {})
	backpack_items.append({
		"id": item_id,
		"name": str(meta.get("name", item_id)),
		"scene_id": str(meta.get("scene_id", current_scene_id)),
		"era": era,
		"model": str(meta.get("model", "")),
		"collected_at": Time.get_datetime_string_from_system(),
	})
	return true


## 条件：所有 10 个物件都触发过 + 当前场景为田六村
func _check_ending_condition() -> void:
	if triggered_objects.size() >= ALL_OBJECTS.size() and current_scene_id == "tianliu_village":
		if not ending_triggered:
			ending_triggered = true
			save_game()
			ending_condition_met.emit()
			GameLogger.info("结局条件满足")


func save_game() -> bool:
	var save_data := {
		"save_version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"current_scene_id": current_scene_id,
		"current_era": current_era,
		"triggered_objects": triggered_objects,
		"backpack_items": backpack_items,
		"travel_count": travel_count,
		"ending_triggered": ending_triggered,
		"intro_played": intro_played,
	}

	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		GameLogger.error("存档写入失败: " + str(FileAccess.get_open_error()))
		return false

	file.store_string(JSON.stringify(save_data, "  "))
	file.close()
	GameLogger.debug("存档成功")
	return true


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
	current_scene_id = data.get("current_scene_id", "tianliu_village")
	current_era = data.get("current_era", "2008")
	var objects: Array = data.get("triggered_objects", [])
	triggered_objects.clear()
	for obj in objects:
		triggered_objects.append(str(obj))
	backpack_items.clear()
	var saved_bp: Array = data.get("backpack_items", [])
	for entry in saved_bp:
		if entry is Dictionary and not str(entry.get("id", "")).is_empty():
			backpack_items.append(entry)
	# 兼容旧存档：将已触发但尚未写入背包的物件自动补入背包
	for oid in triggered_objects:
		_add_backpack_item_internal(oid, current_era)
	travel_count = int(data.get("travel_count", 0))
	ending_triggered = bool(data.get("ending_triggered", false))
	intro_played = bool(data.get("intro_played", false))

	if EraController != null:
		EraController.current_era = current_era
		EraController.travel_count = travel_count
	state_changed.emit()
	backpack_updated.emit()
	GameLogger.info("读档成功: 场景=%s 时点=%s 已触发=%d 背包=%d" % [current_scene_id, current_era, triggered_objects.size(), backpack_items.size()])
	return true


## 读取存档摘要（不修改运行态，供主菜单显示进度）
func get_save_preview() -> Dictionary:
	if check_save_status() != 1:
		return {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	var data: Dictionary = json.data
	return {
		"current_scene_id": data.get("current_scene_id", "tianliu_village"),
		"current_era": data.get("current_era", "2008"),
		"triggered_count": (data.get("triggered_objects", []) as Array).size(),
		"total_count": ALL_OBJECTS.size(),
		"saved_at": data.get("saved_at", ""),
	}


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


func reset_to_initial() -> void:
	current_scene_id = "tianliu_village"
	current_era = "2008"
	triggered_objects.clear()
	backpack_items.clear()
	travel_count = 0
	ending_triggered = false
	intro_played = false
	if EraController != null:
		EraController.current_era = "2008"
		EraController.travel_count = 0
	if EndingManager != null and EndingManager.has_method("reset_ending_state"):
		EndingManager.call("reset_ending_state")
	state_changed.emit()
	backpack_updated.emit()


## 持久化用户设置（音量 + 复古滤镜开关）
func load_user_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		retro_filter_enabled = bool(cfg.get_value("visual", "retro_filter_enabled", true))
		prefer_third_person = bool(cfg.get_value("camera", "prefer_third_person", true))
		_apply_bus_vol("Master", float(cfg.get_value("audio", "volume_master", 0.0)))
		_apply_bus_vol("Narration", float(cfg.get_value("audio", "volume_narration", 0.0)))
		_apply_bus_vol("Ambience", float(cfg.get_value("audio", "volume_ambience", -4.0)))
		_apply_bus_vol("Music", float(cfg.get_value("audio", "volume_music", -6.0)))


func set_prefer_third_person(enabled: bool) -> void:
	prefer_third_person = enabled
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("camera", "prefer_third_person", enabled)
	cfg.save(SETTINGS_PATH)


func save_user_settings(vol_master: float, vol_narration: float, vol_ambience: float, vol_music: float, retro_enabled: bool) -> void:
	retro_filter_enabled = retro_enabled
	_apply_bus_vol("Master", vol_master)
	_apply_bus_vol("Narration", vol_narration)
	_apply_bus_vol("Ambience", vol_ambience)
	_apply_bus_vol("Music", vol_music)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("audio", "volume_master", vol_master)
	cfg.set_value("audio", "volume_narration", vol_narration)
	cfg.set_value("audio", "volume_ambience", vol_ambience)
	cfg.set_value("audio", "volume_music", vol_music)
	cfg.set_value("visual", "retro_filter_enabled", retro_enabled)
	cfg.set_value("camera", "prefer_third_person", prefer_third_person)
	cfg.save(SETTINGS_PATH)
	settings_changed.emit()


func get_audio_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return {
			"master": 0.0,
			"narration": 0.0,
			"ambience": -4.0,
			"music": -6.0,
			"retro_filter": true,
		}
	return {
		"master": float(cfg.get_value("audio", "volume_master", 0.0)),
		"narration": float(cfg.get_value("audio", "volume_narration", 0.0)),
		"ambience": float(cfg.get_value("audio", "volume_ambience", -4.0)),
		"music": float(cfg.get_value("audio", "volume_music", -6.0)),
		"retro_filter": bool(cfg.get_value("visual", "retro_filter_enabled", true)),
	}


func _apply_bus_vol(bus_name: String, volume_db: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, volume_db)
		AudioServer.set_bus_mute(idx, volume_db <= -40.0)
