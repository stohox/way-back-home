## 跨平台拍照保存工具（支持 Windows/macOS/Linux 电脑相册与 Android 手机相册）
##
## 优先写入系统图片目录 Pictures/WayBackHome/（Android 兼容 DCIM/WayBackHome/），
## 若沙盒或权限限制无法直写，则安全回退至 user://photos/ 并明确提示保存路径。
class_name PhotoSaver
extends RefCounted

const ALBUM_SUBDIR := "WayBackHome"


## 计算当前平台优先使用的照片保存目录（确保目录存在）
static func resolve_photo_dir() -> Dictionary:
	var candidates: Array[Dictionary] = []

	var pics_dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if not pics_dir.is_empty():
		candidates.append({"path": pics_dir.path_join(ALBUM_SUBDIR), "label": "系统相册 / " + ALBUM_SUBDIR, "is_system": true})

	if OS.has_feature("android"):
		var dcim_dir := OS.get_system_dir(OS.SYSTEM_DIR_DCIM)
		if not dcim_dir.is_empty():
			candidates.append({"path": dcim_dir.path_join(ALBUM_SUBDIR), "label": "手机相册 DCIM/" + ALBUM_SUBDIR, "is_system": true})
		var common_android := "/storage/emulated/0/Pictures".path_join(ALBUM_SUBDIR)
		candidates.append({"path": common_android, "label": "手机相册 Pictures/" + ALBUM_SUBDIR, "is_system": true})

	var fallback_abs := ProjectSettings.globalize_path("user://photos")
	candidates.append({"path": fallback_abs, "label": "游戏目录 user://photos", "is_system": false})

	for cand in candidates:
		var target_dir: String = str(cand["path"])
		var mk_err := DirAccess.make_dir_recursive_absolute(target_dir)
		if mk_err == OK or DirAccess.dir_exists_absolute(target_dir):
			# 用轻量探针确认当前进程对该目录有实际写权限（适配 Android 分区存储）
			var probe_path := target_dir.path_join(".wbh_write_probe")
			var pf := FileAccess.open(probe_path, FileAccess.WRITE)
			if pf != null:
				pf.close()
				DirAccess.remove_absolute(probe_path)
				return {"ok": true, "dir": target_dir, "label": str(cand["label"]), "is_system": bool(cand["is_system"])}

	return {"ok": false, "dir": fallback_abs, "label": "user://photos", "is_system": false}


## 在隐藏 UI 后截取当前视口帧并保存为高画质 PNG
static func capture_and_save(tree: SceneTree, era_tag: String, hide_layers: Array = [], prefix: String = "way_back_home") -> Dictionary:
	if OS.has_feature("android"):
		# 兼容旧版 Android 外部存储授权请求（新系统安全忽略或返回 true）
		OS.request_permissions()

	var saved_vis: Array = []
	for layer_node in hide_layers:
		if is_instance_valid(layer_node) and layer_node is CanvasItem:
			var ci := layer_node as CanvasItem
			saved_vis.append([ci, ci.visible])
			ci.visible = false
		elif is_instance_valid(layer_node) and layer_node is CanvasLayer:
			var cl := layer_node as CanvasLayer
			saved_vis.append([cl, cl.visible])
			cl.visible = false

	await RenderingServer.frame_post_draw
	var vp := tree.root.get_viewport()
	var img: Image = vp.get_texture().get_image() if vp != null else null

	for pair in saved_vis:
		var n: Object = pair[0]
		if is_instance_valid(n):
			if n is CanvasItem:
				(n as CanvasItem).visible = bool(pair[1])
			elif n is CanvasLayer:
				(n as CanvasLayer).visible = bool(pair[1])

	if img == null or img.is_empty():
		return {"ok": false, "path": "", "dir": "", "label": "", "is_system": false}

	var dir_info := resolve_photo_dir()
	var save_dir: String = str(dir_info["dir"])
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var ms := Time.get_ticks_msec() % 1000
	var filename := "%s_%s_%s_%03d.png" % [prefix, era_tag, stamp, ms]
	var full_path := save_dir.path_join(filename)

	var err := img.save_png(full_path)
	if err != OK:
		# 二次兜底至 user://photos/
		var fallback_dir := ProjectSettings.globalize_path("user://photos")
		DirAccess.make_dir_recursive_absolute(fallback_dir)
		full_path = fallback_dir.path_join(filename)
		err = img.save_png(full_path)
		if err != OK:
			return {"ok": false, "path": "", "dir": fallback_dir, "label": "user://photos", "is_system": false}
		save_dir = fallback_dir
		dir_info = {"dir": fallback_dir, "label": "游戏目录 user://photos", "is_system": false}

	# Android 媒体库索引提示（通知相册 App 可立即看到新图）
	if OS.has_feature("android") and bool(dir_info.get("is_system", false)):
		_notify_android_media_scan(full_path)

	GameLogger.info("拍照留念已保存: %s" % full_path)
	return {
		"ok": true,
		"path": full_path,
		"filename": filename,
		"dir": save_dir,
		"label": str(dir_info.get("label", save_dir)),
		"is_system": bool(dir_info.get("is_system", false)),
	}


static func _notify_android_media_scan(_file_path: String) -> void:
	# 保留轻量化无崩溃钩子：若未来挂载自定义 Android 插件可直接调用 MediaScannerConnection.scanFile
	pass


## 桌面端打开保存照片的相册文件夹
static func open_album_folder(dir_override: String = "") -> bool:
	if OS.has_feature("android"):
		return false
	var target := dir_override
	if target.is_empty():
		var info := resolve_photo_dir()
		target = str(info.get("dir", ""))
	if target.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(target)
	return OS.shell_open(target) == OK
