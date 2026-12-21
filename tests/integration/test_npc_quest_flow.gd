## test_npc_quest_flow.gd
##
## NpcBase 实体交互、双年代切换、头顶任务标更新与故事线 A 全流程集成测试。
extends GutTest

var _last_stall_order: String = ""


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2026"
	EraController.is_transitioning = false
	QuestManager.reload_quests()
	DialogueManager.end_dialogue()
	DialogueManager.reload_dialogues()
	_last_stall_order = ""
	DialogueManager.register_stall_handler(func(stall_id: String, dish: String):
		_last_stall_order = "%s:%s" % [stall_id, dish]
	)


func after_each() -> void:
	DialogueManager.end_dialogue()
	DialogueManager.register_stall_handler(Callable())


func test_npc_era_switching_and_story_a_end_to_end() -> void:
	var uncle := NpcBase.new()
	uncle.npc_id = "npc_uyghur_uncle"
	add_child_autofree(uncle)

	var boss := NpcBase.new()
	boss.npc_id = "npc_bbq_boss"
	add_child_autofree(boss)

	await get_tree().process_frame

	assert_true(uncle.is_non_pickup_interactable())
	assert_true(uncle.get_interaction_prompt().contains("阿力木大叔"))
	assert_eq(uncle._marker_label.text, "!", "2026 初始状态下阿力木大叔头顶应显示 !")

	# 1. 与 2026 阿力木大叔对话并接取故事线 A
	uncle.on_interact()
	assert_true(DialogueManager.is_active)
	DialogueManager.select_choice(0) # 接取任务 -> accept_story
	DialogueManager.select_choice(0) # 结束对话
	assert_false(DialogueManager.is_active)
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_ACTIVE)
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 0)

	# 2. 切到 2008 年，验证老王头顶显示 ? 并推进至找孜然罐
	EraController.current_era = "2008"
	EraController.era_changed.emit("2008")
	await get_tree().process_frame
	assert_eq(boss._marker_label.text, "?", "2008 年老王应显示 ?")

	boss.on_interact()
	assert_true(DialogueManager.is_active)
	DialogueManager.select_choice(0) # 触发 advance_quest -> step 1
	assert_false(DialogueManager.is_active)
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 1)

	# 3. 收集 2008 铁皮孜然罐 -> 自动推进至 step 2
	GameState.collect_item("vintage_cumin_jar", "2008")
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 2)
	assert_eq(uncle._marker_label.text, "?", "2008 年阿力木大叔应显示 ?")

	# 4. 与 2008 阿力木对话拿到合影 -> 推进至 step 3
	uncle.on_interact()
	assert_true(DialogueManager.is_active)
	DialogueManager.select_choice(0)
	assert_false(DialogueManager.is_active)
	assert_true(GameState.has_backpack_item("nightmarket_ledger_photo"))
	assert_eq(QuestManager.get_quest_step_index("story_a_cumin"), 3)

	# 5. 切回 2026 年交付并完成故事线 A + 验证点串动作触发
	EraController.current_era = "2026"
	EraController.era_changed.emit("2026")
	await get_tree().process_frame
	assert_eq(uncle._marker_label.text, "?", "2026 年阿力木大叔应显示交付标记 ?")

	uncle.on_interact()
	assert_true(DialogueManager.is_active)
	DialogueManager.select_choice(0) # complete_quest -> 进入 reunion
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_COMPLETED)
	assert_true(bool(GameState.get_npc_flag("story_a_reunion", false)))
	assert_true(GameState.has_backpack_item("cumin_keepsake"))

	# 6. 在重聚节点再点一串羊肉串验证 trigger_stall 动作
	DialogueManager.select_choice(0)
	assert_eq(_last_stall_order, "stall_xinjiang_kebab:lamb_skewer_2026")
	DialogueManager.select_choice(0)
	assert_false(DialogueManager.is_active)
