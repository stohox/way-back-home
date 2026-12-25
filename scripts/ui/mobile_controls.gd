## 移动端仿手柄式虚拟控件（探索模式 + 生存战斗模式 + 可视化布局/大小自定义）
##
## 仅在 Android 平台（或显式开启触控模拟时）激活；桌面端默认禁用，零性能与输入干扰。
## 默认大尺寸内缩手柄布局（适配 16:9 / 20:9 / 全面屏，逻辑基准 1080p 高度）：
##   - 左下内缩区：240×240 圆形虚拟摇杆（全推自动轻跑）
##   - 右半屏空白区域：滑动控制视角（_unhandled_input 处理，不与按钮冲突）
##   - 右下扇形手柄区（ABXY + 肩键弧形，主按键 168px、副按键 112-124px）
##   - 支持进入「布局编辑器」单指拖拽移动任意按键、滑块调节大小(0.7x-1.6x)与透明度并持久化至 user://mobile_layout.cfg
extends CanvasLayer

signal layout_editor_closed()

const JOYSTICK_SIZE := 240.0
const KNOB_SIZE := 96.0
const JOYSTICK_RADIUS := 84.0
const LAYOUT_CFG_PATH := "user://mobile_layout.cfg"

@export var force_enable_for_test: bool = false

var _is_combat_mode: bool = false
var _is_vehicle_mode: bool = false
var _is_flight_mode: bool = false
var _is_editing_layout: bool = false
var _joystick_base: Panel = null
var _joystick_stick: Panel = null
var _joystick_vector: Vector2 = Vector2.ZERO
var _joystick_touch_idx: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _joystick_use_floating: bool = false
var _look_touch_idx: int = -1
var _look_last_pos: Vector2 = Vector2.ZERO
var _overlay_hidden: bool = false

## 容器分组与按钮引用
var _explore_group: Control = null
var _combat_group: Control = null
var _interact_button: Button = null
var _pause_button: Button = null
var _jump_btn: Button = null
var _crouch_btn: Button = null
var _vehicle_btn: Button = null
var _era_btn: Button = null
var _aim_explore_btn: Button = null
var _aim_combat_btn: Button = null
var _weapon_btn: Button = null
var _weapon_idx_hint: int = 0

## 可自定义控件注册表：{ id: { "node": Control, "name": String, "corner": String, "default_offset": Vector2, "size": Vector2, "offset": Vector2, "scale": float, "alpha": float } }
var _layout_items: Dictionary = {}
var _selected_id: String = "combat_attack"
var _drag_id: String = ""
var _drag_touch_idx: int = -1
var _drag_grab_delta: Vector2 = Vector2.ZERO

## 布局编辑器 UI
var _editor_backdrop: ColorRect = null
var _editor_panel: PanelContainer = null
var _editor_sel_label: Label = null
var _editor_size_slider: HSlider = null
var _editor_size_val: Label = null
var _editor_alpha_slider: HSlider = null
var _editor_alpha_val: Label = null
var _editor_mode_btn: Button = null
var _selection_ring: Panel = null
var _updating_sliders: bool = false


func _ready() -> void:
	add_to_group("mobile_controls")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.has_feature("android") and not force_enable_for_test:
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED
		return

	_build_ui()
	_load_layout_config()
	_apply_all_layouts()
	set_combat_mode(_is_combat_mode)


func set_combat_mode(enabled: bool) -> void:
	_is_combat_mode = enabled
	if _explore_group != null:
		_explore_group.visible = not enabled and not _overlay_hidden
	if _combat_group != null:
		_combat_group.visible = enabled and not _overlay_hidden
	_refresh_interact_style(_is_vehicle_mode)
	if _is_editing_layout:
		_select_default_for_current_mode()


func set_vehicle_mode(enabled: bool, _vehicle_type: String = "car") -> void:
	_is_vehicle_mode = enabled
	if _interact_button != null:
		_interact_button.text = "下车" if enabled else "交互"
		_refresh_interact_style(enabled)
	if _jump_btn != null:
		_jump_btn.text = "加速" if enabled else "跳跃"
	if _crouch_btn != null:
		_crouch_btn.text = "刹车" if enabled else "下蹲"
	if _aim_explore_btn != null:
		_aim_explore_btn.visible = not enabled
	if _vehicle_btn != null:
		_vehicle_btn.visible = true
		_vehicle_btn.text = "鸣笛" if enabled else "座驾"
	if not enabled:
		var veh := _get_active_vehicle()
		if veh != null:
			if veh.has_method("set_mobile_boost"):
				veh.call("set_mobile_boost", false)
			if veh.has_method("set_mobile_brake"):
				veh.call("set_mobile_brake", false)


func set_flight_mode(enabled: bool) -> void:
	_is_flight_mode = enabled
	if _jump_btn != null:
		_jump_btn.text = "上升" if enabled else ("加速" if _is_vehicle_mode else "跳跃")
	if _crouch_btn != null:
		_crouch_btn.text = "下降" if enabled else ("刹车" if _is_vehicle_mode else "下蹲")
	if not enabled:
		var p := _get_player()
		if p != null:
			p.set("mobile_fly_up", false)
			p.set("mobile_fly_down", false)


func _process(_delta: float) -> void:
	if not visible or _is_editing_layout:
		return
	var blocked := _is_overlay_blocking_touch()
	if blocked != _overlay_hidden:
		_overlay_hidden = blocked
		if _joystick_base != null:
			_joystick_base.visible = not blocked
		if _pause_button != null:
			_pause_button.visible = not blocked
		if _explore_group != null:
			_explore_group.visible = (not _is_combat_mode) and (not blocked)
		if _combat_group != null:
			_combat_group.visible = _is_combat_mode and (not blocked)
		if blocked:
			_reset_touch_state()


