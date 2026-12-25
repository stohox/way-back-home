## 轻量启动更新检测插件（UpdateChecker）
##
## 非 Autoload、可独立开关（data/features.json -> update_checker）：
## - 启动进入主菜单时异步查询 GitHub Releases API（默认超时 5s）
## - 严格遵循单机离线底线：断网、超时、限流或异常 JSON 时完全静默跳过，绝不弹窗或阻塞游玩
## - 支持「跳过此版本」持久化于 GameState.modules["update_checker"]
class_name UpdateChecker
extends Node

const CONFIG_PATH := "res://data/update_checker.json"
const MODULE_KEY := "update_checker"

signal update_available(info: Dictionary)
signal up_to_date(current_version: String)
signal check_failed(reason: String)

var _config: Dictionary = {}
var _http: HTTPRequest = null
var _ui: UpdatePromptUI = null
var _is_checking: bool = false
var _last_info: Dictionary = {}


func _ready() -> void:
	if _config.is_empty():
		load_config(CONFIG_PATH)


func setup(auto_check: bool = true) -> void:
	if _config.is_empty():
		load_config(CONFIG_PATH)
	if _ui == null:
		_ui = UpdatePromptUI.new()
		_ui.name = "UpdatePromptUI"
		add_child(_ui)
		_ui.download_requested.connect(_on_download_requested)
		_ui.skip_version_requested.connect(_on_skip_version_requested)
	if _http == null:
		_http = HTTPRequest.new()
		_http.name = "UpdateHTTPRequest"
		_http.timeout = float(_config.get("timeout_sec", 5.0))
		add_child(_http)
		_http.request_completed.connect(_on_request_completed)
	if auto_check and bool(_config.get("auto_check_on_start", true)):
		# 无头模式（GUT / CI）跳过真实联网请求，确保离线秒跑
		if DisplayServer.get_name() != "headless":
			check_for_updates()


func load_config(path: String = CONFIG_PATH) -> bool:
	_config.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var json := JSON.new()
	var err: int = json.parse(f.get_as_text())
	f.close()
	if err != OK or not (json.data is Dictionary):
		return false
	_config = (json.data as Dictionary).duplicate(true)
	return true


func get_config() -> Dictionary:
	return _config.duplicate(true)


func get_current_version() -> String:
	return str(_config.get("current_version", "1.4.1"))


func get_skipped_version() -> String:
	if GameState == null or not GameState.has_method("get_module_value"):
		return ""
	return str(GameState.get_module_value(MODULE_KEY, "skipped_version", ""))


func skip_version(version_str: String) -> void:
	if version_str.is_empty():
		return
	if GameState != null and GameState.has_method("patch_module"):
		GameState.patch_module(MODULE_KEY, "skipped_version", version_str, true)


func clear_skipped_version() -> void:
	if GameState != null and GameState.has_method("patch_module"):
		GameState.patch_module(MODULE_KEY, "skipped_version", "", true)


func get_prompt_ui() -> UpdatePromptUI:
	return _ui


func check_for_updates() -> bool:
	if _is_checking or _http == null:
		return false
	var url: String = str(_config.get("api_url", "")).strip_edges()
	if url.is_empty():
		check_failed.emit("empty_api_url")
		return false
	var headers := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: " + str(_config.get("user_agent", "WayBackHome-Godot-UpdateChecker/1.0")),
	])
	_is_checking = true
	var req_err: int = _http.request(url, headers)
	if req_err != OK:
		_is_checking = false
		check_failed.emit("request_error_%d" % req_err)
		return false
	return true


## 纯静态语义版本号比较：a < b 返回 -1，a == b 返回 0，a > b 返回 1
static func compare_versions(a: String, b: String) -> int:
	var pa: Array[int] = _parse_semver_parts(a)
	var pb: Array[int] = _parse_semver_parts(b)
	var max_len: int = maxi(pa.size(), pb.size())
	for i in range(max_len):
		var va: int = pa[i] if i < pa.size() else 0
		var vb: int = pb[i] if i < pb.size() else 0
		if va < vb:
			return -1
		if va > vb:
			return 1
	return 0


