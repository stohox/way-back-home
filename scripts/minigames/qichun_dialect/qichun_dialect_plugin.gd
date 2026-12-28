## 蕲春地方文化 · 方言记录本插件（QichunDialectPlugin）
##
## 非 Autoload；通过 FeatureFlags.is_enabled("qichun_dialect") 挂载到 TownWorld：
##   - 内置 16 条地道黄冈/蕲春方言词条（拼音 + 释义 + 年代 + 乡土例句）
##   - 自动监听 DialogueManager.dialogue_started 与镇民交互/地标探索，自动收录新词条
##   - 按 F8 键开关「蕲春方言本」精简卡片面板，进度独立存至 GameState.modules["qichun_dialect"]
class_name QichunDialectPlugin
extends CanvasLayer

const CONFIG_PATH := "res://data/qichun_dialect.json"
const MODULE_KEY := "qichun_dialect"

signal term_unlocked(term_id: String, word: String, unlocked_count: int, total_count: int)

var _entries: Array = []
var _unlocked_ids: Array[String] = []
var _affinity_bonus: int = 0
var _panel: PanelContainer = null
var _list_box: VBoxContainer = null
var _header_lbl: Label = null
var _voice_player: AudioStreamPlayer = null
var _is_open: bool = false


func _ready() -> void:
	layer = 19
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_config(CONFIG_PATH)
	_load_progress()
	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "DialectVoicePlayer"
	_voice_player.bus = "Narration" if AudioServer.get_bus_index("Narration") != -1 else "Master"
	_voice_player.volume_db = 0.0
	add_child(_voice_player)
	_build_ui()
	if DialogueManager != null and not DialogueManager.dialogue_started.is_connected(_on_dialogue_started):
		DialogueManager.dialogue_started.connect(_on_dialogue_started)


func load_config(path: String = CONFIG_PATH) -> bool:
	_entries.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	_entries = (j.data as Dictionary).get("entries", [])
	return not _entries.is_empty()


func _load_progress() -> void:
	_unlocked_ids.clear()
	if GameState == null or not GameState.has_method("get_module_value"):
		return
	var saved: Variant = GameState.get_module_value(MODULE_KEY, "unlocked_ids", [])
	if saved is Array:
		for v in saved:
			var s := str(v)
			if not s.is_empty() and s not in _unlocked_ids:
				_unlocked_ids.append(s)
	_affinity_bonus = int(GameState.get_module_value(MODULE_KEY, "affinity_bonus", 0))


func _save_progress() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "unlocked_ids", _unlocked_ids.duplicate(), true)
	GameState.patch_module(MODULE_KEY, "affinity_bonus", _affinity_bonus, true)


func get_total_count() -> int:
	return _entries.size()


func get_unlocked_count() -> int:
	return _unlocked_ids.size()


func get_affinity_bonus() -> int:
	return _affinity_bonus


func is_unlocked(term_id: String) -> bool:
	return term_id in _unlocked_ids


func unlock_term(term_id: String) -> bool:
	if is_unlocked(term_id):
		return false
	var entry := _find_entry(term_id)
	if entry.is_empty():
		return false
	_unlocked_ids.append(term_id)
	_affinity_bonus += 5
	_save_progress()
	_refresh_list()
	term_unlocked.emit(term_id, str(entry.get("word", term_id)), _unlocked_ids.size(), _entries.size())

	if is_inside_tree():
		var scene := get_tree().current_scene
		var hud := scene.get_node_or_null("HUD") if scene != null else null
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "收录蕲春方言：「%s」（%s）· 按 F8 打开方言本" % [str(entry.get("word", "")), str(entry.get("meaning", ""))], 3.4)
	return true


func unlock_next_uncollected() -> String:
	for entry in _entries:
		if entry is Dictionary:
			var tid := str((entry as Dictionary).get("id", ""))
			if not tid.is_empty() and not is_unlocked(tid):
				unlock_term(tid)
				return tid
	return ""


func _find_entry(term_id: String) -> Dictionary:
	for entry in _entries:
		if entry is Dictionary and str((entry as Dictionary).get("id", "")) == term_id:
			return entry as Dictionary
	return {}


func play_term_audio(term_id: String) -> bool:
	var entry := _find_entry(term_id)
	if entry.is_empty():
		return false
	return play_audio_path(str(entry.get("audio_path", "")))


