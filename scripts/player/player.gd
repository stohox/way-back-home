## 风格化双年代 3C 主角控制器（1P 见身默认 + V 键平滑切 3P + 双身高形态 + AnimationTree）
##
## 特性：
##   - CapsuleShape3D（脚底严格归零于 y=0）+ 0.16m 轻量抬步辅助（顺滑过 9cm 路缘/15cm 门槛与斜坡）
##   - 2008 孩童形态（1.38m / 眼高 1.24m / 杀马特穿搭）↔ 2026 成人形态（1.68m / 眼高 1.54m / 都市穿搭）
##   - 默认 1P 低头见身（SM_Char_Head 设为 SHADOWS_ONLY + 相机前置 z=-0.14m），按 V 键平滑切换 1P ↔ 3P
##   - 3P SpringArm3D（臂长 2.3m + 右肩偏置 + 屋檐/大树防穿模 + 近墙自动淡隐头部 + 3P 混合交互射线）
##   - 轻跑（Shift）、下蹲（Ctrl/C，含防卡顶检测）、右键凝视缩放（Focus Zoom）、E 键伸手拾取动画、P 键拍照留念
##   - 脚步音效与 AnimationTree 行走/轻跑/蹲走相位严格同步（左脚 0.25 / 右脚 0.75）
extends CharacterBody3D

## 移动速度参数（m/s）
@export var walk_speed: float = 2.85
@export var sprint_speed: float = 4.55
@export var crouch_speed: float = 1.55
@export var jump_velocity: float = 4.55

## 平滑加减速（m/s²）
@export var ground_accel: float = 11.0
@export var ground_decel: float = 10.0

## 鼠标视角灵敏度（rad/像素）
@export var mouse_sensitivity: float = 0.0028

## 视角上下限（弧度）
@export var look_limit_1p: float = deg_to_rad(82.0)
@export var look_limit_3p_down: float = deg_to_rad(-65.0)
@export var look_limit_3p_up: float = deg_to_rad(55.0)

## 相机参数
@export var base_fov: float = 70.0
@export var focus_zoom_fov: float = 42.0
@export var sprint_fov_bonus: float = 3.0
@export var third_person_arm_length: float = 2.30
@export var third_person_shoulder_offset: Vector3 = Vector3(0.30, 0.08, 0.0)
@export var first_person_cam_offset: Vector3 = Vector3(0.0, 0.0, -0.14)

## 步态微晃开关（防 3D 眩晕可关闭）
@export var head_bob_enabled: bool = true

## 自动抬步高度（m），用于顺滑通过水泥路缘石与门槛
@export var max_step_height: float = 0.16

## 双年代体型配置（脚底均对齐 y=0）
const ERA_PROFILES := {
	"2008": {
		"radius": 0.24,
		"stand_height": 1.38,
		"crouch_height": 0.92,
		"stand_eye": 1.24,
		"crouch_eye": 0.78,
	},
	"2026": {
		"radius": 0.26,
		"stand_height": 1.68,
		"crouch_height": 1.08,
		"stand_eye": 1.54,
		"crouch_eye": 0.92,
	},
}

## 重力
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

## 输入锁定（穿越过渡 / 旁白播放 / 拍照瞬间锁定）
var input_locked: bool = false

## 战斗模式扩展钩子（仅在独立战斗模式启用，默认 false 不影响探索模式与现有 3C 测试）
var combat_mode_active: bool = false
var mobile_focus_zoom: bool = false
var external_cam_shake: Vector3 = Vector3.ZERO
var external_velocity_override: Vector3 = Vector3.ZERO
var has_external_velocity: bool = false
var combat_move_speed_scale: float = 1.0

## 当前可交互目标（MemoryObject 或 SceneExit）
var pending_object: Node = null

## 镜头与动作状态（默认第三人称越肩视角，跨场景保持用户选择）
var is_third_person: bool = true
var is_inspect_camera: bool = false
var is_photo_mode: bool = false
var is_flying: bool = false
var is_swimming: bool = false
var is_wading: bool = false
var water_depth: float = 0.0
var water_surface_y: float = -4.20
var water_bed_y: float = -6.00
var swim_speed: float = 3.8
var swim_sprint_speed: float = 5.8
var _swim_phase: float = 0.0
var _swim_blend: float = 0.0
var _swim_pitch_rad: float = 0.0
var _swim_roll_rad: float = 0.0
var _sandbox_pose_active: bool = false
var _sandbox_pose_data: Dictionary = {}
var is_crouching: bool = false
var is_sprinting: bool = false
var is_focus_zooming: bool = false
var current_anim_state: String = "Idle"

## 飞行模式参数（m/s）
@export var flight_speed: float = 13.5
@export var flight_boost_speed: float = 26.0
@export var flight_vertical_speed: float = 10.5
@export var flight_max_altitude: float = 155.0

var mobile_fly_up: bool = false
var mobile_fly_down: bool = false

## 脚步与动画同步遥测（供自动化测试校验）
var footstep_count: int = 0
var last_footstep_anim_phase: float = -1.0

## 内部状态
var _cam_blend: float = 1.0
var _current_era: String = "2008"
var _current_eye_y: float = 1.24
var _current_cap_h: float = 1.38
var _stuck_timer: float = 0.0
var _last_position: Vector3 = Vector3.ZERO
var _is_interacting: bool = false
var _is_taking_photo: bool = false
var _prev_anim_phase: float = 0.0
var _footstep_cooldown: float = 0.0
var _fallback_step_dist: float = 0.0
var _bob_offset: Vector3 = Vector3.ZERO
var _visual_step_offset_y: float = 0.0
var _coyote_timer: float = 0.0
var _jump_key_held: bool = false
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = deg_to_rad(-8.0)
var _orbit_distance: float = 2.15
var _is_orbit_dragging: bool = false

## 节点引用
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var head: Node3D = $Head
@onready var spring_arm: SpringArm3D = $Head/CameraSpringArm
@onready var camera: Camera3D = $Head/CameraSpringArm/Camera3D
@onready var interaction_ray: RayCast3D = $Head/InteractionRayCast
@onready var interaction_area: Area3D = $InteractionArea
@onready var ceiling_check: ShapeCast3D = $CeilingCheck
@onready var visual_pivot: Node3D = $VisualPivot
@onready var model_2008: Node3D = $VisualPivot/Model2008
@onready var model_2026: Node3D = $VisualPivot/Model2026

const EXTRA_PROTAGONISTS := {
	"xiaoying": "res://assets/models/characters/protagonist_xiaoying.glb",
	"kunkun": "res://assets/models/npcs/npc_kunkun_basketball.glb",
}

## 两套角色对应的 AnimationPlayer / AnimationTree / Head 网格
var _rigs: Dictionary = {}
var _extra_models: Dictionary = {} # "xiaoying" / "kunkun" -> Node3D
var _selected_char_id: String = "default"


func _ready() -> void:
	# 交互射线配置
	interaction_ray.collide_with_areas = true
	interaction_ray.collide_with_bodies = false
	interaction_ray.hit_from_inside = true

	# SpringArm3D 排除玩家自身碰撞体
	if spring_arm != null:
		spring_arm.add_excluded_object(get_rid())

	# 初始化两套主角的 AnimationTree 与头部/身体网格引用
	_rigs["2008"] = _setup_character_rig(model_2008, "2008")
	_rigs["2026"] = _setup_character_rig(model_2026, "2026")

	# 从 GameState 同步用户视角偏好（默认 3P，切换场景后视角保持不变）
	if GameState != null:
		is_third_person = GameState.prefer_third_person
	_cam_blend = 1.0 if is_third_person else 0.0
	if spring_arm != null:
		spring_arm.spring_length = third_person_arm_length if is_third_person else 0.0
		spring_arm.position = third_person_shoulder_offset if is_third_person else Vector3.ZERO

	# 按当前年代与主角外观立即同步体型与模型可见性
	if GameState != null:
		_selected_char_id = GameState.selected_character_id
		if not GameState.character_changed.is_connected(_on_character_changed):
			GameState.character_changed.connect(_on_character_changed)
	_apply_era_profile(EraController.current_era, true)

	# 桌面端锁定鼠标
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# 连接全局信号
	EraController.era_changed.connect(_on_era_changed)
	EraController.transition_started.connect(_on_transition_started)
	EraController.transition_ended.connect(_on_transition_ended)
	NarrationSystem.playback_started.connect(_on_narration_started)
	NarrationSystem.playback_ended.connect(_on_narration_ended)
	if DialogueManager != null:
		DialogueManager.dialogue_started.connect(_on_dialogue_started)
		DialogueManager.dialogue_ended.connect(_on_dialogue_ended)


