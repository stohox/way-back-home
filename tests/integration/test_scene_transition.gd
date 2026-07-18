## test_scene_transition.gd
##
## 场景间跳转集成测试。[br]
## 测试内容：[br]
##   - 加载存在的场景文件[br]
##   - 加载不存在的场景文件返回错误
extends GutTest


## 测试加载存在的场景文件
func test_load_existing_scene_file() -> void:
	var scene_meta := SceneManager._find_scene_by_id("tianliu_village")
	assert_false(scene_meta.is_empty(), "tianliu_village 场景应存在")

	var scene_file: String = scene_meta.get("scene_file", "")
	assert_false(scene_file.is_empty(), "场景文件路径不应为空")

	# 验证文件存在
	var file_exists := FileAccess.file_exists(scene_file)
	assert_true(file_exists, "场景文件应存在: " + scene_file)


## 测试加载不存在的场景文件
func test_load_nonexistent_scene_file() -> void:
	var scene_meta := SceneManager._find_scene_by_id("nonexistent_12345")
	assert_true(scene_meta.is_empty(), "不存在的场景应返回空字典")


## 测试所有场景文件都存在
func test_all_scene_files_exist() -> void:
	for scene_id in SceneManager._scenes:
		var meta: Dictionary = SceneManager._scenes[scene_id]
		var scene_file: String = meta.get("scene_file", "")
		if not scene_file.is_empty():
			var exists := FileAccess.file_exists(scene_file)
			assert_true(exists, "场景 %s 的文件应存在: %s" % [scene_id, scene_file])
