## 桥西地域 Boss 3A 极简战斗 HUD + 跳字 + 电影黑边横排领奖卡（QiaoxiBossHud）
##
## 参考原神魔偶剑鬼实录（00:19–02:32）：
##   - 领地浮空地名（无框）
##   - 顶部无框 Boss 主名 + 8 字诗意副标题 + 细红血条 + 二阶段刻度 + 金色眩晕反击条
##   - 3D→2D 描边伤害跳字（硬直暴击金字放大）
##   - 底部极简大世界玩家血条（仅在 Boss 战激活时显现）
##   - 开箱电影上下黑边（Letterbox）+ 横排稀有度奖品方卡（免体力）
class_name QiaoxiBossHud
extends CanvasLayer

signal reward_closed()
signal heal_requested()

const RARITY_COLORS := {
	5: Color(0.88, 0.62, 0.22, 1.0), # 5★ 鎏金
	4: Color(0.56, 0.36, 0.78, 1.0), # 4★ 紫韵
	3: Color(0.26, 0.56, 0.78, 1.0), # 3★ 青蓝
	2: Color(0.32, 0.62, 0.44, 1.0), # 2★ 竹青
}

var _serif_font: Font = null
var _root: Control = null

## 1. 领地浮空地名
var _region_lbl: Label = null
var _region_tw: Tween = null

## 2. 顶部 Boss 血条区
var _boss_box: Control = null
var _boss_name_lbl: Label = null
var _boss_sub_lbl: Label = null
var _boss_lvl_lbl: Label = null
var _boss_hp_fill: ColorRect = null
var _boss_hp_trail: ColorRect = null
var _boss_hp_width: float = 460.0
var _boss_hp_ratio: float = 1.0
var _boss_trail_ratio: float = 1.0
var _boss_state_tag: Label = null

## 3. 底部玩家精简血条 + 回血道具按钮
var _player_hp_box: Control = null
var _player_hp_fill: ColorRect = null
var _player_hp_lbl: Label = null
var _heal_btn: Button = null
var _player_hp_width: float = 300.0

## 4. 伤害跳字池
var _dmg_layer: Control = null
var _active_popups: Array[Dictionary] = []

## 5. 电影黑边 + 横排领奖卡
var _reward_root: Control = null
var _bar_top: ColorRect = null
var _bar_bottom: ColorRect = null
var _reward_cards_row: HBoxContainer = null
var _reward_open: bool = false
var _prog_toast: Label = null