func _is_overlay_blocking_touch() -> bool:
	if get_tree().paused:
		return true
	if DialogueManager != null and DialogueManager.is_active:
		return true
	var cur := get_tree().current_scene
	if cur != null:
		var hud := cur.get_node_or_null("HUD")
		if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
			return true
	return false


func _reset_touch_state() -> void:
	_joystick_touch_idx = -1
	_look_touch_idx = -1
	_joystick_vector = Vector2.ZERO
	_joystick_use_floating = false
	if _joystick_stick != null:
		var center_off := (JOYSTICK_SIZE - KNOB_SIZE) * 0.5
		_joystick_stick.position = Vector2(center_off, center_off)
	var veh := _get_active_vehicle()
	if veh != null:
		if veh.has_method("set_mobile_boost"):
			veh.call("set_mobile_boost", false)
		if veh.has_method("set_mobile_brake"):
			veh.call("set_mobile_brake", false)


func _build_ui() -> void:
	var root := Control.new()
	root.name = "MobileRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_create_joystick(root)
	_create_pause_button(root)
	_create_explore_controls(root)
	_create_combat_controls(root)
	_create_layout_editor_ui(root)


func _register_layout_item(id: String, ctrl: Control, display_name: String, corner: String, default_center_offset: Vector2, ctrl_size: Vector2) -> void:
	ctrl.custom_minimum_size = ctrl_size
	ctrl.size = ctrl_size
	ctrl.pivot_offset = ctrl_size * 0.5
	_layout_items[id] = {
		"node": ctrl,
		"name": display_name,
		"corner": corner,
		"default_offset": default_center_offset,
		"size": ctrl_size,
		"offset": default_center_offset,
		"scale": 1.0,
		"alpha": 1.0,
	}


func _create_joystick(parent: Control) -> void:
	_joystick_base = Panel.new()
	_joystick_base.name = "JoystickBase"
	_joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_base.add_theme_stylebox_override("panel", _make_circle_style(Color(0.08, 0.09, 0.11, 0.36), Color(1.0, 1.0, 1.0, 0.34), 2, 120))
	parent.add_child(_joystick_base)
	_register_layout_item("joystick", _joystick_base, "移动摇杆", "BL", Vector2(256.0, -210.0), Vector2(JOYSTICK_SIZE, JOYSTICK_SIZE))

	_joystick_stick = Panel.new()
	_joystick_stick.name = "JoystickStick"
	_joystick_stick.size = Vector2(KNOB_SIZE, KNOB_SIZE)
	var center_off := (JOYSTICK_SIZE - KNOB_SIZE) * 0.5
	_joystick_stick.position = Vector2(center_off, center_off)
	_joystick_stick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_stick.add_theme_stylebox_override("panel", _make_circle_style(Color(0.95, 0.92, 0.84, 0.64), Color(1.0, 0.98, 0.92, 0.88), 2, 48))
	_joystick_base.add_child(_joystick_stick)


func _create_pause_button(parent: Control) -> void:
	_pause_button = _make_pill_btn("||", 92.0, 58.0, 24, Color(0.10, 0.11, 0.14, 0.68), Color(1.0, 1.0, 1.0, 0.45))
	_pause_button.name = "PauseButton"
	_pause_button.pressed.connect(_on_pause_pressed)
	parent.add_child(_pause_button)
	_register_layout_item("pause_btn", _pause_button, "暂停键", "TR", Vector2(-82.0, 54.0), Vector2(92.0, 58.0))


