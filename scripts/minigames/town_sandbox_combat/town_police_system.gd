## 开放小镇 GTA 式通缉追捕、张塝派出所与警车/摩托出警系统（TownPoliceSystem）
##
## 特点：
##   - 非 Autoload；由 TownSandboxCombatPlugin 挂载，零污染探索存档
##   - 在桥东市场街道末尾（qiaodong_east_avenue 尽头，x=168, z=30）构建「张塝派出所」实体地标
##   - 报警后不再贴脸瞬移警察！改为：
##       * 2026 年：派出所派出白蓝警车（红蓝爆闪顶灯 + 警笛）沿路网与张塝大桥疾驰赶来
##       * 2008 年：联动 WantedStarsSystem.report_mischief()，并派出联防摩托车沿路网出警
##   - 警车/摩托驶近玩家 16m 内刹车停下，警员下车徒步追捕（公平速度与 1.15s 压制判定，支持飞车逃脱！）
##   - 通缉期间自动通知 AudioBus 切换紧张追捕背景音乐；消星后撤离并恢复当前场景 BGM
class_name TownPoliceSystem
extends Node3D

signal wanted_changed(stars: int, heat: float, is_evading: bool, status_text: String)
signal player_busted(era: String, title: String, subtitle: String)
signal crime_reported(kind: String, new_stars: int)

const MAX_STARS := 5
const GUARD_GLB := "res://assets/models/npcs/npc_school_guard.glb"
const CAR_GLB := "res://assets/models/vehicles/veh_driving_school_car_2026.glb"
const MOTO_GLB := "res://assets/models/vehicles/veh_motorcycle_2008.glb"
const POLICE_STATION_POS := Vector3(168.0, 0.0, 30.0)

var heat: float = 0.0
var stars: int = 0
var is_evading: bool = false

var _player: CharacterBody3D = null
var _officers: Array[Node3D] = []
var _vehicles: Array[Node3D] = []
var _station_node: Node3D = null
var _road_nav: TownRoadNavigator = null
var _evade_timer: float = 0.0
var _time_since_crime: float = 0.0
var _last_player_pos: Vector3 = Vector3.ZERO
var _has_last_player_pos: bool = false
var _bust_accum: float = 0.0
var _bust_cooldown: float = 0.0
var _spawn_timer: float = 0.0
var _status_refresh_timer: float = 0.0
var _siren_player: AudioStreamPlayer = null
var _siren_stream: AudioStreamWAV = null
var _ambient_patrol: PatrolVehicle = null
var _ambient_patrol_dir: int = 1
var _ambient_patrol_route: PackedVector3Array = PackedVector3Array()
var _era_override: String = ""


class PatrolVehicle extends Node3D:
	var route: PackedVector3Array = PackedVector3Array()
	var wp_idx: int = 0
	var drive_speed: float = 14.0
	var dismounted: bool = false
	var enroute_elapsed: float = 0.0
	var passengers: int = 1
	var is_2026: bool = true
	var beacon_red: MeshInstance3D = null
	var beacon_blue: MeshInstance3D = null
	var beacon_light: OmniLight3D = null
	var blink_phase: float = 0.0

	func setup_vehicle(era: String, p_route: PackedVector3Array, p_passengers: int, idx: int) -> void:
		is_2026 = (era != "2008")
		route = p_route
		passengers = p_passengers
		name = "PatrolVehicle_%d" % idx
		drive_speed = 14.5 if is_2026 else 12.2
		blink_phase = float(idx) * 1.4

		var model_path := PlatformProfile.resolve_model_path(CAR_GLB if is_2026 else MOTO_GLB)
		if not model_path.is_empty():
			var packed := load(model_path) as PackedScene
			if packed != null:
				var inst := packed.instantiate() as Node3D
				if inst != null:
					add_child(inst)
					if is_2026:
						_tint_patrol_car(inst)
		else:
			var fb := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(1.8, 1.4, 4.1) if is_2026 else Vector3(0.7, 1.1, 2.0)
			fb.mesh = bm
			fb.position = Vector3(0.0, bm.size.y * 0.5, 0.0)
			add_child(fb)

		_build_lightbar()
		if not route.is_empty():
			global_position = route[0]

	func _tint_patrol_car(root: Node) -> void:
		for ch in root.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			var src := mi.get_active_material(0)
			if src is StandardMaterial3D:
				var d := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				var nlow := mi.name.to_lower()
				if "wheel" not in nlow and "tire" not in nlow and "glass" not in nlow and "window" not in nlow:
					d.albedo_color = Color(0.88, 0.92, 0.98) if d.albedo_color.get_luminance() > 0.35 else Color(0.12, 0.24, 0.52)
				mi.material_override = d

	func _build_lightbar() -> void:
		var bar_y := 1.62 if is_2026 else 1.25
		var bar_x := 0.36 if is_2026 else 0.14
		var red_mat := StandardMaterial3D.new()
		red_mat.albedo_color = Color(1.0, 0.14, 0.14)
		red_mat.emission_enabled = true
		red_mat.emission = Color(1.0, 0.10, 0.10)
		red_mat.emission_energy_multiplier = 5.5
		red_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var blue_mat := StandardMaterial3D.new()
		blue_mat.albedo_color = Color(0.16, 0.45, 1.0)
		blue_mat.emission_enabled = true
		blue_mat.emission = Color(0.14, 0.45, 1.0)
		blue_mat.emission_energy_multiplier = 5.5
		blue_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var bm := BoxMesh.new()
		bm.size = Vector3(0.42, 0.12, 0.18) if is_2026 else Vector3(0.12, 0.12, 0.12)

		beacon_red = MeshInstance3D.new()
		beacon_red.mesh = bm
		beacon_red.material_override = red_mat
		beacon_red.position = Vector3(-bar_x, bar_y, 0.0)
		add_child(beacon_red)

		beacon_blue = MeshInstance3D.new()
		beacon_blue.mesh = bm
		beacon_blue.material_override = blue_mat
		beacon_blue.position = Vector3(bar_x, bar_y, 0.0)
		add_child(beacon_blue)

		beacon_light = OmniLight3D.new()
		beacon_light.position = Vector3(0.0, bar_y + 0.5, 0.0)
		beacon_light.light_energy = 3.2
		beacon_light.omni_range = 14.0
		beacon_light.shadow_enabled = false
		add_child(beacon_light)

	## 返回是否到达下车距离
	func drive_step(delta: float, player_pos: Vector3) -> bool:
		blink_phase += delta * 12.0
		var red_on := sin(blink_phase) > 0.0
		if beacon_red != null:
			beacon_red.visible = red_on
		if beacon_blue != null:
			beacon_blue.visible = not red_on
		if beacon_light != null:
			beacon_light.light_color = Color(1.0, 0.14, 0.14) if red_on else Color(0.14, 0.46, 1.0)

		if dismounted:
			return false
		enroute_elapsed += delta

		var dist_to_player := Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
		if dist_to_player <= 16.5:
			dismounted = true
			return true

		var target := player_pos
		if wp_idx < route.size():
			target = route[wp_idx]
			if Vector2(target.x - global_position.x, target.z - global_position.z).length() < 4.5:
				wp_idx += 1
				if wp_idx < route.size():
					target = route[wp_idx]
				else:
					target = player_pos

		var delta_pos := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
		var d := delta_pos.length()
		if d > 0.25:
			var dir := delta_pos / d
			var step_dist := minf(d, drive_speed * delta)
			global_position.x += dir.x * step_dist
			global_position.z += dir.z * step_dist
			global_position.y = TownRoadNavigator.eval_road_y(global_position)
			var target_yaw := atan2(-dir.x, -dir.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 5.2))
		return false


