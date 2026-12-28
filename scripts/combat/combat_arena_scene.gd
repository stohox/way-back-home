## 独立战斗模式场景控制器（田六村生存战 · 零探索存档污染）
##
## 架构隔离：
## - 进入时置 GameState.is_combat_session = true，退出时恢复 false，严禁读写 save_slot_1.json
## - 默认 2026 成人形态与黄昏环境；支持 Q 键「2008 时空闪切」即时切换双年代视觉/碰撞/导航并执行防卡墙校验
## - 复用轻量共享特效池（弹道线 + 时空震荡光环），零新增动态 OmniLight 以守住 Intel Iris Xe 60 FPS 预算
class_name CombatArenaScene
extends Node3D

## 启动路由（非持久化内存参数，零改动 Autoload / 存档）：
## - "extraction"：主菜单「生化危机 · 撤离突围」入口
## - "boss"：大地图靠近「屠夫 · 铁牛」区域触发的独立 Boss 决战
## - ""：默认波次模式（兼容既有 GUT 回归测试）
static var pending_launch_mode: String = ""
static var return_scene_path: String = ""

@onready var era_2008: Node3D = $Era2008
@onready var era_2026: Node3D = $Era2026
@onready var shared_props: Node3D = $SharedProps
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var player: CharacterBody3D = $Player

var _env_2008: Environment = null
var _env_2026: Environment = null
var _env_2026_boss: Environment = null
var _boss_atmosphere_active: bool = false
var _boss_atmosphere_phase: int = 1
var nav_builder: DualEraNavBuilder = null
var combat_component: CombatComponent = null
var combat_director: CombatDirector = null
var combat_hud: CombatHUD = null
var extraction_plugin: ExtractionModePlugin = null
var _active_launch_mode: String = ""
var _return_scene_path: String = ""

var _active_era: String = "2026"
var _vfx_items: Array[Dictionary] = []
var _blood_waves: Array[Dictionary] = []
var _slaughter_pillars: Array[Dictionary] = []
var _firebombs: Array[Dictionary] = []
var _flame_zones: Array[Dictionary] = []
var _explosive_barrels: Array[ExplosiveBarrel] = []
var _hazard_attack_seq: int = 80000
var _prev_era_before_combat: String = "2008"

const ExplosiveBarrelScript := preload("res://scripts/combat/explosive_barrel.gd")


