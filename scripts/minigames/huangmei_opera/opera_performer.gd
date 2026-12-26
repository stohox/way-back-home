## 黄梅戏台上演员控制器（OperaPerformer）
##
## 解决“如何让混元 3D 人物在戏台上活灵活现唱戏”的四层联动方案：
##   1. 优先热加载混元 3D 绑骨成品 .glb（npc_opera_huadan.glb / npc_opera_xiaosheng.glb），
##      未生成前自动复用 NpcVariantFactory 20 骨角色 + 戏服换色 Shader。
##   2. 自动在骨骼手腕/头顶挂载动态飘摆「水袖」与「戏曲头面 / 书生纱帽」。
##   3. 通过 AnimationMixer.mixer_applied 叠加程序化戏曲身段（挥水袖 / 夫妻对望 / 走圆场 / 拱手谢幕），
##      即使原模型仅有 Idle/Walk 动画也能唱念做打俱全。
##   4. 随唱词时间轴自动走位、转向搭档、高亮主角脚灯、响应台下叫好点头致意。
class_name OperaPerformer
extends Node3D

const POSE_LISTEN := "listen"
const POSE_SLEEVE_WAVE := "sleeve_wave"
const POSE_DUET_FACE := "duet_face"
const POSE_CIRCLE_STEP := "circle_step"
const POSE_BOW_SALUTE := "bow_salute"

var actor_id: String = "huadan"
var display_name: String = "花旦"
var current_pose: String = POSE_LISTEN
var is_singing: bool = false
var home_stage_pos: Vector3 = Vector3.ZERO
var target_stage_pos: Vector3 = Vector3.ZERO
var partner_ref: OperaPerformer = null

var _cfg: Dictionary = {}
var _visual_root: Node3D = null
var _skeleton: Skeleton3D = null
var _playback: Variant = null
var _anim_tree: AnimationTree = null
var _current_anim: StringName = &"Idle"
var _spotlight: OmniLight3D = null
var _role_label: Label3D = null
var _sleeve_l: MeshInstance3D = null
var _sleeve_r: MeshInstance3D = null

var _phase_time: float = 0.0
var _ack_timer: float = 0.0
var _using_external_model: bool = false

var _bone_spine: int = -1
var _bone_head: int = -1
var _bone_uarm_l: int = -1
var _bone_uarm_r: int = -1
var _bone_larm_l: int = -1
var _bone_larm_r: int = -1


func setup(p_actor_id: String, p_cfg: Dictionary, p_stage_pos: Vector3) -> void:
	actor_id = p_actor_id
	_cfg = p_cfg.duplicate(true)
	display_name = str(_cfg.get("name", p_actor_id))
	home_stage_pos = p_stage_pos
	target_stage_pos = p_stage_pos
	position = p_stage_pos
	name = "OperaActor_" + p_actor_id


func _ready() -> void:
	_build_actor_visual()
	_build_stage_light_and_label()


func _build_actor_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var model_path := str(_cfg.get("model_path", ""))
	if not model_path.is_empty() and ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				_visual_root.add_child(inst)
				_using_external_model = true
				_find_skeleton_and_anim(inst)

	if not _using_external_model:
		var proto := str(_cfg.get("prototype", "youth_female"))
		var seed_val := absi(("opera_" + actor_id).hash())
		var recipe := NpcVariantFactory.build_random_recipe(seed_val, [proto], false)
		recipe["upper_color"] = Color.from_string(str(_cfg.get("upper_color", "#C93B4B")), Color(0.79, 0.23, 0.29))
		recipe["upper_blend"] = 0.92
		recipe["lower_color"] = Color.from_string(str(_cfg.get("lower_color", "#F2DDD2")), Color(0.95, 0.87, 0.82))
		recipe["lower_blend"] = 0.88
		recipe["accessory"] = "none"
		var built := NpcVariantFactory.instantiate_variant(recipe, "opera_" + actor_id)
		if bool(built.get("ok", false)):
			var vroot := built.get("root") as Node3D
			if vroot != null:
				_visual_root.add_child(vroot)
			_skeleton = built.get("skeleton") as Skeleton3D
			_anim_tree = built.get("anim_tree") as AnimationTree
			_playback = built.get("playback")
		else:
			var fallback := MeshInstance3D.new()
			var cap := CapsuleMesh.new()
			cap.radius = 0.22
			cap.height = 1.62
			fallback.mesh = cap
			fallback.position = Vector3(0.0, 0.81, 0.0)
			_visual_root.add_child(fallback)

	_cache_opera_bones()
	# 外部成品戏曲人物（霸王/虞姬）自带完整凤冠、盔甲、靠旗与大袖，不再叠加程序化假水袖/假头冠
	if not _using_external_model:
		_attach_opera_accessories()
	if _anim_tree != null and _skeleton != null and _anim_tree.has_signal("mixer_applied"):
		if not _anim_tree.mixer_applied.is_connected(_on_mixer_applied):
			_anim_tree.mixer_applied.connect(_on_mixer_applied)


