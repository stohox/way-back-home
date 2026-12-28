## 《归乡》实体宣纸摊开笔记本 UI（HomecomingNotebookUI）
##
## 借鉴原神 PC 端《冒险之证》实体双页手账本结构（fr=1633）：
##   - 深褐皮质硬壳封底 + 4 角旧黄铜包角 + 中央书脊暗影装订线
##   - 左右双开暖宣纸内页（#F2ECE0 + 深墨棕字 #2E2924，WCAG AAA 高对比度）
##   - 左侧书缘彩色索引页签：记忆（暖金）/ 方言（竹青）/ 任务（朱砂）
##   - 左页：自定义绘制圆形进度环 + 分区统计 / 追踪卡片；右页：可滚动卡片列表（支持方言点击试听、任务点击追踪）
class_name HomecomingNotebookUI
extends Control

signal close_requested()
signal tab_changed(tab_id: String)

const TAB_DEFS := [
	{"id": "memories", "label": "记\n忆", "color": Color(0.84, 0.66, 0.30, 1.0)},
	{"id": "dialect", "label": "方\n言", "color": Color(0.32, 0.62, 0.52, 1.0)},
	{"id": "quests", "label": "任\n务", "color": Color(0.76, 0.36, 0.28, 1.0)},
]

const PAGE_BG := Color(0.95, 0.92, 0.87, 1.0)      # 宣纸暖白 #F2ECE0
const PAGE_BG_ALT := Color(0.91, 0.87, 0.80, 1.0)  # 右页/条目浅宣色
const LEATHER_BG := Color(0.24, 0.17, 0.11, 1.0)   # 皮质封皮深褐
const INK_DARK := Color(0.18, 0.15, 0.12, 1.0)     # 浓墨主文字
const INK_MUTED := Color(0.42, 0.36, 0.29, 0.92)   # 淡墨副文字
const SPINE_SHADOW := Color(0.20, 0.14, 0.08, 0.28)
const RULE_LINE := Color(0.68, 0.60, 0.46, 0.42)

var current_tab: String = "memories"
var _object_catalog: Array = []
var _dialect_entries: Array = []
var _dialect_voice_player: AudioStreamPlayer = null

var _serif_font: Font = null
var _tab_btns: Dictionary = {}
var _left_title: Label = null
var _left_sub: Label = null
var _left_ring: _ProgressRing = null
var _left_details: VBoxContainer = null
var _right_title: Label = null
var _right_list: VBoxContainer = null
var _footer_hint: Label = null


func setup(object_catalog: Array) -> void:
	_object_catalog = object_catalog
	if ResourceLoader.exists(UiTokens.FONT_SERIF):
		_serif_font = load(UiTokens.FONT_SERIF) as Font
	_load_dialect_catalog()
	_dialect_voice_player = AudioStreamPlayer.new()
	_dialect_voice_player.name = "NotebookDialectPlayer"
	_dialect_voice_player.bus = "Narration" if AudioServer.get_bus_index("Narration") != -1 else "Master"
	add_child(_dialect_voice_player)
	_build_book()
	refresh()


func _load_dialect_catalog() -> void:
	_dialect_entries.clear()
	var path := "res://data/qichun_dialect.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var j := JSON.new()
	if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
		_dialect_entries = (j.data as Dictionary).get("entries", [])


func set_active_tab(tab_id: String) -> void:
	var valid := false
	for td in TAB_DEFS:
		if str(td["id"]) == tab_id:
			valid = true
			break
	if not valid:
		tab_id = "memories"
	current_tab = tab_id
	_update_tab_visuals()
	refresh()
	tab_changed.emit(current_tab)


func get_active_tab() -> String:
	return current_tab


