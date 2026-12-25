## 战斗模式专属 HUD（动态收束准星、部位命中反馈、生命/弹药/双技能冷却、波次与结算覆层）
class_name CombatHUD
extends CanvasLayer

signal restart_requested()
signal restart_boss_checkpoint_requested()
signal exit_to_menu_requested()

const SERIF_FONT_PATH := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"
const BRUSH_FONT_PATH := "res://assets/fonts/STXingkai.ttf"

var _serif_font: Font = null
var _brush_font: Font = null

var _root: Control = null
var _crosshair_bars: Array[ColorRect] = []
var _hitmarker: Label = null
var _hitmarker_timer: float = 0.0
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _stamina_bar: ProgressBar = null
var _flask_label: Label = null
var _weapon_label: Label = null
var _ammo_label: Label = null
var _reload_bar: ProgressBar = null
var _evade_label: Label = null
var _chrono_label: Label = null
var _firebomb_label: Label = null
var _fury_label: Label = null
var _fury_vignette: ColorRect = null
var _wave_label: Label = null
var _callout_label: Label = null
var _callout_timer: float = 0.0
var _hurt_vignette: ColorRect = null
var _hurt_alpha: float = 0.0
var _chrono_vignette: ColorRect = null
var _result_panel: PanelContainer = null
var _result_title: Label = null
var _result_stats: Label = null
var _btn_retry_boss: Button = null
var _combat_comp: CombatComponent = null
var _combat_director: CombatDirector = null

## 3A 电影级 Boss 登场横幅、血条、书法「危」字与目标锁定菱形
var _boss_panel: VBoxContainer = null
var _boss_name_label: Label = null
var _boss_hp_trail_bar: ProgressBar = null
var _boss_hp_bar: ProgressBar = null
var _boss_posture_bar: ProgressBar = null
var _boss_posture_label: Label = null
var _intro_banner: Control = null
var _intro_title_label: Label = null
var _intro_sub_label: Label = null
var _intro_timer: float = 0.0
var _danger_root: Control = null
var _danger_label: Label = null
var _danger_timer: float = 0.0
var _danger_max_time: float = 0.70
var _lock_marker: Label = null
var _boss_hp_trail_target: float = 1.0
var _boss_bound: EliteBossEnemy = null


func _ready() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(SERIF_FONT_PATH):
		_serif_font = load(SERIF_FONT_PATH) as Font
	if ResourceLoader.exists(BRUSH_FONT_PATH):
		_brush_font = load(BRUSH_FONT_PATH) as Font
	_build_ui()


func bind_combat(comp: CombatComponent, director: CombatDirector) -> void:
	_combat_comp = comp
	_combat_director = director
	comp.weapon_changed.connect(_on_weapon_changed)
	comp.ammo_changed.connect(_on_ammo_changed)
	comp.reload_progress.connect(_on_reload_progress)
	comp.hit_confirmed.connect(_on_hit_confirmed)
	comp.skill_state_changed.connect(_on_skill_state_changed)
	comp.extra_skill_state_changed.connect(_on_extra_skill_state_changed)
	comp.stamina_flask_changed.connect(_on_stamina_flask_changed)
	comp.combat_callout.connect(_on_callout)
	comp.player_damaged.connect(_on_player_damaged)
	comp.player_died.connect(_on_player_died)
	comp.chrono_phase_changed.connect(_on_chrono_phase_changed)
	comp.fury_phase_changed.connect(_on_fury_phase_changed)

	director.wave_started.connect(_on_wave_started)
	director.wave_cleared.connect(_on_wave_cleared)
	director.boss_prep_started.connect(_on_boss_prep_started)
	director.boss_spawned.connect(_on_boss_spawned)
	director.boss_defeated.connect(_on_boss_defeated)
	director.all_waves_victory.connect(_on_all_waves_victory)
	director.enemy_count_changed.connect(_on_enemy_count_changed)

	if director.boss_enemy != null:
		_bind_boss_signals(director.boss_enemy)

	_on_weapon_changed(comp.get_active_weapon(), comp.mag_ammo, comp.reserve_ammo)
	_on_player_damaged(0.0, comp.health.current_hp, comp.health.max_hp)


func reset_ui() -> void:
	if _result_panel != null:
		_result_panel.visible = false
	_hurt_alpha = 0.0
	if _hurt_vignette != null:
		_hurt_vignette.color.a = 0.0
	if _chrono_vignette != null:
		_chrono_vignette.visible = false
	if _fury_vignette != null:
		_fury_vignette.visible = false
	if _reload_bar != null:
		_reload_bar.visible = false
	if _boss_panel != null:
		_boss_panel.visible = false
	if _intro_banner != null:
		_intro_banner.visible = false
	if _danger_root != null:
		_danger_root.visible = false
	if _lock_marker != null:
		_lock_marker.visible = false
	if _wave_label != null:
		_wave_label.visible = true
	_intro_timer = 0.0
	_danger_timer = 0.0
	_sync_callout_layout(false)


