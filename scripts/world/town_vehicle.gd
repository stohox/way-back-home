## 小镇载具控制器（汽车 / 摩托车 / 自行车）
##
## 挂载于张塝镇主世界，支持：
##   - 物理层 2 靠近交互（按 E 上车/骑行，再次按 E 或 F 下车）
##   - 摩托/自行车骑行时主角可见并坐在车座上随车身压弯倾斜，告别“无人幽灵车”
##   - W/S 油门与倒车、A/D 转向、Shift 加速、Space 刹车/鸣笛、V 切换车外3P/车内1P视角
class_name TownVehicle
extends CharacterBody3D

@export var vehicle_id: String = "car_school"
@export var vehicle_name: String = "东升教练车"
@export var vehicle_type: String = "car"
@export var model_path: String = "res://assets/models/vehicles/veh_driving_school_car_2026.glb"
@export var model_yaw_offset_deg: float = 0.0
@export var max_forward_speed: float = 18.0
@export var max_reverse_speed: float = 5.5
@export var accel_rate: float = 12.0
@export var brake_rate: float = 22.0
@export var turn_speed_deg: float = 68.0
@export var collider_size: Vector3 = Vector3(1.75, 1.42, 4.30)
@export var cam_distance_3p: float = 5.8
@export var cam_height_3p: float = 2.35
@export var cam_offset_1p: Vector3 = Vector3(-0.32, 1.25, -0.20)
@export var seat_offset: Vector3 = Vector3(0.0, 0.56, 0.16)

var is_occupied: bool = false
var current_speed: float = 0.0
var is_third_person: bool = true

var _driver: CharacterBody3D = null
var _driver_orig_parent: Node = null
var _visual_root: Node3D = null
var _seat_mount: Node3D = null
var _interact_area: Area3D = null
var _cam_pivot: Node3D = null
var _spring_arm: SpringArm3D = null
var _camera: Camera3D = null
var _cam_yaw: float = 0.0
var _cam_pitch: float = deg_to_rad(-12.0)
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _horn_cooldown: float = 0.0
var _dismount_cooldown: float = 0.0
var _lean_roll: float = 0.0
var _pitch_tilt: float = 0.0
var _ride_phase: float = 0.0
var _mobile_boost: bool = false
var _mobile_brake: bool = false
var _prev_brake_pressed: bool = false
var _prev_horn_key_pressed: bool = false
var _engine_player: AudioStreamPlayer = null
var _ram_cooldowns: Dictionary = {}
var _rider_skel: Skeleton3D = null
var _rider_bones: Dictionary = {}
var _rider_steer_smooth: float = 0.0
var _rider_has_tight_coat_rig: bool = false


func _ready() -> void:
	collision_layer = 1
	collision_mask = 1
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.55
	floor_constant_speed = true
	floor_block_on_wall = false
	add_to_group("town_vehicles")

	_ensure_body_collider()
	_ensure_visual_model()
	_ensure_seat_mount()
	_ensure_interact_area()
	_ensure_camera_rig()
	_ensure_engine_audio()


func _ensure_body_collider() -> void:
	if get_node_or_null("BodyCollision") != null:
		return
	var cs := CollisionShape3D.new()
	cs.name = "BodyCollision"
	# 采用前后底部 28° 接近角/离去角削角船型凸包（取代直角方形砖块），
	# 彻底杜绝车头下沿在大桥引桥坡头、盘山路弯折缝与广场青石板接缝处顶死卡住！
	var hw := collider_size.x * 0.48
	var hl := collider_size.z * 0.50
	var hl_in := collider_size.z * 0.28
	var y_bot := 0.04
	var y_bevel := minf(0.32, collider_size.y * 0.26)
	var y_top := collider_size.y + 0.04
	var hull := ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([
		# 底部接触面（轴距内贴地）
		Vector3(-hw, y_bot, -hl_in), Vector3(hw, y_bot, -hl_in),
		Vector3(-hw, y_bot, hl_in),  Vector3(hw, y_bot, hl_in),
		# 前后保险杠削角上扬高度（形成平滑爬坡导角）
		Vector3(-hw, y_bevel, -hl),  Vector3(hw, y_bevel, -hl),
		Vector3(-hw, y_bevel, hl),   Vector3(hw, y_bevel, hl),
		# 车顶轮廓
		Vector3(-hw, y_top, -hl),    Vector3(hw, y_top, -hl),
		Vector3(-hw, y_top, hl),     Vector3(hw, y_top, hl),
	])
	cs.shape = hull
	add_child(cs)


