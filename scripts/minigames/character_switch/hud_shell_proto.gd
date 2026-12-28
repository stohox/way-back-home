## HUD 材质壳层 & 原神风格右侧角色栏隔离原型（HudShellProto）
##
## 用于对比三套 HUD 壳层：
##   - H0_CURRENT_BOXED: 现状（default_theme.tres 暗墨框 + 各插件独立框）
##   - H1_GENSHIN_GLASS: 清透素白微光（无重边框、极低透明圆钮、右侧仅后台 2 行角色条 + 蓝条点击反馈 + 圆形冷却）
##   - H2_HOMECOMING_INK_PAPER: 暖纸胶片微墨（同样无重边框极简几何 + 《归乡》暖墨/宣纸白/旧黄铜细线色板）
class_name HudShellProto
extends Control

signal slot_tapped(char_id: String)

enum ShellStyle {
	H0_CURRENT_BOXED,
	H1_GENSHIN_GLASS,
	H2_HOMECOMING_INK_PAPER,
}

const TOKENS := {
	ShellStyle.H0_CURRENT_BOXED: {
		"name": "H0_CURRENT_BOXED",
		"hud_bg": Color(0.09, 0.09, 0.11, 0.88),
		"hud_border": Color(0.74, 0.60, 0.36, 0.55),
		"hud_text": Color(0.95, 0.92, 0.86, 1.0),
		"tap_highlight": Color(0.96, 0.80, 0.44, 0.45),
		"modal_card_bg": Color(0.06, 0.06, 0.08, 0.92),
		"modal_card_text": Color(0.95, 0.93, 0.88, 1.0),
		"corner_radius": 6,
		"boxed_hud": true,
	},
	ShellStyle.H1_GENSHIN_GLASS: {
		"name": "H1_GENSHIN_GLASS",
		"hud_bg": Color(0.08, 0.10, 0.14, 0.36),
		"hud_border": Color(1.0, 1.0, 1.0, 0.28),
		"hud_text": Color(0.98, 0.98, 0.99, 1.0),
		"tap_highlight": Color(0.37, 0.74, 0.91, 0.68), # 原神实录 #5EBCE8 青蓝点击高亮
		"modal_card_bg": Color(0.93, 0.90, 0.85, 0.97), # 原神实录 #ECE5D8 羊皮象牙卡
		"modal_card_text": Color(0.23, 0.26, 0.33, 1.0), # #3B4255 深石板墨字
		"corner_radius": 20,
		"boxed_hud": false,
	},
	ShellStyle.H2_HOMECOMING_INK_PAPER: {
		"name": "H2_HOMECOMING_INK_PAPER",
		"hud_bg": Color(0.09, 0.07, 0.06, 0.52), # 暖炭墨半透，兼顾2008正午亮背景可读性
		"hud_border": Color(0.84, 0.71, 0.42, 0.62), # 旧黄铜细线
		"hud_text": Color(0.97, 0.94, 0.88, 1.0), # 宣纸暖白
		"tap_highlight": Color(0.93, 0.75, 0.38, 0.66), # 暖金胶片扫光反馈
		"modal_card_bg": Color(0.94, 0.91, 0.85, 0.97), # 泛黄相纸/手账宣纸底
		"modal_card_text": Color(0.18, 0.16, 0.14, 1.0), # 墨色深棕字
		"corner_radius": 18,
		"boxed_hud": false,
	},
}

var current_style: ShellStyle = ShellStyle.H2_HOMECOMING_INK_PAPER
var simulated_viewport: Vector2 = Vector2(1280.0, 720.0)
var _party_box: VBoxContainer = null
var _quest_widget: Control = null
var _top_right_bar: HBoxContainer = null
var _slot_nodes: Dictionary = {}
var _cd_labels: Dictionary = {}


