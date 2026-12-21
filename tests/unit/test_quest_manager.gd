## test_quest_manager.gd
##
## QuestManager 多线状态流转、跨年代条件推进与 NPC 标记查询单元测试。
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2026"
	QuestManager.reload_quests()


func test_initial_quest_state_and_npc_marker() -> void:
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_AVAILABLE)
	assert_eq(QuestManager.get_npc_marker("npc_uyghur_uncle", "2026"), "!", "2026 年阿力木大叔头顶应显示可接任务 !")
	assert_eq(QuestManager.get_npc_marker("npc_uyghur_uncle", "2008"), "", "2008 年阿力木大叔尚未接取任务时不应显示 !")


func test_story_a_cross_era_progression() -> void:
	assert_true(QuestManager.start_quest("story_a_cumin"))
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_ACTIVE)
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 0)

	# Step 0 需在 2008 年找烧烤老王
	assert_eq(QuestManager.get_npc_marker("npc_bbq_boss", "2008"), "?")
	assert_true(QuestManager.advance_quest("story_a_cumin", 1))
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 1)

	# Step 1 在 2008 年收集铁皮孜然罐应自动推进到 Step 2
	EraController.current_era = "2008"
	GameState.collect_item("vintage_cumin_jar", "2008")
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 2)
	assert_eq(QuestManager.get_npc_marker("npc_uyghur_uncle", "2008"), "?")

	# Step 2 -> Step 3（回 2026 年交付）
	assert_true(QuestManager.advance_quest("story_a_cumin", 3))
	assert_eq(QuestManager.get_npc_marker("npc_uyghur_uncle", "2026"), "?")

	# 完成故事线并发放纪念信物到背包
	assert_true(QuestManager.complete_quest("story_a_cumin"))
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_COMPLETED)
	assert_true(GameState.has_backpack_item("cumin_keepsake"))
	assert_eq(QuestManager.get_npc_marker("npc_uyghur_uncle", "2026"), "")
