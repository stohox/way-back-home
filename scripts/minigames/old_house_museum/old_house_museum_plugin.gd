## 老屋记忆陈列馆插件（OldHouseMuseumPlugin）
##
## 非 Autoload；通过 FeatureFlags.is_enabled("old_house_museum") 挂载到 TownWorld：
##   - 在田六村奶奶老屋门前院坪布置 10 座暗木暖金记忆展台
##   - 将已收集（GameState.backpack_items / triggered_objects）的老物件一键摆回原位
##   - 物理层 2 统一交互契约，展示 2008 ↔ 2026 双年代对照铭牌
##   - 进度写入 GameState.modules["old_house_museum"]（零污染核心存档）
class_name OldHouseMuseumPlugin
extends Node3D

const CONFIG_PATH := "res://data/old_house_museum.json"
const MODULE_KEY := "old_house_museum"

signal item_placed(object_id: String, placed_count: int, total_count: int)
signal museum_completed()

var museum_mode: String = "interior_hall" # "exterior_portal" (主世界门楼) / "interior_hall" (博物馆展厅)
var _hall_center: Vector3 = Vector3(-6.8, 0.0, -1.2)
var _exterior_pos: Vector3 = Vector3(164.0, 0.0, 49.5)
var _exterior_yaw_deg: float = 174.6
var _pedestals_cfg: Array = []
var _placed_ids: Array[String] = []
var _pedestal_nodes: Dictionary = {} # object_id -> { root, item_node, label_node }
var _progress_label: Label3D = null
var _player: Node3D = null
var _is_setup: bool = false
var _exterior_root: Node3D = null
var _interior_root: Node3D = null


func load_config(path: String = CONFIG_PATH) -> bool:
	_pedestals_cfg.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	var d := j.data as Dictionary
	var hc: Array = d.get("hall_center", [-6.8, 0.0, -1.2])
	if hc.size() >= 3:
		_hall_center = Vector3(float(hc[0]), float(hc[1]), float(hc[2]))
	var ep: Array = d.get("exterior_position", [164.0, 0.0, 49.5])
	if ep.size() >= 3:
		_exterior_pos = Vector3(float(ep[0]), float(ep[1]), float(ep[2]))
	_exterior_yaw_deg = float(d.get("exterior_yaw_deg", 174.6))
	_pedestals_cfg = d.get("pedestals", [])
	return not _pedestals_cfg.is_empty()


func setup(player_ref: Node3D) -> void:
	if _is_setup:
		_player = player_ref
		return
	if _pedestals_cfg.is_empty():
		load_config(CONFIG_PATH)
	_player = player_ref
	_load_saved_progress()
	if museum_mode == "exterior_portal":
		_build_exterior_building()
	else:
		_build_hall()
	_is_setup = true


func has_exterior_portal() -> bool:
	return _exterior_root != null


func has_interior_pedestals() -> bool:
	return not _pedestal_nodes.is_empty()


func place_all_owned() -> int:
	var added := 0
	for entry in _pedestals_cfg:
		if not (entry is Dictionary):
			continue
		var oid := str((entry as Dictionary).get("object_id", ""))
		if not oid.is_empty() and not is_item_placed(oid) and is_item_owned(oid):
			if place_item(oid):
				added += 1
	return added


func enter_museum_scene() -> void:
	if SceneManager != null:
		SceneManager.load_scene("town_museum")