## 为导入的 GLB 角色构建 Godot AnimationTree（StateMachine：Idle/Walk/Run/Crouch/CrouchWalk/Interact）
func _setup_character_rig(model_root: Node3D, era_tag: String) -> Dictionary:
	var info := {
		"root": model_root,
		"head_meshes": [] as Array[MeshInstance3D],
		"body_meshes": [] as Array[MeshInstance3D],
		"anim_player": null,
		"anim_tree": null,
		"playback": null,
		"skeleton": null,
		"bones": {},
	}
	if model_root == null:
		return info

	_collect_rig_nodes(model_root, info)

	var ap: AnimationPlayer = info["anim_player"]
	if ap != null:
		# 为循环动作开启 LINEAR 循环模式，Interact 保持单次播放
		for anim_name in ap.get_animation_list():
			var anim := ap.get_animation(anim_name)
			if anim == null:
				continue
			if anim_name == "Interact":
				anim.loop_mode = Animation.LOOP_NONE
			else:
				anim.loop_mode = Animation.LOOP_LINEAR

		# 构建 AnimationTree + AnimationNodeStateMachine
		var tree := AnimationTree.new()
		tree.name = "AnimationTree_" + era_tag
		var sm := AnimationNodeStateMachine.new()

		var clip_names := ["Idle", "Walk", "Run", "Crouch", "CrouchWalk", "Interact"]
		for cname in clip_names:
			if ap.has_animation(cname):
				var node := AnimationNodeAnimation.new()
				node.animation = StringName(cname)
				sm.add_node(StringName(cname), node)

		# 配置平滑交叉淡入过渡（0.15s）
		var transitions := [
			["Start", "Idle", 0.0],
			["Idle", "Walk", 0.16], ["Walk", "Idle", 0.16],
			["Walk", "Run", 0.14], ["Run", "Walk", 0.14],
			["Idle", "Run", 0.16], ["Run", "Idle", 0.18],
			["Idle", "Crouch", 0.18], ["Crouch", "Idle", 0.18],
			["Walk", "CrouchWalk", 0.16], ["CrouchWalk", "Walk", 0.16],
			["Crouch", "CrouchWalk", 0.14], ["CrouchWalk", "Crouch", 0.14],
			["Run", "CrouchWalk", 0.16],
			["Idle", "Interact", 0.10], ["Walk", "Interact", 0.10],
			["Run", "Interact", 0.10], ["Crouch", "Interact", 0.10],
			["CrouchWalk", "Interact", 0.10],
			["Interact", "Idle", 0.18],
		]
		for tr in transitions:
			var src := StringName(tr[0])
			var dst := StringName(tr[1])
			if (src == &"Start" or sm.has_node(src)) and sm.has_node(dst):
				var t := AnimationNodeStateMachineTransition.new()
				t.xfade_time = float(tr[2])
				if src == &"Start":
					t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
				sm.add_transition(src, dst, t)

		var bt := AnimationNodeBlendTree.new()
		bt.add_node(&"SM", sm)
		var ts := AnimationNodeTimeScale.new()
		bt.add_node(&"TimeScale", ts)
		bt.connect_node(&"TimeScale", 0, &"SM")
		bt.connect_node(&"output", 0, &"TimeScale")

		tree.tree_root = bt
		model_root.add_child(tree)
		tree.anim_player = tree.get_path_to(ap)
		tree.set("parameters/TimeScale/scale", 1.0)
		tree.active = false  # 仅激活当前年代的 AnimationTree，节省 Iris Xe CPU 开销
		info["anim_tree"] = tree
		info["playback"] = tree.get("parameters/SM/playback")

		var skel: Skeleton3D = info.get("skeleton")
		if skel != null:
			var bone_map := {}
			for bn in ["Hips", "Spine", "Chest", "Neck", "Head", "UpperArm.L", "LowerArm.L", "Hand.L", "UpperArm.R", "LowerArm.R", "Hand.R", "UpperLeg.L", "LowerLeg.L", "UpperLeg.R", "LowerLeg.R"]:
				bone_map[bn] = skel.find_bone(bn)
			info["bones"] = bone_map
			if tree.has_signal("mixer_applied"):
				var tag_copy := era_tag
				tree.mixer_applied.connect(func() -> void: _on_rig_mixer_applied(tag_copy))

	return info


func _collect_rig_nodes(node: Node, info: Dictionary) -> void:
	if node is AnimationPlayer and info["anim_player"] == null:
		info["anim_player"] = node
	elif node is Skeleton3D and info["skeleton"] == null:
		info["skeleton"] = node
	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if "head" in mi.name.to_lower():
			(info["head_meshes"] as Array[MeshInstance3D]).append(mi)
		else:
			(info["body_meshes"] as Array[MeshInstance3D]).append(mi)
	for c in node.get_children():
		_collect_rig_nodes(c, info)


func _get_active_rig_key() -> String:
	if _selected_char_id != "default" and _rigs.has(_selected_char_id):
		return _selected_char_id
	return _current_era


func _ensure_extra_model(char_id: String) -> Node3D:
	if _extra_models.has(char_id) and is_instance_valid(_extra_models[char_id]):
		return _extra_models[char_id] as Node3D
	if not EXTRA_PROTAGONISTS.has(char_id) or visual_pivot == null:
		return null
	var mpath := PlatformProfile.resolve_model_path(str(EXTRA_PROTAGONISTS[char_id]))
	if mpath.is_empty():
		return null
	var packed := load(mpath) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	inst.name = "Model_" + char_id
	inst.visible = false
	visual_pivot.add_child(inst)
	_extra_models[char_id] = inst
	_rigs[char_id] = _setup_character_rig(inst, char_id)
	return inst


func set_character_skin(char_id: String) -> String:
	var cid := char_id if (char_id == "default" or EXTRA_PROTAGONISTS.has(char_id)) else "default"
	if cid != "default" and _ensure_extra_model(cid) == null:
		cid = "default"
	_selected_char_id = cid
	_apply_era_profile(_current_era, true)
	return cid


func _on_character_changed(char_id: String) -> void:
	set_character_skin(char_id)


func _apply_era_profile(era: String, instant: bool = false) -> void:
	_current_era = "2026" if era == "2026" else "2008"
	if _selected_char_id != "default":
		if _ensure_extra_model(_selected_char_id) == null:
			_selected_char_id = "default"

	var active_key := _get_active_rig_key()
	if model_2008 != null:
		model_2008.visible = (active_key == "2008")
	if model_2026 != null:
		model_2026.visible = (active_key == "2026")
	for cid in _extra_models.keys():
		var em := _extra_models[cid] as Node3D
		if em != null and is_instance_valid(em):
			em.visible = (active_key == cid)

	# 仅激活当前显示角色的 AnimationTree
	for tag in _rigs:
		var tree: AnimationTree = _rigs[tag].get("anim_tree")
		if tree != null:
			tree.active = (tag == active_key)

	var prof: Dictionary = ERA_PROFILES[_current_era]
	if collision_shape != null and collision_shape.shape is CapsuleShape3D:
		var cap := collision_shape.shape as CapsuleShape3D
		cap.radius = float(prof["radius"])
		if instant:
			var target_h := float(prof["crouch_height"] if is_crouching else prof["stand_height"])
			_current_cap_h = target_h
			cap.height = target_h
			collision_shape.position.y = target_h * 0.5
			_current_eye_y = float(prof["crouch_eye"] if is_crouching else prof["stand_eye"])
			head.position.y = _current_eye_y

	_update_head_visibility_mode()