func _process(delta: float) -> void:
	# 实时更新动态准星收束间距（RE2 凝视瞄准反馈）
	if _combat_comp != null and _crosshair_bars.size() == 4:
		var gap := clampf(_combat_comp.current_spread_deg * 8.5, 4.0, 44.0)
		var len_px := 10.0
		var thick := 2.0
		_crosshair_bars[0].offset_left = -thick * 0.5
		_crosshair_bars[0].offset_right = thick * 0.5
		_crosshair_bars[0].offset_top = -(gap + len_px)
		_crosshair_bars[0].offset_bottom = -gap

		_crosshair_bars[1].offset_left = -thick * 0.5
		_crosshair_bars[1].offset_right = thick * 0.5
		_crosshair_bars[1].offset_top = gap
		_crosshair_bars[1].offset_bottom = gap + len_px

		_crosshair_bars[2].offset_top = -thick * 0.5
		_crosshair_bars[2].offset_bottom = thick * 0.5
		_crosshair_bars[2].offset_left = -(gap + len_px)
		_crosshair_bars[2].offset_right = -gap

		_crosshair_bars[3].offset_top = -thick * 0.5
		_crosshair_bars[3].offset_bottom = thick * 0.5
		_crosshair_bars[3].offset_left = gap
		_crosshair_bars[3].offset_right = gap + len_px

	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		if _hitmarker_timer <= 0.0 and _hitmarker != null:
			_hitmarker.visible = false

	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0 and _callout_label != null:
			_callout_label.visible = false

	if _hurt_alpha > 0.0:
		_hurt_alpha = maxf(0.0, _hurt_alpha - delta * 1.1)
		if _hurt_vignette != null:
			_hurt_vignette.color.a = _hurt_alpha

	# 魂系 Boss 延迟掉血白条平滑追赶
	if _boss_hp_trail_bar != null and _boss_panel != null and _boss_panel.visible:
		_boss_hp_trail_bar.value = lerpf(_boss_hp_trail_bar.value, _boss_hp_trail_target, minf(1.0, delta * 3.8))

	# 电影级 Boss 登场横幅淡入淡出
	if _intro_timer > 0.0 and _intro_banner != null:
		_intro_timer -= delta
		if _intro_timer <= 0.0:
			_intro_banner.visible = false
		else:
			var elapsed := 2.8 - _intro_timer
			var alpha := 1.0
			if elapsed < 0.35:
				alpha = clampf(elapsed / 0.35, 0.0, 1.0)
			elif _intro_timer < 0.65:
				alpha = clampf(_intro_timer / 0.65, 0.0, 1.0)
			_intro_banner.modulate.a = alpha

	# 只狼书法「危 / 破」瞬冲缩放 + 淡出动效
	if _danger_timer > 0.0 and _danger_root != null:
		_danger_timer -= delta
		if _danger_timer <= 0.0:
			_danger_root.visible = false
		else:
			var elapsed := _danger_max_time - _danger_timer
			var punch := lerpf(1.85, 1.0, clampf(elapsed / 0.11, 0.0, 1.0))
			_danger_root.scale = Vector2(punch, punch)
			var tail := clampf(_danger_timer / 0.25, 0.0, 1.0)
			_danger_root.modulate.a = tail

	# 2D 投影目标锁定菱形标
	if _lock_marker != null:
		var lt: Node3D = _combat_comp.locked_target if _combat_comp != null else null
		if lt != null and is_instance_valid(lt) and _combat_comp.player != null:
			var cam := _combat_comp.player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
			if cam != null:
				var world_pt := lt.global_position + Vector3(0.0, 1.38, 0.0)
				if not cam.is_position_behind(world_pt):
					var screen_pt := cam.unproject_position(world_pt)
					_lock_marker.visible = true
					_lock_marker.position = screen_pt - Vector2(24.0, 24.0)
				else:
					_lock_marker.visible = false
		else:
			_lock_marker.visible = false


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CombatHUDRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# 受击红边覆层
	_hurt_vignette = ColorRect.new()
	_hurt_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_vignette.color = Color(0.75, 0.06, 0.06, 0.0)
	_root.add_child(_hurt_vignette)

	# 2008 时空闪切柔金滤镜边框
	_chrono_vignette = ColorRect.new()
	_chrono_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_chrono_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrono_vignette.color = Color(0.95, 0.78, 0.36, 0.14)
	_chrono_vignette.visible = false
	_root.add_child(_chrono_vignette)

	# 归乡战意子弹时间炽金滤镜边框
	_fury_vignette = ColorRect.new()
	_fury_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fury_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fury_vignette.color = Color(1.0, 0.56, 0.12, 0.13)
	_fury_vignette.visible = false
	_root.add_child(_fury_vignette)

	# 4 条动态准星线 + 中心点
	for i in range(4):
		var bar := ColorRect.new()
		bar.set_anchors_preset(Control.PRESET_CENTER)
		bar.color = Color(0.96, 0.96, 0.92, 0.88)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(bar)
		_crosshair_bars.append(bar)

	var dot := ColorRect.new()
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.offset_left = -1.5
	dot.offset_top = -1.5
	dot.offset_right = 1.5
	dot.offset_bottom = 1.5
	dot.color = Color(1.0, 0.95, 0.80, 0.92)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dot)

	# 部位命中准星提示（× / 爆头 / 断腿 / 处决）
	_hitmarker = _make_label("", 22, Color.WHITE)
	_hitmarker.set_anchors_preset(Control.PRESET_CENTER)
	_hitmarker.offset_left = -120
	_hitmarker.offset_right = 120
	_hitmarker.offset_top = 26
	_hitmarker.offset_bottom = 60
	_hitmarker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hitmarker.visible = false
	_root.add_child(_hitmarker)

	# 顶部波次信息栏
	_wave_label = _make_label("生存战斗 · 田六村 2026 | 准备接敌", 20, Color(1.0, 0.94, 0.78))
	_wave_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_wave_label.offset_left = -320
	_wave_label.offset_right = 320
	_wave_label.offset_top = 18
	_wave_label.offset_bottom = 52
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_wave_label)

	# 顶部中央战术呼告（爆头硬直 / 完美闪避 / 2008 闪切）
	_callout_label = _make_label("", 22, Color(1.0, 0.92, 0.55))
	if _serif_font != null:
		_callout_label.add_theme_font_override("font", _serif_font)
	_callout_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_callout_label.offset_left = -300
	_callout_label.offset_right = 300
	_callout_label.offset_top = 60
	_callout_label.offset_bottom = 96
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_label.visible = false
	_root.add_child(_callout_label)

	# 左下：生命条 + 按键提示（Android 下上移并精简，避开虚拟摇杆）
	var is_mobile := OS.has_feature("android")
	var left_box := VBoxContainer.new()
	left_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if not is_mobile else Control.PRESET_TOP_LEFT)
	left_box.offset_left = 28
	left_box.offset_top = 20 if is_mobile else -128
	left_box.offset_right = 420
	left_box.offset_bottom = 110 if is_mobile else -22
	left_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(left_box)

	_hp_label = _make_label("生命 100 / 100", 18, Color(0.95, 0.96, 0.94))
	left_box.add_child(_hp_label)

	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(260, 16)
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.show_percentage = false
	var p_hp_bg := StyleBoxFlat.new()
	p_hp_bg.bg_color = Color(0.08, 0.07, 0.07, 0.80)
	var p_hp_fill := StyleBoxFlat.new()
	p_hp_fill.bg_color = Color(0.76, 0.16, 0.14, 0.95)
	_hp_bar.add_theme_stylebox_override("background", p_hp_bg)
	_hp_bar.add_theme_stylebox_override("fill", p_hp_fill)
	left_box.add_child(_hp_bar)

	# 玩家精力条（支持连续 3 次侧翻）
	_stamina_bar = ProgressBar.new()
	_stamina_bar.custom_minimum_size = Vector2(230, 8)
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	_stamina_bar.show_percentage = false
	var st_bg := StyleBoxFlat.new()
	st_bg.bg_color = Color(0.08, 0.08, 0.07, 0.78)
	var st_fill := StyleBoxFlat.new()
	st_fill.bg_color = Color(0.38, 0.78, 0.44, 0.94)
	_stamina_bar.add_theme_stylebox_override("background", st_bg)
	_stamina_bar.add_theme_stylebox_override("fill", st_fill)
	left_box.add_child(_stamina_bar)

	_flask_label = _make_label("[H] 伤药瓶 ● ● ● (3/3)", 14, Color(0.72, 0.96, 0.68))
	left_box.add_child(_flask_label)

	var hint_text := "切枪循环 3 武器 | 持斧瞄准键=弹刀 | 闪避可连滚" if is_mobile else "中键/Tab 锁定 | Space 连翻/见切 | G/Alt 瞬时弹刀 | H 喝药 | 1枪 2斧(右键弹刀/E重劈) 3猎枪 | C燃爆 X战意"
	var hint := _make_label(hint_text, 12, Color(0.84, 0.84, 0.80, 0.82))
	left_box.add_child(hint)

	# 右下：武器、弹药与 4 技能状态（Android 下移至右上暂停键下方，避开触控按钮区）
	var right_box := VBoxContainer.new()
	right_box.set_anchors_preset(Control.PRESET_TOP_RIGHT if is_mobile else Control.PRESET_BOTTOM_RIGHT)
	right_box.offset_left = -360
	right_box.offset_top = 88 if is_mobile else -204
	right_box.offset_right = -28
	right_box.offset_bottom = 264 if is_mobile else -22
	right_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(right_box)

	_weapon_label = _make_label("[1] 9mm 旧式手枪", 20, Color(1.0, 0.95, 0.82))
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_weapon_label)

	_ammo_label = _make_label("8 / 24", 26, Color(1.0, 1.0, 1.0))
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_ammo_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.custom_minimum_size = Vector2(200, 10)
	_reload_bar.max_value = 1.0
	_reload_bar.show_percentage = false
	_reload_bar.visible = false
	right_box.add_child(_reload_bar)

	_evade_label = _make_label("[Space/F] 闪避 / 见切识破 · 就绪", 14, Color(0.65, 0.95, 0.85))
	_evade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_evade_label)

	_firebomb_label = _make_label("[C] 土制燃烧瓶 · 就绪", 14, Color(1.0, 0.68, 0.34))
	_firebomb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_firebomb_label)

	_chrono_label = _make_label("[Q] 2008 时空闪切 · 就绪", 14, Color(1.0, 0.88, 0.55))
	_chrono_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_chrono_label)

	_fury_label = _make_label("[X] 归乡战意 · 0%", 14, Color(0.86, 0.84, 0.72))
	_fury_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_fury_label)

	# 魂系精英 Boss 血条 + 体势条（桌面底部中央 / Android 顶部中央避开摇杆与按键簇）
	_build_boss_hud(is_mobile)

	# 结算 / 阵亡面板
	_result_panel = PanelContainer.new()
	_result_panel.set_anchors_preset(Control.PRESET_CENTER)
	_result_panel.offset_left = -220
	_result_panel.offset_top = -175
	_result_panel.offset_right = 220
	_result_panel.offset_bottom = 175
	_result_panel.visible = false
	_root.add_child(_result_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	_result_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(vbox)

	_result_title = _make_label("防线失守", 38, Color(1.0, 0.35, 0.30))
	if _serif_font != null:
		_result_title.add_theme_font_override("font", _serif_font)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_title)

	_result_stats = _make_label("", 17, Color(0.94, 0.94, 0.90))
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_stats)

	_btn_retry_boss = Button.new()
	_btn_retry_boss.text = "从 Boss 战重来"
	_btn_retry_boss.custom_minimum_size = Vector2(220, 42)
	_btn_retry_boss.visible = false
	_btn_retry_boss.pressed.connect(func(): restart_boss_checkpoint_requested.emit())
	vbox.add_child(_btn_retry_boss)

	var btn_retry := Button.new()
	btn_retry.text = "从头挑战（第 1 波）"
	btn_retry.custom_minimum_size = Vector2(220, 42)
	btn_retry.pressed.connect(func(): restart_requested.emit())
	vbox.add_child(btn_retry)

	var btn_menu := Button.new()
	btn_menu.text = "返回主菜单"
	btn_menu.custom_minimum_size = Vector2(220, 42)
	btn_menu.pressed.connect(func(): exit_to_menu_requested.emit())
	vbox.add_child(btn_menu)


