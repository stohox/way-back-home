## 开放小镇武器召唤与 GTA 式格斗/警匪追捕插件（TownSandboxCombatPlugin）
##
## 设计规范：
##   - 非 Autoload；通过 FeatureFlags.is_enabled("town_sandbox_combat") 条件挂载到 TownWorld
##   - 第三人称（默认）：武器严格挂载至角色右手骨骼 `Hand.R`（`BoneAttachment3D`）+ 上身持械/拳击架势与挥击骨骼动画；绝不把巨大武器/球体贴在镜头前！
##   - 第一人称（按 V 切换后）：仅在 1P 模式下显示镜头右下角持枪/持斧视图；拳头无虚假悬浮球体
##   - 槽位 `0空手` / `1拳击`（徒手护面架势，也可直接按 J/移动端出拳键自动进拳击出拳！）/ `2斧头` / `3菜刀` / `4手枪` / `5猎枪`
##   - GTA 式打击反馈：CombatSfxSynth 真实音效、顿帧 hitstop、镜头震动、枪口焰光、命中准星 ×、击退闪白、周边路人惊慌奔逃
##   - GTA 式民警追捕：内置 TownPoliceSystem，2026 年出动深藏青民警（红蓝爆闪+警笛），2008 年联动 WantedStarsSystem + 联防队就近追捕
class_name TownSandboxCombatPlugin
extends Node3D

const CONFIG_PATH := "res://data/town_sandbox_combat.json"

signal weapon_changed(slot: int, weapon_id: String, weapon_name: String)
signal attack_executed(weapon_id: String, hits: int)

var _unarmed: Dictionary = {}
var _weapons: Dictionary = {}
var _active_slot: int = 0
var _cooldown_left: float = 0.0
var _punch_hand: int = 0
var _combo_idx: int = 0
var _attack_anim_timer: float = 0.0
var _attack_anim_dur: float = 0.25
var _attack_anim_kind: String = "fists"
var _unarmed_pose_timer: float = 0.0
var _cam_shake_amp: float = 0.0

var _player: CharacterBody3D = null
var _fp_anchor: Node3D = null
var _fp_model: Node3D = null
var _tp_attaches: Dictionary = {} # era -> BoneAttachment3D
var _tp_models: Dictionary = {}   # era -> Node3D
var _hud: TownSandboxHud = null
var _police: TownPoliceSystem = null
var _is_setup: bool = false
var _weapon_cache: Dictionary = {}
var _hitstop_active: bool = false
var _last_is_tp: bool = true
var _last_era: String = "2008"


func _ready() -> void:
	if _weapons.is_empty():
		load_config(CONFIG_PATH)


func load_config(path: String = CONFIG_PATH) -> bool:
	_weapons.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	var d_all := json.data as Dictionary
	var u: Variant = d_all.get("unarmed", {})
	if u is Dictionary and not (u as Dictionary).is_empty():
		_unarmed = (u as Dictionary).duplicate(true)
	else:
		_unarmed = {"id": "fists", "slot": 0, "name": "空手", "kind": "melee", "range": 2.45, "damage": 32.0, "knockback": 8.5, "cooldown": 0.28, "hit_radius": 1.05}
	var arr: Array = d_all.get("weapons", [])
	for item in arr:
		if item is Dictionary:
			var d := item as Dictionary
			_weapons[int(d.get("slot", 0))] = d
	return not _weapons.is_empty()


func setup(player_ref: CharacterBody3D) -> void:
	if _is_setup:
		_player = player_ref
		return
	if _weapons.is_empty():
		load_config(CONFIG_PATH)
	_player = player_ref

	_hud = TownSandboxHud.new()
	_hud.name = "TownSandboxHud"
	_hud.weapon_selected.connect(equip_slot)
	_hud.attack_pressed.connect(_on_attack_button)
	_hud.wanted_exit_pressed.connect(func() -> void:
		if _police != null:
			_police.exit_wanted_voluntarily()
	)
	add_child(_hud)

	_police = TownPoliceSystem.new()
	_police.name = "TownPoliceSystem"
	_police.wanted_changed.connect(_on_wanted_changed)
	_police.player_busted.connect(_on_player_busted)
	add_child(_police)
	_police.setup(_player)

	_ensure_tp_hand_attachments()
	_ensure_fp_anchor()
	_is_setup = true


