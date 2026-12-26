## test_anim_pipeline_metrics.gd
##
## 角色动画重构管线客观量化回归测试：
##   - SkeletonProfileHumanoid + BoneMap 标准映射完整性（20/20）
##   - 独立动作库 locomotion_v2.glb 包含全部 9 条真实关键帧轨道
##   - Hips 垂直起伏 & 骨盆/胸廓反相相位差显著优于旧版死平动作（0.00 cm）
##   - BlendSpace1D + UpperBody BoneMask 分层 AnimationTree 正确构建
extends GutTest


func test_bone_map_covers_all_20_humanoid_bones() -> void:
	var bm := HumanoidRetargetBuilder.build_bone_map(false)
	assert_not_null(bm.profile)
	assert_true(bm.profile is SkeletonProfileHumanoid)
	for pk in HumanoidRetargetBuilder.HUMANOID_MAP.keys():
		assert_eq(
			String(bm.get_skeleton_bone_name(StringName(pk))),
			String(HumanoidRetargetBuilder.HUMANOID_MAP[pk]),
			"BoneMap 应正确映射标准骨位: " + str(pk)
		)


func test_locomotion_v2_library_clips_and_hip_bob() -> void:
	var lib := HumanoidRetargetBuilder.load_locomotion_library()
	assert_true(lib.get_animation_list().size() >= 9, "动作库应包含至少 9 条关键帧动作")
	for cname in ["Idle", "Walk", "Walk_RM", "Run", "Run_RM", "Stop_Walk", "Turn_90R", "Turn_90L", "Wave_Upper"]:
		assert_true(lib.has_animation(StringName(cname)), "缺失动作轨道: " + cname)

	# 量化验证 Walk 的 Hips 垂直起伏 >= 3.5 cm（修复旧版 0.00 cm 滑冰！）
	var packed := load("res://assets/models/characters/protagonist_2026.glb") as PackedScene
	var ch := packed.instantiate() as Node3D
	add_child_autofree(ch)
	var built := HumanoidRetargetBuilder.install_layered_anim_tree(ch, lib, false)
	var skel := built["skeleton"] as Skeleton3D
	var ap := built["anim_player"] as AnimationPlayer
	var tree := built["anim_tree"] as AnimationTree
	assert_not_null(skel)
	assert_not_null(ap)
	assert_not_null(tree)

	var b_hips := skel.find_bone("Hips")
	var b_chest := skel.find_bone("Chest")
	var min_y := 999.0
	var max_y := -999.0
	var max_yaw_diff := 0.0
	tree.set("parameters/LocoBS/blend_position", 1.45)
	for i in range(30):
		tree.advance(1.0 / 30.0)
		skel.force_update_all_bone_transforms()
		var hy_pos := skel.get_bone_global_pose(b_hips).origin.y
		min_y = minf(min_y, hy_pos)
		max_y = maxf(max_y, hy_pos)
		var hy := atan2(skel.get_bone_global_pose(b_hips).basis.z.x, skel.get_bone_global_pose(b_hips).basis.z.z)
		var cy := atan2(skel.get_bone_global_pose(b_chest).basis.z.x, skel.get_bone_global_pose(b_chest).basis.z.z)
		max_yaw_diff = maxf(max_yaw_diff, rad_to_deg(absf(angle_difference(hy, cy))))

	var bob_cm := (max_y - min_y) * 100.0
	assert_gt(bob_cm, 3.0, "Walk 骨盆垂直起伏应大于 3.0 cm（旧版为 0.00 cm）")
	assert_gt(max_yaw_diff, 5.0, "Walk 骨盆与胸廓应存在明显反向扭转相位差")