func _build_book() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# 半透明暖暗遮罩（保留隐约可见的故乡 3D 场景）
	var dim := ColorRect.new()
	dim.name = "NotebookDim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.025, 0.02, 0.56)
	add_child(dim)

	# 居中书本容器（约 960×580，兼顾 1280×720 PC 与移动端横屏）
	var is_mob := PlatformProfile.is_mobile()
	var book_w := 980.0 if is_mob else 920.0
	var book_h := 590.0 if is_mob else 560.0

	var book_host := Control.new()
	book_host.name = "BookHost"
	book_host.set_anchors_preset(Control.PRESET_CENTER)
	book_host.offset_left = -book_w * 0.5 + 16.0
	book_host.offset_right = book_w * 0.5 + 16.0
	book_host.offset_top = -book_h * 0.5
	book_host.offset_bottom = book_h * 0.5
	add_child(book_host)

	# 左侧突出书缘的彩色索引页签（借鉴原神 fr=1633）
	var tab_y := 52.0
	for i in range(TAB_DEFS.size()):
		var td: Dictionary = TAB_DEFS[i]
		var tid := str(td["id"])
		var btn := Button.new()
		btn.name = "IndexTab_" + tid
		btn.text = str(td["label"])
		btn.focus_mode = Control.FOCUS_NONE
		btn.position = Vector2(-54.0, tab_y + i * 108.0)
		btn.size = Vector2(62.0, 96.0)
		btn.add_theme_font_size_override("font_size", 18 if not is_mob else 20)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var tid_copy := tid
		btn.pressed.connect(func() -> void: set_active_tab(tid_copy))
		book_host.add_child(btn)
		_tab_btns[tid] = btn

	# 深褐皮质硬壳封底 + 四角黄铜装饰框
	var cover := Panel.new()
	cover.name = "LeatherCover"
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.add_theme_stylebox_override("panel", UiTokens.make_stylebox(LEATHER_BG, UiTokens.BRASS_BORDER, 14, 2, 0, 0))
	book_host.add_child(cover)

	# 书本四角黄铜包角装饰
	for corner in [Vector2(0, 0), Vector2(book_w - 22, 0), Vector2(0, book_h - 22), Vector2(book_w - 22, book_h - 22)]:
		var br := ColorRect.new()
		br.position = corner
		br.size = Vector2(22.0, 22.0)
		br.color = Color(0.82, 0.66, 0.34, 0.68)
		br.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cover.add_child(br)

	# 摊开的双页宣纸底板（左右留 12px 露皮质封边）
	var paper := Panel.new()
	paper.name = "XuanPaperSpread"
	paper.anchor_left = 0.0
	paper.anchor_right = 1.0
	paper.anchor_top = 0.0
	paper.anchor_bottom = 1.0
	paper.offset_left = 12.0
	paper.offset_right = -12.0
	paper.offset_top = 12.0
	paper.offset_bottom = -12.0
	paper.add_theme_stylebox_override("panel", UiTokens.make_stylebox(PAGE_BG, Color(0.62, 0.52, 0.36, 0.72), 8, 1, 0, 0))
	cover.add_child(paper)

	# 中央竖向装订书脊折痕与投影
	var spine := ColorRect.new()
	spine.name = "CenterSpineGutter"
	spine.anchor_left = 0.39
	spine.anchor_right = 0.39
	spine.anchor_top = 0.0
	spine.anchor_bottom = 1.0
	spine.offset_left = -10.0
	spine.offset_right = 10.0
	spine.color = SPINE_SHADOW
	spine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.add_child(spine)

	var stitch := ColorRect.new()
	stitch.anchor_left = 0.39
	stitch.anchor_right = 0.39
	stitch.anchor_top = 0.0
	stitch.anchor_bottom = 1.0
	stitch.offset_left = -1.0
	stitch.offset_right = 1.0
	stitch.color = Color(0.32, 0.22, 0.14, 0.55)
	stitch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.add_child(stitch)

	# 左页：概览与圆形进度环（39% 宽）
	var left_page := VBoxContainer.new()
	left_page.name = "LeftPage"
	left_page.anchor_left = 0.0
	left_page.anchor_right = 0.39
	left_page.anchor_top = 0.0
	left_page.anchor_bottom = 1.0
	left_page.offset_left = 26.0
	left_page.offset_right = -24.0
	left_page.offset_top = 24.0
	left_page.offset_bottom = -22.0
	left_page.add_theme_constant_override("separation", 10)
	paper.add_child(left_page)

	_left_title = Label.new()
	_left_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_title.add_theme_font_size_override("font_size", 26)
	_left_title.add_theme_color_override("font_color", INK_DARK)
	if _serif_font != null:
		_left_title.add_theme_font_override("font", _serif_font)
	left_page.add_child(_left_title)

	_left_sub = Label.new()
	_left_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left_sub.add_theme_font_size_override("font_size", 13)
	_left_sub.add_theme_color_override("font_color", INK_MUTED)
	left_page.add_child(_left_sub)

	var ring_wrap := CenterContainer.new()
	ring_wrap.custom_minimum_size = Vector2(0.0, 152.0)
	left_page.add_child(ring_wrap)

	_left_ring = _ProgressRing.new()
	_left_ring.custom_minimum_size = Vector2(142.0, 142.0)
	ring_wrap.add_child(_left_ring)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.color = RULE_LINE
	left_page.add_child(sep)

	_left_details = VBoxContainer.new()
	_left_details.add_theme_constant_override("separation", 7)
	_left_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_page.add_child(_left_details)

	# 右页：标题 + 滚动条目清单（61% 宽）
	var right_page := VBoxContainer.new()
	right_page.name = "RightPage"
	right_page.anchor_left = 0.39
	right_page.anchor_right = 1.0
	right_page.anchor_top = 0.0
	right_page.anchor_bottom = 1.0
	right_page.offset_left = 26.0
	right_page.offset_right = -24.0
	right_page.offset_top = 22.0
	right_page.offset_bottom = -18.0
	right_page.add_theme_constant_override("separation", 8)
	paper.add_child(right_page)

	var r_head := HBoxContainer.new()
	right_page.add_child(r_head)

	_right_title = Label.new()
	_right_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_title.add_theme_font_size_override("font_size", 20)
	_right_title.add_theme_color_override("font_color", INK_DARK)
	if _serif_font != null:
		_right_title.add_theme_font_override("font", _serif_font)
	r_head.add_child(_right_title)

	var close_btn := Button.new()
	close_btn.name = "NotebookCloseBtn"
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(36.0, 34.0)
	close_btn.add_theme_color_override("font_color", INK_DARK)
	close_btn.add_theme_stylebox_override("normal", UiTokens.make_stylebox(PAGE_BG_ALT, RULE_LINE, 8, 1, 4, 2))
	close_btn.add_theme_stylebox_override("hover", UiTokens.make_stylebox(Color(0.84, 0.72, 0.50, 0.90), UiTokens.PAPER_CARD_BORDER, 8, 1, 4, 2))
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	r_head.add_child(close_btn)

	var r_sep := ColorRect.new()
	r_sep.custom_minimum_size = Vector2(0.0, 1.0)
	r_sep.color = RULE_LINE
	right_page.add_child(r_sep)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_page.add_child(scroll)

	_right_list = VBoxContainer.new()
	_right_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_right_list)

	_footer_hint = Label.new()
	_footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_footer_hint.add_theme_font_size_override("font_size", 12)
	_footer_hint.add_theme_color_override("font_color", INK_MUTED)
	_footer_hint.text = "[1] 记忆   [2] 方言   [3] 任务   ·   [Tab] / [F8] / [Esc] 合上手账"
	right_page.add_child(_footer_hint)

	_update_tab_visuals()


