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
	STAGGERED,
	FLEEING,
	KNOCKED_DOWN,
}

const FLEE_LINES_2008 := [
	"哎哟！干嘛打人啊！",
	"救命啊！谁家娃娃这么皮！",
	"别追啦！我喊你妈去！",
	"疼疼疼！快跑啊！",
]

const FLEE_LINES_2026 := [
	"哎哟！你干嘛呢！",
	"别打别打！有话好好说！",
	"救命啊！快报警！",
	"疼死了！这人发什么疯！",
]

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

## 田六村 & 桥东市场行人专属真实蕲春方言原声（靠近自动空间播放 + 同步气泡）
const DIALECT_VOICE_TIANLIU := [
	{"path": "res://assets/audio/dialect/dialect_01_qi_me_si.ogg", "text": "镇得吃么司？（今天吃什么）"},
	{"path": "res://assets/audio/dialect/dialect_02_jie_shui.ogg", "text": "你就歇哈啦，我克给它浇点水，顺便把插线板理哈。"},
	{"path": "res://assets/audio/dialect/dialect_03_yao_de.ogg", "text": "要得，周末克看哈。"},
	{"path": "res://assets/audio/dialect/dialect_05_mo_sheng_qi.ogg", "text": "你也莫生气呀，哥！"},
	{"path": "res://assets/audio/dialect/dialect_06_nai_nai_pu_zi.ogg", "text": "奶奶摆的谱子，怪大滴！"},
	{"path": "res://assets/audio/dialect/dialect_12_gao_ban_tian.ogg", "text": "搞了半天还在三十里咧！"},
	{"path": "res://assets/audio/dialect/dialect_13_ha_bu_kun.ogg", "text": "都多晚咧，还不困啊？"},
]

const DIALECT_VOICE_QIAODONG := [
	{"path": "res://assets/audio/dialect/dialect_04_hei_ye.ogg", "text": "算算了，商场黑夜八点就关门了，我吃饭还要吃到七点多。"},
	{"path": "res://assets/audio/dialect/dialect_07_shao_kao.ogg", "text": "周末约几个朋友去烧烤店撸串，扎扎实实吃了两小时！"},
	{"path": "res://assets/audio/dialect/dialect_08_gai_zou_lie.ogg", "text": "你现在该走咧。"},
	{"path": "res://assets/audio/dialect/dialect_09_yi_kou_yi_ge.ogg", "text": "一口一个喔！"},
	{"path": "res://assets/audio/dialect/dialect_10_da_yi.ogg", "text": "这件长款大衣穿起来挺显气质滴。"},
	{"path": "res://assets/audio/dialect/dialect_11_ting_che_fei.ogg", "text": "咱们的停车费是怎么计算的呀？"},
	{"path": "res://assets/audio/dialect/dialect_15_hao_cou_xin.ogg", "text": "哎哟，让我好凑心！"},
	{"path": "res://assets/audio/dialect/dialect_16_shuo_fang_yan.ogg", "text": "来呀来呀，大家伙都来说方言啊！"},
]

static var _global_dialect_cooldown_msec: int = 0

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
var _stagger_timer: float = 0.0
var _flee_timer: float = 0.0
var _down_timer: float = 0.0
var _despawned_waiting_respawn: bool = false
var _home_spawn_pos: Vector3 = Vector3.ZERO
var _flee_origin: Vector3 = Vector3.ZERO
var _hp: float = 100.0
var _max_hp: float = 100.0
var _stuck_timer: float = 0.0
var _last_progress_pos: Vector3 = Vector3.ZERO
var _current_anim: StringName = &"Idle"
var _sim_active: bool = true

var _name_label: Label3D = null
var _speech_label: Label3D = null
var _interact_area: Area3D = null
var _cached_player: Node3D = null
var _voice_player_3d: AudioStreamPlayer3D = null
var _dialect_pool: Array = []
var _dialect_cooldown: float = 0.0
var _bubble_clear_timer: float = 0.0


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
	_setup_dialect_voice()

	if not waypoints.is_empty():
		current_wp_idx = randi() % waypoints.size()
		global_position = waypoints[current_wp_idx]
		_home_spawn_pos = waypoints[0]
		current_wp_idx = (current_wp_idx + 1) % waypoints.size()
	else:
		_home_spawn_pos = global_position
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


func _setup_dialect_voice() -> void:
	_dialect_pool = []
	if resident_id.begins_with("tl_"):
		_dialect_pool = DIALECT_VOICE_TIANLIU
	elif resident_id.begins_with("qd_"):
		_dialect_pool = DIALECT_VOICE_QIAODONG
	if _dialect_pool.is_empty():
		return
	_voice_player_3d = AudioStreamPlayer3D.new()
	_voice_player_3d.name = "DialectVoice3D"
	_voice_player_3d.position = Vector3(0.0, _char_height * 0.85, 0.0)
	_voice_player_3d.unit_size = 5.5
	_voice_player_3d.max_distance = 17.5
	_voice_player_3d.volume_db = -1.0
	_voice_player_3d.bus = "Narration" if AudioServer.get_bus_index("Narration") != -1 else "Master"
	add_child(_voice_player_3d)