func _ensure_visual_model() -> void:
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _visual_root.get_child_count() > 0:
		return

	var mesh_holder := Node3D.new()
	mesh_holder.name = "ModelHolder"
	mesh_holder.rotation.y = deg_to_rad(model_yaw_offset_deg)
	_visual_root.add_child(mesh_holder)

	var packed := PlatformProfile.load_model_scene(model_path)
	if packed != null:
		var inst := packed.instantiate() as Node3D
		if inst != null:
			mesh_holder.add_child(inst)
			return

	var fallback := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = collider_size
	fallback.mesh = bm
	fallback.position = Vector3(0.0, collider_size.y * 0.5, 0.0)
	mesh_holder.add_child(fallback)


func _ensure_seat_mount() -> void:
	_seat_mount = get_node_or_null("VisualRoot/SeatMount") as Node3D
	if _seat_mount == null and _visual_root != null:
		_seat_mount = Node3D.new()
		_seat_mount.name = "SeatMount"
		_seat_mount.position = seat_offset
		_visual_root.add_child(_seat_mount)


func _ensure_interact_area() -> void:
	_interact_area = get_node_or_null("InteractArea") as Area3D
	if _interact_area != null:
		return
	_interact_area = Area3D.new()
	_interact_area.name = "InteractArea"
	_interact_area.collision_layer = 2
	_interact_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(collider_size.x + 1.8, 2.0, collider_size.z + 1.6)
	cs.shape = box
	cs.position = Vector3(0.0, 1.0, 0.0)
	_interact_area.add_child(cs)

	var proxy_script := GDScript.new()
	proxy_script.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	var p = get_parent()
	return p.get_interaction_prompt() if p != null and p.has_method("get_interaction_prompt") else "按 E 驾驶载具"
func on_interact() -> void:
	var p = get_parent()
	if p != null and p.has_method("on_interact"):
		p.on_interact()
func on_pickup() -> void:
	on_interact()