func _update_tab_visuals() -> void:
	for td in TAB_DEFS:
		var tid := str(td["id"])
		var btn := _tab_btns.get(tid) as Button
		if btn == null:
			continue
		var active := (tid == current_tab)
		var base_col: Color = td["color"]
		var bg := PAGE_BG if active else base_col.darkened(0.08)
		var border := UiTokens.BRASS_BORDER_BRIGHT if active else Color(0.24, 0.17, 0.11, 0.65)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(2 if active else 1)
		sb.corner_radius_top_left = 10
		sb.corner_radius_bottom_left = 10
		sb.corner_radius_top_right = 0
		sb.corner_radius_bottom_right = 0
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", INK_DARK if active else Color(0.98, 0.96, 0.92, 0.96))
		btn.position.x = -58.0 if active else -48.0


func refresh() -> void:
	if _left_details == null or _right_list == null:
		return
	for c in _left_details.get_children():
		_left_details.remove_child(c)
		c.queue_free()
	for c in _right_list.get_children():
		_right_list.remove_child(c)
		c.queue_free()
	match current_tab:
		"dialect":
			_render_dialect_tab()
		"quests":
			_render_quests_tab()
		_:
			_render_memories_tab()


func _render_memories_tab() -> void:
	var collected := GameState.triggered_objects.size()
	var total := maxi(1, GameState.ALL_OBJECTS.size())
	_left_title.text = "归乡手账"
	_left_sub.text = "集齐三处地点的 10 段记忆\n回田六村触发结局"
	_left_ring.set_progress(collected, total, "记忆", Color(0.82, 0.62, 0.24, 1.0))

	var groups := [
		["tianliu_village", "田六村"],
		["qiaodong_market", "桥东市场"],
		["central_school", "中心小学 / 华毅学校"],
	]
	for g in groups:
		var sid: String = g[0]
		var gname: String = g[1]
		var g_got := 0
		var g_tot := 0
		for item in _object_catalog:
			if str(item.get("scene", "")) == sid:
				g_tot += 1
				if str(item.get("id", "")) in GameState.triggered_objects:
					g_got += 1
		_add_stat_row(_left_details, gname, "%d / %d" % [g_got, g_tot])

	_right_title.text = "老物件与记忆摘录"
	for g in groups:
		var sid: String = g[0]
		var sec := Label.new()
		sec.text = "▎ " + str(g[1])
		sec.add_theme_font_size_override("font_size", 15)
		sec.add_theme_color_override("font_color", Color(0.56, 0.36, 0.14, 1.0))
		_right_list.add_child(sec)
		for item in _object_catalog:
			if str(item.get("scene", "")) != sid:
				continue
			var oid := str(item.get("id", ""))
			var oname := str(item.get("name", oid))
			var got := oid in GameState.triggered_objects
			var excerpt := ""
			if got and NarrationSystem != null:
				excerpt = str(NarrationSystem.get_narration(str(item.get("narr", ""))).get("text", ""))
			var card := _make_entry_card(got)
			var vb := VBoxContainer.new()
			vb.add_theme_constant_override("separation", 3)
			card.add_child(vb)
			var tl := Label.new()
			tl.text = ("✦ " if got else "○ ") + oname
			tl.add_theme_font_size_override("font_size", 15)
			tl.add_theme_color_override("font_color", INK_DARK if got else INK_MUTED)
			vb.add_child(tl)
			var dl := Label.new()
			dl.text = excerpt if got else "尚未触碰这段记忆，回故乡走走看看。"
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dl.add_theme_font_size_override("font_size", 13)
			dl.add_theme_color_override("font_color", INK_MUTED)
			vb.add_child(dl)
			_right_list.add_child(card)


