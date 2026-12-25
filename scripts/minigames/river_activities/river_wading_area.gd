## 桥西大河浅水涉水区（RiverWadingArea）
##
## 玩家进入或走动于浅水滩时触发 step_water 音效与轻量水花扩散环。
class_name RiverWadingArea
extends Area3D

signal splashed(world_pos: Vector3)

@export var zone_size: Vector3 = Vector3(14.0, 1.4, 5.5)
@export var water_y: float = 0.02
@export var step_cooldown_sec: float = 0.38
@export var splash_volume_db: float = -3.5

var splash_count: int = 0

var _bodies_inside: Array[Node3D] = []
var _last_positions: Dictionary = {}
var _cooldown_left: float = 0.0
var _vfx_root: Node3D = null


func configure(cfg: Dictionary, center_pos: Vector3) -> void:
	position = center_pos
	var raw_size: Variant = cfg.get("zone_size", [])
	if raw_size is Array:
		var arr: Array = raw_size as Array
		if arr.size() >= 3:
			zone_size = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	water_y = float(cfg.get("water_y", center_pos.y))
	step_cooldown_sec = maxf(0.12, float(cfg.get("step_cooldown_sec", 0.38)))
	splash_volume_db = float(cfg.get("splash_volume_db", -3.5))
	_sync_collision_shape()


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	monitorable = false
	add_to_group("river_wading_areas")
	_sync_collision_shape()
	_ensure_vfx_root()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)


func _sync_collision_shape() -> void:
	var cs: CollisionShape3D = get_node_or_null("WadingCollision") as CollisionShape3D
	if cs == null:
		cs = CollisionShape3D.new()
		cs.name = "WadingCollision"
		add_child(cs)
	var box := BoxShape3D.new()
	box.size = zone_size
	cs.shape = box
	cs.position = Vector3(0.0, zone_size.y * 0.5 - 0.1, 0.0)


func _ensure_vfx_root() -> void:
	if _vfx_root != null and is_instance_valid(_vfx_root):
		return
	_vfx_root = Node3D.new()
	_vfx_root.name = "SplashVfxRoot"
	add_child(_vfx_root)


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if _bodies_inside.is_empty():
		return
	for i in range(_bodies_inside.size() - 1, -1, -1):
		var body: Node3D = _bodies_inside[i]
		if body == null or not is_instance_valid(body):
			_bodies_inside.remove_at(i)
			continue
		var id: int = body.get_instance_id()
		var cur_pos: Vector3 = body.global_position
		var prev_pos: Vector3 = cur_pos
		if _last_positions.has(id):
			var raw_prev: Variant = _last_positions[id]
			if raw_prev is Vector3:
				prev_pos = raw_prev as Vector3
		var moved: float = Vector2(cur_pos.x - prev_pos.x, cur_pos.z - prev_pos.z).length()
		if moved > 0.12 and _cooldown_left <= 0.0:
			_last_positions[id] = cur_pos
			trigger_splash_at(cur_pos)


func _on_body_entered(body: Node3D) -> void:
	if not _is_wading_actor(body):
		return
	if body not in _bodies_inside:
		_bodies_inside.append(body)
	_last_positions[body.get_instance_id()] = body.global_position
	if _cooldown_left <= 0.0:
		trigger_splash_at(body.global_position)


func _on_body_exited(body: Node3D) -> void:
	if body == null:
		return
	var idx: int = _bodies_inside.find(body)
	if idx >= 0:
		_bodies_inside.remove_at(idx)
	_last_positions.erase(body.get_instance_id())


func _is_wading_actor(body: Node) -> bool:
	if body == null:
		return false
	if body.is_in_group("player"):
		return true
	return body is CharacterBody3D


## 在指定世界坐标处播放涉水音效与水花扩散环
func trigger_splash_at(world_pos: Vector3) -> void:
	_cooldown_left = step_cooldown_sec
	splash_count += 1
	_play_splash_sfx()
	_spawn_splash_ring(world_pos)
	splashed.emit(world_pos)


func _play_splash_sfx() -> void:
	if not is_inside_tree():
		return
	var ab: Node = get_node_or_null("/root/AudioBus")
	if ab != null and ab.has_method("play_sfx"):
		var pitch: float = 0.92 + float(splash_count % 4) * 0.06
		ab.call("play_sfx", "step_water", splash_volume_db, pitch)


func _spawn_splash_ring(world_pos: Vector3) -> void:
	if not is_inside_tree():
		return
	_ensure_vfx_root()
	var local_pos: Vector3 = to_local(Vector3(world_pos.x, water_y + 0.03, world_pos.z))
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.16
	torus.outer_radius = 0.22
	torus.rings = 16
	torus.ring_segments = 8
	ring.mesh = torus
	ring.position = local_pos
	ring.scale = Vector3(0.45, 0.25, 0.45)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.86, 0.96, 1.0, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = mat
	_vfx_root.add_child(ring)

	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.4, 0.22, 2.4), 0.58)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.58)
	tw.set_parallel(false)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ring):
			ring.queue_free()
	)
