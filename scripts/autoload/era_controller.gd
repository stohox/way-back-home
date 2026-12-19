## 时空管理器 autoload 单例
##
## 维护当前时点状态（2008/2026），执行原地穿越切换。[br]
## 设计理由：方案 A——单一物理空间 + 运行时切换两个时点。[br]
## 穿越流程：[br]
##   1. 锁定输入（transition_started 信号）[br]
##   2. 淡黑过渡（TransitionOverlay，0.3s）[br]
##   3. 黑屏期间切换 Era2008/Era2026 visible + 天空盒/光照/环境音[br]
##   4. 淡显过渡（0.5s）[br]
##   5. 解锁输入（transition_ended 信号）[br]
## [br]
## 过渡动画委托给当前场景的 TransitionOverlay 节点，EraController 负责时序编排。
extends Node

## 当前时点（"2008" 或 "2026"）
var current_era: String = "2008"

## 是否正在穿越过渡中（用于锁定玩家输入与场景切换）
var is_transitioning: bool = false

## 穿越冷却时间（秒），同一物件触发后 3 秒内不能再触发
const TRAVEL_COOLDOWN := 3.0

## 淡黑时长（秒）
const FADE_OUT_DURATION := 0.3

## 淡显时长（秒）
const FADE_IN_DURATION := 0.5

## 当前时点变化信号
signal era_changed(new_era: String)

## 穿越过渡开始信号（玩家输入应锁定）
signal transition_started()

## 穿越过渡结束信号（玩家输入应解锁）
signal transition_ended()

## 穿越次数（用于存档统计）
var travel_count: int = 0

## 上次触发穿越的物件 ID 与时间（用于冷却判断）
var _last_trigger_object_id: String = ""
var _last_trigger_time: float = 0.0

## 当前场景的 TransitionOverlay 引用（由 SceneBase 在 _ready 时注册）
var _transition_overlay: ColorRect = null


## 注册 TransitionOverlay 引用（由 SceneBase._ready 调用）
## [param overlay] TransitionOverlay 节点
func register_transition_overlay(overlay: ColorRect) -> void:
	_transition_overlay = overlay
	GameLogger.debug("TransitionOverlay 已注册")


## 执行穿越到指定时点
## [param era] 目标时点（"2008" 或 "2026"）
## [param trigger_object_id] 触发穿越的物件 ID（用于冷却判断）
## [return] 是否成功启动穿越（冷却期内返回 false）
func travel_to(era: String, trigger_object_id: String = "") -> bool:
	if is_transitioning:
		GameLogger.warning("穿越已在进行中，忽略新请求")
		return false
	if era == current_era:
		GameLogger.warning("目标时点与当前时点相同，忽略")
		return false
	# 冷却检查
	if trigger_object_id != "" and trigger_object_id == _last_trigger_object_id:
		var elapsed := Time.get_ticks_msec() / 1000.0 - _last_trigger_time
		if elapsed < TRAVEL_COOLDOWN:
			GameLogger.debug("物件 %s 冷却期内，忽略触发" % trigger_object_id)
			return false

	_last_trigger_object_id = trigger_object_id
	_last_trigger_time = Time.get_ticks_msec() / 1000.0
	is_transitioning = true
	transition_started.emit()
	GameLogger.info("启动穿越：%s → %s" % [current_era, era])

	# 异步执行穿越过渡流程
	_do_travel_async(era)
	return true