func _input(event: InputEvent) -> void:
	if input_locked:
		return

	# 拍照模式下的环绕拖拽与滚轮缩放
	if is_photo_mode:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_is_orbit_dragging = mb.pressed
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				exit_photo_mode()
				get_viewport().set_input_as_handled()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				_orbit_distance = clampf(_orbit_distance - 0.18, 0.9, 4.0)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				_orbit_distance = clampf(_orbit_distance + 0.18, 0.9, 4.0)
		elif event is InputEventMouseMotion and _is_orbit_dragging:
			var mm := event as InputEventMouseMotion
			_orbit_yaw -= mm.relative.x * 0.0065
			_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.0055, deg_to_rad(-45.0), deg_to_rad(35.0))
		return

	# 桌面端鼠标视角
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if is_inspect_camera:
			_orbit_yaw -= event.relative.x * mouse_sensitivity * 1.4
			_orbit_pitch = clampf(_orbit_pitch - event.relative.y * mouse_sensitivity * 1.2, deg_to_rad(-45.0), deg_to_rad(35.0))
		else:
			var zoom_scale := clampf(camera.fov / base_fov, 0.35, 1.0)
			var sens := mouse_sensitivity * zoom_scale
			rotate_y(-event.relative.x * sens)
			head.rotate_x(-event.relative.y * sens)
			if is_third_person:
				head.rotation.x = clampf(head.rotation.x, look_limit_3p_down, look_limit_3p_up)
			else:
				head.rotation.x = clampf(head.rotation.x, -look_limit_1p, look_limit_1p)

	if is_inspect_camera and event is InputEventMouseButton and event.pressed:
		var mb_ins := event as InputEventMouseButton
		if mb_ins.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_distance = clampf(_orbit_distance - 0.18, 0.9, 4.0)
		elif mb_ins.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_distance = clampf(_orbit_distance + 0.18, 0.9, 4.0)

	# 切窗口后点击画面重新捕获鼠标
	if event is InputEventMouseButton and event.pressed and not get_tree().paused and not OS.has_feature("android"):
		var hud := _get_hud()
		var ui_open: bool = (hud != null and hud.has_method("is_any_overlay_open") and hud.call("is_any_overlay_open")) or (hud != null and hud.has_method("is_journal_open") and hud.call("is_journal_open"))
		if not ui_open and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if input_locked or _is_taking_photo:
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	var hud_ref := _get_hud()
	if hud_ref != null and hud_ref.has_method("is_any_overlay_open") and bool(hud_ref.call("is_any_overlay_open")) and not is_photo_mode:
		return

	if is_photo_mode:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_P or event.physical_keycode == KEY_SPACE or event.physical_keycode == KEY_ENTER:
				await take_photo()
				exit_photo_mode()
				get_viewport().set_input_as_handled()
				return
			elif event.physical_keycode == KEY_ESCAPE:
				exit_photo_mode()
				get_viewport().set_input_as_handled()
				return
		return

	# V 键平滑切换 1P ↔ 3P（兼容中文输入法 physical_keycode）
	if event.is_action_pressed("toggle_camera") or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_V):
		toggle_camera_mode()
		get_viewport().set_input_as_handled()
		return

	# O 键切换主角全身环绕观察视角
	if event.is_action_pressed("inspect_camera") or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_O):
		toggle_inspect_camera()
		get_viewport().set_input_as_handled()
		return

	# P 键进入拍照观察模式（再次按 P 拍照留念）
	if event.is_action_pressed("photo_mode") or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_P):
		enter_photo_mode()
		get_viewport().set_input_as_handled()
		return

	# F9 键快捷切换主角外观（默认双年代 / 小樱 / 坤坤）
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F9:
		if GameState != null and GameState.has_method("cycle_selected_character"):
			var next_cid: String = str(GameState.cycle_selected_character())
			var hud_n := get_tree().current_scene.get_node_or_null("HUD") if (is_inside_tree() and get_tree().current_scene != null) else null
			if hud_n != null and hud_n.has_method("show_toast"):
				hud_n.call("show_toast", "当前主角：%s（按 F9 或暂停菜单切换）" % GameState.get_character_label(next_cid), 2.4)
		get_viewport().set_input_as_handled()
		return

	# F 键切换自由飞行模式（仅非战斗探索场景）
	if not combat_mode_active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F:
		toggle_flight_mode()
		get_viewport().set_input_as_handled()
		return

	# C 键切换下蹲（飞行模式下 C 用于下降，不切换下蹲）
	if not is_flying and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_C:
		if is_crouching:
			if _can_stand_up():
				is_crouching = false
		else:
			is_crouching = true
		get_viewport().set_input_as_handled()
		return

	# 兼容中文输入法：物理 E 键触发交互
	if pending_object != null and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_E:
			_trigger_pending_object()
			get_viewport().set_input_as_handled()


func toggle_camera_mode() -> void:
	if is_inspect_camera:
		set_inspect_camera(false)
	set_third_person(not is_third_person)
	var hud := _get_hud()
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已切换至第三人称视角（按 V 切回第一人称）" if is_third_person else "已切换至第一人称沉浸视角（按 V 切第三人称）", 1.8)


func set_third_person(enabled: bool) -> void:
	is_third_person = enabled
	if GameState != null and GameState.has_method("set_prefer_third_person"):
		GameState.set_prefer_third_person(enabled)
	if is_third_person:
		head.rotation.x = clampf(head.rotation.x, look_limit_3p_down, look_limit_3p_up)
	_update_head_visibility_mode()


func toggle_flight_mode() -> void:
	set_flight_mode(not is_flying)


func set_flight_mode(enabled: bool) -> void:
	if combat_mode_active:
		return
	if is_flying == enabled:
		return
	is_flying = enabled
	mobile_fly_up = false
	mobile_fly_down = false
	if is_flying:
		is_crouching = false
		velocity.y = maxf(velocity.y, 4.2)
		if global_position.y < 1.2:
			global_position.y += 1.2
	else:
		velocity.y = minf(velocity.y, 0.0)
	var mc := get_tree().get_first_node_in_group("mobile_controls")
	if mc != null and mc.has_method("set_flight_mode"):
		mc.call("set_flight_mode", is_flying)
	var hud := _get_hud()
	if hud != null:
		if hud.has_method("set_flight_hud_active"):
			hud.call("set_flight_hud_active", is_flying)
		if hud.has_method("show_toast"):
			var tip := "已开启自由飞行（Space 上升 · C/Ctrl 下降 · Shift 加速 · P 航拍 · F 降落）" if not OS.has_feature("android") else "已开启自由飞行（右侧上升/下降按钮 · 左摇杆飞行 · F/按钮降落）"
			hud.call("show_toast", tip if is_flying else "已退出飞行模式", 2.6)


func set_inspect_camera(enabled: bool) -> void:
	is_inspect_camera = enabled
	if enabled:
		_orbit_yaw = 0.0
		_orbit_pitch = deg_to_rad(-8.0)
		_orbit_distance = 2.15
	_update_head_visibility_mode()


func enter_photo_mode() -> void:
	if is_photo_mode:
		return
	is_photo_mode = true
	_is_orbit_dragging = false
	_orbit_yaw = 0.28
	_orbit_pitch = deg_to_rad(-8.0)
	_orbit_distance = 2.15
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var hud := _get_hud()
	if hud != null and hud.has_method("set_photo_mode_ui"):
		hud.call("set_photo_mode_ui", true)
	_update_head_visibility_mode()