func get_police_system() -> TownPoliceSystem:
	return _police


func get_active_slot() -> int:
	return _active_slot


func get_active_weapon() -> Dictionary:
	if _active_slot == 0:
		return _unarmed.duplicate(true)
	return (_weapons.get(_active_slot, {}) as Dictionary).duplicate(true)


func get_tp_weapon_node(era: String = "") -> Node3D:
	var key := era if not era.is_empty() else _get_current_era()
	return _tp_models.get(key) as Node3D


func get_tp_hand_attachment(era: String = "") -> BoneAttachment3D:
	var key := era if not era.is_empty() else _get_current_era()
	return _tp_attaches.get(key) as BoneAttachment3D


func _get_current_era() -> String:
	return EraController.current_era if EraController != null else "2026"


func _ensure_fp_anchor() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var cam := _player.find_child("Camera3D", true, false) as Node3D
	if cam == null:
		return
	_fp_anchor = cam.get_node_or_null("SandboxFPAnchor") as Node3D
	if _fp_anchor == null:
		_fp_anchor = Node3D.new()
		_fp_anchor.name = "SandboxFPAnchor"
		cam.add_child(_fp_anchor)


func _ensure_tp_hand_attachments() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if GameState != null and not GameState.character_changed.is_connected(_on_player_character_changed):
		GameState.character_changed.connect(_on_player_character_changed)
	var active_cid := GameState.selected_character_id if GameState != null else "default"
	var keys := ["2008", "2026"] if active_cid == "default" else [active_cid]
	for era in keys:
		if _tp_attaches.has(era) and is_instance_valid(_tp_attaches[era]):
			continue
		var skel: Skeleton3D = null
		if active_cid != "default" and _player.has_method("get_active_skeleton"):
			skel = _player.call("get_active_skeleton") as Skeleton3D
		elif _player.has_method("get_skeleton_for_era"):
			skel = _player.call("get_skeleton_for_era", era) as Skeleton3D
		if skel == null:
			var model := _player.get_node_or_null("VisualPivot/Model" + era)
			if model != null:
				skel = model.find_child("Skeleton3D", true, false) as Skeleton3D
		if skel != null and skel.find_bone("Hand.R") != -1:
			var ba := BoneAttachment3D.new()
			ba.name = "SandboxHandR_" + era
			ba.bone_name = "Hand.R"
			skel.add_child(ba)
			_tp_attaches[era] = ba


func _on_player_character_changed(_cid: String) -> void:
	for k in _tp_attaches.keys():
		var ba: Node = _tp_attaches[k]
		if ba != null and is_instance_valid(ba):
			ba.queue_free()
	_tp_attaches.clear()
	_tp_models.clear()
	call_deferred("_rebuild_weapon_visuals")


func equip_slot(slot: int) -> void:
	if slot != 0 and not _weapons.has(slot):
		return
	if slot == _active_slot and slot != 0:
		slot = 0
	_active_slot = slot
	_rebuild_weapon_visuals()
	_sync_pose()
	if _hud != null:
		_hud.set_active_slot(_active_slot)

	var w: Dictionary = _unarmed if _active_slot == 0 else _weapons.get(_active_slot, {})
	var wid := str(w.get("id", "fists"))
	var wname := str(w.get("name", "空手"))
	weapon_changed.emit(_active_slot, wid, wname)

	var scene := get_tree().current_scene if is_inside_tree() else null
	var hud := scene.get_node_or_null("HUD") if scene != null else null
	if hud != null and hud.has_method("show_toast"):
		if _active_slot == 0:
			hud.call("show_toast", "已收起武器（空手状态左键 / J 直接出拳）", 1.8)
		else:
			hud.call("show_toast", "已装备：%s（%s · 0/X 收起）" % [wname, str(w.get("hint", "左键攻击"))], 2.2)


