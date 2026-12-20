## 部位受击盒（挂载于丧尸 Head/Torso/Legs 或玩家身体，位于独立 Hurtbox 物理层）
class_name Hurtbox3D
extends Area3D

@export var zone: DamageEvent.HitZone = DamageEvent.HitZone.TORSO
@export var zone_multiplier_override: float = -1.0 # <0 表示采用武器自身部位倍率
var owner_actor: Node = null


func setup(actor: Node, hit_zone: DamageEvent.HitZone, shape: Shape3D, local_pos: Vector3, layer_mask: int = CombatLayers.ENEMY_HURTBOX) -> void:
	owner_actor = actor
	zone = hit_zone
	collision_layer = layer_mask
	collision_mask = 0
	monitoring = false
	monitorable = true
	position = local_pos

	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		col.name = "CollisionShape3D"
		add_child(col)
	col.shape = shape


func get_zone_label() -> String:
	match zone:
		DamageEvent.HitZone.HEAD:
			return "HEAD"
		DamageEvent.HitZone.LEGS:
			return "LEGS"
		_:
			return "TORSO"