func _build_boss_hud(is_mobile: bool) -> void:
	_boss_panel = VBoxContainer.new()
	_boss_panel.name = "BossHUDPanel"
	_boss_panel.add_theme_constant_override("separation", 5)
	_boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_mobile:
		_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_boss_panel.offset_left = -215
		_boss_panel.offset_right = 215
		_boss_panel.offset_top = 44
		_boss_panel.offset_bottom = 112
	else:
		_boss_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_boss_panel.offset_left = -270
		_boss_panel.offset_right = 270
		_boss_panel.offset_top = -108
		_boss_panel.offset_bottom = -22
	_boss_panel.visible = false
	_root.add_child(_boss_panel)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(header)

	_boss_name_label = _make_label(EliteBossEnemy.BOSS_DISPLAY_NAME, 22 if is_mobile else 25, Color(0.95, 0.91, 0.82))
	if _serif_font != null:
		_boss_name_label.add_theme_font_override("font", _serif_font)
	_boss_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_boss_name_label)

	_boss_posture_label = _make_label("体势 240", 13, Color(0.92, 0.78, 0.44))
	if _serif_font != null:
		_boss_posture_label.add_theme_font_override("font", _serif_font)
	_boss_posture_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_boss_posture_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	header.add_child(_boss_posture_label)

	# 暗墨细金线装饰条
	var hairline := ColorRect.new()
	hairline.custom_minimum_size = Vector2(0, 1)
	hairline.color = Color(0.76, 0.62, 0.36, 0.65)
	hairline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(hairline)

	# 延迟掉血金白条 + 深猩红血条叠加容器
	var hp_holder := Control.new()
	hp_holder.custom_minimum_size = Vector2(0, 14)
	hp_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(hp_holder)

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.06, 0.05, 0.05, 0.88)
	bg_style.border_width_left = 1
	bg_style.border_width_right = 1
	bg_style.border_width_top = 1
	bg_style.border_width_bottom = 1
	bg_style.border_color = Color(0.54, 0.44, 0.28, 0.85)

	var trail_fill := StyleBoxFlat.new()
	trail_fill.bg_color = Color(0.94, 0.82, 0.48, 0.85)

	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.68, 0.09, 0.08, 0.98)

	var transparent_bg := StyleBoxEmpty.new()

	_boss_hp_trail_bar = ProgressBar.new()
	_boss_hp_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_hp_trail_bar.max_value = EliteBossEnemy.MAX_HP
	_boss_hp_trail_bar.value = EliteBossEnemy.MAX_HP
	_boss_hp_trail_bar.show_percentage = false
	_boss_hp_trail_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_hp_trail_bar.add_theme_stylebox_override("background", bg_style)
	_boss_hp_trail_bar.add_theme_stylebox_override("fill", trail_fill)
	hp_holder.add_child(_boss_hp_trail_bar)

	_boss_hp_bar = ProgressBar.new()
	_boss_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_hp_bar.max_value = EliteBossEnemy.MAX_HP
	_boss_hp_bar.value = EliteBossEnemy.MAX_HP
	_boss_hp_bar.show_percentage = false
	_boss_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_hp_bar.add_theme_stylebox_override("background", transparent_bg)
	_boss_hp_bar.add_theme_stylebox_override("fill", hp_fill)
	hp_holder.add_child(_boss_hp_bar)

	# 纤细金色体势条
	var posture_bg := StyleBoxFlat.new()
	posture_bg.bg_color = Color(0.08, 0.07, 0.06, 0.82)
	var posture_fill := StyleBoxFlat.new()
	posture_fill.bg_color = Color(0.94, 0.72, 0.20, 0.96)

	_boss_posture_bar = ProgressBar.new()
	_boss_posture_bar.custom_minimum_size = Vector2(0, 5)
	_boss_posture_bar.max_value = EliteBossEnemy.MAX_POSTURE
	_boss_posture_bar.value = EliteBossEnemy.MAX_POSTURE
	_boss_posture_bar.show_percentage = false
	_boss_posture_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_posture_bar.add_theme_stylebox_override("background", posture_bg)
	_boss_posture_bar.add_theme_stylebox_override("fill", posture_fill)
	_boss_panel.add_child(_boss_posture_bar)

	# 电影级 Boss 登场书法大字横幅（黑神话 / 只狼风格，2.8s 自动淡出）
	_intro_banner = Control.new()
	_intro_banner.name = "BossIntroBanner"
	_intro_banner.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
	_intro_banner.offset_top = 155
	_intro_banner.offset_bottom = 295
	_intro_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_banner.visible = false
	_root.add_child(_intro_banner)

	var ink_band := ColorRect.new()
	ink_band.set_anchors_preset(Control.PRESET_FULL_RECT)
	ink_band.color = Color(0.04, 0.03, 0.03, 0.70)
	ink_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_banner.add_child(ink_band)

	for edge_y in [0.0, 138.0]:
		var gold_line := ColorRect.new()
		gold_line.set_anchors_preset(Control.PRESET_TOP_WIDE)
		gold_line.offset_top = edge_y
		gold_line.offset_bottom = edge_y + 2.0
		gold_line.color = Color(0.84, 0.66, 0.34, 0.78)
		gold_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_intro_banner.add_child(gold_line)

	var intro_vbox := VBoxContainer.new()
	intro_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	intro_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	intro_vbox.add_theme_constant_override("separation", 6)
	intro_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro_banner.add_child(intro_vbox)

	_intro_title_label = _make_label("张  塝  杀  猪  匠  ·  铁  牛", 44 if is_mobile else 54, Color(0.96, 0.91, 0.80))
	if _serif_font != null:
		_intro_title_label.add_theme_font_override("font", _serif_font)
	_intro_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_vbox.add_child(_intro_title_label)

	_intro_sub_label = _make_label("—  " + EliteBossEnemy.BOSS_SUBTITLE + "  —", 17 if is_mobile else 20, Color(0.86, 0.64, 0.36))
	if _serif_font != null:
		_intro_sub_label.add_theme_font_override("font", _serif_font)
	_intro_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_vbox.add_child(_intro_sub_label)

	# 只狼书法毛笔「危 / 破」瞬冲大字（华文行楷 112px + 暗墨底晕 + 居中锚点缩放）
	_danger_root = Control.new()
	_danger_root.name = "SekiroDangerStamp"
	_danger_root.set_anchors_preset(Control.PRESET_CENTER)
	_danger_root.offset_left = -95
	_danger_root.offset_right = 95
	_danger_root.offset_top = -195
	_danger_root.offset_bottom = -25
	_danger_root.pivot_offset = Vector2(95, 85)
	_danger_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_root.visible = false
	_root.add_child(_danger_root)

	_danger_label = _make_label("危", 112, Color(0.92, 0.12, 0.08))
	_danger_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _brush_font != null:
		_danger_label.add_theme_font_override("font", _brush_font)
	elif _serif_font != null:
		_danger_label.add_theme_font_override("font", _serif_font)
	_danger_label.add_theme_constant_override("outline_size", 10)
	_danger_label.add_theme_color_override("font_outline_color", Color(0.05, 0.01, 0.01, 0.92))
	_danger_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_danger_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_danger_root.add_child(_danger_label)

	# 目标锁定菱形指示标
	_lock_marker = _make_label("◇", 36, Color(1.0, 0.95, 0.78, 0.95))
	_lock_marker.custom_minimum_size = Vector2(48, 48)
	_lock_marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lock_marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lock_marker.visible = false
	_root.add_child(_lock_marker)


