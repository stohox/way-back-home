## 可切换主角（默认/小樱/坤坤）与坤坤篮球场新模型测试
extends GutTest


var _prev_char_id: String = "default"

func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	_prev_char_id = GameState.selected_character_id
	GameState.selected_character_id = "default"
	EraController.current_era = "2026"


func after_each() -> void:
	GameState.set_selected_character(_prev_char_id)


func test_switch_protagonist_xiaoying_and_kunkun() -> void:
	assert_true(ResourceLoader.exists("res://assets/models/characters/protagonist_xiaoying.glb"), "小樱模型应已入库")
	assert_true(ResourceLoader.exists("res://assets/models/npcs/npc_kunkun_basketball.glb"), "坤坤模型应已入库")

	var player_ps := load("res://scenes/world/player.tscn") as PackedScene
	var player := player_ps.instantiate() as CharacterBody3D
	add_child_autofree(player)
	await get_tree().process_frame

	assert_eq(GameState.set_selected_character("xiaoying"), "xiaoying")
	await get_tree().process_frame
	var sk_xy := player.call("get_active_skeleton") as Skeleton3D
	assert_not_null(sk_xy, "切到小樱后应挂载有效 20 骨 Skeleton3D")
	assert_ne(sk_xy.find_bone("Hand.R"), -1, "小樱骨架应包含 Hand.R 挂载点")
	assert_true((player.get_node("VisualPivot/Model_xiaoying") as Node3D).visible)
	assert_false((player.get_node("VisualPivot/Model2026") as Node3D).visible)

	assert_eq(GameState.cycle_selected_character(), "kunkun")
	await get_tree().process_frame
	var sk_kk := player.call("get_active_skeleton") as Skeleton3D
	assert_not_null(sk_kk, "切到坤坤后应挂载有效 20 骨 Skeleton3D")
	assert_ne(sk_kk.find_bone("Hand.R"), -1, "坤坤骨架应包含 Hand.R 挂载点")
	assert_true((player.get_node("VisualPivot/Model_kunkun") as Node3D).visible)
	assert_false((player.get_node("VisualPivot/Model_xiaoying") as Node3D).visible)

	assert_eq(GameState.cycle_selected_character(), "default")
	await get_tree().process_frame
	assert_true((player.get_node("VisualPivot/Model2026") as Node3D).visible)


func test_basketball_egg_uses_kunkun_glb() -> void:
	var plugin := BasketballEggPlugin.new()
	add_child_autofree(plugin)
	plugin.setup(null)
	await get_tree().process_frame
	var k_model := plugin.find_child("KunkunModel", true, false) as Node3D
	assert_not_null(k_model, "篮球场彩蛋应加载真实 npc_kunkun_basketball.glb 而非方块人")