func _build_exterior_building() -> void:
	var b := Node3D.new()
	b.name = "ZhangbangTownMuseumBuilding"
	b.position = _exterior_pos
	b.rotation_degrees.y = _exterior_yaw_deg
	add_child(b)
	_exterior_root = b

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.92, 0.88, 0.80)
	wall_mat.roughness = 0.82
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.56, 0.54, 0.50)
	base_mat.roughness = 0.88
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.32, 0.21, 0.13)
	wood_mat.roughness = 0.72
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.24, 0.28, 0.34)
	roof_mat.roughness = 0.68
	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.86, 0.70, 0.34)
	gold_mat.metallic = 0.74
	gold_mat.roughness = 0.35
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.62, 0.78, 0.86, 0.58)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.18
	var lantern_mat := StandardMaterial3D.new()
	lantern_mat.albedo_color = Color(1.0, 0.86, 0.52)
	lantern_mat.emission_enabled = true
	lantern_mat.emission = Color(1.0, 0.76, 0.34)
	lantern_mat.emission_energy_multiplier = 1.4

	# 基座平台 + 台阶
	_ext_solid_box(b, "Plinth", Vector3(15.2, 0.48, 10.6), Vector3(0.0, 0.24, 0.0), base_mat)
	_ext_solid_box(b, "Step1", Vector3(6.6, 0.24, 1.3), Vector3(0.0, 0.12, 5.75), base_mat)

	# 主体展馆墙体（含碰撞）
	_ext_solid_box(b, "MainBody", Vector3(13.8, 5.8, 9.2), Vector3(0.0, 3.38, -0.35), wall_mat)
	# 深灰瓦顶双层挑檐
	_ext_deco_box(b, "EaveLower", Vector3(15.6, 0.42, 11.2), Vector3(0.0, 6.2, 0.15), roof_mat)
	_ext_deco_box(b, "RoofUpper", Vector3(12.2, 1.25, 7.6), Vector3(0.0, 7.0, -0.35), roof_mat)
	_ext_deco_box(b, "RoofRidge", Vector3(12.6, 0.26, 0.46), Vector3(0.0, 7.72, -0.35), gold_mat)

	# 正面廊柱（四根暗木柱，避开两侧展示橱窗）
	for cx in [-6.35, -2.25, 2.25, 6.35]:
		_ext_deco_box(b, "Col_%s" % str(cx), Vector3(0.42, 5.5, 0.42), Vector3(cx, 3.22, 4.68), wood_mat)

	# 暖色明亮展厅橱窗与双门玻璃材质
	var window_glow := StandardMaterial3D.new()
	window_glow.albedo_color = Color(0.76, 0.86, 0.90)
	window_glow.emission_enabled = true
	window_glow.emission = Color(0.95, 0.84, 0.62)
	window_glow.emission_energy_multiplier = 0.55
	window_glow.roughness = 0.16

	# 正面玻璃双门 + 门框（玻璃置前，避免被实体门框遮挡）
	_ext_deco_box(b, "DoorFrame", Vector3(3.6, 3.2, 0.22), Vector3(0.0, 2.08, 4.30), wood_mat)
	_ext_deco_box(b, "DoorGlassL", Vector3(1.48, 2.84, 0.08), Vector3(-0.78, 1.98, 4.42), window_glow)
	_ext_deco_box(b, "DoorGlassR", Vector3(1.48, 2.84, 0.08), Vector3(0.78, 1.98, 4.42), window_glow)
	_ext_deco_box(b, "DoorMullion", Vector3(0.10, 2.92, 0.12), Vector3(0.0, 1.98, 4.44), wood_mat)

	# 两侧展示橱窗（置前发光玻璃 + 中格木条）
	for wx in [-4.3, 4.3]:
		_ext_deco_box(b, "WinFrame_%s" % str(wx), Vector3(2.8, 2.2, 0.20), Vector3(wx, 2.55, 4.30), wood_mat)
		_ext_deco_box(b, "WinGlass_%s" % str(wx), Vector3(2.44, 1.84, 0.08), Vector3(wx, 2.55, 4.42), window_glow)
		_ext_deco_box(b, "WinBar_%s" % str(wx), Vector3(0.08, 1.9, 0.12), Vector3(wx, 2.55, 4.44), wood_mat)

	# 门楣匾额
	_ext_deco_box(b, "SignBoard", Vector3(6.8, 1.05, 0.20), Vector3(0.0, 4.95, 4.78), wood_mat)
	_ext_deco_box(b, "SignTrim", Vector3(7.0, 0.08, 0.24), Vector3(0.0, 5.48, 4.80), gold_mat)
	var sign_lbl := Label3D.new()
	sign_lbl.text = "张塝镇乡土记忆博物馆"
	sign_lbl.position = Vector3(0.0, 5.00, 4.94)
	sign_lbl.font_size = 54
	sign_lbl.pixel_size = 0.0085
	sign_lbl.outline_size = 8
	sign_lbl.modulate = Color(1.0, 0.90, 0.56, 1.0)
	sign_lbl.outline_modulate = Color(0.14, 0.09, 0.05, 0.96)
	b.add_child(sign_lbl)

	var sub_lbl := Label3D.new()
	sub_lbl.text = "老屋陈列馆 · 蕲春方言厅（按 E 进入）"
	sub_lbl.position = Vector3(0.0, 3.92, 4.96)
	sub_lbl.font_size = 36
	sub_lbl.pixel_size = 0.0056
	sub_lbl.outline_size = 8
	sub_lbl.outline_modulate = Color(0.12, 0.08, 0.05, 0.96)
	sub_lbl.modulate = Color(1.0, 0.96, 0.86, 1.0)
	b.add_child(sub_lbl)

	# 暖色宫灯一对
	for lx in [-2.4, 2.4]:
		var lm := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.22
		sm.height = 0.44
		lm.mesh = sm
		lm.position = Vector3(lx, 3.65, 4.88)
		lm.material_override = lantern_mat
		b.add_child(lm)

	# 物理层 2 入馆触发区
	var area := Area3D.new()
	area.name = "MuseumEntrancePortal"
	area.position = Vector3(0.0, 1.4, 5.65)
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("museum_owner", self)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(4.2, 2.8, 2.4)
	cs.shape = sh
	area.add_child(cs)
	var proxy := GDScript.new()
	proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return "按 E 进入 张塝镇乡土记忆博物馆（陈列馆 · 方言厅）"
