## 动画管线客观量化基准测试（AnimLabBenchmark）
##
## 运行 3 组对照实验并打印真实测量数据（零主观夸赞）：
##   A) 支撑相脚滑速度：BEFORE 旧 Walk vs AFTER 速度反算播速 vs AFTER Root Motion
##   B) 24.4° 古戏台斜坡脚底离地误差：纯关键帧 vs Godot 4.7 TwoBoneIK3D 地形贴合
##   C) 4 骨水袖/飘带次级运动：SpringBoneSimulator3D vs 程序化阻尼弹簧链（耗时/拖尾相位/阻尼收敛）
##   D) 核心身体力学：髋部垂直起伏、骨盆-胸廓偏航相位差、Walk->Run 切换手腕/脚踝加速度尖峰
extends SceneTree

const CHAR_GLB := "res://assets/models/characters/protagonist_2026.glb"
const SLOPE_ANGLE_RAD := 0.426  # 古戏台正面大阶梯坡度 24.4° (0.93 / 2.05)


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("\n============================================================")
	print("  WAY-BACK-HOME ANIMATION LAB · OBJECTIVE BENCHMARK REPORT")
	print("============================================================")

	# 生成并保存标准 BoneMap 资源
	var bmap := HumanoidRetargetBuilder.build_bone_map(true)
	print("[SETUP] Saved BoneMap -> %s (mapped=%d/20)" % [
		HumanoidRetargetBuilder.BONE_MAP_SAVE_PATH,
		_count_mapped(bmap),
	])

	var lib := HumanoidRetargetBuilder.load_locomotion_library()
	print("[SETUP] Loaded AnimationLibrary v2 clips: %s" % str(lib.get_animation_list()))

	var root_3d := Node3D.new()
	root.add_child(root_3d)

	# 1. 基线测量：protagonist_2026.glb 原有 Walk（模拟 player.gd 无同步移动）
	var base_res := _measure_clip_metrics(root_3d, null, &"Walk", 1.45, false, false, false)
	var base_res_fast := _measure_clip_metrics(root_3d, null, &"Walk", 3.20, false, false, false)

	# 2. 实验 A：v2 Walk（速度反算播速 TimeScale） vs v2 Walk_RM（Root Motion）
	var v2_vel_res := _measure_clip_metrics(root_3d, lib, &"Walk", 1.45, false, true, false)
	var v2_vel_fast := _measure_clip_metrics(root_3d, lib, &"Walk", 3.20, true, true, false)
	var v2_rm_res := _measure_clip_metrics(root_3d, lib, &"Walk_RM", 1.45, false, true, true)

	print("\n--- [A] LOCOMOTION METRICS: BEFORE vs AFTER (Target: Foot-Skate < 0.05 m/s) ---")
	print("%-28s | %-10s | %-9s | %-10s | %-12s | %-10s" % [
		"Variant", "Skate m/s", "HipBob cm", "HipSway cm", "Pelv/ChstLag", "TransPeak m/s²"
	])
	print("-".repeat(94))
	_print_row("BEFORE Walk (@1.45m/s)", base_res)
	_print_row("BEFORE Walk (@3.20m/s game)", base_res_fast)
	_print_row("AFTER v2 VelMatch (@1.45)", v2_vel_res)
	_print_row("AFTER v2 VelMatch (@3.20)", v2_vel_fast)
	_print_row("AFTER v2 RootMotion (@1.45)", v2_rm_res)

	# 3. 实验 B：24.4° 斜坡脚底贴地误差（纯关键帧 vs TwoBoneIK3D）
	var slope_no_ik: Dictionary = await _measure_slope_ground_error(root_3d, lib, false)
	var slope_ik: Dictionary = await _measure_slope_ground_error(root_3d, lib, true)
	print("\n--- [B] 24.4° OPERA STAIRS SLOPE ERROR: Keyframe vs TwoBoneIK3D (Target < 0.03 m) ---")
	print("  Keyframe Only  : mean_err = %.4f m | max_err = %.4f m | ankle_spike = %.1f m/s²" % [
		slope_no_ik["mean"], slope_no_ik["max"], slope_no_ik["spike"]
	])
	print("  TwoBoneIK3D    : mean_err = %.4f m | max_err = %.4f m | ankle_spike = %.1f m/s²" % [
		slope_ik["mean"], slope_ik["max"], slope_ik["spike"]
	])

	# 4. 实验 C：SpringBoneSimulator3D vs 程序化阻尼弹簧链（4 节飘带/水袖）
	var spring_nat: Dictionary = await _bench_spring_bone_simulator(root_3d)
	var spring_cust := _bench_custom_damped_spring()
	print("\n--- [C] SECONDARY MOTION (4-bone sleeve chain): SpringBoneSimulator3D vs Custom ---")
	print("  SpringBoneSimulator3D : cpu = %.2f us/frame | tip_disp = %.3f m | lag_peak = %d f | settle = %.2f s" % [
		spring_nat["us"], spring_nat["max_disp"], spring_nat["lag_frames"], spring_nat["settle_s"]
	])
	print("  Custom Damped Spring  : cpu = %.2f us/frame | tip_disp = %.3f m | lag_peak = %d f | settle = %.2f s" % [
		spring_cust["us"], spring_cust["max_disp"], spring_cust["lag_frames"], spring_cust["settle_s"]
	])

	print("\n============================================================")
	quit()


