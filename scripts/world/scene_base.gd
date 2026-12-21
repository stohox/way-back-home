## 场景抽象基类（所有 3 个地点共用）
##
## 负责 Era2008 / Era2026 / SharedProps 切换、碰撞同步、自动挂载 PauseMenu/DebugKeys、
## 首访开场旁白、结局补检与后处理滤镜同步。
extends Node3D

@onready var era_2008: Node3D = $Era2008
@onready var era_2026: Node3D = $Era2026
@onready var shared_props: Node3D = $SharedProps
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: Node = $HUD

var _env_2008: Environment = null
var _env_2026: Environment = null

@export var scene_id: String = ""


func _ready() -> void:
	if not scene_id.is_empty():
		SceneManager.current_scene_id = scene_id

	_env_2008 = load("res://assets/era_2008_environment.tres")
	_env_2026 = load("res://assets/era_2026_environment.tres")

	# 确保 TransitionOverlay 处于高渲染层级（不遮挡后处理、覆盖 HUD）
	_ensure_transition_layer()

	# 自动挂载 PauseMenu 与 DebugKeys（三个地点自动继承，无需改各场景 .tscn）
	_mount_shared_ui()

	# 为 3P 镜头补充轻量屋檐/大树主干相机阻挡体（仅物理层 4，不影响人物通行）
	_build_camera_blockers()

	# 若存在跨场景命名出生点，则在角色就绪后应用位置
	_apply_pending_spawn_point()

	# 初始化年代可见性、碰撞与天空
	toggle_era(EraController.current_era)

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)

	if hud != null:
		NarrationSystem.register_hud(hud)
		if hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", scene_id, EraController.current_era)

	# 同步复古后处理滤镜开关
	_sync_post_process_visibility()
	GameState.settings_changed.connect(_sync_post_process_visibility)

	# 监听时点切换信号
	EraController.era_changed.connect(_on_era_changed)

	# 启动对应年代的环境音与轻柔钢琴背景音
	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", EraController.current_era)

	# 通知 GameState 进入场景（自动存档 + 回到田六村时补检结局条件！）
	GameState.on_scene_entered(scene_id)

	# 首次进入田六村播放开场旁白 intro_tianliu_2008
	if scene_id == "tianliu_village" and not GameState.intro_played and EraController.current_era == "2008":
		GameState.intro_played = true
		GameState.save_game()
		_play_intro_deferred()


func _ensure_transition_layer() -> void:
	if transition_overlay == null:
		return
	if transition_overlay.get_parent() == self:
		var layer := CanvasLayer.new()
		layer.name = "TransitionLayer"
		layer.layer = 30
		add_child(layer)
		remove_child(transition_overlay)
		layer.add_child(transition_overlay)


func _mount_shared_ui() -> void:
	if get_node_or_null("PauseMenu") == null:
		var pm_packed := load("res://scenes/ui/pause_menu.tscn") as PackedScene
		if pm_packed != null:
			add_child(pm_packed.instantiate())
	if get_node_or_null("DebugKeys") == null:
		var dk_packed := load("res://scenes/ui/debug_keys.tscn") as PackedScene
		if dk_packed != null:
			add_child(dk_packed.instantiate())
	if get_node_or_null("MobileControls") == null:
		var mc_packed := load("res://scenes/ui/mobile_controls.tscn") as PackedScene
		if mc_packed != null:
			var mc := mc_packed.instantiate()
			add_child(mc)
			if mc.has_method("set_combat_mode"):
				mc.call("set_combat_mode", false)
	if get_node_or_null("DialogueUI") == null:
		var dlg_packed := load("res://scenes/ui/dialogue_ui.tscn") as PackedScene
		if dlg_packed != null:
			add_child(dlg_packed.instantiate())


func _sync_post_process_visibility() -> void:
	var pp := get_node_or_null("PostProcessLayer")
	if pp != null:
		pp.visible = GameState.retro_filter_enabled
		if pp is CanvasLayer:
			(pp as CanvasLayer).layer = 1


func _play_intro_deferred() -> void:
	await get_tree().create_timer(1.0).timeout
	if is_inside_tree() and not NarrationSystem.is_playing and not EraController.is_transitioning:
		NarrationSystem.play("intro_tianliu_2008")


