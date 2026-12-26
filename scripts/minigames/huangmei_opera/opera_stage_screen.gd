## 戏台中央 3D 巨幕大屏控制器（OperaStageScreen）
##
## 挂载在张塝老戏台正中背幕位置（7.4 m × 4.05 m，16:9 宽屏）：
##   - 通过 SubViewport 实时渲染到大屏材质（SHADING_MODE_UNSHADED 昼夜高亮清晰）
##   - 当存在本地 Theora 视频（res://assets/video/opera/<id>.ogv）时，直接在 3D 巨幕内循环真播画面
##   - 当未放置本地视频时，大屏呈现精美的黄梅戏 B 站剧目信息屏（剧名、BV号、巨型实时同步唱词、进度条与 B 站直达提示）
class_name OperaStageScreen
extends Node3D

const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"
const SCREEN_W := 7.40
const SCREEN_H := 4.05

var is_playing_local_video: bool = false
var current_video_path: String = ""
var current_bvid: String = ""
var current_url: String = ""

var _viewport: SubViewport = null
var _video_player: VideoStreamPlayer = null
var _bg_rect: ColorRect = null
var _center_box: VBoxContainer = null
var _bili_badge: Label = null
var _title_lbl: Label = null
var _excerpt_lbl: Label = null
var _lyric_lbl: Label = null
var _hint_lbl: Label = null
var _prog_bar: ProgressBar = null
var _overlay_strip: PanelContainer = null
var _overlay_lbl: Label = null
var _screen_mesh: MeshInstance3D = null
var _serif_font: Font = null


func _ready() -> void:
	if ResourceLoader.exists(SERIF_FONT_PATH):
		_serif_font = load(SERIF_FONT_PATH) as Font
	_build_viewport_content()
	_build_screen_hardware()


func _build_viewport_content() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "ScreenSubViewport"
	_viewport.size = Vector2i(960, 540)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.transparent_bg = false
	add_child(_viewport)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport.add_child(root)

	# 戏台深绯红水墨底色
	_bg_rect = ColorRect.new()
	_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_rect.color = Color(0.16, 0.04, 0.05, 1.0)
	root.add_child(_bg_rect)

	# 顶部与底部金边装饰条
	for is_top in [true, false]:
		var bar := ColorRect.new()
		bar.anchor_left = 0.0
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if is_top else 1.0
		bar.anchor_bottom = 0.0 if is_top else 1.0
		bar.offset_top = 0.0 if is_top else -8.0
		bar.offset_bottom = 8.0 if is_top else 0.0
		bar.color = Color(0.86, 0.68, 0.28, 0.92)
		root.add_child(bar)

	# 1. 本地 .ogv 真视频播放器（存在视频文件时铺满整块 3D 巨幕）
	_video_player = VideoStreamPlayer.new()
	_video_player.name = "StageVideoPlayer"
	_video_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_player.expand = true
	_video_player.loop = true
	_video_player.volume_db = -80.0 # 由戏台 3D 空间声源 OperaStageAudio3D 统一出声防重音
	_video_player.visible = false
	root.add_child(_video_player)

	# 2. 无本地视频时的巨幕 B 站黄梅戏节目屏
	_center_box = VBoxContainer.new()
	_center_box.anchor_left = 0.06
	_center_box.anchor_right = 0.94
	_center_box.anchor_top = 0.10
	_center_box.anchor_bottom = 0.88
	_center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_center_box.add_theme_constant_override("separation", 14)
	root.add_child(_center_box)

	_bili_badge = Label.new()
	_bili_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bili_badge.add_theme_font_size_override("font_size", 22)
	_bili_badge.add_theme_color_override("font_color", Color(0.98, 0.56, 0.70, 1.0))
	_center_box.add_child(_bili_badge)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 56)
	_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42, 1.0))
	if _serif_font != null:
		_title_lbl.add_theme_font_override("font", _serif_font)
	_center_box.add_child(_title_lbl)

	_excerpt_lbl = Label.new()
	_excerpt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_excerpt_lbl.add_theme_font_size_override("font_size", 26)
	_excerpt_lbl.add_theme_color_override("font_color", Color(0.96, 0.90, 0.78, 0.92))
	_center_box.add_child(_excerpt_lbl)

	_lyric_lbl = Label.new()
	_lyric_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lyric_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lyric_lbl.add_theme_font_size_override("font_size", 36)
	_lyric_lbl.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92, 1.0))
	if _serif_font != null:
		_lyric_lbl.add_theme_font_override("font", _serif_font)
	_center_box.add_child(_lyric_lbl)

	_prog_bar = ProgressBar.new()
	_prog_bar.max_value = 100.0
	_prog_bar.show_percentage = false
	_prog_bar.custom_minimum_size = Vector2(0, 10)
	_center_box.add_child(_prog_bar)

	_hint_lbl = Label.new()
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 20)
	_hint_lbl.add_theme_color_override("font_color", Color(0.94, 0.82, 0.56, 0.90))
	_center_box.add_child(_hint_lbl)

	# 3. 播放本地视频时的轻量底边字幕角标（不遮挡视频主体）
	_overlay_strip = PanelContainer.new()
	_overlay_strip.anchor_left = 0.04
	_overlay_strip.anchor_right = 0.96
	_overlay_strip.anchor_top = 1.0
	_overlay_strip.anchor_bottom = 1.0
	_overlay_strip.offset_top = -62.0
	_overlay_strip.offset_bottom = -14.0
	_overlay_strip.visible = false
	root.add_child(_overlay_strip)

	_overlay_lbl = Label.new()
	_overlay_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_lbl.add_theme_font_size_override("font_size", 24)
	_overlay_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72, 1.0))
	if _serif_font != null:
		_overlay_lbl.add_theme_font_override("font", _serif_font)
	_overlay_strip.add_child(_overlay_lbl)