class PoliceOfficer extends CharacterBody3D:
	var owner_sys: TownPoliceSystem = null
	var visual_root: Node3D = null
	var playback: Variant = null
	var current_anim: StringName = &"Idle"
	var beacon_red: MeshInstance3D = null
	var beacon_blue: MeshInstance3D = null
	var beacon_light: OmniLight3D = null
	var alert_label: Label3D = null
	var mats: Array = []
	var hp: float = 95.0
	var max_hp: float = 95.0
	var state: String = "chase" # chase / stagger / down / stand_down
	var is_dead: bool = false
	var despawn_started: bool = false
	var state_timer: float = 0.0
	var bark_timer: float = 0.0
	var is_2026: bool = true
	var chase_speed: float = 3.2
	var blink_phase: float = 0.0

	func setup_officer(sys: TownPoliceSystem, era: String, idx: int) -> void:
		owner_sys = sys
		is_2026 = (era != "2008")
		name = "PoliceOfficer_%d" % idx
		collision_layer = 0
		collision_mask = 1
		floor_max_angle = deg_to_rad(46.0)
		floor_snap_length = 0.25
		add_to_group("town_police")
		blink_phase = float(idx) * 1.7

		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.28
		cap.height = 1.68
		cs.shape = cap
		cs.position = Vector3(0.0, 0.84, 0.0)
		add_child(cs)

		visual_root = Node3D.new()
		visual_root.name = "VisualRoot"
		add_child(visual_root)

		_build_model()
		_build_beacons_and_label()

	func _build_model() -> void:
		var loaded_ok := false
		if is_2026 and ResourceLoader.exists(GUARD_GLB):
			var packed := load(GUARD_GLB) as PackedScene
			if packed != null:
				var inst := packed.instantiate() as Node3D
				if inst != null:
					visual_root.add_child(inst)
					_tint_guard_police(inst)
					var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
					if ap == null:
						for c in inst.find_children("*", "AnimationPlayer", true, false):
							ap = c as AnimationPlayer
							break
					if ap != null:
						var tree_info := NpcVariantFactory._setup_animation_tree(inst, ap, "police")
						playback = tree_info.get("playback")
						var skel := inst.find_child("Skeleton3D", true, false) as Skeleton3D
						if skel == null:
							for c in inst.find_children("*", "Skeleton3D", true, false):
								skel = c as Skeleton3D
								break
						var at := tree_info.get("anim_tree") as AnimationTree
						if at != null and skel != null:
							NpcVariantFactory.attach_natural_arm_relax(at, skel)
					loaded_ok = true

		if not loaded_ok:
			var recipe := NpcVariantFactory.build_random_recipe(absi(name.hash()), ["uncle" if not is_2026 else "youth_male"], false)
			if is_2026:
				recipe["upper_tint"] = Color(0.10, 0.20, 0.42)
				recipe["upper_blend"] = 0.92
				recipe["lower_tint"] = Color(0.07, 0.12, 0.24)
				recipe["lower_blend"] = 0.92
				recipe["accessory"] = "cap"
			else:
				recipe["upper_tint"] = Color(0.32, 0.40, 0.28)
				recipe["upper_blend"] = 0.85
				recipe["accessory"] = "cap"
			var built := NpcVariantFactory.instantiate_variant(recipe, name)
			if bool(built.get("ok", false)):
				visual_root.add_child(built["root"] as Node3D)
				playback = built.get("playback")
				mats = built.get("materials", [])
			else:
				var fb := MeshInstance3D.new()
				var cm := CapsuleMesh.new()
				cm.radius = 0.24
				cm.height = 1.65
				fb.mesh = cm
				fb.position = Vector3(0.0, 0.82, 0.0)
				visual_root.add_child(fb)

	func _tint_guard_police(root: Node) -> void:
		for ch in root.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			var src := mi.get_active_material(0)
			if src is StandardMaterial3D:
				var d := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				if "head" not in mi.name.to_lower():
					d.albedo_color = Color(0.42, 0.56, 0.82)
				mi.material_override = d
				mats.append(d)

	func _build_beacons_and_label() -> void:
		var red_mat := StandardMaterial3D.new()
		red_mat.albedo_color = Color(1.0, 0.16, 0.16)
		red_mat.emission_enabled = true
		red_mat.emission = Color(1.0, 0.12, 0.12)
		red_mat.emission_energy_multiplier = 4.2
		red_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var blue_mat := StandardMaterial3D.new()
		blue_mat.albedo_color = Color(0.18, 0.45, 1.0)
		blue_mat.emission_enabled = true
		blue_mat.emission = Color(0.16, 0.48, 1.0)
		blue_mat.emission_energy_multiplier = 4.2
		blue_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var s := SphereMesh.new()
		s.radius = 0.042
		s.height = 0.084

		beacon_red = MeshInstance3D.new()
		beacon_red.mesh = s
		beacon_red.material_override = red_mat
		beacon_red.position = Vector3(-0.15, 1.46, 0.04)
		beacon_red.visible = is_2026
		add_child(beacon_red)

		beacon_blue = MeshInstance3D.new()
		beacon_blue.mesh = s
		beacon_blue.material_override = blue_mat
		beacon_blue.position = Vector3(0.15, 1.46, 0.04)
		beacon_blue.visible = is_2026
		add_child(beacon_blue)

		if is_2026 and not PlatformProfile.is_mobile():
			beacon_light = OmniLight3D.new()
			beacon_light.position = Vector3(0.0, 1.9, 0.0)
			beacon_light.light_energy = 2.0
			beacon_light.omni_range = 7.5
			beacon_light.shadow_enabled = false
			beacon_light.light_color = Color(1.0, 0.18, 0.18)
			add_child(beacon_light)

		alert_label = Label3D.new()
		alert_label.text = "民警 · 站住！" if is_2026 else "联防队 · 别跑！"
		alert_label.position = Vector3(0.0, 2.08, 0.0)
		alert_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		alert_label.font_size = 44
		alert_label.pixel_size = 0.0026
		alert_label.outline_size = 6
		alert_label.modulate = Color(0.45, 0.78, 1.0, 1.0) if is_2026 else Color(1.0, 0.80, 0.32, 1.0)
		alert_label.outline_modulate = Color(0.04, 0.06, 0.12, 0.90)
		add_child(alert_label)

	func on_hit_by_player(from_pos: Vector3, knockback: float = 8.0, damage: float = 24.0, _weapon_name: String = "拳头") -> void:
		if is_dead or state == "down":
			return
		var away := global_position - from_pos
		away.y = 0.0
		away = away.normalized() if away.length_squared() > 0.001 else Vector3.RIGHT
		hp -= maxf(1.0, damage)
		velocity.x = away.x * knockback * 0.85
		velocity.z = away.z * knockback * 0.85
		velocity.y = 2.4

		if not mats.is_empty():
			if mats[0] is ShaderMaterial:
				NpcVariantFactory.set_hit_flash(mats, 1.0)
				var tw := create_tween()
				tw.tween_method(func(v: float) -> void: NpcVariantFactory.set_hit_flash(mats, v), 1.0, 0.0, 0.18)
			elif mats[0] is StandardMaterial3D:
				for m in mats:
					if m is StandardMaterial3D:
						var sm := m as StandardMaterial3D
						sm.emission_enabled = true
						sm.emission = Color(1.0, 0.65, 0.45)
						sm.emission_energy_multiplier = 1.6
				var tw2 := create_tween()
				tw2.tween_interval(0.14)
				tw2.tween_callback(func() -> void:
					for m in mats:
						if is_instance_valid(m) and m is StandardMaterial3D:
							(m as StandardMaterial3D).emission_enabled = false
				)

		if hp <= 0.0:
			is_dead = true
			state = "down"
			state_timer = 7.5
			hp = 0.0
			remove_from_group("town_police")
			if beacon_red != null:
				beacon_red.visible = false
			if beacon_blue != null:
				beacon_blue.visible = false
			if beacon_light != null:
				beacon_light.visible = false
			if visual_root != null:
				var dtw := create_tween()
				dtw.tween_property(visual_root, "rotation:x", deg_to_rad(-88.0), 0.22)
			if alert_label != null:
				alert_label.text = "💀 已倒地（掉落物品）" if is_2026 else "💀 倒地（掉落物品）"
			_set_anim(&"Idle")
			_spawn_police_loot()
		else:
			state = "stagger"
			state_timer = 0.34
			if alert_label != null:
				alert_label.text = "竟敢袭警！" if is_2026 else "还敢还手！"
			_set_anim(&"Idle")

		if owner_sys != null:
			owner_sys.report_crime("assault_police", 22.0)

	func _spawn_police_loot() -> void:
		var drop_parent: Node = get_tree().current_scene if (is_inside_tree() and get_tree().current_scene != null) else get_parent()
		if drop_parent == null:
			return
		var era := "2026" if is_2026 else "2008"
		var cash_amt := randi_range(18, 42) if is_2026 else randi_range(8, 22)
		var cash_id := "cash_police_2026" if is_2026 else "cash_police_2008"
		var cash_name := "零钱" if is_2026 else "零花硬币"
		LootDropPickup.spawn_drop(drop_parent, global_position, cash_id, cash_name, era, 1, cash_amt, Color(1.0, 0.84, 0.24), "执法人员掉落的零钱")
		var gear_pool := [
			["med_bandage", "急救绷带", Color(0.95, 0.42, 0.42), "救急包扎用绷带"],
			["spare_ammo_box", "备用弹匣", Color(0.45, 0.78, 1.0), "执勤备用弹药盒"],
			["police_whistle", "警用哨子", Color(0.75, 0.88, 1.0), "响亮的金属哨子"],
			["thermos_cup", "老式保温杯", Color(0.62, 0.80, 0.96), "泡着浓茶的保温杯"],
		]
		var pick: Array = gear_pool[randi() % gear_pool.size()]
		LootDropPickup.spawn_drop(drop_parent, global_position, str(pick[0]), str(pick[1]), era, 1, 0, pick[2] as Color, str(pick[3]))

	func _set_anim(anim_name: StringName) -> void:
		if current_anim == anim_name:
			return
		current_anim = anim_name
		if playback != null:
			playback.travel(anim_name)

	func update_officer(delta: float, target_pos: Vector3, desired_chase: bool, speed_val: float) -> float:
		chase_speed = speed_val
		blink_phase += delta * 11.0
		if is_2026:
			var red_on := sin(blink_phase) > 0.0
			if beacon_red != null:
				beacon_red.visible = red_on and desired_chase
			if beacon_blue != null:
				beacon_blue.visible = (not red_on) and desired_chase
			if beacon_light != null:
				beacon_light.visible = desired_chase
				beacon_light.light_color = Color(1.0, 0.16, 0.16) if red_on else Color(0.18, 0.48, 1.0)

		var dist := Vector2(target_pos.x - global_position.x, target_pos.z - global_position.z).length()
		bark_timer -= delta
		if bark_timer <= 0.0 and state == "chase":
			bark_timer = randf_range(3.6, 5.8)
			if alert_label != null:
				var barks_26 := ["派出所民警！不许动！", "放下武器！抱头蹲下！", "请求支援！嫌犯在逃！", "站住！别想跑！"]
				var barks_08 := ["联防队！站住！", "小兔崽子别跑！", "再跑喊你爸来了！", "把家伙放下！"]
				var pool := barks_26 if is_2026 else barks_08
				alert_label.text = pool[randi() % pool.size()]

		match state:
			"stagger":
				state_timer -= delta
				velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
				if state_timer <= 0.0:
					state = "chase" if desired_chase else "stand_down"
			"down":
				state_timer -= delta
				velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
				if state_timer <= 0.0 and not despawn_started:
					despawn_started = true
					if visual_root != null:
						var ftw := create_tween()
						ftw.tween_property(visual_root, "position:y", -0.55, 0.45)
						ftw.tween_callback(queue_free)
					else:
						queue_free()
			"stand_down":
				velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
				_set_anim(&"Idle")
			_:
				if not desired_chase:
					state = "stand_down"
				else:
					var dir := Vector3(target_pos.x - global_position.x, 0.0, target_pos.z - global_position.z)
					if dir.length_squared() > 0.04:
						dir = dir.normalized()
						velocity.x = move_toward(velocity.x, dir.x * chase_speed, 9.5 * delta)
						velocity.z = move_toward(velocity.z, dir.z * chase_speed, 9.5 * delta)
						if visual_root != null:
							var target_yaw := atan2(dir.x, dir.z)
							visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, minf(1.0, delta * 9.0))
						_set_anim(&"Run" if chase_speed > 2.8 else &"Walk")
					else:
						velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
						velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
						_set_anim(&"Idle")

		if not is_on_floor():
			velocity.y -= 9.8 * delta
		else:
			velocity.y = 0.0
		move_and_slide()
		return dist