## 异步执行穿越过渡流程
## 步骤：淡黑 → 切换时点内容 → 淡显 → 完成
## [param era] 目标时点
func _do_travel_async(era: String) -> void:
	# 步骤 1：胶片曝光 + 年份浮现淡黑
	if _transition_overlay != null and is_instance_valid(_transition_overlay):
		if _transition_overlay.has_method("play_fade_out"):
			await _transition_overlay.call("play_fade_out", era, FADE_OUT_DURATION + 0.12)
		else:
			var tween := _transition_overlay.create_tween()
			tween.tween_property(_transition_overlay, "color:a", 1.0, FADE_OUT_DURATION)
			await tween.finished
	else:
		await get_tree().create_timer(FADE_OUT_DURATION).timeout

	# 步骤 2：黑屏期间切换时点内容（由 era_changed 信号触发 SceneBase.toggle_era 与玩家双年代体型切换）
	current_era = era
	travel_count += 1
	era_changed.emit(era)

	# 等待物理空间同步新年代静态碰撞体，避免读到旧年代过期碰撞
	await get_tree().physics_frame
	await get_tree().physics_frame

	# 步骤 2.5：检测玩家位置是否被新时点墙体占据，若是则微调
	_check_player_position_after_travel()

	# 步骤 3：显影淡显
	if _transition_overlay != null and is_instance_valid(_transition_overlay):
		if _transition_overlay.has_method("play_fade_in"):
			await _transition_overlay.call("play_fade_in", FADE_IN_DURATION)
		else:
			var tween2 := _transition_overlay.create_tween()
			tween2.tween_property(_transition_overlay, "color:a", 0.0, FADE_IN_DURATION)
			await tween2.finished
	else:
		await get_tree().create_timer(FADE_IN_DURATION).timeout

	# 步骤 4：完成
	is_transitioning = false
	transition_ended.emit()
	GameLogger.info("穿越完成：当前时点 %s" % current_era)


## 检查物件是否在冷却期内
## [param object_id] 物件 ID
## [return] 是否在冷却期内
func is_object_in_cooldown(object_id: String) -> bool:
	if object_id != _last_trigger_object_id:
		return false
	var elapsed := Time.get_ticks_msec() / 1000.0 - _last_trigger_time
	return elapsed < TRAVEL_COOLDOWN


## 穿越后检测玩家位置是否被新时点墙体占据
## 若是则微调到最近可行走位置，避免玩家卡死在墙内
## 设计理由：方案 A 原地切换的副作用——2026 可能在 2008 玩家位置新建了墙体
func _check_player_position_after_travel() -> void:
	var player_node: Node = get_tree().get_first_node_in_group("player")
	if player_node == null:
		# 尝试通过场景查找 Player 节点
		var scene_root := get_tree().current_scene
		if scene_root != null:
			player_node = scene_root.get_node_or_null("Player")
		if player_node == null:
			return
	var player: Node3D = player_node as Node3D
	if player == null:
		return

	# 用 PhysicsShapeQueryParameters 按当前年代真实 Capsule 尺寸检测是否与新时点墙体重叠
	var world_3d := player.get_world_3d()
	if world_3d == null:
		return
	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var cap := CapsuleShape3D.new()
	var is_child := current_era == "2008"
	cap.radius = 0.24 if is_child else 0.26
	cap.height = 1.32 if is_child else 1.62
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = cap
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if player is CollisionObject3D:
		query.exclude = [(player as CollisionObject3D).get_rid()]
	# 脚底抬高 0.06m 避开平地面接触误报，同时完整覆盖腿部至头顶
	var check_offset := Vector3(0.0, cap.height * 0.5 + 0.06, 0.0)
	query.transform = Transform3D.IDENTITY.translated(player.global_position + check_offset)

	var intersections: Array = space_state.intersect_shape(query, 32)
	if intersections.is_empty():
		return  # 位置安全，0 位移无需微调

	GameLogger.warning("穿越后玩家位置被墙体占据，尝试微调")
	var directions: Array[Vector3] = [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
		Vector3(1, 0, 1), Vector3(-1, 0, -1),
		Vector3(1, 0, -1), Vector3(-1, 0, 1),
	]
	var distances: Array[float] = [0.6, 1.2, 2.2, 3.5]
	for dist in distances:
		for dir in directions:
			var test_pos: Vector3 = player.global_position + dir.normalized() * dist
			query.transform = Transform3D.IDENTITY.translated(test_pos + check_offset)
			var test_intersections: Array = space_state.intersect_shape(query, 32)
			if test_intersections.is_empty():
				player.global_position = test_pos
				GameLogger.info("玩家微调到安全位置：%s" % str(test_pos))
				return

	# 所有方向都失败——传送回场景入口
	GameLogger.error("无法找到安全位置，传送回场景入口")
	var entry := SceneManager.get_entry_point(SceneManager.current_scene_id)
	if not entry.is_empty():
		player.global_position = Vector3(
			float(entry.get("x", 0.0)),
			maxf(0.02, float(entry.get("y", 0.02))),
			float(entry.get("z", 4.0))
		)