func _create_explore_controls(parent: Control) -> void:
	_explore_group = Control.new()
	_explore_group.name = "ExploreControls"
	_explore_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_explore_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_explore_group)

	# 手柄右拇指主位 (A): 交互（156px 大圆）
	_interact_button = _make_circle_btn("交互", 156.0, 30, Color(0.12, 0.13, 0.16, 0.38), Color(1.0, 1.0, 1.0, 0.30))
	_interact_button.pressed.connect(_on_interact_pressed)
	_explore_group.add_child(_interact_button)
	_register_layout_item("explore_interact", _interact_button, "交互", "BR", Vector2(-296.0, -212.0), Vector2(156.0, 156.0))

	# 左侧弧位 (X): 视角切换（步行切 1P/3P，驾驶载具切车内外视角）
	var view_btn := _make_circle_btn("视角", 112.0, 22, Color(0.10, 0.11, 0.14, 0.54), Color(1.0, 1.0, 1.0, 0.34))
	view_btn.pressed.connect(func():
		if _is_editing_layout:
			return
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("toggle_camera_mode"):
			veh.call("toggle_camera_mode")
			return
		var p := _get_player()
		if p != null and p.has_method("toggle_camera_mode"):
			p.call("toggle_camera_mode")
	)
	_explore_group.add_child(view_btn)
	_register_layout_item("explore_view", view_btn, "视角切换", "BR", Vector2(-462.0, -158.0), Vector2(112.0, 112.0))

	# 左上弧位 (Y): 凝视缩放 (切换)
	_aim_explore_btn = _make_circle_btn("凝视", 116.0, 22, Color(0.10, 0.11, 0.14, 0.54), Color(1.0, 1.0, 1.0, 0.34))
	_aim_explore_btn.toggle_mode = true
	_aim_explore_btn.toggled.connect(func(on: bool):
		if not _is_editing_layout:
			_set_player_focus_zoom(on)
	)
	_explore_group.add_child(_aim_explore_btn)
	_register_layout_item("explore_aim", _aim_explore_btn, "凝视缩放", "BR", Vector2(-446.0, -314.0), Vector2(116.0, 116.0))

	# 上方弧位 (RB): 跳跃 / 载具加速 / 飞行上升
	_jump_btn = _make_circle_btn("跳跃", 114.0, 22, Color(0.10, 0.11, 0.14, 0.54), Color(1.0, 1.0, 1.0, 0.34))
	_jump_btn.button_down.connect(func():
		if _is_editing_layout:
			return
		if _is_flight_mode:
			var pf := _get_player()
			if pf != null:
				pf.set("mobile_fly_up", true)
			return
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("set_mobile_boost"):
			veh.call("set_mobile_boost", true)
			return
		var p := _get_player()
		if p != null and p.has_method("try_jump"):
			p.call("try_jump")
	)
	_jump_btn.button_up.connect(func():
		var pf := _get_player()
		if pf != null:
			pf.set("mobile_fly_up", false)
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("set_mobile_boost"):
			veh.call("set_mobile_boost", false)
	)
	_explore_group.add_child(_jump_btn)
	_register_layout_item("explore_jump", _jump_btn, "跳跃 / 加速", "BR", Vector2(-286.0, -392.0), Vector2(114.0, 114.0))

	# 右侧弧位 (B): 下蹲 / 载具刹车与鸣笛 / 飞行下降
	_crouch_btn = _make_circle_btn("下蹲", 112.0, 22, Color(0.10, 0.11, 0.14, 0.54), Color(1.0, 1.0, 1.0, 0.34))
	_crouch_btn.button_down.connect(func():
		if _is_editing_layout:
			return
		if _is_flight_mode:
			var pf := _get_player()
			if pf != null:
				pf.set("mobile_fly_down", true)
			return
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("set_mobile_brake"):
			veh.call("set_mobile_brake", true)
			return
		_tap_key(KEY_C)
	)
	_crouch_btn.button_up.connect(func():
		var pf := _get_player()
		if pf != null:
			pf.set("mobile_fly_down", false)
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("set_mobile_brake"):
			veh.call("set_mobile_brake", false)
	)
	_explore_group.add_child(_crouch_btn)
	_register_layout_item("explore_crouch", _crouch_btn, "下蹲 / 刹车", "BR", Vector2(-124.0, -280.0), Vector2(112.0, 112.0))

	# 左手摇杆上方高频快捷双圆键：座驾召唤（驾驶时变鸣笛） + 时空穿越（2008↔2026）
	_vehicle_btn = _make_circle_btn("座驾", 104.0, 22, Color(0.08, 0.24, 0.30, 0.68), Color(0.45, 0.90, 1.0, 0.78))
	_vehicle_btn.pressed.connect(func():
		if _is_editing_layout:
			return
		if _is_vehicle_mode:
			var veh := _get_active_vehicle()
			if veh != null and veh.has_method("honk"):
				veh.call("honk")
			else:
				_tap_key(KEY_H)
			return
		var cur := get_tree().current_scene
		var hud := cur.get_node_or_null("HUD") if cur != null else null
		if hud != null and hud.has_method("open_vehicle_picker"):
			hud.call("open_vehicle_picker")
	)
	_explore_group.add_child(_vehicle_btn)
	_register_layout_item("explore_vehicle", _vehicle_btn, "召唤座驾 / 鸣笛", "BL", Vector2(150.0, -392.0), Vector2(104.0, 104.0))

	_era_btn = _make_circle_btn("时空", 104.0, 22, Color(0.36, 0.26, 0.08, 0.68), Color(1.0, 0.86, 0.42, 0.80))
	_era_btn.pressed.connect(func():
		if not _is_editing_layout:
			_tap_key(KEY_T)
	)
	_explore_group.add_child(_era_btn)
	_register_layout_item("explore_era", _era_btn, "时空穿越", "BL", Vector2(284.0, -392.0), Vector2(104.0, 104.0))

	# 右上胶囊快捷栏（地图 / 飞行 / 鸟瞰 / 背包 / 天色 / 拍照）
	var top_bar := HBoxContainer.new()
	top_bar.alignment = BoxContainer.ALIGNMENT_END
	top_bar.add_theme_constant_override("separation", 8)
	_explore_group.add_child(top_bar)
	for item in [["地图", KEY_M], ["飞行", KEY_F], ["鸟瞰", KEY_N], ["背包", KEY_B], ["天色", KEY_G], ["拍照", KEY_P]]:
		var b := _make_pill_btn(str(item[0]), 82.0, 52.0, 19, Color(0.10, 0.11, 0.14, 0.60), Color(1.0, 1.0, 1.0, 0.35))
		var kc: Key = item[1]
		b.pressed.connect(func():
			if not _is_editing_layout:
				_tap_key(kc)
		)
		top_bar.add_child(b)
	_register_layout_item("explore_top_bar", top_bar, "顶部快捷栏", "TR", Vector2(-416.0, 54.0), Vector2(532.0, 52.0))


