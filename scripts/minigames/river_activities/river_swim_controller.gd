## 张塝大河水深塑造与游泳环境控制器（RiverSwimController）
##
## 负责：
##   1. 动态加深 COL_Terrain_Valley 在水面（默认 y = -4.20）以下的河床碰撞，形成“浅滩 → 齐腰 → 深水游泳区”真实坡度
##   2. 每帧采样玩家脚下水深（water_depth = water_surface_y - riverbed_y）与所处河道范围
##   3. 当水深超过人物腿部高度（stand_height * leg_ratio_threshold）时驱动玩家无缝切换为游泳状态
##   4. 在涉水/划水移动时生成轻量扩散水花环与 step_water 音效
class_name RiverSwimController
extends Node3D

signal depth_state_changed(state_name: String, depth: float)

@export var water_surface_y: float = -4.20
@export var max_depth: float = 2.20
@export var leg_ratio_threshold: float = 0.45
@export var swim_speed: float = 3.8
@export var swim_sprint_speed: float = 5.8

var _enabled: bool = true
var _bounds_x: Vector2 = Vector2(-285.0, 165.0)
var _bounds_z: Vector2 = Vector2(-620.0, 480.0)
var _player: CharacterBody3D = null
var _valley_col_shape: CollisionShape3D = null
var _orig_faces: PackedVector3Array = PackedVector3Array()
var _carved: bool = false
var _last_state: String = "dry"
var _splash_cooldown: float = 0.0
var _vfx_root: Node3D = null
var _depth_hint_shown: bool = false


func configure(cfg: Dictionary, player_ref: CharacterBody3D) -> void:
	_enabled = bool(cfg.get("enabled", true))
	water_surface_y = float(cfg.get("water_surface_y", -4.20))
	max_depth = clampf(float(cfg.get("max_depth", 2.20)), 0.4, 6.0)
	leg_ratio_threshold = clampf(float(cfg.get("leg_ratio_threshold", 0.45)), 0.25, 0.70)
	swim_speed = maxf(1.8, float(cfg.get("swim_speed", 3.8)))
	swim_sprint_speed = maxf(swim_speed, float(cfg.get("swim_sprint_speed", 5.8)))
	var bx: Variant = cfg.get("river_bounds_x", [])
	if bx is Array and (bx as Array).size() >= 2:
		_bounds_x = Vector2(float(bx[0]), float(bx[1]))
	var bz: Variant = cfg.get("river_bounds_z", [])
	if bz is Array and (bz as Array).size() >= 2:
		_bounds_z = Vector2(float(bz[0]), float(bz[1]))
	_player = player_ref


func _ready() -> void:
	_vfx_root = Node3D.new()
	_vfx_root.name = "SwimRippleRoot"
	add_child(_vfx_root)
	_apply_depth_deferred.call_deferred()


func _apply_depth_deferred() -> void:
	if not _enabled or not is_inside_tree():
		return
	apply_river_depth(max_depth)


## 可在运行时动态调整张塝大河最大水深（0.4 ~ 6.0 米）
func apply_river_depth(new_max_depth: float) -> bool:
	max_depth = clampf(new_max_depth, 0.4, 6.0)
	if _valley_col_shape == null or not is_instance_valid(_valley_col_shape):
		var col_body := _find_valley_collider()
		if col_body != null:
			for ch in col_body.get_children():
				if ch is CollisionShape3D and (ch as CollisionShape3D).shape is ConcavePolygonShape3D:
					_valley_col_shape = ch as CollisionShape3D
					_orig_faces = ((_valley_col_shape.shape as ConcavePolygonShape3D).get_faces()).duplicate()
					break
	if _valley_col_shape == null or _orig_faces.is_empty():
		return false

	# 平滑加深：原本 -4.20 处保持 0 深度（岸线不变），越往河心（原 -4.45）平滑挖深至 water_surface_y - max_depth
	var carved := _orig_faces.duplicate()
	var threshold_y := water_surface_y + 0.02
	var orig_bed_span := 0.27  # 原 GLB 河床最低约 -4.45（深 0.25m）
	for i in range(carved.size()):
		var v := carved[i]
		if v.y < threshold_y:
			var t := clampf((threshold_y - v.y) / orig_bed_span, 0.0, 1.0)
			# 平滑曲线保证浅滩坡度自然，超过腿部才进入游泳
			var extra := pow(t, 0.85) * maxf(0.0, max_depth - orig_bed_span)
			v.y = v.y - extra
			carved[i] = v

	var new_shape := ConcavePolygonShape3D.new()
	new_shape.set_faces(carved)
	_valley_col_shape.shape = new_shape
	_lower_safety_town_ground(water_surface_y - max_depth - 0.15)
	_carved = true
	return true


