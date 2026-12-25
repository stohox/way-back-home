## 独立撤离突围战插件总协调器（ExtractionModePlugin）
##
## 零侵入挂载于 CombatArenaScene（功能开关：extraction_combat_mode）：
## - 加载 res://data/extraction_mode.json
## - 装配物资（car_key / fuel_can）、桥东撤离信标、任务状态机、HUD 与周期性丧犬刷怪
## - 严格遵循 GameState.is_combat_session 隔离，绝不读写探索存档
class_name ExtractionModePlugin
extends Node3D

signal extraction_victory(rank: String, summary: Dictionary)
signal extraction_failed(summary: Dictionary)
signal dog_spawned(dog: ZombieDogEnemy)
signal mission_stage_changed(stage_name: String)

const CONFIG_PATH := "res://data/extraction_mode.json"
const FEATURE_FLAG := "extraction_combat_mode"

var _arena_root: Node3D = null
var _player: CharacterBody3D = null
var _config: Dictionary = {}
var _mission: ExtractionMissionController = null
var _hud: ExtractionHud = null
var _beacon: ExtractionVehicleBeacon = null
var _pickups: Array[ExtractionPickup] = []
var _active_dogs: Array[ZombieDogEnemy] = []
var _spawn_points: Array[Vector3] = []
var _dog_stats: Dictionary = {}

var _initial_spawn_delay: float = 3.5
var _spawn_interval: float = 7.5
var _holdout_spawn_interval: float = 4.5
var _max_active_dogs: int = 3
var _max_holdout_dogs: int = 4
var _spawn_timer: float = 0.0
var _spawn_cursor: int = 0
var _running: bool = false
var _hazard_attack_seq: int = 91000


func setup(arena_root: Node3D, player_ref: CharacterBody3D = null) -> bool:
	_arena_root = arena_root
	if player_ref != null:
		_player = player_ref
	elif arena_root != null:
		_player = arena_root.get_node_or_null("Player") as CharacterBody3D

	_config = _load_config()
	_extract_spawn_config(_config)
	_build_children()
	return true


func _load_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		push_warning("ExtractionModePlugin: 未找到配置文件 %s，使用默认参数" % CONFIG_PATH)
		return {}
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	var err: int = json.parse(file.get_as_text())
	file.close()
	if err != OK or not (json.data is Dictionary):
		push_warning("ExtractionModePlugin: 配置 JSON 解析失败: %s" % json.get_error_message())
		return {}
	return json.data as Dictionary


func _extract_spawn_config(cfg: Dictionary) -> void:
	var dog_raw: Variant = cfg.get("zombie_dog", {})
	if dog_raw is Dictionary:
		_dog_stats = (dog_raw as Dictionary).duplicate(true)

	var spawn_raw: Variant = cfg.get("spawning", {})
	if spawn_raw is Dictionary:
		var sp: Dictionary = spawn_raw as Dictionary
		_initial_spawn_delay = float(sp.get("initial_delay", _initial_spawn_delay))
		_spawn_interval = float(sp.get("spawn_interval", _spawn_interval))
		_holdout_spawn_interval = float(sp.get("holdout_spawn_interval", _holdout_spawn_interval))
		_max_active_dogs = int(sp.get("max_active_dogs", _max_active_dogs))
		_max_holdout_dogs = int(sp.get("max_holdout_dogs", _max_holdout_dogs))
		_spawn_points.clear()
		var pts_raw: Variant = sp.get("spawn_points", [])
		if pts_raw is Array:
			for p: Variant in (pts_raw as Array):
				var v: Vector3 = _array_to_vec3(p, Vector3(0.0, 0.05, -20.0))
				_spawn_points.append(v)

	if _spawn_points.is_empty():
		_spawn_points = [
			Vector3(-5.5, 0.05, -20.5),
			Vector3(5.5, 0.05, -21.0),
			Vector3(-4.8, 0.05, -26.0),
			Vector3(4.8, 0.05, -26.5),
		]