func _sync_callout_layout(boss_visible: bool) -> void:
	if _callout_label == null:
		return
	if OS.has_feature("android") and boss_visible:
		_callout_label.offset_top = 122
		_callout_label.offset_bottom = 158
	else:
		_callout_label.offset_top = 60
		_callout_label.offset_bottom = 96


func _bind_boss_signals(boss: EliteBossEnemy) -> void:
	if boss == null or boss == _boss_bound:
		return
	_boss_bound = boss
	boss.boss_stats_changed.connect(_on_boss_stats_changed)
	boss.boss_danger_signaled.connect(_on_boss_danger_signaled)
	boss.boss_phase_shifted.connect(_on_boss_phase_shifted)


func _make_label(txt: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.88))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _on_weapon_changed(weapon: WeaponConfig, mag: int, reserve: int) -> void:
	var idx := _combat_comp.active_weapon_idx if _combat_comp != null else 0
	_weapon_label.text = "[%d] %s" % [idx + 1, weapon.display_name]
	if weapon.kind == WeaponConfig.WeaponKind.RANGED:
		_ammo_label.text = "%d / %d" % [mag, reserve]
		_ammo_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.30) if mag <= 1 else Color(1.0, 1.0, 1.0))
	else:
		_ammo_label.text = "右键弹刀 · E 破韧重劈"
		_ammo_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48))