func _find_skeleton_and_anim(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if cur is Skeleton3D and _skeleton == null:
			_skeleton = cur as Skeleton3D
		elif cur is AnimationTree and _anim_tree == null:
			_anim_tree = cur as AnimationTree
			_playback = _anim_tree.get("parameters/playback")


func _cache_opera_bones() -> void:
	if _skeleton == null:
		return
	_bone_spine = _skeleton.find_bone("Spine")
	if _bone_spine < 0:
		_bone_spine = _skeleton.find_bone("Chest")
	_bone_head = _skeleton.find_bone("Head")
	_bone_uarm_l = _skeleton.find_bone("UpperArm.L")
	_bone_uarm_r = _skeleton.find_bone("UpperArm.R")
	_bone_larm_l = _skeleton.find_bone("LowerArm.L")
	_bone_larm_r = _skeleton.find_bone("LowerArm.R")


func _attach_opera_accessories() -> void:
	var sleeve_col := Color.from_string(str(_cfg.get("sleeve_color", "#FFF6EB")), Color(1.0, 0.96, 0.92))
	var sleeve_mat := StandardMaterial3D.new()
	sleeve_mat.albedo_color = sleeve_col
	sleeve_mat.roughness = 0.68
	sleeve_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_sleeve_l = _make_water_sleeve("WaterSleeveL", sleeve_mat)
	_sleeve_r = _make_water_sleeve("WaterSleeveR", sleeve_mat)

	if _skeleton != null and _bone_larm_l >= 0 and _bone_larm_r >= 0:
		var ba_l := BoneAttachment3D.new()
		ba_l.bone_name = _skeleton.get_bone_name(_bone_larm_l)
		_skeleton.add_child(ba_l)
		_sleeve_l.position = Vector3(0.0, -0.30, 0.04)
		ba_l.add_child(_sleeve_l)

		var ba_r := BoneAttachment3D.new()
		ba_r.bone_name = _skeleton.get_bone_name(_bone_larm_r)
		_skeleton.add_child(ba_r)
		_sleeve_r.position = Vector3(0.0, -0.30, 0.04)
		ba_r.add_child(_sleeve_r)
	else:
		_sleeve_l.position = Vector3(-0.34, 0.92, 0.14)
		_sleeve_r.position = Vector3(0.34, 0.92, 0.14)
		_visual_root.add_child(_sleeve_l)
		_visual_root.add_child(_sleeve_r)

	var headpiece_type := str(_cfg.get("headpiece", "none"))
	if headpiece_type != "none":
		var hp := _build_headpiece(headpiece_type)
		if _skeleton != null and _bone_head >= 0:
			var ba_h := BoneAttachment3D.new()
			ba_h.bone_name = _skeleton.get_bone_name(_bone_head)
			_skeleton.add_child(ba_h)
			hp.position = Vector3(0.0, 0.22, 0.0)
			ba_h.add_child(hp)
		else:
			hp.position = Vector3(0.0, 1.72, 0.0)
			_visual_root.add_child(hp)


func _make_water_sleeve(n_name: String, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n_name
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.52, 0.03)
	mi.mesh = bm
	mi.material_override = mat
	return mi


func _build_headpiece(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "OperaHeadpiece"
	if kind == "phoenix_crown":
		var gold := StandardMaterial3D.new()
		gold.albedo_color = Color(0.95, 0.78, 0.26)
		gold.metallic = 0.55
		gold.roughness = 0.32
		var crimson := StandardMaterial3D.new()
		crimson.albedo_color = Color(0.86, 0.18, 0.24)
		crimson.roughness = 0.48
		var band := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.12
		cyl.bottom_radius = 0.10
		cyl.height = 0.09
		band.mesh = cyl
		band.material_override = gold
		root.add_child(band)
		for side in [-1.0, 1.0]:
			var pom := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = 0.042
			pom.mesh = sp
			pom.position = Vector3(side * 0.11, 0.04, 0.05)
			pom.material_override = crimson
			root.add_child(pom)
	elif kind == "scholar_hat":
		var dark_mat := StandardMaterial3D.new()
		dark_mat.albedo_color = Color(0.10, 0.12, 0.18)
		dark_mat.roughness = 0.65
		var crown := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.20, 0.14, 0.20)
		crown.mesh = box
		crown.material_override = dark_mat
		root.add_child(crown)
		var wings := MeshInstance3D.new()
		var wbox := BoxMesh.new()
		wbox.size = Vector3(0.46, 0.04, 0.03)
		wings.mesh = wbox
		wings.position = Vector3(0.0, 0.02, -0.04)
		wings.material_override = dark_mat
		root.add_child(wings)
	return root


func _build_stage_light_and_label() -> void:
	_spotlight = OmniLight3D.new()
	_spotlight.name = "ActorFootlight"
	_spotlight.position = Vector3(0.0, 1.55, 0.85)
	_spotlight.light_color = Color(1.0, 0.88, 0.64)
	_spotlight.light_energy = 0.65
	_spotlight.omni_range = 4.2
	add_child(_spotlight)

	_role_label = Label3D.new()
	_role_label.name = "OperaRoleLabel"
	_role_label.text = display_name
	_role_label.position = Vector3(0.0, 2.30 if (actor_id == "xiaosheng" and _using_external_model) else (2.08 if _using_external_model else 2.02), 0.0)
	_role_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_role_label.font_size = 34
	_role_label.pixel_size = 0.0024
	_role_label.outline_size = 5
	_role_label.modulate = Color(1.0, 0.93, 0.72, 0.90)
	add_child(_role_label)


func set_cue(p_is_singing: bool, p_pose: String, p_role_label: String = "") -> void:
	is_singing = p_is_singing
	current_pose = p_pose if p_is_singing else POSE_LISTEN
	if not p_role_label.is_empty() and _role_label != null:
		_role_label.text = p_role_label
	elif _role_label != null:
		_role_label.text = display_name

	# 根据当前戏曲身段指令安排台上走位
	var forward_shift := 0.85 if is_singing else 0.0
	if current_pose == POSE_DUET_FACE:
		target_stage_pos = Vector3(home_stage_pos.x * 0.58, home_stage_pos.y, home_stage_pos.z + 0.65)
	elif current_pose == POSE_BOW_SALUTE:
		target_stage_pos = Vector3(home_stage_pos.x * 0.72, home_stage_pos.y, home_stage_pos.z + 0.95)
	else:
		target_stage_pos = Vector3(home_stage_pos.x, home_stage_pos.y, home_stage_pos.z + forward_shift)


func trigger_acknowledge() -> void:
	_ack_timer = 1.35


func is_using_external_model() -> bool:
	return _using_external_model


func step_performance(delta: float) -> void:
	if delta <= 0.0:
		return
	_phase_time += delta
	if _ack_timer > 0.0:
		_ack_timer = maxf(0.0, _ack_timer - delta)

	# 1. 圆场碎步或唱段走位（静态无骨骼成品模型采用沉稳小步移动，避免在台上无步态滑行）
	var desired_pos := target_stage_pos
	if _using_external_model and _skeleton == null:
		var stage_shift := 0.28 if is_singing else 0.0
		if current_pose == POSE_DUET_FACE:
			desired_pos = Vector3(home_stage_pos.x * 0.85, home_stage_pos.y, home_stage_pos.z + 0.22)
		elif current_pose == POSE_BOW_SALUTE:
			desired_pos = Vector3(home_stage_pos.x * 0.90, home_stage_pos.y, home_stage_pos.z + 0.30)
		else:
			desired_pos = Vector3(home_stage_pos.x, home_stage_pos.y, home_stage_pos.z + stage_shift)
	elif current_pose == POSE_CIRCLE_STEP and is_singing:
		var ang := _phase_time * 1.15 + (0.0 if actor_id == "huadan" else PI)
		desired_pos = Vector3(cos(ang) * 1.10, home_stage_pos.y, home_stage_pos.z + 0.35 + sin(ang) * 0.55)

	var diff := desired_pos - position
	diff.y = 0.0
	var dist := diff.length()
	var moving := dist > 0.08
	if moving:
		var step_dist := minf(dist, 1.55 * delta)
		position += (diff / dist) * step_dist

	# 2. 朝向：对唱望向搭档，圆场朝走位方向，独唱/谢幕朝向台下观众 (+Z)
	var desired_yaw := 0.0
	if moving and current_pose == POSE_CIRCLE_STEP:
		desired_yaw = atan2(diff.x, diff.z)
	elif current_pose == POSE_DUET_FACE and partner_ref != null:
		var to_partner := partner_ref.position - position
		desired_yaw = atan2(to_partner.x, to_partner.z)
	else:
		desired_yaw = 0.0
	rotation.y = lerp_angle(rotation.y, desired_yaw, clampf(delta * 5.2, 0.0, 1.0))

	# 3. 切换基础行走/站立动画
	var desired_anim: StringName = &"Walk" if moving else &"Idle"
	if _playback != null and desired_anim != _current_anim:
		_current_anim = desired_anim
		_playback.travel(desired_anim)

	# 4. 静态无骨骼戏曲人物：脚底锚定呼吸起伏与庄重颔首致意；有骨骼模型走水袖与骨架动画
	if _using_external_model and _skeleton == null and _visual_root != null:
		var breath := 1.0 + 0.008 * sin(_phase_time * (2.6 if is_singing else 1.4))
		_visual_root.scale = Vector3(1.0 / sqrt(breath), breath, 1.0 / sqrt(breath))
		var bow_target := 0.065 if (current_pose == POSE_BOW_SALUTE or _ack_timer > 0.0) else (0.018 * sin(_phase_time * 2.1) if is_singing else 0.0)
		var sway_target := 0.022 * sin(_phase_time * 1.55) if is_singing else 0.006 * sin(_phase_time * 0.9)
		_visual_root.rotation.x = lerpf(_visual_root.rotation.x, bow_target, clampf(delta * 4.5, 0.0, 1.0))
		_visual_root.rotation.z = lerpf(_visual_root.rotation.z, sway_target, clampf(delta * 4.0, 0.0, 1.0))
	else:
		var wave_amp := 0.58 if (is_singing and current_pose == POSE_SLEEVE_WAVE) else (0.30 if is_singing else 0.08)
		var wave_spd := 4.4 if is_singing else 1.8
		if _sleeve_l != null:
			_sleeve_l.rotation.x = sin(_phase_time * wave_spd) * wave_amp
			_sleeve_l.rotation.z = cos(_phase_time * wave_spd * 0.8) * (wave_amp * 0.55)
		if _sleeve_r != null:
			_sleeve_r.rotation.x = -sin(_phase_time * wave_spd + 0.6) * wave_amp
			_sleeve_r.rotation.z = -cos(_phase_time * wave_spd * 0.8) * (wave_amp * 0.55)

	if _spotlight != null:
		var target_energy := 1.85 if is_singing else 0.45
		_spotlight.light_energy = lerpf(_spotlight.light_energy, target_energy, clampf(delta * 5.0, 0.0, 1.0))


## 在基础动画混合后叠加程序化戏曲上身/手臂/水袖/鞠躬身段
func _on_mixer_applied() -> void:
	if _skeleton == null:
		return
	var beat := _phase_time * (3.6 if is_singing else 1.6)

	if _bone_spine >= 0:
		var bow_pitch := 0.28 if (current_pose == POSE_BOW_SALUTE or _ack_timer > 0.0) else (sin(beat * 0.5) * 0.07 if is_singing else 0.0)
		var sway_roll := sin(beat * 0.7) * (0.09 if is_singing else 0.02)
		var cur_q := _skeleton.get_bone_pose_rotation(_bone_spine)
		_skeleton.set_bone_pose_rotation(_bone_spine, cur_q * Quaternion.from_euler(Vector3(bow_pitch, 0.0, sway_roll)))

	if _bone_head >= 0:
		var nod := 0.16 * sin(beat) if (_ack_timer > 0.0 or is_singing) else 0.02 * sin(beat)
		var cur_h := _skeleton.get_bone_pose_rotation(_bone_head)
		_skeleton.set_bone_pose_rotation(_bone_head, cur_h * Quaternion.from_euler(Vector3(nod, 0.0, 0.0)))

	# 挥水袖 / 拱手礼手臂抬举身段
	if _bone_uarm_l >= 0 and _bone_uarm_r >= 0:
		var lift_l := 0.0
		var lift_r := 0.0
		if current_pose == POSE_SLEEVE_WAVE:
			lift_l = -0.58 + 0.34 * sin(beat)
			lift_r = -0.58 - 0.34 * sin(beat)
		elif current_pose == POSE_DUET_FACE:
			lift_l = -0.35 + 0.18 * sin(beat)
			lift_r = -0.45 + 0.22 * cos(beat)
		elif current_pose == POSE_BOW_SALUTE or _ack_timer > 0.0:
			lift_l = -0.68
			lift_r = -0.68
		elif is_singing:
			lift_l = -0.22 + 0.14 * sin(beat)
			lift_r = -0.22 - 0.14 * sin(beat)

		if absf(lift_l) > 0.01:
			var ql := _skeleton.get_bone_pose_rotation(_bone_uarm_l)
			_skeleton.set_bone_pose_rotation(_bone_uarm_l, ql * Quaternion.from_euler(Vector3(lift_l, 0.0, 0.18)))
		if absf(lift_r) > 0.01:
			var qr := _skeleton.get_bone_pose_rotation(_bone_uarm_r)
			_skeleton.set_bone_pose_rotation(_bone_uarm_r, qr * Quaternion.from_euler(Vector3(lift_r, 0.0, -0.18)))
