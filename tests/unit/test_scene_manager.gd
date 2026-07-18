## test_scene_manager.gd
##
## SceneManager 单元测试。[br]
## 测试内容：[br]
##   - 加载存在的场景[br]
##   - 加载不存在的场景
extends GutTest


## 测试 scenes.json 已加载
func test_scenes_loaded() -> void:
	assert_gt(SceneManager._scenes.size(), 0, "scenes.json 应已加载至少一个场景")


## 测试查找存在的场景
func test_find_existing_scene() -> void:
	var meta := SceneManager._find_scene_by_id("tianliu_village")
	assert_false(meta.is_empty(), "tianliu_village 场景应存在")
	assert_true(meta.has("scene_file"), "场景元数据应有 scene_file 字段")


## 测试查找不存在的场景
func test_find_nonexistent_scene() -> void:
	var meta := SceneManager._find_scene_by_id("nonexistent_scene_12345")
	assert_true(meta.is_empty(), "不存在的场景应返回空字典")


## 测试所有场景都有必要字段
func test_all_scenes_have_required_fields() -> void:
	for scene_id in SceneManager._scenes:
		var meta: Dictionary = SceneManager._scenes[scene_id]
		assert_true(meta.has("id"), "场景 %s 应有 id 字段" % scene_id)
		assert_true(meta.has("name"), "场景 %s 应有 name 字段" % scene_id)
		assert_true(meta.has("scene_file"), "场景 %s 应有 scene_file 字段" % scene_id)
