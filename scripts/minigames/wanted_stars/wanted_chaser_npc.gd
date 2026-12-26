## 2008 熊孩子星级 · 实体追击 NPC（WantedChaserNpc）
##
## M2 核心模块：
##   - 复用 NpcVariantFactory 绑骨村民原型（uncle 看瓜大爷 / aunt 妈妈）与 Idle/Walk/Run 动画
##   - 严格受 WantedStarsSystem 星级与年代驱动：仅 2008 且达到 min_stars 时追击
##   - 玩家躲入安全屋时礼貌停步进入 SEARCHING，不闯入奶奶家护短范围
##   - 追上玩家只触发非致命挨训结算（trigger_caught），零暴力零死亡
class_name WantedChaserNpc
extends CharacterBody3D

enum ChaserState {
	PATROL,
	CHASE,
	SEARCHING,
	RETURNING,
	SUSPENDED,
	STAGGERED,
	KNOCKED_OUT,
}

signal state_changed(new_state: int)
signal caught_player(role: String)

@export var role: String = "keeper"
@export var display_name: String = "看瓜大爷"
@export var badge_text: String = "扫帚"
@export var prototype_id: String = "uncle"
@export var min_stars: int = 2
@export var walk_speed: float = 1.45
@export var chase_speed: float = 3.05
@export var catch_radius: float = 1.45
@export var vision_range: float = 18.0
@export var active_era: String = "2008"
@export var bark_text: String = "站住！"

var state: ChaserState = ChaserState.PATROL
var home_position: Vector3 = Vector3.ZERO
var patrol_waypoints: Array[Vector3] = []
var _wp_idx: int = 0
var _search_timer: float = 0.0
var _catch_cooldown: float = 0.0
var _stagger_timer: float = 0.0
var _ko_timer: float = 0.0
var _hp: float = 100.0
var _max_hp: float = 100.0
var _materials: Array = []

var _system: WantedStarsSystem = null
var _player_ref: Node3D = null
var _playback: Variant = null
var _current_anim: StringName = &"Idle"
var _alert_label: Label3D = null
var _name_label: Label3D = null
var _visual_root: Node3D = null
var _char_height: float = 1.68


func setup(sys: WantedStarsSystem, p_role: String, p_pos: Vector3, p_waypoints: Array[Vector3] = [], p_player: Node3D = null) -> void:
	_system = sys
	role = p_role
	position = p_pos
	home_position = p_pos
	patrol_waypoints = p_waypoints.duplicate()
	if patrol_waypoints.is_empty():
		patrol_waypoints.append(p_pos)
	_player_ref = p_player
	name = "Chaser_" + p_role
	_apply_role_config()


func _apply_role_config() -> void:
	if _system == null:
		return
	var cfg := _system.get_chaser_config(role)
	if cfg.is_empty():
		return
	display_name = str(cfg.get("label", display_name))
	badge_text = str(cfg.get("badge", badge_text))
	prototype_id = str(cfg.get("prototype", prototype_id))
	min_stars = int(cfg.get("min_stars", min_stars))
	walk_speed = float(cfg.get("walk_speed", walk_speed))
	chase_speed = float(cfg.get("chase_speed", chase_speed))
	catch_radius = float(cfg.get("catch_radius", catch_radius))
	vision_range = float(cfg.get("vision_range", vision_range))
	bark_text = str(cfg.get("bark", bark_text))


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.24
	add_to_group("wanted_chasers")
	_apply_role_config()
	_build_collider()
	_build_visual()
	_build_labels()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era(EraController.current_era if EraController != null else "2008")


func _build_collider() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.66
	cs.shape = cap
	cs.position = Vector3(0.0, 0.83, 0.0)
	add_child(cs)


func _build_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var seed_val := absi(("wanted_chaser_" + role).hash())
	var recipe := NpcVariantFactory.build_random_recipe(seed_val, [prototype_id], false)
	var built := NpcVariantFactory.instantiate_variant(recipe, "chaser_" + role)
	if bool(built.get("ok", false)):
		var root_node := built.get("root") as Node3D
		if root_node != null:
			_visual_root.add_child(root_node)
		_char_height = float(built.get("height", 1.68))
		_playback = built.get("playback")
		_materials = built.get("materials", [])
	else:
		var fallback := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.22
		cm.height = 1.60
		fallback.mesh = cm
		fallback.position = Vector3(0.0, 0.80, 0.0)
		_visual_root.add_child(fallback)