## 同步下移全镇兜底碰撞盒 TownGround，避免其平板顶面 (-4.48) 挡住已挖深的河床
func _lower_safety_town_ground(target_top_y: float) -> void:
	var tg := _find_named_node("TownGround")
	if tg == null:
		return
	for ch in tg.get_children():
		if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
			var cs := ch as CollisionShape3D
			var bs := cs.shape as BoxShape3D
			var cur_top_y := (tg as Node3D).position.y + cs.position.y + bs.size.y * 0.5
			if cur_top_y > target_top_y:
				cs.position.y -= (cur_top_y - target_top_y)


func _find_valley_collider() -> Node:
	return _find_named_node("COL_Terrain_Valley")


func _find_named_node(node_name: String) -> Node:
	if not is_inside_tree():
		return null
	var scene := get_tree().current_scene
	if scene != null:
		var found := scene.find_child(node_name, true, false)
		if found != null:
			return found
	# 兼容 GUT / 嵌套测试场景：沿父节点向上检索 TownWorld 根节点
	var p: Node = get_parent()
	for _i in range(6):
		if p == null:
			break
		var found2 := p.find_child(node_name, true, false)
		if found2 != null:
			return found2
		p = p.get_parent()
	return null


func is_river_carved() -> bool:
	return _carved


## 给定人物身高，返回触发游泳所需的水深阈值（即腿部高度）
func get_swim_threshold_for_height(stand_height: float) -> float:
	return maxf(0.42, stand_height * leg_ratio_threshold)


## 判断某世界 XZ 坐标是否在河道范围内
func is_within_river_bounds(pos: Vector3) -> bool:
	return pos.x >= _bounds_x.x and pos.x <= _bounds_x.y and pos.z >= _bounds_z.x and pos.z <= _bounds_z.y