func _ready() -> void:
	_prev_era_before_combat = EraController.current_era
	_active_launch_mode = pending_launch_mode
	_return_scene_path = return_scene_path
	pending_launch_mode = ""
	return_scene_path = ""
	GameState.is_combat_session = true
	EraController.is_transitioning = false
	NarrationSystem.is_playing = false

	_env_2008 = load("res://assets/era_2008_environment.tres")
	_env_2026 = load("res://assets/era_2026_environment.tres")

	# 默认进入 2026 成人战斗形态（不触发 EraController 慢黑屏与探索存档）
	EraController.current_era = "2026"
	_apply_arena_era("2026")
	if player != null and player.has_method("_apply_era_profile"):
		player.call("_apply_era_profile", "2026", true)

	# 挂载暂停菜单（支持 ESC 暂停/返回主菜单）
	if get_node_or_null("PauseMenu") == null:
		var pm := load("res://scenes/ui/pause_menu.tscn") as PackedScene
		if pm != null:
			add_child(pm.instantiate())
	if get_node_or_null("MobileControls") == null:
		var mc_packed := load("res://scenes/ui/mobile_controls.tscn") as PackedScene
		if mc_packed != null:
			var mc := mc_packed.instantiate()
			add_child(mc)
			if mc.has_method("set_combat_mode"):
				mc.call("set_combat_mode", true)

	# 1. 构建双年代运行时 NavMesh（实验 A 验证方案：~44ms 总耗时，零精度警告）
	nav_builder = DualEraNavBuilder.new()
	nav_builder.name = "DualEraNavBuilder"
	add_child(nav_builder)
	nav_builder.build_for_scene(self)

	# 2. 构建战斗核心组件与导演
	combat_component = CombatComponent.new()
	combat_component.name = "CombatComponent"
	add_child(combat_component)

	combat_director = CombatDirector.new()
	combat_director.name = "CombatDirector"
	add_child(combat_director)

	combat_component.setup(player, combat_director)
	combat_director.setup(self, player, combat_component)

	combat_component.chrono_phase_changed.connect(_on_chrono_phase_changed)
	combat_component.shot_fired_visual.connect(_spawn_tracer_vfx)
	combat_component.shockwave_visual.connect(_spawn_shockwave_vfx)
	combat_component.slash_arc_visual.connect(_spawn_player_slash_arc)
	combat_component.deflect_spark_visual.connect(_spawn_deflect_sparks)
	combat_component.firebomb_thrown.connect(_spawn_firebomb_projectile)
	if combat_director.boss_enemy != null:
		combat_director.boss_enemy.boss_slam_visual.connect(_spawn_colored_shockwave_vfx)
		combat_director.boss_enemy.boss_slash_visual.connect(_spawn_boss_slash_arc)
		combat_director.boss_enemy.boss_blood_wave_requested.connect(_spawn_boss_blood_wave)
		combat_director.boss_enemy.boss_pillars_requested.connect(_spawn_boss_slaughter_pillars)
		combat_director.boss_enemy.boss_phase_shifted.connect(func(p: int): _set_boss_atmosphere(true, p))
	combat_director.boss_spawned.connect(func(_b: EliteBossEnemy): _set_boss_atmosphere(true, 1))
	combat_director.boss_defeated.connect(func(_k: int): _set_boss_atmosphere(false, 1))

	# 3. 挂载战斗 HUD 与战术可引爆工业油桶
	_spawn_explosive_barrels()
	if FeatureFlags.is_enabled("extraction_combat_mode"):
		extraction_plugin = ExtractionModePlugin.new()
		extraction_plugin.name = "ExtractionModePlugin"
		add_child(extraction_plugin)
		extraction_plugin.setup(self, player)
		combat_component.hit_confirmed.connect(func(zone: DamageEvent.HitZone, _dmg: float, _bp: bool, _cr: bool, killed: bool, _fin: bool) -> void:
			if killed and is_instance_valid(extraction_plugin) and _active_launch_mode == "extraction":
				extraction_plugin.notify_zombie_killed(zone == DamageEvent.HitZone.HEAD)
		)
		combat_component.player_died.connect(func() -> void:
			if is_instance_valid(extraction_plugin) and _active_launch_mode == "extraction":
				extraction_plugin.notify_player_died()
		)
		extraction_plugin.extraction_victory.connect(func(_rank: String, _summary: Dictionary) -> void:
			if combat_director != null:
				combat_director.stop_encounter()
		)
		extraction_plugin.extraction_failed.connect(func(_summary: Dictionary) -> void:
			if combat_director != null:
				combat_director.stop_encounter()
		)
		var ex_hud := extraction_plugin.get_hud()
		if ex_hud != null:
			ex_hud.restart_requested.connect(restart_combat)
			ex_hud.exit_requested.connect(exit_to_start_menu)
	combat_hud = CombatHUD.new()
	combat_hud.name = "CombatHUD"
	add_child(combat_hud)
	combat_hud.bind_combat(combat_component, combat_director)
	combat_hud.restart_requested.connect(restart_combat)
	combat_hud.restart_boss_checkpoint_requested.connect(restart_from_boss_checkpoint)
	combat_hud.exit_to_menu_requested.connect(exit_to_start_menu)

	# 启用 2026 环境音并预留独立战斗 BGM 槽位（bgm_combat.ogg/.wav）
	if AudioBus != null:
		if AudioBus.has_method("ensure_era_audio"):
			AudioBus.call("ensure_era_audio", "2026")
		if AudioBus.has_method("ensure_bgm_slot"):
			AudioBus.call("ensure_bgm_slot", "combat")

	# 等待 2 个物理帧让 NavMesh 与碰撞体完全同步后再启动首波尸潮
	_start_encounter_deferred()


func _exit_tree() -> void:
	if combat_director != null and is_instance_valid(combat_director):
		combat_director.stop_encounter()
	if combat_component != null and is_instance_valid(combat_component):
		combat_component.teardown()
	GameState.is_combat_session = false
	EraController.current_era = _prev_era_before_combat
	EraController.is_transitioning = false


func _start_encounter_deferred() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree() or combat_director == null:
		return
	if _active_launch_mode == "boss":
		combat_director.suppress_auto_boss = false
		combat_director.start_from_boss_checkpoint(false)
	elif _active_launch_mode == "extraction" and extraction_plugin != null:
		combat_director.suppress_auto_boss = true
		combat_director.start_encounter()
		extraction_plugin.start_extraction()
	else:
		combat_director.suppress_auto_boss = false
		combat_director.start_encounter()