func on_pickup() -> void:
	var m := get_meta("museum_owner", null) as Node
	if m != null and m.has_method("enter_museum_scene"):
		m.call("enter_museum_scene")
"""
	proxy.reload()
	area.set_script(proxy)
	b.add_child(area)


func _ext_solid_box(parent: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	parent.add_child(sb)


func _ext_deco_box(parent: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.position = pos
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	parent.add_child(mi)


func _load_saved_progress() -> void:
	_placed_ids.clear()
	if GameState == null or not GameState.has_method("get_module_value"):
		return
	var saved: Variant = GameState.get_module_value(MODULE_KEY, "placed_ids", [])
	if saved is Array:
		for v in saved:
			var s := str(v)
			if not s.is_empty() and s not in _placed_ids:
				_placed_ids.append(s)


func _save_progress() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "placed_ids", _placed_ids.duplicate(), true)
	GameState.patch_module(MODULE_KEY, "completed", is_completed(), true)


func get_total_count() -> int:
	return _pedestals_cfg.size()


func get_placed_count() -> int:
	return _placed_ids.size()


func is_completed() -> bool:
	return not _pedestals_cfg.is_empty() and _placed_ids.size() >= _pedestals_cfg.size()


func is_item_placed(object_id: String) -> bool:
	return object_id in _placed_ids


func is_item_owned(object_id: String) -> bool:
	if GameState == null:
		return false
	if object_id in GameState.triggered_objects:
		return true
	for entry in GameState.backpack_items:
		if entry is Dictionary:
			var eid := str((entry as Dictionary).get("object_id", (entry as Dictionary).get("id", "")))
			if eid == object_id:
				return true
		elif str(entry) == object_id:
			return true
	return false


## 将已拥有的老物件陈列到对应展台（返回是否新成功陈列）
func place_item(object_id: String, force_for_test: bool = false) -> bool:
	if is_item_placed(object_id):
		return false
	if not force_for_test and not is_item_owned(object_id):
		return false
	var cfg := _find_pedestal_cfg(object_id)
	if cfg.is_empty():
		return false
	_placed_ids.append(object_id)
	_save_progress()
	_refresh_pedestal_visual(object_id)
	_refresh_progress_label()
	item_placed.emit(object_id, _placed_ids.size(), _pedestals_cfg.size())
	if is_completed():
		museum_completed.emit()
	return true


func _find_pedestal_cfg(object_id: String) -> Dictionary:
	for entry in _pedestals_cfg:
		if entry is Dictionary and str((entry as Dictionary).get("object_id", "")) == object_id:
			return entry as Dictionary
	return {}


func _build_hall() -> void:
	var root := Node3D.new()
	root.name = "OldHouseMuseumHall"
	root.position = _hall_center
	add_child(root)
	_interior_root = root

	# 简雅木牌匾标题
	var sign_lbl := Label3D.new()
	sign_lbl.text = "老屋记忆陈列馆"
	sign_lbl.position = Vector3(0.0, 2.55, -8.1)
	sign_lbl.font_size = 56
	sign_lbl.pixel_size = 0.0085
	sign_lbl.outline_size = 9
	sign_lbl.modulate = Color(1.0, 0.90, 0.58, 1.0)
	sign_lbl.outline_modulate = Color(0.16, 0.10, 0.05, 0.96)
	root.add_child(sign_lbl)

	_progress_label = Label3D.new()
	_progress_label.position = Vector3(0.0, 2.08, -8.1)
	_progress_label.font_size = 40
	_progress_label.pixel_size = 0.0074
	_progress_label.outline_size = 8
	_progress_label.outline_modulate = Color(0.16, 0.10, 0.05, 0.96)
	_progress_label.modulate = Color(0.98, 0.95, 0.86, 1.0)
	root.add_child(_progress_label)

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.32, 0.22, 0.14)
	wood_mat.roughness = 0.84
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.84, 0.68, 0.32)
	brass_mat.metallic = 0.72
	brass_mat.roughness = 0.36

	for entry in _pedestals_cfg:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var oid := str(d.get("object_id", ""))
		var label := str(d.get("label", oid))
		var off: Array = d.get("offset", [0.0, 0.0, 0.0])
		if oid.is_empty() or off.size() < 3:
			continue

		var ped := Node3D.new()
		ped.name = "Pedestal_" + oid
		ped.position = Vector3(float(off[0]), float(off[1]), float(off[2]))
		root.add_child(ped)

		var base_mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.62, 0.76, 0.62)
		base_mi.mesh = bm
		base_mi.position = Vector3(0.0, 0.38, 0.0)
		base_mi.material_override = wood_mat
		ped.add_child(base_mi)

		var trim_mi := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.68, 0.06, 0.68)
		trim_mi.mesh = tm
		trim_mi.position = Vector3(0.0, 0.79, 0.0)
		trim_mi.material_override = brass_mat
		ped.add_child(trim_mi)

		var lbl := Label3D.new()
		lbl.position = Vector3(0.0, 1.38, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 34
		lbl.pixel_size = 0.0024
		lbl.outline_size = 5
		ped.add_child(lbl)

		# 物理层 2 统一交互触发区
		var area := Area3D.new()
		area.name = "MuseumTrigger_" + oid
		area.collision_layer = 2
		area.collision_mask = 0
		area.set_meta("museum_owner", self)
		area.set_meta("object_id", oid)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(1.1, 1.6, 1.1)
		cs.shape = sh
		cs.position = Vector3(0.0, 0.8, 0.0)
		area.add_child(cs)
		var proxy := GDScript.new()
		proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	var m := get_meta("museum_owner", null) as Node
	var oid := str(get_meta("object_id", ""))
	if m != null and m.has_method("get_pedestal_prompt"):
		return str(m.call("get_pedestal_prompt", oid))
	return "按 E 查看展台"
func on_pickup() -> void:
	var m := get_meta("museum_owner", null) as Node
	var oid := str(get_meta("object_id", ""))
	if m != null and m.has_method("interact_pedestal"):
		m.call("interact_pedestal", oid)
"""
		proxy.reload()
		area.set_script(proxy)
		ped.add_child(area)

		_pedestal_nodes[oid] = {"root": ped, "item_node": null, "label_node": lbl, "cfg": d}
		_refresh_pedestal_visual(oid)

	_refresh_progress_label()