func _physics_process(delta: float) -> void:
	if not _enabled or _player == null or not is_instance_valid(_player):
		return
	if bool(_player.get("is_flying")) or bool(_player.get("combat_mode_active")):
		if bool(_player.get("is_swimming")) or bool(_player.get("is_wading")):
			_player.call("set_water_state", 0.0, water_surface_y, 0.0, false, false)
		return
	# 若玩家正在驾驶载具，不强制进入游泳
	if not _player.visible:
		return

	var pos := _player.global_position
	var depth := 0.0
	var ground_y := pos.y
	if is_within_river_bounds(pos) and pos.y <= water_surface_y + 1.2:
		var space := get_world_3d().direct_space_state if get_world_3d() != null else null
		if space != null:
			# 从水面略上方往下探测真实河床高度（排除桥面与玩家自身层）
			var ray_from := Vector3(pos.x, minf(water_surface_y + 0.35, maxf(pos.y + 0.85, water_surface_y + 0.25)), pos.z)
			var ray_to := Vector3(pos.x, water_surface_y - max_depth - 2.5, pos.z)
			var q := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				ground_y = float(hit.position.y)
				if ground_y < water_surface_y:
					depth = maxf(0.0, water_surface_y - ground_y)

	var stand_h := float(_player.call("get_current_stand_height")) if _player.has_method("get_current_stand_height") else 1.68
	var swim_thresh := get_swim_threshold_for_height(stand_h)
	var was_swimming := bool(_player.get("is_swimming"))

	var now_swimming := false
	var now_wading := false
	if depth >= swim_thresh and pos.y <= water_surface_y + 0.45:
		now_swimming = true
	elif was_swimming and depth >= swim_thresh * 0.72 and pos.y <= water_surface_y + 0.55:
		# 迟滞回差避免站在阈值边界频繁闪烁切态
		now_swimming = true
	elif depth >= 0.08 and pos.y <= water_surface_y + 0.35:
		now_wading = true

	if _player.has_method("set_water_state"):
		_player.call("set_water_state", depth, water_surface_y, ground_y, now_wading, now_swimming, swim_speed, swim_sprint_speed)

	var state_name := "swim" if now_swimming else ("wade" if now_wading else "dry")
	if state_name != _last_state:
		_last_state = state_name
		depth_state_changed.emit(state_name, depth)
		if now_swimming and not _depth_hint_shown:
			_depth_hint_shown = true
			var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene != null else null
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "水深 %.1fm 已没过腿部，开始游泳（WASD 划水 · Shift 加速 · Space 上浮 · C/Ctrl 下潜）" % depth, 3.6)

	# 涉水 / 游泳水花与真实多变体划水音效
	_splash_cooldown = maxf(0.0, _splash_cooldown - delta)
	if (now_swimming or now_wading) and _splash_cooldown <= 0.0:
		var hspeed := Vector2(_player.velocity.x, _player.velocity.z).length()
		var sprinting := bool(_player.get("is_sprinting"))
		if hspeed > 0.35 or (now_swimming and randf() < 0.08):
			_splash_cooldown = (0.48 if sprinting else 0.68) if now_swimming else 0.42
			if AudioBus != null and AudioBus.has_method("play_sfx"):
				if now_swimming:
					AudioBus.play_sfx("swim_stroke", -2.5 if sprinting else -4.5, randf_range(0.92, 1.08))
				else:
					AudioBus.play_sfx("step_water", -5.5, randf_range(0.90, 1.08))
			_spawn_ripple(Vector3(pos.x, water_surface_y + 0.03, pos.z), 1.35 if now_swimming else 0.85)


func _spawn_ripple(world_pos: Vector3, scale_mul: float) -> void:
	if _vfx_root == null or not is_inside_tree():
		return
	# 细薄多层半透明水波纹（替代厚重实心白环）
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.28
	torus.outer_radius = 0.302
	torus.rings = 28
	torus.ring_segments = 6
	ring.mesh = torus
	ring.position = world_pos + Vector3(0.0, 0.008, 0.0)
	ring.scale = Vector3(0.55 * scale_mul, 0.05, 0.55 * scale_mul)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.90, 0.98, 1.0, 0.36)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring.material_override = mat
	_vfx_root.add_child(ring)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.35 * scale_mul, 0.04, 2.35 * scale_mul), 0.95).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.95)
	tw.chain().tween_callback(ring.queue_free)

	# 轻量飞溅水花微粒（先 add_child 或用局部 position，避免未入树 get_global_transform 报错）
	var drop_count := 4 if scale_mul > 1.1 else 2
	for _i in range(drop_count):
		var drop := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = randf_range(0.018, 0.030)
		sm.height = sm.radius * 2.0
		sm.radial_segments = 8
		sm.rings = 4
		drop.mesh = sm
		var dmat := StandardMaterial3D.new()
		dmat.albedo_color = Color(0.92, 0.99, 1.0, 0.62)
		dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		drop.material_override = dmat
		var ang := randf() * TAU
		var rad := randf_range(0.18, 0.42) * scale_mul
		var start_p := world_pos + Vector3(cos(ang) * rad, 0.04, sin(ang) * rad)
		drop.position = start_p
		_vfx_root.add_child(drop)
		var peak_p := start_p + Vector3(cos(ang) * 0.24, randf_range(0.16, 0.34), sin(ang) * 0.24)
		var end_p := start_p + Vector3(cos(ang) * 0.46, -0.02, sin(ang) * 0.46)
		var dtw := create_tween()
		dtw.tween_property(drop, "position", peak_p, 0.16).set_ease(Tween.EASE_OUT)
		dtw.tween_property(drop, "position", end_p, 0.20).set_ease(Tween.EASE_IN)
		dtw.parallel().tween_property(dmat, "albedo_color:a", 0.0, 0.20)
		dtw.tween_callback(drop.queue_free)
