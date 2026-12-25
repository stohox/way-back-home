## 城镇可移动路人控制器（TownResidentNpc）
##
## 基于 NpcVariantFactory 派生的 4 套基础居民原型，实现：
## - 沿街道人行道 / 村道 / 广场路径点自然散步与驻足停留
## - AnimationTree 状态机自动在 Idle / Walk / Interact 间平滑混合
## - 玩家走近主动礼让微转头，按 E / 移动端交互弹出 2008 / 2026 双年代街头生活气泡
## - 支持距离裁剪休眠（> 85m 停用骨骼更新，> 135m 隐藏），守住集显与手机 60 FPS 红线
class_name TownResidentNpc
extends CharacterBody3D

enum ResidentState {
	PATROL,
	IDLE_PAUSE,
	TALKING,
}

const LINES_2008 := [
	"今天桥东集市人真多，买点菜再回去。",
	"听说明年张塝大桥这边还要修新路呢！",
	"傍晚路过夜市，老王家的炭火烤串香得很。",
	"田六村这片稻田风一吹，比城里凉快多了。",
	"刚看见几个娃娃在小学门口追着玩。",
	"阿力木大叔那摊羊肉串，撒上孜然绝了！",
	"骑个二八大杠逛镇子，去哪儿都方便。",
]

const LINES_2026 := [
	"十八年一晃就过去了，桥东铺面都翻新了一轮。",
	"晚上七点路灯亮起来，广场这边还挺热闹的。",
	"听说东升驾校最近换了新教练车，科二好练多了。",
	"蜜雪冰城门口老有人排队，年轻人爱喝这个。",
	"老张塝人的记忆啊，全留在桥头和夜市摊上了。",
	"喜良缘家纺开了这么多年，街坊结婚还来这儿买。",
	"从田六村一路走到桥东，柏油路修得真平展。",
]

@export var resident_id: String = "resident_01"
@export var display_name: String = "镇民"
@export var walk_speed: float = 1.38

var state: ResidentState = ResidentState.PATROL
var waypoints: Array[Vector3] = []
var current_wp_idx: int = 0
var _wp_dir: int = 1
var _loop_patrol: bool = true

var _recipe: Dictionary = {}
var _char_height: float = 1.68
var _visual_root: Node3D = null
var _model_root: Node3D = null
var _anim_tree: AnimationTree = null
var _playback: Variant = null
var _materials: Array = []

var _pause_timer: float = 0.0
var _talk_timer: float = 0.0
var _stuck_timer: float = 0.0
var _last_progress_pos: Vector3 = Vector3.ZERO
var _current_anim: StringName = &"Idle"
var _sim_active: bool = true

var _name_label: Label3D = null
var _speech_label: Label3D = null
var _interact_area: Area3D = null
var _cached_player: Node3D = null


func setup_resident(p_id: String, p_name: String, p_recipe: Dictionary, p_waypoints: Array[Vector3], p_loop: bool = true, p_speed: float = 1.38) -> void:
	resident_id = p_id
	display_name = p_name
	_recipe = p_recipe
	waypoints = p_waypoints.duplicate()
	_loop_patrol = p_loop
	walk_speed = p_speed
	name = "Resident_" + p_id


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.24
	add_to_group("town_residents")

	_build_collider_and_interact()
	_build_visual_variant()
	_build_labels()

	if not waypoints.is_empty():
		current_wp_idx = randi() % waypoints.size()
		global_position = waypoints[current_wp_idx]
		current_wp_idx = (current_wp_idx + 1) % waypoints.size()
	_last_progress_pos = global_position
	_pause_timer = randf_range(0.5, 2.5)
	state = ResidentState.IDLE_PAUSE if waypoints.size() < 2 else ResidentState.PATROL
	_set_anim(&"Idle" if state == ResidentState.IDLE_PAUSE else &"Walk")


