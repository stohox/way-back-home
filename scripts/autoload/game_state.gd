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
## 当前可切换主角外观 ID（"default" / "xiaoying" / "kunkun"）
var selected_character_id: String = "default"
const CHARACTER_IDS: Array[String] = ["default", "xiaoying", "kunkun"]
const CHARACTER_LABELS := {
	"default": "默认（双年代）",
	"xiaoying": "小樱",
	"kunkun": "坤坤",
}
signal character_changed(char_id: String)
## 多档画质预设（"eco" / "balanced" / "high" / "ultra"），留空时按平台自动选择
var quality_preset: String = ""
## 帧率上限（30 / 60 / 0=不限）
var fps_cap: int = 60
## 全局界面字号档位（"normal" / "large" / "xlarge"），留空时按平台自动选择
var ui_font_scale: String = ""
## 独立战斗模式会话隔离标记：为 true 时严禁读写原版探索存档或触发归乡结局
var is_combat_session: bool = false

var _object_catalog_cache: Dictionary = {}

const SAVE_VERSION := 3
const SAVE_PATH := "user://saves/save_slot_1.json"
const SETTINGS_PATH := "user://settings.cfg"

## Phase 1+ v2 扩展存档状态（向后兼容 v1）
var quest_states: Dictionary = {}
var active_quest_id: String = ""
var npc_flags: Dictionary = {}
var unlocked_landmarks: Array[String] = ["tianliu_village"]
var town_player_pos: Dictionary = {}
var vehicle_unlocked: bool = false

## v3 插件化模块存档分舱（各外围玩法统一按 module_key 读写，禁止继续往顶层平铺新字段）
var modules: Dictionary = {}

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
	if is_combat_session:
		return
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
	if is_combat_session:
		return false
	var target_era := era if not era.is_empty() else current_era
	if _add_backpack_item_internal(item_id, target_era):
		backpack_updated.emit()
		state_changed.emit()
		save_game()
		GameLogger.info("背包收集新物件: %s（当前 %d 件）" % [item_id, backpack_items.size()])
		return true
	return false


func set_npc_flag(flag_key: String, value: Variant = true, auto_save: bool = true) -> void:
	if is_combat_session or flag_key.is_empty():
		return
	npc_flags[flag_key] = value
	state_changed.emit()
	if auto_save:
		save_game()


func get_npc_flag(flag_key: String, default_val: Variant = false) -> Variant:
	return npc_flags.get(flag_key, default_val)


## 读取插件模块存档分舱（返回深拷贝，避免外部误改脏引用）
func get_module(module_id: String) -> Dictionary:
	var raw: Variant = modules.get(module_id, {})
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


## 整体写入插件模块存档分舱（独立战斗会话下自动拦截）
func set_module(module_id: String, data: Dictionary, auto_save: bool = true) -> void:
	if is_combat_session or module_id.is_empty():
		return
	modules[module_id] = data.duplicate(true)
	state_changed.emit()
	if auto_save:
		save_game()


## 增量更新插件模块存档分舱中的单个键（独立战斗会话下自动拦截）
func patch_module(module_id: String, key: String, value: Variant, auto_save: bool = true) -> void:
	if is_combat_session or module_id.is_empty() or key.is_empty():
		return
	var bucket: Dictionary = {}
	var existing: Variant = modules.get(module_id, {})
	if existing is Dictionary:
		bucket = (existing as Dictionary).duplicate(true)
	bucket[key] = value
	modules[module_id] = bucket
	state_changed.emit()
	if auto_save:
		save_game()


## 安全读取插件模块存档分舱中的单个字段
func get_module_value(module_id: String, key: String, default_val: Variant = null) -> Variant:
	var existing: Variant = modules.get(module_id, {})
	if existing is Dictionary:
		return (existing as Dictionary).get(key, default_val)
	return default_val


func unlock_landmark(landmark_id: String, auto_save: bool = true) -> bool:
	if is_combat_session or landmark_id.is_empty():
		return false
	if landmark_id in unlocked_landmarks:
		return false
	unlocked_landmarks.append(landmark_id)
	state_changed.emit()
	if auto_save:
		save_game()
	GameLogger.info("解锁快速传送地标: %s" % landmark_id)
	return true


