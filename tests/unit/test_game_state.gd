## test_game_state.gd
##
## GameState 存档/读档单元测试。[br]
## 测试内容：[br]
##   - 存档/读档 roundtrip[br]
##   - 损坏存档返回 false[br]
##   - 结局条件判定
extends GutTest

## 存档路径常量（与 GameState.SAVE_PATH 一致）
const SAVE_PATH := "user://saves/save_slot_1.json"


## 测试前重置 GameState 并清理存档
func before_each() -> void:
	GameState.reset_to_initial()
	GameState.current_scene_id = "tianliu_village"
	GameState.current_era = "2008"
	# 清理存档文件
	_delete_save_file()


## 删除存档文件
func _delete_save_file() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)


## 测试存档/读档 roundtrip
func test_save_load_roundtrip() -> void:
	# 设置一些状态
	GameState.current_scene_id = "qiaodong_market"
	GameState.current_era = "2026"
	GameState.mark_object_triggered("old_camera")
	GameState.mark_object_triggered("water_well")

	# 存档
	var save_ok := GameState.save_game()
	assert_true(save_ok, "存档应成功")

	# 重置状态
	GameState.reset_to_initial()
	assert_eq(GameState.current_scene_id, "tianliu_village", "重置后场景应为田六村")
	assert_eq(GameState.triggered_objects.size(), 0, "重置后触发物件应为 0")

	# 读档
	var load_ok := GameState.load_game()
	assert_true(load_ok, "读档应成功")
	assert_eq(GameState.current_scene_id, "qiaodong_market", "读档后场景应为桥东市场")
	assert_eq(GameState.current_era, "2026", "读档后时点应为 2026")
	assert_eq(GameState.triggered_objects.size(), 2, "读档后触发物件应为 2")
	assert_true("old_camera" in GameState.triggered_objects, "应包含 old_camera")
	assert_true("water_well" in GameState.triggered_objects, "应包含 water_well")


## 测试损坏存档返回 false
func test_corrupted_save_returns_false() -> void:
	# 确保存档目录存在
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	# 写入损坏的存档文件
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	assert_not_null(file, "应能创建损坏存档文件")
	file.store_string("{invalid json content")
	file.close()

	# 尝试读档
	var load_ok := GameState.load_game()
	assert_false(load_ok, "损坏存档应返回 false")


## 测试结局条件判定
func test_ending_condition() -> void:
	GameState.current_scene_id = "tianliu_village"
	# 触发所有 10 个物件
	for obj_id in GameState.ALL_OBJECTS:
		GameState.mark_object_triggered(obj_id)
	assert_true(GameState.ending_triggered, "触发所有物件后结局应触发")


## 测试结局条件不满足——物件未全部触发
func test_ending_condition_not_met_partial() -> void:
	GameState.current_scene_id = "tianliu_village"
	GameState.mark_object_triggered("old_camera")
	assert_false(GameState.ending_triggered, "仅触发 1 个物件结局不应触发")


## 测试结局条件不满足——场景不对
func test_ending_condition_not_met_wrong_scene() -> void:
	GameState.current_scene_id = "qiaodong_market"
	for obj_id in GameState.ALL_OBJECTS:
		GameState.mark_object_triggered(obj_id)
	# 即使所有物件触发，场景不是田六村也不应触发
	assert_false(GameState.ending_triggered, "场景不是田六村结局不应触发")


## 测试存档状态检查——无存档
func test_check_save_status_no_save() -> void:
	_delete_save_file()
	var status := GameState.check_save_status()
	assert_eq(status, 0, "无存档应返回 0")


## 测试存档状态检查——有效存档
func test_check_save_status_valid() -> void:
	_delete_save_file()
	GameState.save_game()
	var status := GameState.check_save_status()
	assert_eq(status, 1, "有效存档应返回 1")


## 测试存档状态检查——损坏存档
func test_check_save_status_corrupted() -> void:
	# 确保存档目录存在
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	# 写入损坏的存档文件
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string("{invalid json")
	file.close()

	var status := GameState.check_save_status()
	assert_eq(status, 2, "损坏存档应返回 2")


## 测试重置到初始状态
func test_reset_to_initial() -> void:
	GameState.current_scene_id = "qiaodong_market"
	GameState.current_era = "2026"
	GameState.mark_object_triggered("old_camera")
	GameState.ending_triggered = true

	GameState.reset_to_initial()
	assert_eq(GameState.current_scene_id, "tianliu_village", "重置后场景应为田六村")
	assert_eq(GameState.current_era, "2008", "重置后时点应为 2008")
	assert_eq(GameState.triggered_objects.size(), 0, "重置后触发物件应为 0")
	assert_eq(GameState.get_backpack_count(), 0, "重置后背包应为 0")
	assert_false(GameState.ending_triggered, "重置后结局不应触发")


