@tool
extends EditorExportPlugin

var _is_mobile_export: bool = false
var _skipped_models: int = 0
var _skipped_sidecars: int = 0
var _dual_prefixes: Array[String] = []  # e.g. "res://assets/models/buildings/bldg_huailin_temple"


func _get_name() -> String:
	return "PlatformAssetTier"


func _scan_dual_tier_prefixes(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if da.current_is_dir():
			if not name.begins_with("."):
				_scan_dual_tier_prefixes(full)
		elif name.ends_with("_mobile.glb"):
			var pc_path := full.substr(0, full.length() - 11) + ".glb"
			if FileAccess.file_exists(pc_path):
				_dual_prefixes.append(pc_path.substr(0, pc_path.length() - 4))
		name = da.get_next()
	da.list_dir_end()


func _is_texture_ext(path: String) -> bool:
	var lower := path.to_lower()
	return lower.ends_with(".webp") or lower.ends_with(".png") or lower.ends_with(".jpg") or lower.ends_with(".jpeg")


func _should_skip_sidecar(path: String, is_mobile: bool) -> bool:
	if not _is_texture_ext(path):
		return false
	for prefix in _dual_prefixes:
		if not path.begins_with(prefix + "_"):
			continue
		var rest := path.substr(prefix.length() + 1)
		var is_mob_sidecar := rest.begins_with("mobile_")
		if is_mobile and not is_mob_sidecar:
			# Mobile export: skip ALL PC HQ sidecar textures belonging to the skipped PC .glb
			return true
		if (not is_mobile) and is_mob_sidecar:
			# Desktop export: skip ALL mobile sidecar textures belonging to the skipped *_mobile.glb
			return true
		if (not is_mobile) and (not is_mob_sidecar):
			# Desktop export: skip obsolete pre-WebP .jpg/.png sidecars when a matching .webp sibling exists
			var dot := path.rfind(".")
			if dot > 0:
				var ext := path.substr(dot).to_lower()
				if ext == ".jpg" or ext == ".jpeg" or ext == ".png":
					if FileAccess.file_exists(path.substr(0, dot) + ".webp"):
						return true
	return false


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_is_mobile_export = features.has("android") or features.has("ios") or features.has("mobile")
	_skipped_models = 0
	_skipped_sidecars = 0
	_dual_prefixes.clear()
	_scan_dual_tier_prefixes("res://assets/models")


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	var is_mobile := _is_mobile_export or features.has("android") or features.has("ios") or features.has("mobile")
	if path.ends_with(".glb"):
		if is_mobile:
			if not path.ends_with("_mobile.glb"):
				var mobile_path := path.substr(0, path.length() - 4) + "_mobile.glb"
				if FileAccess.file_exists(mobile_path):
					_skipped_models += 1
					skip()
		else:
			if path.ends_with("_mobile.glb"):
				var pc_path := path.substr(0, path.length() - 11) + ".glb"
				if FileAccess.file_exists(pc_path):
					_skipped_models += 1
					skip()
		return
	if _should_skip_sidecar(path, is_mobile):
		_skipped_sidecars += 1
		skip()


func _export_end() -> void:
	if _skipped_models > 0 or _skipped_sidecars > 0:
		var tier := "mobile (skipped PC HQ GLBs & sidecars)" if _is_mobile_export else "desktop (skipped *_mobile.glb & sidecars)"
		print("[PlatformAssetTier] Export finished for %s — skipped %d model(s), %d texture sidecar(s)." % [tier, _skipped_models, _skipped_sidecars])