func _rebuild_weapon_visuals() -> void:
	# 清理旧模型
	if _fp_model != null and is_instance_valid(_fp_model):
		_fp_model.queue_free()
		_fp_model = null
	for era in _tp_models.keys():
		var m: Node3D = _tp_models[era]
		if m != null and is_instance_valid(m):
			m.queue_free()
	_tp_models.clear()

	# 空手（slot 0）绝不挂载任何虚假球体或武器模型
	if _active_slot == 0:
		return

	var w: Dictionary = _weapons.get(_active_slot, {})
	var wid := str(w.get("id", ""))
	var model_path := str(w.get("model_path", ""))
	if model_path.is_empty():
		return
	var packed := _load_weapon_packed(model_path)
	if packed == null:
		return

	# 1. 第三人称：严格挂载到双年代骨架 `Hand.R` BoneAttachment3D
	_ensure_tp_hand_attachments()
	for era in _tp_attaches.keys():
		var ba: BoneAttachment3D = _tp_attaches[era]
		if ba == null or not is_instance_valid(ba):
			continue
		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		_disable_shadows_recursive(inst)
		_apply_hand_r_transform(inst, wid, era == "2008")
		ba.add_child(inst)
		_tp_models[era] = inst

	# 2. 第一人称：仅在 1P 视角显示镜头视图模型
	_ensure_fp_anchor()
	if _fp_anchor != null:
		var fp_inst := packed.instantiate() as Node3D
		if fp_inst != null:
			_disable_shadows_recursive(fp_inst)
			var sc := float(w.get("scale", 0.80)) * 0.85
			fp_inst.scale = Vector3(sc, sc, sc)
			var off: Array = w.get("offset", [0.24, -0.22, -0.44])
			if off.size() >= 3:
				fp_inst.position = Vector3(float(off[0]), float(off[1]), float(off[2]))
			var rot: Array = w.get("rot_deg", [0.0, 180.0, 0.0])
			if rot.size() >= 3:
				fp_inst.rotation_degrees = Vector3(float(rot[0]), float(rot[1]), float(rot[2]))
			_fp_anchor.add_child(fp_inst)
			_fp_model = fp_inst

	_sync_camera_mode_visibility()


## 复用 combat_component.gd 实测验证的 Hand.R 掌心坐标系（+Y 沿手指方向，-Z 为拇指方向）
func _apply_hand_r_transform(inst: Node3D, wid: String, is_child: bool) -> void:
	var child_mul := 0.84 if is_child else 1.0
	match wid:
		"fire_axe":
			inst.position = Vector3(-0.02, 0.08, 0.0)
			inst.basis = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI)
			inst.scale = Vector3.ONE * (1.06 * child_mul)
		"cleaver":
			inst.position = Vector3(-0.02, 0.07, 0.0)
			inst.basis = Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI)
			inst.scale = Vector3.ONE * (0.54 * child_mul)
		"pistol":
			inst.position = Vector3(-0.02, 0.07, 0.02)
			inst.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			inst.scale = Vector3.ONE * (0.95 * child_mul)
		"shotgun":
			inst.position = Vector3(-0.02, 0.06, 0.02)
			inst.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			inst.scale = Vector3.ONE * (0.92 * child_mul)
		_:
			inst.position = Vector3(-0.02, 0.07, 0.0)
			inst.scale = Vector3.ONE * (0.90 * child_mul)


func _load_weapon_packed(model_path: String) -> PackedScene:
	if _weapon_cache.has(model_path):
		return _weapon_cache[model_path] as PackedScene
	if ResourceLoader.exists(model_path):
		var packed := load(model_path) as PackedScene
		_weapon_cache[model_path] = packed
		return packed
	return null


