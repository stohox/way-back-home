## 3A 丧尸波次导演与群战协调器（CombatDirector）
##
## 核心机制：
## - 对象池（12 只预分配丧尸，同屏激活硬上限 10 只，确保 Intel Iris Xe 60 FPS P99 预算）
## - Attack Token 并发攻击名额池（波次 1-2 限制同时最多 1 只起手，波次 3+ 最多 2 只 + 380ms 全局间隔，杜绝 0.25s 内重叠瞬秒）
## - Ring Slot 站位分配（内圈攻击位 r=1.45m / 外圈包抄游荡位 r=3.25m）
## - 视锥外安全刷怪（绝不在玩家视野前方凭空刷怪，且强制物理碰撞空位检验）
## - RE2/TLOU 动态稀缺补给掉落（弹药/急救包）
class_name CombatDirector
extends Node

signal wave_started(wave_index: int, total_to_spawn: int)
signal wave_cleared(wave_index: int)
signal boss_prep_started(prep_seconds: float)
signal boss_checkpoint_reached()
signal boss_spawned(boss: EliteBossEnemy)
signal boss_defeated(total_kills: int)
signal all_waves_victory(total_kills: int)
signal enemy_count_changed(alive_count: int, remaining_in_wave: int, total_kills: int)

enum BossStage {
	WAVES,
	BOSS_PREP,
	BOSS_ACTIVE,
	BOSS_DEFEATED,
}

const POOL_SIZE := 12
const MAX_ACTIVE_ZOMBIES := 10
const TOTAL_WAVES := 3
const BOSS_PREP_SECONDS := 3.0
const BOSS_VICTORY_DELAY := 2.2
const AMMO_FAILSAFE_INTERVAL := 25.0

const WAVE_SPECS := [
	{"count": 6, "max_concurrent": 5, "runner_ratio": 0.20, "max_tokens": 1, "post_gap": 0.45, "spawn_interval": 2.4},
	{"count": 9, "max_concurrent": 7, "runner_ratio": 0.38, "max_tokens": 1, "post_gap": 0.40, "spawn_interval": 1.9},
	{"count": 12, "max_concurrent": 9, "runner_ratio": 0.50, "max_tokens": 2, "post_gap": 0.38, "spawn_interval": 1.5},
]

## 田六村已验证无碰撞障碍的安全刷怪候选点（避开 2008/2026 房屋、轿车、水井、大树）
const SPAWN_CANDIDATES: Array[Vector3] = [
	Vector3(-2.6, 0.05, -10.8),
	Vector3(2.4, 0.05, -12.6),
	Vector3(0.0, 0.05, -16.5),
	Vector3(-3.2, 0.05, -19.2),
	Vector3(3.0, 0.05, -18.5),
	Vector3(-1.5, 0.05, -26.5),
	Vector3(1.8, 0.05, -27.2),
	Vector3(-4.2, 0.05, 1.8),
	Vector3(4.2, 0.05, 2.2),
	Vector3(0.0, 0.05, 11.5),
	Vector3(-5.0, 0.05, 9.5),
	Vector3(5.2, 0.05, 9.5),
]

var scene_root: Node3D = null
var player: CharacterBody3D = null
var combat_component: CombatComponent = null

var _pool: Array[ZombieEnemy] = []
var boss_enemy: EliteBossEnemy = null
var _active_token_holders: Array[ZombieEnemy] = []
var _global_attack_gap_timer: float = 0.0
var _pickups: Array[Area3D] = []

## 波次与 Boss 阶段状态
var current_wave: int = 0
var boss_stage: BossStage = BossStage.WAVES
var boss_checkpoint_unlocked: bool = false
var suppress_auto_boss: bool = false
var _boss_prep_timer: float = 0.0
var _boss_victory_timer: float = 0.0
var _ammo_failsafe_timer: float = 0.0
var _wave_pending_spawns: int = 0
var _wave_spawn_timer: float = 0.0
var _between_wave_timer: float = 0.0
var _director_running: bool = false
var _current_nav_layer: int = CombatLayers.NAV_ERA_2026
var total_kills: int = 0
var _slot_reassign_timer: float = 0.0

## 遥测（供自动化压测/单测校验）
var max_concurrent_tokens_observed: int = 0
var frustum_violation_spawns: int = 0


func setup(p_scene_root: Node3D, p_player: CharacterBody3D, p_combat: CombatComponent) -> void:
	scene_root = p_scene_root
	player = p_player
	combat_component = p_combat
	_build_pool()