func _create_combat_controls(parent: Control) -> void:
	_combat_group = Control.new()
	_combat_group.name = "CombatControls"
	_combat_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_combat_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_group.visible = false
	parent.add_child(_combat_group)

	# 手柄右拇指主位 (A / RT): 攻击 / 开火（168px 大圆）
	var fire_btn := _make_circle_btn("攻击", 168.0, 32, Color(0.46, 0.14, 0.12, 0.68), Color(1.0, 0.65, 0.45, 0.82))
	fire_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("attack")
	)
	_combat_group.add_child(fire_btn)
	_register_layout_item("combat_attack", fire_btn, "攻击 / 开火", "BR", Vector2(-296.0, -218.0), Vector2(168.0, 168.0))

	# 左下弧位 (B): 紧急闪避推开
	var evade_btn := _make_circle_btn("闪避", 120.0, 24, Color(0.10, 0.24, 0.28, 0.64), Color(0.45, 0.92, 1.0, 0.72))
	evade_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("evade")
	)
	_combat_group.add_child(evade_btn)
	_register_layout_item("combat_evade", evade_btn, "闪避推开", "BR", Vector2(-476.0, -158.0), Vector2(120.0, 120.0))

	# 左上弧位 (X): 凝视瞄准（切换）
	_aim_combat_btn = _make_circle_btn("瞄准", 120.0, 24, Color(0.12, 0.13, 0.16, 0.60), Color(1.0, 1.0, 1.0, 0.42))
	_aim_combat_btn.toggle_mode = true
	_aim_combat_btn.toggled.connect(func(on: bool):
		if not _is_editing_layout:
			_set_player_focus_zoom(on)
	)
	_combat_group.add_child(_aim_combat_btn)
	_register_layout_item("combat_aim", _aim_combat_btn, "瞄准缩放", "BR", Vector2(-464.0, -314.0), Vector2(120.0, 120.0))

	# 顶部弧位 (Y): 2008 时空闪切
	var chrono_btn := _make_circle_btn("闪切", 124.0, 24, Color(0.38, 0.28, 0.08, 0.68), Color(1.0, 0.86, 0.38, 0.82))
	chrono_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("chrono")
	)
	_combat_group.add_child(chrono_btn)
	_register_layout_item("combat_chrono", chrono_btn, "2008 时空闪切", "BR", Vector2(-294.0, -398.0), Vector2(124.0, 124.0))

	# 右肩弧位 (R1 / R2): 换弹 & 切枪
	var reload_btn := _make_circle_btn("换弹", 106.0, 21, Color(0.12, 0.13, 0.16, 0.58), Color(1.0, 1.0, 1.0, 0.38))
	reload_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("reload")
	)
	_combat_group.add_child(reload_btn)
	_register_layout_item("combat_reload", reload_btn, "换弹", "BR", Vector2(-128.0, -338.0), Vector2(106.0, 106.0))

	_weapon_btn = _make_circle_btn("切枪", 106.0, 21, Color(0.12, 0.13, 0.16, 0.58), Color(1.0, 1.0, 1.0, 0.38))
	_weapon_btn.pressed.connect(func():
		if not _is_editing_layout:
			_on_switch_weapon_pressed()
	)
	_combat_group.add_child(_weapon_btn)
	_register_layout_item("combat_weapon", _weapon_btn, "切枪 / 撬棍", "BR", Vector2(-118.0, -198.0), Vector2(106.0, 106.0))

	# 补齐只狼式对抗与生存技能按键：弹刀 / 重劈 / 喝药 / 燃爆 / 战意 / 锁定
	var deflect_btn := _make_circle_btn("弹刀", 118.0, 24, Color(0.42, 0.30, 0.08, 0.72), Color(1.0, 0.88, 0.42, 0.90))
	deflect_btn.button_down.connect(func():
		if not _is_editing_layout:
			_set_combat_deflect(true)
	)
	deflect_btn.button_up.connect(func():
		_set_combat_deflect(false)
	)
	_combat_group.add_child(deflect_btn)
	_register_layout_item("combat_deflect", deflect_btn, "瞬时弹刀", "BR", Vector2(-620.0, -210.0), Vector2(118.0, 118.0))

	var heavy_btn := _make_circle_btn("重劈", 104.0, 21, Color(0.44, 0.18, 0.10, 0.68), Color(1.0, 0.64, 0.34, 0.80))
	heavy_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("heavy")
	)
	_combat_group.add_child(heavy_btn)
	_register_layout_item("combat_heavy", heavy_btn, "重劈", "BR", Vector2(-606.0, -346.0), Vector2(104.0, 104.0))

	var heal_btn := _make_circle_btn("喝药", 100.0, 21, Color(0.10, 0.36, 0.22, 0.70), Color(0.50, 0.96, 0.66, 0.82))
	heal_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("heal")
	)
	_combat_group.add_child(heal_btn)
	_register_layout_item("combat_heal", heal_btn, "喝药回血", "BL", Vector2(124.0, -396.0), Vector2(100.0, 100.0))

	var bomb_btn := _make_circle_btn("燃爆", 100.0, 21, Color(0.44, 0.22, 0.08, 0.70), Color(1.0, 0.66, 0.28, 0.82))
	bomb_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("firebomb")
	)
	_combat_group.add_child(bomb_btn)
	_register_layout_item("combat_firebomb", bomb_btn, "燃爆瓶", "BL", Vector2(246.0, -396.0), Vector2(100.0, 100.0))

	var fury_btn := _make_circle_btn("战意", 100.0, 21, Color(0.48, 0.10, 0.24, 0.72), Color(1.0, 0.46, 0.62, 0.86))
	fury_btn.pressed.connect(func():
		if not _is_editing_layout:
			_combat_action("fury")
	)
	_combat_group.add_child(fury_btn)
	_register_layout_item("combat_fury", fury_btn, "战意爆发", "BL", Vector2(368.0, -396.0), Vector2(100.0, 100.0))

	var lock_btn := _make_pill_btn("锁定", 96.0, 56.0, 20, Color(0.14, 0.18, 0.26, 0.68), Color(0.68, 0.88, 1.0, 0.62))
	lock_btn.pressed.connect(func():
		if not _is_editing_layout:
			_toggle_combat_lock()
	)
	_combat_group.add_child(lock_btn)
	_register_layout_item("combat_lock_btn", lock_btn, "锁定目标", "TR", Vector2(-314.0, 54.0), Vector2(96.0, 56.0))

	# 右上胶囊栏: 1P/3P 视角
	var view_btn := _make_pill_btn("1P/3P", 108.0, 56.0, 20, Color(0.10, 0.11, 0.14, 0.60), Color(1.0, 1.0, 1.0, 0.35))
	view_btn.pressed.connect(func():
		if _is_editing_layout:
			return
		var p := _get_player()
		if p != null and p.has_method("toggle_camera_mode"):
			p.call("toggle_camera_mode")
	)
	_combat_group.add_child(view_btn)
	_register_layout_item("combat_view_btn", view_btn, "1P/3P 视角", "TR", Vector2(-198.0, 54.0), Vector2(108.0, 56.0))