static func _parse_semver_parts(ver: String) -> Array[int]:
	var clean: String = ver.strip_edges()
	if clean.begins_with("v") or clean.begins_with("V"):
		clean = clean.substr(1)
	var dash_pos: int = clean.find("-")
	if dash_pos != -1:
		clean = clean.substr(0, dash_pos)
	var out: Array[int] = []
	for seg in clean.split("."):
		var s: String = seg.strip_edges()
		if s.is_valid_int():
			out.append(int(s))
		else:
			var digits: String = ""
			for ci in range(s.length()):
				var ch: String = s.substr(ci, 1)
				if ch >= "0" and ch <= "9":
					digits += ch
				else:
					break
			out.append(int(digits) if not digits.is_empty() else 0)
	return out


## 解析 GitHub Releases API JSON 载荷（纯函数，便于单元测试）
func parse_release_payload(json_text: String, platform_hint: String = "") -> Dictionary:
	var json := JSON.new()
	if json.parse(json_text) != OK or not (json.data is Dictionary):
		return {"ok": false, "reason": "invalid_json"}
	var root := json.data as Dictionary
	var tag_name: String = str(root.get("tag_name", "")).strip_edges()
	if tag_name.is_empty():
		return {"ok": false, "reason": "missing_tag"}

	var release_url: String = str(root.get("html_url", _config.get("fallback_release_url", "")))
	var title: String = str(root.get("name", tag_name))
	var body: String = str(root.get("body", "")).strip_edges()

	var plat: String = platform_hint
	if plat.is_empty():
		plat = "android" if OS.has_feature("android") else "windows"

	var suffix_map: Dictionary = _config.get("asset_suffixes", {}) as Dictionary
	var wanted_suffix: String = str(suffix_map.get(plat, ".apk" if plat == "android" else "-win64.zip"))
	var mirror_prefix: String = str(_config.get("download_mirror_prefix", "")).strip_edges()

	var download_url: String = release_url
	var asset_name: String = ""
	var size_bytes: int = 0
	var sha256_str: String = ""

	var raw_assets: Variant = root.get("assets", [])
	if raw_assets is Array:
		for av in (raw_assets as Array):
			if not (av is Dictionary):
				continue
			var ad: Dictionary = av as Dictionary
			var aname: String = str(ad.get("name", ""))
			if aname.to_lower().ends_with(wanted_suffix.to_lower()):
				asset_name = aname
				var raw_dl: String = str(ad.get("browser_download_url", ""))
				if not raw_dl.is_empty():
					download_url = (mirror_prefix + raw_dl) if not mirror_prefix.is_empty() else raw_dl
				size_bytes = int(ad.get("size", 0))
				var digest_raw: String = str(ad.get("digest", ""))
				if digest_raw.begins_with("sha256:"):
					sha256_str = digest_raw.substr(7)
				else:
					sha256_str = digest_raw
				break

	return {
		"ok": true,
		"tag_name": tag_name,
		"latest_version": tag_name,
		"current_version": get_current_version(),
		"title": title,
		"body": body,
		"release_url": release_url,
		"download_url": download_url,
		"asset_name": asset_name,
		"size_bytes": size_bytes,
		"sha256": sha256_str,
	}


## 根据解析结果决定是否弹出更新提醒（纯逻辑可测试）
func process_release_info(info: Dictionary, show_popup: bool = true) -> bool:
	if not bool(info.get("ok", false)):
		check_failed.emit(str(info.get("reason", "unknown")))
		return false
	var latest: String = str(info.get("latest_version", ""))
	var current: String = get_current_version()
	if compare_versions(current, latest) >= 0:
		up_to_date.emit(current)
		return false
	var skipped: String = get_skipped_version()
	if not skipped.is_empty() and compare_versions(skipped, latest) == 0:
		return false
	_last_info = info.duplicate(true)
	update_available.emit(_last_info)
	if show_popup and _ui != null:
		_ui.show_update(_last_info)
	return true


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_is_checking = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		# 单机游戏静默失败，不打扰玩家
		GameLogger.debug("更新检测跳过（result=%d, code=%d）" % [result, response_code])
		check_failed.emit("http_%d_%d" % [result, response_code])
		return
	var text: String = body.get_string_from_utf8()
	var info: Dictionary = parse_release_payload(text)
	process_release_info(info, true)


func _on_download_requested(url: String) -> void:
	var target: String = url.strip_edges()
	if target.is_empty():
		target = str(_config.get("fallback_release_url", ""))
	if not target.is_empty():
		OS.shell_open(target)


func _on_skip_version_requested(version_str: String) -> void:
	skip_version(version_str)