func _build_labels() -> void:
	_name_label = Label3D.new()
	_name_label.name = "ChaserName3D"
	_name_label.text = "%s（%s）" % [display_name, badge_text]
	_name_label.position = Vector3(0.0, _char_height + 0.16, 0.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 38
	_name_label.pixel_size = 0.0024
	_name_label.outline_size = 5
	_name_label.modulate = Color(0.98, 0.90, 0.72, 0.90)
	add_child(_name_label)

	_alert_label = Label3D.new()
	_alert_label.name = "ChaserAlert3D"
	_alert_label.position = Vector3(0.0, _char_height + 0.42, 0.0)
	_alert_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_alert_label.font_size = 52
	_alert_label.pixel_size = 0.0036
	_alert_label.outline_size = 8
	_alert_label.modulate = Color(1.0, 0.34, 0.22, 1.0)
	_alert_label.visible = false
	add_child(_alert_label)


func _on_era_changed(new_era: String) -> void:
	_sync_era(new_era)


func _sync_era(era: String) -> void:
	var active := active_era.is_empty() or era == active_era
	visible = active
	if not active:
		_set_state(ChaserState.SUSPENDED)
		velocity = Vector3.ZERO
	elif state == ChaserState.SUSPENDED:
		_set_state(ChaserState.PATROL)


func get_hp() -> float:
	return _hp


## 响应拳头 / 武器 / 载具撞击：可击退、击晕并彻底击倒（非致命软锁保护，20 秒后悄悄复位）
func on_hit_by_player(from_pos: Vector3, knockback: float = 9.0, damage: float = 32.0, _weapon_name: String = "拳头") -> void:
	if state == ChaserState.KNOCKED_OUT or state == ChaserState.SUSPENDED:
		return
	var away := global_position - from_pos
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.001 else Vector3.RIGHT
	_hp -= maxf(1.0, damage)
	velocity.x = away.x * knockback
	velocity.z = away.z * knockback
	velocity.y = 3.2 if _hp <= 0.0 else 2.2

	if not _materials.is_empty():
		NpcVariantFactory.set_hit_flash(_materials, 1.0)
		var tw := create_tween()
		tw.tween_method(func(v: float) -> void: NpcVariantFactory.set_hit_flash(_materials, v), 1.0, 0.0, 0.22)

	if _hp <= 0.0:
		_hp = _max_hp
		_ko_timer = 20.0
		_set_state(ChaserState.KNOCKED_OUT)
		if _visual_root != null:
			var roll_sign := 1.0 if randf() > 0.5 else -1.0
			var dtw := create_tween()
			dtw.set_parallel(true)
			dtw.tween_property(_visual_root, "rotation:x", deg_to_rad(-88.0), 0.22)
			dtw.tween_property(_visual_root, "rotation:z", deg_to_rad(roll_sign * randf_range(6.0, 18.0)), 0.22)
		if _alert_label != null:
			_alert_label.text = "💀 倒地昏迷"
			_alert_label.modulate = Color(0.95, 0.85, 0.80, 0.90)
			_alert_label.visible = true
		if _playback != null:
			_playback.travel(&"Idle")
		return

	_stagger_timer = 0.42
	_set_state(ChaserState.STAGGERED)
	if _alert_label != null:
		_alert_label.text = "哎哟！疼死我了！"
		_alert_label.modulate = Color(1.0, 0.52, 0.22, 1.0)
		_alert_label.visible = true
	if _playback != null:
		_playback.travel(&"Idle")


func _physics_process(delta: float) -> void:
	if _system == null or state == ChaserState.SUSPENDED:
		return
	if state == ChaserState.STAGGERED:
		_stagger_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		if not is_on_floor():
			velocity.y -= 9.8 * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		if _stagger_timer <= 0.0:
			_set_state(ChaserState.CHASE)
		return
	if state == ChaserState.KNOCKED_OUT:
		_ko_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		if not is_on_floor():
			velocity.y -= 9.8 * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		if _ko_timer <= 0.0:
			if _visual_root != null:
				var utw := create_tween()
				utw.set_parallel(true)
				utw.tween_property(_visual_root, "rotation:x", 0.0, 0.35)
				utw.tween_property(_visual_root, "rotation:z", 0.0, 0.35)
			global_position = home_position
			_set_state(ChaserState.PATROL)
		return
	if _player_ref == null:
		return
	var in_safe := not _system.current_safe_zone.is_empty()
	var move_vec := step_ai(delta, _player_ref.global_position, in_safe)
	velocity.x = move_vec.x
	velocity.z = move_vec.z
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	_sync_visuals(move_vec)


## 确定性 AI 步进（返回水平移动速度向量，便于单元测试零依赖驱动）
func step_ai(delta: float, player_pos: Vector3, player_in_safe_zone: bool) -> Vector3:
	if _catch_cooldown > 0.0:
		_catch_cooldown = maxf(0.0, _catch_cooldown - delta)

	if _system == null or _system.current_state == WantedStarsSystem.STATE_SUSPENDED:
		_set_state(ChaserState.SUSPENDED)
		return Vector3.ZERO

	var should_chase := _system.stars >= min_stars
	var to_player := Vector3(player_pos.x - position.x, 0.0, player_pos.z - position.z)
	var dist := to_player.length()

	if not should_chase:
		if state == ChaserState.CHASE or state == ChaserState.SEARCHING:
			_set_state(ChaserState.RETURNING)
	elif player_in_safe_zone:
		if state == ChaserState.CHASE:
			_search_timer = 2.6
			_set_state(ChaserState.SEARCHING)
	elif dist <= vision_range or _system.stars >= min_stars:
		_set_state(ChaserState.CHASE)

	match state:
		ChaserState.CHASE:
			if dist <= catch_radius and _catch_cooldown <= 0.0 and not player_in_safe_zone:
				_catch_cooldown = 3.0
				caught_player.emit(role)
				_system.trigger_caught(role)
				_set_state(ChaserState.RETURNING)
				return Vector3.ZERO
			if dist > 0.05:
				var dir := to_player / dist
				position += dir * chase_speed * delta if not is_inside_tree() else Vector3.ZERO
				return dir * chase_speed
			return Vector3.ZERO

		ChaserState.SEARCHING:
			_search_timer -= delta
			if _search_timer <= 0.0:
				_set_state(ChaserState.RETURNING)
			return Vector3.ZERO

		ChaserState.RETURNING:
			var target := home_position
			var to_home := Vector3(target.x - position.x, 0.0, target.z - position.z)
			var hdist := to_home.length()
			if hdist <= 0.65:
				_set_state(ChaserState.PATROL)
				return Vector3.ZERO
			var hdir := to_home / hdist
			if not is_inside_tree():
				position += hdir * walk_speed * delta
			return hdir * walk_speed

		ChaserState.PATROL:
			if patrol_waypoints.size() <= 1:
				return Vector3.ZERO
			var wp := patrol_waypoints[_wp_idx % patrol_waypoints.size()]
			var to_wp := Vector3(wp.x - position.x, 0.0, wp.z - position.z)
			var wdist := to_wp.length()
			if wdist <= 0.55:
				_wp_idx = (_wp_idx + 1) % patrol_waypoints.size()
				return Vector3.ZERO
			var wdir := to_wp / wdist
			if not is_inside_tree():
				position += wdir * walk_speed * delta
			return wdir * walk_speed

	return Vector3.ZERO


func _sync_visuals(move_vec: Vector3) -> void:
	var hspeed := Vector2(move_vec.x, move_vec.z).length()
	if hspeed > 0.12:
		var yaw := atan2(move_vec.x, move_vec.z)
		rotation.y = lerp_angle(rotation.y, yaw, 0.16)

	var desired_anim: StringName = &"Idle"
	if state == ChaserState.CHASE and hspeed > 0.25:
		desired_anim = &"Run"
	elif hspeed > 0.15:
		desired_anim = &"Walk"

	if _playback != null and desired_anim != _current_anim:
		_current_anim = desired_anim
		_playback.travel(desired_anim)

	if _alert_label != null:
		match state:
			ChaserState.CHASE:
				_alert_label.text = "! " + bark_text
				_alert_label.modulate = Color(1.0, 0.30, 0.20, 1.0)
				_alert_label.visible = true
			ChaserState.SEARCHING:
				_alert_label.text = "? 人跑哪去了…"
				_alert_label.modulate = Color(1.0, 0.82, 0.28, 0.95)
				_alert_label.visible = true
			_:
				_alert_label.visible = false


func _set_state(next: ChaserState) -> void:
	if state == next:
		return
	state = next
	state_changed.emit(state)