func _create_layout_editor_ui(parent: Control) -> void:
	_editor_backdrop = ColorRect.new()
	_editor_backdrop.name = "LayoutEditorBackdrop"
	_editor_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_editor_backdrop.color = Color(0.02, 0.03, 0.05, 0.45)
	_editor_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editor_backdrop.visible = false
	parent.add_child(_editor_backdrop)

	_selection_ring = Panel.new()
	_selection_ring.name = "SelectionRing"
	_selection_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_selection_ring.visible = false
	_selection_ring.add_theme_stylebox_override("panel", _make_circle_style(Color(1.0, 0.85, 0.25, 0.10), Color(1.0, 0.88, 0.25, 0.96), 3, 24))
	parent.add_child(_selection_ring)

	_editor_panel = PanelContainer.new()
	_editor_panel.name = "LayoutEditorPanel"
	_editor_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_editor_panel.offset_left = -360.0
	_editor_panel.offset_top = 18.0
	_editor_panel.offset_right = 360.0
	_editor_panel.offset_bottom = 228.0
	_editor_panel.visible = false
	parent.add_child(_editor_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_editor_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "自定义触控布局（直接拖动按钮调整位置 · 点击选中调大小）"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
	vbox.add_child(title)

	_editor_sel_label = Label.new()
	_editor_sel_label.text = "当前选中：移动摇杆"
	_editor_sel_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_editor_sel_label.add_theme_font_size_override("font_size", 16)
	vbox.add_child(_editor_sel_label)

	var row_size := HBoxContainer.new()
	row_size.add_theme_constant_override("separation", 12)
	vbox.add_child(row_size)
	var lbl_s := Label.new()
	lbl_s.text = "按键大小"
	lbl_s.custom_minimum_size = Vector2(90, 0)
	row_size.add_child(lbl_s)
	_editor_size_slider = HSlider.new()
	_editor_size_slider.min_value = 0.70
	_editor_size_slider.max_value = 1.60
	_editor_size_slider.step = 0.05
	_editor_size_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_size_slider.value_changed.connect(_on_editor_size_changed)
	row_size.add_child(_editor_size_slider)
	_editor_size_val = Label.new()
	_editor_size_val.text = "1.00x"
	_editor_size_val.custom_minimum_size = Vector2(64, 0)
	row_size.add_child(_editor_size_val)

	var row_alpha := HBoxContainer.new()
	row_alpha.add_theme_constant_override("separation", 12)
	vbox.add_child(row_alpha)
	var lbl_a := Label.new()
	lbl_a.text = "透明度"
	lbl_a.custom_minimum_size = Vector2(90, 0)
	row_alpha.add_child(lbl_a)
	_editor_alpha_slider = HSlider.new()
	_editor_alpha_slider.min_value = 0.35
	_editor_alpha_slider.max_value = 1.00
	_editor_alpha_slider.step = 0.05
	_editor_alpha_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_alpha_slider.value_changed.connect(_on_editor_alpha_changed)
	row_alpha.add_child(_editor_alpha_slider)
	_editor_alpha_val = Label.new()
	_editor_alpha_val.text = "100%"
	_editor_alpha_val.custom_minimum_size = Vector2(64, 0)
	row_alpha.add_child(_editor_alpha_val)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vbox.add_child(btn_row)

	_editor_mode_btn = Button.new()
	_editor_mode_btn.text = "切换探索/战斗预览"
	_editor_mode_btn.custom_minimum_size = Vector2(180, 42)
	_editor_mode_btn.pressed.connect(func():
		set_combat_mode(not _is_combat_mode)
	)
	btn_row.add_child(_editor_mode_btn)

	var reset_btn := Button.new()
	reset_btn.text = "恢复默认"
	reset_btn.custom_minimum_size = Vector2(130, 42)
	reset_btn.pressed.connect(reset_layout_to_defaults)
	btn_row.add_child(reset_btn)

	var done_btn := Button.new()
	done_btn.text = "保存并退出"
	done_btn.custom_minimum_size = Vector2(150, 42)
	done_btn.pressed.connect(func():
		save_layout_config()
		exit_layout_editor()
	)
	btn_row.add_child(done_btn)


func enter_layout_editor() -> void:
	visible = true
	_is_editing_layout = true
	_drag_id = ""
	_drag_touch_idx = -1
	_editor_backdrop.visible = true
	_editor_panel.visible = true
	_select_default_for_current_mode()


func exit_layout_editor() -> void:
	_is_editing_layout = false
	_drag_id = ""
	_drag_touch_idx = -1
	_editor_backdrop.visible = false
	_editor_panel.visible = false
	_selection_ring.visible = false
	layout_editor_closed.emit()


func reset_layout_to_defaults() -> void:
	for id in _layout_items:
		var item: Dictionary = _layout_items[id]
		item["offset"] = item["default_offset"]
		item["scale"] = 1.0
		item["alpha"] = 1.0
	_apply_all_layouts()
	_select_item(_selected_id)
	save_layout_config()


func save_layout_config() -> void:
	var cfg := ConfigFile.new()
	for id in _layout_items:
		var item: Dictionary = _layout_items[id]
		cfg.set_value(id, "offset", item["offset"])
		cfg.set_value(id, "scale", item["scale"])
		cfg.set_value(id, "alpha", item["alpha"])
	cfg.save(LAYOUT_CFG_PATH)


func _load_layout_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(LAYOUT_CFG_PATH) != OK:
		return
	for id in _layout_items:
		if not cfg.has_section(id):
			continue
		var item: Dictionary = _layout_items[id]
		item["offset"] = cfg.get_value(id, "offset", item["default_offset"])
		item["scale"] = clampf(float(cfg.get_value(id, "scale", 1.0)), 0.70, 1.60)
		item["alpha"] = clampf(float(cfg.get_value(id, "alpha", 1.0)), 0.35, 1.00)


func _apply_all_layouts() -> void:
	for id in _layout_items:
		_apply_single_layout(id)


func _apply_single_layout(id: String) -> void:
	if not _layout_items.has(id):
		return
	var item: Dictionary = _layout_items[id]
	var ctrl: Control = item["node"]
	if ctrl == null or not is_instance_valid(ctrl):
		return
	var sz: Vector2 = item["size"]
	var off: Vector2 = item["offset"]
	var sc: float = float(item["scale"])
	var al: float = float(item["alpha"])
	var corner: String = str(item["corner"])

	var safe := PlatformProfile.get_safe_insets()
	var safe_dx := 0.0
	var safe_dy := 0.0
	if corner == "BL":
		ctrl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		safe_dx = float(safe.get("left", 0.0))
	elif corner == "TR":
		ctrl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		safe_dx = -float(safe.get("right", 0.0))
		safe_dy = float(safe.get("top", 0.0))
	else:
		ctrl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		safe_dx = -float(safe.get("right", 0.0))

	ctrl.offset_left = off.x + safe_dx - sz.x * 0.5
	ctrl.offset_right = off.x + safe_dx + sz.x * 0.5
	ctrl.offset_top = off.y + safe_dy - sz.y * 0.5
	ctrl.offset_bottom = off.y + safe_dy + sz.y * 0.5
	ctrl.pivot_offset = sz * 0.5
	ctrl.scale = Vector2(sc, sc)
	ctrl.modulate.a = al

	if id == _selected_id and _is_editing_layout:
		_update_selection_ring()


func _select_default_for_current_mode() -> void:
	if _is_combat_mode:
		_select_item("combat_attack")
	else:
		_select_item("explore_interact")


func _select_item(id: String) -> void:
	if not _layout_items.has(id):
		return
	_selected_id = id
	var item: Dictionary = _layout_items[id]
	if _editor_sel_label != null:
		_editor_sel_label.text = "当前选中：%s" % str(item["name"])
	_updating_sliders = true
	if _editor_size_slider != null:
		_editor_size_slider.value = float(item["scale"])
	if _editor_size_val != null:
		_editor_size_val.text = "%.2fx" % float(item["scale"])
	if _editor_alpha_slider != null:
		_editor_alpha_slider.value = float(item["alpha"])
	if _editor_alpha_val != null:
		_editor_alpha_val.text = "%d%%" % int(roundf(float(item["alpha"]) * 100.0))
	_updating_sliders = false
	_update_selection_ring()


func _update_selection_ring() -> void:
	if _selection_ring == null or not _layout_items.has(_selected_id):
		return
	var item: Dictionary = _layout_items[_selected_id]
	var ctrl: Control = item["node"]
	if ctrl == null or not ctrl.is_visible_in_tree():
		_selection_ring.visible = false
		return
	var sc: float = float(item["scale"])
	var scaled_sz: Vector2 = Vector2(item["size"]) * sc + Vector2(14.0, 14.0)
	var center := ctrl.global_position + Vector2(item["size"]) * 0.5
	_selection_ring.size = scaled_sz
	_selection_ring.global_position = center - scaled_sz * 0.5
	_selection_ring.visible = true


func _on_editor_size_changed(val: float) -> void:
	if _updating_sliders or not _layout_items.has(_selected_id):
		return
	_layout_items[_selected_id]["scale"] = val
	_editor_size_val.text = "%.2fx" % val
	_apply_single_layout(_selected_id)


func _on_editor_alpha_changed(val: float) -> void:
	if _updating_sliders or not _layout_items.has(_selected_id):
		return
	_layout_items[_selected_id]["alpha"] = val
	_editor_alpha_val.text = "%d%%" % int(roundf(val * 100.0))
	_apply_single_layout(_selected_id)


func _make_circle_btn(txt: String, diameter: float, font_sz: int, bg_col: Color, border_col: Color) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(diameter, diameter)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.98, 0.96, 0.92, 0.96))
	var r := int(diameter * 0.5)
	btn.add_theme_stylebox_override("normal", _make_circle_style(bg_col, border_col, 2, r))
	btn.add_theme_stylebox_override("hover", _make_circle_style(bg_col.lightened(0.12), border_col, 2, r))
	btn.add_theme_stylebox_override("pressed", _make_circle_style(bg_col.lightened(0.24), Color(1.0, 0.92, 0.60, 0.95), 3, r))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _make_pill_btn(txt: String, w: float, h: float, font_sz: int, bg_col: Color, border_col: Color) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(w, h)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.96, 0.95, 0.90, 0.95))
	var r := int(h * 0.5)
	btn.add_theme_stylebox_override("normal", _make_circle_style(bg_col, border_col, 2, r))
	btn.add_theme_stylebox_override("hover", _make_circle_style(bg_col.lightened(0.12), border_col, 2, r))
	btn.add_theme_stylebox_override("pressed", _make_circle_style(bg_col.lightened(0.22), Color(1.0, 0.92, 0.60, 0.90), 2, r))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _make_circle_style(bg_col: Color, border_col: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _refresh_interact_style(active: bool) -> void:
	if _interact_button == null:
		return
	var r := 78
	if active:
		_interact_button.add_theme_stylebox_override("normal", _make_circle_style(Color(0.68, 0.48, 0.12, 0.88), Color(1.0, 0.90, 0.45, 0.98), 3, r))
		_interact_button.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88, 1.0))
	else:
		_interact_button.add_theme_stylebox_override("normal", _make_circle_style(Color(0.12, 0.13, 0.16, 0.36), Color(1.0, 1.0, 1.0, 0.26), 2, r))
		_interact_button.add_theme_color_override("font_color", Color(0.88, 0.88, 0.84, 0.68))