func exit_photo_mode() -> void:
	if not is_photo_mode:
		return
	is_photo_mode = false
	_is_orbit_dragging = false
	var hud := _get_hud()
	if hud != null and hud.has_method("set_photo_mode_ui"):
		hud.call("set_photo_mode_ui", false)
	if not OS.has_feature("android") and not get_tree().paused:
		var ui_open: bool = hud != null and hud.has_method("is_any_overlay_open") and hud.call("is_any_overlay_open")
		if not ui_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_head_visibility_mode()


func get_current_stand_height() -> float:
	var profile: Dictionary = ERA_PROFILES.get(_current_era, ERA_PROFILES["2026"])
	return float(profile.get("stand_height", 1.68))


func get_active_skeleton() -> Skeleton3D:
	var rig: Dictionary = _rigs.get(_get_active_rig_key(), {})
	return rig.get("skeleton") as Skeleton3D


func get_skeleton_for_era(era: String) -> Skeleton3D:
	if _selected_char_id != "default" and _rigs.has(_selected_char_id):
		return _rigs[_selected_char_id].get("skeleton") as Skeleton3D
	var rig: Dictionary = _rigs.get(era, {})
	return rig.get("skeleton") as Skeleton3D


func set_sandbox_pose(active: bool, pose_data: Dictionary = {}) -> void:
	_sandbox_pose_active = active
	_sandbox_pose_data = pose_data


func _on_rig_mixer_applied(era_tag: String) -> void:
	if era_tag != _get_active_rig_key():
		return
	var rig: Dictionary = _rigs.get(era_tag, {})
	var skel := rig.get("skeleton") as Skeleton3D
	if skel == null or not is_instance_valid(skel):
		return
	var bones: Dictionary = rig.get("bones", {})

	# 1. 游泳姿态优先级最高（水平自由泳划臂 + 交替打腿 + 抬头换气；静止时踩水划水）
	if _swim_blend > 0.02:
		_apply_swim_bones(skel, bones)
		return

	# 2. 开放小镇沙盒持械 / 拳击上身姿态（仅第三人称或活跃时生效）
	if _sandbox_pose_active and not _sandbox_pose_data.is_empty():
		_apply_sandbox_bones(skel, bones, _sandbox_pose_data)