func _disable_shadows_recursive(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_disable_shadows_recursive(c)


func _sync_camera_mode_visibility() -> void:
	var is_tp := true
	if _player != null and is_instance_valid(_player):
		is_tp = bool(_player.get("is_third_person"))
	_last_is_tp = is_tp
	var cur_era := _get_current_era()
	_last_era = cur_era
	if _fp_model != null and is_instance_valid(_fp_model):
		_fp_model.visible = not is_tp
	for era in _tp_models.keys():
		var m: Node3D = _tp_models[era]
		if m != null and is_instance_valid(m):
			m.visible = is_tp and (era == cur_era)


func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if _attack_anim_timer > 0.0:
		_attack_anim_timer = maxf(0.0, _attack_anim_timer - delta)
	if _unarmed_pose_timer > 0.0:
		_unarmed_pose_timer = maxf(0.0, _unarmed_pose_timer - delta)
	if _hud != null and is_inside_tree():
		_hud.set_hud_visible(not _is_input_blocked())

	if _player != null and is_instance_valid(_player):
		# 镜头模式或年代变化时同步武器显隐
		var tp_now := bool(_player.get("is_third_person"))
		var era_now := _get_current_era()
		if tp_now != _last_is_tp or era_now != _last_era:
			_sync_camera_mode_visibility()

		# 衰减镜头震动
		if _cam_shake_amp > 0.001:
			_cam_shake_amp = move_toward(_cam_shake_amp, 0.0, delta * 0.55)
			var shake := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * _cam_shake_amp
			_player.set("external_cam_shake", shake)
		elif (_player.get("external_cam_shake") as Vector3).length_squared() > 0.00001 and not bool(_player.get("combat_mode_active")):
			_player.set("external_cam_shake", Vector3.ZERO)

		_sync_pose()


func _sync_pose() -> void:
	if _player == null or not is_instance_valid(_player) or not _player.has_method("set_sandbox_pose"):
		return
	# 游泳时关闭战斗架势，确保自由泳动作纯净不被覆盖
	if bool(_player.get("is_swimming")):
		_player.call("set_sandbox_pose", false, {})
		return
	# 空手平时完全自然放松；只有出拳瞬间举臂出拳（左键即拳，无需装备）
	if _active_slot == 0 and _unarmed_pose_timer <= 0.0:
		_player.call("set_sandbox_pose", false, {})
		return
	var is_tp := bool(_player.get("is_third_person"))
	if not is_tp:
		_player.call("set_sandbox_pose", false, {})
		return

	var swing_p := 0.0
	if _attack_anim_timer > 0.0 and _attack_anim_dur > 0.01:
		var raw := 1.0 - (_attack_anim_timer / _attack_anim_dur)
		swing_p = sin(clampf(raw, 0.0, 1.0) * PI)

	var pose := {}
	if _active_slot == 0:
		# 空手直拳（干净短促：扭腰 + 单手前伸，不长期僵硬举手）
		var right_punch := swing_p if _punch_hand == 0 else 0.0
		var left_punch := swing_p if _punch_hand == 1 else 0.0
		pose = {
			"spine_yaw": (left_punch - right_punch) * 26.0,
			"spine_pitch": swing_p * 12.0,
			"uarm_r_pitch": -78.0 * right_punch,
			"uarm_r_yaw": 0.0,
			"uarm_r_roll": 0.0,
			"larm_r_pitch": lerpf(-12.0, -4.0, right_punch),
			"uarm_l_pitch": -78.0 * left_punch,
			"uarm_l_yaw": 0.0,
			"uarm_l_roll": 0.0,
			"larm_l_pitch": lerpf(-12.0, -4.0, left_punch),
		}
	elif _active_slot == 1 or _active_slot == 2:
		# 近战持斧/持刀：贴身自然握持 + 紧凑挥砍连招
		if _attack_anim_timer > 0.0:
			var t := 1.0 - (_attack_anim_timer / maxf(0.01, _attack_anim_dur))
			if _combo_idx == 2:
				pose = {
					"spine_pitch": lerpf(-12.0, 22.0, t),
					"uarm_r_pitch": lerpf(-108.0, -14.0, t),
					"larm_r_pitch": lerpf(-24.0, -8.0, t),
					"uarm_l_pitch": -18.0,
					"larm_l_pitch": -16.0,
				}
			elif _combo_idx == 0:
				pose = {
					"spine_yaw": lerpf(-22.0, 26.0, t),
					"spine_pitch": lerpf(-4.0, 10.0, t),
					"uarm_r_pitch": lerpf(-96.0, -18.0, t),
					"uarm_r_roll": 0.0,
					"larm_r_pitch": -18.0,
					"uarm_l_pitch": -16.0,
					"larm_l_pitch": -14.0,
				}
			else:
				pose = {
					"spine_yaw": lerpf(24.0, -22.0, t),
					"uarm_r_pitch": lerpf(-16.0, -92.0, t),
					"uarm_r_roll": 0.0,
					"larm_r_pitch": -16.0,
					"uarm_l_pitch": -16.0,
					"larm_l_pitch": -14.0,
				}
		else:
			pose = {
				"spine_yaw": 6.0,
				"uarm_r_pitch": -22.0,
				"uarm_r_yaw": 0.0,
				"uarm_r_roll": 0.0,
				"larm_r_pitch": -34.0,
				"uarm_l_pitch": -8.0,
				"uarm_l_yaw": 0.0,
				"larm_l_pitch": -12.0,
			}
	else:
		# 枪械（3手枪/4猎枪）：自然抬手瞄准 + 开火后坐上跳
		var kick := swing_p * (14.0 if _active_slot == 4 else 8.0)
		pose = {
			"spine_yaw": 8.0,
			"spine_pitch": -kick * 0.2,
			"uarm_r_pitch": -66.0 - kick,
			"uarm_r_yaw": 0.0,
			"larm_r_pitch": -16.0,
			"uarm_l_pitch": -52.0 - kick * 0.5,
			"uarm_l_yaw": 10.0,
			"larm_l_pitch": -24.0 if _active_slot == 4 else -30.0,
		}
	_player.call("set_sandbox_pose", true, pose)


func _is_input_blocked() -> bool:
	if get_tree().paused:
		return true
	if _player == null or not is_instance_valid(_player):
		return true
	if bool(_player.get("input_locked")) or bool(_player.get("is_photo_mode")) or not _player.visible:
		return true
	if DialogueManager != null and DialogueManager.is_active:
		return true
	var scene := get_tree().current_scene
	if scene != null:
		var hud := scene.get_node_or_null("HUD")
		if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
			return true
	return false


func _on_attack_button() -> void:
	perform_attack()


func _unhandled_input(event: InputEvent) -> void:
	if _is_input_blocked():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.alt_pressed:
				return
			match ke.physical_keycode:
				KEY_0, KEY_X:
					if _active_slot != 0:
						equip_slot(0)
						get_viewport().set_input_as_handled()
				KEY_1:
					equip_slot(1); get_viewport().set_input_as_handled()
				KEY_2:
					equip_slot(2); get_viewport().set_input_as_handled()
				KEY_3:
					equip_slot(3); get_viewport().set_input_as_handled()
				KEY_4:
					equip_slot(4); get_viewport().set_input_as_handled()
				KEY_J:
					perform_attack()
					get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# 正常左键即攻击（空手直接出拳，持械挥砍/开枪，无需先装备拳头！）
			if OS.has_feature("android") or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				perform_attack()
				get_viewport().set_input_as_handled()


func perform_attack() -> int:
	if _cooldown_left > 0.0 or _player == null or not is_instance_valid(_player):
		return 0
	var w: Dictionary = _unarmed if _active_slot == 0 else _weapons.get(_active_slot, {})
	if w.is_empty():
		return 0

	var wid := str(w.get("id", "fists"))
	var wname := str(w.get("name", "空手"))
	var kind := str(w.get("kind", "melee"))
	var rng_dist := float(w.get("range", 2.45))
	var dmg := float(w.get("damage", 32.0))
	var kb := float(w.get("knockback", 8.5))
	var cd := maxf(0.14, float(w.get("cooldown", 0.28)))
	_cooldown_left = cd

	# 启动 3P 骨骼挥击/出拳/开火动画
	_attack_anim_kind = kind
	_attack_anim_dur = minf(cd * 0.92, 0.34)
	_attack_anim_timer = _attack_anim_dur
	if wid == "fists":
		_punch_hand = 1 - _punch_hand
		_unarmed_pose_timer = _attack_anim_dur + 0.04
	elif kind == "melee":
		_combo_idx = (_combo_idx + 1) % 3

	_play_fp_attack_anim(kind, wid)
	_play_attack_sfx(kind, wid)

	var in_boss_zone := _is_in_boss_zone()
	if kind == "ranged":
		_spawn_muzzle_flash(wid == "shotgun")
		_add_cam_shake(0.065 if wid == "shotgun" else 0.028)
		# 开枪在小镇本身就制造巨响警报（地域 Boss 战区域内免除通缉干扰！）
		if _police != null and not in_boss_zone:
			_police.report_crime("assault_resident", 18.0 if wid == "shotgun" else 10.0)
	else:
		_add_cam_shake(0.012)

	var aim_origin := _get_aim_origin()
	var aim_dir := _get_aim_direction()
	var hits := 0
	var civilian_hits := 0
	var hit_police := false

	if kind == "melee":
		var res_m := _resolve_melee_hits(aim_origin, aim_dir, rng_dist, float(w.get("hit_radius", 1.15)), dmg, kb, wname)
		hits = int(res_m["hits"])
		civilian_hits = int(res_m["civilian_hits"])
		hit_police = bool(res_m["hit_police"])
	else:
		var pellets := maxi(1, int(w.get("pellets", 1)))
		var spread_deg := float(w.get("spread_deg", 1.5))
		var res_r := _resolve_ranged_hits(aim_origin, aim_dir, rng_dist, pellets, spread_deg, dmg, kb, wname)
		hits = int(res_r["hits"])
		civilian_hits = int(res_r["civilian_hits"])
		hit_police = bool(res_r["hit_police"])

	if hits > 0:
		var is_heavy := (wid in ["fire_axe", "cleaver", "shotgun"]) or hit_police
		if wid == "fists" or kind == "melee":
			CombatSfxSynth.play("hit_flesh", -2.0, randf_range(0.88, 1.08))
		if is_heavy:
			CombatSfxSynth.play("stagger_break", -5.5, randf_range(0.92, 1.12))
			_trigger_hitstop(0.042)
		_add_cam_shake(0.055 if is_heavy else 0.032)
		if _hud != null:
			_hud.show_hit_marker(is_heavy)
		# 仅击中真实镇民或警员才触发通缉，击中地域 Boss / 幻想 Boss 绝不报警！
		if _police != null and (civilian_hits > 0 or hit_police):
			_police.report_crime("assault_police" if hit_police else "assault_resident", float(maxi(1, civilian_hits)) * 24.0)

	attack_executed.emit(wid, hits)
	return hits


func _is_in_boss_zone() -> bool:
	if not is_inside_tree() or _player == null or not is_instance_valid(_player):
		return false
	var ppos := _player.global_position
	for grp in ["qiaoxi_world_boss", "fantasy_bosses"]:
		for node in get_tree().get_nodes_in_group(grp):
			if node is Node3D and is_instance_valid(node) and (node as Node3D).visible:
				var npos := (node as Node3D).global_position
				if Vector2(ppos.x - npos.x, ppos.z - npos.z).length() <= 32.0:
					return true
	return false


func _collect_targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not is_inside_tree():
		return out
	for grp in ["town_residents", "town_police", "wanted_chasers", "fantasy_bosses"]:
		for node in get_tree().get_nodes_in_group(grp):
			if node is Node3D and is_instance_valid(node) and (node as Node3D).visible:
				out.append(node as Node3D)
	return out


func _resolve_melee_hits(origin: Vector3, dir: Vector3, reach: float, radius: float, dmg: float, kb: float, wname: String) -> Dictionary:
	var hit_count := 0
	var civilian_hits := 0
	var hit_police := false
	var ppos := _player.global_position
	var fwd := Vector3(dir.x, 0.0, dir.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = -_player.global_transform.basis.z.normalized()
	for res in _collect_targets():
		var target_center := res.global_position + Vector3(0.0, 0.95, 0.0)
		var to_npc := res.global_position - ppos
		to_npc.y = 0.0
		var dist := to_npc.length()
		if dist > reach + radius:
			continue
		var fwd_dot := to_npc.normalized().dot(fwd) if dist > 0.05 else 1.0
		if fwd_dot < 0.15 and dist > radius:
			continue
		if res.has_method("on_hit_by_player"):
			res.call("on_hit_by_player", ppos, kb, dmg, wname)
			hit_count += 1
			if res.is_in_group("town_police"):
				hit_police = true
			elif not res.is_in_group("fantasy_bosses") and not res.is_in_group("qiaoxi_world_boss"):
				civilian_hits += 1
			_spawn_hit_fx(target_center, Color(1.0, 0.84, 0.45, 0.92))
	return {"hits": hit_count, "civilian_hits": civilian_hits, "hit_police": hit_police}


func _resolve_ranged_hits(origin: Vector3, dir: Vector3, reach: float, pellets: int, spread_deg: float, dmg: float, kb: float, wname: String) -> Dictionary:
	var hit_count := 0
	var civilian_hits := 0
	var hit_police := false
	var spread_rad := deg_to_rad(spread_deg)
	var targets := _collect_targets()
	for _pi in range(pellets):
		var sdir := (dir + Vector3(randf_range(-spread_rad, spread_rad), randf_range(-spread_rad * 0.6, spread_rad * 0.6), randf_range(-spread_rad, spread_rad))).normalized()
		var best_node: Node3D = null
		var best_t := reach
		var best_pt := Vector3.ZERO
		for res in targets:
			var c := res.global_position + Vector3(0.0, 0.95, 0.0)
			var to_c := c - origin
			var proj := to_c.dot(sdir)
			if proj <= 0.2 or proj >= best_t:
				continue
			var perp_sq := (to_c - sdir * proj).length_squared()
			if perp_sq <= 0.62 * 0.62:
				best_t = proj
				best_node = res
				best_pt = origin + sdir * proj
		if best_node != null and best_node.has_method("on_hit_by_player"):
			best_node.call("on_hit_by_player", _player.global_position, kb, dmg, wname)
			_spawn_hit_fx(best_pt, Color(1.0, 0.56, 0.26, 0.95))
			if best_node.is_in_group("town_police"):
				hit_police = true
			elif not best_node.is_in_group("fantasy_bosses") and not best_node.is_in_group("qiaoxi_world_boss"):
				civilian_hits += 1
			hit_count += 1
	return {"hits": hit_count, "civilian_hits": civilian_hits, "hit_police": hit_police}


func _play_fp_attack_anim(kind: String, wid: String) -> void:
	if _fp_model == null or not is_instance_valid(_fp_model) or not _fp_model.visible:
		return
	var tw := create_tween()
	if kind == "melee":
		var orig_r := _fp_model.rotation_degrees
		tw.tween_property(_fp_model, "rotation_degrees", orig_r + Vector3(44.0, 0.0, -32.0), 0.09)
		tw.tween_property(_fp_model, "rotation_degrees", orig_r, 0.16)
	else:
		var orig_p := _fp_model.position
		var orig_r := _fp_model.rotation_degrees
		tw.set_parallel(true)
		tw.tween_property(_fp_model, "position", orig_p + Vector3(0.0, 0.02, 0.09), 0.05)
		tw.tween_property(_fp_model, "rotation_degrees", orig_r + Vector3(11.0, 0.0, 0.0), 0.05)
		tw.chain().set_parallel(true)
		tw.tween_property(_fp_model, "position", orig_p, 0.12)
		tw.tween_property(_fp_model, "rotation_degrees", orig_r, 0.12)


func _play_attack_sfx(kind: String, wid: String) -> void:
	if wid == "fists":
		CombatSfxSynth.play("melee_swing", -4.0, randf_range(1.12, 1.32))
	elif kind == "melee":
		CombatSfxSynth.play("heavy_slash", -3.0, randf_range(0.92, 1.15))
	elif wid == "shotgun":
		CombatSfxSynth.play("shotgun_blast", -1.0, randf_range(0.94, 1.04))
	else:
		CombatSfxSynth.play("pistol_fire", -2.0, randf_range(0.96, 1.08))


func _spawn_muzzle_flash(is_big: bool) -> void:
	if not is_inside_tree():
		return
	var pos := _get_aim_origin() + _get_aim_direction() * 0.75
	var cur_era := _get_current_era()
	if bool(_player.get("is_third_person")) and _tp_attaches.has(cur_era):
		var ba: BoneAttachment3D = _tp_attaches[cur_era]
		if is_instance_valid(ba):
			pos = ba.global_position + _get_aim_direction() * (0.65 if is_big else 0.35)
	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.14 if is_big else 0.08
	sm.height = sm.radius * 2.0
	flash.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.88, 0.42, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.25)
	mat.emission_energy_multiplier = 6.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash.material_override = mat
	flash.global_position = pos
	add_child(flash)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.76, 0.32)
	l.light_energy = 5.0 if is_big else 3.0
	l.omni_range = 6.5
	l.shadow_enabled = false
	flash.add_child(l)
	var tw := create_tween()
	tw.tween_property(flash, "scale", Vector3(2.0, 2.0, 2.0), 0.07)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.07)
	tw.tween_callback(flash.queue_free)