func _input(event: InputEvent) -> void:
	if not visible or not _is_editing_layout:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_handle_editor_pointer(st.index, st.pressed, st.position, false)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_handle_editor_pointer(sd.index, true, sd.position, true)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_handle_editor_pointer(99, mb.pressed, mb.position, false)
	elif event is InputEventMouseMotion and _drag_touch_idx == 99:
		var mm := event as InputEventMouseMotion
		_handle_editor_pointer(99, true, mm.position, true)


func _handle_editor_pointer(idx: int, pressed: bool, pos: Vector2, is_drag: bool) -> void:
	if _editor_panel != null and _editor_panel.visible and _editor_panel.get_global_rect().has_point(pos) and not is_drag:
		return
	if not pressed:
		if idx == _drag_touch_idx:
			_drag_touch_idx = -1
			_drag_id = ""
		return
	if not is_drag:
		var hit_id := _hit_test_layout_item(pos)
		if not hit_id.is_empty():
			_select_item(hit_id)
			_drag_id = hit_id
			_drag_touch_idx = idx
			var item: Dictionary = _layout_items[hit_id]
			var ctrl: Control = item["node"]
			var center := ctrl.global_position + Vector2(item["size"]) * 0.5
			_drag_grab_delta = center - pos
			get_viewport().set_input_as_handled()
	elif idx == _drag_touch_idx and not _drag_id.is_empty():
		_move_layout_item_to_screen_pos(_drag_id, pos + _drag_grab_delta)
		get_viewport().set_input_as_handled()


