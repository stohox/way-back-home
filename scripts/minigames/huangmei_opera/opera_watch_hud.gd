## 黄梅戏沉浸观演 HUD（OperaWatchHud）
##
## 坐下看戏时：
##   - 3D 底层相机正对整座「张塝老戏台」（红柱、飞檐、灯笼、台上水袖演员），舞台本身干净无屏幕
##   - 画面中央悬浮内置 16:9 剧院视频框（零跳浏览器、零手填链接），直接播放本地内置 .ogv 黄梅戏视频
##   - 按 [V] 可一键隐藏/显示视频框，随时切换为纯粹看 3D 戏台演出
class_name OperaWatchHud
extends CanvasLayer

const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

signal repertoire_requested(rep_id: String)
signal applause_requested()
signal video_toggle_requested()
signal play_pause_requested()
signal exit_requested()

var is_video_overlay_visible: bool = true
var is_playing_video: bool = false
var is_paused: bool = false

var _root: Control = null
var _title_label: Label = null
var _era_note_label: Label = null
var _singer_label: Label = null
var _lyric_label: Label = null
var _progress_bar: ProgressBar = null
var _status_label: Label = null
var _rep_buttons_box: HBoxContainer = null
var _video_frame: PanelContainer = null
var _video_player: VideoStreamPlayer = null
var _video_placeholder: Label = null
var _btn_play_pause: Button = null
var _btn_toggle_vid: Button = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _repertoire_ids: Array[String] = []
var _serif_font: Font = null