func build_layout(style: ShellStyle, viewport_size: Vector2 = Vector2(1280.0, 720.0), off_field_ids: Array[String] = ["xiaoying", "kunkun"]) -> void:
	current_style = style
	simulated_viewport = viewport_size
	size = viewport_size
	for c in get_children():
		c.queue_free()
	_slot_nodes.clear()
	_cd_labels.clear()

	var tok: Dictionary = TOKENS[style]
	var is_boxed := bool(tok["boxed_hud"])
	var is_mobile := viewport_size.x >= 2000.0 # 模拟 2670x1200 横屏手机

	# 1. 左上角：任务指引（H0 用重框；H1/H2 借鉴原神直接浮空描边投影，无背景大盒）
	if is_boxed:
		var qp := PanelContainer.new()
		qp.position = Vector2(20, 76)
		qp.size = Vector2(310, 76)
		var qsb := _make_sb(tok["hud_bg"], tok["hud_border"], int(tok["corner_radius"]))
		qp.add_theme_stylebox_override("panel", qsb)
		var ql := Label.new()
		ql.text = "◆ 当前目标：回桥东夜市找阿力木大叔"
		qp.add_child(ql)
		add_child(qp)
		_quest_widget = qp
	else:
		var qv := VBoxContainer.new()
		qv.position = Vector2(56 if is_mobile else 24, 118 if is_mobile else 92)
		qv.size = Vector2(260, 44)
		var ql := Label.new()
		ql.text = "◆ 桥东夜市 · 阿力木大叔  128m"
		ql.add_theme_color_override("font_color", tok["hud_text"])
		ql.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		ql.add_theme_constant_override("shadow_offset_x", 1)
		ql.add_theme_constant_override("shadow_offset_y", 2)
		qv.add_child(ql)
		add_child(qv)
		_quest_widget = qv

	# 2. 右上角功能图标行（统一圆钮，消除多插件各自悬浮矩形）
	_top_right_bar = HBoxContainer.new()
	_top_right_bar.add_theme_constant_override("separation", 10 if is_mobile else 8)
	var btn_sz := 48.0 if is_mobile else 36.0
	var icons := ["图", "时", "车", "机", "言", "停"]
	var bar_w := icons.size() * btn_sz + (icons.size() - 1) * (10.0 if is_mobile else 8.0)
	var right_margin := 56.0 if is_mobile else 20.0 # 移动端安全区避让
	_top_right_bar.position = Vector2(viewport_size.x - right_margin - bar_w, 20.0)
	_top_right_bar.size = Vector2(bar_w, btn_sz)
	for glyph in icons:
		var b := Button.new()
		b.text = glyph
		b.custom_minimum_size = Vector2(btn_sz, btn_sz)
		b.add_theme_stylebox_override("normal", _make_sb(tok["hud_bg"], tok["hud_border"], int(btn_sz * 0.5) if not is_boxed else 6))
		b.add_theme_color_override("font_color", tok["hud_text"])
		_top_right_bar.add_child(b)
	add_child(_top_right_bar)

	# 3. 右侧中部后台角色快捷切换条（仅显示后台待命角色，无外围重框）
	_party_box = VBoxContainer.new()
	_party_box.add_theme_constant_override("separation", 10)
	var row_w := 168.0 if is_mobile else 148.0
	var row_h := 54.0 if is_mobile else 44.0
	var party_h := off_field_ids.size() * row_h + maxf(0, off_field_ids.size() - 1) * 10.0
	_party_box.position = Vector2(viewport_size.x - right_margin - row_w, viewport_size.y * 0.34)
	_party_box.size = Vector2(row_w, party_h)
	for cid in off_field_ids:
		var row := Button.new()
		row.name = "PartySlot_" + cid
		row.text = GameState.get_character_label(cid) if GameState != null else cid
		row.custom_minimum_size = Vector2(row_w, row_h)
		row.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var rbg: Color = tok["hud_bg"] if is_boxed else Color(tok["hud_bg"].r, tok["hud_bg"].g, tok["hud_bg"].b, tok["hud_bg"].a * 0.72)
		row.add_theme_stylebox_override("normal", _make_sb(rbg, tok["hud_border"], 10 if not is_boxed else 6))
		row.add_theme_stylebox_override("pressed", _make_sb(tok["tap_highlight"], tok["hud_border"], 10))
		row.add_theme_color_override("font_color", tok["hud_text"])
		var cid_copy := cid
		row.pressed.connect(func() -> void: slot_tapped.emit(cid_copy))
		var cd := Label.new()
		cd.name = "CooldownLbl"
		cd.text = ""
		cd.visible = false
		row.add_child(cd)
		_party_box.add_child(row)
		_slot_nodes[cid] = row
		_cd_labels[cid] = cd
	add_child(_party_box)


func set_cooldown_display(remaining: float) -> void:
	for cid in _cd_labels.keys():
		var lbl := _cd_labels[cid] as Label
		if lbl != null:
			lbl.visible = remaining > 0.01
			lbl.text = "%.1f" % remaining if remaining > 0.01 else ""
		var btn := _slot_nodes.get(cid) as Button
		if btn != null:
			btn.modulate.a = 0.55 if remaining > 0.01 else 1.0


func measure_layout_metrics() -> Dictionary:
	## 计算全屏遮挡率、中央 60% 视野净空率、以及触控控件是否重叠/侵入安全区
	var total_area := maxf(1.0, simulated_viewport.x * simulated_viewport.y)
	var center_rect := Rect2(simulated_viewport * 0.20, simulated_viewport * 0.60)
	var center_area := maxf(1.0, center_rect.size.x * center_rect.size.y)
	var rects: Array[Rect2] = []
	for ctrl in [_quest_widget, _top_right_bar, _party_box]:
		if ctrl != null and ctrl.visible:
			rects.append(Rect2(ctrl.position, ctrl.size))
	var occ_total := 0.0
	var occ_center := 0.0
	var overlaps := 0
	for i in range(rects.size()):
		occ_total += rects[i].get_area()
		var inter := rects[i].intersection(center_rect)
		if inter.has_area():
			occ_center += inter.get_area()
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				overlaps += 1
	return {
		"style": str(TOKENS[current_style]["name"]),
		"viewport": "%dx%d" % [int(simulated_viewport.x), int(simulated_viewport.y)],
		"total_occlusion_pct": snappedf((occ_total / total_area) * 100.0, 0.01),
		"center_60_clear_pct": snappedf((1.0 - occ_center / center_area) * 100.0, 0.01),
		"widget_overlaps": overlaps,
		"party_rows": _slot_nodes.size(),
	}


static func _make_sb(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb
