## 原神风格快捷切人正式插件（CharacterSwitchPlugin）
##
## 双端自适应（严格零侵入 player.gd / hud.gd）：
##   - PC 端：右侧固定展示全部 3 槽位 + 象牙白方键帽（Alt+1/2/3）+ ◀ 当前在场标记，防止键位肌肉记忆漂移；短按 Z 轮切
##   - 手机端：右侧隐藏当前在场角色、仅显示后台 2 行待命槽位，节省 33% 纵向空间
##   - 复用 CharacterSwitchProto 状态机：预热瞬切（~1.4ms）、暖金竖向光柱、0.8s 全局冷却、1.5s 防抖落盘、零战斗存档污染
class_name CharacterSwitchPlugin
extends Node

const SHORT_NAMES := {
	"default": "默认主角",
	"xiaoying": "小樱",
	"kunkun": "坤坤",
}

var _player: Node = null
var _proto: CharacterSwitchProto = null
var _layer: CanvasLayer = null
var _panel_box: VBoxContainer = null
var _header_lbl: Label = null
var _slot_btns: Dictionary = {} # char_id -> Button
var _keycap_panels: Dictionary = {} # char_id -> PanelContainer
var _keycap_lbls: Dictionary = {} # char_id -> Label
var _active_arrows: Dictionary = {} # char_id -> Label
var _cd_lbls: Dictionary = {} # char_id -> Label
var _hp_fills: Dictionary = {} # char_id -> ColorRect
var _hp_bgs: Dictionary = {} # char_id -> ColorRect
var _is_mobile: bool = false
var _last_rendered_active: String = ""


func setup(player_node: Node) -> void:
	_player = player_node
	_is_mobile = PlatformProfile.is_mobile()
	_proto = CharacterSwitchProto.new()
	_proto.name = "SwitchStateCore"
	_proto.variant = CharacterSwitchProto.SwitchVariant.S2_GENSHIN_PILLAR
	add_child(_proto)
	_proto.attach_player(player_node)
	_proto.switch_completed.connect(_on_switch_completed)
	_proto.switch_rejected.connect(_on_switch_rejected)
	_proto.cooldown_updated.connect(_on_cooldown_updated)

	_build_ui()
	_refresh_roster_ui()
	# 延迟 1 帧预热扩展主角模型（隐藏 72ms 一次性加载，后续切人 ~1.4ms）
	call_deferred("_deferred_prewarm")


func _deferred_prewarm() -> void:
	if _proto != null and is_instance_valid(_proto):
		_proto.prewarm_roster()


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "CharacterSwitchLayer"
	_layer.layer = UiTokens.LAYER_CHARACTER_SWITCH
	add_child(_layer)

	var root := Control.new()
	root.name = "SwitchRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)

	_panel_box = VBoxContainer.new()
	_panel_box.name = "PartyRosterBox"
	_panel_box.anchor_left = 1.0
	_panel_box.anchor_right = 1.0
	_panel_box.anchor_top = 0.34
	_panel_box.anchor_bottom = 0.34
	var right_margin := 48.0 if _is_mobile else 22.0
	var box_w := 162.0 if _is_mobile else 188.0
	_panel_box.offset_left = -right_margin - box_w
	_panel_box.offset_right = -right_margin
	_panel_box.offset_top = 0.0
	_panel_box.offset_bottom = 188.0
	_panel_box.add_theme_constant_override("separation", 8 if _is_mobile else 6)
	_panel_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel_box)

	if not _is_mobile:
		_header_lbl = Label.new()
		_header_lbl.text = "快捷切换  Z / Alt+1-3"
		_header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_header_lbl.add_theme_font_size_override("font_size", 11)
		_header_lbl.add_theme_color_override("font_color", UiTokens.PAPER_DIM)
		UiTokens.apply_text_shadow(_header_lbl, 0.9)
		_panel_box.add_child(_header_lbl)

	for i in range(GameState.CHARACTER_IDS.size()):
		var cid: String = GameState.CHARACTER_IDS[i]
		var btn := Button.new()
		btn.name = "RosterBtn_" + cid
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(box_w, 50.0 if _is_mobile else 40.0)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var cid_copy := cid
		btn.pressed.connect(func() -> void: _request_switch_with_inertia(cid_copy))

		var row := HBoxContainer.new()
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(row)

		# 冷却数字角标
		var cd_lbl := Label.new()
		cd_lbl.text = ""
		cd_lbl.visible = false
		cd_lbl.add_theme_font_size_override("font_size", 12)
		cd_lbl.add_theme_color_override("font_color", UiTokens.BRASS_BORDER_BRIGHT)
		cd_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cd_lbl)

		# 名称
		var name_lbl := Label.new()
		name_lbl.text = str(SHORT_NAMES.get(cid, GameState.get_character_label(cid)))
		name_lbl.add_theme_font_size_override("font_size", 15 if _is_mobile else 14)
		name_lbl.add_theme_color_override("font_color", UiTokens.PAPER_WHITE)
		UiTokens.apply_text_shadow(name_lbl, 0.85)
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_lbl)

		# PC 端当前在场三角标记 ◀
		var arrow := Label.new()
		arrow.text = "◀"
		arrow.visible = false
		arrow.add_theme_font_size_override("font_size", 11)
		arrow.add_theme_color_override("font_color", UiTokens.BRASS_BORDER_BRIGHT)
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(arrow)

		# PC 端象牙白方形键帽 [1] [2] [3]
		var cap := PanelContainer.new()
		cap.visible = not _is_mobile
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap.custom_minimum_size = Vector2(22.0, 22.0)
		var cap_lbl := Label.new()
		cap_lbl.text = str(i + 1)
		cap_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cap_lbl.add_theme_font_size_override("font_size", 12)
		cap_lbl.add_theme_color_override("font_color", UiTokens.KEYCAP_INK)
		cap_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap.add_child(cap_lbl)
		row.add_child(cap)

		# 右侧留白
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(6.0, 0.0)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pad)

		_panel_box.add_child(btn)
		# 每位角色槽位底部的独立微型血条（借鉴原神右侧队伍血条）
		var hp_bg := ColorRect.new()
		hp_bg.name = "MiniHpBg_" + cid
		hp_bg.anchor_left = 0.0
		hp_bg.anchor_right = 1.0
		hp_bg.anchor_top = 1.0
		hp_bg.anchor_bottom = 1.0
		hp_bg.offset_left = 8.0
		hp_bg.offset_right = -8.0
		hp_bg.offset_top = -5.0
		hp_bg.offset_bottom = -2.0
		hp_bg.color = Color(0.05, 0.05, 0.07, 0.72)
		hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_bg.visible = false
		btn.add_child(hp_bg)

		var hp_fill := ColorRect.new()
		hp_fill.name = "MiniHpFill_" + cid
		hp_fill.anchor_left = 0.0
		hp_fill.anchor_right = 1.0
		hp_fill.anchor_top = 0.0
		hp_fill.anchor_bottom = 1.0
		hp_fill.color = Color(0.46, 0.88, 0.34, 0.96)
		hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_bg.add_child(hp_fill)

		_slot_btns[cid] = btn
		_keycap_panels[cid] = cap
		_keycap_lbls[cid] = cap_lbl
		_active_arrows[cid] = arrow
		_cd_lbls[cid] = cd_lbl
		_hp_bgs[cid] = hp_bg
		_hp_fills[cid] = hp_fill


