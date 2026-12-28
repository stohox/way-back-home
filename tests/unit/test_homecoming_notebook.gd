## 验证《归乡》实体宣纸摊开笔记本 UI（记忆 / 方言 / 任务三合一）
extends GutTest


func test_notebook_renders_all_three_tabs_and_switches_cleanly() -> void:
	var hud_ps := load("res://scenes/ui/hud.tscn") as PackedScene
	var hud := hud_ps.instantiate()
	add_child_autofree(hud)

	hud.call("open_journal")
	assert_true(bool(hud.call("is_journal_open")), "open_journal 应打开统一宣纸手账")
	assert_eq(str(hud.call("get_journal_active_tab")), "memories", "Tab 默认打开记忆页签")

	var nb := hud.get_node_or_null("Root/HomecomingNotebookOverlay") as HomecomingNotebookUI
	assert_not_null(nb, "应创建 HomecomingNotebookOverlay 节点")
	assert_true(nb.visible, "实体宣纸手账应可见")

	hud.call("open_journal_tab", "dialect")
	assert_eq(nb.get_active_tab(), "dialect", "应能直达方言页签")
	assert_eq(nb._right_list.get_child_count(), nb._dialect_entries.size(), "方言页应渲染全部 16 条词条")

	nb.set_active_tab("quests")
	assert_eq(nb.get_active_tab(), "quests", "应能切至任务页签")
	assert_gt(nb._right_list.get_child_count(), 0, "任务页应渲染委托内容")

	hud.call("close_journal")
	assert_false(bool(hud.call("is_journal_open")), "close_journal 应关闭手账")
	assert_false(nb.visible, "关闭后实体宣纸手账应隐藏")