func _ready() -> void:
	layer = 17
	process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(UiTokens.FONT_SERIF):
		_serif_font = load(UiTokens.FONT_SERIF) as Font
	_build_ui()


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "BossHudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_dmg_layer = Control.new()
	_dmg_layer.name = "DamagePopupLayer"
	_dmg_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dmg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dmg_layer)

	# 1. 领地名浮空横幅
	_region_lbl = Label.new()
	_region_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_region_lbl.offset_left = -240.0
	_region_lbl.offset_right = 240.0
	_region_lbl.offset_top = 128.0
	_region_lbl.offset_bottom = 178.0
	_region_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_region_lbl.add_theme_font_size_override("font_size", 34)
	_region_lbl.add_theme_color_override("font_color", UiTokens.PAPER_WHITE)
	if _serif_font != null:
		_region_lbl.add_theme_font_override("font", _serif_font)
	UiTokens.apply_text_shadow(_region_lbl, 0.92)
	_region_lbl.visible = false
	_root.add_child(_region_lbl)

	# 2. 顶部极简无重框 Boss 血条
	_boss_box = Control.new()
	_boss_box.name = "TopBossBar"
	_boss_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_box.offset_left = -280.0
	_boss_box.offset_right = 280.0
	_boss_box.offset_top = 20.0
	_boss_box.offset_bottom = 96.0
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box.visible = false
	_root.add_child(_boss_box)

	_boss_name_lbl = Label.new()
	_boss_name_lbl.position = Vector2(0.0, 0.0)
	_boss_name_lbl.size = Vector2(560.0, 28.0)
	_boss_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name_lbl.add_theme_font_size_override("font_size", 22)
	_boss_name_lbl.add_theme_color_override("font_color", UiTokens.PAPER_WHITE)
	if _serif_font != null:
		_boss_name_lbl.add_theme_font_override("font", _serif_font)
	UiTokens.apply_text_shadow(_boss_name_lbl, 0.95)
	_boss_box.add_child(_boss_name_lbl)

	_boss_sub_lbl = Label.new()
	_boss_sub_lbl.position = Vector2(0.0, 26.0)
	_boss_sub_lbl.size = Vector2(560.0, 18.0)
	_boss_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_sub_lbl.add_theme_font_size_override("font_size", 12)
	_boss_sub_lbl.add_theme_color_override("font_color", Color(0.86, 0.94, 0.96, 0.90))
	UiTokens.apply_text_shadow(_boss_sub_lbl, 0.90)
	_boss_box.add_child(_boss_sub_lbl)

	_boss_lvl_lbl = Label.new()
	_boss_lvl_lbl.position = Vector2(4.0, 46.0)
	_boss_lvl_lbl.size = Vector2(44.0, 18.0)
	_boss_lvl_lbl.add_theme_font_size_override("font_size", 12)
	_boss_lvl_lbl.add_theme_color_override("font_color", UiTokens.PAPER_DIM)
	UiTokens.apply_text_shadow(_boss_lvl_lbl, 0.90)
	_boss_box.add_child(_boss_lvl_lbl)

	var bar_bg := ColorRect.new()
	bar_bg.position = Vector2(50.0, 50.0)
	bar_bg.size = Vector2(_boss_hp_width, 9.0)
	bar_bg.color = Color(0.06, 0.05, 0.05, 0.72)
	_boss_box.add_child(bar_bg)

	# 延迟掉血白金残影条（3A 打击视觉反馈）
	_boss_hp_trail = ColorRect.new()
	_boss_hp_trail.position = Vector2(50.0, 50.0)
	_boss_hp_trail.size = Vector2(_boss_hp_width, 9.0)
	_boss_hp_trail.color = Color(1.0, 0.88, 0.56, 0.88)
	_boss_box.add_child(_boss_hp_trail)

	_boss_hp_fill = ColorRect.new()
	_boss_hp_fill.position = Vector2(50.0, 50.0)
	_boss_hp_fill.size = Vector2(_boss_hp_width, 9.0)
	_boss_hp_fill.color = Color(0.86, 0.22, 0.22, 0.98)
	_boss_box.add_child(_boss_hp_fill)

	# 55% 二阶段刻度线
	var p2_notch := ColorRect.new()
	p2_notch.position = Vector2(50.0 + _boss_hp_width * 0.55, 48.0)
	p2_notch.size = Vector2(2.0, 13.0)
	p2_notch.color = Color(0.42, 0.95, 1.0, 0.92)
	_boss_box.add_child(p2_notch)

	_boss_state_tag = Label.new()
	_boss_state_tag.position = Vector2(0.0, 62.0)
	_boss_state_tag.size = Vector2(560.0, 20.0)
	_boss_state_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_state_tag.add_theme_font_size_override("font_size", 13)
	_boss_state_tag.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36, 1.0))
	UiTokens.apply_text_shadow(_boss_state_tag, 0.92)
	_boss_box.add_child(_boss_state_tag)

	# 3. 底部玩家极简绿血条 + 回血补给道具按钮（紧贴武器栏上方，仅 Boss 战激活时显示）
	_player_hp_box = Control.new()
	_player_hp_box.name = "BossArenaPlayerHp"
	_player_hp_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_player_hp_box.offset_left = -_player_hp_width * 0.5
	_player_hp_box.offset_right = _player_hp_width * 0.5 + 152.0
	_player_hp_box.offset_top = -102.0
	_player_hp_box.offset_bottom = -68.0
	_player_hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_hp_box.visible = false
	_root.add_child(_player_hp_box)

	var pbg := ColorRect.new()
	pbg.position = Vector2(0.0, 18.0)
	pbg.size = Vector2(_player_hp_width, 8.0)
	pbg.color = Color(0.06, 0.06, 0.08, 0.72)
	_player_hp_box.add_child(pbg)

	_player_hp_fill = ColorRect.new()
	_player_hp_fill.position = Vector2(0.0, 18.0)
	_player_hp_fill.size = Vector2(_player_hp_width, 8.0)
	_player_hp_fill.color = Color(0.46, 0.86, 0.32, 0.96)
	_player_hp_box.add_child(_player_hp_fill)

	_player_hp_lbl = Label.new()
	_player_hp_lbl.position = Vector2(0.0, 0.0)
	_player_hp_lbl.size = Vector2(_player_hp_width, 18.0)
	_player_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_hp_lbl.add_theme_font_size_override("font_size", 12)
	_player_hp_lbl.add_theme_color_override("font_color", UiTokens.PAPER_WHITE)
	UiTokens.apply_text_shadow(_player_hp_lbl, 0.92)
	_player_hp_box.add_child(_player_hp_lbl)

	_heal_btn = Button.new()
	_heal_btn.name = "BossHealItemBtn"
	_heal_btn.text = "🍗 补给[H] ×3"
	_heal_btn.focus_mode = Control.FOCUS_NONE
	_heal_btn.position = Vector2(_player_hp_width + 12.0, 2.0)
	_heal_btn.size = Vector2(134.0, 30.0)
	_heal_btn.add_theme_font_size_override("font_size", 12)
	_heal_btn.add_theme_stylebox_override("normal", UiTokens.make_hud_capsule(10))
	_heal_btn.pressed.connect(func() -> void: heal_requested.emit())
	_player_hp_box.add_child(_heal_btn)

	# 4. 电影黑边 + 横排领奖卡浮层
	_reward_root = Control.new()
	_reward_root.name = "RewardLetterboxOverlay"
	_reward_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_root.visible = false
	_root.add_child(_reward_root)

	var rdim := ColorRect.new()
	rdim.set_anchors_preset(Control.PRESET_FULL_RECT)
	rdim.color = Color(0.02, 0.03, 0.05, 0.66)
	_reward_root.add_child(rdim)

	_bar_top = ColorRect.new()
	_bar_top.anchor_left = 0.0
	_bar_top.anchor_right = 1.0
	_bar_top.offset_top = 0.0
	_bar_top.offset_bottom = 78.0
	_bar_top.color = Color(0.0, 0.0, 0.0, 0.96)
	_reward_root.add_child(_bar_top)

	_bar_bottom = ColorRect.new()
	_bar_bottom.anchor_left = 0.0
	_bar_bottom.anchor_right = 1.0
	_bar_bottom.anchor_top = 1.0
	_bar_bottom.anchor_bottom = 1.0
	_bar_bottom.offset_top = -78.0
	_bar_bottom.offset_bottom = 0.0
	_bar_bottom.color = Color(0.0, 0.0, 0.0, 0.96)
	_reward_root.add_child(_bar_bottom)

	var rvb := VBoxContainer.new()
	rvb.set_anchors_preset(Control.PRESET_CENTER)
	rvb.offset_left = -360.0
	rvb.offset_right = 360.0
	rvb.offset_top = -135.0
	rvb.offset_bottom = 155.0
	rvb.alignment = BoxContainer.ALIGNMENT_CENTER
	rvb.add_theme_constant_override("separation", 18)
	_reward_root.add_child(rvb)

	var got_lbl := Label.new()
	got_lbl.text = "获  得"
	got_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	got_lbl.add_theme_font_size_override("font_size", 32)
	got_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.68, 1.0))
	if _serif_font != null:
		got_lbl.add_theme_font_override("font", _serif_font)
	rvb.add_child(got_lbl)

	_reward_cards_row = HBoxContainer.new()
	_reward_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_reward_cards_row.add_theme_constant_override("separation", 16)
	rvb.add_child(_reward_cards_row)

	var close_btn := Button.new()
	close_btn.text = "收入行囊（按 E / 空格 / 点击继续）"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(280.0, 42.0)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.add_theme_stylebox_override("normal", UiTokens.make_hud_capsule(18))
	close_btn.pressed.connect(close_reward_overlay)
	rvb.add_child(close_btn)

	# 5. 战后回归顶中成长飘条
	_prog_toast = Label.new()
	_prog_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_prog_toast.offset_left = -280.0
	_prog_toast.offset_right = 280.0
	_prog_toast.offset_top = 82.0
	_prog_toast.offset_bottom = 118.0
	_prog_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prog_toast.add_theme_font_size_override("font_size", 18)
	_prog_toast.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54, 1.0))
	UiTokens.apply_text_shadow(_prog_toast, 0.92)
	_prog_toast.visible = false
	_root.add_child(_prog_toast)