"""
	proxy_script.reload()
	_interact_area.set_script(proxy_script)
	add_child(_interact_area)


func _ensure_camera_rig() -> void:
	_cam_pivot = Node3D.new()
	_cam_pivot.name = "CamPivot"
	_cam_pivot.position = Vector3(0.0, cam_height_3p, 0.0)
	add_child(_cam_pivot)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "VehicleSpringArm"
	_spring_arm.spring_length = cam_distance_3p
	_spring_arm.collision_mask = 9
	_spring_arm.add_excluded_object(get_rid())
	_cam_pivot.add_child(_spring_arm)

	_camera = Camera3D.new()
	_camera.name = "VehicleCamera"
	_camera.fov = 74.0
	_camera.current = false
	_spring_arm.add_child(_camera)


func _ensure_engine_audio() -> void:
	if _engine_player != null:
		return
	var audio_id := _get_engine_audio_id()
	if audio_id.is_empty() or AudioBus == null or not AudioBus.has_method("get_loop_stream"):
		return
	var stream := AudioBus.call("get_loop_stream", audio_id) as AudioStream
	if stream == null:
		return
	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "EngineAudio"
	_engine_player.stream = stream
	_engine_player.bus = AudioBus.BUS_AMBIENCE
	_engine_player.volume_db = -36.0
	add_child(_engine_player)


func _get_engine_audio_id() -> String:
	match vehicle_type:
		"car":
			return "veh_car_engine"
		"moto":
			return "veh_moto_engine"
		"bike":
			return "veh_bike_freewheel"
		_:
			return ""


func _update_engine_audio(delta: float, ducked: bool = false) -> void:
	if _engine_player == null or not is_instance_valid(_engine_player):
		return
	if not is_occupied:
		if _engine_player.playing:
			_engine_player.volume_db = move_toward(_engine_player.volume_db, -42.0, delta * 36.0)
			if _engine_player.volume_db <= -41.5:
				_engine_player.stop()
		return
	var duck_db := -10.0 if ducked else 0.0
	var speed_ratio := clampf(absf(current_speed) / maxf(1.0, max_forward_speed), 0.0, 1.35)
	if vehicle_type == "bike":
		if speed_ratio < 0.06:
			_engine_player.volume_db = move_toward(_engine_player.volume_db, -42.0, delta * 28.0)
			if _engine_player.volume_db <= -41.0 and _engine_player.playing:
				_engine_player.stop()
		else:
			if not _engine_player.playing:
				_engine_player.play()
			_engine_player.pitch_scale = lerpf(0.85, 1.65, clampf(speed_ratio, 0.0, 1.0))
			_engine_player.volume_db = move_toward(_engine_player.volume_db, lerpf(-20.0, -9.5, clampf(speed_ratio, 0.0, 1.0)) + duck_db, delta * 24.0)
	elif vehicle_type == "moto":
		if not _engine_player.playing:
			_engine_player.play()
		_engine_player.pitch_scale = lerpf(0.78, 1.88, clampf(speed_ratio, 0.0, 1.25))
		_engine_player.volume_db = move_toward(_engine_player.volume_db, lerpf(-16.0, -6.5, clampf(speed_ratio, 0.0, 1.0)) + duck_db, delta * 22.0)
	else:
		if not _engine_player.playing:
			_engine_player.play()
		_engine_player.pitch_scale = lerpf(0.72, 1.78, clampf(speed_ratio, 0.0, 1.25))
		_engine_player.volume_db = move_toward(_engine_player.volume_db, lerpf(-17.0, -7.5, clampf(speed_ratio, 0.0, 1.0)) + duck_db, delta * 22.0)


func honk() -> void:
	if _horn_cooldown > 0.0 or AudioBus == null:
		return
	if vehicle_type == "bike":
		_horn_cooldown = 0.55
		AudioBus.play_sfx("bike_bell", -3.5, randf_range(0.96, 1.04))
	elif vehicle_type == "moto":
		_horn_cooldown = 0.42
		AudioBus.play_sfx("car_horn", -5.5, 1.38)
	else:
		_horn_cooldown = 0.45
		AudioBus.play_sfx("car_horn", -3.5, randf_range(0.97, 1.03))


func get_interaction_prompt() -> String:
	var verb := "骑上" if vehicle_type in ["moto", "bike"] else "驾驶"
	return "按 E %s %s" % [verb, vehicle_name]


func on_interact() -> void:
	if is_occupied or _dismount_cooldown > 0.0:
		return
	var player := get_tree().get_first_node_in_group("player") as CharacterBody3D
	if player != null:
		mount_driver(player)


func mount_driver(player: CharacterBody3D) -> void:
	if is_occupied or player == null:
		return
	_driver = player
	_driver_orig_parent = player.get_parent()
	is_occupied = true
	current_speed = 0.0
	_cam_yaw = 0.0
	_cam_pitch = deg_to_rad(-12.0)

	_driver.set("input_locked", true)
	var p_col := _driver.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if p_col != null:
		p_col.disabled = true
	_driver.process_mode = Node.PROCESS_MODE_DISABLED

	# 摩托与自行车骑行时保持主角可见并真实屈膝坐上车座、双手握把，汽车内隐藏
	if vehicle_type in ["moto", "bike"] and _seat_mount != null:
		_driver.visible = true
		if _driver_orig_parent != null:
			_driver_orig_parent.remove_child(_driver)
		_seat_mount.add_child(_driver)
		_driver.rotation = Vector3.ZERO
		var vp := _driver.get_node_or_null("VisualPivot") as Node3D
		if vp != null:
			vp.rotation = Vector3(0.0, PI, 0.0)
		_bind_rider_skeleton()
		var hips_drop := _compute_rider_hips_height()
		# 精确将骨盆落座于车座中心（不整身前倾，保证双脚自然落踏板、身姿挺拔自然）
		_driver.position = Vector3(0.0, -hips_drop, 0.0)
		_rider_steer_smooth = 0.0
		_apply_rider_pose(0.0, 0.0)
	else:
		_driver.visible = false
		_driver.global_position = global_position

	if _interact_area != null:
		_interact_area.monitorable = false
		_interact_area.monitoring = false

	_apply_camera_mode()
	if _camera != null:
		_camera.make_current()
	if _engine_player != null and vehicle_type != "bike" and not _engine_player.playing:
		_engine_player.volume_db = -28.0
		_engine_player.play()

	var mc := get_tree().get_first_node_in_group("mobile_controls")
	if mc != null and mc.has_method("set_vehicle_mode"):
		mc.call("set_vehicle_mode", true, vehicle_type)

	var hud := _find_hud()
	if hud != null and hud.has_method("show_toast"):
		if OS.has_feature("android"):
			hud.call("show_toast", "已上车：%s（左摇杆油门转向 · 右滑视角 · 右侧按钮加速/刹车/切视角/下车）" % vehicle_name, 3.6)
		else:
			hud.call("show_toast", "已上车：%s（W/S 加减速 · A/D 转向 · Shift 加速 · V 切视角 · E/F 下车）" % vehicle_name, 3.6)


func dismount_driver() -> void:
	if not is_occupied or _driver == null:
		return
	is_occupied = false
	_dismount_cooldown = 0.45

	var exit_offset := -global_transform.basis.x * (collider_size.x * 0.5 + 0.95)
	var exit_pos := global_position + exit_offset
	exit_pos.y = maxf(0.02, global_position.y)

	if _rider_skel != null and is_instance_valid(_rider_skel):
		_rider_skel.reset_bone_poses()
	_rider_skel = null
	_rider_bones.clear()

	if _driver.get_parent() == _seat_mount and _driver_orig_parent != null and is_instance_valid(_driver_orig_parent):
		_seat_mount.remove_child(_driver)
		_driver_orig_parent.add_child(_driver)

	_driver.global_position = exit_pos
	_driver.rotation = Vector3(0.0, rotation.y, 0.0)
	var vp_exit := _driver.get_node_or_null("VisualPivot") as Node3D
	if vp_exit != null:
		vp_exit.rotation = Vector3(0.0, PI, 0.0)
	var p_col := _driver.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if p_col != null:
		p_col.disabled = false
	_driver.process_mode = Node.PROCESS_MODE_INHERIT
	_driver.visible = true
	_driver.set("input_locked", false)

	var p_cam := _driver.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
	if p_cam != null:
		p_cam.make_current()

	if _camera != null:
		_camera.current = false
	if _interact_area != null:
		_interact_area.monitorable = true
		_interact_area.monitoring = true

	_driver = null
	_driver_orig_parent = null
	_mobile_boost = false
	_mobile_brake = false
	var mc := get_tree().get_first_node_in_group("mobile_controls")
	if mc != null and mc.has_method("set_vehicle_mode"):
		mc.call("set_vehicle_mode", false, "")
	var hud := _find_hud()
	if hud != null and hud.has_method("hide_interaction_prompt"):
		hud.call("hide_interaction_prompt")


func toggle_camera_mode() -> void:
	if not is_occupied:
		return
	is_third_person = not is_third_person
	_apply_camera_mode()


func handle_mobile_look(delta: Vector2) -> void:
	if not is_occupied:
		return
	_cam_yaw -= delta.x * 0.0042
	_cam_pitch = clampf(_cam_pitch - delta.y * 0.0032, deg_to_rad(-35.0), deg_to_rad(18.0))


func set_mobile_boost(active: bool) -> void:
	_mobile_boost = active


func set_mobile_brake(active: bool) -> void:
	_mobile_brake = active


func _apply_camera_mode() -> void:
	if _cam_pivot == null or _spring_arm == null or _camera == null:
		return
	if is_third_person:
		_cam_pivot.position = Vector3(0.0, cam_height_3p, 0.0)
		_spring_arm.spring_length = cam_distance_3p
		_camera.fov = 75.0
	else:
		_cam_pivot.position = cam_offset_1p
		_spring_arm.spring_length = 0.0
		_camera.fov = 72.0
	if _driver != null and vehicle_type in ["moto", "bike"]:
		_driver.visible = is_third_person


func _input(event: InputEvent) -> void:
	if not is_occupied:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.0026
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.0022, deg_to_rad(-35.0), deg_to_rad(18.0))


func _unhandled_input(event: InputEvent) -> void:
	if not is_occupied:
		return
	var hud := _find_hud()
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.physical_keycode == KEY_E or kev.physical_keycode == KEY_F:
			dismount_driver()
			get_viewport().set_input_as_handled()
		elif kev.physical_keycode == KEY_V:
			is_third_person = not is_third_person
			_apply_camera_mode()
			get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if _horn_cooldown > 0.0:
		_horn_cooldown = maxf(0.0, _horn_cooldown - delta)
	if _dismount_cooldown > 0.0:
		_dismount_cooldown = maxf(0.0, _dismount_cooldown - delta)

	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0

	# 安全防穿地兜底：防止极薄地形三角网格缝隙导致停放车辆坠入河底碰撞板
	if global_position.y < -0.35 and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		var rq := PhysicsRayQueryParameters3D.create(
			Vector3(global_position.x, 8.0, global_position.z),
			Vector3(global_position.x, -6.0, global_position.z),
			1
		)
		rq.exclude = [get_rid()]
		var hit := space.intersect_ray(rq)
		if not hit.is_empty() and (hit["position"] as Vector3).y > global_position.y + 0.2:
			global_position.y = (hit["position"] as Vector3).y + 0.06
			velocity.y = 0.0

	if not is_occupied:
		current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
		_update_engine_audio(delta)
		var idle_fwd := -global_transform.basis.z * current_speed
		velocity.x = idle_fwd.x
		velocity.z = idle_fwd.z
		_lean_roll = lerpf(_lean_roll, 0.0, minf(1.0, delta * 8.0))
		_pitch_tilt = lerpf(_pitch_tilt, 0.0, minf(1.0, delta * 8.0))
		if _visual_root != null:
			_visual_root.rotation = Vector3(_pitch_tilt, 0.0, _lean_roll)
		move_and_slide()
		return

	var hud := _find_hud()
	var blocked := get_tree().paused or (hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")))

	var throttle := 0.0
	var steer := 0.0
	var turbo := false
	if not blocked:
		var inp := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var mc := get_tree().get_first_node_in_group("mobile_controls")
		if mc != null and mc.visible and mc.has_method("get_joystick_vector"):
			var joy: Vector2 = mc.call("get_joystick_vector")
			if joy.length() > 0.08:
				inp = joy
		throttle = -inp.y
		steer = -inp.x
		turbo = Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT) or _mobile_boost

		var brake_pressed := Input.is_key_pressed(KEY_SPACE) or _mobile_brake
		if brake_pressed:
			current_speed = move_toward(current_speed, 0.0, brake_rate * 1.5 * delta)
			# 仅在按下刹车瞬间鸣一声，避免长按刹车持续鬼畜滴滴响
			if not _prev_brake_pressed:
				honk()
		_prev_brake_pressed = brake_pressed

		var horn_key := Input.is_key_pressed(KEY_H)
		if horn_key and not _prev_horn_key_pressed:
			honk()
		_prev_horn_key_pressed = horn_key

	var top_spd := max_forward_speed * (1.35 if turbo else 1.0)
	var prev_speed := current_speed
	if throttle > 0.05:
		current_speed = move_toward(current_speed, top_spd * throttle, accel_rate * delta)
	elif throttle < -0.05:
		if current_speed > 0.5:
			current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
		else:
			current_speed = move_toward(current_speed, -max_reverse_speed * absf(throttle), accel_rate * 0.8 * delta)
	else:
		current_speed = move_toward(current_speed, 0.0, accel_rate * 0.65 * delta)

	# 转向曲线：低速稳、高速不“打转漂移”
	var speed_ratio := clampf(absf(current_speed) / maxf(1.0, max_forward_speed), 0.0, 1.0)
	if absf(current_speed) > 0.35 and absf(steer) > 0.05:
		var dir_sign := 1.0 if current_speed >= 0.0 else -1.0
		var turn_scale := lerpf(0.95, 0.62, speed_ratio)
		rotation.y += steer * deg_to_rad(turn_speed_deg) * dir_sign * turn_scale * delta

	var fwd_vec := -global_transform.basis.z * current_speed
	velocity.x = fwd_vec.x
	velocity.z = fwd_vec.z
	move_and_slide()
	_try_step_up_road_seam(delta)
	_check_vehicle_ramming(delta)

	# 真实压弯倾斜、加减速俯仰 + 贴合路面坡度（上桥/爬盘山公路车身自然抬头）
	var target_roll := 0.0
	if vehicle_type in ["moto", "bike"]:
		target_roll = steer * speed_ratio * deg_to_rad(19.0)
		_ride_phase += absf(current_speed) * delta * 1.4
	else:
		target_roll = -steer * speed_ratio * deg_to_rad(3.2)
	var accel_delta := clampf((current_speed - prev_speed) / maxf(0.001, delta), -20.0, 20.0)
	var slope_pitch := 0.0
	if is_on_floor():
		var fn := get_floor_normal()
		var fwd_dir := -global_transform.basis.z
		slope_pitch = clampf(asin(clampf(-fn.dot(fwd_dir), -0.65, 0.65)), deg_to_rad(-24.0), deg_to_rad(24.0))
	var target_pitch := slope_pitch + clampf(accel_delta * 0.0022, deg_to_rad(-3.5), deg_to_rad(3.5))
	var ride_bob := sin(_ride_phase * 2.0) * 0.015 * speed_ratio if vehicle_type == "bike" else 0.0

	_lean_roll = lerpf(_lean_roll, target_roll, minf(1.0, delta * 9.0))
	_pitch_tilt = lerpf(_pitch_tilt, target_pitch, minf(1.0, delta * 8.0))
	if _visual_root != null:
		_visual_root.rotation = Vector3(_pitch_tilt, 0.0, _lean_roll)
		_visual_root.position.y = ride_bob
	if vehicle_type in ["moto", "bike"] and _rider_skel != null and is_instance_valid(_rider_skel):
		_rider_steer_smooth = lerpf(_rider_steer_smooth, steer, minf(1.0, delta * 9.0))
		_apply_rider_pose(_rider_steer_smooth, _ride_phase)
	_update_engine_audio(delta, blocked)

	if _cam_pivot != null:
		if absf(current_speed) > 1.5:
			_cam_yaw = lerp_angle(_cam_yaw, 0.0, minf(1.0, delta * 2.8))
		_cam_pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)

	# 汽车状态下同步隐藏玩家坐标，摩托/自行车挂载在 _seat_mount 下自动随车移动
	if _driver != null and is_instance_valid(_driver) and _driver.get_parent() != _seat_mount:
		_driver.global_position = global_position
		_driver.rotation.y = rotation.y


## 路面微小高差/桥头接缝自动平滑越障（<= 0.42m 台阶自动顺滑驶上，避免车头被接缝顶死）
func _try_step_up_road_seam(delta: float) -> void:
	if absf(current_speed) < 0.5 or not is_on_wall() or get_world_3d() == null:
		return
	var space := get_world_3d().direct_space_state
	var dir := (-global_transform.basis.z if current_speed >= 0.0 else global_transform.basis.z).normalized()
	var probe_dist := collider_size.z * 0.5 + 0.35
	var probe_xz := global_position + dir * probe_dist
	# 1. 探测前方 0.85m 高度向下是否存在可行驶路面（高差在 0.03..0.44m 内）
	var down_q := PhysicsRayQueryParameters3D.create(
		Vector3(probe_xz.x, global_position.y + 0.72, probe_xz.z),
		Vector3(probe_xz.x, global_position.y - 0.10, probe_xz.z),
		1
	)
	down_q.exclude = [get_rid()]
	var hit := space.intersect_ray(down_q)
	if hit.is_empty():
		return
	var hit_n := hit["normal"] as Vector3
	if hit_n.y < 0.70:
		return
	var step_h := (hit["position"] as Vector3).y - global_position.y
	if step_h < 0.02 or step_h > 0.44:
		return
	# 2. 确认前方上半车身无实心墙体/护栏阻挡，才平滑抬升越过接缝
	var clear_q := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0.0, step_h + 0.55, 0.0),
		Vector3(probe_xz.x, global_position.y + step_h + 0.55, probe_xz.z),
		1
	)
	clear_q.exclude = [get_rid()]
	if not space.intersect_ray(clear_q).is_empty():
		return
	global_position.y += minf(step_h + 0.03, 0.46)
	global_position += dir * clampf(absf(current_speed) * delta * 0.85, 0.08, 0.32)
	velocity.y = 0.0


func _check_vehicle_ramming(delta: float) -> void:
	for k in _ram_cooldowns.keys():
		var left := float(_ram_cooldowns[k]) - delta
		if left <= 0.0:
			_ram_cooldowns.erase(k)
		else:
			_ram_cooldowns[k] = left
	var spd := absf(current_speed)
	if spd < 3.2 or not is_inside_tree():
		return
	var hit_half_w := collider_size.x * 0.62 + 0.35
	var hit_half_l := collider_size.z * 0.56 + 0.45
	var inv_xform := global_transform.affine_inverse()
	var hit_any := 0
	var police_sys: Node = get_tree().current_scene.find_child("TownPoliceSystem", true, false) if get_tree().current_scene != null else null
	for grp in ["town_residents", "town_police", "wanted_chasers"]:
		for n in get_tree().get_nodes_in_group(grp):
			if not (n is Node3D) or not is_instance_valid(n) or not (n as Node3D).visible:
				continue
			var key := n.get_instance_id()
			if _ram_cooldowns.has(key):
				continue
			var npc := n as Node3D
			var local_p := inv_xform * npc.global_position
			if absf(local_p.x) <= hit_half_w and absf(local_p.z) <= hit_half_l and absf(local_p.y) <= 2.2:
				_ram_cooldowns[key] = 0.85
				if npc.has_method("on_hit_by_player"):
					var kb := clampf(spd * 1.45, 9.0, 24.0)
					var dmg := maxf(45.0, spd * 14.0)
					npc.call("on_hit_by_player", global_position, kb, dmg, vehicle_name)
					hit_any += 1
					if police_sys != null and police_sys.has_method("report_crime"):
						police_sys.call("report_crime", "hit_and_run", 34.0)
	if hit_any > 0:
		CombatSfxSynth.play("hit_flesh", 0.0, randf_range(0.75, 0.92))
		CombatSfxSynth.play("boss_slam", -4.0, randf_range(1.05, 1.25))
		current_speed *= 0.88
		if _cam_pivot != null:
			var orig_y := _cam_pivot.position.y
			var tw := create_tween()
			tw.tween_property(_cam_pivot, "position:y", orig_y + 0.16, 0.05)
			tw.tween_property(_cam_pivot, "position:y", orig_y, 0.14)


func _bind_rider_skeleton() -> void:
	_rider_skel = null
	_rider_bones.clear()
	_rider_has_tight_coat_rig = false
	if _driver == null:
		return
	var vp := _driver.get_node_or_null("VisualPivot") as Node3D
	var search_root: Node = vp if vp != null else _driver
	var visible_model_name := ""
	# 优先拾取当前可见角色模型的 Skeleton3D（兼容 2008/2026 默认主角、小樱、坤坤）
	for ch in search_root.get_children():
		if ch is Node3D and (ch as Node3D).visible:
			visible_model_name = ch.name
			for sub in ch.find_children("*", "Skeleton3D", true, false):
				_rider_skel = sub as Skeleton3D
				break
			if _rider_skel != null:
				break
	if _rider_skel == null:
		for sub in search_root.find_children("*", "Skeleton3D", true, false):
			_rider_skel = sub as Skeleton3D
			break
	if _rider_skel == null:
		return
	# 小樱宽袖马甲与默认主角腰包模型手部/衣袖与躯干距离较近，臂部需采用温和前伸包络避免衣物拉丝
	var low_name := visible_model_name.to_lower()
	_rider_has_tight_coat_rig = ("xiaoying" in low_name) or ("model2026" in low_name) or ("model2008" in low_name)
	for bn in [
		"Hips", "Spine", "Chest", "Neck", "Head",
		"UpperArm.L", "LowerArm.L", "Hand.L",
		"UpperArm.R", "LowerArm.R", "Hand.R",
		"UpperLeg.L", "LowerLeg.L", "Foot.L",
		"UpperLeg.R", "LowerLeg.R", "Foot.R",
	]:
		_rider_bones[bn] = _rider_skel.find_bone(bn)


func _compute_rider_hips_height() -> float:
	if _rider_skel == null:
		return 0.85
	var hips_idx: int = int(_rider_bones.get("Hips", -1))
	if hips_idx == -1:
		return 0.85
	var rest_y := _rider_skel.get_bone_global_rest(hips_idx).origin.y
	# 累乘 Skeleton3D 到 _driver 之间的缩放系数（不同年代/角色体型自动对齐车座）
	var scale_y := 1.0
	var cur: Node = _rider_skel
	while cur != null and cur != _driver:
		if cur is Node3D:
			scale_y *= (cur as Node3D).scale.y
		cur = cur.get_parent()
	return clampf(rest_y * scale_y, 0.45, 1.15)


func _apply_rider_pose(steer_val: float, pedal_phase: float) -> void:
	if _rider_skel == null or not is_instance_valid(_rider_skel):
		return
	_rider_skel.reset_bone_poses()

	var is_bike := (vehicle_type == "bike")
	var spine_idx: int = int(_rider_bones.get("Spine", -1))
	var chest_idx: int = int(_rider_bones.get("Chest", -1))
	var neck_idx: int = int(_rider_bones.get("Neck", -1))
	var head_idx: int = int(_rider_bones.get("Head", -1))
	var uleg_l: int = int(_rider_bones.get("UpperLeg.L", -1))
	var uleg_r: int = int(_rider_bones.get("UpperLeg.R", -1))
	var lleg_l: int = int(_rider_bones.get("LowerLeg.L", -1))
	var lleg_r: int = int(_rider_bones.get("LowerLeg.R", -1))
	var foot_l: int = int(_rider_bones.get("Foot.L", -1))
	var foot_r: int = int(_rider_bones.get("Foot.R", -1))
	var uarm_l: int = int(_rider_bones.get("UpperArm.L", -1))
	var uarm_r: int = int(_rider_bones.get("UpperArm.R", -1))
	var larm_l: int = int(_rider_bones.get("LowerArm.L", -1))
	var larm_r: int = int(_rider_bones.get("LowerArm.R", -1))

	# 1. 上身自然前倾迎向车把 + 头部抬头直视前方路况（不扭动 Shoulder，保护背带与衣领不变形）
	var lean_spine := 11.0 if is_bike else 12.0
	var lean_chest := 11.0 if is_bike else 12.0
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, spine_idx, Basis(Vector3.RIGHT, deg_to_rad(lean_spine)))
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		chest_idx,
		Basis(Vector3.UP, deg_to_rad(-steer_val * 5.0)) * Basis(Vector3.RIGHT, deg_to_rad(lean_chest))
	)
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, neck_idx, Basis(Vector3.RIGHT, deg_to_rad(-8.0)))
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		head_idx,
		Basis(Vector3.UP, deg_to_rad(-steer_val * 10.0)) * Basis(Vector3.RIGHT, deg_to_rad(-11.0))
	)

	# 2. 双腿跨骑油箱/车梁并自然屈膝落脚踏（自行车叠加流畅踩踏周期）
	var pedal_l := sin(pedal_phase) * 14.0 if is_bike else 0.0
	var pedal_r := -sin(pedal_phase) * 14.0 if is_bike else 0.0
	var thigh_fwd_l := (-46.0 + pedal_l) if is_bike else -48.0
	var thigh_fwd_r := (-46.0 + pedal_r) if is_bike else -48.0
	var thigh_splay := 9.0 if is_bike else 16.5
	var knee_bend_l := (54.0 - pedal_l * 1.1) if is_bike else 60.0
	var knee_bend_r := (54.0 - pedal_r * 1.1) if is_bike else 60.0
	var shin_tuck := 4.0 if is_bike else 9.0

	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		uleg_l,
		Basis(Vector3.BACK, deg_to_rad(-thigh_splay)) * Basis(Vector3.RIGHT, deg_to_rad(thigh_fwd_l))
	)
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		uleg_r,
		Basis(Vector3.BACK, deg_to_rad(thigh_splay)) * Basis(Vector3.RIGHT, deg_to_rad(thigh_fwd_r))
	)
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		lleg_l,
		Basis(Vector3.BACK, deg_to_rad(shin_tuck)) * Basis(Vector3.RIGHT, deg_to_rad(knee_bend_l))
	)
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		lleg_r,
		Basis(Vector3.BACK, deg_to_rad(-shin_tuck)) * Basis(Vector3.RIGHT, deg_to_rad(knee_bend_r))
	)
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, foot_l, Basis(Vector3.RIGHT, deg_to_rad(8.0)))
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, foot_r, Basis(Vector3.RIGHT, deg_to_rad(8.0)))

	# 3. 双臂前伸握把：分离式服装（坤坤）充分前伸稳握车把；连袖/腰包网格采用温和包络防衣摆拉伸
	var arm_pitch_base := (-20.0 if _rider_has_tight_coat_rig else (-50.0 if is_bike else -54.0))
	var arm_open := (3.5 if _rider_has_tight_coat_rig else (6.0 if is_bike else 9.0))
	var elbow_bend := (-18.0 if _rider_has_tight_coat_rig else (-18.0 if is_bike else -18.0))
	var steer_arm := steer_val * (4.0 if _rider_has_tight_coat_rig else 7.0)

	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		uarm_l,
		Basis(Vector3.BACK, deg_to_rad(-arm_open)) * Basis(Vector3.RIGHT, deg_to_rad(arm_pitch_base - steer_arm))
	)
	NpcVariantFactory._apply_world_bone_rot(
		_rider_skel,
		uarm_r,
		Basis(Vector3.BACK, deg_to_rad(arm_open)) * Basis(Vector3.RIGHT, deg_to_rad(arm_pitch_base + steer_arm))
	)
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, larm_l, Basis(Vector3.RIGHT, deg_to_rad(elbow_bend)))
	NpcVariantFactory._apply_world_bone_rot(_rider_skel, larm_r, Basis(Vector3.RIGHT, deg_to_rad(elbow_bend)))


func _find_hud() -> Node:
	var cur := get_tree().current_scene
	if cur != null:
		return cur.get_node_or_null("HUD")
	return null
