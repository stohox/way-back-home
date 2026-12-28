## 归乡加载页覆盖层（LoadingScreen）
##
## 挂载于 SceneManager 下（零新增 Autoload），在异步场景加载与切换期间常驻顶层：
##   - 暖色双年代底图 + 暗金胶片压暗 + 宋体标题与目的地提示
##   - 动态旋转菱形徽标 + 平滑进度条 + 精确百分比 + 阶段文案 + 轮播乡土提示
##   - 兼容桌面与移动端安全区，加载完成平滑淡出
class_name LoadingScreen
extends CanvasLayer

const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"
const BG_2008_PATH := "res://assets/ui/menu_bg_2008.png"
const BG_2026_PATH := "res://assets/ui/menu_bg_2026.png"

const TIPS: Array[String] = [
	"按 Alt 键可唤出鼠标，点击左上角小地图即可打开全镇舆图。",
	"沿着东升驾校西侧的盘山公路，可驱车登上西山顶「懷林庵」。",
	"按 F3 或点击年代按钮，可在 2008 年夏日与 2026 年此刻间穿梭。",
	"傍晚七点后，古戏台与老街路灯会逐一亮起，黄梅戏准时开锣。",
	"按 H 键或点击血条旁补给按钮，可为当前角色恢复生命值。",
	"按 Tab 打开乡土手账，查看记忆、方言本与任务线索。",
]

var _root: Control = null
var _bg_rect: TextureRect = null
var _title_label: Label = null
var _dest_label: Label = null
var _tip_label: Label = null
var _status_label: Label = null
var _percent_label: Label = null
var _spinner_label: Label = null
var _bar_fill: ColorRect = null
var _bar_track: Control = null
var _bar_glow: ColorRect = null
var _fade_tween: Tween = null

var _target_progress: float = 0.0
var _display_progress: float = 0.0
var _status_text: String = "正在准备归乡之旅…"
var _is_showing: bool = false
var _anim_time: float = 0.0
var _tip_timer: float = 0.0
var _tip_index: int = 0
var _current_era: String = ""