func show_region_banner(title: String) -> void:
	if _region_lbl == null:
		return
	if _region_tw != null and _region_tw.is_valid():
		_region_tw.kill()
	_region_lbl.text = title
	_region_lbl.modulate.a = 0.0
	_region_lbl.visible = true
	_region_tw = create_tween()
	_region_tw.tween_property(_region_lbl, "modulate:a", 1.0, 0.35)
	_region_tw.tween_interval(1.8)
	_region_tw.tween_property(_region_lbl, "modulate:a", 0.0, 0.55)
	_region_tw.tween_callback(func() -> void: _region_lbl.visible = false)


func show_boss_bar(bname: String, subtitle: String, lvl: String) -> void:
	if _boss_box == null:
		return
	_boss_name_lbl.text = bname
	_boss_sub_lbl.text = subtitle
	_boss_lvl_lbl.text = lvl
	_boss_hp_ratio = 1.0
	_boss_trail_ratio = 1.0
	_boss_box.visible = true
	if _player_hp_box != null:
		_player_hp_box.visible = true


func hide_boss_bar() -> void:
	if _boss_box != null:
		_boss_box.visible = false
	if _player_hp_box != null:
		_player_hp_box.visible = false


func update_boss_hp(hp: float, max_hp: float, status_tag: String = "") -> void:
	_boss_hp_ratio = clampf(hp / maxf(1.0, max_hp), 0.0, 1.0)
	if _boss_hp_fill != null:
		_boss_hp_fill.size.x = _boss_hp_width * _boss_hp_ratio
	if _boss_state_tag != null:
		_boss_state_tag.text = status_tag