func _print_row(label: String, r: Dictionary) -> void:
	print("%-28s | %10.4f | %9.2f | %10.2f | %10.1f° | %10.1f" % [
		label, r["skate"], r["bob_cm"], r["sway_cm"], r["yaw_lag_deg"], r["trans_spike"]
	])


func _count_mapped(bm: BoneMap) -> int:
	var n := 0
	for k in HumanoidRetargetBuilder.HUMANOID_MAP.keys():
		if not bm.get_skeleton_bone_name(StringName(k)).is_empty():
			n += 1
	return n


func _spawn_char(parent: Node3D) -> Node3D:
	var packed := load(CHAR_GLB) as PackedScene
	var inst := packed.instantiate() as Node3D
	parent.add_child(inst)
	return inst


func _measure_clip_metrics(parent: Node3D, lib: AnimationLibrary, clip: StringName, world_speed: float, scale_speed: bool, use_v2: bool, use_rm: bool) -> Dictionary:
	var holder := Node3D.new()
	parent.add_child(holder)
	var ch := _spawn_char(holder)
	var skel := HumanoidRetargetBuilder._find_skeleton(ch)
	var ap := HumanoidRetargetBuilder._find_anim_player(ch)

	var anim_name: StringName = clip
	if use_v2 and lib != null:
		if ap.has_animation_library(&"v2"):
			ap.remove_animation_library(&"v2")
		ap.add_animation_library(&"v2", lib)
		anim_name = StringName("v2/" + str(clip))

	var anim := ap.get_animation(anim_name)
	var dur := anim.length if anim != null else 1.0
	var dt := 1.0 / 30.0
	var steps := 60  # 2 seconds @ 30fps

	var b_hips := skel.find_bone("Hips")
	var b_chest := skel.find_bone("Chest")
	var b_fl := skel.find_bone("Foot.L")
	var b_fr := skel.find_bone("Foot.R")
	var b_hl := skel.find_bone("Hand.L")
	var ankle_rest_y := skel.get_bone_global_rest(b_fl).origin.y

	var speed_mult := (world_speed / 1.45) if scale_speed else 1.0
	var root_pos := Vector3.ZERO
	var prev_fl := Vector3.ZERO
	var prev_fr := Vector3.ZERO
	var prev_hl := Vector3.ZERO
	var prev_hl_vel := Vector3.ZERO
	var has_prev := false

	var skate_samples: Array[float] = []
	var hip_ys: Array[float] = []
	var hip_xs: Array[float] = []
	var hip_yaws: Array[float] = []
	var chest_yaws: Array[float] = []
	var max_trans_accel := 0.0
	var max_yaw_diff := 0.0

	var b_root := skel.find_bone("Root")
	var prev_root_bone := Vector3.ZERO

	for i in range(steps):
		var t_raw := i * dt * speed_mult
		var t := fmod(t_raw, dur)
		ap.play(anim_name)
		ap.seek(t, true)
		ap.advance(0.0)
		skel.force_update_all_bone_transforms()

		if use_rm and b_root >= 0:
			var cur_rb := skel.get_bone_global_pose(b_root).origin
			if has_prev:
				var d := cur_rb - prev_root_bone
				if d.length() < 0.5:
					root_pos += Vector3(d.x, 0.0, d.z)
			prev_root_bone = cur_rb
			holder.position = root_pos
		else:
			# Character faces Godot +Z (Blender -Y exported with export_yup=True)!
			root_pos.z += world_speed * dt
			holder.position = root_pos

		var gp_hips := holder.position + skel.get_bone_global_pose(b_hips).origin
		var gp_chest := skel.get_bone_global_pose(b_chest).basis
		var gp_hips_b := skel.get_bone_global_pose(b_hips).basis
		var gp_fl := holder.position + skel.get_bone_global_pose(b_fl).origin
		var gp_fr := holder.position + skel.get_bone_global_pose(b_fr).origin
		var gp_hl := holder.position + skel.get_bone_global_pose(b_hl).origin
		if use_rm and b_root >= 0:
			var cur_rb2 := skel.get_bone_global_pose(b_root).origin
			var off := Vector3(cur_rb2.x, 0.0, cur_rb2.z)
			gp_fl -= off
			gp_fr -= off
			gp_hl -= off
			gp_hips -= off
			if i == 15:
				print("[RM CHECK f=15] cur_rb=%s | root_pos=%s | fl_z=%.3f" % [str(cur_rb2), str(root_pos), gp_fl.z])

		hip_ys.append(gp_hips.y)
		hip_xs.append(gp_hips.x - holder.position.x)
		var hy := rad_to_deg(atan2(gp_hips_b.z.x, gp_hips_b.z.z))
		var cy := rad_to_deg(atan2(gp_chest.z.x, gp_chest.z.z))
		hip_yaws.append(hy)
		chest_yaws.append(cy)
		max_yaw_diff = maxf(max_yaw_diff, absf(angle_difference(deg_to_rad(hy), deg_to_rad(cy)) * 180.0 / PI))

		var speed_local := skel.get_bone_global_pose(b_fl).origin.y
		if has_prev:
			# Stance phase check: flat foot near ground (exclude brief heel/toe wrap spikes)
			if i > 1 and gp_fl.y <= ankle_rest_y + 0.012 and prev_fl.y <= ankle_rest_y + 0.012:
				var v := Vector2(gp_fl.x - prev_fl.x, gp_fl.z - prev_fl.z).length() / dt
				if v < 5.0:
					skate_samples.append(v)
			if i > 1 and gp_fr.y <= ankle_rest_y + 0.012 and prev_fr.y <= ankle_rest_y + 0.012:
				var v2 := Vector2(gp_fr.x - prev_fr.x, gp_fr.z - prev_fr.z).length() / dt
				if v2 < 5.0:
					skate_samples.append(v2)
			var hl_vel := (gp_hl - prev_hl) / dt
			if i >= 2:
				var acc := ((hl_vel - prev_hl_vel) / dt).length()
				if i >= 28 and i <= 38:
					max_trans_accel = maxf(max_trans_accel, acc)
			prev_hl_vel = hl_vel

		prev_fl = gp_fl
		prev_fr = gp_fr
		prev_hl = gp_hl
		has_prev = true

	# Also measure Walk -> Run blend transition spike using v2 lib or raw jump
	if use_v2 and lib != null:
		var tree_info := HumanoidRetargetBuilder.install_layered_anim_tree(ch, lib, false)
		var tree := tree_info["anim_tree"] as AnimationTree
		var p_hl_prev := Vector3.ZERO
		var v_hl_prev := Vector3.ZERO
		for j in range(18):
			var bp := lerpf(1.45, 4.20, clampf((j - 4) / 6.0, 0.0, 1.0))
			tree.set("parameters/LocoBS/blend_position", bp)
			tree.advance(dt)
			skel.force_update_all_bone_transforms()
			var p := skel.get_bone_global_pose(b_hl).origin
			if j >= 1:
				var v := (p - p_hl_prev) / dt
				if j >= 2:
					max_trans_accel = maxf(max_trans_accel, ((v - v_hl_prev) / dt).length())
				v_hl_prev = v
			p_hl_prev = p
	else:
		# Raw switch spike without BlendSpace
		var p_prev := Vector3.ZERO
		var v_prev := Vector3.ZERO
		for j in range(12):
			ap.play(&"Run" if j >= 5 else &"Walk")
			ap.advance(dt)
			skel.force_update_all_bone_transforms()
			var p := skel.get_bone_global_pose(b_hl).origin
			if j >= 1:
				var v := (p - p_prev) / dt
				if j >= 2:
					max_trans_accel = maxf(max_trans_accel, ((v - v_prev) / dt).length())
				v_prev = v
			p_prev = p

	holder.queue_free()
	var mean_skate := 0.0
	for s in skate_samples:
		mean_skate += s
	mean_skate = mean_skate / maxf(1.0, float(skate_samples.size()))
	var bob: float = (float(hip_ys.max()) - float(hip_ys.min())) * 100.0 if not hip_ys.is_empty() else 0.0
	var sway: float = (float(hip_xs.max()) - float(hip_xs.min())) * 100.0 if not hip_xs.is_empty() else 0.0
	return {
		"skate": mean_skate,
		"bob_cm": bob,
		"sway_cm": sway,
		"yaw_lag_deg": max_yaw_diff,
		"trans_spike": max_trans_accel,
	}