func _render_dialect_tab() -> void:
	var unlocked_v: Variant = GameState.get_module_value("qichun_dialect", "unlocked_ids", []) if GameState != null else []
	var unlocked: Array = unlocked_v if unlocked_v is Array else []
	var affinity := int(GameState.get_module_value("qichun_dialect", "affinity_bonus", 0)) if GameState != null else 0
	var total := maxi(1, _dialect_entries.size())

	_left_title.text = "蕲春方言本"
	_left_sub.text = "与镇民对话或参观博物馆\n自动收录地道乡音"
	_left_ring.set_progress(unlocked.size(), total, "已收录", Color(0.26, 0.58, 0.48, 1.0))
	_add_stat_row(_left_details, "乡音亲近度加成", "+%d" % affinity)
	_add_stat_row(_left_details, "快捷翻页", "按 F8 直达本页")

	_right_title.text = "张塝镇乡音词条（点击试听）"
	for e_v in _dialect_entries:
		if not (e_v is Dictionary):
			continue
		var e := e_v as Dictionary
		var tid := str(e.get("id", ""))
		var got := tid in unlocked
		var card := _make_entry_card(got)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		card.add_child(hb)
		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 2)
		hb.add_child(vb)

		var word_lbl := Label.new()
		if got:
			word_lbl.text = "%s  [%s]  · %s" % [str(e.get("word", "")), str(e.get("pinyin", "")), str(e.get("era", ""))]
		else:
			word_lbl.text = "？ 未收录词条  · %s" % str(e.get("era", ""))
		word_lbl.add_theme_font_size_override("font_size", 14)
		word_lbl.add_theme_color_override("font_color", INK_DARK if got else INK_MUTED)
		vb.add_child(word_lbl)

		var mean_lbl := Label.new()
		mean_lbl.text = ("%s  — 「%s」" % [str(e.get("meaning", "")), str(e.get("example", ""))]) if got else "多与桥东、河滩、村里的乡亲们聊聊就能听懂。"
		mean_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mean_lbl.add_theme_font_size_override("font_size", 12)
		mean_lbl.add_theme_color_override("font_color", INK_MUTED)
		vb.add_child(mean_lbl)

		var apath := str(e.get("audio_path", ""))
		if got and not apath.is_empty() and ResourceLoader.exists(apath):
			var play_btn := Button.new()
			play_btn.text = "🔊 听"
			play_btn.focus_mode = Control.FOCUS_NONE
			play_btn.custom_minimum_size = Vector2(62.0, 32.0)
			play_btn.add_theme_color_override("font_color", INK_DARK)
			play_btn.add_theme_stylebox_override("normal", UiTokens.make_stylebox(Color(0.84, 0.90, 0.86, 0.92), Color(0.26, 0.56, 0.46, 0.72), 6, 1, 6, 2))
			play_btn.pressed.connect(func() -> void: _play_dialect_audio(apath))
			hb.add_child(play_btn)
		_right_list.add_child(card)


