## 童年幻想层 · 塞尔达式地域 Boss 插件（FantasyBossesPlugin）
##
## 非 Autoload；通过 FeatureFlags.is_enabled("fantasy_bosses") 挂载到 TownWorld：
##   - 2008 年田六村口触发「村口大黄 · 獒王」（10 岁孩子眼里的童年恐惧化身）
##   - 严格支持「纯怀旧模式」开关（set_nostalgia_only(true) 随时关闭战斗只保留温暖交互）
##   - 经典塞尔达式状态机：IDLE → WINDUP（低吼红光预警）→ LUNGE（猛扑）→ STUNNED（硬直反击窗）→ RECONCILED（缩回摇尾小黄狗）
##   - 可被 TownSandboxCombatPlugin 拳头/武器击中（复用 group="town_residents" 或 "fantasy_bosses" + on_hit_by_player）
##   - 进度写入 GameState.modules["fantasy_bosses"] 与 npc_flags["fantasy_aowang_reconciled"]，零污染核心存档
class_name FantasyBossesPlugin
extends Node3D

const CONFIG_PATH := "res://data/fantasy_bosses.json"
const MODULE_KEY := "fantasy_bosses"

enum BossState {
	IDLE,
	WINDUP,
	LUNGE,
	STUNNED,
	RECONCILED,
}

signal boss_started(boss_id: String, boss_name: String)
signal boss_hp_changed(hp: float, max_hp: float)
signal boss_reconciled(boss_id: String)
signal nostalgia_mode_changed(enabled: bool)

var state: BossState = BossState.IDLE
var nostalgia_only: bool = false
var hp: float = 180.0
var max_hp: float = 180.0

var _cfg: Dictionary = {}
var _boss_root: Node3D = null
var _body_mesh: MeshInstance3D = null
var _label: Label3D = null
var _hp_bar_bg: PanelContainer = null
var _hp_bar: ProgressBar = null
var _hp_lbl: Label = null
var _hud_layer: CanvasLayer = null
var _player: Node3D = null
var _state_timer: float = 0.0
var _lunge_dir: Vector3 = Vector3.FORWARD
var _home_pos: Vector3 = Vector3(-46.5, 0.05, -356.0)
var _body_mat: StandardMaterial3D = null
var _is_setup: bool = false


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	var arr: Array = (j.data as Dictionary).get("bosses", [])
	if arr.is_empty() or not (arr[0] is Dictionary):
		return false
	_cfg = arr[0] as Dictionary
	max_hp = float(_cfg.get("max_hp", 180.0))
	hp = max_hp
	var pa: Array = _cfg.get("position", [-46.5, 0.05, -356.0])
	if pa.size() >= 3:
		_home_pos = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	return true


func setup(player_ref: Node3D) -> void:
	if _is_setup:
		_player = player_ref
		return
	if _cfg.is_empty():
		load_config(CONFIG_PATH)
	_player = player_ref
	if GameState != null and GameState.has_method("get_module_value"):
		nostalgia_only = bool(GameState.get_module_value(MODULE_KEY, "nostalgia_only", false))
		if bool(GameState.get_module_value(MODULE_KEY, "aowang_reconciled", false)):
			state = BossState.RECONCILED
	_build_boss_node()
	_build_hud()
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)
	_sync_era()
	_is_setup = true


func set_nostalgia_only(on: bool) -> void:
	nostalgia_only = on
	if GameState != null and GameState.has_method("patch_module"):
		GameState.patch_module(MODULE_KEY, "nostalgia_only", on, true)
	if on and state in [BossState.WINDUP, BossState.LUNGE, BossState.STUNNED]:
		state = BossState.IDLE
		if _hud_layer != null:
			_hud_layer.visible = false
	nostalgia_mode_changed.emit(on)


func start_encounter() -> bool:
	if nostalgia_only or state == BossState.RECONCILED:
		return false
	if EraController != null and EraController.current_era != "2008":
		return false
	hp = max_hp
	state = BossState.WINDUP
	_state_timer = float(_cfg.get("windup_sec", 0.9))
	if _hud_layer != null:
		_hud_layer.visible = true
	_refresh_hud()
	boss_started.emit(str(_cfg.get("id", "aowang_2008")), str(_cfg.get("name", "村口大黄 · 獒王")))
	CombatSfxSynth.play("boss_roar", -6.0, 1.35)
	return true