func get_pedestal_prompt(object_id: String) -> String:
	var cfg := _find_pedestal_cfg(object_id)
	var label := str(cfg.get("label", object_id))
	if is_item_placed(object_id):
		return "按 E 阅读「%s」双年代铭牌" % label
	if is_item_owned(object_id):
		return "按 E 将「%s」摆回展台" % label
	return "展台待归位：%s（探索收集后可摆放）" % label


func interact_pedestal(object_id: String) -> void:
	var cfg := _find_pedestal_cfg(object_id)
	if cfg.is_empty():
		return
	var hud := get_tree().current_scene.get_node_or_null("HUD") if is_inside_tree() and get_tree().current_scene != null else null
	if not is_item_placed(object_id):
		if place_item(object_id):
			if AudioBus != null:
				AudioBus.play_sfx("pickup", -3.0, 1.04)
			if hud != null and hud.has_method("show_toast"):
				var msg := "已陈列「%s」（%d/%d）" % [str(cfg.get("label", object_id)), _placed_ids.size(), _pedestals_cfg.size()]
				if is_completed():
					msg += " · 老屋记忆陈列馆已圆满！"
				hud.call("show_toast", msg, 3.2)
		elif hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "尚未找回「%s」，在镇上找到后再摆回老屋吧" % str(cfg.get("label", object_id)), 2.6)
		return

	# 已陈列：展示当前年代对照铭牌
	var era := EraController.current_era if EraController != null else "2008"
	var note := str(cfg.get("note_2008" if era == "2008" else "note_2026", ""))
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", note, 4.2)