func _ready() -> void:
	layer = 120
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "LoadingRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.modulate.a = 0.0
	add_child(_root)

	# 底图（随年代切换，带轻微呼吸缩放）
	_bg_rect = TextureRect.new()
	_bg_rect.name = "BackdropImage"
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_rect.pivot_offset = Vector2(960.0, 540.0)
	_root.add_child(_bg_rect)

	# 暖色深墨压暗层（保证文字高对比度且保留乡愁底图轮廓）
	var scrim := ColorRect.new()
	scrim.name = "WarmInkScrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.05, 0.045, 0.06, 0.72)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(scrim)

	# 底部渐变暗带，托起进度条
	var bottom_band := ColorRect.new()
	bottom_band.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_band.offset_top = -220.0
	bottom_band.offset_bottom = 0.0
	bottom_band.color = Color(0.03, 0.03, 0.04, 0.56)
	bottom_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bottom_band)

	var serif: Font = load(SERIF_FONT_PATH) as Font if ResourceLoader.exists(SERIF_FONT_PATH) else null

	# 中央品牌与目的地信息
	var center_vbox := VBoxContainer.new()
	center_vbox.name = "CenterBrand"
	center_vbox.set_anchors_preset(Control.PRESET_CENTER)
	center_vbox.offset_left = -460.0
	center_vbox.offset_right = 460.0
	center_vbox.offset_top = -150.0
	center_vbox.offset_bottom = 70.0
	center_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	center_vbox.add_theme_constant_override("separation", 18)
	center_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center_vbox)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = "归 乡"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(84))
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.88, 0.98))
	_title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	_title_label.add_theme_constant_override("shadow_offset_x", 2)
	_title_label.add_theme_constant_override("shadow_offset_y", 4)
	if serif != null:
		_title_label.add_theme_font_override("font", serif)
	center_vbox.add_child(_title_label)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(180.0, 2.0)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.color = Color(0.95, 0.79, 0.44, 0.72)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_vbox.add_child(rule)

	_dest_label = Label.new()
	_dest_label.name = "DestinationLabel"
	_dest_label.text = "正在前往 · 张塝镇"
	_dest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dest_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(26))
	_dest_label.add_theme_color_override("font_color", Color(0.97, 0.85, 0.56, 0.96))
	_dest_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.82))
	_dest_label.add_theme_constant_override("shadow_offset_x", 1)
	_dest_label.add_theme_constant_override("shadow_offset_y", 2)
	if serif != null:
		_dest_label.add_theme_font_override("font", serif)
	center_vbox.add_child(_dest_label)

	_tip_label = Label.new()
	_tip_label.name = "TipLabel"
	_tip_label.text = TIPS[0]
	_tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(18))
	_tip_label.add_theme_color_override("font_color", Color(0.88, 0.86, 0.80, 0.82))
	center_vbox.add_child(_tip_label)

	# 底部进度条区域
	var safe := PlatformProfile.get_safe_insets()
	var pad_x := maxf(84.0, maxf(float(safe.get("left", 0.0)), float(safe.get("right", 0.0))) + 48.0)
	var pad_b := maxf(54.0, float(safe.get("bottom", 0.0)) + 34.0)

	var bar_box := VBoxContainer.new()
	bar_box.name = "ProgressBox"
	bar_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar_box.offset_left = pad_x
	bar_box.offset_right = -pad_x
	bar_box.offset_top = -pad_b - 78.0
	bar_box.offset_bottom = -pad_b
	bar_box.add_theme_constant_override("separation", 12)
	bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bar_box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_box.add_child(row)

	_spinner_label = Label.new()
	_spinner_label.text = "◆"
	_spinner_label.custom_minimum_size = Vector2(22.0, 22.0)
	_spinner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spinner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_spinner_label.pivot_offset = Vector2(11.0, 11.0)
	_spinner_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(18))
	_spinner_label.add_theme_color_override("font_color", Color(0.96, 0.80, 0.42, 0.96))
	row.add_child(_spinner_label)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = _status_text
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(19))
	_status_label.add_theme_color_override("font_color", Color(0.96, 0.94, 0.88, 0.95))
	row.add_child(_status_label)

	_percent_label = Label.new()
	_percent_label.name = "PercentLabel"
	_percent_label.text = "0%"
	_percent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_percent_label.custom_minimum_size = Vector2(86.0, 0.0)
	_percent_label.add_theme_font_size_override("font_size", PlatformProfile.scaled_font(22))
	_percent_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.48, 0.98))
	if serif != null:
		_percent_label.add_theme_font_override("font", serif)
	row.add_child(_percent_label)

	# 精细 8px 进度槽 + 暖金填充条 + 尾部亮点
	_bar_track = Panel.new()
	_bar_track.name = "ProgressBarTrack"
	_bar_track.custom_minimum_size = Vector2(0.0, 8.0)
	_bar_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_track.clip_contents = true
	var track_sb := StyleBoxFlat.new()
	track_sb.bg_color = Color(1.0, 0.98, 0.92, 0.16)
	track_sb.set_corner_radius_all(4)
	_bar_track.add_theme_stylebox_override("panel", track_sb)
	_bar_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_box.add_child(_bar_track)

	_bar_fill = ColorRect.new()
	_bar_fill.name = "ProgressBarFill"
	_bar_fill.color = Color(0.95, 0.78, 0.40, 0.96)
	_bar_fill.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_bar_fill.anchor_right = 0.0
	_bar_fill.offset_left = 0.0
	_bar_fill.offset_right = 0.0
	_bar_fill.offset_top = 0.0
	_bar_fill.offset_bottom = 0.0
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_track.add_child(_bar_fill)

	_bar_glow = ColorRect.new()
	_bar_glow.name = "ProgressBarTip"
	_bar_glow.color = Color(1.0, 0.96, 0.82, 0.92)
	_bar_glow.custom_minimum_size = Vector2(22.0, 8.0)
	_bar_glow.offset_left = -22.0
	_bar_glow.offset_right = 0.0
	_bar_glow.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_bar_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_fill.add_child(_bar_glow)


