## test_dialogue_manager.gd
##
## DialogueManager 分支对话、条件过滤、动作副作用与缺失 ID 兜底单元测试。
extends GutTest

var _started_count: int = 0
var _ended_count: int = 0
var _last_node: Dictionary = {}


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2026"
	EraController.is_transitioning = false
	QuestManager.reload_quests()
	DialogueManager.end_dialogue()
	DialogueManager.reload_dialogues()
	_started_count = 0
	_ended_count = 0
	_last_node = {}


func _on_started(_npc: String, _dlg: String) -> void:
	_started_count += 1


func _on_ended(_npc: String, _dlg: String) -> void:
	_ended_count += 1


func _on_node(node_data: Dictionary) -> void:
	_last_node = node_data


func test_dialogues_loaded() -> void:
	var ok := DialogueManager.start_dialogue("dlg_alimu_2026", "npc_uyghur_uncle")
	assert_true(ok, "应成功启动桥东夜市阿力木大叔 2026 对话")
	assert_true(DialogueManager.is_active)
	DialogueManager.end_dialogue()
	assert_false(DialogueManager.is_active)


func test_branching_choice_starts_quest_and_ends_cleanly() -> void:
	var s_cb := Callable(self, "_on_started")
	var e_cb := Callable(self, "_on_ended")
	var n_cb := Callable(self, "_on_node")
	DialogueManager.dialogue_started.connect(s_cb)
	DialogueManager.dialogue_ended.connect(e_cb)
	DialogueManager.node_changed.connect(n_cb)

	assert_true(DialogueManager.start_dialogue("dlg_alimu_2026", "npc_uyghur_uncle"))
	assert_eq(_started_count, 1)
	assert_eq(DialogueManager.current_node_id, "intro")

	# 选第 0 项：接取故事线 A
	DialogueManager.select_choice(0)
	assert_eq(DialogueManager.current_node_id, "accept_story")
	assert_eq(QuestManager.get_quest_status("story_a_cumin"), QuestManager.STATUS_ACTIVE)

	# 结束对话
	DialogueManager.select_choice(0)
	assert_false(DialogueManager.is_active)
	assert_eq(_ended_count, 1)

	DialogueManager.dialogue_started.disconnect(s_cb)
	DialogueManager.dialogue_ended.disconnect(e_cb)
	DialogueManager.node_changed.disconnect(n_cb)


func test_missing_dialogue_id_fallback() -> void:
	assert_true(DialogueManager.start_dialogue("nonexistent_dlg_999", "npc_test", "路人甲"))
	assert_true(DialogueManager.is_active)
	assert_eq(DialogueManager.current_node_id, "fallback")
	DialogueManager.select_choice(0)
	assert_false(DialogueManager.is_active, "兜底对话选择离开后应正确关闭")