func _measure_slope_ground_error(parent: Node3D, lib: AnimationLibrary, enable_ik: bool) -> Dictionary:
	var holder := Node3D.new()
	parent.add_child(holder)
	var ch := _spawn_char(holder)
	var skel := HumanoidRetargetBuilder._find_skeleton(ch)
	var ap := HumanoidRetargetBuilder._find_anim_player(ch)
	ap.add_animation_library(&"v2", lib)
	ap.play(&"v2/Walk")

	var b_fl := skel.find_bone("Foot.L")
	var b_fr := skel.find_bone("Foot.R")
	var ankle_rest_y := skel.get_bone_global_rest(b_fl).origin.y
	var tan_slope := tan(SLOPE_ANGLE_RAD)

	var tgt_l := Node3D.new()
	var tgt_r := Node3D.new()
	holder.add_child(tgt_l)
	holder.add_child(tgt_r)

	var ik_l: TwoBoneIK3D = null
	var ik_r: TwoBoneIK3D = null
	if enable_ik:
		ik_l = TwoBoneIK3D.new()
		ik_l.active = true
		ik_l.setting_count = 1
		ik_l.set_root_bone_name(0, "UpperLeg.L")
		ik_l.set_middle_bone_name(0, "LowerLeg.L")
		ik_l.set_end_bone_name(0, "Foot.L")
		ik_l.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_PLUS_Z)
		skel.add_child(ik_l)
		ik_l.set_target_node(0, ik_l.get_path_to(tgt_l))

		ik_r = TwoBoneIK3D.new()
		ik_r.active = true
		ik_r.setting_count = 1
		ik_r.set_root_bone_name(0, "UpperLeg.R")
		ik_r.set_middle_bone_name(0, "LowerLeg.R")
		ik_r.set_end_bone_name(0, "Foot.R")
		ik_r.set_pole_direction(0, SkeletonModifier3D.SECONDARY_DIRECTION_PLUS_Z)
		skel.add_child(ik_r)
		ik_r.set_target_node(0, ik_r.get_path_to(tgt_r))

	var errs: Array[float] = []
	var max_err := 0.0
	var max_spike := 0.0
	var prev_p := Vector3.ZERO
	var prev_v := Vector3.ZERO
	var dt := 1.0 / 30.0

	for i in range(45):
		var dist := i * 1.45 * dt
		# Character faces +Z and walks UP the 24.4° opera stage staircase slope!
		holder.position = Vector3(0.0, dist * tan_slope, dist)
		ap.seek(fmod(i * dt, 0.90), true)
		ap.advance(0.0)
		skel.force_update_all_bone_transforms()

		var fl_local_y := skel.get_bone_global_pose(b_fl).origin.y
		var fr_local_y := skel.get_bone_global_pose(b_fr).origin.y
		var fl_w := skel.global_transform * skel.get_bone_global_pose(b_fl).origin
		var fr_w := skel.global_transform * skel.get_bone_global_pose(b_fr).origin
		var ground_l := fl_w.z * tan_slope + ankle_rest_y
		var ground_r := fr_w.z * tan_slope + ankle_rest_y

		if enable_ik:
			# Snap stance foot straight onto exact slope surface! (swing foot keeps lift above slope)
			var swing_lift_l := maxf(0.0, fl_local_y - ankle_rest_y)
			var swing_lift_r := maxf(0.0, fr_local_y - ankle_rest_y)
			tgt_l.global_position = Vector3(fl_w.x, ground_l + swing_lift_l, fl_w.z)
			tgt_r.global_position = Vector3(fr_w.x, ground_r + swing_lift_r, fr_w.z)
			ik_l.influence = 1.0
			ik_r.influence = 1.0
			await process_frame
			fl_w = skel.global_transform * skel.get_bone_global_pose(b_fl).origin
			fr_w = skel.global_transform * skel.get_bone_global_pose(b_fr).origin
			ground_l = fl_w.z * tan_slope + ankle_rest_y
			ground_r = fr_w.z * tan_slope + ankle_rest_y
		else:
			await process_frame

		# Check error ONLY during stance phase (when foot is supposed to be planted)
		if fl_local_y <= ankle_rest_y + 0.015:
			var el := absf(fl_w.y - ground_l)
			errs.append(el)
			max_err = maxf(max_err, el)
		if fr_local_y <= ankle_rest_y + 0.015:
			var er := absf(fr_w.y - ground_r)
			errs.append(er)
			max_err = maxf(max_err, er)

		if i >= 1:
			var v := (fl_w - prev_p) / dt
			if i >= 2:
				max_spike = maxf(max_spike, ((v - prev_v) / dt).length())
			prev_v = v
		prev_p = fl_w

	holder.queue_free()
	var mean_e := 0.0
	for e in errs:
		mean_e += e
	mean_e = mean_e / maxf(1.0, float(errs.size()))
	return {"mean": mean_e, "max": max_err, "spike": max_spike}


