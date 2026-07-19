## test_data_validation.gd
##
## 数据文件字段完整性验证。[br]
## 测试内容：[br]
##   - scenes.json 字段完整性[br]
##   - objects.json 字段完整性[br]
##   - narration.json 字段完整性
extends GutTest


## 解析 JSON 文件并返回数组
## [param path] 文件路径
## [return] 数组数据
func _parse_json_array(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	assert_not_null(file, "文件应存在: " + path)
	var json_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	var err := json.parse(json_text)
	assert_eq(err, OK, "应为有效 JSON: " + path)

	var data: Variant = json.data
	# data 可能是 Array 或 Dictionary（含 "scenes"/"objects"/"narrations" 键）
	if data is Array:
		return data
	elif data is Dictionary:
		# 尝试从字典中提取数组
		for key in ["scenes", "objects", "narrations", "items", "data"]:
			if data.has(key) and data[key] is Array:
				return data[key]
	return []


## 测试 scenes.json 字段完整性
func test_scenes_json_fields() -> void:
	var data := _parse_json_array("res://data/scenes.json")
	assert_gt(data.size(), 0, "scenes.json 应至少有一个场景")

	for scene in data:
		assert_true(scene.has("id"), "场景应有 id 字段")
		assert_true(scene.has("name"), "场景应有 name 字段")
		assert_true(scene.has("scene_file"), "场景应有 scene_file 字段")


## 测试 objects.json 字段完整性
func test_objects_json_fields() -> void:
	var data := _parse_json_array("res://data/objects.json")
	assert_gte(data.size(), 10, "objects.json 应至少有 10 个物件")

	for obj in data:
		assert_true(obj.has("id"), "物件应有 id 字段")
		assert_true(obj.has("name"), "物件应有 name 字段")
		assert_true(obj.has("scene_id"), "物件应有 scene_id 字段")
		assert_true(obj.has("presence_mode"), "物件应有 presence_mode 字段")
		assert_true(obj.has("visible_in_eras"), "物件应有 visible_in_eras 字段")


## 测试 narration.json 字段完整性
func test_narration_json_fields() -> void:
	var data := _parse_json_array("res://data/narration.json")
	assert_gte(data.size(), 12, "narration.json 应至少有 12 条旁白")

	for narr in data:
		assert_true(narr.has("id"), "旁白应有 id 字段")
		assert_true(narr.has("text"), "旁白应有 text 字段")