## 测试背包收集与存档持久化
func test_backpack_collection_and_persistence() -> void:
	_delete_save_file()
	GameState.reset_to_initial()

	assert_true(GameState.collect_item("old_camera", "2008"), "首次收集旧相机应返回 true")
	assert_false(GameState.collect_item("old_camera", "2008"), "重复收集应幂等返回 false")
	assert_true(GameState.has_backpack_item("old_camera"), "背包应包含 old_camera")
	assert_eq(GameState.get_backpack_count(), 1, "背包数量应为 1")

	GameState.mark_object_triggered("abacus")
	assert_true(GameState.has_backpack_item("abacus"), "触发记忆物件应自动收入背包")
	assert_eq(GameState.get_backpack_count(), 2, "背包数量应为 2")

	GameState.reset_to_initial()
	assert_eq(GameState.get_backpack_count(), 0, "重置后内存背包应清空")
	assert_true(GameState.load_game(), "应成功读取背包存档")
	assert_eq(GameState.get_backpack_count(), 2, "读档后应恢复 2 件背包物品")
	assert_true(GameState.has_backpack_item("old_camera"), "读档后应包含 old_camera")
	assert_true(GameState.has_backpack_item("abacus"), "读档后应包含 abacus")


## 测试 v1 旧存档无损升级到 v2
func test_v1_to_v2_save_migration() -> void:
	_delete_save_file()
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")

	var v1_data := {
		"save_version": 1,
		"saved_at": "2026-12-19T12:00:00",
		"current_scene_id": "qiaodong_market",
		"current_era": "2026",
		"triggered_objects": ["old_camera", "abacus"],
		"backpack_items": [
			{"id": "old_camera", "name": "旧胶片相机", "scene_id": "tianliu_village", "era": "2008", "model": ""}
		],
		"travel_count": 3,
		"ending_triggered": false,
		"intro_played": true,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	assert_not_null(file)
	file.store_string(JSON.stringify(v1_data, "  "))
	file.close()

	GameState.reset_to_initial()
	assert_true(GameState.load_game(), "v1 旧存档应能成功读取升级")
	assert_eq(GameState.current_scene_id, "qiaodong_market")
	assert_eq(GameState.current_era, "2026")
	assert_eq(GameState.travel_count, 3)
	assert_true(GameState.intro_played)
	assert_true("old_camera" in GameState.triggered_objects)
	assert_true("abacus" in GameState.triggered_objects)
	assert_true(GameState.has_backpack_item("abacus"), "v1 缺失背包项应自动补入")
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_AVAILABLE, "v1 升级后 Story A 应初始化为 AVAILABLE")
	assert_true(GameState.is_landmark_unlocked("tianliu_village"), "v1 升级后默认解锁田六村传送点")
	assert_false(GameState.vehicle_unlocked, "v1 升级后默认未解锁全镇载具")


## 测试 v2 扩展字段 roundtrip 与独立战斗模式存档强隔离
func test_v2_roundtrip_and_combat_isolation() -> void:
	_delete_save_file()
	GameState.reset_to_initial()
	GameState.quest_states["story_a_cumin"] = {"status": "ACTIVE", "step_index": 1}
	GameState.active_quest_id = "story_a_cumin"
	GameState.set_npc_flag("met_alimu_2026", true, false)
	GameState.unlock_landmark("qiaodong_market", false)
	GameState.set_town_player_pos(Vector3(12.5, 0.02, -4.0), deg_to_rad(90.0))
	assert_true(GameState.save_game(), "v2 存档应成功")

	# 模拟进入独立战斗模式：任何写盘与状态变更必须被隔离
	GameState.is_combat_session = true
	assert_false(GameState.save_game(), "战斗会话严禁覆盖探索存档")
	GameState.mark_object_triggered("radio")
	GameState.unlock_landmark("central_school")
	assert_false("radio" in GameState.triggered_objects, "战斗会话不得污染 triggered_objects")
	assert_false(GameState.is_landmark_unlocked("central_school"), "战斗会话不得污染传送地标")
	GameState.is_combat_session = false

	GameState.reset_to_initial()
	assert_true(GameState.load_game(), "v2 存档应成功读取")
	assert_eq(GameState.active_quest_id, "story_a_cumin")
	assert_eq(int(GameState.quest_states.get("story_a_cumin", {}).get("step_index", -1)), 1)
	assert_true(bool(GameState.get_npc_flag("met_alimu_2026", false)))
	assert_true(GameState.is_landmark_unlocked("qiaodong_market"))
	assert_almost_eq(float(GameState.town_player_pos.get("x", 0.0)), 12.5, 0.02)
	assert_false("radio" in GameState.triggered_objects)