func setup(player_ref: CharacterBody3D) -> void:
	_player = player_ref
	_road_nav = TownRoadNavigator.new()
	_road_nav.build_from_json("res://data/town_chunks.json")
	_ensure_siren()
	_build_police_station()
	_setup_ambient_patrol()


func _setup_ambient_patrol() -> void:
	if _ambient_patrol != null or not is_inside_tree() or _road_nav == null:
		return
	var route := _road_nav.compute_route(POLICE_STATION_POS, Vector3(-48.0, 0.0, -340.0))
	if route.size() < 2:
		return
	_ambient_patrol_route = route
	_ambient_patrol = PatrolVehicle.new()
	_ambient_patrol.name = "AmbientPatrolCruiser"
	add_child(_ambient_patrol)
	_ambient_patrol.setup_vehicle("2026", route, 1, 99)
	_ambient_patrol.drive_speed = 7.2
	_ambient_patrol.global_position = route[mini(2, route.size() - 1)]
	_ambient_patrol.visible = (_get_era() == "2026")


func _play_dismount_sfx() -> void:
	# 急刹 + 车门重摔（复用现有合成音与音高变化，零额外外部体积）
	CombatSfxSynth.play("dodge_whoosh", -6.0, 0.52)
	CombatSfxSynth.play("boss_wall_stun", -8.0, 1.38)