func play_audio_path(audio_path: String) -> bool:
	if audio_path.is_empty() or _voice_player == null:
		return false
	if not ResourceLoader.exists(audio_path):
		return false
	var stream := load(audio_path) as AudioStream
	if stream == null:
		return false
	_voice_player.stop()
	_voice_player.stream = stream
	_voice_player.play()
	return true


func is_voice_playing() -> bool:
	return _voice_player != null and _voice_player.playing


func _on_dialogue_started(npc_id: String, _dlg_id: String) -> void:
	match npc_id:
		"alimu", "bbq_uncle":
			unlock_term("de_wei")
			unlock_term("mo_huang")
		"xiaoyu":
			unlock_term("xi_ya_zi")
		"zhou_elder":
			unlock_term("shui_jiao_tou")
		"coach_zhang":
			unlock_term("xu_huo")
		_:
			unlock_next_uncollected()


func toggle_notebook() -> void:
	# 若主场景挂载了统一实体宣纸手账本（HUD.open_journal_tab），优先直达「方言」索引页签
	if is_inside_tree():
		var cur := get_tree().current_scene
		var hud := cur.get_node_or_null("HUD") if cur != null else null
		if hud != null and hud.has_method("open_journal_tab") and hud.has_method("is_journal_open"):
			var j_open := bool(hud.call("is_journal_open"))
			var cur_tab := str(hud.call("get_journal_active_tab")) if hud.has_method("get_journal_active_tab") else ""
			if j_open and cur_tab == "dialect":
				hud.call("close_journal")
				_is_open = false
			else:
				hud.call("open_journal_tab", "dialect")
				_is_open = true
			return
	_is_open = not _is_open
	if _panel != null:
		_panel.visible = _is_open
	if _is_open:
		_refresh_list()
		if not OS.has_feature("android"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not OS.has_feature("android") and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _is_open


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.physical_keycode == KEY_F8:
			toggle_notebook()
			get_viewport().set_input_as_handled()
		elif ke.physical_keycode == KEY_ESCAPE and _is_open:
			toggle_notebook()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "QichunDialectPanel"
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -310.0
	_panel.offset_right = 310.0
	_panel.offset_top = -240.0
	_panel.offset_bottom = 240.0
	_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.94)
	sb.border_color = Color(0.88, 0.72, 0.36, 0.78)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 14.0
	sb.content_margin_bottom = 14.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_panel.add_child(vb)

	var top := HBoxContainer.new()
	vb.add_child(top)
	_header_lbl = Label.new()
	_header_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_lbl.add_theme_font_size_override("font_size", 20)
	_header_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56, 1.0))
	top.add_child(_header_lbl)

	var close_btn := Button.new()
	close_btn.text = "关闭 [F8]"
	close_btn.pressed.connect(toggle_notebook)
	top.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_list_box)

	_refresh_list()


func _refresh_list() -> void:
	if _header_lbl != null:
		_header_lbl.text = "📖 蕲春方言本（已收录 %d / %d · 亲近度 +%d）" % [_unlocked_ids.size(), _entries.size(), _affinity_bonus]
	if _list_box == null:
		return
	for c in _list_box.get_children():
		c.queue_free()
	for entry in _entries:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var tid := str(d.get("id", ""))
		var got := is_unlocked(tid)
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 8)
		var card := Label.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if got:
			var spk := str(d.get("speaker", "蕲春乡音"))
			card.text = "【%s】(%s) — %s\n  原声：“%s”  [%s · %s]" % [str(d.get("word", "")), str(d.get("pinyin", "")), str(d.get("meaning", "")), str(d.get("example", "")), spk, str(d.get("era", ""))]
			card.add_theme_color_override("font_color", Color(0.95, 0.92, 0.84, 1.0))
		else:
			card.text = "【？？？】 — 尚未收录（在镇上聊天或到博物馆东展厅按 E 收录）"
			card.add_theme_color_override("font_color", Color(0.55, 0.56, 0.58, 0.80))
		card.add_theme_font_size_override("font_size", 14)
		row.add_child(card)
		var apath := str(d.get("audio_path", ""))
		if got and not apath.is_empty():
			var play_btn := Button.new()
			play_btn.text = "🔊 听乡音"
			play_btn.custom_minimum_size = Vector2(86, 30)
			play_btn.pressed.connect(play_term_audio.bind(tid))
			row.add_child(play_btn)
		_list_box.add_child(row)