func _hit_test_layout_item(pos: Vector2) -> String:
	for id in _layout_items:
		var item: Dictionary = _layout_items[id]
		var ctrl: Control = item["node"]
		if ctrl == null or not ctrl.is_visible_in_tree():
			continue
		var sc: float = float(item["scale"])
		var sz: Vector2 = Vector2(item["size"]) * sc
		var center := ctrl.global_position + Vector2(item["size"]) * 0.5
		var rect := Rect2(center - sz * 0.5, sz)
		if rect.has_point(pos):
			return id
	return ""


func _move_layout_item_to_screen_pos(id: String, target_center: Vector2) -> void:
	var item: Dictionary = _layout_items[id]
	var vp := get_viewport().get_visible_rect().size
	var sc: float = float(item["scale"])
	var half: Vector2 = Vector2(item["size"]) * sc * 0.5
	var clamped := Vector2(
		clampf(target_center.x, half.x + 12.0, vp.x - half.x - 12.0),
		clampf(target_center.y, half.y + 12.0, vp.y - half.y - 12.0)
	)
	var corner: String = str(item["corner"])
	var new_off := Vector2.ZERO
	if corner == "BL":
		new_off = Vector2(clamped.x, clamped.y - vp.y)
	elif corner == "TR":
		new_off = Vector2(clamped.x - vp.x, clamped.y)
	else:
		new_off = Vector2(clamped.x - vp.x, clamped.y - vp.y)
	item["offset"] = new_off
	_apply_single_layout(id)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _is_editing_layout or _overlay_hidden:
		return
	if event is InputEventScreenTouch:
		_handle_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_handle_drag(event as InputEventScreenDrag)


func _handle_touch(event: InputEventScreenTouch) -> void:
	var vp_w := get_viewport().get_visible_rect().size.x
	if event.pressed:
		if _joystick_touch_idx == -1 and event.position.x < vp_w * 0.45:
			_joystick_touch_idx = event.index
			var base_center := _joystick_base.global_position + _joystick_base.size * 0.5 if _joystick_base != null else event.position
			var joy_scale := float(_layout_items.get("joystick", {}).get("scale", 1.0))
			# 若落点靠近固定摇杆则沿用底座中心，若落在左半屏其他舒适区域则启用动态落点原点，告别误触猛冲
			if event.position.distance_to(base_center) <= JOYSTICK_RADIUS * joy_scale * 1.45:
				_joystick_use_floating = false
				_joystick_origin = base_center
			else:
				_joystick_use_floating = true
				_joystick_origin = event.position
			_update_joystick(event.position)
		elif _look_touch_idx == -1 and event.position.x >= vp_w * 0.45:
			_look_touch_idx = event.index
			_look_last_pos = event.position
	else:
		if event.index == _joystick_touch_idx:
			_joystick_touch_idx = -1
			_joystick_vector = Vector2.ZERO
			_joystick_use_floating = false
			if _joystick_stick != null:
				var center_off := (JOYSTICK_SIZE - KNOB_SIZE) * 0.5
				_joystick_stick.position = Vector2(center_off, center_off)
		elif event.index == _look_touch_idx:
			_look_touch_idx = -1


