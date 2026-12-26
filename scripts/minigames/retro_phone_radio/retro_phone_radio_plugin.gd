## 车载电台 + 双年代随身手机插件（RetroPhoneRadioPlugin）
##
## 非 Autoload；通过 FeatureFlags.is_enabled("retro_phone_radio") 挂载到 TownWorld：
##   - 驾驶任意载具时按 Q 键一键切换车载电台（复用 AudioBus 现有 4 首真实音乐曲库）
##   - 按 U 键呼出双年代随身手机（2008 诺基亚/小灵通蓝屏风 ↔ 2026 现代暗金智能机风），
##     集中展示短信/群聊、钱包余额、老屋陈列馆进度、蕲春方言进度与当前电台频道
class_name RetroPhoneRadioPlugin
extends CanvasLayer

const CONFIG_PATH := "res://data/retro_phone_radio.json"

signal radio_changed(station_id: String, station_name: String)

var _stations: Array = []
var _msgs_08: Array = []
var _msgs_26: Array = []
var _station_idx: int = 1
var _is_open: bool = false

var _panel: PanelContainer = null
var _title_lbl: Label = null
var _body_lbl: Label = null


func _ready() -> void:
	layer = 19
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_config(CONFIG_PATH)
	_build_ui()


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	var d := j.data as Dictionary
	_stations = d.get("stations", [])
	_msgs_08 = d.get("messages_2008", [])
	_msgs_26 = d.get("messages_2026", [])
	return not _stations.is_empty()


func get_current_station() -> Dictionary:
	if _stations.is_empty():
		return {}
	return (_stations[_station_idx % _stations.size()] as Dictionary).duplicate(true)


func cycle_radio() -> Dictionary:
	if _stations.is_empty():
		return {}
	_station_idx = (_station_idx + 1) % _stations.size()
	var st := get_current_station()
	var slot := str(st.get("bgm_slot", ""))
	if AudioBus != null:
		if slot.is_empty():
			AudioBus.fade_out_music(0.5)
		else:
			AudioBus.ensure_bgm_slot(slot)
	radio_changed.emit(str(st.get("id", "")), str(st.get("name", "")))
	if is_inside_tree():
		var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene != null else null
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "📻 车载电台：%s" % str(st.get("name", "")), 2.4)
	_refresh_phone()
	return st


func toggle_phone() -> void:
	_is_open = not _is_open
	if _panel != null:
		_panel.visible = _is_open
	if _is_open:
		_refresh_phone()
		if not OS.has_feature("android"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not OS.has_feature("android") and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_phone_open() -> bool:
	return _is_open


func _is_driving() -> bool:
	if not is_inside_tree():
		return false
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v != null and bool(v.get("is_occupied")):
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.physical_keycode == KEY_U:
			toggle_phone()
			get_viewport().set_input_as_handled()
		elif ke.physical_keycode == KEY_Q and _is_driving():
			cycle_radio()
			get_viewport().set_input_as_handled()
		elif ke.physical_keycode == KEY_ESCAPE and _is_open:
			toggle_phone()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "RetroPhonePanel"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -310.0
	_panel.offset_right = -24.0
	_panel.offset_top = -470.0
	_panel.offset_bottom = -84.0
	_panel.visible = false
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_panel.add_child(vb)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 18)
	vb.add_child(_title_lbl)

	_body_lbl = Label.new()
	_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.add_theme_font_size_override("font_size", 14)
	vb.add_child(_body_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vb.add_child(btn_row)

	var radio_btn := Button.new()
	radio_btn.text = "切电台 [Q]"
	radio_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	radio_btn.pressed.connect(cycle_radio)
	btn_row.add_child(radio_btn)

	var close_btn := Button.new()
	close_btn.text = "收起 [U]"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.pressed.connect(toggle_phone)
	btn_row.add_child(close_btn)


func _refresh_phone() -> void:
	if _panel == null or _title_lbl == null or _body_lbl == null:
		return
	var era := EraController.current_era if EraController != null else "2008"
	var is_08 := (era == "2008")

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.24, 0.16, 0.94) if is_08 else Color(0.07, 0.08, 0.12, 0.94)
	sb.border_color = Color(0.62, 0.86, 0.56, 0.85) if is_08 else Color(0.90, 0.76, 0.42, 0.82)
	sb.set_border_width_all(3 if is_08 else 2)
	sb.set_corner_radius_all(12 if is_08 else 20)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	_panel.add_theme_stylebox_override("panel", sb)

	_title_lbl.text = "📟 小灵通 / 诺基亚 (2008)" if is_08 else "📱 归乡智能手机 (2026)"
	_title_lbl.add_theme_color_override("font_color", Color(0.76, 0.98, 0.70) if is_08 else Color(1.0, 0.90, 0.62))

	var scene := get_tree().current_scene if is_inside_tree() else null
	var wallet_txt := "—"
	var museum_txt := "—"
	var dialect_txt := "—"
	if scene != null:
		var wp := scene.find_child("WalletPlugin", true, false)
		if wp != null and wp.has_method("get_formatted_balance"):
			wallet_txt = str(wp.call("get_formatted_balance", era))
		var mp := scene.find_child("OldHouseMuseumPlugin", true, false)
		if mp != null and mp.has_method("get_placed_count"):
			museum_txt = "%d / %d" % [int(mp.call("get_placed_count")), int(mp.call("get_total_count"))]
		var dp := scene.find_child("QichunDialectPlugin", true, false)
		if dp != null and dp.has_method("get_unlocked_count"):
			dialect_txt = "%d / %d" % [int(dp.call("get_unlocked_count")), int(dp.call("get_total_count"))]

	var st := get_current_station()
	var msgs: Array = _msgs_08 if is_08 else _msgs_26
	var lines := [
		"💰 余额：%s" % wallet_txt,
		"🏺 陈列馆：%s" % museum_txt,
		"📖 方言本：%s（按 F8）" % dialect_txt,
		"📻 电台：%s" % str(st.get("name", "关闭")),
		"",
		"—— 最新消息 ——",
	]
	for m in msgs:
		lines.append("• " + str(m))
	_body_lbl.text = "\n".join(lines)
	_body_lbl.add_theme_color_override("font_color", Color(0.84, 0.98, 0.80) if is_08 else Color(0.94, 0.92, 0.88))
