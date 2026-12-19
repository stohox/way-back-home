## 场景管理器 autoload 单例
##
## 加载/卸载核心场景，处理场景间快速跳转。[br]
## 设计理由：MVP 只 3 个场景，不做大地图，用门口交互直接跳转。[br]
## 场景元数据从 data/scenes.json 读取，避免硬编码。
extends Node

## 当前场景 ID
var current_scene_id: String = ""

## 当前场景根节点
var current_scene: Node = null

## scenes.json 加载的数据
var _scenes_data: Dictionary = {}


func _ready() -> void:
	_load_scenes_data()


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


## 加载指定 ID 的场景
## [param scene_id] 场景 ID（如 "tianliu_village"）
## [return] 是否成功加载
func load_scene(scene_id: String) -> bool:
	if EraController.is_transitioning:
		GameLogger.warning("穿越进行中，拒绝场景切换: " + scene_id)
		return false

	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		GameLogger.error("场景 ID 不存在: " + scene_id)
		# TODO: 阶段 5 显示错误屏
		return false

	var scene_file: String = scene_meta.get("scene_file", "")
	if scene_file.is_empty() or not ResourceLoader.exists(scene_file):
		GameLogger.error("场景文件不存在: " + scene_file)
		return false

	# 实际切换场景（Godot 会在当前帧结束后完成切换）
	current_scene_id = scene_id
	GameState.current_scene_id = scene_id
	var err := get_tree().change_scene_to_file(scene_file)
	if err != OK:
		GameLogger.error("场景切换失败: %s (错误码 %d)" % [scene_file, err])
		return false
	GameLogger.info("场景切换: %s -> %s" % [scene_id, scene_file])
	return true


## 按 ID 查找场景元数据
## [param scene_id] 场景 ID
## [return] 场景元数据字典（不存在则返回空字典）
func _find_scene_by_id(scene_id: String) -> Dictionary:
	var scenes: Array = _scenes_data.get("scenes", [])
	for scene in scenes:
		if scene.get("id", "") == scene_id:
			return scene
	return {}


## 获取所有场景列表（公开方法，供测试和外部调用）
## [return] 场景元数据数组
func get_all_scenes() -> Array:
	return _scenes_data.get("scenes", [])


## 获取已加载场景数量
## [return] 场景数量
func get_scene_count() -> int:
	return _scenes_data.get("scenes", []).size()


## 获取场景入口点位置
## [param scene_id] 场景 ID
## [return] 入口点字典（含 x/y/z/rotation_y），不存在则返回空字典
func get_entry_point(scene_id: String) -> Dictionary:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("entry_point", {})


## 获取场景的出口点列表
## [param scene_id] 场景 ID
## [return] 出口点数组，不存在则返回空数组
func get_exit_points(scene_id: String) -> Array:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("exit_points", [])