func _on_ammo_changed(mag: int, reserve: int) -> void:
	if _combat_comp != null and _combat_comp.get_active_weapon().kind == WeaponConfig.WeaponKind.RANGED:
		_ammo_label.text = "%d / %d" % [mag, reserve]
		_ammo_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.30) if mag <= 2 else Color(1.0, 1.0, 1.0))


func _on_reload_progress(ratio: float, active: bool) -> void:
	_reload_bar.visible = active
	_reload_bar.value = ratio


func _on_hit_confirmed(zone: DamageEvent.HitZone, final_dmg: float, broke_poise: bool, crippled: bool, killed: bool, is_finisher: bool) -> void:
	_hitmarker.visible = true
	_hitmarker_timer = 0.34
	if killed:
		_hitmarker.text = "× 击杀 (%d)" % int(roundf(final_dmg))
		_hitmarker.add_theme_color_override("font_color", Color(1.0, 0.25, 0.22))
	elif is_finisher:
		_hitmarker.text = "★ 处决重击 (%d)" % int(roundf(final_dmg))
		_hitmarker.add_theme_color_override("font_color", Color(1.0, 0.86, 0.25))
	elif zone == DamageEvent.HitZone.HEAD:
		_hitmarker.text = "◎ 爆头%s (%d)" % [" · 硬直!" if broke_poise else "", int(roundf(final_dmg))]
		_hitmarker.add_theme_color_override("font_color", Color(1.0, 0.82, 0.24))
	elif crippled:
		_hitmarker.text = "× 腿部致残减速 (%d)" % int(roundf(final_dmg))
		_hitmarker.add_theme_color_override("font_color", Color(1.0, 0.58, 0.24))
	elif broke_poise:
		_hitmarker.text = "× 破韧硬直 (%d)" % int(roundf(final_dmg))
		_hitmarker.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	else:
		_hitmarker.text = "× %d" % int(roundf(final_dmg))
		_hitmarker.add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))


