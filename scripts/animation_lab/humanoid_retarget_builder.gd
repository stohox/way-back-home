## 通用 20 骨人形重定向与分层 AnimationTree 构建器（HumanoidRetargetBuilder）
##
## 目的：替换手写 mixer_applied + sin() 欧拉角硬拧骨骼管线，提供可复用到主角/村民/戏曲演员的标准管线：
##   1. SkeletonProfileHumanoid + BoneMap 标准映射（保存至 assets/animations/humanoid/bone_map_wbh_20.tres）
##   2. 独立 AnimationLibrary（locomotion_v2.glb）
##   3. AnimationTree = BlendTree(BlendSpace1D 步态融合 + StateMachine 转身/刹停 + UpperBody BoneMask Blend2 挥手)
class_name HumanoidRetargetBuilder
extends RefCounted

const LOCOMOTION_LIB_GLB := "res://assets/animations/humanoid/locomotion_v2.glb"
const BONE_MAP_SAVE_PATH := "res://assets/animations/humanoid/bone_map_wbh_20.tres"

const HUMANOID_MAP := {
	"Root": "Root",
	"Hips": "Hips",
	"Spine": "Spine",
	"Chest": "Chest",
	"Neck": "Neck",
	"Head": "Head",
	"LeftShoulder": "Shoulder.L",
	"LeftUpperArm": "UpperArm.L",
	"LeftLowerArm": "LowerArm.L",
	"LeftHand": "Hand.L",
	"RightShoulder": "Shoulder.R",
	"RightUpperArm": "UpperArm.R",
	"RightLowerArm": "LowerArm.R",
	"RightHand": "Hand.R",
	"LeftUpperLeg": "UpperLeg.L",
	"LeftLowerLeg": "LowerLeg.L",
	"LeftFoot": "Foot.L",
	"RightUpperLeg": "UpperLeg.R",
	"RightLowerLeg": "LowerLeg.R",
	"RightFoot": "Foot.R",
}

const UPPER_BODY_BONES := [
	"Spine", "Chest", "Neck", "Head",
	"Shoulder.L", "UpperArm.L", "LowerArm.L", "Hand.L",
	"Shoulder.R", "UpperArm.R", "LowerArm.R", "Hand.R",
]

const LOOP_CLIPS := ["Idle", "Walk", "Walk_RM", "Run", "Run_RM"]


## 构建并可选持久化 SkeletonProfileHumanoid + BoneMap
static func build_bone_map(save_tres: bool = false) -> BoneMap:
	var profile := SkeletonProfileHumanoid.new()
	var bmap := BoneMap.new()
	bmap.profile = profile
	for profile_bone in HUMANOID_MAP.keys():
		bmap.set_skeleton_bone_name(StringName(profile_bone), StringName(HUMANOID_MAP[profile_bone]))
	if save_tres:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/animations/humanoid"))
		ResourceSaver.save(bmap, BONE_MAP_SAVE_PATH)
	return bmap


## 从独立动作库 GLB 中提取全部关键帧轨道为干净的 AnimationLibrary
static func load_locomotion_library(glb_path: String = LOCOMOTION_LIB_GLB) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	if not ResourceLoader.exists(glb_path):
		return lib
	var packed := load(glb_path) as PackedScene
	if packed == null:
		return lib
	var inst := packed.instantiate()
	var ap := _find_anim_player(inst)
	if ap != null:
		for aname in ap.get_animation_list():
			if aname == "RESET":
				continue
			var src := ap.get_animation(aname)
			if src == null:
				continue
			var dup := src.duplicate(true) as Animation
			if aname in LOOP_CLIPS:
				dup.loop_mode = Animation.LOOP_LINEAR
			else:
				dup.loop_mode = Animation.LOOP_NONE
			lib.add_animation(StringName(aname), dup)
	inst.free()
	return lib