func _build_collider_and_interact() -> void:
	var cs := CollisionShape3D.new()
	cs.name = "BodyCollision"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24
	cap.height = 1.64
	cs.shape = cap
	cs.position = Vector3(0.0, 0.82, 0.0)
	add_child(cs)

	_interact_area = Area3D.new()
	_interact_area.name = "InteractArea"
	_interact_area.collision_layer = 2
	_interact_area.collision_mask = 0
	_interact_area.set_meta("resident_owner", self)
	var ics := CollisionShape3D.new()
	var icap := CapsuleShape3D.new()
	icap.radius = 0.45
	icap.height = 1.72
	ics.shape = icap
	ics.position = Vector3(0.0, 0.88, 0.0)
	_interact_area.add_child(ics)

	# 通过轻量代理脚本把 InteractionRayCast 转发到本节点
	var proxy_script := GDScript.new()
	proxy_script.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	var owner_n := get_meta(\"resident_owner\", null) as Node
	if owner_n != null and owner_n.has_method(\"get_interaction_prompt\"):
		return str(owner_n.call(\"get_interaction_prompt\"))
	return \"按 E 闲聊\"
func on_pickup() -> void:
	var owner_n := get_meta(\"resident_owner\", null) as Node
	if owner_n != null and owner_n.has_method(\"on_interact\"):
		owner_n.call(\"on_interact\")
"""
	proxy_script.reload()
	_interact_area.set_script(proxy_script)
	add_child(_interact_area)


func _build_visual_variant() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	if _recipe.is_empty():
		_recipe = NpcVariantFactory.build_random_recipe(resident_id.hash())

	var built := NpcVariantFactory.instantiate_variant(_recipe, resident_id)
	if bool(built.get("ok", false)):
		_model_root = built["root"] as Node3D
		_anim_tree = built.get("anim_tree") as AnimationTree
		_playback = built.get("playback")
		_materials = built.get("materials", [])
		_visual_root.add_child(_model_root)
		_char_height = float(built.get("height", 1.68))
		if display_name == "镇民":
			display_name = str(built.get("label", "镇民"))
	else:
		# 安全兜底：极简占位防止加载失败时不可见
		var fallback := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.22
		cm.height = 1.60
		fallback.mesh = cm
		fallback.position = Vector3(0.0, 0.80, 0.0)
		_visual_root.add_child(fallback)


func _build_labels() -> void:
	_name_label = Label3D.new()
	_name_label.name = "NameLabel3D"
	_name_label.text = display_name
	_name_label.position = Vector3(0.0, _char_height + 0.16, 0.0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 44
	_name_label.pixel_size = 0.0022
	_name_label.outline_size = 5
	_name_label.modulate = Color(0.95, 0.96, 0.94, 0.0)
	_name_label.outline_modulate = Color(0.06, 0.08, 0.12, 0.0)
	_name_label.no_depth_test = false
	add_child(_name_label)

	_speech_label = Label3D.new()
	_speech_label.name = "SpeechBubble3D"
	_speech_label.position = Vector3(0.0, _char_height + 0.34, 0.0)
	_speech_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_speech_label.font_size = 48
	_speech_label.pixel_size = 0.0025
	_speech_label.outline_size = 6
	_speech_label.modulate = Color(1.0, 0.97, 0.84, 1.0)
	_speech_label.outline_modulate = Color(0.08, 0.09, 0.12, 0.85)
	_speech_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_speech_label.width = 520.0
	_speech_label.visible = false
	add_child(_speech_label)


func set_sim_active(sim_on: bool, render_on: bool) -> void:
	visible = render_on
	if _interact_area != null:
		_interact_area.monitorable = render_on
	if _sim_active == sim_on:
		return
	_sim_active = sim_on
	set_physics_process(sim_on)
	if _anim_tree != null:
		_anim_tree.active = sim_on


func get_interaction_prompt() -> String:
	return "按 E 与%s打招呼" % display_name


func on_interact() -> void:
	var era := EraController.current_era if EraController != null else "2008"
	var pool: Array = LINES_2008 if era == "2008" else LINES_2026
	var idx := absi((resident_id + era).hash() + randi() % 3) % pool.size()
	if _speech_label != null:
		_speech_label.text = str(pool[idx])
		_speech_label.visible = true
	state = ResidentState.TALKING
	_talk_timer = 4.2
	_set_anim(&"Interact")


func _physics_process(delta: float) -> void:
	if not _sim_active:
		return

	if _cached_player == null or not is_instance_valid(_cached_player):
		var tree := get_tree()
		if tree != null:
			_cached_player = tree.get_first_node_in_group("player") as Node3D

	if _name_label != null and _cached_player != null:
		var pd := global_position.distance_to(_cached_player.global_position)
		var name_alpha := clampf(1.0 - (pd - 5.5) / 5.5, 0.0, 1.0)
		_name_label.visible = name_alpha > 0.02
		_name_label.modulate.a = 0.90 * name_alpha
		_name_label.outline_modulate.a = 0.74 * name_alpha

	match state:
		ResidentState.TALKING:
			_talk_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
			if _cached_player != null:
				_turn_toward(_cached_player.global_position, delta * 7.0)
			if _talk_timer <= 0.0:
				if _speech_label != null:
					_speech_label.visible = false
				state = ResidentState.PATROL if waypoints.size() >= 2 else ResidentState.IDLE_PAUSE
				_set_anim(&"Walk" if state == ResidentState.PATROL else &"Idle")
			elif _talk_timer < 2.6 and _current_anim == &"Interact":
				_set_anim(&"Idle")

		ResidentState.IDLE_PAUSE:
			_pause_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
			_set_anim(&"Idle")
			if _pause_timer <= 0.0 and waypoints.size() >= 2:
				state = ResidentState.PATROL
				_last_progress_pos = global_position
				_stuck_timer = 0.0
				_set_anim(&"Walk")

		ResidentState.PATROL:
			_process_patrol(delta)

	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0.0
	move_and_slide()


func _process_patrol(delta: float) -> void:
	if waypoints.is_empty():
		state = ResidentState.IDLE_PAUSE
		_set_anim(&"Idle")
		return

	# 玩家靠得非常近时短暂礼让停步，避免硬撞穿模
	if _cached_player != null:
		var dist_p := global_position.distance_to(_cached_player.global_position)
		if dist_p < 1.35:
			velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
			_turn_toward(_cached_player.global_position, delta * 4.0)
			_set_anim(&"Idle")
			return

	var target := waypoints[current_wp_idx]
	var to_target := target - global_position
	to_target.y = 0.0
	var dist := to_target.length()

	if dist < 0.75:
		_advance_waypoint()
		if randf() < 0.42:
			state = ResidentState.IDLE_PAUSE
			_pause_timer = randf_range(2.2, 5.2)
			_set_anim(&"Idle")
			return
		target = waypoints[current_wp_idx]
		to_target = target - global_position
		to_target.y = 0.0
		dist = to_target.length()

	if dist > 0.05:
		var dir := to_target / dist
		velocity.x = move_toward(velocity.x, dir.x * walk_speed, 6.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * walk_speed, 6.0 * delta)
		_turn_toward(global_position + dir, delta * 5.5)
		_set_anim(&"Walk")

	# 轻量卡墙防呆：若 1.2 秒内几乎未移动则自动切换下一路点
	if global_position.distance_to(_last_progress_pos) > 0.35:
		_last_progress_pos = global_position
		_stuck_timer = 0.0
	else:
		_stuck_timer += delta
		if _stuck_timer > 1.2:
			_stuck_timer = 0.0
			_advance_waypoint()
			_last_progress_pos = global_position


func _advance_waypoint() -> void:
	if waypoints.size() < 2:
		return
	if _loop_patrol:
		current_wp_idx = (current_wp_idx + 1) % waypoints.size()
	else:
		var nxt := current_wp_idx + _wp_dir
		if nxt >= waypoints.size() or nxt < 0:
			_wp_dir = -_wp_dir
			nxt = clampi(current_wp_idx + _wp_dir, 0, waypoints.size() - 1)
		current_wp_idx = nxt


func _turn_toward(world_pt: Vector3, weight: float) -> void:
	if _visual_root == null:
		return
	var dir := world_pt - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return
	var target_yaw := atan2(dir.x, dir.z)
	_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_yaw, clampf(weight, 0.0, 1.0))


func _set_anim(anim_name: StringName) -> void:
	if _current_anim == anim_name:
		return
	_current_anim = anim_name
	if _playback != null:
		_playback.travel(anim_name)
