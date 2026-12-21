## 战斗模式专属 HUD（动态收束准星、部位命中反馈、生命/弹药/双技能冷却、波次与结算覆层）
class_name CombatHUD
extends CanvasLayer

signal restart_requested()
signal exit_to_menu_requested()

var _root: Control = null
var _crosshair_bars: Array[ColorRect] = []
var _hitmarker: Label = null
var _hitmarker_timer: float = 0.0
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _weapon_label: Label = null
var _ammo_label: Label = null
var _reload_bar: ProgressBar = null
var _evade_label: Label = null
var _chrono_label: Label = null
var _wave_label: Label = null
var _callout_label: Label = null
var _callout_timer: float = 0.0
var _hurt_vignette: ColorRect = null
var _hurt_alpha: float = 0.0
var _chrono_vignette: ColorRect = null
var _result_panel: PanelContainer = null
var _result_title: Label = null
var _result_stats: Label = null
var _combat_comp: CombatComponent = null


func _ready() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


func bind_combat(comp: CombatComponent, director: CombatDirector) -> void:
	_combat_comp = comp
	comp.weapon_changed.connect(_on_weapon_changed)
	comp.ammo_changed.connect(_on_ammo_changed)
	comp.reload_progress.connect(_on_reload_progress)
	comp.hit_confirmed.connect(_on_hit_confirmed)
	comp.skill_state_changed.connect(_on_skill_state_changed)
	comp.combat_callout.connect(_on_callout)
	comp.player_damaged.connect(_on_player_damaged)
	comp.player_died.connect(_on_player_died)
	comp.chrono_phase_changed.connect(_on_chrono_phase_changed)

	director.wave_started.connect(_on_wave_started)
	director.wave_cleared.connect(_on_wave_cleared)
	director.all_waves_victory.connect(_on_all_waves_victory)
	director.enemy_count_changed.connect(_on_enemy_count_changed)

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
	if _reload_bar != null:
		_reload_bar.visible = false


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
	_hp_bar.custom_minimum_size = Vector2(260, 18)
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.show_percentage = false
	left_box.add_child(_hp_bar)

	var hint_text := "左摇杆移动 | 右屏滑动瞄准 | 右侧按键攻击/闪避/时空闪切" if is_mobile else "左键 攻击 | 右键 聚焦瞄准 | 1/2 切武器 | R 换弹 | Space/F 闪避推开 | Q 2008时空闪切 | V 1P/3P"
	var hint := _make_label(hint_text, 13, Color(0.86, 0.88, 0.84, 0.88))
	left_box.add_child(hint)

	# 右下：武器、弹药与双技能冷却（Android 下移至右上暂停键下方，避开触控按钮区）
	var right_box := VBoxContainer.new()
	right_box.set_anchors_preset(Control.PRESET_TOP_RIGHT if is_mobile else Control.PRESET_BOTTOM_RIGHT)
	right_box.offset_left = -350
	right_box.offset_top = 88 if is_mobile else -150
	right_box.offset_right = -28
	right_box.offset_bottom = 220 if is_mobile else -22
	right_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(right_box)

	_weapon_label = _make_label("[1] 9mm 旧式手枪", 20, Color(1.0, 0.95, 0.82))
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_weapon_label)

	_ammo_label = _make_label("8 / 24", 28, Color(1.0, 1.0, 1.0))
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_ammo_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.custom_minimum_size = Vector2(200, 10)
	_reload_bar.max_value = 1.0
	_reload_bar.show_percentage = false
	_reload_bar.visible = false
	right_box.add_child(_reload_bar)

	_evade_label = _make_label("[Space/F] 紧急闪避推开 · 就绪", 15, Color(0.65, 0.95, 0.85))
	_evade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_evade_label)

	_chrono_label = _make_label("[Q] 2008 时空闪切 · 就绪", 15, Color(1.0, 0.88, 0.55))
	_chrono_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_box.add_child(_chrono_label)

	# 结算 / 阵亡面板
	_result_panel = PanelContainer.new()
	_result_panel.set_anchors_preset(Control.PRESET_CENTER)
	_result_panel.offset_left = -220
	_result_panel.offset_top = -150
	_result_panel.offset_right = 220
	_result_panel.offset_bottom = 150
	_result_panel.visible = false
	_root.add_child(_result_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	_result_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(vbox)

	_result_title = _make_label("防线失守", 34, Color(1.0, 0.35, 0.30))
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_title)

	_result_stats = _make_label("", 17, Color(0.94, 0.94, 0.90))
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_stats)

	var btn_retry := Button.new()
	btn_retry.text = "重新挑战"
	btn_retry.custom_minimum_size = Vector2(220, 42)
	btn_retry.pressed.connect(func(): restart_requested.emit())
	vbox.add_child(btn_retry)

	var btn_menu := Button.new()
	btn_menu.text = "返回主菜单"
	btn_menu.custom_minimum_size = Vector2(220, 42)
	btn_menu.pressed.connect(func(): exit_to_menu_requested.emit())
	vbox.add_child(btn_menu)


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
	var slot_tag := "[1]" if weapon.kind == WeaponConfig.WeaponKind.RANGED else "[2]"
	_weapon_label.text = "%s %s" % [slot_tag, weapon.display_name]
	if weapon.kind == WeaponConfig.WeaponKind.RANGED:
		_ammo_label.text = "%d / %d" % [mag, reserve]
	else:
		_ammo_label.text = "近战 · 三段 / 处决"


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
	_on_callout("第 %d 波清剿完成 · 弹药补给 +8" % wave_idx, Color(0.55, 0.96, 0.65))


func _on_enemy_count_changed(alive: int, pending: int, kills: int) -> void:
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
	_result_stats.text = "总击杀：%d   爆头：%d   完美闪避：%d\n射击命中率：%.0f%%" % [kills, hs, pe, acc]
	_result_panel.visible = true
	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