func _unhandled_input(event: InputEvent) -> void:
	# 开发构建下支持 F5 一键直达精英 Boss 检查点，便于快速试打调手感
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_F5:
			restart_from_boss_checkpoint()
			get_viewport().set_input_as_handled()


func restart_combat() -> void:
	get_tree().paused = false
	_clear_dynamic_hazards()
	_reset_explosive_barrels()
	_set_boss_atmosphere(false, 1)
	_apply_arena_era("2026")
	if player != null:
		player.global_position = Vector3(0.0, 0.02, 4.0)
		player.rotation = Vector3.ZERO
		player.velocity = Vector3.ZERO
		player.input_locked = false
		if player.has_method("_apply_era_profile"):
			player.call("_apply_era_profile", "2026", true)
	if combat_component != null:
		combat_component.reset_combat_state()
	if combat_hud != null:
		combat_hud.reset_ui()
	if combat_director != null:
		if _active_launch_mode == "boss":
			combat_director.suppress_auto_boss = false
			combat_director.start_from_boss_checkpoint(false)
		elif _active_launch_mode == "extraction" and extraction_plugin != null:
			combat_director.suppress_auto_boss = true
			combat_director.start_encounter()
			extraction_plugin.restart_extraction()
		else:
			combat_director.suppress_auto_boss = false
			combat_director.start_encounter()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 从 Boss 检查点直接重战精英头目（满血 + 标准弹药补给，零存档污染）
func restart_from_boss_checkpoint(skip_intro: bool = false) -> void:
	get_tree().paused = false
	_clear_dynamic_hazards()
	_reset_explosive_barrels()
	_apply_arena_era("2026")
	if player != null:
		player.global_position = Vector3(0.0, 0.02, 4.0)
		player.rotation = Vector3.ZERO
		player.velocity = Vector3.ZERO
		player.input_locked = false
		if player.has_method("_apply_era_profile"):
			player.call("_apply_era_profile", "2026", true)
	if combat_component != null:
		combat_component.reset_combat_state()
	if combat_hud != null:
		combat_hud.reset_ui()
	if combat_director != null:
		combat_director.start_from_boss_checkpoint(skip_intro)
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func exit_to_start_menu() -> void:
	get_tree().paused = false
	if extraction_plugin != null and is_instance_valid(extraction_plugin):
		extraction_plugin.stop_extraction()
	if combat_director != null:
		combat_director.stop_encounter()
	if combat_component != null:
		combat_component.teardown()
	GameState.is_combat_session = false
	var target_scene: String = _return_scene_path if not _return_scene_path.is_empty() else "res://scenes/ui/start_menu.tscn"
	if SceneManager != null and SceneManager.has_method("load_scene_file_async") and DisplayServer.get_name() != "headless":
		var dest_label := "正在返回 · 开始菜单" if target_scene.ends_with("start_menu.tscn") else "正在返回 · 张塝镇"
		SceneManager.load_scene_file_async(target_scene, dest_label, EraController.current_era)
	else:
		get_tree().change_scene_to_file(target_scene)


## 响应「Q · 2008 时空闪切」：即时切换双年代场景/碰撞/导航并等待 2 个物理帧后防卡墙校正
func _on_chrono_phase_changed(active_2008: bool) -> void:
	var target_era := "2008" if active_2008 else "2026"
	_apply_arena_era(target_era)
	_post_era_switch_safety(target_era)


func _post_era_switch_safety(target_era: String) -> void:
	# 严格等待 2 个物理帧同步静态碰撞体，避免读到旧年代过期物理状态
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	_ensure_player_not_stuck()
	if combat_director != null:
		combat_director.on_era_switched(target_era)