func update_player_hp(hp: float, max_hp: float, char_label: String = "") -> void:
	var r := clampf(hp / maxf(1.0, max_hp), 0.0, 1.0)
	if _player_hp_fill != null:
		_player_hp_fill.size.x = _player_hp_width * r
		_player_hp_fill.color = Color(0.92, 0.28, 0.24, 0.96) if r < 0.30 else (Color(0.96, 0.74, 0.24, 0.96) if r < 0.55 else Color(0.46, 0.86, 0.32, 0.96))
	if _player_hp_lbl != null:
		var prefix := (char_label + "  ") if not char_label.is_empty() else ""
		_player_hp_lbl.text = "%s%d / %d" % [prefix, int(round(hp)), int(round(max_hp))]


func update_heal_button(charges: int, cooldown: float) -> void:
	if _heal_btn == null:
		return
	if cooldown > 0.05:
		_heal_btn.text = "🍗 冷却 %.1fs" % cooldown
		_heal_btn.modulate.a = 0.62
	elif charges <= 0:
		_heal_btn.text = "🍗 补给已空"
		_heal_btn.modulate.a = 0.50
	else:
		_heal_btn.text = "🍗 补给[H] ×%d" % charges
		_heal_btn.modulate.a = 1.0


func spawn_heal_popup(world_pos: Vector3, amount: float) -> void:
	if _dmg_layer == null:
		return
	var cam := get_viewport().get_camera_3d()
	var screen_pos := Vector2(640.0, 340.0)
	if cam != null:
		if cam.is_position_behind(world_pos):
			return
		screen_pos = cam.unproject_position(world_pos)
	var lbl := Label.new()
	lbl.text = "+%d HP" % int(round(amount))
	lbl.position = screen_pos + Vector2(-24.0, -18.0)
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color(0.42, 0.96, 0.52, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.14, 0.06, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dmg_layer.add_child(lbl)
	_active_popups.append({"lbl": lbl, "age": 0.0, "life": 0.90, "vy": -62.0})


func spawn_damage_popup(world_pos: Vector3, amount: float, is_crit: bool = false, is_player_dmg: bool = false) -> void:
	if _dmg_layer == null:
		return
	var cam := get_viewport().get_camera_3d()
	var screen_pos := Vector2(640.0, 320.0)
	if cam != null:
		if cam.is_position_behind(world_pos):
			return
		screen_pos = cam.unproject_position(world_pos)
	var lbl := Label.new()
	lbl.text = ("-" if is_player_dmg else "") + str(int(round(amount))) + ("!" if is_crit else "")
	lbl.position = screen_pos + Vector2(randf_range(-28.0, 28.0), randf_range(-18.0, 12.0))
	lbl.add_theme_font_size_override("font_size", 32 if is_crit else (22 if is_player_dmg else 25))
	var col := Color(0.98, 0.32, 0.34, 1.0) if is_player_dmg else (Color(1.0, 0.84, 0.24, 1.0) if is_crit else Color(1.0, 0.62, 0.22, 1.0))
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.03, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dmg_layer.add_child(lbl)
	_active_popups.append({"lbl": lbl, "age": 0.0, "life": 0.82, "vy": -76.0 if is_crit else -56.0})


func show_reward_overlay(rewards: Array, clear_summary: String) -> void:
	if _reward_root == null or _reward_cards_row == null:
		return
	for c in _reward_cards_row.get_children():
		_reward_cards_row.remove_child(c)
		c.queue_free()

	for rv in rewards:
		if not (rv is Dictionary):
			continue
		var rd := rv as Dictionary
		var rarity := int(rd.get("rarity", 4))
		var top_col: Color = RARITY_COLORS.get(rarity, RARITY_COLORS[4])

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(128.0, 154.0)
		card.add_theme_stylebox_override("panel", UiTokens.make_paper_card(10, 6.0, 6.0))
		var cvb := VBoxContainer.new()
		cvb.alignment = BoxContainer.ALIGNMENT_CENTER
		cvb.add_theme_constant_override("separation", 6)
		card.add_child(cvb)

		var badge := PanelContainer.new()
		badge.custom_minimum_size = Vector2(108.0, 82.0)
		badge.add_theme_stylebox_override("panel", UiTokens.make_stylebox(top_col, UiTokens.BRASS_BORDER_BRIGHT, 8, 1, 4, 4))
		var icon_lbl := Label.new()
		icon_lbl.text = str(rd.get("icon", "✦"))
		icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		icon_lbl.add_theme_font_size_override("font_size", 34)
		icon_lbl.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92, 1.0))
		badge.add_child(icon_lbl)
		cvb.add_child(badge)

		var amt_lbl := Label.new()
		amt_lbl.text = "%d%s" % [int(rd.get("amount", 1)), str(rd.get("unit", ""))]
		amt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		amt_lbl.add_theme_font_size_override("font_size", 15)
		amt_lbl.add_theme_color_override("font_color", UiTokens.PAPER_CARD_INK)
		cvb.add_child(amt_lbl)

		var name_lbl := Label.new()
		name_lbl.text = str(rd.get("name", ""))
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", UiTokens.PAPER_CARD_SUB)
		cvb.add_child(name_lbl)

		_reward_cards_row.add_child(card)

	_reward_open = true
	_reward_root.visible = true
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _prog_toast != null:
		_prog_toast.text = clear_summary