func _apply_backdrop_for_era(era: String) -> void:
	if _bg_rect == null or era == _current_era:
		return
	_current_era = era
	var path := BG_2026_PATH if era == "2026" else BG_2008_PATH
	if ResourceLoader.exists(path):
		_bg_rect.texture = load(path) as Texture2D


func show_loading(dest_title: String, era: String = "2008", status_text: String = "正在准备归乡之旅…") -> void:
	if _root == null:
		_build_ui()
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()

	_is_showing = true
	_target_progress = 0.02
	_display_progress = 0.02
	_anim_time = 0.0
	_tip_timer = 0.0
	_tip_index = randi() % TIPS.size()
	_status_text = status_text

	_apply_backdrop_for_era(era)
	if _dest_label != null:
		_dest_label.text = dest_title
	if _tip_label != null:
		_tip_label.text = TIPS[_tip_index]
	if _status_label != null:
		_status_label.text = status_text
	_update_bar_visual(0.02)

	visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.modulate.a = 0.0
	_fade_tween = create_tween()
	_fade_tween.tween_property(_root, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE)


func set_progress(ratio: float, status_text: String = "", instant: bool = false) -> void:
	_target_progress = clampf(ratio, 0.0, 1.0)
	if not status_text.is_empty():
		_status_text = status_text
		if _status_label != null:
			_status_label.text = status_text
	if instant or _target_progress < _display_progress:
		_display_progress = _target_progress
		_update_bar_visual(_display_progress)


func fade_out_and_hide(duration: float = 0.36) -> void:
	if not _is_showing or _root == null:
		return
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_is_showing = false
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_tween = create_tween()
	_fade_tween.tween_property(_root, "modulate:a", 0.0, maxf(0.05, duration)).set_trans(Tween.TRANS_SINE)
	await _fade_tween.finished
	if not _is_showing:
		visible = false


func _update_bar_visual(val: float) -> void:
	var clamped := clampf(val, 0.0, 1.0)
	if _bar_fill != null:
		_bar_fill.anchor_right = clamped
	if _bar_glow != null:
		_bar_glow.visible = clamped > 0.01 and clamped < 0.999
	if _percent_label != null:
		_percent_label.text = "%d%%" % int(roundf(clamped * 100.0))


func _process(delta: float) -> void:
	if not visible:
		return
	_anim_time += delta
	# 进度平滑逼近目标值（100% 时加快收口）
	if absf(_target_progress - _display_progress) > 0.0005:
		var spd := 9.0 if _target_progress >= 0.99 else 5.0
		_display_progress = lerpf(_display_progress, _target_progress, minf(1.0, delta * spd))
		if absf(_target_progress - _display_progress) < 0.003:
			_display_progress = _target_progress
		_update_bar_visual(_display_progress)

	# 呼吸动效（确认画面持续活跃未卡死）
	if _spinner_label != null:
		_spinner_label.rotation = _anim_time * 2.2
	if _bg_rect != null:
		var vp_sz := _root.size if _root != null else Vector2(1920.0, 1080.0)
		_bg_rect.pivot_offset = vp_sz * 0.5
		var s := 1.02 + sin(_anim_time * 0.45) * 0.016
		_bg_rect.scale = Vector2(s, s)

	# 每 3.6 秒轮播一条乡土小贴士
	_tip_timer += delta
	if _tip_timer >= 3.6 and _tip_label != null:
		_tip_timer = 0.0
		_tip_index = (_tip_index + 1) % TIPS.size()
		_tip_label.text = TIPS[_tip_index]


func get_progress() -> float:
	return _target_progress


func get_status_text() -> String:
	return _status_text


func is_showing() -> bool:
	return _is_showing
