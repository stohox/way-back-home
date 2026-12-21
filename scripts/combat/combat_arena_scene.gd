## 独立战斗模式场景控制器（田六村生存战 · 零探索存档污染）
##
## 架构隔离：
## - 进入时置 GameState.is_combat_session = true，退出时恢复 false，严禁读写 save_slot_1.json
## - 默认 2026 成人形态与黄昏环境；支持 Q 键「2008 时空闪切」即时切换双年代视觉/碰撞/导航并执行防卡墙校验
## - 复用轻量共享特效池（弹道线 + 时空震荡光环），零新增动态 OmniLight 以守住 Intel Iris Xe 60 FPS 预算
class_name CombatArenaScene
extends Node3D

@onready var era_2008: Node3D = $Era2008
@onready var era_2026: Node3D = $Era2026
@onready var shared_props: Node3D = $SharedProps
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var player: CharacterBody3D = $Player

var _env_2008: Environment = null
var _env_2026: Environment = null
var nav_builder: DualEraNavBuilder = null
var combat_component: CombatComponent = null
var combat_director: CombatDirector = null
var combat_hud: CombatHUD = null

var _active_era: String = "2026"
var _vfx_items: Array[Dictionary] = []
var _prev_era_before_combat: String = "2008"


func _ready() -> void:
	_prev_era_before_combat = EraController.current_era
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

	# 3. 挂载战斗 HUD
	combat_hud = CombatHUD.new()
	combat_hud.name = "CombatHUD"
	add_child(combat_hud)
	combat_hud.bind_combat(combat_component, combat_director)
	combat_hud.restart_requested.connect(restart_combat)
	combat_hud.exit_to_menu_requested.connect(exit_to_start_menu)

	# 启用 2026 环境音（若有）
	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", "2026")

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
	if is_inside_tree() and combat_director != null:
		combat_director.start_encounter()


func restart_combat() -> void:
	get_tree().paused = false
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
		combat_director.start_encounter()
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func exit_to_start_menu() -> void:
	get_tree().paused = false
	if combat_director != null:
		combat_director.stop_encounter()
	if combat_component != null:
		combat_component.teardown()
	GameState.is_combat_session = false
	get_tree().change_scene_to_file("res://scenes/ui/start_menu.tscn")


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
		world_env.environment = _env_2008 if is_08 else _env_2026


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
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.86
	tm.outer_radius = 1.0
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.84, 0.38, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.78, 0.28)
	mat.emission_energy_multiplier = 3.2
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = origin
	_vfx_items.append({"node": ring, "ttl": 0.32, "max_ttl": 0.32, "radius": radius, "kind": "ring"})