func _set_boss_atmosphere(active: bool, boss_phase: int) -> void:
	_boss_atmosphere_active = active
	_boss_atmosphere_phase = boss_phase
	if _env_2026 != null and active:
		if _env_2026_boss == null:
			_env_2026_boss = _env_2026.duplicate() as Environment
		_env_2026_boss.ambient_light_energy = 0.58 if boss_phase >= 2 else 0.70
		_env_2026_boss.fog_enabled = true
		_env_2026_boss.fog_density = 0.022 if boss_phase >= 2 else 0.016
		_env_2026_boss.fog_light_color = Color(0.24, 0.09, 0.09) if boss_phase >= 2 else Color(0.18, 0.13, 0.16)
	var sun26 := era_2026.get_node_or_null("Sun2026") as DirectionalLight3D if era_2026 != null else null
	if sun26 != null:
		sun26.light_energy = (0.72 if boss_phase >= 2 else 0.84) if active else 1.05
	if world_env != null and _active_era == "2026":
		world_env.environment = _env_2026_boss if (active and _env_2026_boss != null) else _env_2026


func _apply_arena_era(era: String) -> void:
	_active_era = era
	var is_08 := (era == "2008")
	if era_2008 != null:
		era_2008.visible = is_08
		_set_era_static_collisions(era_2008, is_08)
	if era_2026 != null:
		era_2026.visible = not is_08
		_set_era_static_collisions(era_2026, not is_08)
	if world_env != null:
		if is_08:
			world_env.environment = _env_2008
		else:
			world_env.environment = _env_2026_boss if (_boss_atmosphere_active and _env_2026_boss != null) else _env_2026


func _set_era_static_collisions(root_node: Node, enabled: bool) -> void:
	for child in root_node.get_children():
		if child is StaticBody3D:
			for sub in child.get_children():
				if sub is CollisionShape3D:
					(sub as CollisionShape3D).disabled = not enabled
		_set_era_static_collisions(child, enabled)


func _ensure_player_not_stuck() -> void:
	if player == null or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.26
	cap.height = 1.62
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = CombatLayers.WORLD
	q.exclude = [player.get_rid()]
	var offset := Vector3(0.0, 0.87, 0.0)
	q.transform = Transform3D.IDENTITY.translated(player.global_position + offset)
	if space.intersect_shape(q, 16).is_empty():
		return
	for dist in [0.7, 1.4, 2.4, 3.6]:
		for k in range(8):
			var a := float(k) * PI * 0.25
			var cand := player.global_position + Vector3(cos(a) * dist, 0.0, sin(a) * dist)
			q.transform = Transform3D.IDENTITY.translated(cand + offset)
			if space.intersect_shape(q, 16).is_empty():
				player.global_position = cand
				return
	player.global_position = Vector3(0.0, 0.02, 4.0)


func _process(delta: float) -> void:
	for i in range(_vfx_items.size() - 1, -1, -1):
		var item: Dictionary = _vfx_items[i]
		item["ttl"] = float(item["ttl"]) - delta
		var node: Node3D = item["node"]
		if not is_instance_valid(node) or float(item["ttl"]) <= 0.0:
			if is_instance_valid(node):
				node.queue_free()
			_vfx_items.remove_at(i)
		elif item.get("kind") == "ring":
			var prog := 1.0 - float(item["ttl"]) / float(item["max_ttl"])
			var s := lerpf(0.35, float(item["radius"]), prog)
			node.scale = Vector3(s, 1.0, s)
		elif item.get("kind") == "slash":
			var prog := 1.0 - float(item["ttl"]) / float(item["max_ttl"])
			var s_mul := lerpf(0.85, 1.35, prog)
			var base_s: Vector3 = item.get("base_scale", Vector3.ONE)
			node.scale = base_s * s_mul
			node.position += (item.get("drift", Vector3.ZERO) as Vector3) * delta

	var enemy_dt := delta * (combat_director.get_enemy_time_scale() if combat_director != null else 1.0)
	_tick_boss_blood_waves(enemy_dt)
	_tick_boss_slaughter_pillars(enemy_dt)
	_tick_firebombs(delta)
	_tick_flame_zones(delta)


func _clear_dynamic_hazards() -> void:
	for arr in [_blood_waves, _slaughter_pillars, _firebombs, _flame_zones]:
		for item in arr:
			var n: Node = item.get("node")
			if is_instance_valid(n):
				n.queue_free()
		arr.clear()