func _handle_drag(event: InputEventScreenDrag) -> void:
	if event.index == _joystick_touch_idx:
		_update_joystick(event.position)
	elif event.index == _look_touch_idx:
		var look_delta := event.position - _look_last_pos
		_look_last_pos = event.position
		var veh := _get_active_vehicle()
		if veh != null and veh.has_method("handle_mobile_look"):
			veh.call("handle_mobile_look", look_delta * 1.45)
			return
		var p := _get_player()
		if p != null and p.has_method("_handle_mobile_look"):
			p.call("_handle_mobile_look", look_delta * 1.45)


func _update_joystick(touch_pos: Vector2) -> void:
	if _joystick_base == null or _joystick_stick == null:
		return
	var joy_scale := float(_layout_items.get("joystick", {}).get("scale", 1.0))
	var origin := _joystick_origin if _joystick_use_floating else (_joystick_base.global_position + _joystick_base.size * 0.5)
	var delta := (touch_pos - origin) / maxf(0.5, joy_scale)
	if delta.length() > JOYSTICK_RADIUS:
		delta = delta.normalized() * JOYSTICK_RADIUS
	var norm_vec := delta / JOYSTICK_RADIUS
	_joystick_vector = Vector2.ZERO if norm_vec.length() < 0.10 else norm_vec
	var center_off := (JOYSTICK_SIZE - KNOB_SIZE) * 0.5
	_joystick_stick.position = Vector2(center_off, center_off) + delta


func get_joystick_vector() -> Vector2:
	return _joystick_vector


func show_interact_button() -> void:
	_refresh_interact_style(true)


func hide_interact_button() -> void:
	_refresh_interact_style(false)


func _get_player() -> Node:
	return get_tree().get_first_node_in_group("player")


func _get_active_vehicle() -> Node:
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v.get("is_occupied") == true:
			return v
	return null


func _set_player_focus_zoom(on: bool) -> void:
	var scene := get_tree().current_scene
	if _is_combat_mode and scene != null:
		var cc := scene.get_node_or_null("CombatComponent")
		if cc != null and cc.has_method("get_active_weapon") and cc.has_method("set_melee_guard"):
			var w: WeaponConfig = cc.call("get_active_weapon")
			if w != null and w.kind == WeaponConfig.WeaponKind.MELEE:
				cc.call("set_melee_guard", on)
				return
	var p := _get_player()
	if p != null:
		p.set("mobile_focus_zoom", on)


func _combat_action(action_name: String) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var cc := scene.get_node_or_null("CombatComponent")
	if cc != null and cc.has_method("buffer_action"):
		cc.call("buffer_action", action_name)


func _set_combat_deflect(active: bool) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var cc := scene.get_node_or_null("CombatComponent")
	if cc != null and cc.has_method("set_melee_guard"):
		cc.call("set_melee_guard", active, true)


func _toggle_combat_lock() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var cc := scene.get_node_or_null("CombatComponent")
	if cc != null and cc.has_method("toggle_lock_on"):
		cc.call("toggle_lock_on")


func _on_switch_weapon_pressed() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var cc := scene.get_node_or_null("CombatComponent")
	if cc != null and cc.has_method("switch_weapon"):
		var count: int = cc.weapons.size() if "weapons" in cc and cc.weapons.size() > 0 else 2
		_weapon_idx_hint = (_weapon_idx_hint + 1) % count
		cc.call("switch_weapon", _weapon_idx_hint)


func _tap_key(key_code: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key_code
	ev.keycode = key_code
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	var ev_up := InputEventKey.new()
	ev_up.physical_keycode = key_code
	ev_up.keycode = key_code
	ev_up.pressed = false
	Input.parse_input_event(ev_up)


func _dispatch_action_tap(action_name: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action_name
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	var ev_up := InputEventAction.new()
	ev_up.action = action_name
	ev_up.pressed = false
	Input.parse_input_event(ev_up)


func _on_interact_pressed() -> void:
	if _is_editing_layout:
		return
	var veh := _get_active_vehicle()
	if veh != null and veh.has_method("dismount_driver"):
		veh.call("dismount_driver")
		return
	var p := _get_player()
	if p != null and p.has_method("_trigger_pending_object"):
		p.call("_trigger_pending_object")
		return
	_dispatch_action_tap("interact")


func _on_pause_pressed() -> void:
	if _is_editing_layout:
		return
	# 优先直接调用当前场景的 PauseMenu（避免 Input.action_press 无法触发 _unhandled_input）
	var scene := get_tree().current_scene
	if scene != null:
		var pm := scene.get_node_or_null("PauseMenu")
		if pm != null and pm.has_method("handle_pause_request"):
			pm.call("handle_pause_request")
			return
	var tree_pm := get_tree().root.get_node_or_null("PauseMenu")
	if tree_pm != null and tree_pm.has_method("handle_pause_request"):
		tree_pm.call("handle_pause_request")
		return
	_dispatch_action_tap("pause")
