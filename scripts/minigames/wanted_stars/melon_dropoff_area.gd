## 《西瓜田大作战》秘密基地交付区（MelonDropoffArea）
##
## 玩家在 2008 年抱紧西瓜抵达此处自动完成交付结算并写入跨年代旗标。
class_name MelonDropoffArea
extends Area3D

@export var dropoff_radius: float = 2.8
@export var split_mode: String = "shared_with_friends"
@export var active_era: String = "2008"

var _heist: MelonHeistController = null


func setup(heist: MelonHeistController, p_pos: Vector3, p_radius: float = 2.8) -> void:
	_heist = heist
	position = p_pos
	dropoff_radius = p_radius


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0xFFFFFFFF
	monitoring = true
	monitorable = false
	add_to_group("melon_dropoff_areas")
	_ensure_collision()
	_ensure_label()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = dropoff_radius
	cs.shape = sphere
	cs.position = Vector3(0.0, 1.0, 0.0)
	add_child(cs)


func _ensure_label() -> void:
	if get_node_or_null("DropoffLabel3D") != null:
		return
	var lbl := Label3D.new()
	lbl.name = "DropoffLabel3D"
	lbl.position = Vector3(0.0, 1.95, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 34
	lbl.pixel_size = 0.0028
	lbl.outline_size = 5
	lbl.modulate = Color(1.0, 0.86, 0.42, 0.90)
	lbl.text = "秘密基地 · 交西瓜点"
	add_child(lbl)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active := active_era.is_empty() or era == active_era
	visible = active
	monitoring = active


func _on_body_entered(body: Node3D) -> void:
	if _heist == null:
		return
	if body != null and (body.is_in_group("player") or body.name == "Player"):
		_heist.deliver_melon(split_mode)
