## 张塝镇乡土记忆博物馆室内展厅场景（TownMuseumScene）
##
## 独立室内场景：
##   - 西展厅：老屋记忆陈列馆（10 座记忆物件展台 + 一键归位导览台 + 2008↔2026 双年代铭牌）
##   - 东展厅：蕲春方言传习厅（16 块方言文化展板 + 交互研读/收录 + F8 方言本总台）
##   - 南门：返回张塝镇（回到桥东大道南侧博物馆正门）
##   - 零新增 Autoload，完全复用 Player / HUD / TransitionOverlay / PauseMenu / DialogueUI
class_name TownMuseumScene
extends Node3D

const HALL_W := 28.0
const HALL_D := 20.0
const HALL_H := 6.8

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var player: CharacterBody3D = $Player
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: CanvasLayer = $HUD

var scene_id: String = "town_museum"
var museum_plugin: OldHouseMuseumPlugin = null
var dialect_plugin: QichunDialectPlugin = null
var _era_banner_lbl: Label3D = null
var _dialect_header_lbl: Label3D = null
var _dialect_plaques: Dictionary = {} # term_id -> { board_mat, text_lbl, entry }
var _env: Environment = null


func _ready() -> void:
	SceneManager.current_scene_id = scene_id
	_ensure_transition_layer()
	_mount_shared_ui()
	_setup_lighting_and_env()
	_build_hall_architecture()
	_mount_plugins()
	_build_center_atrium()
	_build_dialect_gallery()
	_build_exit_door()

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)
	if hud != null:
		NarrationSystem.register_hud(hud)
		if hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", scene_id, EraController.current_era if EraController != null else "2008")
		if hud.has_method("show_toast"):
			hud.call("show_toast", "欢迎来到张塝镇乡土记忆博物馆 · 左：老屋陈列馆  右：蕲春方言厅", 3.6)

	_apply_era_mood(EraController.current_era if EraController != null else "2008")
	if EraController != null and not EraController.era_changed.is_connected(_apply_era_mood):
		EraController.era_changed.connect(_apply_era_mood)

	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", EraController.current_era if EraController != null else "2008")

	if player != null:
		player.global_position = Vector3(0.0, 0.05, 7.2)
		player.rotation.y = 0.0

	GameState.on_scene_entered(scene_id)


func _ensure_transition_layer() -> void:
	if transition_overlay == null:
		return
	if transition_overlay.get_parent() == self:
		var layer := CanvasLayer.new()
		layer.name = "TransitionLayer"
		layer.layer = 30
		add_child(layer)
		remove_child(transition_overlay)
		layer.add_child(transition_overlay)


func _mount_shared_ui() -> void:
	for entry in [
		["PauseMenu", "res://scenes/ui/pause_menu.tscn"],
		["DebugKeys", "res://scenes/ui/debug_keys.tscn"],
		["MobileControls", "res://scenes/ui/mobile_controls.tscn"],
		["DialogueUI", "res://scenes/ui/dialogue_ui.tscn"],
	]:
		if get_node_or_null(entry[0]) == null:
			var packed := load(entry[1]) as PackedScene
			if packed != null:
				var inst := packed.instantiate()
				add_child(inst)
				if entry[0] == "MobileControls" and inst.has_method("set_combat_mode"):
					inst.call("set_combat_mode", false)