func has_dialect_voice() -> bool:
	return not _dialect_pool.is_empty() and _voice_player_3d != null


func play_dialect_voice(forced_idx: int = -1) -> bool:
	if not has_dialect_voice() or not is_inside_tree():
		return false
	var idx := forced_idx if forced_idx >= 0 else (absi(resident_id.hash() + randi()) % _dialect_pool.size())
	idx = idx % _dialect_pool.size()
	var item: Dictionary = _dialect_pool[idx]
	var apath := str(item.get("path", ""))
	if apath.is_empty() or not ResourceLoader.exists(apath):
		return false
	var stream := load(apath) as AudioStream
	if stream == null:
		return false
	_voice_player_3d.stop()
	_voice_player_3d.stream = stream
	_voice_player_3d.play()
	if _speech_label != null:
		_speech_label.text = "🔊 " + str(item.get("text", ""))
		_speech_label.visible = true
		_bubble_clear_timer = 5.2
	_dialect_cooldown = 26.0
	_global_dialect_cooldown_msec = Time.get_ticks_msec() + 7500
	return true


func on_interact() -> void:
	var era := EraController.current_era if EraController != null else "2008"
	if not play_dialect_voice():
		var pool: Array = LINES_2008 if era == "2008" else LINES_2026
		var idx := absi((resident_id + era).hash() + randi() % 3) % pool.size()
		if _speech_label != null:
			_speech_label.text = str(pool[idx])
			_speech_label.visible = true
	state = ResidentState.TALKING
	_talk_timer = 4.6
	_set_anim(&"Interact")


## 响应开放小镇拳头/武器非致命攻击：击退硬直 → 受惊逃跑 / 倒地 6 秒后自动起身恢复（带闪白与周边目击者恐慌）
func on_hit_by_player(from_pos: Vector3, knockback: float = 7.5, damage: float = 24.0, _weapon_name: String = "拳头") -> void:
	if state == ResidentState.KNOCKED_DOWN:
		return
	var away := global_position - from_pos
	away.y = 0.0
	if away.length_squared() < 0.001:
		away = Vector3(1.0, 0.0, 0.0)
	else:
		away = away.normalized()

	_hp -= maxf(1.0, damage)
	_flee_origin = from_pos
	velocity.x = away.x * knockback
	velocity.z = away.z * knockback
	velocity.y = 3.2 if _hp <= 0.0 else 2.2

	# 材质受击闪白（复用 npc_variant.gdshader 原生 hit_flash）+ 压缩弹性反馈
	_trigger_hit_flash(0.20)
	if _visual_root != null:
		var tw := create_tween()
		tw.tween_property(_visual_root, "scale", Vector3(1.12, 0.86, 1.12), 0.05)
		tw.tween_property(_visual_root, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	# GTA 街头连锁反应：惊吓 14m 内周边路人四散奔逃
	_alert_nearby_witnesses(from_pos)

	if _hp <= 0.0:
		state = ResidentState.KNOCKED_DOWN
		_down_timer = 7.5
		_despawned_waiting_respawn = false
		_hp = 0.0
		if _interact_area != null:
			_interact_area.monitorable = false
		if _visual_root != null:
			var roll_sign := 1.0 if randf() > 0.5 else -1.0
			var dtw := create_tween()
			dtw.set_parallel(true)
			dtw.tween_property(_visual_root, "rotation:x", deg_to_rad(-88.0), 0.22).set_ease(Tween.EASE_IN)
			dtw.tween_property(_visual_root, "rotation:z", deg_to_rad(roll_sign * randf_range(6.0, 18.0)), 0.22)
		if _speech_label != null:
			_speech_label.text = "💀 已倒地（掉落物品）"
			_speech_label.visible = true
		_set_anim(&"Idle")
		_spawn_resident_loot()
		return

	var era := EraController.current_era if EraController != null else "2008"
	var pool: Array = FLEE_LINES_2008 if era == "2008" else FLEE_LINES_2026
	if _speech_label != null:
		_speech_label.text = str(pool[randi() % pool.size()])
		_speech_label.visible = true
	state = ResidentState.STAGGERED
	_stagger_timer = 0.34
	_flee_timer = 6.2
	_set_anim(&"Idle")


func alert_panic(from_pos: Vector3) -> void:
	if state == ResidentState.KNOCKED_DOWN or state == ResidentState.STAGGERED or state == ResidentState.FLEEING:
		return
	_flee_origin = from_pos
	state = ResidentState.FLEEING
	_flee_timer = randf_range(4.2, 6.5)
	if _speech_label != null:
		var era := EraController.current_era if EraController != null else "2008"
		_speech_label.text = "快跑！打起来了！" if era == "2008" else "报警啊！有人行凶！"
		_speech_label.visible = true
	_set_anim(&"Walk")


func _spawn_resident_loot() -> void:
	var drop_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree().current_scene != null) else get_parent()
	if drop_parent == null:
		return
	var era := EraController.current_era if EraController != null else "2008"
	var cash_amt := randi_range(6, 18) if era == "2026" else randi_range(3, 10)
	var cash_id := "cash_resident_2026" if era == "2026" else "cash_resident_2008"
	var cash_name := "零钱" if era == "2026" else "硬币零钱"
	LootDropPickup.spawn_drop(drop_parent, global_position, cash_id, cash_name, era, 1, cash_amt, Color(1.0, 0.86, 0.28), "行人掉落的零钱")
	if randf() < 0.72:
		var pool_08 := [
			["orange_soda_08", "橘子汽水", Color(1.0, 0.56, 0.18), "小卖部冰镇橘子汽水"],
			["mung_bean_pop_08", "绿豆冰棍", Color(0.56, 0.88, 0.44), "五毛钱一根的绿豆冰棍"],
			["osmanthus_candy", "桂花糖", Color(0.98, 0.76, 0.42), "甜津津的乡土桂花糖"],
		]
		var pool_26 := [
			["tissue_pack", "随身纸巾", Color(0.92, 0.94, 0.98), "便携小包纸巾"],
			["iced_tea_26", "冰红茶", Color(0.96, 0.62, 0.22), "路边买的一瓶冰红茶"],
			["keychain_26", "乡镇钥匙扣", Color(0.58, 0.82, 0.98), "挂着小铃铛的钥匙扣"],
		]
		var pool := pool_08 if era == "2008" else pool_26
		var pick: Array = pool[randi() % pool.size()]
		LootDropPickup.spawn_drop(drop_parent, global_position, str(pick[0]), str(pick[1]), era, 1, 0, pick[2] as Color, str(pick[3]))