func _on_skill_state_changed(evade_r: float, chrono_r: float, chrono_active_r: float) -> void:
	var p_tag := "" if OS.has_feature("android") else "[Space/F] "
	var q_tag := "" if OS.has_feature("android") else "[Q] "
	if evade_r <= 0.001:
		_evade_label.text = "%s紧急闪避推开 · 就绪" % p_tag
		_evade_label.add_theme_color_override("font_color", Color(0.60, 0.96, 0.82))
	else:
		_evade_label.text = "%s闪避冷却 %.1fs" % [p_tag, _combat_comp.evade_cd_timer if _combat_comp != null else 0.0]
		_evade_label.add_theme_color_override("font_color", Color(0.70, 0.72, 0.70))

	if chrono_active_r > 0.001:
		_chrono_label.text = "%s2008 异位面激活中 %.1fs" % [q_tag, _combat_comp.chrono_active_timer if _combat_comp != null else 0.0]
		_chrono_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.40))
	elif chrono_r <= 0.001:
		_chrono_label.text = "%s2008 时空闪切 · 就绪" % q_tag
		_chrono_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	else:
		_chrono_label.text = "%s时空闪切冷却 %.1fs" % [q_tag, _combat_comp.chrono_cd_timer if _combat_comp != null else 0.0]
		_chrono_label.add_theme_color_override("font_color", Color(0.70, 0.72, 0.70))