func _setup_lighting_and_env() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.11, 0.10, 0.09)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.90, 0.82, 0.70)
	_env.ambient_light_energy = 0.62
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.18, 0.15, 0.12)
	_env.fog_density = 0.006
	if world_env != null:
		world_env.environment = _env

	# 仅 1 盏柔和斜射主光 + 5 盏无阴影暖色展厅灯（守住 Iris Xe 60 FPS）
	var sun := DirectionalLight3D.new()
	sun.name = "SkylightSun"
	sun.light_color = Color(1.0, 0.92, 0.78)
	sun.light_energy = 0.58
	sun.rotation_degrees = Vector3(-62.0, 24.0, 0.0)
	sun.shadow_enabled = false
	add_child(sun)

	for lp in [
		[Vector3(-6.8, 5.2, -1.5), Color(1.0, 0.86, 0.62), 2.8, 16.0],
		[Vector3(-6.8, 5.2, 2.5), Color(1.0, 0.88, 0.66), 2.2, 14.0],
		[Vector3(0.0, 5.4, -5.0), Color(1.0, 0.90, 0.72), 2.4, 15.0],
		[Vector3(6.8, 5.2, -1.5), Color(1.0, 0.87, 0.64), 2.6, 16.0],
		[Vector3(6.8, 5.2, 2.5), Color(1.0, 0.88, 0.68), 2.2, 14.0],
	]:
		var o := OmniLight3D.new()
		o.position = lp[0]
		o.light_color = lp[1]
		o.light_energy = float(lp[2])
		o.omni_range = float(lp[3])
		o.omni_attenuation = 1.15
		o.shadow_enabled = false
		add_child(o)


func _build_hall_architecture() -> void:
	var arch := Node3D.new()
	arch.name = "MuseumArchitecture"
	add_child(arch)

	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.76, 0.70, 0.60)
	floor_mat.roughness = 0.62

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.76, 0.71, 0.62)
	wall_mat.roughness = 0.90

	var wainscot_mat := StandardMaterial3D.new()
	wainscot_mat.albedo_color = Color(0.30, 0.21, 0.14)
	wainscot_mat.roughness = 0.76

	var ceiling_mat := StandardMaterial3D.new()
	ceiling_mat.albedo_color = Color(0.24, 0.20, 0.16)
	ceiling_mat.roughness = 0.88

	var skylight_mat := StandardMaterial3D.new()
	skylight_mat.albedo_color = Color(1.0, 0.96, 0.86)
	skylight_mat.emission_enabled = true
	skylight_mat.emission = Color(1.0, 0.92, 0.76)
	skylight_mat.emission_energy_multiplier = 0.95

	var runner_mat := StandardMaterial3D.new()
	runner_mat.albedo_color = Color(0.48, 0.16, 0.14)
	runner_mat.roughness = 0.90

	# 地面（含碰撞）
	_add_solid_box(arch, "Floor", Vector3(HALL_W, 0.4, HALL_D), Vector3(0.0, -0.2, 0.0), floor_mat)
	# 中央迎宾红毯
	_add_deco_box(arch, "CarpetRunner", Vector3(2.8, 0.02, 16.5), Vector3(0.0, 0.01, 0.5), runner_mat)
	# 东西双翼浅色分区木地台提示
	var west_floor := StandardMaterial3D.new()
	west_floor.albedo_color = Color(0.46, 0.34, 0.22)
	west_floor.roughness = 0.72
	_add_deco_box(arch, "WestWingFloor", Vector3(11.6, 0.025, 11.5), Vector3(-6.8, 0.012, -1.2), west_floor)
	var east_floor := StandardMaterial3D.new()
	east_floor.albedo_color = Color(0.40, 0.32, 0.24)
	east_floor.roughness = 0.74
	_add_deco_box(arch, "EastWingFloor", Vector3(11.6, 0.025, 11.5), Vector3(6.8, 0.012, -1.2), east_floor)

	# 四面墙（含碰撞）
	_add_solid_box(arch, "NorthWall", Vector3(HALL_W, HALL_H, 0.5), Vector3(0.0, HALL_H * 0.5, -HALL_D * 0.5), wall_mat)
	_add_solid_box(arch, "SouthWall", Vector3(HALL_W, HALL_H, 0.5), Vector3(0.0, HALL_H * 0.5, HALL_D * 0.5), wall_mat)
	_add_solid_box(arch, "WestWall", Vector3(0.5, HALL_H, HALL_D), Vector3(-HALL_W * 0.5, HALL_H * 0.5, 0.0), wall_mat)
	_add_solid_box(arch, "EastWall", Vector3(0.5, HALL_H, HALL_D), Vector3(HALL_W * 0.5, HALL_H * 0.5, 0.0), wall_mat)

	# 胡桃木护墙板裙边
	_add_deco_box(arch, "WainscotN", Vector3(HALL_W - 0.6, 1.35, 0.14), Vector3(0.0, 0.675, -HALL_D * 0.5 + 0.32), wainscot_mat)
	_add_deco_box(arch, "WainscotS", Vector3(HALL_W - 0.6, 1.35, 0.14), Vector3(0.0, 0.675, HALL_D * 0.5 - 0.32), wainscot_mat)
	_add_deco_box(arch, "WainscotW", Vector3(0.14, 1.35, HALL_D - 0.6), Vector3(-HALL_W * 0.5 + 0.32, 0.675, 0.0), wainscot_mat)
	_add_deco_box(arch, "WainscotE", Vector3(0.14, 1.35, HALL_D - 0.6), Vector3(HALL_W * 0.5 - 0.32, 0.675, 0.0), wainscot_mat)

	# 顶部天花 + 木横梁 + 柔光天窗带
	_add_deco_box(arch, "Ceiling", Vector3(HALL_W, 0.3, HALL_D), Vector3(0.0, HALL_H + 0.15, 0.0), ceiling_mat)
	for bz in [-6.5, -2.2, 2.2, 6.5]:
		_add_deco_box(arch, "Beam_%s" % str(bz), Vector3(HALL_W - 0.6, 0.38, 0.34), Vector3(0.0, HALL_H - 0.19, bz), wainscot_mat)
	for sx in [-6.8, 0.0, 6.8]:
		_add_deco_box(arch, "Skylight_%s" % str(sx), Vector3(3.2, 0.08, 12.0), Vector3(sx, HALL_H - 0.04, -1.0), skylight_mat)

	# 装饰柱移至南北墙边且避开中央馆名木牌，保持视线通透
	for px in [-5.4, 5.4]:
		for pz in [-9.4, 9.4]:
			_add_deco_box(arch, "Pillar_%s_%s" % [str(px), str(pz)], Vector3(0.55, HALL_H, 0.55), Vector3(px, HALL_H * 0.5, pz), wainscot_mat)