func _build_children() -> void:
	# 1. 任务状态机
	if _mission == null:
		_mission = ExtractionMissionController.new()
		_mission.name = "ExtractionMissionController"
		add_child(_mission)
		_mission.configure(_config)
		_mission.stage_changed.connect(_on_stage_changed)
		_mission.supply_updated.connect(_on_supply_updated)
		_mission.holdout_progress_changed.connect(_on_holdout_progress_changed)
		_mission.stats_updated.connect(_on_stats_updated)
		_mission.mission_finished.connect(_on_mission_finished)

	# 2. 撤离物资拾取点
	if _pickups.is_empty():
		var supplies_raw: Variant = _config.get("supplies", [])
		if supplies_raw is Array and not (supplies_raw as Array).is_empty():
			for item: Variant in (supplies_raw as Array):
				if item is Dictionary:
					var sd: Dictionary = item as Dictionary
					var sid: String = str(sd.get("id", "car_key"))
					var dname: String = str(sd.get("display_name", sid))
					var icon_t: String = str(sd.get("icon", "📦"))
					var pos: Vector3 = _array_to_vec3(sd.get("position", [0.0, 0.05, -8.0]), Vector3(0.0, 0.05, -8.0))
					var gcol: Color = _array_to_color(sd.get("glow_color", [1.0, 0.84, 0.24]), Color(1.0, 0.84, 0.24))
					var auto_r: float = float(sd.get("auto_pickup_radius", 1.4))
					_add_pickup(sid, dname, pos, gcol, icon_t, auto_r)
		else:
			_add_pickup("car_key", "车钥匙", Vector3(-2.8, 0.05, -8.5), Color(1.0, 0.84, 0.24), "🔑", 1.4)
			_add_pickup("fuel_can", "备用汽油桶", Vector3(3.4, 0.05, -14.2), Color(1.0, 0.44, 0.16), "⛽", 1.4)

	# 3. 撤离车辆信标
	if _beacon == null:
		var evac_pos: Vector3 = Vector3(0.0, 0.05, -24.5)
		var evac_radius: float = 3.2
		var evac_label: String = "桥东市场撤离车"
		var evac_raw: Variant = _config.get("evac_beacon", {})
		if evac_raw is Dictionary:
			var ed: Dictionary = evac_raw as Dictionary
			evac_pos = _array_to_vec3(ed.get("position", [0.0, 0.05, -24.5]), evac_pos)
			evac_radius = float(ed.get("radius", evac_radius))
			evac_label = str(ed.get("label", evac_label))

		_beacon = ExtractionVehicleBeacon.new()
		_beacon.name = "ExtractionVehicleBeacon"
		_beacon.setup(evac_radius, evac_pos, evac_label)
		_beacon.set_player_ref(_player)
		_beacon.beacon_interacted.connect(_on_beacon_activated)
		_beacon.beacon_zone_entered.connect(_on_beacon_activated)
		add_child(_beacon)

	# 4. 战术 HUD（默认隐藏，启动撤离时显示）
	if _hud == null:
		_hud = ExtractionHud.new()
		_hud.name = "ExtractionHud"
		_hud.restart_requested.connect(_on_hud_restart_requested)
		_hud.exit_requested.connect(_on_hud_exit_requested)
		add_child(_hud)


func _add_pickup(sid: String, dname: String, pos: Vector3, gcol: Color, icon_t: String, auto_r: float) -> void:
	var pickup := ExtractionPickup.new()
	pickup.name = "Pickup_%s" % sid
	pickup.setup(sid, dname, pos, gcol, icon_t, auto_r)
	pickup.set_player_ref(_player)
	pickup.collected.connect(_on_pickup_collected)
	add_child(pickup)
	_pickups.append(pickup)