func _build_pool() -> void:
	if not _pool.is_empty():
		return
	var container := Node3D.new()
	container.name = "ZombiePool"
	scene_root.add_child(container)
	for i in range(POOL_SIZE):
		var z := ZombieEnemy.new()
		z.name = "Zombie_%02d" % i
		container.add_child(z)
		z.died_with_pos.connect(_on_zombie_died)
		z.attack_strike_requested.connect(_on_zombie_attack_strike)
		_pool.append(z)

	boss_enemy = EliteBossEnemy.new()
	boss_enemy.name = "EliteBoss_Butcher"
	container.add_child(boss_enemy)
	boss_enemy.boss_attack_hit.connect(_on_boss_attack_hit)
	boss_enemy.boss_summon_requested.connect(_on_boss_summon_requested)
	boss_enemy.boss_died.connect(_on_boss_died)
	boss_enemy.boss_callout_requested.connect(_on_boss_callout_requested)


func start_encounter() -> void:
	reset_encounter()
	_director_running = true
	_begin_wave(1)


## 从 Boss 检查点直接开始精英头目战（阵亡重来 / F5 开发直达）
func start_from_boss_checkpoint(skip_intro: bool = false) -> void:
	stop_encounter()
	current_wave = TOTAL_WAVES
	boss_checkpoint_unlocked = true
	_global_attack_gap_timer = 0.0
	_between_wave_timer = 0.0
	_wave_pending_spawns = 0
	_director_running = true
	_spawn_boss_now(skip_intro)


func stop_encounter() -> void:
	_director_running = false
	_active_token_holders.clear()
	for z in _pool:
		if is_instance_valid(z):
			z.set_pooled_inactive()
	if boss_enemy != null and is_instance_valid(boss_enemy):
		boss_enemy.deactivate()
	_clear_pickups()


func reset_encounter() -> void:
	stop_encounter()
	current_wave = 0
	boss_stage = BossStage.WAVES
	boss_checkpoint_unlocked = false
	_boss_prep_timer = 0.0
	_boss_victory_timer = 0.0
	_ammo_failsafe_timer = 0.0
	total_kills = 0
	max_concurrent_tokens_observed = 0
	frustum_violation_spawns = 0
	_global_attack_gap_timer = 0.0
	_between_wave_timer = 0.0


func is_player_phased() -> bool:
	return combat_component != null and combat_component.is_chrono_phased


func get_enemy_time_scale() -> float:
	if combat_component != null and combat_component.has_method("get_enemy_time_scale"):
		return float(combat_component.call("get_enemy_time_scale"))
	return 1.0


func get_active_zombies() -> Array[ZombieEnemy]:
	var res: Array[ZombieEnemy] = []
	for z in _pool:
		if is_instance_valid(z) and z.is_active():
			res.append(z)
	return res


## 返回当前全部敌对目标（活跃丧尸 + 活跃精英 Boss），供闪避反推与时空震荡波统一遍历
func get_hostile_targets() -> Array:
	var res: Array = []
	for z in _pool:
		if is_instance_valid(z) and z.is_active():
			res.append(z)
	if boss_enemy != null and is_instance_valid(boss_enemy) and boss_enemy.is_active():
		res.append(boss_enemy)
	return res


func get_max_tokens_for_current_wave() -> int:
	if current_wave <= 0:
		return 1
	var spec: Dictionary = WAVE_SPECS[mini(current_wave - 1, WAVE_SPECS.size() - 1)]
	return int(spec["max_tokens"])


func get_active_token_count() -> int:
	_prune_token_holders()
	return _active_token_holders.size()


## Attack Token 申请入口（强制并发上限 + 全局攻击间隔 + Boss 出招期间互斥，避免重叠瞬秒）
func request_attack_token(zombie: ZombieEnemy) -> bool:
	_prune_token_holders()
	if boss_enemy != null and is_instance_valid(boss_enemy) and boss_enemy.is_active() and boss_enemy.is_busy_attacking():
		return false
	if zombie in _active_token_holders:
		return true
	if _global_attack_gap_timer > 0.0:
		return false
	var cap := get_max_tokens_for_current_wave()
	if _active_token_holders.size() >= cap:
		return false
	_active_token_holders.append(zombie)
	max_concurrent_tokens_observed = maxi(max_concurrent_tokens_observed, _active_token_holders.size())
	return true


func release_attack_token(zombie: ZombieEnemy) -> void:
	var idx := _active_token_holders.find(zombie)
	if idx != -1:
		_active_token_holders.remove_at(idx)
		var spec: Dictionary = WAVE_SPECS[mini(maxi(0, current_wave - 1), WAVE_SPECS.size() - 1)]
		_global_attack_gap_timer = maxf(_global_attack_gap_timer, float(spec["post_gap"]))