func _mount_plugins() -> void:
	museum_plugin = OldHouseMuseumPlugin.new()
	museum_plugin.name = "OldHouseMuseumPlugin"
	museum_plugin.museum_mode = "interior_hall"
	add_child(museum_plugin)
	museum_plugin.setup(player)

	dialect_plugin = QichunDialectPlugin.new()
	dialect_plugin.name = "QichunDialectPlugin"
	add_child(dialect_plugin)
	if not dialect_plugin.term_unlocked.is_connected(_on_dialect_term_unlocked):
		dialect_plugin.term_unlocked.connect(_on_dialect_term_unlocked)


func _build_center_atrium() -> void:
	var atrium := Node3D.new()
	atrium.name = "CenterAtrium"
	add_child(atrium)

	# 北墙正中馆名木牌
	var board_mat := StandardMaterial3D.new()
	board_mat.albedo_color = Color(0.20, 0.13, 0.08)
	board_mat.roughness = 0.72
	_add_deco_box(atrium, "MainBannerBoard", Vector3(9.8, 2.1, 0.16), Vector3(0.0, 4.2, -9.62), board_mat)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.84, 0.68, 0.34)
	gold_mat.metallic = 0.74
	gold_mat.roughness = 0.36
	_add_deco_box(atrium, "BannerFrameTop", Vector3(10.0, 0.1, 0.2), Vector3(0.0, 5.25, -9.60), gold_mat)
	_add_deco_box(atrium, "BannerFrameBot", Vector3(10.0, 0.1, 0.2), Vector3(0.0, 3.15, -9.60), gold_mat)

	var title := Label3D.new()
	title.text = "张塝镇乡土记忆博物馆"
	title.position = Vector3(0.0, 4.55, -9.48)
	title.font_size = 64
	title.pixel_size = 0.0082
	title.outline_size = 8
	title.modulate = Color(1.0, 0.90, 0.60, 1.0)
	title.outline_modulate = Color(0.14, 0.09, 0.05, 0.95)
	atrium.add_child(title)

	_era_banner_lbl = Label3D.new()
	_era_banner_lbl.position = Vector3(0.0, 3.72, -9.48)
	_era_banner_lbl.font_size = 36
	_era_banner_lbl.pixel_size = 0.0068
	_era_banner_lbl.outline_size = 5
	_era_banner_lbl.modulate = Color(0.95, 0.92, 0.84, 0.95)
	atrium.add_child(_era_banner_lbl)

	# 导览一键归位总台（方便玩家把背包里已收集的老物件一次摆回展台）
	var desk_mat := StandardMaterial3D.new()
	desk_mat.albedo_color = Color(0.32, 0.22, 0.14)
	desk_mat.roughness = 0.78
	_add_solid_box(atrium, "CuratorDesk", Vector3(1.5, 0.95, 0.72), Vector3(0.0, 0.475, -3.2), desk_mat)
	_add_deco_box(atrium, "CuratorTrim", Vector3(1.58, 0.06, 0.80), Vector3(0.0, 0.97, -3.2), gold_mat)

	var desk_lbl := Label3D.new()
	desk_lbl.text = "藏品归位导览台\n（按 E 一键陈列已收集老物件）"
	desk_lbl.position = Vector3(0.0, 1.55, -3.2)
	desk_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	desk_lbl.font_size = 34
	desk_lbl.pixel_size = 0.0028
	desk_lbl.outline_size = 5
	desk_lbl.modulate = Color(1.0, 0.90, 0.62, 1.0)
	atrium.add_child(desk_lbl)

	var desk_area := _make_trigger_area("CuratorDeskTrigger", Vector3(0.0, 0.9, -3.2), Vector3(2.2, 1.8, 1.8), self, "on_curator_desk_interact", "按 E 一键陈列背包中已收集的老物件")
	atrium.add_child(desk_area)

	# 左右双翼方向导牌（贴近两翼，不遮挡中央馆名牌）
	var west_sign := Label3D.new()
	west_sign.text = "← 西展厅 · 老屋记忆陈列馆"
	west_sign.position = Vector3(-9.4, 4.2, -9.48)
	west_sign.font_size = 42
	west_sign.pixel_size = 0.0068
	west_sign.outline_size = 8
	west_sign.outline_modulate = Color(0.16, 0.10, 0.06, 0.95)
	west_sign.modulate = Color(1.0, 0.90, 0.58, 1.0)
	atrium.add_child(west_sign)

	var east_sign := Label3D.new()
	east_sign.text = "东展厅 · 蕲春方言传习厅 →"
	east_sign.position = Vector3(9.4, 4.2, -9.48)
	east_sign.font_size = 42
	east_sign.pixel_size = 0.0068
	east_sign.outline_size = 8
	east_sign.outline_modulate = Color(0.16, 0.10, 0.06, 0.95)
	east_sign.modulate = Color(1.0, 0.90, 0.58, 1.0)
	atrium.add_child(east_sign)