func _input(event: InputEvent) -> void:
	if _is_ui_blocked():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.alt_pressed:
			var idx := -1
			match ke.physical_keycode:
				KEY_1: idx = 0
				KEY_2: idx = 1
				KEY_3: idx = 2
			if idx >= 0 and idx < GameState.CHARACTER_IDS.size():
				_request_switch_with_inertia(GameState.CHARACTER_IDS[idx])
				get_viewport().set_input_as_handled()
		elif not ke.ctrl_pressed and ke.physical_keycode == KEY_Z:
			_cycle_next_character()
			get_viewport().set_input_as_handled()


func _cycle_next_character() -> void:
	var cur := GameState.selected_character_id
	var idx := GameState.CHARACTER_IDS.find(cur)
	var next_id: String = GameState.CHARACTER_IDS[(idx + 1) % GameState.CHARACTER_IDS.size()]
	_request_switch_with_inertia(next_id)


func _request_switch_with_inertia(target_id: String) -> bool:
	if _proto == null:
		return false
	# 独立血量守卫：禁止手动切至已倒地（0 HP）的角色
	var boss := _find_boss_plugin()
	if boss != null and boss.has_method("is_character_alive") and not bool(boss.call("is_character_alive", target_id)):
		var hud := _find_hud()
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "%s已倒地，等待休整或脱离战斗恢复！" % str(SHORT_NAMES.get(target_id, target_id)), 1.6)
		return false
	_proto.set_external_guards(_is_player_driving(), DialogueManager != null and DialogueManager.is_active)
	var saved_vel := Vector3.ZERO
	if _player is CharacterBody3D:
		saved_vel = (_player as CharacterBody3D).velocity
	var ok := _proto.request_switch(target_id)
	# 借鉴原神 PC 疾跑切人：无缝继承速度惯性，零停顿
	if ok and _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = saved_vel
	return ok


func _on_switch_completed(char_id: String, _latency_ms: float, _variant: String) -> void:
	_refresh_roster_ui()
	var hud := _find_hud()
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已切换：%s" % str(SHORT_NAMES.get(char_id, GameState.get_character_label(char_id))), 1.2)


func _on_switch_rejected(reason: String, _target_id: String) -> void:
	if reason == "in_vehicle" or reason == "in_dialogue":
		var hud := _find_hud()
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "驾车中无法切换主角" if reason == "in_vehicle" else "对话中无法切换主角", 1.2)