func _add_station_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, with_col: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	if with_col:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		cs.position = pos
		sb.add_child(cs)
		parent.add_child(sb)
	return mi


const POLICE_STATION_GLB := "res://assets/models/buildings/bldg_police_station_2026.glb"


func _build_police_station() -> void:
	if _station_node != null or not is_inside_tree():
		return
	_station_node = Node3D.new()
	_station_node.name = "ZhangbangPoliceStation"
	_station_node.position = POLICE_STATION_POS
	_station_node.rotation.y = deg_to_rad(-96.0)
	add_child(_station_node)

	var apron_mat := StandardMaterial3D.new()
	apron_mat.albedo_color = Color(0.62, 0.63, 0.62)
	apron_mat.roughness = 0.92
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.92, 0.78, 0.24)
	line_mat.roughness = 0.85

	# 1. 水泥硬化前坪与执勤车位画线
	_add_station_box(_station_node, Vector3(19.5, 0.12, 12.0), Vector3(0.0, 0.06, -1.8), apron_mat)
	for lx in [-5.8, -3.2]:
		_add_station_box(_station_node, Vector3(0.14, 0.02, 4.8), Vector3(lx, 0.13, 1.1), line_mat)
	_add_station_box(_station_node, Vector3(2.74, 0.02, 0.14), Vector3(-4.5, 0.13, -1.2), line_mat)

	# 2. 挂载精修混元 3D 2026 张塝派出所小楼（若缺失则回退至程序化块体）
	var loaded_glb := false
	var spack := PlatformProfile.load_model_scene(POLICE_STATION_GLB)
	if true:
		if spack != null:
			var sinst := spack.instantiate() as Node3D
			if sinst != null:
				sinst.name = "PoliceStationModel2026"
				sinst.position = Vector3(0.0, 0.12, -8.4)
				_station_node.add_child(sinst)
				# 主体静态碰撞体
				var col_body := StaticBody3D.new()
				col_body.name = "PoliceStationCollider"
				col_body.collision_layer = 1
				col_body.collision_mask = 0
				var csh := CollisionShape3D.new()
				var bx := BoxShape3D.new()
				bx.size = Vector3(17.2, 7.6, 8.6)
				csh.shape = bx
				csh.position = Vector3(0.0, 3.8, -8.4)
				col_body.add_child(csh)
				_station_node.add_child(col_body)
				# 直接在建筑自带的深蓝门厅雨棚额枋上贴字（不叠加多余蓝底方块）
				var sign_lbl := Label3D.new()
				sign_lbl.text = "张塝派出所"
				sign_lbl.position = Vector3(0.0, 3.53, -3.08)
				sign_lbl.font_size = 72
				sign_lbl.pixel_size = 0.0062
				sign_lbl.outline_size = 6
				sign_lbl.modulate = Color(0.98, 0.99, 1.0)
				sign_lbl.outline_modulate = Color(0.04, 0.12, 0.30, 0.85)
				if ResourceLoader.exists("res://assets/fonts/SourceHanSerifSC-Heavy.ttf"):
					var serif := load("res://assets/fonts/SourceHanSerifSC-Heavy.ttf") as Font
					if serif != null:
						sign_lbl.font = serif
				_station_node.add_child(sign_lbl)
				loaded_glb = true

	if not loaded_glb:
		var wall_mat := StandardMaterial3D.new()
		wall_mat.albedo_color = Color(0.92, 0.93, 0.95)
		wall_mat.roughness = 0.78
		var plinth_mat := StandardMaterial3D.new()
		plinth_mat.albedo_color = Color(0.36, 0.39, 0.44)
		plinth_mat.roughness = 0.88
		var blue_trim := StandardMaterial3D.new()
		blue_trim.albedo_color = Color(0.08, 0.25, 0.60)
		blue_trim.roughness = 0.44
		_add_station_box(_station_node, Vector3(14.0, 7.2, 7.8), Vector3(0.0, 3.6, -7.8), wall_mat, true)
		_add_station_box(_station_node, Vector3(14.2, 1.05, 8.0), Vector3(0.0, 0.55, -7.8), plinth_mat)
		_add_station_box(_station_node, Vector3(14.4, 1.38, 0.36), Vector3(0.0, 4.15, -3.76), blue_trim)
		var fb_lbl := Label3D.new()
		fb_lbl.text = "张 塝 派 出 所"
		fb_lbl.position = Vector3(0.0, 4.16, -3.48)
		fb_lbl.font_size = 82
		fb_lbl.pixel_size = 0.013
		fb_lbl.outline_size = 10
		fb_lbl.modulate = Color(1.0, 1.0, 1.0)
		fb_lbl.outline_modulate = Color(0.04, 0.12, 0.32)
		_station_node.add_child(fb_lbl)

	# 3. 门厅两侧红蓝警示壁灯（精致小尺寸，贴合雨棚两端）
	for side_x in [-2.05, 2.05]:
		var lamp := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.09
		sp.height = 0.18
		lamp.mesh = sp
		lamp.position = Vector3(side_x, 3.53, -3.08)
		var lmat := StandardMaterial3D.new()
		lmat.albedo_color = Color(1.0, 0.18, 0.18) if side_x < 0.0 else Color(0.18, 0.50, 1.0)
		lmat.emission_enabled = true
		lmat.emission = lmat.albedo_color
		lmat.emission_energy_multiplier = 3.6
		lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lamp.material_override = lmat
		_station_node.add_child(lamp)

	# 4. 执勤车位常驻备用警车
	var cpack := PlatformProfile.load_model_scene(CAR_GLB)
	if true:
		if cpack != null:
			var parked := cpack.instantiate() as Node3D
			if parked != null:
				parked.name = "ParkedCruiser"
				parked.position = Vector3(-4.5, 0.12, 1.1)
				parked.rotation.y = deg_to_rad(180.0)
				_station_node.add_child(parked)
				for ch in parked.find_children("*", "MeshInstance3D", true, false):
					var mi := ch as MeshInstance3D
					var src := mi.get_active_material(0)
					if src is StandardMaterial3D:
						var d := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
						var nlow := mi.name.to_lower()
						if "wheel" not in nlow and "tire" not in nlow and "glass" not in nlow and "window" not in nlow:
							d.albedo_color = Color(0.88, 0.92, 0.98) if d.albedo_color.get_luminance() > 0.35 else Color(0.12, 0.24, 0.52)
						mi.material_override = d
				var bar_r := StandardMaterial3D.new()
				bar_r.albedo_color = Color(1.0, 0.16, 0.16)
				bar_r.emission_enabled = true
				bar_r.emission = bar_r.albedo_color
				bar_r.emission_energy_multiplier = 2.6
				var bar_b := StandardMaterial3D.new()
				bar_b.albedo_color = Color(0.16, 0.45, 1.0)
				bar_b.emission_enabled = true
				bar_b.emission = bar_b.albedo_color
				bar_b.emission_energy_multiplier = 2.6
				_add_station_box(parked, Vector3(0.42, 0.12, 0.18), Vector3(-0.34, 1.62, 0.0), bar_r)
				_add_station_box(parked, Vector3(0.42, 0.12, 0.18), Vector3(0.34, 1.62, 0.0), bar_b)