func _render_quests_tab() -> void:
	var qids: Array[String] = QuestManager.get_all_quest_ids() if QuestManager != null else []
	var done_cnt := 0
	var active_cnt := 0
	var tracked_id := QuestManager.get_tracked_quest_id() if QuestManager != null else ""
	for qid in qids:
		var st := QuestManager.get_quest_status(qid)
		if st == "COMPLETED":
			done_cnt += 1
		elif st == "ACTIVE":
			active_cnt += 1

	_left_title.text = "小镇委托"
	_left_sub.text = "记录 2008 ↔ 2026 的\n跨年代人情与约定"
	_left_ring.set_progress(done_cnt, maxi(1, qids.size()), "已完成", Color(0.76, 0.36, 0.28, 1.0))
	_add_stat_row(_left_details, "进行中", "%d 条" % active_cnt)
	_add_stat_row(_left_details, "当前追踪", tracked_id if not tracked_id.is_empty() else "无")

	_right_title.text = "故事线与当前步骤"
	if qids.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "暂无登记的委托任务。"
		empty_lbl.add_theme_color_override("font_color", INK_MUTED)
		_right_list.add_child(empty_lbl)
		return

	var status_map := {
		"COMPLETED": "已完成",
		"ACTIVE": "进行中",
		"AVAILABLE": "可接取",
		"LOCKED": "未解锁",
	}
	for qid in qids:
		var qdef := QuestManager.get_quest_def(qid)
		var st := QuestManager.get_quest_status(qid)
		var card := _make_entry_card(st == "ACTIVE" or st == "COMPLETED")
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		card.add_child(vb)

		var head := HBoxContainer.new()
		vb.add_child(head)
		var tl := Label.new()
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.text = "%s   [%s]" % [str(qdef.get("title", qid)), str(status_map.get(st, st))]
		tl.add_theme_font_size_override("font_size", 15)
		tl.add_theme_color_override("font_color", INK_DARK)
		head.add_child(tl)

		if st == "ACTIVE" and qid != tracked_id:
			var tbtn := Button.new()
			tbtn.text = "追踪"
			tbtn.focus_mode = Control.FOCUS_NONE
			tbtn.add_theme_color_override("font_color", INK_DARK)
			tbtn.add_theme_stylebox_override("normal", UiTokens.make_stylebox(Color(0.92, 0.80, 0.62, 0.92), Color(0.76, 0.36, 0.28, 0.72), 6, 1, 8, 2))
			var qid_copy := qid
			tbtn.pressed.connect(func() -> void:
				QuestManager.set_tracked_quest(qid_copy)
				refresh()
			)
			head.add_child(tbtn)

		var desc := Label.new()
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 13)
		desc.add_theme_color_override("font_color", INK_MUTED)
		if st == "ACTIVE":
			var step := QuestManager.get_current_step(qid)
			desc.text = "当前步骤：" + str(step.get("summary", qdef.get("description", "")))
		elif st == "AVAILABLE":
			desc.text = str(qdef.get("available_hint", qdef.get("description", "")))
		else:
			desc.text = str(qdef.get("description", ""))
		vb.add_child(desc)
		_right_list.add_child(card)