func _on_extra_skill_state_changed(firebomb_r: float, fury_r: float, fury_active_r: float, is_guarding: bool) -> void:
	var c_tag := "" if OS.has_feature("android") else "[C] "
	var x_tag := "" if OS.has_feature("android") else "[X] "
	if _firebomb_label != null:
		if firebomb_r <= 0.001:
			_firebomb_label.text = "%s土制燃烧瓶 · 就绪" % c_tag
			_firebomb_label.add_theme_color_override("font_color", Color(1.0, 0.68, 0.34))
		else:
			_firebomb_label.text = "%s燃烧瓶冷却 %.1fs" % [c_tag, _combat_comp.firebomb_cd_timer if _combat_comp != null else 0.0]
			_firebomb_label.add_theme_color_override("font_color", Color(0.70, 0.72, 0.70))
	if _fury_label != null:
		if fury_active_r > 0.001:
			_fury_label.text = "%s★ 战意子弹时间 %.1fs" % [x_tag, _combat_comp.fury_active_timer if _combat_comp != null else 0.0]
			_fury_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.25))
		elif fury_r >= 0.999:
			_fury_label.text = "%s★ 战意已满！爆发子弹时间" % x_tag
			_fury_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.24))
		else:
			_fury_label.text = "%s归乡战意 · %d%%" % [x_tag, int(roundf(fury_r * 100.0))]
			_fury_label.add_theme_color_override("font_color", Color(0.84, 0.82, 0.72))
	if _combat_comp != null and _combat_comp.get_active_weapon().kind == WeaponConfig.WeaponKind.MELEE:
		_ammo_label.text = "⚔ 架刀格挡 / 弹刀中" if is_guarding else "右键弹刀 · E 破韧重劈"
		_ammo_label.add_theme_color_override("font_color", Color(0.55, 0.96, 1.0) if is_guarding else Color(1.0, 0.88, 0.48))


func _on_fury_phase_changed(active: bool, _enemy_scale: float) -> void:
	if _fury_vignette != null:
		_fury_vignette.visible = active


func _on_callout(text: String, col: Color) -> void:
	_callout_label.text = text
	_callout_label.add_theme_color_override("font_color", col)
	_callout_label.visible = true
	_callout_timer = 2.2


func _on_player_damaged(dmg: float, cur_hp: float, max_hp: float) -> void:
	_hp_bar.max_value = max_hp
	_hp_bar.value = cur_hp
	_hp_label.text = "生命 %d / %d" % [int(ceilf(cur_hp)), int(roundf(max_hp))]
	if dmg > 0.0:
		_hurt_alpha = 0.42


func _on_chrono_phase_changed(active: bool) -> void:
	_chrono_vignette.visible = active


func _on_wave_started(wave_idx: int, total_spawns: int) -> void:
	_wave_label.text = "第 %d / %d 波 · 丧尸来袭 (%d)" % [wave_idx, CombatDirector.TOTAL_WAVES, total_spawns]
	_on_callout("第 %d 波尸潮接近！" % wave_idx, Color(1.0, 0.48, 0.32))


func _on_wave_cleared(wave_idx: int) -> void:
	if wave_idx >= CombatDirector.TOTAL_WAVES:
		_on_callout("第 %d 波清剿完成 · 战前补给 (+12 弹药 / +40 生命)" % wave_idx, Color(0.98, 0.88, 0.42))
	else:
		_on_callout("第 %d 波清剿完成 · 弹药补给 +8" % wave_idx, Color(0.55, 0.96, 0.65))


func _on_boss_prep_started(prep_seconds: float) -> void:
	_wave_label.text = "终局头目战 · 准备接敌 (%.0fs) | 检查点已记录" % prep_seconds


func _on_stamina_flask_changed(cur_stamina: float, max_stamina: float, flasks: int, max_flasks: int) -> void:
	if _stamina_bar != null:
		_stamina_bar.max_value = max_stamina
		_stamina_bar.value = cur_stamina
	if _flask_label != null:
		var dots := ""
		for i in range(max_flasks):
			dots += "● " if i < flasks else "○ "
		_flask_label.text = "[H] 伤药瓶 %s(%d/%d)" % [dots, flasks, max_flasks]
		_flask_label.add_theme_color_override("font_color", Color(0.72, 0.96, 0.68) if flasks > 0 else Color(0.62, 0.52, 0.50))