func set_era_override(era: String) -> void:
	_era_override = era


func _get_era() -> String:
	if not _era_override.is_empty():
		return _era_override
	return EraController.current_era if EraController != null else "2026"


func _ensure_siren() -> void:
	if _siren_player != null or not is_inside_tree():
		return
	if _siren_stream == null:
		_siren_stream = _build_siren_wav()
	_siren_player = AudioStreamPlayer.new()
	_siren_player.name = "PoliceSirenPlayer"
	_siren_player.stream = _siren_stream
	_siren_player.volume_db = -20.0
	if AudioBus != null:
		_siren_player.bus = AudioBus.BUS_AMBIENCE
	add_child(_siren_player)


func _build_siren_wav() -> AudioStreamWAV:
	var sr := 16000
	var dur := 1.6
	var n := int(sr * dur)
	var buf := PackedByteArray()
	buf.resize(n * 2)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var lfo := 0.5 - 0.5 * cos(TAU * t / dur)
		var freq := lerpf(620.0, 980.0, lfo)
		phase += TAU * freq / float(sr)
		var s := sin(phase) * 0.42 + sin(phase * 2.0) * 0.14
		buf.encode_s16(i * 2, int(roundf(clampf(s * 0.85, -1.0, 1.0) * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = buf
	return wav


func report_crime(kind: String, heat_add: float = 24.0) -> int:
	heat = clampf(heat + heat_add, 0.0, 100.0)
	_evade_timer = 0.0
	_time_since_crime = 0.0
	is_evading = false
	var prev_stars := stars
	stars = _compute_stars(heat)
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed_clear):
		EraController.era_changed.connect(_on_era_changed_clear)

	if _get_era() == "2008" and is_inside_tree():
		var scene := get_tree().current_scene
		var ws := scene.find_child("WantedStarsSystem", true, false) if scene != null else null
		if ws != null and ws.has_method("report_mischief"):
			ws.call("report_mischief", kind, heat_add)

	if stars > prev_stars and is_inside_tree():
		if prev_stars == 0:
			_notify_dispatch()
		_dispatch_units_if_needed()
		if AudioBus != null and AudioBus.has_method("ensure_bgm_for_context"):
			AudioBus.call("ensure_bgm_for_context", _get_era(), _get_hour(), true)

	crime_reported.emit(kind, stars)
	wanted_changed.emit(stars, heat, is_evading, _get_status_text())
	return stars


func _notify_dispatch() -> void:
	var scene := get_tree().current_scene
	var hud := scene.get_node_or_null("HUD") if scene != null else null
	if hud != null and hud.has_method("show_toast"):
		var msg := "群众已报警！张塝派出所警车正从桥东街道尽头出发" if _get_era() == "2026" else "有人喊联防队了！摩托车正从桥东街道尽头赶来"
		hud.call("show_toast", msg, 3.2)


func _compute_stars(val: float) -> int:
	if val >= 92.0: return 5
	if val >= 78.0: return 4
	if val >= 58.0: return 3
	if val >= 35.0: return 2
	if val >= 15.0: return 1
	return 0


func _desired_vehicle_count() -> int:
	if stars >= 4: return 2
	if stars >= 1: return 1
	return 0


func _desired_officer_count() -> int:
	if stars >= 4: return 4
	if stars == 3: return 3
	if stars == 2: return 2
	if stars == 1: return 1
	return 0


## 公平的徒步追击速度（玩家走 2.85 / 冲刺 4.55 / 开车 18.0，确保有真实逃脱与绕巷博弈！）
func _get_chase_speed() -> float:
	match stars:
		1: return 2.85
		2: return 3.25
		3: return 3.65
		4: return 4.00
		5: return 4.30
		_: return 2.6


func _get_status_text() -> String:
	var era := _get_era()
	if stars <= 0:
		return ""
	if is_evading:
		var remain_s := maxi(1, int(ceilf(heat / 11.5)))
		return "正在甩掉追捕 · 约%ds消星 (F9退出)" % remain_s
	var nearest_veh := _get_nearest_enroute_vehicle_dist()
	if nearest_veh < INF:
		var vlabel := "派出所警车赶来中" if era == "2026" else "联防摩托赶来中"
		return "%s · %dm (F9/切年代退出)" % [vlabel, int(roundf(nearest_veh))]
	if era == "2026":
		match stars:
			1: return "治安警报 · 民警追捕 (F9退出)"
			2: return "二级追捕 · 警笛拉响 (F9退出)"
			3: return "三级通缉 · 包抄拦截 (F9退出)"
			4: return "四级警戒 · 全镇搜捕 (F9退出)"
			_: return "五级通缉 · 远离/切年代/F9退出"
	else:
		match stars:
			1: return "邻里报警 · 联防出动 (F9退出)"
			2: return "二级追击 · 联防围堵 (F9退出)"
			3: return "三级告状 · 围堵村口 (F9退出)"
			_: return "五星联防 · 远离/切年代/F9退出"


func _get_nearest_enroute_vehicle_dist() -> float:
	if _player == null or not is_instance_valid(_player):
		return INF
	var best := INF
	for vn in _vehicles:
		var v := vn as PatrolVehicle
		if v != null and is_instance_valid(v) and not v.dismounted:
			var d := Vector2(v.global_position.x - _player.global_position.x, v.global_position.z - _player.global_position.z).length()
			best = minf(best, d)
	return best


func clear_wanted() -> void:
	heat = 0.0
	stars = 0
	is_evading = false
	_bust_accum = 0.0
	_evade_timer = 0.0
	_time_since_crime = 0.0
	for off in _officers:
		if is_instance_valid(off):
			off.queue_free()
	_officers.clear()
	for veh in _vehicles:
		if is_instance_valid(veh):
			veh.queue_free()
	_vehicles.clear()
	_stop_siren()
	# 2008 年同步清空联防/熊孩子星级，避免双通缉面板残留一直闪星
	if is_inside_tree() and get_tree().current_scene != null:
		var ws := get_tree().current_scene.find_child("WantedStarsSystem", true, false)
		if ws != null and ws.has_method("enter_safe_zone") and int(ws.get("stars")) > 0:
			ws.call("enter_safe_zone", "grandma_house")
	if AudioBus != null and AudioBus.has_method("ensure_bgm_for_context"):
		AudioBus.call("ensure_bgm_for_context", _get_era(), _get_hour(), false)
	wanted_changed.emit(0, 0.0, false, "")


func _on_era_changed_clear(_new_era: String) -> void:
	if stars > 0:
		clear_wanted()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_F9:
			var has_ws_stars := false
			if is_inside_tree() and get_tree().current_scene != null:
				var ws := get_tree().current_scene.find_child("WantedStarsSystem", true, false)
				if ws != null and int(ws.get("stars")) > 0:
					has_ws_stars = true
			if stars > 0 or has_ws_stars:
				exit_wanted_voluntarily()
				get_viewport().set_input_as_handled()


func exit_wanted_voluntarily() -> void:
	var has_ws_stars := false
	if is_inside_tree() and get_tree().current_scene != null:
		var ws := get_tree().current_scene.find_child("WantedStarsSystem", true, false)
		if ws != null and int(ws.get("stars")) > 0:
			has_ws_stars = true
	if stars <= 0 and not has_ws_stars:
		return
	clear_wanted()
	if is_inside_tree() and get_tree().current_scene != null:
		var hud := get_tree().current_scene.get_node_or_null("HUD")
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "已退出联防/警方通缉标记，恢复自由探索！", 2.4)


func get_active_officer_count() -> int:
	var c := 0
	for o in _officers:
		var off := o as PoliceOfficer
		if off != null and is_instance_valid(off) and not off.is_dead:
			c += 1
	return c


func get_active_vehicle_count() -> int:
	var c := 0
	for v in _vehicles:
		if is_instance_valid(v):
			c += 1
	return c


func _stop_siren() -> void:
	if _siren_player != null and _siren_player.playing:
		_siren_player.stop()


func _dispatch_units_if_needed() -> void:
	if _player == null or not is_instance_valid(_player) or not is_inside_tree():
		return
	_vehicles = _vehicles.filter(func(n: Node3D) -> bool: return is_instance_valid(n))
	_officers = _officers.filter(func(n: Node3D) -> bool: return is_instance_valid(n))

	var alive_officers := get_active_officer_count()
	var enroute_now := 0
	for vn in _vehicles:
		var vp := vn as PatrolVehicle
		if vp != null and not vp.dismounted:
			enroute_now += 1

	# 若已到场的空警车堵住了名额而存活警力不足，退场最旧的空车以派发新援
	var need_veh := _desired_vehicle_count()
	if alive_officers < _desired_officer_count() and enroute_now == 0:
		for i in range(_vehicles.size() - 1, -1, -1):
			var old_v := _vehicles[i] as PatrolVehicle
			if old_v != null and old_v.dismounted:
				old_v.queue_free()
				_vehicles.remove_at(i)
				break

	var active_veh_count := _vehicles.size()
	while active_veh_count < need_veh or (alive_officers < _desired_officer_count() and enroute_now == 0):
		var idx := active_veh_count + 1
		var pv := PatrolVehicle.new()
		var start_pos := POLICE_STATION_POS
		if idx >= 2:
			# 4★–5★ 增援从西侧田六村方向夹击包抄
			start_pos = Vector3(-68.0, 0.0, -180.0)
		var route := PackedVector3Array()
		if _road_nav != null:
			route = _road_nav.compute_route(start_pos, _player.global_position)
		if route.is_empty():
			route.append(start_pos)
			route.append(_player.global_position)
		var passengers := mini(2, maxi(1, _desired_officer_count() - alive_officers))
		add_child(pv)
		pv.setup_vehicle(_get_era(), route, passengers, idx)
		pv.global_position = start_pos + Vector3(0.0, 0.05, float(idx - 1) * 4.5)
		_vehicles.append(pv)
		active_veh_count += 1
		enroute_now += 1
		if alive_officers + passengers >= _desired_officer_count():
			break


func _dismount_officers_from_vehicle(pv: PatrolVehicle) -> void:
	_play_dismount_sfx()
	var to_spawn := mini(pv.passengers, maxi(1, _desired_officer_count() - get_active_officer_count()))
	for i in range(to_spawn):
		var off := PoliceOfficer.new()
		off.setup_officer(self, _get_era(), _officers.size() + 1)
		add_child(off)
		var side_off := Vector3(1.8 if i % 2 == 0 else -1.8, 0.15, 0.5)
		off.global_position = pv.global_position + side_off
		_officers.append(off)
	var scene := get_tree().current_scene
	var hud := scene.get_node_or_null("HUD") if scene != null else null
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "警车已抵达！民警下车追捕中！" if _get_era() == "2026" else "联防队员下车追过来了！", 2.6)