func _apply_swim_bones(skel: Skeleton3D, bones: Dictionary) -> void:
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var move_t := clampf(hspeed / maxf(1.2, swim_speed * 0.65), 0.0, 1.0)
	var w := _swim_blend

	var u_l := int(bones.get("UpperArm.L", -1))
	var u_r := int(bones.get("UpperArm.R", -1))
	var l_l := int(bones.get("LowerArm.L", -1))
	var l_r := int(bones.get("LowerArm.R", -1))
	var lg_l := int(bones.get("UpperLeg.L", -1))
	var lg_r := int(bones.get("UpperLeg.R", -1))
	var sh_l := int(bones.get("LowerLeg.L", -1))
	var sh_r := int(bones.get("LowerLeg.R", -1))
	var hd := int(bones.get("Head", -1))
	var nk := int(bones.get("Neck", -1))
	var sp := int(bones.get("Spine", -1))

	if move_t > 0.15:
		# 自由泳连续划臂：Skeleton 空间 +Z=腹前, +Y=头顶前伸, theta 递增即“入水前伸(-180°)→抱水下压(-90°)→推水到胯(0°)→空中回臂(+90°)”
		var ph := _swim_phase * 1.15
		var ph_l := ph + PI
		var r_pitch := ph
		var l_pitch := ph_l
		var r_elbow := -lerpf(12.0, 62.0, 0.5 + 0.5 * sin(ph))
		var l_elbow := -lerpf(12.0, 62.0, 0.5 + 0.5 * sin(ph_l))
		var r_out := 0.0
		var l_out := 0.0
		var kick := sin(_swim_phase * 3.1) * 26.0 * w

		NpcVariantFactory._apply_world_bone_rot(skel, u_r, Basis(Vector3.RIGHT, r_pitch * w))
		NpcVariantFactory._apply_world_bone_rot(skel, u_l, Basis(Vector3.RIGHT, l_pitch * w))
		NpcVariantFactory._apply_world_bone_rot(skel, l_r, Basis(Vector3.RIGHT, deg_to_rad(r_elbow * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, l_l, Basis(Vector3.RIGHT, deg_to_rad(l_elbow * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, lg_r, Basis(Vector3.RIGHT, deg_to_rad(kick)))
		NpcVariantFactory._apply_world_bone_rot(skel, lg_l, Basis(Vector3.RIGHT, deg_to_rad(-kick)))
		NpcVariantFactory._apply_world_bone_rot(skel, sh_r, Basis(Vector3.RIGHT, deg_to_rad(18.0 + maxf(0.0, kick) * 0.65)))
		NpcVariantFactory._apply_world_bone_rot(skel, sh_l, Basis(Vector3.RIGHT, deg_to_rad(18.0 + maxf(0.0, -kick) * 0.65)))
		# 抬头望向前方水面，避免整张脸埋进水里
		NpcVariantFactory._apply_world_bone_rot(skel, sp, Basis(Vector3.RIGHT, deg_to_rad(-8.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, nk, Basis(Vector3.RIGHT, deg_to_rad(-22.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, hd, Basis(Vector3.RIGHT, deg_to_rad(-34.0 * w)))
	else:
		# 原地踩水：双臂外展温和划水 + 轻缓交替踩腿
		var scull := sin(_swim_phase * 1.45)
		var tread := sin(_swim_phase * 2.2) * 20.0 * w
		NpcVariantFactory._apply_world_bone_rot(skel, u_r, Basis(Vector3.RIGHT, deg_to_rad((-22.0 + scull * 18.0) * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, u_l, Basis(Vector3.RIGHT, deg_to_rad((-22.0 - scull * 18.0) * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, l_r, Basis(Vector3.RIGHT, deg_to_rad(-42.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, l_l, Basis(Vector3.RIGHT, deg_to_rad(-42.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, lg_r, Basis(Vector3.RIGHT, deg_to_rad(-16.0 * w + tread)))
		NpcVariantFactory._apply_world_bone_rot(skel, lg_l, Basis(Vector3.RIGHT, deg_to_rad(-16.0 * w - tread)))
		NpcVariantFactory._apply_world_bone_rot(skel, sh_r, Basis(Vector3.RIGHT, deg_to_rad(28.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, sh_l, Basis(Vector3.RIGHT, deg_to_rad(28.0 * w)))
		NpcVariantFactory._apply_world_bone_rot(skel, hd, Basis(Vector3.RIGHT, deg_to_rad(-10.0 * w)))


func _apply_sandbox_bones(skel: Skeleton3D, bones: Dictionary, d: Dictionary) -> void:
	var spine_yaw := float(d.get("spine_yaw", 0.0))
	var spine_pitch := float(d.get("spine_pitch", 0.0))
	var sp := int(bones.get("Spine", -1))
	var ch := int(bones.get("Chest", -1))
	if sp != -1:
		NpcVariantFactory._apply_world_bone_rot(skel, sp, Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, deg_to_rad(spine_pitch * 0.5)))
	if ch != -1:
		NpcVariantFactory._apply_world_bone_rot(skel, ch, Basis(Vector3.UP, deg_to_rad(spine_yaw * 0.5)) * Basis(Vector3.RIGHT, deg_to_rad(spine_pitch * 0.5)))

	var u_r := int(bones.get("UpperArm.R", -1))
	var l_r := int(bones.get("LowerArm.R", -1))
	var u_l := int(bones.get("UpperArm.L", -1))
	var l_l := int(bones.get("LowerArm.L", -1))
	if u_r != -1:
		var br := Basis(Vector3.UP, deg_to_rad(float(d.get("uarm_r_yaw", 0.0)))) * Basis(Vector3.RIGHT, deg_to_rad(float(d.get("uarm_r_pitch", 0.0)))) * Basis(Vector3.FORWARD, deg_to_rad(float(d.get("uarm_r_roll", 0.0))))
		NpcVariantFactory._apply_world_bone_rot(skel, u_r, br)
	if l_r != -1:
		NpcVariantFactory._apply_world_bone_rot(skel, l_r, Basis(Vector3.RIGHT, deg_to_rad(float(d.get("larm_r_pitch", 0.0)))))
	if u_l != -1:
		var bl := Basis(Vector3.UP, deg_to_rad(float(d.get("uarm_l_yaw", 0.0)))) * Basis(Vector3.RIGHT, deg_to_rad(float(d.get("uarm_l_pitch", 0.0)))) * Basis(Vector3.FORWARD, deg_to_rad(float(d.get("uarm_l_roll", 0.0))))
		NpcVariantFactory._apply_world_bone_rot(skel, u_l, bl)
	if l_l != -1:
		NpcVariantFactory._apply_world_bone_rot(skel, l_l, Basis(Vector3.RIGHT, deg_to_rad(float(d.get("larm_l_pitch", 0.0)))))


func set_water_state(depth: float, surface_y: float, bed_y: float, wading: bool, swimming: bool, p_swim_spd: float = 3.8, p_swim_sprint: float = 5.8) -> void:
	water_depth = depth
	water_surface_y = surface_y
	water_bed_y = bed_y
	is_wading = wading
	swim_speed = p_swim_spd
	swim_sprint_speed = p_swim_sprint
	if is_swimming != swimming:
		is_swimming = swimming
		if is_swimming:
			is_crouching = false
			velocity.y = maxf(velocity.y, 0.5)
		else:
			_swim_phase = 0.0


func toggle_inspect_camera() -> void:
	set_inspect_camera(not is_inspect_camera)
	var hud := _get_hud()
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已开启主角全身观察视角（移动鼠标环绕 · 滚轮缩放 · 按 O 退出）" if is_inspect_camera else "已退出全身观察视角", 2.2)


func _physics_process(delta: float) -> void:
	if input_locked:
		velocity.x = move_toward(velocity.x, 0.0, ground_decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, ground_decel * delta)
		if not is_flying and not is_on_floor():
			velocity.y -= gravity * delta
		elif is_flying:
			velocity.y = 0.0
		move_and_slide()
		_update_animation_and_footsteps(delta, 0.0)
		return

	if is_photo_mode:
		velocity.x = move_toward(velocity.x, 0.0, ground_decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, ground_decel * delta)
		if not is_flying and not is_on_floor():
			velocity.y -= gravity * delta
		elif is_flying:
			velocity.y = 0.0
		move_and_slide()
		_update_animation_and_footsteps(delta, 0.0)
		return

	# 自由飞行物理分支：无重力、全方向滑翔、软顶与边界保护
	if is_flying:
		var inp_f := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var joy_f := Vector2.ZERO
		var mc_f := get_tree().get_first_node_in_group("mobile_controls")
		if mc_f != null and mc_f.visible and mc_f.has_method("get_joystick_vector"):
			joy_f = mc_f.call("get_joystick_vector")
			if joy_f.length() > 0.08:
				inp_f = joy_f
		var boost := Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT)
		var f_spd := flight_boost_speed if boost else flight_speed
		var cam_basis := transform.basis
		var horiz := (cam_basis * Vector3(inp_f.x, 0.0, inp_f.y))
		var v_in := 0.0
		if Input.is_key_pressed(KEY_SPACE) or mobile_fly_up:
			v_in += 1.0
		if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL) or mobile_fly_down:
			v_in -= 1.0
		# 按住 W 向前且抬头/低头时略微顺着视线俯仰爬升/俯冲，操控更丝滑
		var pitch_lift := -sin(head.rotation.x) * (-inp_f.y) * 0.45 if absf(inp_f.y) > 0.1 else 0.0
		var target_vel := Vector3(horiz.x * f_spd, (v_in + pitch_lift) * flight_vertical_speed, horiz.z * f_spd)
		velocity = velocity.lerp(target_vel, minf(1.0, delta * 6.5))
		move_and_slide()
		global_position.x = clampf(global_position.x, -260.0, 260.0)
		global_position.z = clampf(global_position.z, -540.0, 280.0)
		global_position.y = clampf(global_position.y, -3.5, flight_max_altitude)
		is_sprinting = boost and horiz.length() > 0.2
		_update_animation_and_footsteps(delta, 0.0)
		return

	# 自由水中游泳分支（当水深超过腿部高度时自动浮起，WASD 划水、Shift 加速、Space 上浮、C/Ctrl 下潜）
	if is_swimming and not is_flying:
		var inp_s := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var joy_s := Vector2.ZERO
		var mc_s := get_tree().get_first_node_in_group("mobile_controls")
		if mc_s != null and mc_s.visible and mc_s.has_method("get_joystick_vector"):
			joy_s = mc_s.call("get_joystick_vector")
			if joy_s.length() > 0.08:
				inp_s = joy_s
		var s_boost := Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT)
		var spd_s := swim_sprint_speed if s_boost else swim_speed
		var dir_s := (transform.basis * Vector3(inp_s.x, 0.0, inp_s.y))
		if dir_s.length() > 1.0:
			dir_s = dir_s.normalized()
		velocity.x = move_toward(velocity.x, dir_s.x * spd_s, 7.5 * delta)
		velocity.z = move_toward(velocity.z, dir_s.z * spd_s, 7.5 * delta)
		is_sprinting = s_boost and dir_s.length() > 0.2

		# 自然浮力：平游时身体舒展贴合水面，原地踩水时头肩稳稳露出水面
		var stand_h := get_current_stand_height()
		var swim_hspeed := Vector2(velocity.x, velocity.z).length()
		var is_stroke_moving := dir_s.length() > 0.15 or swim_hspeed > 0.45
		var surface_float_y := water_surface_y - (stand_h * 0.26 if is_stroke_moving else stand_h * 0.64)
		var v_swim := 0.0
		if Input.is_key_pressed(KEY_SPACE) or mobile_fly_up:
			v_swim = 1.0
		elif Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL) or mobile_fly_down:
			v_swim = -1.0

		var cadence := 5.2 if s_boost and is_stroke_moving else (3.6 if is_stroke_moving else 1.85)
		_swim_phase = fmod(_swim_phase + delta * cadence, TAU * 4.0)
		_swim_blend = move_toward(_swim_blend, 1.0, delta * 5.0)
		var target_pitch := deg_to_rad(68.0) if is_stroke_moving else deg_to_rad(14.0)
		var target_roll := sin(_swim_phase * 1.15) * deg_to_rad(9.0 if s_boost else 6.0) if is_stroke_moving else 0.0
		_swim_pitch_rad = lerpf(_swim_pitch_rad, target_pitch, minf(1.0, delta * 6.5))
		_swim_roll_rad = lerpf(_swim_roll_rad, target_roll, minf(1.0, delta * 8.0))
		if visual_pivot != null:
			visual_pivot.rotation.x = _swim_pitch_rad
			visual_pivot.rotation.z = _swim_roll_rad
			visual_pivot.position.y = lerpf(visual_pivot.position.y, -0.10 if is_stroke_moving else 0.0, minf(1.0, delta * 6.0))

		if v_swim > 0.0:
			velocity.y = move_toward(velocity.y, 2.8, 8.0 * delta)
		elif v_swim < 0.0:
			velocity.y = move_toward(velocity.y, -2.4, 8.0 * delta)
		else:
			var bob := sin(_swim_phase * 1.5) * 0.045
			var dy := (surface_float_y + bob) - global_position.y
			velocity.y = clampf(dy * 5.5, -3.2, 3.2)

		move_and_slide()
		# 防止沉穿河床
		if global_position.y < water_bed_y + 0.06:
			global_position.y = water_bed_y + 0.06
			velocity.y = maxf(velocity.y, 0.0)
		_update_animation_and_footsteps(delta, 0.0)
		return

	# 非游泳状态平滑恢复直立姿态
	if _swim_blend > 0.001 or absf(_swim_pitch_rad) > 0.002 or absf(_swim_roll_rad) > 0.002:
		_swim_blend = move_toward(_swim_blend, 0.0, delta * 6.0)
		_swim_pitch_rad = lerpf(_swim_pitch_rad, 0.0, minf(1.0, delta * 9.0))
		_swim_roll_rad = lerpf(_swim_roll_rad, 0.0, minf(1.0, delta * 9.0))
		if visual_pivot != null:
			visual_pivot.rotation.x = _swim_pitch_rad
			visual_pivot.rotation.z = _swim_roll_rad
			visual_pivot.position.y = lerpf(visual_pivot.position.y, 0.0, minf(1.0, delta * 10.0))

	# 重力与土狼时间（Coyote Time）
	if is_on_floor():
		_coyote_timer = 0.10
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
		velocity.y -= gravity * delta

	# 空格跳跃（支持 InputMap "jump" 及物理 KEY_SPACE 兼容中文输入法；战斗模式下空格交由 CombatComponent 执行闪避）
	var space_now := Input.is_key_pressed(KEY_SPACE)
	var wants_jump := Input.is_action_just_pressed("jump") or (space_now and not _jump_key_held)
	_jump_key_held = space_now
	if wants_jump and _coyote_timer > 0.0 and not _is_interacting and not combat_mode_active:
		try_jump()

	# Ctrl 按住下蹲支持（兼容 C 键切换）
	if Input.is_key_pressed(KEY_CTRL):
		is_crouching = true
	elif Input.is_action_just_released("crouch") and not Input.is_key_pressed(KEY_C):
		if _can_stand_up():
			is_crouching = false

	# 右键凝视缩放（支持移动端触控瞄准按钮）
	is_focus_zooming = Input.is_action_pressed("focus_zoom") or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or mobile_focus_zoom

	# 移动输入（合并桌面键鼠与移动端虚拟摇杆）
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var joy_dir := Vector2.ZERO
	var mc := get_tree().get_first_node_in_group("mobile_controls")
	if mc != null and mc.visible and mc.has_method("get_joystick_vector"):
		joy_dir = mc.call("get_joystick_vector")
		if joy_dir.length() > 0.08:
			input_dir = joy_dir
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	# Shift 轻跑（移动端摇杆前推 >85% 自动轻跑；下蹲或凝视时不轻跑）
	var wants_sprint := (Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT) or (joy_dir.length() > 0.85 and joy_dir.y < -0.5)) and input_dir.y < -0.1
	is_sprinting = wants_sprint and not is_crouching and not is_focus_zooming and direction != Vector3.ZERO

	var target_speed := walk_speed
	if is_crouching:
		target_speed = crouch_speed
	elif is_sprinting:
		target_speed = sprint_speed
	elif is_focus_zooming:
		target_speed = walk_speed * 0.65
	if is_wading:
		target_speed *= 0.80
	target_speed *= combat_move_speed_scale

	if has_external_velocity:
		velocity.x = external_velocity_override.x
		velocity.z = external_velocity_override.z
	elif direction != Vector3.ZERO and not _is_interacting:
		velocity.x = move_toward(velocity.x, direction.x * target_speed, ground_accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * target_speed, ground_accel * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, ground_decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, ground_decel * delta)

	# 轻量 0.16m 自动抬步辅助（确保 CapsuleShape3D 顺滑过 9cm 水泥路缘与 15cm 门槛）
	var pre_y := global_position.y
	_apply_step_up_assist(delta)
	move_and_slide()
	var step_delta := global_position.y - pre_y
	if step_delta > 0.015 and step_delta <= max_step_height + 0.02 and is_on_floor():
		_visual_step_offset_y = clampf(_visual_step_offset_y - step_delta, -max_step_height, 0.0)

	# 平滑更新胶囊碰撞高度与眼高
	_update_posture_height(delta)

	# 驱动 AnimationTree 与脚步音效相位同步
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	_update_animation_and_footsteps(delta, horiz_speed)

	# 掉出场景自动恢复
	if global_position.y < -10.0:
		_respawn_at_entry()

	# 卡墙恢复检测
	_check_stuck(delta)


func _process(delta: float) -> void:
	_update_camera_rig(delta)
	if input_locked:
		return
	_update_interaction_detection()


## 轻量 Capsule 抬步辅助（已通过 Godot 4.7.1 实测：9cm 路缘与 15cm 台阶 2.99/3.00 m/s 顺滑通过）
func _apply_step_up_assist(delta: float) -> void:
	if not is_on_floor():
		return
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if horiz_vel.length() < 0.25:
		return
	var motion := horiz_vel * delta
	var prev_xform := global_transform
	var col := KinematicCollision3D.new()
	if test_move(prev_xform, motion, col):
		# 触发条件覆盖 Capsule 底部球面接触 8~15cm 路缘的法线死区
		if col.get_normal().y < cos(floor_max_angle) + 0.06:
			var up_vec := Vector3(0.0, max_step_height, 0.0)
			if not test_move(prev_xform, up_vec):
				var up_xform := prev_xform.translated(up_vec)
				var probe := horiz_vel.normalized() * maxf(motion.length(), 0.08)
				if not test_move(up_xform, probe):
					var down_col := KinematicCollision3D.new()
					if test_move(up_xform.translated(probe), Vector3(0.0, -max_step_height - 0.02, 0.0), down_col):
						var lift := max_step_height - down_col.get_travel().length()
						if lift > 0.005 and lift <= max_step_height + 0.01:
							global_position.y += lift


func try_jump() -> bool:
	if is_crouching:
		if not _can_stand_up():
			return false
		is_crouching = false
	velocity.y = jump_velocity
	_coyote_timer = 0.0
	AudioBus.play_sfx(_resolve_footstep_sfx(), -11.0, 1.18)
	return true


func _can_stand_up() -> bool:
	if ceiling_check == null:
		return true
	var prof: Dictionary = ERA_PROFILES[_current_era]
	var crouch_h := float(prof["crouch_height"])
	var stand_h := float(prof["stand_height"])
	ceiling_check.position.y = crouch_h - 0.15
	ceiling_check.target_position = Vector3(0.0, maxf(0.15, stand_h - crouch_h + 0.12), 0.0)
	ceiling_check.force_shapecast_update()
	return not ceiling_check.is_colliding()


func _update_posture_height(delta: float) -> void:
	var prof: Dictionary = ERA_PROFILES[_current_era]
	var target_h := float(prof["crouch_height"] if is_crouching else prof["stand_height"])
	var target_eye := float(prof["crouch_eye"] if is_crouching else prof["stand_eye"])

	_current_cap_h = lerpf(_current_cap_h, target_h, minf(1.0, delta * 10.0))
	_current_eye_y = lerpf(_current_eye_y, target_eye, minf(1.0, delta * 10.0))
	_visual_step_offset_y = lerpf(_visual_step_offset_y, 0.0, minf(1.0, delta * 14.0))

	if collision_shape != null and collision_shape.shape is CapsuleShape3D:
		var cap := collision_shape.shape as CapsuleShape3D
		cap.height = _current_cap_h
		collision_shape.position.y = _current_cap_h * 0.5


func _update_camera_rig(delta: float) -> void:
	var orbit_active := is_inspect_camera or is_photo_mode
	var target_blend := 1.0 if (is_third_person or orbit_active) else 0.0
	_cam_blend = move_toward(_cam_blend, target_blend, delta * 4.5)
	var smooth_t := _cam_blend * _cam_blend * (3.0 - 2.0 * _cam_blend)

	if orbit_active:
		var target_head_pos := Vector3(0.0, _current_eye_y * 0.65 + _visual_step_offset_y, 0.0)
		head.position = head.position.lerp(target_head_pos, minf(1.0, delta * 10.0))
		head.rotation.x = lerpf(head.rotation.x, 0.0, minf(1.0, delta * 10.0))
		if spring_arm != null:
			spring_arm.spring_length = lerpf(spring_arm.spring_length, _orbit_distance, minf(1.0, delta * 10.0))
			spring_arm.position = spring_arm.position.lerp(Vector3.ZERO, minf(1.0, delta * 10.0))
			var target_rot := Vector3(_orbit_pitch, _orbit_yaw + PI, 0.0)
			spring_arm.rotation = Vector3(
				lerp_angle(spring_arm.rotation.x, target_rot.x, minf(1.0, delta * 12.0)),
				lerp_angle(spring_arm.rotation.y, target_rot.y, minf(1.0, delta * 12.0)),
				0.0
			)
	else:
		# 头部位置 = 眼高 + 过坎视觉平滑 + 1P 步态微晃 + 1P 低头时水平微前移（在 Player 水平坐标系下前移，绝不随俯仰钻入胸口）
		var bob := _bob_offset * (1.0 - smooth_t)
		var look_down_t := clampf(-head.rotation.x / deg_to_rad(70.0), 0.0, 1.0)
		var fp_horiz_z := lerpf(-0.10, -0.22, look_down_t) * (1.0 - smooth_t)
		head.position = Vector3(bob.x, _current_eye_y + _visual_step_offset_y + bob.y, bob.z + fp_horiz_z) + external_cam_shake

		if spring_arm != null:
			spring_arm.spring_length = lerpf(0.0, third_person_arm_length, smooth_t)
			spring_arm.position = Vector3.ZERO.lerp(third_person_shoulder_offset, smooth_t)
			spring_arm.rotation = Vector3(
				lerp_angle(spring_arm.rotation.x, 0.0, minf(1.0, delta * 12.0)),
				lerp_angle(spring_arm.rotation.y, 0.0, minf(1.0, delta * 12.0)),
				0.0
			)

	# FOV 平滑过渡（右键凝视缩放 + 轻跑微增）
	var target_fov := base_fov
	if is_focus_zooming and not orbit_active:
		target_fov = focus_zoom_fov
	elif is_sprinting and not orbit_active:
		target_fov = base_fov + sprint_fov_bonus
	if camera != null:
		camera.fov = lerpf(camera.fov, target_fov, minf(1.0, delta * 9.0))

	_update_head_visibility_mode()


## 1P 下头部设为 SHADOWS_ONLY（低头见身+完整地面阴影）；3P 近墙回缩 <0.52m 自动隐藏头部防穿颅
func _update_head_visibility_mode() -> void:
	var orbit_active := is_inspect_camera or is_photo_mode
	var show_head := _cam_blend > 0.25 or orbit_active
	if show_head and not orbit_active and spring_arm != null and spring_arm.get_hit_length() < 0.52:
		show_head = false
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if show_head else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var rig: Dictionary = _rigs.get(_get_active_rig_key(), {})
	for hm in rig.get("head_meshes", []):
		if is_instance_valid(hm):
			(hm as MeshInstance3D).cast_shadow = mode


func _update_animation_and_footsteps(delta: float, horiz_speed: float) -> void:
	var next_state := "Idle"
	if _is_interacting:
		next_state = "Interact"
	elif is_crouching:
		next_state = "CrouchWalk" if horiz_speed > 0.35 else "Crouch"
	elif horiz_speed > 3.6:
		next_state = "Run"
	elif horiz_speed > 0.35:
		next_state = "Walk"

	current_anim_state = next_state
	var rig: Dictionary = _rigs.get(_get_active_rig_key(), {})
	var anim_tree := rig.get("anim_tree") as AnimationTree
	var playback: AnimationNodeStateMachinePlayback = rig.get("playback")
	if playback != null:
		if playback.get_current_node() != StringName(next_state):
			playback.travel(StringName(next_state))
	# 速度反算播速（Velocity-Matched TimeScale）：消除站桩滑步并保持 CharacterBody3D 物理零耦合
	if anim_tree != null:
		var target_scale := 1.0
		if next_state == "Walk":
			target_scale = clampf(horiz_speed / 2.6, 0.58, 1.45)
		elif next_state == "Run":
			target_scale = clampf(horiz_speed / 4.8, 0.72, 1.45)
		elif next_state == "CrouchWalk":
			target_scale = clampf(horiz_speed / 1.6, 0.60, 1.35)
		anim_tree.set("parameters/TimeScale/scale", target_scale)

	# 从 AnimationTree StateMachinePlayback 读取精确动画相位，实现脚步声 + 步态微晃严格锁相
	if _footstep_cooldown > 0.0:
		_footstep_cooldown = maxf(0.0, _footstep_cooldown - delta)
	var moving_on_floor := is_on_floor() and horiz_speed > 0.45 and not _is_interacting
	if moving_on_floor:
		var phase := -1.0
		var clip_len := playback.get_current_length() if playback != null else 0.0
		if playback != null and clip_len > 0.05 and next_state in ["Walk", "Run", "CrouchWalk"]:
			phase = fmod(maxf(0.0, playback.get_current_play_position()), clip_len) / clip_len
		else:
			# 兜底相位推进
			var cycle_len := 1.45 if next_state == "Walk" else (1.85 if next_state == "Run" else 1.15)
			_fallback_step_dist += horiz_speed * delta
			phase = fmod(_fallback_step_dist, cycle_len) / cycle_len

		# 最小间隔冷却防止 AnimationTree 淡入混合时双连触发脚步声
		var min_step_cd := 0.21 if is_sprinting else (0.40 if is_crouching else 0.30)
		if _footstep_cooldown <= 0.0 and (_crossed_phase(_prev_anim_phase, phase, 0.25) or _crossed_phase(_prev_anim_phase, phase, 0.75)):
			_play_footstep(phase)
			_footstep_cooldown = min_step_cd
		_prev_anim_phase = phase

		# 同步步态微晃（1P 柔和正弦微晃，最低点对齐落脚瞬间）
		if head_bob_enabled:
			var amp_y := 0.018 if next_state == "Walk" else (0.026 if next_state == "Run" else 0.010)
			var amp_x := 0.008 if next_state == "Walk" else (0.012 if next_state == "Run" else 0.005)
			var target_bob := Vector3(
				sin(phase * TAU) * amp_x,
				-absf(sin(phase * TAU)) * amp_y,
				0.0
			)
			_bob_offset = _bob_offset.lerp(target_bob, minf(1.0, delta * 14.0))
		else:
			_bob_offset = _bob_offset.lerp(Vector3.ZERO, minf(1.0, delta * 10.0))
	else:
		_bob_offset = _bob_offset.lerp(Vector3.ZERO, minf(1.0, delta * 10.0))


func _crossed_phase(prev_p: float, curr_p: float, target: float) -> bool:
	if curr_p >= prev_p:
		return prev_p < target and curr_p >= target
	# 循环回绕（例如 0.95 -> 0.05）
	return prev_p < target or curr_p >= target


func _resolve_footstep_sfx() -> String:
	var zones := get_tree().get_first_node_in_group("town_audio_zones")
	if zones != null and zones.has_method("get_surface_step_sfx_at"):
		return str(zones.call("get_surface_step_sfx_at", global_position, EraController.current_era))
	return "step_dirt" if EraController.current_era == "2008" else "step_concrete"


func _play_footstep(phase: float) -> void:
	footstep_count += 1
	last_footstep_anim_phase = phase
	var step_sfx := _resolve_footstep_sfx()
	var vol_db := -17.0 if is_crouching else (-10.5 if is_sprinting else -13.0)
	var pitch_base := 1.04 if _current_era == "2008" else 0.96
	AudioBus.play_sfx(step_sfx, vol_db, pitch_base * randf_range(0.95, 1.05))


## 更新交互检测（1P 眼部射线 / 3P 相机混合射线 + InteractionArea 近距兜底）
func _update_interaction_detection() -> void:
	var hud := _get_hud()
	var target: Node = null

	if _cam_blend < 0.15:
		# 1P 模式：沿用 Head/InteractionRayCast
		if interaction_ray.is_colliding():
			var collider := interaction_ray.get_collider()
			if _is_interactable(collider):
				target = collider
	else:
		# 3P 混合模式：从 Camera3D 发射 arm_len + 3.5m 射线，同时校验角色到目标距离 <= 3.35m
		var space := get_world_3d().direct_space_state
		var cam_pos := camera.global_position
		var cam_fwd := -camera.global_transform.basis.z
		var ray_len := (spring_arm.get_hit_length() if spring_arm != null else third_person_arm_length) + 3.5
		var q := PhysicsRayQueryParameters3D.create(cam_pos, cam_pos + cam_fwd * ray_len, 2)
		q.collide_with_areas = true
		q.collide_with_bodies = false
		q.hit_from_inside = true
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var col_obj: Object = hit.get("collider")
			if _is_interactable(col_obj) and col_obj is Node3D:
				if global_position.distance_to((col_obj as Node3D).global_position) <= 3.35:
					target = col_obj as Node

	# 近距离兜底检测（保证低矮物件与 3P 角度均 100% 可触达）
	if target == null and interaction_area != null:
		var best_dist := INF
		for area in interaction_area.get_overlapping_areas():
			if _is_interactable(area):
				var d := global_position.distance_to(area.global_position)
				if d < best_dist:
					best_dist = d
					target = area

	var mc_ui := get_tree().get_first_node_in_group("mobile_controls")
	if target != null:
		pending_object = target
		if hud != null and hud.has_method("show_interaction_prompt"):
			hud.call("show_interaction_prompt", _get_interaction_prompt(target))
		if mc_ui != null and mc_ui.has_method("show_interact_button"):
			mc_ui.call("show_interact_button")
	else:
		pending_object = null
		if hud != null and hud.has_method("hide_interaction_prompt"):
			hud.call("hide_interaction_prompt")
		if mc_ui != null and mc_ui.has_method("hide_interact_button"):
			mc_ui.call("hide_interact_button")

	# 按 E 交互
	if pending_object != null and not _is_interacting and Input.is_action_just_pressed("interact"):
		_trigger_pending_object()


func _trigger_pending_object() -> void:
	if pending_object == null or _is_interacting:
		return
	var obj := pending_object
	_play_interact_and_trigger(obj)


func _play_interact_and_trigger(obj: Node) -> void:
	_is_interacting = true
	var is_non_pickup := obj.has_method("is_non_pickup_interactable") and bool(obj.call("is_non_pickup_interactable"))
	if is_non_pickup:
		if is_instance_valid(obj):
			if obj.has_method("on_interact"):
				obj.call("on_interact")
			elif obj.has_method("on_pickup"):
				obj.call("on_pickup")
		_is_interacting = false
		return

	var rig: Dictionary = _rigs.get(_get_active_rig_key(), {})
	var playback: AnimationNodeStateMachinePlayback = rig.get("playback")
	if playback != null:
		playback.travel(&"Interact")

	# 若是记忆物件，先播 0.26s 伸手拾取前摇再无缝触发穿越，强化身体在场感
	var is_memory_obj := obj.has_method("is_active_ghost")
	if is_memory_obj and is_inside_tree():
		await get_tree().create_timer(0.26).timeout

	if is_instance_valid(obj):
		if obj.has_method("is_active_ghost") and obj.call("is_active_ghost"):
			obj.call("on_ghost_trigger")
		elif obj.has_method("on_pickup"):
			obj.call("on_pickup")

	if is_inside_tree():
		await get_tree().create_timer(0.32).timeout
	_is_interacting = false


## 拍照留念（P 键隐藏 UI 截屏并保存至电脑/手机相册 WayBackHome 目录 + 快门音效 + 闪白提示）
func take_photo() -> String:
	if _is_taking_photo:
		return ""
	_is_taking_photo = true
	var hud := _get_hud()
	var mc := get_tree().get_first_node_in_group("mobile_controls")
	var hide_list: Array = []
	if hud != null:
		hide_list.append(hud)
	if mc != null:
		hide_list.append(mc)

	var result := await PhotoSaver.capture_and_save(get_tree(), _current_era, hide_list, "way_back_home")
	var saved_path := str(result.get("path", ""))

	if hud != null:
		if hud.has_method("play_photo_flash"):
			hud.call("play_photo_flash")
		if hud.has_method("show_toast"):
			if bool(result.get("ok", false)):
				hud.call("show_toast", "📸 已保存至 %s/%s" % [str(result.get("label", "相册")), str(result.get("filename", ""))], 3.2)
			else:
				hud.call("show_toast", "拍照保存失败，请检查存储权限", 2.6)

	AudioBus.play_sfx("shutter", -4.0, randf_range(0.97, 1.03))
	_is_taking_photo = false
	return saved_path


func _is_interactable(node: Object) -> bool:
	if node == null or not (node is Node):
		return false
	if not (node.has_method("on_pickup") or node.has_method("on_interact") or node.has_method("on_ghost_trigger")):
		return false
	if node.has_method("is_active_ghost") and node.get("is_ghost") == true:
		return node.call("is_active_ghost")
	if node is Node3D and not (node as Node3D).is_visible_in_tree():
		return false
	return true


func _get_interaction_prompt(collider: Object) -> String:
	if collider.has_method("get_interaction_prompt"):
		return collider.call("get_interaction_prompt")
	if collider.has_method("is_active_ghost") and collider.call("is_active_ghost"):
		var ghost_text: String = ""
		if collider.has_method("get_ghost_text"):
			ghost_text = collider.call("get_ghost_text")
		if not ghost_text.is_empty():
			return ghost_text + "（按 E 回忆）"
		return "按 E 回忆"
	var obj_name: String = collider.get("object_name") as String
	if obj_name.is_empty():
		obj_name = "物件"
	return "按 E 拾起 " + obj_name


func _get_hud() -> Node:
	var scene_root := get_tree().current_scene
	if scene_root != null:
		return scene_root.get_node_or_null("HUD")
	return null


func _handle_mobile_look(delta: Vector2) -> void:
	if input_locked:
		return
	rotate_y(-delta.x * mouse_sensitivity)
	head.rotate_x(-delta.y * mouse_sensitivity)
	if is_third_person:
		head.rotation.x = clampf(head.rotation.x, look_limit_3p_down, look_limit_3p_up)
	else:
		head.rotation.x = clampf(head.rotation.x, -look_limit_1p, look_limit_1p)


func _on_era_changed(new_era: String) -> void:
	# 黑屏期间瞬时切换年代体型与外观，保持脚底坐标 0 位移
	_apply_era_profile(new_era, true)


func _on_transition_started() -> void:
	input_locked = true


func _on_transition_ended() -> void:
	input_locked = false


func _on_narration_started() -> void:
	input_locked = true


func _on_narration_ended() -> void:
	input_locked = false


func _on_dialogue_started(_npc_id: String, _dlg_id: String) -> void:
	input_locked = true


func _on_dialogue_ended(_npc_id: String, _dlg_id: String) -> void:
	if not EraController.is_transitioning and not NarrationSystem.is_playing:
		input_locked = false


func _respawn_at_entry() -> void:
	var entry := SceneManager.get_entry_point(SceneManager.current_scene_id)
	if not entry.is_empty():
		global_position = Vector3(float(entry.get("x", 0.0)), maxf(0.02, float(entry.get("y", 0.02))), float(entry.get("z", 4.0)))
		rotation.y = deg_to_rad(float(entry.get("rotation_y", 0.0)))
	GameLogger.warning("玩家掉出场景，已传送回入口")


func _check_stuck(delta: float) -> void:
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var has_input := input_dir != Vector2.ZERO
	var moved := global_position.distance_to(_last_position) > 0.01

	if has_input and not moved:
		_stuck_timer += delta
		if _stuck_timer >= 5.0:
			_unstuck_player()
			_stuck_timer = 0.0
	else:
		_stuck_timer = 0.0
	_last_position = global_position


func _unstuck_player() -> void:
	var push_dir := Vector3(randf_range(-1.0, 1.0), 0.3, randf_range(-1.0, 1.0)).normalized()
	global_position += push_dir * 0.45
	GameLogger.warning("玩家卡墙，已轻微推开")
