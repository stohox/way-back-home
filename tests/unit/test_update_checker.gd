## test_update_checker.gd
##
## 轻量启动更新检测插件单元测试（无真实网络依赖，全离线秒跑）。
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()


func test_feature_flag_and_config_load() -> void:
	FeatureFlags.reload()
	assert_true(FeatureFlags.is_enabled("update_checker"), "update_checker 开关应已启用")
	var checker := UpdateChecker.new()
	add_child_autofree(checker)
	assert_true(checker.load_config(), "应成功加载 data/update_checker.json")
	assert_false(checker.get_current_version().is_empty(), "当前版本号不应为空")


func test_semver_compare_versions() -> void:
	assert_eq(UpdateChecker.compare_versions("1.4.1", "1.5.0"), -1, "1.4.1 < 1.5.0")
	assert_eq(UpdateChecker.compare_versions("v1.4.1", "1.4.1"), 0, "v1.4.1 == 1.4.1")
	assert_eq(UpdateChecker.compare_versions("1.4.9", "1.4.10"), -1, "1.4.9 < 1.4.10")
	assert_eq(UpdateChecker.compare_versions("2.0.0", "1.9.9"), 1, "2.0.0 > 1.9.9")
	assert_eq(UpdateChecker.compare_versions("v1.4.1-rc1", "1.4.1"), 0, "忽略预发布后缀数值比较")


func test_parse_github_release_payload_pc_and_android() -> void:
	var checker := UpdateChecker.new()
	add_child_autofree(checker)
	checker.load_config()

	var payload := JSON.stringify({
		"tag_name": "v1.5.0",
		"name": "v1.5.0",
		"html_url": "https://github.com/stohox/way-back-home/releases/tag/v1.5.0",
		"body": "- 新增今昔对照摄影\n- APK 瘦身",
		"assets": [
			{
				"name": "way-back-home-v1.5.0-win64.zip",
				"browser_download_url": "https://example.com/win.zip",
				"size": 180000000,
				"digest": "sha256:abcdef1234567890"
			},
			{
				"name": "way-back-home-v1.5.0.apk",
				"browser_download_url": "https://example.com/game.apk",
				"size": 160000000,
				"digest": "sha256:123456abcdef7890"
			}
		]
	})

	var win_info: Dictionary = checker.parse_release_payload(payload, "windows")
	assert_true(bool(win_info["ok"]), "Windows 解析应成功")
	assert_eq(str(win_info["download_url"]), "https://example.com/win.zip", "应匹配 win64.zip")
	assert_eq(str(win_info["sha256"]), "abcdef1234567890", "应提取 sha256 digest")

	var apk_info: Dictionary = checker.parse_release_payload(payload, "android")
	assert_true(bool(apk_info["ok"]), "Android 解析应成功")
	assert_eq(str(apk_info["download_url"]), "https://example.com/game.apk", "应匹配 .apk")
	assert_eq(str(apk_info["sha256"]), "123456abcdef7890", "应提取 APK sha256")

	var bad_info: Dictionary = checker.parse_release_payload("{broken json")
	assert_false(bool(bad_info["ok"]), "非法 JSON 应返回 ok=false")


func test_process_release_info_and_skip_version_persistence() -> void:
	var checker := UpdateChecker.new()
	add_child_autofree(checker)
	checker.setup(false)

	var seen_update := [0]
	var seen_uptodate := [0]
	checker.update_available.connect(func(_info: Dictionary) -> void: seen_update[0] += 1)
	checker.up_to_date.connect(func(_ver: String) -> void: seen_uptodate[0] += 1)

	# 相同版本不弹框
	var same_info: Dictionary = {"ok": true, "latest_version": "v" + checker.get_current_version()}
	assert_false(checker.process_release_info(same_info, false), "同版本不应提醒")
	assert_eq(seen_uptodate[0], 1, "同版本应发出 up_to_date 信号")

	# 更高版本弹框
	var newer_info: Dictionary = {
		"ok": true,
		"latest_version": "v9.9.9",
		"current_version": checker.get_current_version(),
		"body": "重大更新测试",
	}
	assert_true(checker.process_release_info(newer_info, true), "新版本应触发提醒")
	assert_eq(seen_update[0], 1, "应发出 update_available 信号")
	assert_true(checker.get_prompt_ui().visible, "弹窗应可见")

	# 跳过此版本后不再提醒，且写入 GameState.modules["update_checker"]
	checker.get_prompt_ui().hide_prompt()
	checker.skip_version("v9.9.9")
	assert_eq(checker.get_skipped_version(), "v9.9.9", "跳过版本应持久化在 modules 分舱")
	assert_false(checker.process_release_info(newer_info, true), "已跳过版本不应再提醒")
	assert_false(checker.get_prompt_ui().visible, "已跳过版本弹窗应保持隐藏")