## 为任意兼容 20 骨的角色节点装配分层 AnimationTree（BlendSpace1D + UpperBody BoneMask + RootMotion）
static func install_layered_anim_tree(char_root: Node3D, lib: AnimationLibrary, use_root_motion: bool = false) -> Dictionary:
	var skel := _find_skeleton(char_root)
	var ap := _find_anim_player(char_root)
	if ap == null:
		ap = AnimationPlayer.new()
		ap.name = "AnimationPlayer_V2"
		char_root.add_child(ap)

	# 注册为独立的 "v2" 动作库，零破坏原有默认库
	if ap.has_animation_library(&"v2"):
		ap.remove_animation_library(&"v2")
	ap.add_animation_library(&"v2", lib)

	var tree := AnimationTree.new()
	tree.name = "AnimationTree_V2"
	var bt := AnimationNodeBlendTree.new()

	# 1. BlendSpace1D: Idle(0.0) <-> Walk(1.45) <-> Run(4.20)
	var bs := AnimationNodeBlendSpace1D.new()
	bs.min_space = 0.0
	bs.max_space = 4.5
	bs.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED

	var n_idle := AnimationNodeAnimation.new()
	n_idle.animation = &"v2/Idle"
	bs.add_blend_point(n_idle, 0.0, -1, &"Idle")

	var n_walk := AnimationNodeAnimation.new()
	n_walk.animation = &"v2/Walk_RM" if use_root_motion and lib.has_animation(&"Walk_RM") else &"v2/Walk"
	bs.add_blend_point(n_walk, 1.45, -1, &"Walk")

	var n_run := AnimationNodeAnimation.new()
	n_run.animation = &"v2/Run_RM" if use_root_motion and lib.has_animation(&"Run_RM") else &"v2/Run"
	bs.add_blend_point(n_run, 4.20, -1, &"Run")

	bt.add_node(&"LocoBS", bs)

	# 2. TimeScale 用于速度反算播速实验
	var ts := AnimationNodeTimeScale.new()
	bt.add_node(&"LocoScale", ts)
	bt.connect_node(&"LocoScale", 0, &"LocoBS")

	# 3. 上半身独立挥手层（BoneMask 遮罩隔离下半身步态！）
	var wave := AnimationNodeAnimation.new()
	wave.animation = &"v2/Wave_Upper"
	bt.add_node(&"WaveAnim", wave)

	var upper_blend := AnimationNodeBlend2.new()
	upper_blend.filter_enabled = true
	if skel != null:
		for ub in UPPER_BODY_BONES:
			var track_path := _get_bone_track_path(char_root, skel, ub)
			if not track_path.is_empty():
				upper_blend.set_filter_path(NodePath(track_path), true)
	bt.add_node(&"UpperLayer", upper_blend)
	bt.connect_node(&"UpperLayer", 0, &"LocoScale")
	bt.connect_node(&"UpperLayer", 1, &"WaveAnim")
	bt.connect_node(&"output", 0, &"UpperLayer")

	tree.tree_root = bt
	tree.root_motion_track = NodePath("Armature/Skeleton3D:Root") if (use_root_motion and skel != null) else NodePath("")
	if skel != null and use_root_motion:
		tree.root_motion_track = NodePath("%s:Root" % str(char_root.get_path_to(skel)))

	char_root.add_child(tree)
	tree.anim_player = tree.get_path_to(ap)
	tree.set("parameters/LocoScale/scale", 1.0)
	tree.set("parameters/UpperLayer/blend_amount", 0.0)
	tree.set("parameters/LocoBS/blend_position", 0.0)
	tree.active = true

	return {
		"skeleton": skel,
		"anim_player": ap,
		"anim_tree": tree,
		"bone_map": build_bone_map(false),
	}


static func _get_bone_track_path(char_root: Node, skel: Skeleton3D, bone_name: String) -> String:
	return "%s:%s" % [str(char_root.get_path_to(skel)), bone_name]


static func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for ch in root.get_children():
		var found := _find_skeleton(ch)
		if found != null:
			return found
	return null


static func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for ch in root.get_children():
		var found := _find_anim_player(ch)
		if found != null:
			return found
	return null