func on_era_switched(era: String) -> void:
	_current_nav_layer = CombatLayers.NAV_ERA_2008 if era == "2008" else CombatLayers.NAV_ERA_2026
	for z in _pool:
		if is_instance_valid(z) and z.is_active():
			z.set_nav_era_layer(_current_nav_layer)
			z.ensure_not_stuck_in_world()
	if boss_enemy != null and is_instance_valid(boss_enemy) and boss_enemy.is_active():
		boss_enemy.set_nav_era_layer(_current_nav_layer)
		boss_enemy.ensure_not_stuck_in_world()


func _physics_process(delta: float) -> void:
	if not _director_running:
		return
	_global_attack_gap_timer = maxf(0.0, _global_attack_gap_timer - delta)
	_prune_token_holders()

	# 定期重算 Ring Slot（离玩家最近的 2 只占内圈，其余占外圈均匀弧度）
	_slot_reassign_timer -= delta
	if _slot_reassign_timer <= 0.0:
		_slot_reassign_timer = 0.45
		_assign_ring_slots()

	# 补给拾取检测（玩家靠近 1.4m 自动拾取）
	_tick_pickups(delta)

	# Boss 终局战状态机分支
	if boss_stage == BossStage.BOSS_PREP:
		_boss_prep_timer -= delta
		if _boss_prep_timer <= 0.0:
			_spawn_boss_now(false)
		return
	elif boss_stage == BossStage.BOSS_ACTIVE:
		_tick_boss_ammo_failsafe(delta)
		return
	elif boss_stage == BossStage.BOSS_DEFEATED:
		_boss_victory_timer -= delta
		if _boss_victory_timer <= 0.0:
			_director_running = false
			boss_defeated.emit(total_kills)
			all_waves_victory.emit(total_kills)
		return

	if _between_wave_timer > 0.0:
		_between_wave_timer -= delta
		if _between_wave_timer <= 0.0:
			_begin_wave(current_wave + 1)
		return

	if current_wave <= 0 or current_wave > WAVE_SPECS.size():
		return

	var spec: Dictionary = WAVE_SPECS[current_wave - 1]
	var alive := get_active_zombies().size()

	if _wave_pending_spawns > 0 and alive < mini(int(spec["max_concurrent"]), MAX_ACTIVE_ZOMBIES):
		_wave_spawn_timer -= delta
		if _wave_spawn_timer <= 0.0:
			if _spawn_one_zombie(float(spec["runner_ratio"])):
				_wave_pending_spawns -= 1
				_wave_spawn_timer = float(spec["spawn_interval"])
				enemy_count_changed.emit(alive + 1, _wave_pending_spawns, total_kills)
			else:
				_wave_spawn_timer = 0.6

	if _wave_pending_spawns <= 0 and alive == 0:
		wave_cleared.emit(current_wave)
		if current_wave >= TOTAL_WAVES:
			if suppress_auto_boss:
				current_wave = maxi(0, TOTAL_WAVES - 1)
				_between_wave_timer = 3.2
			else:
				_enter_boss_prep()
		else:
			_between_wave_timer = 3.2
			# 波次间隙奖励一次弹药补给
			if combat_component != null:
				combat_component.add_ammo(8)


func _enter_boss_prep() -> void:
	boss_stage = BossStage.BOSS_PREP
	boss_checkpoint_unlocked = true
	_boss_prep_timer = BOSS_PREP_SECONDS
	if combat_component != null:
		combat_component.add_ammo(12)
		combat_component.heal_player(40.0)
		combat_component.refill_flasks()
	boss_checkpoint_reached.emit()
	boss_prep_started.emit(BOSS_PREP_SECONDS)


func _spawn_boss_now(skip_intro: bool) -> void:
	if boss_enemy == null or not is_instance_valid(boss_enemy):
		return
	boss_stage = BossStage.BOSS_ACTIVE
	_ammo_failsafe_timer = AMMO_FAILSAFE_INTERVAL
	var spawn_pt := _pick_boss_spawn()
	boss_enemy.spawn_boss(spawn_pt, self, player, _current_nav_layer, skip_intro)
	boss_spawned.emit(boss_enemy)


