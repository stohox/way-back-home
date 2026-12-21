## test_scene_manager.gd
##
## SceneManager 单元测试。[br]
## 测试内容：[br]
##   - 加载存在的场景[br]
##   - 加载不存在的场景
extends GutTest


## 测试 scenes.json 已加载
func test_scenes_loaded() -> void:
	assert_gt(SceneManager.get_scene_count(), 0, "scenes.json 应已加载至少一个场景")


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
	var scenes := SceneManager.get_all_scenes()
	for scene in scenes:
		assert_true(scene.has("id"), "场景应有 id 字段")
		assert_true(scene.has("name"), "场景应有 name 字段")
		assert_true(scene.has("scene_file"), "场景应有 scene_file 字段")


## 测试命名出生点解析与回退
func test_named_spawn_point_resolution() -> void:
	var sp := SceneManager.get_spawn_point("qiaodong_market", "from_school")
	assert_false(sp.is_empty(), "应解析到命名出生点 from_school")
	assert_almost_eq(float(sp.get("z", 0.0)), -36.5, 0.01)

	var fallback := SceneManager.get_spawn_point("qiaodong_market", "unknown_spawn_xyz")
	var default_entry := SceneManager.get_entry_point("qiaodong_market")
	assert_eq(float(fallback.get("z", 0.0)), float(default_entry.get("z", 0.0)), "未知出生点应回退默认 entry_point")

	SceneManager.pending_spawn_id = "from_market"
	var consumed := SceneManager.consume_pending_spawn("central_school")
	assert_almost_eq(float(consumed.get("z", 0.0)), 18.0, 0.01)
	assert_eq(SceneManager.pending_spawn_id, "", "消费后 pending_spawn_id 应清空")