func _spawn_player_slash_arc(origin: Vector3, forward: Vector3, combo_idx: int, is_heavy: bool, is_fury: bool) -> void:
	var arc := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.62
	tm.outer_radius = 1.0
	tm.rings = 18
	tm.ring_segments = 6
	arc.mesh = tm
	var col := Color(1.0, 0.86, 0.25) if is_fury else (Color(1.0, 0.36, 0.14) if is_heavy else Color(0.82, 0.94, 1.0))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.85)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 4.6 if (is_heavy or is_fury) else 3.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arc.material_override = mat
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arc)
	arc.global_position = origin
	arc.look_at(origin + forward, Vector3.UP)
	var base_s := Vector3(1.45, 0.12, 1.35) if (is_heavy or is_fury) else Vector3(1.15, 0.10, 1.05)
	if is_heavy or combo_idx == 2:
		arc.rotate_object_local(Vector3.FORWARD, deg_to_rad(86.0))
	elif combo_idx == 0:
		arc.rotate_object_local(Vector3.FORWARD, deg_to_rad(-28.0))
	else:
		arc.rotate_object_local(Vector3.FORWARD, deg_to_rad(28.0))
	arc.scale = base_s
	_vfx_items.append({"node": arc, "ttl": 0.16, "max_ttl": 0.16, "kind": "slash", "base_scale": base_s, "drift": forward * (6.5 if is_fury else 2.2)})


func _spawn_boss_slash_arc(origin: Vector3, forward: Vector3, is_vertical: bool, is_phase2: bool) -> void:
	var arc := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.68
	tm.outer_radius = 1.0
	tm.rings = 20
	tm.ring_segments = 6
	arc.mesh = tm
	var col := Color(1.0, 0.18, 0.08) if is_phase2 else Color(0.95, 0.24, 0.14)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.88)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 4.8 if is_phase2 else 3.4
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arc.material_override = mat
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arc)
	arc.global_position = origin
	arc.look_at(origin + forward, Vector3.UP)
	if is_vertical:
		arc.rotate_object_local(Vector3.FORWARD, deg_to_rad(88.0))
	else:
		arc.rotate_object_local(Vector3.FORWARD, deg_to_rad(-16.0))
	var base_s := Vector3(2.35, 0.16, 2.0)
	arc.scale = base_s
	_vfx_items.append({"node": arc, "ttl": 0.22, "max_ttl": 0.22, "kind": "slash", "base_scale": base_s, "drift": forward * 3.5})


func _spawn_deflect_sparks(world_pos: Vector3, is_perfect: bool) -> void:
	var col := Color(1.0, 0.90, 0.30) if is_perfect else Color(0.88, 0.90, 0.98)
	_spawn_colored_shockwave_vfx(world_pos, 2.6 if is_perfect else 1.25, col)
	var count := 6 if is_perfect else 3
	for k in range(count):
		var sp := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.035, 0.035, 0.42 if is_perfect else 0.24)
		sp.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 6.0 if is_perfect else 3.5
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sp.material_override = mat
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sp)
		sp.global_position = world_pos
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(-0.3, 1.0), randf_range(-1.0, 1.0)).normalized()
		sp.look_at(world_pos + dir, Vector3.UP)
		_vfx_items.append({"node": sp, "ttl": 0.18, "max_ttl": 0.18, "kind": "slash", "base_scale": Vector3.ONE, "drift": dir * 7.5})


func _spawn_boss_blood_wave(boss: EliteBossEnemy, origin: Vector3, direction: Vector3, damage: float, speed: float) -> void:
	var wave := Node3D.new()
	wave.name = "BossBloodWave"
	var blade := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.65
	tm.outer_radius = 1.0
	tm.rings = 18
	tm.ring_segments = 6
	blade.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.16, 0.08, 0.92)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.20, 0.08)
	mat.emission_energy_multiplier = 5.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blade.material_override = mat
	blade.scale = Vector3(1.35, 0.14, 1.20)
	blade.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wave.add_child(blade)
	add_child(wave)
	wave.global_position = origin
	wave.look_at(origin + direction, Vector3.UP)
	_blood_waves.append({
		"node": wave,
		"boss": boss,
		"dir": direction.normalized(),
		"speed": speed,
		"damage": damage,
		"traveled": 0.0,
		"max_dist": 18.0,
		"hit": false,
	})