func start_extraction() -> bool:
	if _mission == null:
		return false
	if not _mission.start_mission():
		return false

	_clear_dogs()
	for p: ExtractionPickup in _pickups:
		if is_instance_valid(p):
			p.reset_pickup()
			p.set_player_ref(_player)
	if _beacon != null:
		_beacon.set_player_ref(_player)
		_beacon.set_holdout_progress(0.0)
		_beacon.set_beacon_state("LOCKED")
	if _hud != null:
		_hud.reset_hud()
		_hud.set_hud_active(true)
		_hud.update_stats(_mission.get_summary())

	_spawn_timer = _initial_spawn_delay
	_running = true
	return true


func restart_extraction() -> bool:
	stop_extraction()
	return start_extraction()


func stop_extraction() -> void:
	_running = false
	_clear_dogs()
	if _mission != null:
		_mission.stop_mission()
	if _hud != null:
		_hud.set_hud_active(false)


func _process(delta: float) -> void:
	if not _running or _mission == null:
		return
	if get_tree() != null and get_tree().paused:
		return

	_mission.tick(delta)
	_prune_dead_dogs()

	var stage_name: String = _mission.get_stage_name()
	if stage_name == "VICTORY" or stage_name == "FAILED":
		return

	# 若玩家已进入撤离信标范围且物资齐全，自动启动引擎坚守阶段
	if stage_name == "STAGE_2_CROSS_BRIDGE" and _beacon != null and _player != null and is_instance_valid(_player):
		if _beacon.is_player_inside(_player.global_position):
			_mission.reach_evac_zone()

	# 周期性刷新丧犬
	var max_dogs: int = _max_holdout_dogs if stage_name == "STAGE_3_HOLD_EVAC" else _max_active_dogs
	var interval: float = _holdout_spawn_interval if stage_name == "STAGE_3_HOLD_EVAC" else _spawn_interval
	if _count_alive_dogs() < max_dogs:
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			spawn_zombie_dog()
			_spawn_timer = interval


func spawn_zombie_dog(spawn_pos: Vector3 = Vector3.INF) -> ZombieDogEnemy:
	var dog := ZombieDogEnemy.new()
	dog.name = "ZombieDog_%d" % _hazard_attack_seq
	_hazard_attack_seq += 1
	dog.configure(_dog_stats)
	dog.set_target(_player)

	var target_pos: Vector3 = spawn_pos
	if target_pos == Vector3.INF:
		target_pos = _spawn_points[_spawn_cursor % _spawn_points.size()]
		_spawn_cursor += 1

	add_child(dog)
	dog.global_position = target_pos
	dog.dog_defeated.connect(_on_dog_defeated)
	dog.dog_pounce_telegraphed.connect(_on_dog_pounce_telegraphed)
	dog.dog_pounce_hit.connect(func(dmg: float) -> void: _on_dog_pounce_hit(dmg, dog))
	_active_dogs.append(dog)
	dog_spawned.emit(dog)
	return dog


func notify_zombie_killed(is_headshot: bool = false) -> void:
	if _mission != null:
		_mission.record_kill(false, is_headshot)


func notify_perfect_dodge() -> void:
	if _mission != null:
		_mission.record_perfect_dodge()


func notify_player_died() -> void:
	if _mission != null:
		_mission.fail_mission("PLAYER_DOWN")


func get_mission_controller() -> ExtractionMissionController:
	return _mission


func get_hud() -> ExtractionHud:
	return _hud


func get_active_dogs() -> Array[ZombieDogEnemy]:
	return _active_dogs


func get_pickups() -> Array[ExtractionPickup]:
	return _pickups


func get_evac_beacon() -> ExtractionVehicleBeacon:
	return _beacon


func get_config() -> Dictionary:
	return _config.duplicate(true)


func _on_pickup_collected(supply_id: String, _display_name: String, _pickup: ExtractionPickup) -> void:
	if _mission != null:
		_mission.collect_supply(supply_id)


func _on_beacon_activated(_beacon_node: ExtractionVehicleBeacon) -> void:
	if _mission != null and _mission.get_stage_name() == "STAGE_2_CROSS_BRIDGE":
		_mission.reach_evac_zone()


