## test_feature_flags_and_modules.gd
##
## 插件化玩法开关（FeatureFlags）与 GameState.modules 存档分舱（SAVE_VERSION = 3）单元测试。
extends GutTest

const SAVE_PATH := "user://saves/save_slot_1.json"


func before_each() -> void:
	FeatureFlags.clear_overrides()
	FeatureFlags.reload()
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)


func after_each() -> void:
	FeatureFlags.clear_overrides()
	GameState.is_combat_session = false


func test_features_json_loads_and_respects_era() -> void:
	var all_ids := FeatureFlags.get_all_ids()
	assert_true("wanted_stars_2008" in all_ids, "features.json 应登记 wanted_stars_2008")
	assert_true(FeatureFlags.is_enabled("wanted_stars_2008"), "wanted_stars_2008 默认应启用")
	assert_true(FeatureFlags.is_enabled("wanted_stars_2008", "2008"), "wanted_stars_2008 在 2008 应生效")
	assert_false(FeatureFlags.is_enabled("wanted_stars_2008", "2026"), "wanted_stars_2008 在 2026 应关闭")
	assert_false(FeatureFlags.is_enabled("rephoto_comparison"), "未开启的玩法应返回 false")
	assert_false(FeatureFlags.is_enabled("non_existent_feature"), "未知开关应返回 false")


func test_feature_override_works_without_disk_write() -> void:
	FeatureFlags.set_override("wanted_stars_2008", false)
	assert_false(FeatureFlags.is_enabled("wanted_stars_2008"), "覆写为 false 后应禁用")
	FeatureFlags.clear_overrides()
	assert_true(FeatureFlags.is_enabled("wanted_stars_2008"), "清除覆写后应恢复配置值")


func test_gamestate_modules_roundtrip_and_isolation() -> void:
	assert_eq(GameState.SAVE_VERSION, 3, "存档版本应升级为 3")

	GameState.patch_module("wanted_stars", "total_escapes", 4, false)
	GameState.patch_module("wallet", "coin_2008", 15, false)
	assert_true(GameState.save_game(), "v3 存档写入应成功")

	# 读回校验深拷贝隔离（外部修改不应污染内部）
	var ws_copy := GameState.get_module("wanted_stars")
	ws_copy["total_escapes"] = 999
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_escapes", 0)), 4, "get_module 应返回深拷贝")

	# 独立战斗会话下应拒绝写入 modules
	GameState.is_combat_session = true
	GameState.patch_module("wanted_stars", "total_escapes", 88, false)
	GameState.is_combat_session = false
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_escapes", 0)), 4, "战斗隔离期间不得污染 modules")

	GameState.reset_to_initial()
	assert_eq(GameState.get_module("wanted_stars").size(), 0, "重置后 modules 应清空")

	assert_true(GameState.load_game(), "v3 读档应成功")
	assert_eq(int(GameState.get_module_value("wanted_stars", "total_escapes", 0)), 4, "读档应恢复 wanted_stars 分舱")
	assert_eq(int(GameState.get_module_value("wallet", "coin_2008", 0)), 15, "读档应恢复 wallet 分舱")


func test_load_v2_save_without_modules_upgrades_cleanly() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	var legacy_v2 := {
		"save_version": 2,
		"current_scene_id": "tianliu_village",
		"current_era": "2008",
		"triggered_objects": ["old_camera"],
		"backpack_items": [],
		"travel_count": 2,
		"ending_triggered": false,
		"intro_played": true,
		"quest_states": {},
		"active_quest_id": "",
		"npc_flags": {"met_wang": true},
		"unlocked_landmarks": ["tianliu_village"],
		"town_player_pos": {},
		"vehicle_unlocked": false
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	assert_not_null(file, "应能写入模拟 v2 旧存档")
	file.store_string(JSON.stringify(legacy_v2, "  "))
	file.close()

	assert_true(GameState.load_game(), "v2 旧档应无损读入")
	assert_true(bool(GameState.get_npc_flag("met_wang", false)), "v2 npc_flags 应保留")
	assert_eq(GameState.modules.size(), 0, "缺失 modules 时应默认初始化为空字典")