func _tick_boss_blood_waves(dt: float) -> void:
	for i in range(_blood_waves.size() - 1, -1, -1):
		var w: Dictionary = _blood_waves[i]
		var n: Node3D = w["node"]
		if not is_instance_valid(n):
			_blood_waves.remove_at(i)
			continue
		var step_dist: float = float(w["speed"]) * dt
		n.global_position += (w["dir"] as Vector3) * step_dist
		w["traveled"] = float(w["traveled"]) + step_dist

		if not bool(w["hit"]) and player != null and combat_component != null:
			var diff := player.global_position + Vector3(0.0, 0.9, 0.0) - n.global_position
			if Vector2(diff.x, diff.z).length() <= 1.48 and absf(diff.y) <= 1.65:
				w["hit"] = true
				# 血刃气斩可被玩家消防斧完美弹刀挡开（is_unblockable = false）！
				combat_component.receive_boss_attack(w["boss"], float(w["damage"]), w["dir"], 7.2, 0.50, false)
				n.queue_free()
				_blood_waves.remove_at(i)
				continue

		if float(w["traveled"]) >= float(w["max_dist"]):
			n.queue_free()
			_blood_waves.remove_at(i)


func _spawn_boss_slaughter_pillars(boss: EliteBossEnemy, centers: Array[Vector3], delay: float, radius: float, damage: float) -> void:
	for pt in centers:
		var root_n := Node3D.new()
		root_n.name = "SlaughterPillar"
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = radius - 0.25
		tm.outer_radius = radius
		ring.mesh = tm
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(1.0, 0.20, 0.08, 0.85)
		rmat.emission_enabled = true
		rmat.emission = Color(1.0, 0.22, 0.08)
		rmat.emission_energy_multiplier = 4.2
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = rmat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(ring)
		add_child(root_n)
		root_n.global_position = pt + Vector3(0.0, 0.08, 0.0)
		_slaughter_pillars.append({
			"node": root_n,
			"boss": boss,
			"center": pt,
			"radius": radius,
			"damage": damage,
			"timer": delay,
			"erupted": false,
		})


func _tick_boss_slaughter_pillars(dt: float) -> void:
	for i in range(_slaughter_pillars.size() - 1, -1, -1):
		var p: Dictionary = _slaughter_pillars[i]
		var n: Node3D = p["node"]
		if not is_instance_valid(n):
			_slaughter_pillars.remove_at(i)
			continue
		p["timer"] = float(p["timer"]) - dt
		if not bool(p["erupted"]):
			var pulse := 0.92 + 0.12 * sin(float(p["timer"]) * 26.0)
			n.scale = Vector3(pulse, 1.0, pulse)
			if float(p["timer"]) <= 0.0:
				p["erupted"] = true
				p["timer"] = 0.45
				n.scale = Vector3.ONE
				# 冲天血柱网格
				var col_m := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = float(p["radius"]) * 0.65
				cm.bottom_radius = float(p["radius"]) * 0.95
				cm.height = 6.5
				col_m.mesh = cm
				var cmat := StandardMaterial3D.new()
				cmat.albedo_color = Color(1.0, 0.14, 0.08, 0.85)
				cmat.emission_enabled = true
				cmat.emission = Color(1.0, 0.24, 0.08)
				cmat.emission_energy_multiplier = 5.5
				cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				col_m.material_override = cmat
				col_m.position = Vector3(0.0, 3.25, 0.0)
				col_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n.add_child(col_m)
				CombatSfxSynth.play("boss_slam", -2.5, 1.15)
				if player != null and combat_component != null:
					var diff := player.global_position - (p["center"] as Vector3)
					diff.y = 0.0
					if diff.length() <= float(p["radius"]):
						var push := diff.normalized() if diff.length() > 0.05 else Vector3.BACK
						combat_component.receive_boss_attack(p["boss"], float(p["damage"]), push, 9.0, 0.72, true)
		else:
			if float(p["timer"]) <= 0.0:
				n.queue_free()
				_slaughter_pillars.remove_at(i)


func _spawn_firebomb_projectile(origin: Vector3, vel: Vector3, skill_cfg: SkillConfig) -> void:
	var bottle := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.08
	cm.height = 0.26
	bottle.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.14)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.08)
	mat.emission_energy_multiplier = 4.5
	bottle.material_override = mat
	bottle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bottle)
	bottle.global_position = origin
	_firebombs.append({
		"node": bottle,
		"vel": vel,
		"cfg": skill_cfg,
		"ttl": 2.4,
	})