func _on_stage_changed(stage_name: String) -> void:
	if _hud != null:
		_hud.update_stage(stage_name)
	if _beacon != null:
		match stage_name:
			"STAGE_1_SUPPLY":
				_beacon.set_beacon_state("LOCKED")
			"STAGE_2_CROSS_BRIDGE":
				_beacon.set_beacon_state("READY")
			"STAGE_3_HOLD_EVAC":
				_beacon.set_beacon_state("HOLDING")
			"VICTORY":
				_beacon.set_beacon_state("EXTRACTED")
	mission_stage_changed.emit(stage_name)


func _on_supply_updated(_supply_id: String, collected_map: Dictionary) -> void:
	if _hud != null:
		_hud.update_supplies(collected_map)


func _on_holdout_progress_changed(elapsed: float, duration: float) -> void:
	if _hud != null:
		_hud.update_holdout(elapsed, duration)
	if _beacon != null:
		_beacon.set_holdout_progress(elapsed / maxf(1.0, duration))


func _on_stats_updated(summary: Dictionary) -> void:
	if _hud != null:
		_hud.update_stats(summary)


func _on_mission_finished(victory: bool, rank: String, summary: Dictionary) -> void:
	_running = false
	if _hud != null:
		_hud.show_result(victory, rank, summary)
	if victory:
		extraction_victory.emit(rank, summary)
	else:
		extraction_failed.emit(summary)


func _on_dog_defeated(_dog: ZombieDogEnemy, _world_pos: Vector3, was_headshot: bool) -> void:
	if _mission != null:
		_mission.record_kill(true, was_headshot)


func _on_dog_pounce_telegraphed(_dog: ZombieDogEnemy, _duration: float) -> void:
	if _hud != null:
		_hud.trigger_dog_warning(1.8)


func _on_dog_pounce_hit(damage: float, attacker: ZombieDogEnemy = null) -> void:
	if _arena_root == null or not is_instance_valid(_arena_root):
		return
	var comp: Node = _arena_root.get_node_or_null("CombatComponent")
	if comp == null:
		return
	if comp.has_method("receive_enemy_attack") and attacker != null and is_instance_valid(attacker):
		comp.call("receive_enemy_attack", attacker, damage, attacker.attack_reach + 0.5)
		return
	var hp_node: Variant = comp.get("health")
	if hp_node is HealthPoiseComponent:
		var ev := DamageEvent.new()
		ev.base_damage = damage
		ev.poise_damage = 16.0
		ev.attack_id = _hazard_attack_seq
		ev.source = attacker
		_hazard_attack_seq += 1
		(hp_node as HealthPoiseComponent).apply_damage(ev)


func _on_hud_restart_requested() -> void:
	if _arena_root != null and _arena_root.has_method("restart_combat"):
		_arena_root.call("restart_combat")
	restart_extraction()


func _on_hud_exit_requested() -> void:
	stop_extraction()
	if _arena_root != null and _arena_root.has_method("exit_to_start_menu"):
		_arena_root.call("exit_to_start_menu")


func _count_alive_dogs() -> int:
	var count: int = 0
	for d: ZombieDogEnemy in _active_dogs:
		if is_instance_valid(d) and not d.is_dead():
			count += 1
	return count


func _prune_dead_dogs() -> void:
	var alive: Array[ZombieDogEnemy] = []
	for d: ZombieDogEnemy in _active_dogs:
		if not is_instance_valid(d):
			continue
		if d.is_dead():
			continue
		alive.append(d)
	_active_dogs = alive


func _clear_dogs() -> void:
	for d: ZombieDogEnemy in _active_dogs:
		if is_instance_valid(d):
			d.queue_free()
	_active_dogs.clear()


func _array_to_vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Array and (raw as Array).size() >= 3:
		var arr: Array = raw as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


func _array_to_color(raw: Variant, fallback: Color) -> Color:
	if raw is Array and (raw as Array).size() >= 3:
		var arr: Array = raw as Array
		var a: float = float(arr[3]) if arr.size() >= 4 else 1.0
		return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
	return fallback