func _play_dialect_audio(path: String) -> void:
	if _dialect_voice_player == null or not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStream
	if stream != null:
		_dialect_voice_player.stop()
		_dialect_voice_player.stream = stream
		_dialect_voice_player.play()


func _make_entry_card(highlighted: bool) -> PanelContainer:
	var pc := PanelContainer.new()
	var bg := Color(0.98, 0.96, 0.92, 0.96) if highlighted else PAGE_BG_ALT
	var border := Color(0.72, 0.58, 0.36, 0.65) if highlighted else RULE_LINE
	pc.add_theme_stylebox_override("panel", UiTokens.make_stylebox(bg, border, 8, 1, 12.0, 9.0))
	return pc


func _add_stat_row(parent: VBoxContainer, k: String, v: String) -> void:
	var hb := HBoxContainer.new()
	var kl := Label.new()
	kl.text = k
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kl.add_theme_font_size_override("font_size", 13)
	kl.add_theme_color_override("font_color", INK_MUTED)
	hb.add_child(kl)
	var vl := Label.new()
	vl.text = v
	vl.add_theme_font_size_override("font_size", 14)
	vl.add_theme_color_override("font_color", INK_DARK)
	hb.add_child(vl)
	parent.add_child(hb)


class _ProgressRing extends Control:
	var _cur: int = 0
	var _tot: int = 1
	var _label: String = ""
	var _accent: Color = Color(0.82, 0.62, 0.24, 1.0)

	func set_progress(cur: int, tot: int, lbl: String, col: Color) -> void:
		_cur = cur
		_tot = maxi(1, tot)
		_label = lbl
		_accent = col
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 10.0
		draw_circle(c, r - 6.0, Color(0.98, 0.96, 0.92, 0.85))
		draw_arc(c, r, 0.0, TAU, 64, Color(0.76, 0.69, 0.56, 0.42), 9.0, true)
		var pct := clampf(float(_cur) / float(_tot), 0.0, 1.0)
		if pct > 0.0:
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * pct, 64, _accent, 9.0, true)
		var f := ThemeDB.fallback_font
		if f != null:
			var num_txt := "%d/%d" % [_cur, _tot]
			draw_string(f, c + Vector2(-f.get_string_size(num_txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 24).x * 0.5, 4.0), num_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.18, 0.15, 0.12, 1.0))
			draw_string(f, c + Vector2(-f.get_string_size(_label, HORIZONTAL_ALIGNMENT_CENTER, -1, 12).x * 0.5, 24.0), _label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.42, 0.36, 0.29, 0.92))
