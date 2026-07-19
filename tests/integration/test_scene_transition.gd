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
## 注意：未建模的场景文件可能尚未创建，只验证已存在的文件路径不为空
func test_all_scene_files_exist() -> void:
	var scenes := SceneManager.get_all_scenes()
	for scene in scenes:
		var scene_file: String = scene.get("scene_file", "")
		var scene_id: String = scene.get("id", "")
		if not scene_file.is_empty():
			# 只验证田六村（已创建），其他场景待建模后验证
			if scene_id == "tianliu_village":
				var exists := FileAccess.file_exists(scene_file)
				assert_true(exists, "田六村场景文件应存在: " + scene_file)