func _physics_process(delta: float) -> void:
	if _bust_cooldown > 0.0:
		_bust_cooldown = maxf(0.0, _bust_cooldown - delta)
	if stars <= 0 or _player == null or not is_instance_valid(_player):
		_stop_siren()
		_update_ambient_patrol(delta)
		return
	if _ambient_patrol != null and is_instance_valid(_ambient_patrol):
		_ambient_patrol.visible = false

	_officers = _officers.filter(func(n: Node3D) -> bool: return is_instance_valid(n))
	_vehicles = _vehicles.filter(func(n: Node3D) -> bool: return is_instance_valid(n))

	var player_pos := _player.global_position
	var player_swimming: bool = (_player.get("is_swimming") == true)
	var player_flying: bool = (_player.get("is_flying") == true)
	_time_since_crime += delta

	# 检测玩家跨区传送（单帧位移 > 35m）自动脱离当前追捕
	if _has_last_player_pos and Vector2(player_pos.x - _last_player_pos.x, player_pos.z - _last_player_pos.z).length() > 35.0:
		_last_player_pos = player_pos
		clear_wanted()
		return
	_last_player_pos = player_pos
	_has_last_player_pos = true

	# 驱动出警警车/摩托沿路网赶往现场（超过 22s 无法抵达自动撤销，杜绝 5★ 永久卡死！）
	var enroute_count := 0
	var near_vehicle := false
	for i in range(_vehicles.size() - 1, -1, -1):
		var pv := _vehicles[i] as PatrolVehicle
		if pv == null:
			continue
		if not pv.dismounted:
			if pv.enroute_elapsed > 22.0:
				pv.queue_free()
				_vehicles.remove_at(i)
				continue
			enroute_count += 1
			if Vector2(pv.global_position.x - player_pos.x, pv.global_position.z - player_pos.z).length() <= 45.0:
				near_vehicle = true
		var arrived := pv.drive_step(delta, player_pos)
		if arrived:
			_dismount_officers_from_vehicle(pv)

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = 5.0
		# 12s 无新犯罪或已进入甩脱态后不再无限增援，避免 5★ 死循环
		if not is_evading and _time_since_crime < 12.0 and enroute_count == 0 and get_active_officer_count() < _desired_officer_count():
			_dispatch_units_if_needed()

	# 警笛音效随距离变化（警车出动中或 2★+ 时响起）
	var nearest_veh := _get_nearest_enroute_vehicle_dist()
	if _get_era() == "2026" and (enroute_count > 0 or stars >= 2) and is_inside_tree():
		_ensure_siren()
		if _siren_player != null:
			if not _siren_player.playing:
				_siren_player.play()
			var dist_factor := 1.0 - clampf((nearest_veh - 25.0) / 170.0, 0.0, 0.72) if nearest_veh < INF else 1.0
			var target_db := lerpf(-28.0, -13.0 if stars <= 2 else -10.0, dist_factor)
			if is_evading:
				target_db -= 8.0
			_siren_player.volume_db = lerpf(_siren_player.volume_db, target_db, minf(1.0, delta * 3.0))
	else:
		_stop_siren()

	var closest_dist := INF
	var active_near := near_vehicle
	var spd := _get_chase_speed()
	for n in _officers:
		var off := n as PoliceOfficer
		if off == null:
			continue
		var d := off.update_officer(delta, player_pos, not player_flying, spd)
		if off.state == "chase":
			closest_dist = minf(closest_dist, d)
			if d <= 32.0:
				active_near = true

	_status_refresh_timer -= delta
	if _status_refresh_timer <= 0.0:
		_status_refresh_timer = 0.65
		wanted_changed.emit(stars, heat, is_evading, _get_status_text())

	# 只要警员距离 > 32m 且无 45m 内警车、或下水/起飞、或停手超过 30s → 进入消星阶段，绝不永久标记！
	var now_evading := (not active_near) or player_swimming or player_flying or (_time_since_crime >= 30.0)
	if now_evading != is_evading:
		is_evading = now_evading
		wanted_changed.emit(stars, heat, is_evading, _get_status_text())

	if is_evading:
		_evade_timer += delta
		if _evade_timer >= 2.8:
			var prev := stars
			heat = maxf(0.0, heat - 11.5 * delta)
			stars = _compute_stars(heat)
			if stars <= 0:
				clear_wanted()
				var scene := get_tree().current_scene
				var hud := scene.get_node_or_null("HUD") if scene != null else null
				if hud != null and hud.has_method("show_toast"):
					hud.call("show_toast", "已成功甩掉追捕，通缉解除！", 2.8)
				return
			elif stars != prev:
				wanted_changed.emit(stars, heat, is_evading, _get_status_text())
	else:
		_evade_timer = 0.0

	# GTA 被制服（BUSTED）：更公平的 1.15s / 1.60m 压制窗口
	if not player_flying and not player_swimming and closest_dist <= 1.60 and _bust_cooldown <= 0.0:
		_bust_accum += delta
		if _bust_accum >= 1.15:
			_trigger_bust()
	else:
		_bust_accum = maxf(0.0, _bust_accum - delta * 1.4)