func _respawn_fresh() -> void:
	_despawned_waiting_respawn = false
	_hp = _max_hp
	if _visual_root != null:
		_visual_root.rotation = Vector3.ZERO
	global_position = _home_spawn_pos if not waypoints.is_empty() else global_position
	current_wp_idx = (1 % waypoints.size()) if waypoints.size() >= 2 else 0
	visible = true
	collision_mask = 1
	if _interact_area != null:
		_interact_area.monitorable = true
	if _speech_label != null:
		_speech_label.visible = false
	state = ResidentState.PATROL if waypoints.size() >= 2 else ResidentState.IDLE_PAUSE
	_set_anim(&"Walk" if state == ResidentState.PATROL else &"Idle")


func _alert_nearby_witnesses(from_pos: Vector3) -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group("town_residents"):
		if node == self or not (node is TownResidentNpc):
			continue
		var other := node as TownResidentNpc
		if other.visible and other.global_position.distance_to(global_position) <= 14.0:
			other.alert_panic(from_pos)


func _trigger_hit_flash(duration: float = 0.20) -> void:
	if _materials.is_empty():
		return
	NpcVariantFactory.set_hit_flash(_materials, 1.0)
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: NpcVariantFactory.set_hit_flash(_materials, v), 1.0, 0.0, duration)


func get_hp() -> float:
	return _hp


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

		# 田六村 & 桥东市场行人：玩家走近 6.2m 自动播放真实蕲春方言原声（带单人+全局防重叠冷却）
		if _dialect_cooldown > 0.0:
			_dialect_cooldown = maxf(0.0, _dialect_cooldown - delta)
		if _bubble_clear_timer > 0.0:
			_bubble_clear_timer -= delta
			if _bubble_clear_timer <= 0.0 and state != ResidentState.TALKING and state != ResidentState.KNOCKED_DOWN and state != ResidentState.FLEEING:
				if _speech_label != null:
					_speech_label.visible = false
		if pd <= 6.2 and has_dialect_voice() and _dialect_cooldown <= 0.0 and (state == ResidentState.PATROL or state == ResidentState.IDLE_PAUSE):
			if visible and Time.get_ticks_msec() >= _global_dialect_cooldown_msec:
				play_dialect_voice()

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

		ResidentState.STAGGERED:
			_stagger_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
			if _stagger_timer <= 0.0:
				state = ResidentState.FLEEING
				_set_anim(&"Walk")

		ResidentState.FLEEING:
			_flee_timer -= delta
			var away := global_position - _flee_origin
			away.y = 0.0
			if away.length_squared() < 0.001:
				away = Vector3(1.0, 0.0, 0.0)
			else:
				away = away.normalized()
			var flee_spd := walk_speed * 2.55
			velocity.x = move_toward(velocity.x, away.x * flee_spd, 11.0 * delta)
			velocity.z = move_toward(velocity.z, away.z * flee_spd, 11.0 * delta)
			_turn_toward(global_position + away, delta * 9.0)
			_set_anim(&"Walk")
			if _flee_timer <= 0.0:
				if _speech_label != null:
					_speech_label.visible = false
				state = ResidentState.PATROL if waypoints.size() >= 2 else ResidentState.IDLE_PAUSE

		ResidentState.KNOCKED_DOWN:
			_down_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
			if _down_timer <= 0.0:
				if not _despawned_waiting_respawn:
					# 尸体消失，绝不原地死而复生
					_despawned_waiting_respawn = true
					_down_timer = 14.0
					visible = false
					collision_mask = 0
					if _speech_label != null:
						_speech_label.visible = false
				else:
					# 在出生点重新生成全新路人
					_respawn_fresh()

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