func on_hit_by_player(_from_pos: Vector3, _knockback: float = 8.0, damage: float = 35.0, _weapon_name: String = "拳头") -> void:
	if nostalgia_only or state == BossState.RECONCILED:
		return
	if state == BossState.IDLE:
		start_encounter()
	var mult := 1.45 if state == BossState.STUNNED else 1.0
	hp = maxf(0.0, hp - maxf(1.0, damage) * mult)
	if _body_mat != null:
		_body_mat.emission_enabled = true
		_body_mat.emission = Color(1.0, 0.72, 0.35)
		_body_mat.emission_energy_multiplier = 2.0
		var tw := create_tween()
		tw.tween_interval(0.10)
		tw.tween_callback(func() -> void:
			if _body_mat != null:
				_body_mat.emission_enabled = false
		)
	boss_hp_changed.emit(hp, max_hp)
	_refresh_hud()
	if hp <= 0.0:
		_reconcile()


func _reconcile() -> void:
	state = BossState.RECONCILED
	if _hud_layer != null:
		_hud_layer.visible = false
	if _boss_root != null:
		var tw := create_tween()
		tw.tween_property(_boss_root, "scale", Vector3(0.55, 0.55, 0.55), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _label != null:
		_label.text = "摇尾巴的小黄狗（已和解）"
		_label.modulate = Color(1.0, 0.92, 0.56, 1.0)
	if GameState != null:
		if GameState.has_method("patch_module"):
			GameState.patch_module(MODULE_KEY, "aowang_reconciled", true, true)
		GameState.npc_flags[str(_cfg.get("reconcile_flag", "fantasy_aowang_reconciled"))] = true
		GameState.save_game()
	boss_reconciled.emit(str(_cfg.get("id", "aowang_2008")))
	if is_inside_tree():
		var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene != null else null
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", str(_cfg.get("win_bark_2008", "大黄缩回了摇尾巴的小黄狗！")), 4.0)


func _build_boss_node() -> void:
	_boss_root = Node3D.new()
	_boss_root.name = "FantasyBoss_Aowang"
	_boss_root.position = _home_pos
	_boss_root.add_to_group("fantasy_bosses")
	add_child(_boss_root)

	# 简易可爱又带压迫感的柴/黄犬轮廓（未来可直接替换为 Tripo 精模）
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.84, 0.60, 0.24)
	_body_mat.roughness = 0.78

	_body_mesh = MeshInstance3D.new()
	var torso := CapsuleMesh.new()
	torso.radius = 0.42
	torso.height = 1.35
	_body_mesh.mesh = torso
	_body_mesh.rotation_degrees.x = 90.0
	_body_mesh.position = Vector3(0.0, 0.62, 0.0)
	_body_mesh.material_override = _body_mat
	_boss_root.add_child(_body_mesh)

	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.36
	hm.height = 0.68
	head.mesh = hm
	head.position = Vector3(0.0, 0.96, 0.68)
	head.material_override = _body_mat
	_boss_root.add_child(head)

	for ex in [-0.22, 0.22]:
		var ear := MeshInstance3D.new()
		var em := CylinderMesh.new()
		em.top_radius = 0.02
		em.bottom_radius = 0.11
		em.height = 0.28
		ear.mesh = em
		ear.position = Vector3(ex, 1.30, 0.64)
		ear.material_override = _body_mat
		_boss_root.add_child(ear)

	if state == BossState.RECONCILED:
		_boss_root.scale = Vector3.ONE * 0.55

	_label = Label3D.new()
	_label.text = "摇尾巴的小黄狗（已和解）" if state == BossState.RECONCILED else "村口大黄 · 獒王\n（按 E 或挥拳开启幻想挑战）"
	_label.position = Vector3(0.0, 1.95, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 42
	_label.pixel_size = 0.0028
	_label.outline_size = 6
	_label.modulate = Color(1.0, 0.84, 0.40, 1.0)
	_boss_root.add_child(_label)

	# 物理层 2 触发区（直接挂在 _boss_root 下以便和玩家射线交互）
	var area := Area3D.new()
	area.name = "AowangInteract"
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("boss_owner", self)
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 2.0
	cs.shape = sh
	cs.position = Vector3(0.0, 0.8, 0.0)
	area.add_child(cs)
	var proxy := GDScript.new()
	proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	var b := get_meta("boss_owner", null) as Node
	if b != null and b.has_method("get_interact_prompt"):
		return str(b.call("get_interact_prompt"))
	return "按 E 互动"
func on_pickup() -> void:
	var b := get_meta("boss_owner", null) as Node
	if b != null and b.has_method("on_interact"):
		b.call("on_interact")
"""
	proxy.reload()
	area.set_script(proxy)
	_boss_root.add_child(area)

	# 转发受击函数到插件主节点
	var hit_proxy := GDScript.new()
	hit_proxy.source_code = """extends Node3D
func on_hit_by_player(from_pos: Vector3, kb: float = 8.0, dmg: float = 30.0, wname: String = "拳头") -> void:
	var p := get_parent()
	if p != null and p.has_method("on_hit_by_player"):
		p.call("on_hit_by_player", from_pos, kb, dmg, wname)
"""
	hit_proxy.reload()
	_boss_root.set_script(hit_proxy)


func get_interact_prompt() -> String:
	var era := EraController.current_era if EraController != null else "2008"
	if era == "2026":
		return "按 E 抚摸村口小黄狗"
	if state == BossState.RECONCILED:
		return "按 E 摸摸已和解的小黄狗"
	if nostalgia_only:
		return "按 E 摸摸大黄（纯怀旧模式已开启）"
	return "按 E 迎战「村口大黄 · 獒王」（童年幻想）"


func on_interact() -> void:
	var era := EraController.current_era if EraController != null else "2008"
	var hud := get_tree().current_scene.get_node_or_null("HUD") if is_inside_tree() and get_tree().current_scene != null else null
	if era == "2026":
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", str(_cfg.get("note_2026", "小黄狗摇着尾巴凑近你。")), 3.6)
		return
	if state == BossState.RECONCILED or nostalgia_only:
		if hud != null and hud.has_method("show_toast"):
			hud.call("show_toast", "大黄欢快地叫了两声，摇起了尾巴！", 2.6)
		return
	start_encounter()


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 17
	_hud_layer.visible = false
	add_child(_hud_layer)

	_hp_bar_bg = PanelContainer.new()
	_hp_bar_bg.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hp_bar_bg.offset_left = -220.0
	_hp_bar_bg.offset_right = 220.0
	_hp_bar_bg.offset_top = 68.0
	_hp_bar_bg.offset_bottom = 122.0
	_hud_layer.add_child(_hp_bar_bg)

	var vb := VBoxContainer.new()
	_hp_bar_bg.add_child(vb)
	_hp_lbl = Label.new()
	_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_lbl.add_theme_font_size_override("font_size", 15)
	_hp_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56, 1.0))
	vb.add_child(_hp_lbl)
	_hp_bar = ProgressBar.new()
	_hp_bar.show_percentage = false
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_bar.custom_minimum_size = Vector2(0, 10)
	vb.add_child(_hp_bar)


func _refresh_hud() -> void:
	if _hp_lbl != null:
		var tag := "（眩晕 · 重击 1.45×）" if state == BossState.STUNNED else ""
		_hp_lbl.text = "%s  %d/%d %s" % [str(_cfg.get("name", "村口大黄 · 獒王")), int(ceilf(hp)), int(max_hp), tag]
	if _hp_bar != null:
		_hp_bar.max_value = max_hp
		_hp_bar.value = hp


func _on_era_changed(_era: String) -> void:
	_sync_era()


func _sync_era() -> void:
	if _boss_root == null:
		return
	var era := EraController.current_era if EraController != null else "2008"
	if era == "2026":
		_boss_root.scale = Vector3.ONE * 0.55
		if _label != null:
			_label.text = "村口小黄狗"
		if _hud_layer != null:
			_hud_layer.visible = false
	elif state != BossState.RECONCILED:
		_boss_root.scale = Vector3.ONE
		if _label != null:
			_label.text = "村口大黄 · 獒王\n（按 E 或挥拳开启幻想挑战）"


func _physics_process(delta: float) -> void:
	if _boss_root == null or _player == null or not is_instance_valid(_player):
		return
	if nostalgia_only or state == BossState.IDLE or state == BossState.RECONCILED:
		return
	var ppos := _player.global_position
	var to_p := Vector3(ppos.x - _boss_root.global_position.x, 0.0, ppos.z - _boss_root.global_position.z)
	if to_p.length() > 32.0:
		state = BossState.IDLE
		if _hud_layer != null:
			_hud_layer.visible = false
		return

	match state:
		BossState.WINDUP:
			if to_p.length_squared() > 0.01:
				_boss_root.rotation.y = atan2(to_p.x, to_p.z)
			_state_timer -= delta
			if _body_mat != null:
				_body_mat.emission_enabled = true
				_body_mat.emission = Color(1.0, 0.24, 0.14)
				_body_mat.emission_energy_multiplier = 0.8 + 0.6 * sin(_state_timer * 18.0)
			if _state_timer <= 0.0:
				_lunge_dir = to_p.normalized() if to_p.length_squared() > 0.01 else Vector3.FORWARD
				_state_timer = 0.62
				state = BossState.LUNGE
				if _body_mat != null:
					_body_mat.emission_enabled = false
		BossState.LUNGE:
			var spd := float(_cfg.get("lunge_speed", 6.8))
			_boss_root.global_position += _lunge_dir * spd * delta
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = BossState.STUNNED
				_state_timer = float(_cfg.get("stun_sec", 1.6))
				_refresh_hud()
		BossState.STUNNED:
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = BossState.WINDUP
				_state_timer = float(_cfg.get("windup_sec", 0.9))
				_refresh_hud()
