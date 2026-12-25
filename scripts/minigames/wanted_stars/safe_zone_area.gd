## 安全屋 / 躲藏点触发区（SafeZoneArea）
##
## 玩家在 2008 年走入后自动调用 WantedStarsSystem.enter_safe_zone()：
##   - grandma_house：奶奶护短，瞬间清零大人警觉星级
##   - haystack / bridge_arch：大幅加速星级衰减
class_name SafeZoneArea
extends Area3D

@export var zone_id: String = "grandma_house"
@export var zone_radius: float = 3.2
@export var active_era: String = "2008"

var _system: WantedStarsSystem = null
var _label: Label3D = null


func setup(sys: WantedStarsSystem, p_zone_id: String, p_pos: Vector3, p_radius: float = 3.2) -> void:
	_system = sys
	zone_id = p_zone_id
	position = p_pos
	zone_radius = p_radius


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0xFFFFFFFF
	monitoring = true
	monitorable = false
	add_to_group("wanted_safe_zones")
	_ensure_collision()
	_ensure_label()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = zone_radius
	cs.shape = sphere
	cs.position = Vector3(0.0, 1.0, 0.0)
	add_child(cs)


func _ensure_label() -> void:
	if get_node_or_null("ZoneLabel3D") != null:
		return
	_label = Label3D.new()
	_label.name = "ZoneLabel3D"
	_label.position = Vector3(0.0, 2.05, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 34
	_label.pixel_size = 0.0028
	_label.outline_size = 5
	_label.modulate = Color(0.68, 0.96, 0.72, 0.88)
	_label.text = ("安全屋 · " + _system.get_safe_zone_label(zone_id)) if _system != null else zone_id
	add_child(_label)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active := active_era.is_empty() or era == active_era
	visible = active
	monitoring = active


func _on_body_entered(body: Node3D) -> void:
	if _system == null or not _is_player_body(body):
		return
	_system.enter_safe_zone(zone_id)


func _on_body_exited(body: Node3D) -> void:
	if _system == null or not _is_player_body(body):
		return
	_system.exit_safe_zone(zone_id)


func _is_player_body(body: Node3D) -> bool:
	return body != null and (body.is_in_group("player") or body.name == "Player")
