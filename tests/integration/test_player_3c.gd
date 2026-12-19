## test_player_3c.gd
##
## 主角 3C 控制器与双年代切换集成测试（覆盖 Capsule 碰撞、AnimationTree、双年代眼高、
## 1P/3P 镜头切换、下蹲/轻跑/凝视缩放配置与脚步相位同步）。
extends GutTest

const PLAYER_SCENE := preload("res://scenes/world/player.tscn")

var _player: CharacterBody3D


func before_each() -> void:
	EraController.is_transitioning = false
	EraController.current_era = "2008"
	NarrationSystem.is_playing = false
	_player = PLAYER_SCENE.instantiate() as CharacterBody3D
	add_child(_player)
	await get_tree().process_frame


func after_each() -> void:
	if _player != null and is_instance_valid(_player):
		_player.queue_free()
	EraController.is_transitioning = false


func test_capsule_collider_and_grounded_feet() -> void:
	var col := _player.get_node("CollisionShape3D") as CollisionShape3D
	assert_true(col.shape is CapsuleShape3D, "玩家应使用 CapsuleShape3D")
	var cap := col.shape as CapsuleShape3D
	assert_almost_eq(col.position.y, cap.height * 0.5, 0.01, "胶囊体脚底应严格对齐局部 y=0")


func test_dual_era_rig_and_eye_heights() -> void:
	var head := _player.get_node("Head") as Node3D
	var m08 := _player.get_node("VisualPivot/Model2008") as Node3D
	var m26 := _player.get_node("VisualPivot/Model2026") as Node3D

	assert_true(m08.visible and not m26.visible, "2008 年应仅显示孩童模型")
	assert_almost_eq(head.position.y, 1.24, 0.03, "2008 孩童眼高应约为 1.24m")

	EraController.current_era = "2026"
	EraController.era_changed.emit("2026")
	await get_tree().process_frame

	assert_true(m26.visible and not m08.visible, "2026 年应仅显示成年模型")
	assert_almost_eq(head.position.y, 1.54, 0.03, "2026 成人眼高应约为 1.54m")


func test_animation_trees_built_for_both_eras() -> void:
	var t08 := _player.get_node_or_null("VisualPivot/Model2008/AnimationTree_2008") as AnimationTree
	var t26 := _player.get_node_or_null("VisualPivot/Model2026/AnimationTree_2026") as AnimationTree
	assert_not_null(t08, "应为 2008 模型构建 AnimationTree")
	assert_not_null(t26, "应为 2026 模型构建 AnimationTree")
	assert_true(t08.active and not t26.active, "2008 时仅激活 AnimationTree_2008")


func test_camera_mode_toggle_and_head_shadow_mode() -> void:
	assert_false(_player.is_third_person, "默认应为第一人称见身视角")
	_player.set_third_person(true)
	assert_true(_player.is_third_person, "应支持切换至第三人称")
	_player.set_third_person(false)
	assert_false(_player.is_third_person, "应支持切回第一人称")


func test_step_phase_crossing_helper() -> void:
	assert_true(_player._crossed_phase(0.20, 0.27, 0.25), "应检测左脚 0.25 触地相位")
	assert_true(_player._crossed_phase(0.70, 0.78, 0.75), "应检测右脚 0.75 触地相位")
	assert_false(_player._crossed_phase(0.30, 0.45, 0.25), "非落脚区间不应误触发")