func _build_dialect_gallery() -> void:
	var wing := Node3D.new()
	wing.name = "QichunDialectGallery"
	add_child(wing)

	_dialect_header_lbl = Label3D.new()
	_dialect_header_lbl.position = Vector3(13.52, 4.95, 0.0)
	_dialect_header_lbl.rotation_degrees.y = -90.0
	_dialect_header_lbl.font_size = 48
	_dialect_header_lbl.pixel_size = 0.0078
	_dialect_header_lbl.outline_size = 9
	_dialect_header_lbl.outline_modulate = Color(0.16, 0.10, 0.05, 0.96)
	_dialect_header_lbl.modulate = Color(1.0, 0.90, 0.58, 1.0)
	wing.add_child(_dialect_header_lbl)

	# 东墙两排展示 16 条蕲春方言文化展板（2 × 8）
	var entries: Array = []
	var f := FileAccess.open("res://data/qichun_dialect.json", FileAccess.READ)
	if f != null:
		var j := JSON.new()
		if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
			entries = (j.data as Dictionary).get("entries", [])

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.28, 0.18, 0.11)
	frame_mat.roughness = 0.68

	for i in range(entries.size()):
		if not (entries[i] is Dictionary):
			continue
		var d := entries[i] as Dictionary
		var tid := str(d.get("id", ""))
		var row := int(i / 8)
		var col := i % 8
		var z_pos := -7.2 + float(col) * 2.05
		var y_pos := 3.45 if row == 0 else 1.95

		var plaque := Node3D.new()
		plaque.name = "DialectPlaque_" + tid
		plaque.position = Vector3(13.58, y_pos, z_pos)
		plaque.rotation_degrees.y = -90.0
		wing.add_child(plaque)

		var frame_mi := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(1.86, 1.24, 0.08)
		frame_mi.mesh = fm
		frame_mi.material_override = frame_mat
		plaque.add_child(frame_mi)

		var bmat := StandardMaterial3D.new()
		bmat.roughness = 0.72
		var board_mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.70, 1.08, 0.05)
		board_mi.mesh = bm
		board_mi.position = Vector3(0.0, 0.0, 0.04)
		board_mi.material_override = bmat
		plaque.add_child(board_mi)

		var lbl := Label3D.new()
		lbl.position = Vector3(0.0, 0.0, 0.08)
		lbl.font_size = 40
		lbl.pixel_size = 0.0044
		lbl.outline_size = 0
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.width = 345.0
		plaque.add_child(lbl)

		var trig := _make_dialect_trigger(tid, str(d.get("word", tid)))
		plaque.add_child(trig)

		_dialect_plaques[tid] = {"board_mat": bmat, "text_lbl": lbl, "entry": d}
		_refresh_dialect_plaque(tid)

	# 东翼中央研读台（打开 F8 方言本）
	var podium_mat := StandardMaterial3D.new()
	podium_mat.albedo_color = Color(0.32, 0.22, 0.14)
	podium_mat.roughness = 0.78
	_add_solid_box(wing, "DialectPodium", Vector3(1.3, 0.96, 0.75), Vector3(7.4, 0.48, -1.2), podium_mat)
	var pod_lbl := Label3D.new()
	pod_lbl.text = "蕲春方言研读台\n（按 E 或 F8 翻阅方言本）"
	pod_lbl.position = Vector3(7.4, 1.56, -1.2)
	pod_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pod_lbl.font_size = 34
	pod_lbl.pixel_size = 0.0028
	pod_lbl.outline_size = 5
	pod_lbl.modulate = Color(1.0, 0.90, 0.62, 1.0)
	wing.add_child(pod_lbl)
	wing.add_child(_make_trigger_area("DialectPodiumTrigger", Vector3(7.4, 0.9, -1.2), Vector3(2.2, 1.8, 1.8), self, "on_dialect_podium_interact", "按 E 翻阅《蕲春方言本》"))

	_refresh_dialect_header()


