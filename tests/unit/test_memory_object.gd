## test_memory_object.gd
##
## MemoryObject 单元测试。[br]
## 测试内容：[br]
##   - on_pickup 发射 triggered(object_id, from_era) 信号[br]
##   - 3 秒冷却与过渡锁定机制[br]
##   - 属性与时点可见性同步
extends GutTest

const MemoryObjectScript := preload("res://scripts/world/memory_object.gd")

var _obj: Area3D
var _signal_received: bool = false
var _received_id: String = ""
var _received_era: String = ""
var _trigger_count: int = 0


func before_each() -> void:
	EraController.is_transitioning = false
	EraController.current_era = "2008"
	EraController._last_trigger_object_id = ""
	EraController._last_trigger_time = 0.0
	NarrationSystem.is_playing = false
	_signal_received = false
	_received_id = ""
	_received_era = ""
	_trigger_count = 0

	_obj = MemoryObjectScript.new()
	_obj.object_id = "test_object"
	_obj.object_name = "测试物件"
	_obj.presence_mode = "both_present"
	var eras: Array[String] = ["2008", "2026"]
	_obj.visible_in_eras = eras
	_obj.narration_on_trigger = {}
	_obj._configured = true
	add_child(_obj)


func after_each() -> void:
	if _obj != null and is_instance_valid(_obj):
		_obj.free()
		_obj = null
	EraController.is_transitioning = false


func _on_triggered(obj_id: String, from_era: String) -> void:
	_signal_received = true
	_received_id = obj_id
	_received_era = from_era
	_trigger_count += 1


func test_on_pickup_emits_signal() -> void:
	_obj.triggered.connect(_on_triggered)
	_obj.on_pickup()

	assert_true(_signal_received, "on_pickup 应发射 triggered 信号")
	assert_eq(_received_id, "test_object", "信号参数应为 test_object")
	assert_eq(_received_era, "2008", "出发时点应为 2008")


func test_cooldown_prevents_rapid_trigger() -> void:
	_obj.triggered.connect(_on_triggered)

	_obj.on_pickup()
	assert_eq(_trigger_count, 1, "第一次触发应成功")

	EraController.is_transitioning = false
	_obj.on_pickup()
	assert_eq(_trigger_count, 1, "冷却期内第二次触发应被阻止")


func test_object_id_property() -> void:
	assert_eq(_obj.object_id, "test_object", "object_id 应正确设置")


func test_visible_in_eras_property() -> void:
	assert_true("2008" in _obj.visible_in_eras, "2008 应在可见时点列表中")
	assert_true("2026" in _obj.visible_in_eras, "2026 应在可见时点列表中")