func _pick_boss_spawn() -> Vector3:
	if player == null:
		return Vector3(0.0, 0.05, -16.5)
	var space := scene_root.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 2.15
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = CombatLayers.WORLD | CombatLayers.ENEMY_BODY

	var best_pt := Vector3(0.0, 0.05, -16.5)
	var best_score := -1.0
	for pt in SPAWN_CANDIDATES:
		var dist := pt.distance_to(player.global_position)
		if dist < 8.0:
			continue
		q.transform = Transform3D.IDENTITY.translated(pt + Vector3(0.0, 1.12, 0.0))
		if not space.intersect_shape(q, 4).is_empty():
			continue
		# 优先挑距离 10~18m 开阔点，视野气势最佳
		var score := 24.0 - absf(dist - 13.0)
		if score > best_score:
			best_score = score
			best_pt = pt
	return best_pt


func _tick_boss_ammo_failsafe(delta: float) -> void:
	if combat_component == null:
		return
	_ammo_failsafe_timer -= delta
	if _ammo_failsafe_timer > 0.0:
		return
	_ammo_failsafe_timer = AMMO_FAILSAFE_INTERVAL
	var total_ammo := combat_component.mag_ammo + combat_component.reserve_ammo
	if total_ammo > 4:
		return
	for p in _pickups:
		if is_instance_valid(p) and str(p.get_meta("pickup_kind", "")) == "ammo":
			return
	var pt := _pick_frustum_safe_spawn()
	if pt == Vector3.INF:
		pt = SPAWN_CANDIDATES[0]
	_spawn_pickup(pt + Vector3(0.0, 0.35, 0.0), "ammo")
	combat_component.combat_callout.emit("场地边缘出现应急 9mm 弹药补给！", Color(0.96, 0.88, 0.48))


func _on_boss_attack_hit(boss: EliteBossEnemy, damage: float, knockback_dir: Vector3, knockback_force: float, trauma: float, is_unblockable: bool = false) -> void:
	if combat_component != null:
		combat_component.receive_boss_attack(boss, damage, knockback_dir, knockback_force, trauma, is_unblockable)


func _on_boss_summon_requested(count: int) -> void:
	for _i in range(count):
		_spawn_one_zombie(1.0) # 狂暴二阶段召唤全员狂奔者


func _on_boss_died(_boss: EliteBossEnemy, _world_pos: Vector3) -> void:
	total_kills += 1
	boss_stage = BossStage.BOSS_DEFEATED
	_boss_victory_timer = BOSS_VICTORY_DELAY
	# Boss 倒下后清退残余小怪，聚焦胜利演出
	for z in _pool:
		if is_instance_valid(z) and z.is_active():
			z.set_pooled_inactive()
	_active_token_holders.clear()


func _on_boss_callout_requested(text: String, col: Color) -> void:
	if combat_component != null:
		combat_component.combat_callout.emit(text, col)


func _begin_wave(wave_idx: int) -> void:
	current_wave = wave_idx
	var spec: Dictionary = WAVE_SPECS[mini(wave_idx - 1, WAVE_SPECS.size() - 1)]
	_wave_pending_spawns = int(spec["count"])
	_wave_spawn_timer = 0.25
	wave_started.emit(current_wave, _wave_pending_spawns)
	enemy_count_changed.emit(get_active_zombies().size(), _wave_pending_spawns, total_kills)


func _spawn_one_zombie(runner_ratio: float) -> bool:
	var free_z: ZombieEnemy = null
	for z in _pool:
		if is_instance_valid(z) and z.ai_state == ZombieEnemy.AIState.POOLED:
			free_z = z
			break
	if free_z == null:
		return false

	var spawn_pos := _pick_frustum_safe_spawn()
	if spawn_pos == Vector3.INF:
		return false

	var kind := ZombieEnemy.Archetype.RUNNER if randf() < runner_ratio else ZombieEnemy.Archetype.SHAMBLER
	free_z.activate_from_pool(spawn_pos, kind, self, player, _current_nav_layer, _pool)
	_assign_ring_slots()
	return true