func is_landmark_unlocked(landmark_id: String) -> bool:
	return landmark_id in unlocked_landmarks


func set_town_player_pos(pos: Vector3, rot_y: float) -> void:
	if is_combat_session:
		return
	town_player_pos = {
		"x": snappedf(pos.x, 0.01),
		"y": snappedf(pos.y, 0.01),
		"z": snappedf(pos.z, 0.01),
		"rotation_y": snappedf(rad_to_deg(rot_y), 0.1),
	}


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
				var root_dict := json.data as Dictionary
				for obj in root_dict.get("objects", []):
					var oid := str(obj.get("id", ""))
					if not oid.is_empty():
						_object_catalog_cache[oid] = obj
				for sitem in root_dict.get("story_items", []):
					var sid := str(sitem.get("id", ""))
					if not sid.is_empty():
						_object_catalog_cache[sid] = sitem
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


## 拾取可叠加的掉落物（零钱 / 饮料 / 绷带 / 弹匣等）并写入背包
func add_loot_item(item_id: String, item_name: String, era: String, amount: int = 1, desc: String = "") -> bool:
	if is_combat_session or item_id.is_empty():
		return false
	var add_n := maxi(1, amount)
	for i in range(backpack_items.size()):
		if str(backpack_items[i].get("id", "")) == item_id:
			var entry: Dictionary = backpack_items[i]
			entry["count"] = int(entry.get("count", 1)) + add_n
			entry["collected_at"] = Time.get_datetime_string_from_system()
			backpack_items[i] = entry
			backpack_updated.emit()
			state_changed.emit()
			save_game()
			return true
	backpack_items.append({
		"id": item_id,
		"name": item_name,
		"scene_id": current_scene_id,
		"era": era,
		"count": add_n,
		"description": desc,
		"model": "",
		"collected_at": Time.get_datetime_string_from_system(),
	})
	backpack_updated.emit()
	state_changed.emit()
	save_game()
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
	if is_combat_session:
		GameLogger.debug("独立战斗会话隔离中，跳过探索存档写入")
		return false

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
		"quest_states": quest_states,
		"active_quest_id": active_quest_id,
		"npc_flags": npc_flags,
		"unlocked_landmarks": unlocked_landmarks,
		"town_player_pos": town_player_pos,
		"vehicle_unlocked": vehicle_unlocked,
		"modules": modules,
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

	# v2 扩展字段（兼容 v1 旧档无损升级）
	var raw_quests = data.get("quest_states", {})
	quest_states = raw_quests.duplicate(true) if raw_quests is Dictionary else {}
	active_quest_id = str(data.get("active_quest_id", ""))
	var raw_flags = data.get("npc_flags", {})
	npc_flags = raw_flags.duplicate(true) if raw_flags is Dictionary else {}
	unlocked_landmarks.clear()
	var raw_landmarks = data.get("unlocked_landmarks", ["tianliu_village"])
	if raw_landmarks is Array and not (raw_landmarks as Array).is_empty():
		for lm in raw_landmarks:
			var lmid := str(lm)
			if not lmid.is_empty() and lmid not in unlocked_landmarks:
				unlocked_landmarks.append(lmid)
	else:
		unlocked_landmarks.append("tianliu_village")
	var raw_tpos = data.get("town_player_pos", {})
	town_player_pos = raw_tpos.duplicate(true) if raw_tpos is Dictionary else {}
	vehicle_unlocked = bool(data.get("vehicle_unlocked", false))

	# v3 插件化模块分舱（兼容 v1/v2 旧档，缺失时初始化为空字典）
	var raw_modules = data.get("modules", {})
	modules = raw_modules.duplicate(true) if raw_modules is Dictionary else {}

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
	quest_states.clear()
	active_quest_id = ""
	npc_flags.clear()
	unlocked_landmarks.clear()
	unlocked_landmarks.append("tianliu_village")
	town_player_pos.clear()
	vehicle_unlocked = false
	modules.clear()
	if EraController != null:
		EraController.current_era = "2008"
		EraController.travel_count = 0
	if EndingManager != null and EndingManager.has_method("reset_ending_state"):
		EndingManager.call("reset_ending_state")
	state_changed.emit()
	backpack_updated.emit()


