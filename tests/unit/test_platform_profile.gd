extends GutTest

var _orig_quality: String = ""
var _orig_fps: int = 60
var _orig_font: String = ""


func before_each() -> void:
	_orig_quality = GameState.quality_preset
	_orig_fps = GameState.fps_cap
	_orig_font = GameState.ui_font_scale
	PlatformProfile.set_mobile_override_for_test(-1)


func after_each() -> void:
	PlatformProfile.set_mobile_override_for_test(-1)
	if not _orig_quality.is_empty():
		GameState.save_graphics_settings(_orig_quality, _orig_fps, _orig_font)


func test_quality_presets_and_defaults() -> void:
	PlatformProfile.set_mobile_override_for_test(1)
	assert_true(PlatformProfile.is_mobile(), "移动模式覆盖生效")
	assert_eq(PlatformProfile.default_quality_preset(), "balanced", "手机默认均衡流畅档")
	assert_eq(PlatformProfile.default_font_scale_id(), "large", "手机默认偏大字号")
	assert_eq(PlatformProfile.format_hint("PC", "MOBILE"), "MOBILE")

	PlatformProfile.set_mobile_override_for_test(0)
	assert_false(PlatformProfile.is_mobile(), "桌面模式覆盖生效")
	assert_eq(PlatformProfile.default_quality_preset(), "high", "桌面默认高清画质")
	assert_eq(PlatformProfile.default_font_scale_id(), "normal", "桌面默认标准字号")
	assert_eq(PlatformProfile.format_hint("PC", "MOBILE"), "PC")

	var eco := PlatformProfile.get_quality_preset("eco")
	assert_false(bool(eco["shadows"]), "省电档关闭阴影降低发热")
	assert_lt(float(eco["render_scale"]), 0.70, "省电档缩放低于 0.70x")


func test_apply_graphics_and_scene_lights() -> void:
	var root := Node3D.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 150.0
	root.add_child(sun)
	add_child_autofree(root)

	var res := PlatformProfile.apply_graphics(get_tree(), "eco", 30, root)
	assert_eq(str(res["quality"]), "eco")
	assert_eq(int(res["fps_cap"]), 30)
	assert_eq(Engine.max_fps, 30, "应实际写入 Engine.max_fps")
	assert_false(sun.shadow_enabled, "省电档应关闭方向光阴影")

	PlatformProfile.apply_to_scene_lights(root, "high")
	assert_true(sun.shadow_enabled, "高清档应恢复方向光阴影")
	assert_eq(sun.directional_shadow_max_distance, 140.0)


func test_font_scale_and_theme_update() -> void:
	var base_large := PlatformProfile.apply_theme_font_scale("large")
	assert_eq(base_large, 19)
	assert_gt(PlatformProfile.scaled_font(16, "xlarge"), PlatformProfile.scaled_font(16, "large"))
	assert_gt(PlatformProfile.scaled_font(16, "large"), PlatformProfile.scaled_font(16, "normal"))
	assert_eq(PlatformProfile.apply_theme_font_scale("normal"), 16)


func test_gamestate_graphics_settings_persistence() -> void:
	GameState.save_graphics_settings("eco", 30, "xlarge")
	var got := GameState.get_graphics_settings()
	assert_eq(str(got["quality_preset"]), "eco")
	assert_eq(int(got["fps_cap"]), 30)
	assert_eq(str(got["ui_font_scale"]), "xlarge")

	GameState.load_user_settings()
	assert_eq(GameState.quality_preset, "eco", "重载配置应保留画质档")
	assert_eq(GameState.fps_cap, 30, "重载配置应保留帧率上限")
	assert_eq(GameState.ui_font_scale, "xlarge", "重载配置应保留字号档")


func test_mobile_controls_new_combat_and_horn_buttons() -> void:
	var mc_scene := load("res://scenes/ui/mobile_controls.tscn") as PackedScene
	assert_not_null(mc_scene)
	var mc := mc_scene.instantiate()
	mc.set("force_enable_for_test", true)
	add_child_autofree(mc)

	var items: Dictionary = mc.get("_layout_items")
	for key in ["combat_deflect", "combat_heavy", "combat_heal", "combat_firebomb", "combat_fury", "combat_lock_btn", "explore_vehicle", "explore_top_bar"]:
		assert_true(items.has(key), "移动端控件应包含 %s" % key)

	mc.call("set_vehicle_mode", true, "car")
	var veh_btn: Button = mc.get("_vehicle_btn")
	assert_true(veh_btn.visible, "驾驶时座驾按钮应保持可见并切换为鸣笛")
	assert_eq(veh_btn.text, "鸣笛")

	mc.call("set_vehicle_mode", false, "car")
	assert_eq(veh_btn.text, "座驾")


func test_river_hud_has_hold_to_charge_signal() -> void:
	var rh := RiverActivitiesHud.new()
	add_child_autofree(rh)
	assert_true(rh.has_signal("skip_charge_requested"), "打水漂 HUD 必须支持按住蓄力信号")