func _on_boss_spawned(boss: EliteBossEnemy) -> void:
	_bind_boss_signals(boss)
	# 隐藏顶部廉价小字，改用电影级居中书法横幅出场！
	if _wave_label != null:
		_wave_label.visible = false
	if _intro_banner != null:
		_intro_title_label.text = "张  塝  杀  猪  匠  ·  铁  牛"
		_intro_sub_label.text = "—  " + EliteBossEnemy.BOSS_SUBTITLE + "  —"
		_intro_banner.modulate.a = 0.0
		_intro_banner.visible = true
		_intro_timer = 2.8
	if _boss_panel != null:
		_boss_panel.visible = true
		_sync_callout_layout(true)
	if _boss_hp_trail_bar != null:
		_boss_hp_trail_bar.max_value = boss.health.max_hp
		_boss_hp_trail_bar.value = boss.health.current_hp
		_boss_hp_trail_target = boss.health.current_hp
	_on_boss_stats_changed(boss.health.current_hp, boss.health.max_hp, boss.current_posture, EliteBossEnemy.MAX_POSTURE, boss.phase, boss.is_staggered())


func _on_boss_stats_changed(hp: float, max_hp: float, posture: float, max_posture: float, phase: int, is_posture_broken: bool) -> void:
	if _boss_hp_bar != null:
		_boss_hp_bar.max_value = max_hp
		_boss_hp_bar.value = hp
		_boss_hp_trail_target = hp
	if _boss_posture_bar != null:
		_boss_posture_bar.max_value = max_posture
		_boss_posture_bar.value = posture
	if _boss_name_label != null:
		_boss_name_label.text = "%s · 狂 煞" % EliteBossEnemy.BOSS_DISPLAY_NAME if phase >= 2 else EliteBossEnemy.BOSS_DISPLAY_NAME
		_boss_name_label.add_theme_color_override("font_color", Color(1.0, 0.44, 0.28) if phase >= 2 else Color(0.95, 0.91, 0.82))
	if _boss_posture_label != null:
		if is_posture_broken:
			_boss_posture_label.text = "● 体势崩溃 · 忍杀处决"
			_boss_posture_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.24))
		else:
			_boss_posture_label.text = "体势 %d" % int(ceilf(posture))
			_boss_posture_label.add_theme_color_override("font_color", Color(0.92, 0.78, 0.44))


func _on_boss_danger_signaled(symbol: String, col: Color, duration: float) -> void:
	if _danger_label == null or _danger_root == null:
		return
	_danger_label.text = symbol
	_danger_label.add_theme_color_override("font_color", col)
	_danger_root.modulate.a = 1.0
	_danger_root.scale = Vector2(1.85, 1.85)
	_danger_root.visible = true
	_danger_max_time = minf(duration, 0.78)
	_danger_timer = _danger_max_time


func _on_boss_phase_shifted(_new_phase: int) -> void:
	if _intro_banner != null:
		_intro_title_label.text = "血  刃  燃  煞  ·  二  阶  段"
		_intro_sub_label.text = "—  镇 屠 狂 暴 · 攻 势 激 增  —"
		_intro_banner.modulate.a = 0.0
		_intro_banner.visible = true
		_intro_timer = 2.4


func _on_boss_defeated(_total_kills: int) -> void:
	if _boss_panel != null:
		_boss_panel.visible = false
		_sync_callout_layout(false)
	_on_callout("精英头目「%s」讨伐成功！" % EliteBossEnemy.BOSS_DISPLAY_NAME, Color(1.0, 0.90, 0.42))


func _on_enemy_count_changed(alive: int, pending: int, kills: int) -> void:
	if _combat_director != null and _combat_director.boss_stage != CombatDirector.BossStage.WAVES:
		return
	_wave_label.text = "第 %d / %d 波 | 场上 %d · 待增援 %d | 击杀 %d" % [
		maxi(1, _combat_comp.director.current_wave if (_combat_comp != null and _combat_comp.director != null) else 1),
		CombatDirector.TOTAL_WAVES, alive, pending, kills
	]


func _on_player_died() -> void:
	_show_result("防 线 失 守", Color(1.0, 0.34, 0.28))


func _on_all_waves_victory(_total_kills: int) -> void:
	_show_result("田六村防线守卫成功！", Color(0.55, 0.96, 0.65))


func _show_result(title: String, col: Color) -> void:
	_result_title.text = title
	_result_title.add_theme_color_override("font_color", col)
	var acc := 0.0
	if _combat_comp != null and _combat_comp.shots_fired > 0:
		acc = 100.0 * float(_combat_comp.hits_landed) / float(_combat_comp.shots_fired)
	var kills: int = int(_combat_comp.director.total_kills) if (_combat_comp != null and _combat_comp.director != null) else 0
	var hs: int = _combat_comp.headshots if _combat_comp != null else 0
	var pe: int = _combat_comp.perfect_evades if _combat_comp != null else 0
	var bp: int = _combat_comp.boss_parries if _combat_comp != null else 0
	var parry_line := ("   Boss弹反：%d" % bp) if (_combat_director != null and _combat_director.boss_checkpoint_unlocked) else ""
	_result_stats.text = "总击杀：%d   爆头：%d   完美闪避：%d%s\n射击命中率：%.0f%%" % [kills, hs, pe, parry_line, acc]
	if _btn_retry_boss != null:
		_btn_retry_boss.visible = (_combat_director != null and _combat_director.boss_checkpoint_unlocked)
	_result_panel.visible = true
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