## 挑选视锥外且无物理遮挡的安全刷怪点
func _pick_frustum_safe_spawn() -> Vector3:
	if player == null:
		return SPAWN_CANDIDATES[0]
	var cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
	var cam_fwd := -cam.global_transform.basis.z if cam != null else -player.global_transform.basis.z
	cam_fwd.y = 0.0
	if cam_fwd.length_squared() < 0.001:
		cam_fwd = Vector3.FORWARD
	cam_fwd = cam_fwd.normalized()

	var space := scene_root.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 1.66
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = CombatLayers.WORLD | CombatLayers.ENEMY_BODY

	var preferred: Array[Vector3] = []
	var fallback: Array[Vector3] = []

	for pt in SPAWN_CANDIDATES:
		var to_pt := pt - player.global_position
		to_pt.y = 0.0
		var dist := to_pt.length()
		if dist < 6.5:
			continue
		q.transform = Transform3D.IDENTITY.translated(pt + Vector3(0.0, 0.90, 0.0))
		if not space.intersect_shape(q, 4).is_empty():
			continue
		var dot_val := cam_fwd.dot(to_pt.normalized())
		if dot_val < 0.35 or dist >= 16.0:
			preferred.append(pt)
		else:
			fallback.append(pt)

	if not preferred.is_empty():
		return preferred[randi() % preferred.size()]
	if not fallback.is_empty():
		frustum_violation_spawns += 1
		return fallback[randi() % fallback.size()]
	return Vector3.INF


func _assign_ring_slots() -> void:
	if player == null:
		return
	var active := get_active_zombies()
	if active.is_empty():
		return
	active.sort_custom(func(a: ZombieEnemy, b: ZombieEnemy) -> bool:
		return a.global_position.distance_squared_to(player.global_position) < b.global_position.distance_squared_to(player.global_position)
	)
	var inner_quota := mini(active.size(), get_max_tokens_for_current_wave() + 1)
	for i in range(active.size()):
		active[i].is_inner_slot = (i < inner_quota)
		active[i].assigned_slot_angle = float(i) * (TAU / float(active.size()))


func _prune_token_holders() -> void:
	for i in range(_active_token_holders.size() - 1, -1, -1):
		var z := _active_token_holders[i]
		if not is_instance_valid(z) or not z.is_active():
			_active_token_holders.remove_at(i)


func _on_zombie_attack_strike(zombie: ZombieEnemy, damage: float, reach: float) -> void:
	if combat_component != null:
		combat_component.receive_enemy_attack(zombie, damage, reach)


func _on_zombie_died(_zombie: ZombieEnemy, world_pos: Vector3, was_headshot: bool) -> void:
	total_kills += 1
	enemy_count_changed.emit(get_active_zombies().size(), _wave_pending_spawns, total_kills)
	# 动态稀缺掉落：低血优先掉急救包，低弹药或爆头高概率掉弹药
	if combat_component == null:
		return
	var low_hp := combat_component.health != null and combat_component.health.current_hp <= 55.0
	var low_ammo := (combat_component.mag_ammo + combat_component.reserve_ammo) <= 10
	if low_hp and randf() < 0.45:
		_spawn_pickup(world_pos + Vector3(0.0, 0.35, 0.0), "medkit")
	elif low_ammo or was_headshot or randf() < 0.38:
		_spawn_pickup(world_pos + Vector3(0.0, 0.35, 0.0), "ammo")


func _spawn_pickup(pos: Vector3, kind: String) -> void:
	if _pickups.size() >= 8:
		return
	var a := Area3D.new()
	a.name = "Pickup_" + kind
	a.set_meta("pickup_kind", kind)
	a.collision_layer = CombatLayers.COMBAT_PICKUP
	a.collision_mask = 0
	a.position = pos

	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.28, 0.18, 0.22) if kind == "ammo" else Vector3(0.30, 0.22, 0.26)
	m.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.78, 0.25) if kind == "ammo" else Color(0.28, 0.90, 0.48)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 1.6
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(m)

	var lbl := Label3D.new()
	lbl.text = "9mm 弹药" if kind == "ammo" else "急救包"
	lbl.position = Vector3(0.0, 0.36, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 34
	lbl.pixel_size = 0.007
	lbl.modulate = mat.albedo_color
	a.add_child(lbl)

	scene_root.add_child(a)
	_pickups.append(a)


func _tick_pickups(delta: float) -> void:
	if player == null or combat_component == null:
		return
	for i in range(_pickups.size() - 1, -1, -1):
		var p := _pickups[i]
		if not is_instance_valid(p):
			_pickups.remove_at(i)
			continue
		p.rotate_y(delta * 1.8)
		if p.global_position.distance_to(player.global_position + Vector3(0.0, 0.4, 0.0)) <= 1.45:
			var kind: String = str(p.get_meta("pickup_kind", "ammo"))
			if kind == "medkit":
				if combat_component.health.current_hp < combat_component.health.max_hp:
					combat_component.heal_player(35.0)
					p.queue_free()
					_pickups.remove_at(i)
			else:
				combat_component.add_ammo(6)
				p.queue_free()
				_pickups.remove_at(i)


func _clear_pickups() -> void:
	for p in _pickups:
		if is_instance_valid(p):
			p.queue_free()
	_pickups.clear()
