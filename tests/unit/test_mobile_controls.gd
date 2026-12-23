## 移动端虚拟控件单元测试
## 覆盖：桌面端默认禁用隔离、触控启用时探索/战斗双模式控件生成、摇杆向量输出与模式切换
extends GutTest

const MOBILE_SCENE := preload("res://scenes/ui/mobile_controls.tscn")


func test_disabled_by_default_on_desktop() -> void:
	if OS.has_feature("android"):
		pass_test("Android 平台跳过桌面禁用测试")
		return
	var mc := MOBILE_SCENE.instantiate()
	add_child_autofree(mc)
	await get_tree().process_frame
	assert_false(mc.visible, "桌面端默认应隐藏并禁用 MobileControls")
	assert_eq(mc.process_mode, Node.PROCESS_MODE_DISABLED)


func test_explore_and_combat_mode_controls_when_enabled() -> void:
	var mc := MOBILE_SCENE.instantiate()
	mc.force_enable_for_test = true
	add_child_autofree(mc)
	await get_tree().process_frame

	assert_true(mc.visible, "触控启用时应显示 MobileControls")
	assert_not_null(mc.get_node_or_null("MobileRoot/JoystickBase"), "应创建虚拟摇杆")
	assert_not_null(mc.get_node_or_null("MobileRoot/ExploreControls"), "应创建探索模式控件组")
	assert_not_null(mc.get_node_or_null("MobileRoot/CombatControls"), "应创建战斗模式控件组")

	mc.set_combat_mode(false)
	assert_true(mc.get_node("MobileRoot/ExploreControls").visible, "探索模式应显示 ExploreControls")
	assert_false(mc.get_node("MobileRoot/CombatControls").visible, "探索模式应隐藏 CombatControls")

	mc.show_interact_button()
	assert_true(mc._interact_button.visible, "探索模式应显示交互按钮")
	mc.hide_interact_button()
	assert_true(mc._interact_button.visible, "手柄常驻交互按钮离开物件后应保持可见待命")

	mc.set_combat_mode(true)
	assert_false(mc.get_node("MobileRoot/ExploreControls").visible, "战斗模式应隐藏 ExploreControls")
	assert_true(mc.get_node("MobileRoot/CombatControls").visible, "战斗模式应显示 CombatControls")
	assert_eq(mc.call("get_joystick_vector"), Vector2.ZERO, "初始摇杆向量应为零")

	# 布局编辑器拖拽缩放与保存测试
	mc.enter_layout_editor()
	assert_true(mc._editor_panel.visible, "进入布局编辑器应显示工具栏")
	mc._select_item("combat_attack")
	mc._on_editor_size_changed(1.35)
	assert_almost_eq(float(mc._layout_items["combat_attack"]["scale"]), 1.35, 0.01, "应支持自定义按键缩放")
	mc._move_layout_item_to_screen_pos("combat_attack", Vector2(960.0, 540.0))
	mc.save_layout_config()
	mc.reset_layout_to_defaults()
	assert_almost_eq(float(mc._layout_items["combat_attack"]["scale"]), 1.0, 0.01, "恢复默认应将缩放复位为 1.0")
	mc.exit_layout_editor()
	assert_false(mc._editor_panel.visible, "退出后应隐藏布局编辑器")


func test_mobile_vehicle_mode_morphs_buttons() -> void:
	var mc := MOBILE_SCENE.instantiate()
	mc.force_enable_for_test = true
	add_child_autofree(mc)
	await get_tree().process_frame

	mc.set_vehicle_mode(true, "car")
	assert_eq(mc._interact_button.text, "下车", "载具模式下交互键应变为下车")
	assert_eq(mc._jump_btn.text, "加速", "载具模式下跳跃键应变为加速")
	assert_eq(mc._crouch_btn.text, "刹车", "载具模式下下蹲键应变为刹车")
	assert_false(mc._aim_explore_btn.visible, "载具模式下应隐藏凝视缩放键")
	assert_false(mc._vehicle_btn.visible, "载具模式下应隐藏召唤座驾键")

	mc.set_vehicle_mode(false, "")
	assert_eq(mc._interact_button.text, "交互", "下车后应恢复为交互")
	assert_eq(mc._jump_btn.text, "跳跃", "下车后应恢复为跳跃")
	assert_eq(mc._crouch_btn.text, "下蹲", "下车后应恢复为下蹲")
	assert_true(mc._aim_explore_btn.visible, "下车后应恢复显示凝视缩放键")
	assert_true(mc._vehicle_btn.visible, "下车后应恢复显示召唤座驾键")
	assert_not_null(mc._era_btn, "探索模式应包含左手独立时空穿越键")


func test_start_menu_mobile_entry_layout() -> void:
	var menu_scene := load("res://scenes/ui/start_menu.tscn") as PackedScene
	assert_not_null(menu_scene)
	var menu := menu_scene.instantiate()
	menu.set("force_mobile_layout", true)
	add_child_autofree(menu)
	await get_tree().process_frame

	assert_not_null(menu.get_node_or_null("MobileEntryLayout"), "移动端入口画面应生成横屏分栏布局")
	assert_not_null(menu.get_node_or_null("MobileEntryLayout/MobileBrandColumn"), "移动端入口画面应包含左侧品牌区")
	assert_not_null(menu.get_node_or_null("MobileEntryLayout/MobileActionCard"), "移动端入口画面应包含右侧拇指操作卡片")
	assert_false(menu.get_node("CenterBox").visible, "移动端入口画面应隐藏桌面端居中窄列")
	var btn_h := maxf(menu.new_game_button.custom_minimum_size.y, menu.continue_button.custom_minimum_size.y)
	assert_gte(btn_h, 64.0, "移动端主按钮高度应 ≥ 64px 便于拇指点按")