func _spawn_hit_fx(world_pos: Vector3, col: Color) -> void:
	if not is_inside_tree():
		return
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.08
	tm.outer_radius = 0.12
	ring.mesh = tm
	ring.global_position = world_pos
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = col
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	add_child(ring)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(3.4, 3.4, 3.4), 0.20)
	tw.tween_property(rmat, "albedo_color:a", 0.0, 0.20)
	tw.chain().tween_callback(ring.queue_free)

	for _i in range(4):
		var sp := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, 0.05, 0.05)
		sp.mesh = sm
		sp.material_override = rmat
		sp.global_position = world_pos
		add_child(sp)
		var d := Vector3(randf_range(-1.0, 1.0), randf_range(0.2, 1.2), randf_range(-1.0, 1.0)).normalized()
		var stw := create_tween()
		stw.tween_property(sp, "global_position", world_pos + d * randf_range(0.45, 0.95), 0.22)
		stw.tween_callback(sp.queue_free)


func _add_cam_shake(amount: float) -> void:
	_cam_shake_amp = maxf(_cam_shake_amp, amount)


func _trigger_hitstop(duration: float) -> void:
	if _hitstop_active or DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	_hitstop_active = true
	Engine.time_scale = 0.22
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0
	_hitstop_active = false


func _on_wanted_changed(stars: int, _heat: float, is_evading: bool, status_text: String) -> void:
	if _hud != null:
		var top_y := 86.0
		if _get_current_era() == "2008" and is_inside_tree():
			var scene := get_tree().current_scene
			if scene != null and scene.find_child("WantedStarsHud", true, false) != null:
				top_y = 194.0
		_hud.set_wanted_state(stars, is_evading, status_text, top_y)


func _on_player_busted(_era: String, title: String, subtitle: String) -> void:
	equip_slot(0)
	if _hud != null:
		_hud.show_busted_banner(title, subtitle)


func _get_aim_origin() -> Vector3:
	var cam := _player.find_child("Camera3D", true, false) as Camera3D
	if cam != null:
		return cam.global_position
	return _player.global_position + Vector3(0.0, 1.35, 0.0)


func _get_aim_direction() -> Vector3:
	var cam := _player.find_child("Camera3D", true, false) as Camera3D
	if cam != null:
		return -cam.global_transform.basis.z.normalized()
	return -_player.global_transform.basis.z.normalized()