func _bench_spring_bone_simulator(parent: Node3D) -> Dictionary:
	# Construct 4-bone sleeve chain inside Skeleton3D
	var skel := Skeleton3D.new()
	parent.add_child(skel)
	var parent_idx := -1
	for i in range(5):
		skel.add_bone("Sleeve_%d" % i)
		if parent_idx >= 0:
			skel.set_bone_parent(i, parent_idx)
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, Vector3(0.0, -0.15 if i > 0 else 0.0, 0.0)))
		parent_idx = i

	var sim := SpringBoneSimulator3D.new()
	sim.active = true
	sim.setting_count = 1
	sim.set_root_bone(0, 0)
	sim.set_end_bone(0, 4)
	sim.set_stiffness(0, 1.4)
	sim.set_drag(0, 0.35)
	sim.set_gravity(0, 9.8)
	skel.add_child(sim)
	sim.reset()

	var dt := 1.0 / 60.0
	var max_disp := 0.0
	var peak_tip_f := 0
	var peak_tip_val := 0.0
	var settle_s := 0.0
	var t0 := Time.get_ticks_usec()
	for f in range(90):
		var drive_x := sin(f * dt * 8.0) * 0.25 if f < 30 else 0.0
		skel.position.x = drive_x
		await process_frame
		var tip_world := skel.global_transform * skel.get_bone_global_pose(4).origin
		var disp := absf(tip_world.x - drive_x)
		max_disp = maxf(max_disp, disp)
		if f < 30 and absf(tip_world.x) > peak_tip_val:
			peak_tip_val = absf(tip_world.x)
			peak_tip_f = f
		if f >= 30 and disp > 0.01:
			settle_s = (f - 30) * dt
	var us := float(Time.get_ticks_usec() - t0) / 90.0
	var lag_frames := maxi(0, peak_tip_f - 12)
	skel.queue_free()
	return {"us": us, "max_disp": max_disp, "lag_frames": lag_frames, "settle_s": settle_s}


