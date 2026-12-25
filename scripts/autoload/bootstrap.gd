## Bootstrap 节点——应用启动时初始化
##
## 检查存档存在性与完整性，将结果传递给开始菜单。[br]
## 设计理由：集中处理启动逻辑，避免开始菜单重复检查。
extends Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_desktop_window_fits_screen()
	# 检查存档状态
	var save_status := GameState.check_save_status()
	match save_status:
		0:
			GameLogger.info("Bootstrap: 无存档")
		1:
			GameLogger.info("Bootstrap: 存档有效")
		2:
			GameLogger.warning("Bootstrap: 存档损坏")

	# 设置 EraController 初始时点
	EraController.current_era = GameState.current_era

	# 如果有有效存档，预加载存档数据到 GameState（不自动进入游戏）
	if save_status == 1:
		# 仅检查，不实际加载（等用户点"继续"）
		pass


func _input(event: InputEvent) -> void:
	if PlatformProfile.is_mobile():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			var is_f11 := ke.keycode == KEY_F11
			var is_alt_enter := (ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER) and ke.alt_pressed
			if is_f11 or is_alt_enter:
				toggle_fullscreen()
				get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		_ensure_desktop_window_fits_screen()
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


## 确保桌面端启动窗口始终完整位于屏幕可用区域内（带标题栏、居中可拖拽缩放）
func _ensure_desktop_window_fits_screen() -> void:
	if PlatformProfile.is_mobile() or DisplayServer.get_name() == "headless":
		return
	var usable := DisplayServer.screen_get_usable_rect()
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var target_w := mini(1280, maxi(800, int(usable.size.x * 0.85)))
	var target_h := mini(720, maxi(450, int(usable.size.y * 0.82)))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
	DisplayServer.window_set_size(Vector2i(target_w, target_h))
	var pos := usable.position + (usable.size - Vector2i(target_w, target_h)) / 2
	DisplayServer.window_set_position(pos)