func _ready() -> void:
	layer = 16
	if ResourceLoader.exists(SERIF_FONT_PATH):
		_serif_font = load(SERIF_FONT_PATH) as Font
	_build_ui()
	set_watch_visible(false)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_root)

	# 顶部居左：精简剧目选择栏（避开系统左上角地名 HUD）
	var top_panel := PanelContainer.new()
	top_panel.offset_left = 24.0
	top_panel.offset_top = 64.0
	top_panel.offset_right = 640.0
	top_panel.offset_bottom = 192.0
	_root.add_child(top_panel)

	var tm := MarginContainer.new()
	tm.add_theme_constant_override("margin_left", 16)
	tm.add_theme_constant_override("margin_right", 16)
	tm.add_theme_constant_override("margin_top", 10)
	tm.add_theme_constant_override("margin_bottom", 10)
	top_panel.add_child(tm)

	var tvbox := VBoxContainer.new()
	tvbox.add_theme_constant_override("separation", 6)
	tm.add_child(tvbox)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 21)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48, 1.0))
	if _serif_font != null:
		_title_label.add_theme_font_override("font", _serif_font)
	tvbox.add_child(_title_label)

	_era_note_label = Label.new()
	_era_note_label.add_theme_font_size_override("font_size", 13)
	_era_note_label.add_theme_color_override("font_color", Color(0.90, 0.87, 0.80, 0.88))
	tvbox.add_child(_era_note_label)

	_rep_buttons_box = HBoxContainer.new()
	_rep_buttons_box.add_theme_constant_override("separation", 8)
	tvbox.add_child(_rep_buttons_box)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.76, 0.78, 0.74, 0.82))
	tvbox.add_child(_status_label)

	# 中央悬浮：内置 16:9 黄梅戏播放窗（下方与四周透出真实 3D 戏台背景）
	_video_frame = PanelContainer.new()
	_video_frame.name = "BuiltInOperaVideoFrame"
	_video_frame.anchor_left = 0.5
	_video_frame.anchor_right = 0.5
	_video_frame.anchor_top = 0.5
	_video_frame.anchor_bottom = 0.5
	_video_frame.offset_left = -384.0
	_video_frame.offset_right = 384.0
	_video_frame.offset_top = -222.0
	_video_frame.offset_bottom = 210.0
	_root.add_child(_video_frame)

	var vm := MarginContainer.new()
	vm.add_theme_constant_override("margin_left", 6)
	vm.add_theme_constant_override("margin_right", 6)
	vm.add_theme_constant_override("margin_top", 6)
	vm.add_theme_constant_override("margin_bottom", 6)
	_video_frame.add_child(vm)

	var video_holder := Control.new()
	video_holder.custom_minimum_size = Vector2(756, 420)
	vm.add_child(video_holder)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.03, 0.03, 0.92)
	video_holder.add_child(bg)

	_video_player = VideoStreamPlayer.new()
	_video_player.name = "BuiltInVideoPlayer"
	_video_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_player.expand = true
	_video_player.loop = true
	_video_player.volume_db = -80.0 # 由 OperaStageAudio3D 统一输出完整立体声，绝无重音
	_video_player.visible = false
	video_holder.add_child(_video_player)

	_video_placeholder = Label.new()
	_video_placeholder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_video_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_video_placeholder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_video_placeholder.add_theme_font_size_override("font_size", 20)
	_video_placeholder.add_theme_color_override("font_color", Color(0.96, 0.88, 0.68, 0.94))
	if _serif_font != null:
		_video_placeholder.add_theme_font_override("font", _serif_font)
	video_holder.add_child(_video_placeholder)

	# 底部中央：同步唱词字幕与观演控制栏（预留充足高度避免底部按钮裁切）
	var sub_panel := PanelContainer.new()
	sub_panel.anchor_left = 0.5
	sub_panel.anchor_right = 0.5
	sub_panel.anchor_top = 1.0
	sub_panel.anchor_bottom = 1.0
	sub_panel.offset_left = -460.0
	sub_panel.offset_right = 460.0
	sub_panel.offset_top = -168.0
	sub_panel.offset_bottom = -18.0
	sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(sub_panel)

	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 20)
	sm.add_theme_constant_override("margin_right", 20)
	sm.add_theme_constant_override("margin_top", 8)
	sm.add_theme_constant_override("margin_bottom", 8)
	sub_panel.add_child(sm)

	var svbox := VBoxContainer.new()
	svbox.add_theme_constant_override("separation", 4)
	sm.add_child(svbox)

	_singer_label = Label.new()
	_singer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_singer_label.add_theme_font_size_override("font_size", 14)
	_singer_label.add_theme_color_override("font_color", Color(1.0, 0.76, 0.36, 0.96))
	svbox.add_child(_singer_label)

	_lyric_label = Label.new()
	_lyric_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lyric_label.add_theme_font_size_override("font_size", 24)
	_lyric_label.add_theme_color_override("font_color", Color(0.99, 0.96, 0.88, 1.0))
	if _serif_font != null:
		_lyric_label.add_theme_font_override("font", _serif_font)
	svbox.add_child(_lyric_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.max_value = 100.0
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(0, 4)
	svbox.add_child(_progress_bar)

	var hint_row := HBoxContainer.new()
	hint_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hint_row.add_theme_constant_override("separation", 14)
	svbox.add_child(hint_row)

	var btn_cheer := Button.new()
	btn_cheer.text = "👏 叫好 [Space]"
	btn_cheer.pressed.connect(func() -> void: applause_requested.emit())
	hint_row.add_child(btn_cheer)

	_btn_play_pause = Button.new()
	_btn_play_pause.text = "⏸ 暂停 [P]"
	_btn_play_pause.pressed.connect(func() -> void: play_pause_requested.emit())
	hint_row.add_child(_btn_play_pause)

	_btn_toggle_vid = Button.new()
	_btn_toggle_vid.text = "🎭 只看戏台 [V]"
	_btn_toggle_vid.pressed.connect(func() -> void: video_toggle_requested.emit())
	hint_row.add_child(_btn_toggle_vid)

	var btn_exit := Button.new()
	btn_exit.text = "起身离开 [E / Esc]"
	btn_exit.pressed.connect(func() -> void: exit_requested.emit())
	hint_row.add_child(btn_exit)

	# 中上部：叫好喝彩气泡
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -220.0
	_toast_panel.offset_right = 220.0
	_toast_panel.offset_top = 158.0
	_toast_panel.offset_bottom = 204.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_root.add_child(_toast_panel)

	var to_m := MarginContainer.new()
	to_m.add_theme_constant_override("margin_left", 14)
	to_m.add_theme_constant_override("margin_right", 14)
	to_m.add_theme_constant_override("margin_top", 6)
	to_m.add_theme_constant_override("margin_bottom", 6)
	_toast_panel.add_child(to_m)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 17)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44, 1.0))
	to_m.add_child(_toast_label)