func close_reward_overlay() -> void:
	if not _reward_open:
		return
	_reward_open = false
	if _reward_root != null:
		_reward_root.visible = false
	if not OS.has_feature("android") and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _prog_toast != null and not _prog_toast.text.is_empty():
		_prog_toast.modulate.a = 1.0
		_prog_toast.visible = true
		var tw := create_tween()
		tw.tween_interval(2.6)
		tw.tween_property(_prog_toast, "modulate:a", 0.0, 0.6)
		tw.tween_callback(func() -> void: _prog_toast.visible = false)
	reward_closed.emit()


func is_reward_open() -> bool:
	return _reward_open


func _unhandled_input(event: InputEvent) -> void:
	if not _reward_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).physical_keycode
		if kc == KEY_E or kc == KEY_SPACE or kc == KEY_ESCAPE or kc == KEY_ENTER:
			close_reward_overlay()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# 延迟白金血条顺滑追赶
	if _boss_box != null and _boss_box.visible and _boss_hp_trail != null:
		_boss_trail_ratio = move_toward(_boss_trail_ratio, _boss_hp_ratio, delta * 0.42)
		_boss_hp_trail.size.x = _boss_hp_width * maxf(_boss_trail_ratio, _boss_hp_ratio)

	# 更新跳字漂浮与淡出
	for i in range(_active_popups.size() - 1, -1, -1):
		var p: Dictionary = _active_popups[i]
		var lbl := p["lbl"] as Label
		p["age"] = float(p["age"]) + delta
		var t := float(p["age"]) / float(p["life"])
		if t >= 1.0 or lbl == null or not is_instance_valid(lbl):
			if lbl != null and is_instance_valid(lbl):
				lbl.queue_free()
			_active_popups.remove_at(i)
		else:
			lbl.position.y += float(p["vy"]) * delta * (1.0 - t * 0.65)
			lbl.modulate.a = 1.0 - clampf((t - 0.55) / 0.45, 0.0, 1.0)
