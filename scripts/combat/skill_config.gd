## 数据驱动技能配置 Resource（闪避推开 / 时空闪切震荡）
class_name SkillConfig
extends Resource

@export var skill_id: String = ""
@export var display_name: String = ""
@export var cooldown: float = 1.15
@export var duration: float = 0.35
@export var iframes_duration: float = 0.35
@export var radius: float = 1.85
@export var damage: float = 0.0
@export var poise_damage: float = 60.0
@export var knockback_strength: float = 7.5
@export var hitstop_duration: float = 0.052
@export var dash_speed: float = 8.2
@export var perfect_refund_ratio: float = 0.5


static func create_emergency_evade() -> SkillConfig:
	var cfg := SkillConfig.new()
	cfg.skill_id = "emergency_evade"
	cfg.display_name = "紧急闪避 / 推开"
	cfg.cooldown = 1.15
	cfg.duration = 0.32
	cfg.iframes_duration = 0.35
	cfg.radius = 2.05
	cfg.damage = 10.0
	cfg.poise_damage = 55.0
	cfg.knockback_strength = 6.8
	cfg.hitstop_duration = 0.050
	cfg.dash_speed = 7.8
	cfg.perfect_refund_ratio = 0.5
	return cfg


static func create_chrono_rift() -> SkillConfig:
	var cfg := SkillConfig.new()
	cfg.skill_id = "chrono_rift"
	cfg.display_name = "2008 时空闪切 · 震荡"
	cfg.cooldown = 14.0
	cfg.duration = 3.0
	cfg.iframes_duration = 3.0
	cfg.radius = 4.8
	cfg.damage = 18.0
	cfg.poise_damage = 90.0
	cfg.knockback_strength = 8.5
	cfg.hitstop_duration = 0.055
	cfg.dash_speed = 0.0
	cfg.perfect_refund_ratio = 0.0
	return cfg
