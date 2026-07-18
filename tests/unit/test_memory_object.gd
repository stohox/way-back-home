## test_memory_object.gd
##
## MemoryObject 单元测试。[br]
## 测试内容：[br]
##   - on_pickup 发射 triggered 信号[br]
##   - 3 秒冷却机制
extends GutTest

## 测试用 MemoryObject 实例
var _obj: MemoryObject


## 每个测试前创建 MemoryObject 实例
func before_each() -> void:
	_obj = MemoryObject.new()
	_obj.object_id = "test_object"
	_obj.object_name = "测试物件"
	_obj.narration_id = "intro_tianliu"
	_obj.visible_in_eras = ["2008", "2026"]


## 每个测试后清理
func after_each() -> void:
	if _obj != null and is_instance_valid(_obj):
		_obj.queue_free()


## 测试 on_pickup 发射 triggered 信号
func test_on_pickup_emits_signal() -> void:
	var signal_received := false
	var received_id := ""
	_obj.triggered.connect(func(obj_id: String):
		signal_received = true
		received_id = obj_id
	)

	_obj.on_pickup()

	assert_true(signal_received, "on_pickup 应发射 triggered 信号")
	assert_eq(received_id, "test_object", "信号参数应为 test_object")


## 测试 3 秒冷却机制
func test_cooldown_prevents_rapid_trigger() -> void:
	var trigger_count := 0
	_obj.triggered.connect(func(_obj_id: String):
		trigger_count += 1
	)

	# 第一次触发
	_obj.on_pickup()
	assert_eq(trigger_count, 1, "第一次触发应成功")

	# 立即再次触发——应被冷却阻止
	_obj.on_pickup()
	assert_eq(trigger_count, 1, "冷却期内第二次触发应被阻止")


## 测试 object_id 属性
func test_object_id_property() -> void:
	assert_eq(_obj.object_id, "test_object", "object_id 应正确设置")


## 测试 visible_in_eras 属性
func test_visible_in_eras_property() -> void:
	assert_true("2008" in _obj.visible_in_eras, "2008 应在可见时点列表中")
	assert_true("2026" in _obj.visible_in_eras, "2026 应在可见时点列表中")