func _unhandled_input(event: InputEvent) -> void:
	if DialogueManager != null and DialogueManager.is_active:
		return
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return
	# 按 T 键或 F3 键切换年代（兼容中文输入法下 physical_keycode）
	var trigger_era := false
	if event.is_action_pressed("debug_switch_era"):
		trigger_era = true
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T or event.physical_keycode == KEY_T:
			trigger_era = true
	if trigger_era:
		var target_era := "2026" if EraController.current_era == "2008" else "2008"
		GameLogger.info("按键触发穿越到 %s" % target_era)
		EraController.travel_to(target_era)


func toggle_era(era: String) -> void:
	if era == "2008":
		era_2008.visible = true
		era_2026.visible = false
		_set_era_static_collisions(era_2008, true)
		_set_era_static_collisions(era_2026, false)
		if world_env != null and _env_2008 != null:
			world_env.environment = _env_2008
	elif era == "2026":
		era_2008.visible = false
		era_2026.visible = true
		_set_era_static_collisions(era_2008, false)
		_set_era_static_collisions(era_2026, true)
		if world_env != null and _env_2026 != null:
			world_env.environment = _env_2026
	if hud != null and hud.has_method("set_location_and_era"):
		hud.call("set_location_and_era", scene_id, era)
	GameLogger.debug("场景 %s 切换到时点 %s" % [name, era])


func _set_era_static_collisions(root: Node, enabled: bool) -> void:
	for child in root.get_children():
		if child is StaticBody3D:
			for sub in child.get_children():
				if sub is CollisionShape3D:
					sub.disabled = not enabled
		_set_era_static_collisions(child, enabled)


## 为 3P SpringArm3D 补充轻量屋檐/悬枝相机阻挡体（仅 collision_layer = 8，不阻挡角色移动）
func _build_camera_blockers() -> void:
	if scene_id != "tianliu_village":
		return
	var root_blockers := Node3D.new()
	root_blockers.name = "CameraBlockers"
	shared_props.add_child(root_blockers)
	# 村口大树倾斜主干/低枝区域（防 3P 镜头穿入大树主干）
	_add_cam_blocker(root_blockers, "CamBlock_HeroTreeUpper", Vector3(-4.6, 2.8, -13.1), Vector3(3.4, 2.8, 3.0))
	# 2008 中左/中右低屋檐（y=2.05m 悬挑区）
	if era_2008 != null:
		_add_cam_blocker(era_2008, "CamBlock_PastEaveML", Vector3(-1.35, 2.35, -24.8), Vector3(1.1, 0.7, 9.0))
		_add_cam_blocker(era_2008, "CamBlock_PastEaveMR", Vector3(3.55, 2.35, -21.1), Vector3(1.1, 0.7, 11.0))
	if era_2026 != null:
		_add_cam_blocker(era_2026, "CamBlock_PresentEaveMR", Vector3(3.55, 2.35, -21.2), Vector3(1.1, 0.7, 11.2))


func _add_cam_blocker(parent: Node, node_name: String, center: Vector3, sz: Vector3) -> void:
	if parent.get_node_or_null(node_name) != null:
		return
	var sb := StaticBody3D.new()
	sb.name = node_name
	sb.collision_layer = 8
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = sz
	cs.shape = box
	sb.add_child(cs)
	parent.add_child(sb)


## 遍历 Era2008 / Era2026 / SharedProps 下的所有 MemoryObject
func get_objects() -> Array:
	var result: Array = []
	for container in [era_2008, era_2026, shared_props]:
		if container == null:
			continue
		for child in container.get_children():
			if child.has_method("on_pickup") and child.get("object_id") != null:
				result.append(child)
	return result


func _on_era_changed(new_era: String) -> void:
	toggle_era(new_era)


func _apply_pending_spawn_point() -> void:
	var spawn := SceneManager.consume_pending_spawn(scene_id)
	if spawn.is_empty():
		return
	var player_node := get_node_or_null("Player") as Node3D
	if player_node == null:
		player_node = get_tree().get_first_node_in_group("player") as Node3D
	if player_node != null:
		player_node.global_position = Vector3(
			float(spawn.get("x", player_node.global_position.x)),
			float(spawn.get("y", player_node.global_position.y)),
			float(spawn.get("z", player_node.global_position.z))
		)
		player_node.rotation.y = deg_to_rad(float(spawn.get("rotation_y", 0.0)))
		GameLogger.info("应用命名出生点: %s -> %s" % [scene_id, str(spawn)])