func _build_screen_hardware() -> void:
	# 深黑镶金 LED 巨幕边框
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.10, 0.08, 0.07)
	frame_mat.metallic = 0.42
	frame_mat.roughness = 0.45

	var bezel := MeshInstance3D.new()
	bezel.name = "StageScreenBezel"
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(SCREEN_W + 0.28, SCREEN_H + 0.28, 0.14)
	bezel.mesh = bmesh
	bezel.material_override = frame_mat
	add_child(bezel)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.86, 0.68, 0.26)
	gold_mat.metallic = 0.55
	gold_mat.roughness = 0.35
	var top_trim := MeshInstance3D.new()
	var tmesh := BoxMesh.new()
	tmesh.size = Vector3(SCREEN_W + 0.36, 0.10, 0.18)
	top_trim.mesh = tmesh
	top_trim.position = Vector3(0.0, (SCREEN_H + 0.28) * 0.5 + 0.04, 0.0)
	top_trim.material_override = gold_mat
	add_child(top_trim)

	# 巨幕发光屏幕面板（直接绑定 SubViewport Texture）
	_screen_mesh = MeshInstance3D.new()
	_screen_mesh.name = "StageScreenDisplay"
	var qm := QuadMesh.new()
	qm.size = Vector2(SCREEN_W, SCREEN_H)
	_screen_mesh.mesh = qm
	_screen_mesh.position = Vector3(0.0, 0.0, 0.08)

	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_texture = _viewport.get_texture()
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_screen_mesh.material_override = smat
	add_child(_screen_mesh)


func set_repertoire(rep_def: Dictionary) -> void:
	var title := str(rep_def.get("title", "黄梅戏"))
	var excerpt := str(rep_def.get("excerpt", ""))
	current_bvid = str(rep_def.get("bvid", ""))
	current_url = str(rep_def.get("bilibili_url", ""))

	if _bili_badge != null:
		_bili_badge.text = ("📺 Bilibili 黄梅戏精选 · %s" % current_bvid) if not current_bvid.is_empty() else "🎭 张塝老戏台 · 经典黄梅戏"
	if _title_lbl != null:
		_title_lbl.text = title
	if _excerpt_lbl != null:
		_excerpt_lbl.text = excerpt
	if _hint_lbl != null:
		if not current_url.is_empty():
			_hint_lbl.text = "按 [B] 在 B 站直接观看原片 (%s)  ·  或放入 .ogv 视频至戏台大屏直播" % current_bvid
		else:
			_hint_lbl.text = "按 [1-4] 点戏切换剧目  ·  按 [Space] 叫好鼓掌"

	# 尝试热加载本地 .ogv 视频在 3D 巨幕直播
	is_playing_local_video = false
	current_video_path = ""
	if _video_player != null:
		_video_player.stop()
		_video_player.stream = null
		var vcands: Array = rep_def.get("video_candidates", [])
		for raw in vcands:
			var vp := str(raw)
			if not vp.is_empty() and (ResourceLoader.exists(vp) or FileAccess.file_exists(vp)):
				var vstream := ResourceLoader.load(vp) as VideoStream
				if vstream != null:
					_video_player.stream = vstream
					_video_player.visible = true
					_video_player.play()
					is_playing_local_video = true
					current_video_path = vp
					break
		if not is_playing_local_video:
			_video_player.visible = false

	if _center_box != null:
		_center_box.visible = not is_playing_local_video
	if _overlay_strip != null:
		_overlay_strip.visible = is_playing_local_video


func set_custom_bilibili(bvid: String, url: String) -> void:
	current_bvid = bvid
	current_url = url
	is_playing_local_video = false
	if _video_player != null:
		_video_player.stop()
		_video_player.visible = false
	if _center_box != null:
		_center_box.visible = true
	if _overlay_strip != null:
		_overlay_strip.visible = false
	if _bili_badge != null:
		_bili_badge.text = "📺 Bilibili 自定义点播 · %s" % (bvid if not bvid.is_empty() else "外链")
	if _title_lbl != null:
		_title_lbl.text = "B站黄梅戏选段"
	if _excerpt_lbl != null:
		_excerpt_lbl.text = url
	if _hint_lbl != null:
		_hint_lbl.text = "已就绪！按 [B] 在浏览器直接打开播放此 B 站视频"


func update_lyric(role_label: String, text: String, progress_pct: float) -> void:
	var line := ("【%s】 %s" % [role_label, text]) if not role_label.is_empty() else text
	if _lyric_lbl != null:
		_lyric_lbl.text = line
	if _prog_bar != null:
		_prog_bar.value = clampf(progress_pct, 0.0, 100.0)
	if _overlay_lbl != null:
		var tag := ("[%s] " % current_bvid) if not current_bvid.is_empty() else ""
		_overlay_lbl.text = "%s%s" % [tag, line]
