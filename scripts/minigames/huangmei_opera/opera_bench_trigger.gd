## 台下木长凳看戏交互点（OperaBenchTrigger）
##
## 遵守物理层 2 交互契约（get_interaction_prompt / is_non_pickup_interactable / on_pickup），
## 靠近老戏台前排板凳按 E 坐下看戏，再次按 E 或 Esc 起身。
class_name OperaBenchTrigger
extends Area3D

var _plugin: Node = null
var _show_floating_label: bool = true
var seat_index: int = 0


func setup(plugin: Node, p_pos: Vector3, show_label: bool = true, p_seat_index: int = 0) -> void:
	_plugin = plugin
	position = p_pos
	_show_floating_label = show_label
	seat_index = p_seat_index


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("opera_bench_triggers")
	_ensure_collision()
	if _show_floating_label:
		_ensure_label()


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.15, 1.5, 1.25)
	cs.shape = box
	cs.position = Vector3(0.0, 0.75, 0.0)
	add_child(cs)


func _ensure_label() -> void:
	if get_node_or_null("BenchPrompt3D") != null:
		return
	var lbl := Label3D.new()
	lbl.name = "BenchPrompt3D"
	lbl.text = "🎭 空座 · 看黄梅戏"
	lbl.position = Vector3(0.0, 1.38, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 34
	lbl.pixel_size = 0.0026
	lbl.outline_size = 6
	lbl.modulate = Color(1.0, 0.88, 0.48, 0.95)
	add_child(lbl)


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return "按 E 落座看黄梅戏（可点戏 / 叫好鼓掌）"


func on_interact() -> void:
	if _plugin != null and _plugin.has_method("enter_watch_mode"):
		_plugin.call("enter_watch_mode")


func on_pickup() -> void:
	on_interact()