## 持久化用户设置（音量 + 复古滤镜 + 画质档位 + 帧率上限 + 字号缩放）
func load_user_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		retro_filter_enabled = bool(cfg.get_value("visual", "retro_filter_enabled", true))
		prefer_third_person = bool(cfg.get_value("camera", "prefer_third_person", true))
		selected_character_id = _normalize_character_id(str(cfg.get_value("player", "selected_character_id", "default")))
		_apply_bus_vol("Master", float(cfg.get_value("audio", "volume_master", 0.0)))
		_apply_bus_vol("Narration", float(cfg.get_value("audio", "volume_narration", 0.0)))
		_apply_bus_vol("Ambience", float(cfg.get_value("audio", "volume_ambience", -4.0)))
		_apply_bus_vol("Music", float(cfg.get_value("audio", "volume_music", -6.0)))
		quality_preset = PlatformProfile.normalize_quality_id(str(cfg.get_value("visual", "quality_preset", PlatformProfile.default_quality_preset())))
		fps_cap = PlatformProfile.normalize_fps_cap(int(cfg.get_value("visual", "fps_cap", PlatformProfile.default_fps_cap())))
		ui_font_scale = PlatformProfile.normalize_font_scale_id(str(cfg.get_value("visual", "ui_font_scale", PlatformProfile.default_font_scale_id())))
	else:
		quality_preset = PlatformProfile.default_quality_preset()
		fps_cap = PlatformProfile.default_fps_cap()
		ui_font_scale = PlatformProfile.default_font_scale_id()
	PlatformProfile.apply_theme_font_scale(ui_font_scale)
	PlatformProfile.apply_graphics(get_tree(), quality_preset, fps_cap)


func save_graphics_settings(new_quality: String, new_fps_cap: int, new_font_scale: String) -> void:
	quality_preset = PlatformProfile.normalize_quality_id(new_quality)
	fps_cap = PlatformProfile.normalize_fps_cap(new_fps_cap)
	ui_font_scale = PlatformProfile.normalize_font_scale_id(new_font_scale)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("visual", "quality_preset", quality_preset)
	cfg.set_value("visual", "fps_cap", fps_cap)
	cfg.set_value("visual", "ui_font_scale", ui_font_scale)
	cfg.save(SETTINGS_PATH)
	PlatformProfile.apply_theme_font_scale(ui_font_scale)
	PlatformProfile.apply_graphics(get_tree(), quality_preset, fps_cap)
	settings_changed.emit()


func get_graphics_settings() -> Dictionary:
	if quality_preset.is_empty():
		quality_preset = PlatformProfile.default_quality_preset()
	if ui_font_scale.is_empty():
		ui_font_scale = PlatformProfile.default_font_scale_id()
	return {
		"quality_preset": quality_preset,
		"fps_cap": fps_cap,
		"ui_font_scale": ui_font_scale,
		"retro_filter": retro_filter_enabled,
	}


func set_prefer_third_person(enabled: bool) -> void:
	prefer_third_person = enabled
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("camera", "prefer_third_person", enabled)
	cfg.save(SETTINGS_PATH)


func _normalize_character_id(cid: String) -> String:
	return cid if cid in CHARACTER_IDS else "default"


func set_selected_character(char_id: String) -> String:
	var norm := _normalize_character_id(char_id)
	selected_character_id = norm
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("player", "selected_character_id", norm)
	cfg.save(SETTINGS_PATH)
	character_changed.emit(norm)
	return norm


func cycle_selected_character() -> String:
	var idx := CHARACTER_IDS.find(selected_character_id)
	var next_id := CHARACTER_IDS[(idx + 1) % CHARACTER_IDS.size()]
	return set_selected_character(next_id)


func get_character_label(char_id: String = "") -> String:
	var cid := selected_character_id if char_id.is_empty() else _normalize_character_id(char_id)
	return str(CHARACTER_LABELS.get(cid, "默认（双年代）"))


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
