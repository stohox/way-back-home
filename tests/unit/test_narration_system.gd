## test_narration_system.gd
##
## NarrationSystem 单元测试。[br]
## 测试内容：[br]
##   - narration.json 加载[br]
##   - 按 ID 查询[br]
##   - 缺失 ID 返回空
extends GutTest


## 测试 narration.json 已加载
func test_narration_loaded() -> void:
	# NarrationSystem 是 autoload，应在 _ready 时加载 narration.json
	assert_gt(NarrationSystem._narrations.size(), 0, "narration.json 应已加载至少一条旁白")


## 测试按 ID 查询存在的旁白
func test_get_existing_narration() -> void:
	# 起点旁白 ID 应存在
	var meta := NarrationSystem.get_narration_meta("intro_tianliu_2008")
	assert_false(meta.is_empty(), "intro_tianliu_2008 旁白应存在")


## 测试缺失 ID 返回空字典
func test_get_missing_narration() -> void:
	var meta := NarrationSystem.get_narration_meta("nonexistent_id_12345")
	assert_true(meta.is_empty(), "不存在的 ID 应返回空字典")


## 测试结局旁白存在
func test_ending_narration_exists() -> void:
	var meta := NarrationSystem.get_narration_meta("ending_tianliu")
	assert_false(meta.is_empty(), "ending_tianliu 旁白应存在")
	assert_true(meta.has("text"), "结局旁白应有 text 字段")