func _make_dialect_trigger(term_id: String, word: String) -> Area3D:
	var area := Area3D.new()
	area.name = "DialectTrigger_" + term_id
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("scene_owner", self)
	area.set_meta("term_id", term_id)
	area.set_meta("word", word)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(1.85, 1.4, 1.6)
	cs.shape = sh
	cs.position = Vector3(0.0, 0.0, 0.65)
	area.add_child(cs)
	var proxy := GDScript.new()
	proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	var s := get_meta("scene_owner", null) as Node
	var tid := str(get_meta("term_id", ""))
	if s != null and s.has_method("get_dialect_plaque_prompt"):
		return str(s.call("get_dialect_plaque_prompt", tid))
	return "按 E 研读方言展板"
func on_pickup() -> void:
	var s := get_meta("scene_owner", null) as Node
	var tid := str(get_meta("term_id", ""))
	if s != null and s.has_method("interact_dialect_plaque"):
		s.call("interact_dialect_plaque", tid)
"""
	proxy.reload()
	area.set_script(proxy)
	return area


func get_dialect_plaque_prompt(term_id: String) -> String:
	var info: Dictionary = _dialect_plaques.get(term_id, {})
	if info.is_empty():
		return "按 E 聆听方言展板"
	var entry: Dictionary = info["entry"]
	if dialect_plugin != null and dialect_plugin.is_unlocked(term_id):
		return "🔊 按 E 聆听地道乡音「%s」" % str(entry.get("word", term_id))
	return "🔊 按 E 聆听并收录蕲春方言原声"


func interact_dialect_plaque(term_id: String) -> void:
	var info: Dictionary = _dialect_plaques.get(term_id, {})
	if info.is_empty():
		return
	var entry: Dictionary = info["entry"]
	if dialect_plugin != null:
		var was_new := not dialect_plugin.is_unlocked(term_id)
		if was_new:
			dialect_plugin.unlock_term(term_id)
		dialect_plugin.play_term_audio(term_id)
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "🔊 【%s】(%s) — %s\n原声：“%s”" % [
				str(entry.get("word", "")),
				str(entry.get("pinyin", "")),
				str(entry.get("meaning", "")),
				str(entry.get("example", "")),
			], 4.8)
	_refresh_dialect_plaque(term_id)
	_refresh_dialect_header()


func _on_dialect_term_unlocked(term_id: String, _word: String, _cnt: int, _total: int) -> void:
	_refresh_dialect_plaque(term_id)
	_refresh_dialect_header()


func _refresh_dialect_plaque(term_id: String) -> void:
	if not _dialect_plaques.has(term_id):
		return
	var info: Dictionary = _dialect_plaques[term_id]
	var bmat := info["board_mat"] as StandardMaterial3D
	var lbl := info["text_lbl"] as Label3D
	var d: Dictionary = info["entry"]
	var unlocked := dialect_plugin != null and dialect_plugin.is_unlocked(term_id)
	if unlocked:
		bmat.albedo_color = Color(0.95, 0.90, 0.78)
		bmat.emission_enabled = true
		bmat.emission = Color(0.95, 0.85, 0.60)
		bmat.emission_energy_multiplier = 0.22
		lbl.text = "🔊【%s】\n%s\n%s" % [str(d.get("word", "")), str(d.get("pinyin", "")), str(d.get("meaning", ""))]
		lbl.modulate = Color(0.18, 0.12, 0.08, 1.0)
	else:
		bmat.albedo_color = Color(0.24, 0.22, 0.20)
		bmat.emission_enabled = false
		lbl.text = "🔊【方言原声展板】\n按 E 试听收录\n（%s）" % str(d.get("speaker", "蕲春乡音"))
		lbl.modulate = Color(0.86, 0.80, 0.66, 0.82)


func _refresh_dialect_header() -> void:
	if _dialect_header_lbl == null or dialect_plugin == null:
		return
	_dialect_header_lbl.text = "蕲春方言传习墙 · 已收录 %d / %d" % [dialect_plugin.get_unlocked_count(), dialect_plugin.get_total_count()]


func on_curator_desk_interact() -> void:
	if museum_plugin == null:
		return
	var added := museum_plugin.place_all_owned()
	if hud != null and hud.has_method("show_toast"):
		if added > 0:
			if AudioBus != null:
				AudioBus.play_sfx("pickup", -2.5, 1.05)
			hud.call("show_toast", "已将 %d 件老物件摆回展台（当前 %d / %d）" % [added, museum_plugin.get_placed_count(), museum_plugin.get_total_count()], 3.6)
		elif museum_plugin.is_completed():
			hud.call("show_toast", "十件老屋记忆已全部归位，馆藏圆满！", 3.2)
		else:
			hud.call("show_toast", "背包中暂无待归位的新老物件（当前 %d / %d）" % [museum_plugin.get_placed_count(), museum_plugin.get_total_count()], 3.0)


func on_dialect_podium_interact() -> void:
	if dialect_plugin != null:
		dialect_plugin.play_audio_path("res://assets/audio/dialect/dialect_14_chuan_cheng.ogg")
		dialect_plugin.toggle_notebook()


func _build_exit_door() -> void:
	var exit_root := Node3D.new()
	exit_root.name = "ExitDoor"
	add_child(exit_root)

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.24, 0.16, 0.10)
	frame_mat.roughness = 0.62
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.62, 0.82, 0.90, 0.42)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.16
	glass_mat.emission_enabled = true
	glass_mat.emission = Color(0.76, 0.88, 0.96)
	glass_mat.emission_energy_multiplier = 0.35

	_add_deco_box(exit_root, "DoorFrame", Vector3(3.6, 3.0, 0.22), Vector3(0.0, 1.5, 9.64), frame_mat)
	_add_deco_box(exit_root, "DoorGlassL", Vector3(1.5, 2.7, 0.08), Vector3(-0.78, 1.35, 9.56), glass_mat)
	_add_deco_box(exit_root, "DoorGlassR", Vector3(1.5, 2.7, 0.08), Vector3(0.78, 1.35, 9.56), glass_mat)

	var sign_lbl := Label3D.new()
	sign_lbl.text = "← 返回张塝镇 · 按 E 离开"
	sign_lbl.position = Vector3(0.0, 3.42, 9.48)
	sign_lbl.rotation_degrees.y = 180.0
	sign_lbl.font_size = 44
	sign_lbl.pixel_size = 0.0068
	sign_lbl.outline_size = 6
	sign_lbl.modulate = Color(1.0, 0.90, 0.58, 1.0)
	exit_root.add_child(sign_lbl)

	exit_root.add_child(_make_trigger_area("MuseumExitTrigger", Vector3(0.0, 1.4, 8.9), Vector3(3.6, 2.8, 1.8), self, "exit_to_town", "按 E 离开博物馆 · 返回张塝镇"))


func exit_to_town() -> void:
	SceneManager.load_scene("zhangbang_town", "from_museum")


func _apply_era_mood(era: String) -> void:
	if _era_banner_lbl != null:
		_era_banner_lbl.text = "当前铭牌年代：%s（按 T 切换 2008 ↔ 2026 对照）" % era
	if hud != null and hud.has_method("set_location_and_era"):
		hud.call("set_location_and_era", scene_id, era)
	if _env != null:
		if era == "2008":
			_env.ambient_light_color = Color(0.92, 0.82, 0.68)
			_env.ambient_light_energy = 0.64
		else:
			_env.ambient_light_color = Color(0.80, 0.84, 0.92)
			_env.ambient_light_energy = 0.58


func get_dialect_plaque_count() -> int:
	return _dialect_plaques.size()


func _add_solid_box(parent: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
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


func _add_deco_box(parent: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.position = pos
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	parent.add_child(mi)


func _make_trigger_area(node_name: String, pos: Vector3, sz: Vector3, owner_node: Node, method_name: String, prompt_text: String) -> Area3D:
	var area := Area3D.new()
	area.name = node_name
	area.position = pos
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("target_owner", owner_node)
	area.set_meta("target_method", method_name)
	area.set_meta("prompt_text", prompt_text)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	area.add_child(cs)
	var proxy := GDScript.new()
	proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return str(get_meta("prompt_text", "按 E 交互"))
func on_pickup() -> void:
	var t := get_meta("target_owner", null) as Node
	var m := str(get_meta("target_method", ""))
	if t != null and t.has_method(m):
		t.call(m)
"""
	proxy.reload()
	area.set_script(proxy)
	return area
