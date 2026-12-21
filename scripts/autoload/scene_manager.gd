## 场景管理器 autoload 单例
##
## 加载/卸载核心场景，处理命名出生点跳转与无缝小镇快速传送。[br]
## 场景元数据从 data/scenes.json 读取，传送地标从 data/fast_travel.json 读取。
extends Node

## 当前场景 ID
var current_scene_id: String = ""

## 当前场景根节点
var current_scene: Node = null

## 待消费的命名出生点 ID（跨场景切换后由目标场景消费）
var pending_spawn_id: String = ""

## 待消费的快速传送地标 ID（主菜单或分区切换回主世界时使用）
var pending_fast_travel_id: String = ""

## scenes.json 加载的数据
var _scenes_data: Dictionary = {}

## fast_travel.json 加载的数据
var _fast_travel_data: Dictionary = {}


func _ready() -> void:
	_load_scenes_data()
	reload_fast_travel_data()


## 加载 scenes.json 数据
func _load_scenes_data() -> void:
	var path := "res://data/scenes.json"
	if not ResourceLoader.exists(path):
		GameLogger.error("scenes.json 不存在: " + path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		GameLogger.error("无法打开 scenes.json")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		GameLogger.error("scenes.json 解析失败: " + json.get_error_message())
		return
	_scenes_data = json.data
	GameLogger.info("scenes.json 加载完成，共 %d 个场景" % _scenes_data.get("scenes", []).size())


## 加载 fast_travel.json 数据
func reload_fast_travel_data() -> void:
	var path := "res://data/fast_travel.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		_fast_travel_data = {}
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
		_fast_travel_data = json.data
		GameLogger.info("fast_travel.json 加载完成，共 %d 个地标" % get_all_fast_travel_landmarks().size())


## 加载指定 ID 的场景（可选命名 spawn_id 出生点）
## [param scene_id] 场景 ID（如 "tianliu_village" 或 "zhangbang_town"）
## [param spawn_id] 可选命名出生点 ID（如 "from_market"）
## [return] 是否成功加载
func load_scene(scene_id: String, spawn_id: String = "") -> bool:
	if EraController.is_transitioning:
		GameLogger.warning("穿越进行中，拒绝场景切换: " + scene_id)
		return false

	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		GameLogger.error("场景 ID 不存在: " + scene_id)
		return false

	var scene_file: String = scene_meta.get("scene_file", "")
	if scene_file.is_empty() or not ResourceLoader.exists(scene_file):
		GameLogger.error("场景文件不存在: " + scene_file)
		return false

	pending_spawn_id = spawn_id
	pending_fast_travel_id = ""
	current_scene_id = scene_id
	GameState.current_scene_id = scene_id
	var err := get_tree().change_scene_to_file(scene_file)
	if err != OK:
		pending_spawn_id = ""
		GameLogger.error("场景切换失败: %s (错误码 %d)" % [scene_file, err])
		return false
	GameLogger.info("场景切换: %s (spawn=%s) -> %s" % [scene_id, spawn_id, scene_file])
	return true


## 请求快速传送至小镇地标（若当前已在主世界则由 TownWorld 消费；否则切入主世界）
func request_fast_travel(landmark_id: String) -> bool:
	var target := get_fast_travel_target(landmark_id)
	if target.is_empty():
		GameLogger.warning("未找到快速传送地标: " + landmark_id)
		return false
	pending_fast_travel_id = landmark_id
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("teleport_to_landmark"):
		var ok: bool = bool(cur.call("teleport_to_landmark", landmark_id))
		if ok:
			pending_fast_travel_id = ""
		return ok
	var target_scene := str(target.get("scene_id", "zhangbang_town"))
	return load_scene(target_scene)


## 按 ID 查找场景元数据
func _find_scene_by_id(scene_id: String) -> Dictionary:
	var scenes: Array = _scenes_data.get("scenes", [])
	for scene in scenes:
		if scene.get("id", "") == scene_id:
			return scene
	return {}


## 获取所有场景列表
func get_all_scenes() -> Array:
	return _scenes_data.get("scenes", [])


## 获取已加载场景数量
func get_scene_count() -> int:
	return _scenes_data.get("scenes", []).size()


## 获取场景入口点位置（默认 entry_point）
func get_entry_point(scene_id: String) -> Dictionary:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("entry_point", {})


## 获取命名出生点（未指定或不存在时回退 entry_point）
func get_spawn_point(scene_id: String, spawn_id: String = "") -> Dictionary:
	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		return {}
	if not spawn_id.is_empty():
		var spawns: Variant = scene_meta.get("spawn_points", {})
		if spawns is Dictionary and (spawns as Dictionary).has(spawn_id):
			return (spawns as Dictionary).get(spawn_id, {})
	return scene_meta.get("entry_point", {})


## 消费跨场景待处理出生点
func consume_pending_spawn(scene_id: String) -> Dictionary:
	if pending_spawn_id.is_empty():
		return {}
	var sid := pending_spawn_id
	pending_spawn_id = ""
	return get_spawn_point(scene_id, sid)


## 获取快速传送地标列表
func get_all_fast_travel_landmarks() -> Array:
	return _fast_travel_data.get("landmarks", [])


## 按 ID 获取快速传送地标元数据
func get_fast_travel_target(landmark_id: String) -> Dictionary:
	for lm in get_all_fast_travel_landmarks():
		if lm is Dictionary and str((lm as Dictionary).get("id", "")) == landmark_id:
			return lm as Dictionary
	return {}


## 获取场景的出口点列表
func get_exit_points(scene_id: String) -> Array:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("exit_points", [])
