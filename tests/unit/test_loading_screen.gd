extends GutTest


func test_loading_screen_progress_and_visibility() -> void:
	var ls := LoadingScreen.new()
	add_child_autofree(ls)

	assert_false(ls.visible, "hidden by default")
	assert_false(ls.is_showing(), "not showing by default")

	ls.show_loading("正在前往 · 张塝镇 · 2008", "2008", "正在读取场景结构与配置…")
	assert_true(ls.visible, "visible after show_loading")
	assert_true(ls.is_showing(), "is_showing true after show_loading")
	assert_almost_eq(ls.get_progress(), 0.02, 0.005, "initial progress ~2%")

	ls.set_progress(0.64, "正在加载高清贴图与环境音频…", true)
	assert_almost_eq(ls.get_progress(), 0.64, 0.005, "progress updated to 64%")
	assert_eq(ls.get_status_text(), "正在加载高清贴图与环境音频…", "status text updated")

	var pct := ls.find_child("PercentLabel", true, false) as Label
	assert_not_null(pct, "percent label exists")
	assert_eq(pct.text, "64%", "percent label displays 64%")

	var fill := ls.find_child("ProgressBarFill", true, false) as ColorRect
	assert_not_null(fill, "progress bar fill exists")
	assert_almost_eq(fill.anchor_right, 0.64, 0.01, "bar fill anchor matches 64%")

	ls.set_progress(1.0, "欢迎归乡", true)
	assert_eq(pct.text, "100%", "percent label displays 100%")
	await ls.fade_out_and_hide(0.06)
	assert_false(ls.is_showing(), "is_showing false after fade out")
	assert_false(ls.visible, "hidden after fade out")


func test_scene_manager_has_loading_screen_and_async_api() -> void:
	assert_not_null(SceneManager, "SceneManager autoload exists")
	assert_true(SceneManager.has_method("load_scene_file_async"), "SceneManager exposes load_scene_file_async")
	assert_true(SceneManager.has_method("get_loading_screen"), "SceneManager exposes get_loading_screen")
	var ls := SceneManager.get_loading_screen()
	assert_not_null(ls, "SceneManager owns persistent LoadingScreen instance")
	assert_false(SceneManager.is_loading_scene, "not stuck in loading state")
