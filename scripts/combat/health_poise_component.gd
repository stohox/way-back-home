## 生命、韧性/硬直、腿部致残、无敌帧与局部顿帧状态组件
## 纯状态逻辑，可被玩家与丧尸共用，并支持 GUT 确定性单元测试。
class_name HealthPoiseComponent
extends Node

signal damaged(event: DamageEvent, final_damage: float, remaining_hp: float)
signal staggered(duration: float, knockback: Vector3)
signal crippled(duration: float)
signal died(last_event: DamageEvent)
signal healed(amount: float, current_hp: float)

@export var max_hp: float = 100.0
@export var max_poise: float = 45.0
@export var poise_regen_per_sec: float = 10.0
@export var poise_regen_delay: float = 2.2
@export var stagger_duration: float = 1.35

var current_hp: float = 100.0
var current_poise: float = 45.0
var is_dead: bool = false

## 状态计时器（秒）
var invulnerable_timer: float = 0.0
var stagger_timer: float = 0.0
var cripple_timer: float = 0.0
var hitstop_timer: float = 0.0
var _poise_delay_timer: float = 0.0

## 单次攻击 ID 去重（防止多部位 Hurtbox 或连续帧重复伤害同一目标）
var _recent_attack_ids: Dictionary = {}


func _ready() -> void:
	reset_full()


func reset_full() -> void:
	current_hp = max_hp
	current_poise = max_poise
	is_dead = false
	invulnerable_timer = 0.0
	stagger_timer = 0.0
	cripple_timer = 0.0
	hitstop_timer = 0.0
	_poise_delay_timer = 0.0
	_recent_attack_ids.clear()


func tick(delta: float) -> void:
	if is_dead:
		return
	if invulnerable_timer > 0.0:
		invulnerable_timer = maxf(0.0, invulnerable_timer - delta)
	if hitstop_timer > 0.0:
		hitstop_timer = maxf(0.0, hitstop_timer - delta)
		return # 局部顿帧期间暂停硬直/韧性流逝，保留受击定格张力
	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)
	if cripple_timer > 0.0:
		cripple_timer = maxf(0.0, cripple_timer - delta)

	if _poise_delay_timer > 0.0:
		_poise_delay_timer = maxf(0.0, _poise_delay_timer - delta)
	elif current_poise < max_poise and stagger_timer <= 0.0:
		current_poise = minf(max_poise, current_poise + poise_regen_per_sec * delta)

	# 清理过期 attack_id（保留最近 0.5s）
	if not _recent_attack_ids.is_empty():
		var expired: Array = []
		for aid in _recent_attack_ids:
			_recent_attack_ids[aid] = float(_recent_attack_ids[aid]) - delta
			if float(_recent_attack_ids[aid]) <= 0.0:
				expired.append(aid)
		for aid in expired:
			_recent_attack_ids.erase(aid)


func is_invulnerable() -> bool:
	return invulnerable_timer > 0.0


func is_staggered() -> bool:
	return stagger_timer > 0.0


func is_crippled() -> bool:
	return cripple_timer > 0.0


func is_in_hitstop() -> bool:
	return hitstop_timer > 0.0


func grant_invulnerability(duration: float) -> void:
	invulnerable_timer = maxf(invulnerable_timer, duration)


func apply_hitstop(duration: float) -> void:
	hitstop_timer = maxf(hitstop_timer, duration)


func heal(amount: float) -> float:
	if is_dead or amount <= 0.0:
		return 0.0
	var before := current_hp
	current_hp = minf(max_hp, current_hp + amount)
	var actual := current_hp - before
	if actual > 0.0:
		healed.emit(actual, current_hp)
	return actual


## 应用统一伤害事件；返回字典描述命中结果 {applied, final_damage, broke_poise, crippled, killed}
func apply_damage(event: DamageEvent) -> Dictionary:
	var result := {
		"applied": false,
		"final_damage": 0.0,
		"broke_poise": false,
		"crippled": false,
		"killed": false,
		"blocked_reason": "",
	}
	if event == null or is_dead:
		result["blocked_reason"] = "dead_or_null"
		return result
	if is_invulnerable():
		result["blocked_reason"] = "invulnerable"
		return result
	if event.attack_id > 0 and _recent_attack_ids.has(event.attack_id):
		result["blocked_reason"] = "duplicate_attack_id"
		return result
	if event.attack_id > 0:
		_recent_attack_ids[event.attack_id] = 0.55

	var final_dmg := maxf(0.0, event.get_final_damage())
	current_hp = maxf(0.0, current_hp - final_dmg)
	result["applied"] = true
	result["final_damage"] = final_dmg

	if event.hitstop_duration > 0.0:
		apply_hitstop(event.hitstop_duration)

	damaged.emit(event, final_dmg, current_hp)

	if current_hp <= 0.0:
		is_dead = true
		result["killed"] = true
		died.emit(event)
		return result

	# 腿部命中致残减速（RE2 经典断腿减速循环）
	if event.causes_cripple and event.cripple_duration > 0.0:
		cripple_timer = maxf(cripple_timer, event.cripple_duration)
		result["crippled"] = true
		crippled.emit(event.cripple_duration)

	# 削韧与破防硬直判定
	if event.poise_damage > 0.0:
		current_poise = maxf(0.0, current_poise - event.poise_damage)
		_poise_delay_timer = poise_regen_delay
		if current_poise <= 0.0 or event.is_stagger_counter:
			current_poise = max_poise
			stagger_timer = maxf(stagger_timer, stagger_duration)
			result["broke_poise"] = true
			staggered.emit(stagger_duration, event.knockback_impulse)

	return result
