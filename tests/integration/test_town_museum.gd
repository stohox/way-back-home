## 张塝镇乡土记忆博物馆集成测试（主世界门楼入口 + 独立室内展厅：老屋陈列馆 + 蕲春方言传习厅）
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"


func test_town_world_uses_museum_exterior_portal_not_yard_pedestals() -> void:
	var packed := load("res://scenes/world/zhangbang_town.tscn") as PackedScene
	assert_not_null(packed)
	var town := packed.instantiate()
	add_child_autofree(town)
	await get_tree().process_frame

	var museum := town.find_child("OldHouseMuseumPlugin", true, false) as OldHouseMuseumPlugin
	assert_not_null(museum, "主世界应挂载博物馆外部门楼插件")
	assert_eq(museum.museum_mode, "exterior_portal", "主世界应使用 exterior_portal 模式而非老屋院坪摆台")
	assert_true(museum.has_exterior_portal(), "桥东大道应建造乡土记忆博物馆门楼与入口")
	assert_false(museum.has_interior_pedestals(), "奶奶老屋院坪不应再摆放室外展台")

	var lm := SceneManager.get_fast_travel_target("town_museum")
	assert_false(lm.is_empty(), "fast_travel.json 应包含博物馆传送地标")


func test_town_museum_interior_scene_exhibits_and_dialect_wall() -> void:
	GameState.mark_object_triggered("old_camera")
	GameState.mark_object_triggered("radio")

	var packed := load("res://scenes/locations/town_museum.tscn") as PackedScene
	assert_not_null(packed)
	var scene := packed.instantiate() as TownMuseumScene
	add_child_autofree(scene)
	await get_tree().process_frame
	await get_tree().physics_frame

	assert_not_null(scene.museum_plugin, "博物馆室内应挂载 OldHouseMuseumPlugin")
	assert_true(scene.museum_plugin.has_interior_pedestals(), "博物馆西展厅应布置室内记忆展台")
	assert_eq(scene.museum_plugin.get_total_count(), 10)
	assert_eq(scene.get_dialect_plaque_count(), 16, "博物馆东展厅应布置 16 块蕲春方言展板")

	# 导览台一键归位应成功陈列背包中的 2 件老物件
	scene.on_curator_desk_interact()
	assert_eq(scene.museum_plugin.get_placed_count(), 2)

	# 东展厅研读一块方言展板应解锁并持久化
	scene.interact_dialect_plaque("de_wei")
	assert_true(scene.dialect_plugin.is_unlocked("de_wei"))
	assert_eq(scene.dialect_plugin.get_unlocked_count(), 1)

	# 出口触发器与场景登记齐全
	assert_not_null(scene.find_child("MuseumExitTrigger", true, false), "博物馆应提供返回张塝镇的出口门")
	var meta := SceneManager._find_scene_by_id("town_museum")
	assert_false(meta.is_empty(), "scenes.json 应登记 town_museum 场景")