func _bench_custom_damped_spring() -> Dictionary:
	# 4-bone analytic semi-implicit damped spring chain (portable, deterministic!)
	var seg_len := 0.15
	var pos: Array[Vector3] = []
	var vel: Array[Vector3] = []
	for i in range(5):
		pos.append(Vector3(0.0, -i * seg_len, 0.0))
		vel.append(Vector3.ZERO)

	var dt := 1.0 / 60.0
	var stiffness := 120.0
	var damping := 10.5
	var max_disp := 0.0
	var peak_tip_f := 0
	var peak_root_f := 12  # sin(t*8) peaks around pi/2 / 8 = 0.196s = 12f
	var peak_tip_val := 0.0
	var settle_s := 0.0
	var t0 := Time.get_ticks_usec()

	for f in range(120):
		var drive_x := sin(f * dt * 8.0) * 0.25 if f < 40 else 0.0
		pos[0] = Vector3(drive_x, 0.0, 0.0)
		for i in range(1, 5):
			var target := pos[i - 1] + Vector3(0.0, -seg_len, 0.0)
			var acc := (target - pos[i]) * stiffness - vel[i] * damping
			vel[i] += acc * dt
			pos[i] += vel[i] * dt
			# Preserve exact bone length constraint
			var dir := (pos[i] - pos[i - 1]).normalized()
			pos[i] = pos[i - 1] + dir * seg_len
		var disp := absf(pos[4].x - drive_x)
		max_disp = maxf(max_disp, disp)
		if f < 40 and absf(pos[4].x) > peak_tip_val:
			peak_tip_val = absf(pos[4].x)
			peak_tip_f = f
		if f >= 40 and disp > 0.01:
			settle_s = (f - 40) * dt

	var us := float(Time.get_ticks_usec() - t0) / 120.0
	return {"us": us, "max_disp": max_disp, "lag_frames": maxi(0, peak_tip_f - peak_root_f), "settle_s": settle_s}