func _refresh_pedestal_visual(object_id: String) -> void:
	if not _pedestal_nodes.has(object_id):
		return
	var info: Dictionary = _pedestal_nodes[object_id]
	var ped := info["root"] as Node3D
	var lbl := info["label_node"] as Label3D
	var cfg: Dictionary = info["cfg"]
	var placed := is_item_placed(object_id)
	if lbl != null:
		lbl.text = ("✓ " if placed else "○ ") + str(cfg.get("label", object_id))
		lbl.modulate = Color(1.0, 0.90, 0.56, 0.98) if placed else Color(0.76, 0.76, 0.74, 0.72)

	if placed and info["item_node"] == null:
		var mpath := str(cfg.get("model_path", ""))
		var item_n: Node3D = null
		if not mpath.is_empty() and ResourceLoader.exists(mpath):
			var packed := load(mpath) as PackedScene
			if packed != null:
				item_n = packed.instantiate() as Node3D
		if item_n == null:
			var fb := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.28, 0.28, 0.28)
			fb.mesh = sm
			item_n = fb
		var sc := float(cfg.get("scale", 0.72))
		item_n.scale = Vector3.ONE * sc
		item_n.position = Vector3(0.0, 0.96, 0.0)
		ped.add_child(item_n)
		info["item_node"] = item_n
		_pedestal_nodes[object_id] = info


func _refresh_progress_label() -> void:
	if _progress_label != null:
		var suffix := " · 已圆满" if is_completed() else ""
		_progress_label.text = "已归位 %d / %d%s" % [_placed_ids.size(), _pedestals_cfg.size(), suffix]