func _tick_firebombs(dt: float) -> void:
	for i in range(_firebombs.size() - 1, -1, -1):
		var fb: Dictionary = _firebombs[i]
		var n: Node3D = fb["node"]
		if not is_instance_valid(n):
			_firebombs.remove_at(i)
			continue
		var vel: Vector3 = fb["vel"]
		vel.y -= 13.5 * dt
		fb["vel"] = vel
		n.global_position += vel * dt
		n.rotate_x(dt * 9.0)
		fb["ttl"] = float(fb["ttl"]) - dt

		var hit_enemy := false
		if combat_director != null:
			for target in combat_director.get_hostile_targets():
				if is_instance_valid(target) and target.is_active():
					if n.global_position.distance_to(target.global_position + Vector3(0.0, 1.0, 0.0)) <= 1.05:
						hit_enemy = true
						break

		if hit_enemy or n.global_position.y <= 0.12 or float(fb["ttl"]) <= 0.0:
			var impact_pt := Vector3(n.global_position.x, 0.06, n.global_position.z)
			_detonate_firebomb(impact_pt, fb["cfg"])
			n.queue_free()
			_firebombs.remove_at(i)


func _detonate_firebomb(center: Vector3, cfg: SkillConfig) -> void:
	CombatSfxSynth.play("firebomb_boom", -2.0, randf_range(0.94, 1.06))
	_spawn_colored_shockwave_vfx(center + Vector3(0.0, 0.25, 0.0), cfg.radius, Color(1.0, 0.44, 0.10))
	if combat_component != null:
		combat_component.add_trauma(0.38)
	_apply_fire_damage_in_radius(center, cfg.radius, cfg.damage, cfg.poise_damage)

	# 生成持续 4.5s 的灼烧火焰区（轻量双环 + 火焰锥，无动态光源）
	var zone := Node3D.new()
	zone.name = "FirebombFlameZone"
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = cfg.radius * 0.72
	tm.outer_radius = cfg.radius
	ring.mesh = tm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.42, 0.08, 0.76)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.36, 0.05)
	fmat.emission_energy_multiplier = 3.8
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = fmat
	ring.scale = Vector3(1.0, 0.25, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	zone.add_child(ring)

	for k in range(5):
		var flame := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.28
		cm.height = 0.95
		flame.mesh = cm
		flame.material_override = fmat
		var ang := float(k) * TAU / 5.0
		var rad := cfg.radius * 0.48 if k > 0 else 0.0
		flame.position = Vector3(cos(ang) * rad, 0.48, sin(ang) * rad)
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		zone.add_child(flame)

	add_child(zone)
	zone.global_position = center
	_flame_zones.append({
		"node": zone,
		"center": center,
		"radius": cfg.radius,
		"ttl": cfg.duration,
		"tick_timer": 0.45,
	})


func _tick_flame_zones(dt: float) -> void:
	for i in range(_flame_zones.size() - 1, -1, -1):
		var z: Dictionary = _flame_zones[i]
		var n: Node3D = z["node"]
		if not is_instance_valid(n):
			_flame_zones.remove_at(i)
			continue
		z["ttl"] = float(z["ttl"]) - dt
		z["tick_timer"] = float(z["tick_timer"]) - dt
		n.rotate_y(dt * 1.8)
		if float(z["tick_timer"]) <= 0.0:
			z["tick_timer"] = 0.45
			_apply_fire_damage_in_radius(z["center"], float(z["radius"]), 8.5, 10.0)
		if float(z["ttl"]) <= 0.0:
			n.queue_free()
			_flame_zones.remove_at(i)


func _apply_fire_damage_in_radius(center: Vector3, radius: float, dmg: float, poise: float) -> void:
	if combat_director == null:
		return
	_hazard_attack_seq += 1
	var aid := _hazard_attack_seq
	for target in combat_director.get_hostile_targets():
		if not is_instance_valid(target) or not target.is_active():
			continue
		var diff: Vector3 = target.global_position - center
		diff.y = 0.0
		if diff.length() <= radius:
			var ev := DamageEvent.new()
			ev.base_damage = dmg
			ev.poise_damage = poise
			ev.hit_position = target.global_position + Vector3(0.0, 0.8, 0.0)
			ev.attack_id = aid
			ev.source = player
			var res: Dictionary = target.call("apply_damage", ev)
			if res.get("applied", false) and combat_component != null:
				combat_component.add_fury(3.0)
				combat_component.hit_confirmed.emit(DamageEvent.HitZone.TORSO, float(res.get("final_damage", 0.0)), bool(res.get("broke_poise", false)), false, bool(res.get("killed", false)), false)


func _spawn_tracer_vfx(origin: Vector3, hit_pos: Vector3, hit_enemy: bool) -> void:
	var diff := hit_pos - origin
	var dist := diff.length()
	if dist < 0.15:
		return
	var mesh_n := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.014, 0.014, minf(dist, 36.0))
	mesh_n.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.35) if hit_enemy else Color(0.95, 0.92, 0.78)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 3.5
	mesh_n.material_override = mat
	mesh_n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_n)
	mesh_n.global_position = origin + diff.normalized() * (minf(dist, 36.0) * 0.5)
	mesh_n.look_at(hit_pos, Vector3.UP)
	_vfx_items.append({"node": mesh_n, "ttl": 0.055, "max_ttl": 0.055, "kind": "tracer"})