func _trigger_bust() -> void:
	_bust_accum = 0.0
	_bust_cooldown = 4.0
	var era := _get_era()
	var title := "被制服 · BUSTED" if era == "2026" else "被揪住了！"
	var sub := "张塝派出所提醒：文明逛镇，切勿滋事（零存档损失）" if era == "2026" else "被联防队逮个正着，挨了一顿训（零存档损失）"

	if _player != null and is_instance_valid(_player):
		_player.global_position += Vector3(randf_range(-2.5, 2.5), 0.15, randf_range(-2.5, 2.5))

	if era == "2008" and is_inside_tree():
		var scene := get_tree().current_scene
		var ws := scene.find_child("WantedStarsSystem", true, false) if scene != null else null
		if ws != null and ws.has_method("trigger_caught"):
			ws.call("trigger_caught", "keeper")

	clear_wanted()
	player_busted.emit(era, title, sub)


func _update_ambient_patrol(delta: float) -> void:
	if _ambient_patrol == null or not is_instance_valid(_ambient_patrol) or _ambient_patrol_route.size() < 2:
		return
	var show_patrol := (_get_era() == "2026")
	_ambient_patrol.visible = show_patrol
	if not show_patrol:
		return
	var idx := clampi(_ambient_patrol.wp_idx, 0, _ambient_patrol_route.size() - 1)
	var target := _ambient_patrol_route[idx]
	var dp := Vector3(target.x - _ambient_patrol.global_position.x, 0.0, target.z - _ambient_patrol.global_position.z)
	var d := dp.length()
	if d < 3.5:
		var next_idx := idx + _ambient_patrol_dir
		if next_idx >= _ambient_patrol_route.size() or next_idx < 0:
			_ambient_patrol_dir = -_ambient_patrol_dir
			next_idx = clampi(idx + _ambient_patrol_dir, 0, _ambient_patrol_route.size() - 1)
		_ambient_patrol.wp_idx = next_idx
	else:
		var dir := dp / d
		var step := minf(d, _ambient_patrol.drive_speed * delta)
		_ambient_patrol.global_position.x += dir.x * step
		_ambient_patrol.global_position.z += dir.z * step
		_ambient_patrol.global_position.y = TownRoadNavigator.eval_road_y(_ambient_patrol.global_position)
		_ambient_patrol.rotation.y = lerp_angle(_ambient_patrol.rotation.y, atan2(-dir.x, -dir.z), minf(1.0, delta * 4.5))
	# 常态巡逻仅柔和闪烁蓝色顶灯，不拉警笛
	if _ambient_patrol.beacon_red != null:
		_ambient_patrol.beacon_red.visible = false
	if _ambient_patrol.beacon_blue != null:
		_ambient_patrol.blink_phase += delta * 4.0
		_ambient_patrol.beacon_blue.visible = sin(_ambient_patrol.blink_phase) > 0.0
	if _ambient_patrol.beacon_light != null:
		_ambient_patrol.beacon_light.visible = false


func _get_hour() -> float:
	if TimeWeatherManager != null and "current_hour" in TimeWeatherManager:
		return float(TimeWeatherManager.get("current_hour"))
	return 15.5


func _exit_tree() -> void:
	_stop_siren()
	if EraController != null and EraController.era_changed.is_connected(_on_era_changed_clear):
		EraController.era_changed.disconnect(_on_era_changed_clear)
