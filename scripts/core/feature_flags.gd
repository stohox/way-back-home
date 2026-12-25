## 插件化玩法开关读取器（FeatureFlags）
##
## 非 Autoload 轻量工具类：从 res://data/features.json 读取各玩法开关、生命周期与年代约束。
## 任何处于调试中或未收口的插件只需将 enabled 设为 false 即可纯净隔离，无需回滚代码。
class_name FeatureFlags
extends RefCounted

const CONFIG_PATH := "res://data/features.json"

static var _loaded: bool = false
static var _features: Dictionary = {}
static var _overrides: Dictionary = {}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	reload()


## 强制从磁盘重新加载 data/features.json
static func reload(path: String = CONFIG_PATH) -> bool:
	_loaded = true
	_features.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	var root := json.data as Dictionary
	var raw_features: Variant = root.get("features", {})
	if raw_features is Dictionary:
		_features = (raw_features as Dictionary).duplicate(true)
	return true


## 查询指定玩法是否开启；传入 era 时同时校验年代约束
static func is_enabled(flag_id: String, era: String = "") -> bool:
	_ensure_loaded()
	if _overrides.has(flag_id):
		if not bool(_overrides[flag_id]):
			return false
	else:
		var meta: Dictionary = _features.get(flag_id, {})
		if not bool(meta.get("enabled", false)):
			return false
	if not era.is_empty():
		var meta_era: Dictionary = _features.get(flag_id, {})
		var allowed_eras: Variant = meta_era.get("eras", [])
		if allowed_eras is Array and not (allowed_eras as Array).is_empty():
			var matched := false
			for e in allowed_eras:
				if str(e) == era:
					matched = true
					break
			if not matched:
				return false
	return true


## 返回某个玩法开关的完整元数据深拷贝
static func get_feature_meta(flag_id: String) -> Dictionary:
	_ensure_loaded()
	var meta: Variant = _features.get(flag_id, {})
	if meta is Dictionary:
		return (meta as Dictionary).duplicate(true)
	return {}


## 返回全部已登记的玩法 ID 列表
static func get_all_ids() -> Array[String]:
	_ensure_loaded()
	var ids: Array[String] = []
	for key in _features.keys():
		ids.append(str(key))
	return ids


## 仅限测试或调试菜单临时覆写开关状态（不写回磁盘）
static func set_override(flag_id: String, enabled: bool) -> void:
	_ensure_loaded()
	_overrides[flag_id] = enabled


## 清除全部临时覆写
static func clear_overrides() -> void:
	_overrides.clear()