func _spawn_shockwave_vfx(origin: Vector3, radius: float) -> void:
	_spawn_colored_shockwave_vfx(origin, radius, Color(1.0, 0.84, 0.38, 0.85))


func _spawn_colored_shockwave_vfx(origin: Vector3, radius: float, ring_color: Color) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(ring_color.r, ring_color.g, ring_color.b, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(ring_color.r, ring_color.g, ring_color.b)
	mat.emission_energy_multiplier = 3.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = origin
	_vfx_items.append({"node": ring, "ttl": 0.34, "max_ttl": 0.34, "radius": radius, "kind": "ring"})


func _spawn_explosive_barrels() -> void:
	var barrel_coords := [
		Vector3(-4.2, 0.02, -3.5),
		Vector3(4.6, 0.02, -6.8),
		Vector3(-5.0, 0.02, -13.5),
		Vector3(4.2, 0.02, -16.8),
		Vector3(0.4, 0.02, -10.5),
	]
	for i in range(barrel_coords.size()):
		var b := ExplosiveBarrelScript.new() as ExplosiveBarrel
		b.name = "ExplosiveBarrel_%d" % i
		b.position = barrel_coords[i]
		b.detonated.connect(_on_explosive_barrel_detonated)
		add_child(b)
		_explosive_barrels.append(b)


func _reset_explosive_barrels() -> void:
	for b in _explosive_barrels:
		if is_instance_valid(b):
			b.reset_barrel()


func _on_explosive_barrel_detonated(barrel_pos: Vector3, radius: float, damage: float, poise_damage: float) -> void:
	CombatSfxSynth.play("firebomb_boom", -1.0, randf_range(0.84, 0.96))
	_spawn_colored_shockwave_vfx(barrel_pos + Vector3(0.0, 0.45, 0.0), radius, Color(1.0, 0.46, 0.12))
	_spawn_colored_shockwave_vfx(barrel_pos + Vector3(0.0, 0.90, 0.0), radius * 0.65, Color(1.0, 0.85, 0.28))
	if combat_component != null:
		combat_component.add_trauma(0.55)
	_apply_fire_damage_in_radius(barrel_pos, radius, damage, poise_damage)

	# 连锁引爆邻近油桶（保持真实战场联动感）
	for other in _explosive_barrels:
		if is_instance_valid(other) and other.is_active():
			if other.global_position.distance_to(barrel_pos) <= radius * 0.85:
				var chain_ev := DamageEvent.new()
				chain_ev.base_damage = 50.0
				chain_ev.attack_id = _hazard_attack_seq + 1
				other.apply_damage(chain_ev)

	# 残留 3.5 秒火海区
	var cfg := SkillConfig.new()
	cfg.radius = radius * 0.72
	cfg.duration = 3.5
	cfg.damage = 0.0
	cfg.poise_damage = 0.0
	var zone := Node3D.new()
	zone.name = "BarrelFlameZone"
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = cfg.radius * 0.72
	tm.outer_radius = cfg.radius
	ring.mesh = tm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.42, 0.08, 0.76)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.36, 0.05)
	fmat.emission_energy_multiplier = 3.8
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = fmat
	ring.scale = Vector3(1.0, 0.25, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	zone.add_child(ring)
	add_child(zone)
	zone.global_position = Vector3(barrel_pos.x, 0.06, barrel_pos.z)
	_flame_zones.append({
		"node": zone,
		"center": barrel_pos,
		"radius": cfg.radius,
		"ttl": cfg.duration,
		"tick_timer": 0.45,
	})