func _on_cooldown_updated(remaining: float, _total: float) -> void:
	var on_cd: bool = remaining > 0.02
	for cid_v in _slot_btns.keys():
		var cid: String = str(cid_v)
		var btn := _slot_btns[cid] as Button
		var cd := _cd_lbls.get(cid) as Label
		var is_other: bool = cid != GameState.selected_character_id
		if btn != null:
			btn.modulate.a = 0.62 if (on_cd and is_other) else 1.0
		if cd != null:
			var show_cd: bool = on_cd and is_other
			cd.visible = show_cd
			if show_cd:
				cd.text = "%.1f" % remaining


func _refresh_roster_ui() -> void:
	var active := GameState.selected_character_id
	_last_rendered_active = active
	for cid in GameState.CHARACTER_IDS:
		var btn := _slot_btns.get(cid) as Button
		if btn == null:
			continue
		var is_cur := (cid == active)
		if _is_mobile:
			# 手机端隐藏当前在场角色，仅展示后台 2 行
			btn.visible = not is_cur
		else:
			# PC 端固定展示全部 3 行 + 键帽 + ◀
			btn.visible = true

		var bg := UiTokens.GOLD_ACTIVE_BG if is_cur else UiTokens.INK_HUD_BG_SOFT
		var border := UiTokens.BRASS_BORDER_BRIGHT if is_cur else UiTokens.BRASS_BORDER
		var norm_sb := UiTokens.make_stylebox(bg, border, 10, 1, 4.0, 2.0)
		var hover_sb := UiTokens.make_stylebox(UiTokens.INK_HUD_BG, UiTokens.BRASS_BORDER_BRIGHT, 10, 1, 4.0, 2.0)
		var press_sb := UiTokens.make_stylebox(UiTokens.CYAN_TAP, UiTokens.BRASS_BORDER_BRIGHT, 10, 1, 4.0, 2.0)
		btn.add_theme_stylebox_override("normal", norm_sb)
		btn.add_theme_stylebox_override("hover", hover_sb)
		btn.add_theme_stylebox_override("pressed", press_sb)

		var arrow := _active_arrows.get(cid) as Label
		if arrow != null:
			arrow.visible = is_cur and not _is_mobile

		var cap := _keycap_panels.get(cid) as PanelContainer
		if cap != null:
			cap.add_theme_stylebox_override("panel", UiTokens.make_keycap_style(is_cur))
		var cap_lbl := _keycap_lbls.get(cid) as Label
		if cap_lbl != null:
			cap_lbl.add_theme_color_override("font_color", UiTokens.PAPER_WHITE if is_cur else UiTokens.KEYCAP_INK)


func _process(_delta: float) -> void:
	if _layer == null:
		return
	var blocked := _is_ui_blocked() or _is_player_driving()
	_layer.visible = not blocked
	if not _layer.visible:
		return
	if GameState.selected_character_id != _last_rendered_active:
		_refresh_roster_ui()
	_sync_party_mini_hp_bars()


func _find_boss_plugin() -> Node:
	if get_tree() == null or get_tree().current_scene == null:
		return null
	return get_tree().current_scene.find_child("QiaoxiWorldBossPlugin", true, false)


func _sync_party_mini_hp_bars() -> void:
	var boss := _find_boss_plugin()
	if boss == null or not boss.has_method("get_character_hp"):
		return
	var any_hurt := false
	for cid in GameState.CHARACTER_IDS:
		var ch := float(boss.call("get_character_hp", cid))
		var mx := float(boss.call("get_character_max_hp", cid))
		if ch < mx - 0.5:
			any_hurt = true
	var boss_fighting := int(boss.get("state")) in [1, 2, 3, 4, 5, 6]
	var show_bars := any_hurt or boss_fighting
	for cid in GameState.CHARACTER_IDS:
		var bg := _hp_bgs.get(cid) as ColorRect
		var fill := _hp_fills.get(cid) as ColorRect
		var btn := _slot_btns.get(cid) as Button
		if bg == null or fill == null:
			continue
		bg.visible = show_bars
		if show_bars:
			var ch := float(boss.call("get_character_hp", cid))
			var mx := maxf(1.0, float(boss.call("get_character_max_hp", cid)))
			var ratio := clampf(ch / mx, 0.0, 1.0)
			fill.anchor_right = ratio
			fill.color = Color(0.92, 0.28, 0.24, 0.96) if ratio < 0.30 else (Color(0.96, 0.74, 0.24, 0.96) if ratio < 0.55 else Color(0.46, 0.88, 0.34, 0.96))
			if btn != null and ch <= 0.5:
				btn.modulate.a = 0.38


func _is_player_driving() -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	if _player.get("is_in_vehicle") == true:
		return true
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("is_player_driving"):
		return bool(cur.call("is_player_driving"))
	return false


func _is_ui_blocked() -> bool:
	if get_tree() != null and get_tree().paused:
		return true
	if DialogueManager != null and DialogueManager.is_active:
		return true
	if _player != null and is_instance_valid(_player) and _player.get("is_photo_mode") == true:
		return true
	var hud := _find_hud()
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return true
	return false


func _find_hud() -> Node:
	if get_tree() == null:
		return null
	var cur := get_tree().current_scene
	if cur != null and cur.has_node("HUD"):
		return cur.get_node("HUD")
	return null