func populate_repertoires(repertoires: Array) -> void:
	_repertoire_ids.clear()
	if _rep_buttons_box == null:
		return
	for ch in _rep_buttons_box.get_children():
		ch.queue_free()
	for i in range(repertoires.size()):
		if not (repertoires[i] is Dictionary):
			continue
		var rd := repertoires[i] as Dictionary
		var rid := str(rd.get("id", ""))
		_repertoire_ids.append(rid)
		var btn := Button.new()
		btn.text = "[%d] %s" % [i + 1, str(rd.get("title", rid))]
		btn.pressed.connect(func() -> void: repertoire_requested.emit(rid))
		_rep_buttons_box.add_child(btn)


func load_video_for_repertoire(rep_def: Dictionary, auto_play: bool) -> bool:
	is_playing_video = false
	is_paused = false
	if _video_player == null:
		return false
	_video_player.stop()
	_video_player.stream = null

	var title := str(rep_def.get("title", "黄梅戏"))
	var vcands: Array = rep_def.get("video_candidates", [])
	for raw in vcands:
		var vp := str(raw)
		if not vp.is_empty() and (ResourceLoader.exists(vp) or FileAccess.file_exists(vp)):
			var vstream := ResourceLoader.load(vp) as VideoStream
			if vstream != null:
				_video_player.stream = vstream
				_video_player.visible = true
				is_playing_video = true
				if auto_play:
					_video_player.play()
				if _video_placeholder != null:
					_video_placeholder.visible = false
				_sync_pause_btn()
				_sync_video_frame_visibility()
				return true

	_video_player.visible = false
	if _video_placeholder != null:
		_video_placeholder.text = "《%s》\n内置实录伴奏播放中\n（本地视频文件就绪后自动呈现画面）" % title.trim_prefix("《").trim_suffix("》")
		_video_placeholder.visible = true
	_sync_pause_btn()
	_sync_video_frame_visibility()
	return false


func set_video_paused(paused: bool) -> void:
	is_paused = paused
	if _video_player != null:
		_video_player.paused = paused
	_sync_pause_btn()


func set_video_overlay_visible(show_overlay: bool) -> void:
	is_video_overlay_visible = show_overlay
	_sync_video_frame_visibility()


func _sync_video_frame_visibility() -> void:
	if _video_frame != null:
		_video_frame.visible = is_video_overlay_visible and (_root != null and _root.visible)
	if _btn_toggle_vid != null:
		_btn_toggle_vid.text = "🎭 只看戏台 [V]" if is_video_overlay_visible else "🎬 显示视频 [V]"


func _sync_pause_btn() -> void:
	if _btn_play_pause != null:
		_btn_play_pause.text = "▶ 继续 [P]" if is_paused else "⏸ 暂停 [P]"


func restart_video_from_start() -> void:
	if _video_player != null and is_playing_video:
		_video_player.stop()
		_video_player.stream_position = 0.0
		_video_player.paused = false
		_video_player.play()
		is_paused = false
		_sync_pause_btn()


func set_watch_visible(on: bool) -> void:
	if _root != null:
		_root.visible = on
	if _video_player != null:
		if on and is_playing_video:
			_video_player.stop()
			_video_player.stream_position = 0.0
			_video_player.paused = false
			_video_player.play()
		elif not on:
			_video_player.stop()
	_sync_video_frame_visibility()


func update_header(title: String, excerpt: String, era_note: String, status_hint: String) -> void:
	if _title_label != null:
		_title_label.text = "%s · %s" % [title, excerpt]
	if _era_note_label != null:
		_era_note_label.text = era_note
	if _status_label != null:
		_status_label.text = status_hint


func update_lyric(role_label: String, lyric_text: String, progress_0_100: float) -> void:
	if _singer_label != null:
		_singer_label.text = "【%s】" % role_label if not role_label.is_empty() else ""
	if _lyric_label != null:
		_lyric_label.text = lyric_text
	if _progress_bar != null:
		_progress_bar.value = clampf(progress_0_100, 0.0, 100.0)


func show_toast(text: String, duration: float = 2.4) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_timer = duration


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
