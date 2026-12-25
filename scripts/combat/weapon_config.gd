## 数据驱动武器配置 Resource（帧级时间轴、散布/后坐力、多弹丸霰弹、部位倍率、顿帧参数）
class_name WeaponConfig
extends Resource

enum WeaponKind {
	RANGED,
	MELEE,
}

@export var weapon_id: String = "pistol_9mm"
@export var display_name: String = "9mm 旧式手枪"
@export var kind: WeaponKind = WeaponKind.RANGED

## 伤害与削韧
@export var base_damage: float = 28.0
@export var poise_damage: float = 22.0
@export var headshot_multiplier: float = 2.2
@export var leg_multiplier: float = 0.78
@export var finisher_multiplier: float = 2.6
@export var knockback_strength: float = 3.2

## 帧级动作时间轴（秒）
@export var startup_time: float = 0.04
@export var active_time: float = 0.04
@export var recovery_time: float = 0.30
@export var cancel_window_start: float = 0.16 # 距动作开始多久后可被闪避/技能取消
@export var hitstop_normal: float = 0.042
@export var hitstop_weakpoint: float = 0.058

## 远程专属参数（RE2 凝视收束准星 + 支持多弹丸霰弹）
@export var max_range: float = 42.0
@export var mag_size: int = 8
@export var initial_reserve: int = 24
@export var reload_time: float = 1.45
@export var pellet_count: int = 1
@export var pellet_spread_deg: float = 0.0
@export var ammo_cost_per_shot: int = 1
@export var fire_sfx_id: String = "pistol_fire"
@export var hip_spread_deg: float = 3.2
@export var focus_spread_deg: float = 0.35
@export var focus_converge_time: float = 0.45
@export var bloom_per_shot_deg: float = 1.85
@export var bloom_decay_per_sec: float = 5.5
@export var recoil_pitch_deg: float = 1.75
@export var trauma_on_fire: float = 0.22

## 近战专属参数（三段连击 + 重劈斩 + 相机偏航弧形扫掠）
@export var melee_reach: float = 2.25
@export var melee_half_angle_deg: float = 58.0
@export var melee_sweep_radius: float = 0.96
@export var combo_reset_window: float = 0.90
@export var combo_damage_multipliers: PackedFloat32Array = PackedFloat32Array([1.0, 1.15, 1.55])
@export var combo_poise_multipliers: PackedFloat32Array = PackedFloat32Array([1.0, 1.20, 1.85])
@export var heavy_damage_multiplier: float = 1.95
@export var heavy_poise_multiplier: float = 2.45


static func create_default_pistol() -> WeaponConfig:
	var cfg := WeaponConfig.new()
	cfg.weapon_id = "pistol_9mm"
	cfg.display_name = "9mm 旧式手枪"
	cfg.kind = WeaponKind.RANGED
	cfg.base_damage = 28.0
	cfg.poise_damage = 24.0
	cfg.headshot_multiplier = 2.2
	cfg.leg_multiplier = 0.78
	cfg.knockback_strength = 2.6
	cfg.startup_time = 0.03
	cfg.active_time = 0.03
	cfg.recovery_time = 0.30
	cfg.cancel_window_start = 0.13
	cfg.hitstop_normal = 0.038
	cfg.hitstop_weakpoint = 0.056
	cfg.mag_size = 8
	cfg.initial_reserve = 24
	cfg.reload_time = 1.40
	cfg.pellet_count = 1
	cfg.pellet_spread_deg = 0.0
	cfg.fire_sfx_id = "pistol_fire"
	cfg.hip_spread_deg = 3.2
	cfg.focus_spread_deg = 0.35
	cfg.focus_converge_time = 0.42
	cfg.bloom_per_shot_deg = 1.85
	cfg.bloom_decay_per_sec = 5.5
	cfg.recoil_pitch_deg = 1.75
	cfg.trauma_on_fire = 0.24
	return cfg


static func create_default_crowbar() -> WeaponConfig:
	var cfg := WeaponConfig.new()
	cfg.weapon_id = "crowbar_melee"
	cfg.display_name = "精钢消防斧"
	cfg.kind = WeaponKind.MELEE
	cfg.base_damage = 30.0
	cfg.poise_damage = 34.0
	cfg.headshot_multiplier = 1.35
	cfg.leg_multiplier = 1.0
	cfg.finisher_multiplier = 2.6
	cfg.knockback_strength = 5.4
	cfg.startup_time = 0.12
	cfg.active_time = 0.095
	cfg.recovery_time = 0.23
	cfg.cancel_window_start = 0.21
	cfg.hitstop_normal = 0.048
	cfg.hitstop_weakpoint = 0.068
	cfg.melee_reach = 2.30
	cfg.melee_half_angle_deg = 60.0
	cfg.melee_sweep_radius = 0.98
	cfg.combo_reset_window = 0.90
	cfg.trauma_on_fire = 0.20
	return cfg


static func create_double_shotgun() -> WeaponConfig:
	var cfg := WeaponConfig.new()
	cfg.weapon_id = "shotgun_double"
	cfg.display_name = "老式双管猎枪"
	cfg.kind = WeaponKind.RANGED
	cfg.base_damage = 14.5 # 6 颗弹丸全中 87 伤害，近距爆发与削韧极强
	cfg.poise_damage = 16.0 # 6 颗全中削韧 96！
	cfg.headshot_multiplier = 1.55
	cfg.leg_multiplier = 0.85
	cfg.knockback_strength = 7.8
	cfg.startup_time = 0.04
	cfg.active_time = 0.04
	cfg.recovery_time = 0.46
	cfg.cancel_window_start = 0.24
	cfg.hitstop_normal = 0.055
	cfg.hitstop_weakpoint = 0.072
	cfg.max_range = 18.0
	cfg.mag_size = 2
	cfg.initial_reserve = 10
	cfg.reload_time = 1.65
	cfg.pellet_count = 6
	cfg.pellet_spread_deg = 4.8
	cfg.fire_sfx_id = "shotgun_blast"
	cfg.hip_spread_deg = 4.6
	cfg.focus_spread_deg = 2.4
	cfg.focus_converge_time = 0.38
	cfg.bloom_per_shot_deg = 3.2
	cfg.bloom_decay_per_sec = 4.8
	cfg.recoil_pitch_deg = 4.2
	cfg.trauma_on_fire = 0.48
	return cfg
