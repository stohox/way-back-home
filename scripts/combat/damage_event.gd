## 统一伤害事件载荷（伤害、部位、削韧、击退、顿帧、致残）
class_name DamageEvent
extends RefCounted

enum HitZone {
	TORSO,
	HEAD,
	LEGS,
}

var base_damage: float = 0.0
var zone: HitZone = HitZone.TORSO
var zone_multiplier: float = 1.0
var poise_damage: float = 0.0
var knockback_impulse: Vector3 = Vector3.ZERO
var hitstop_duration: float = 0.0
var causes_cripple: bool = false
var cripple_duration: float = 0.0
var is_finisher: bool = false
var is_stagger_counter: bool = false
var hit_position: Vector3 = Vector3.ZERO
var hit_normal: Vector3 = Vector3.UP
var source: Node = null
var attack_id: int = 0


func get_final_damage() -> float:
	return base_damage * zone_multiplier
