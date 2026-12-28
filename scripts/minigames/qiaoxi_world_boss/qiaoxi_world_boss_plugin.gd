## 桥西地域 Boss「桥西剑鬼 · 万般机巧，风霜旧影」（QiaoxiWorldBossPlugin）
##
## 完整复刻并超越原神地域 Boss 5 段式闭环（零侵入 player.gd / hud.gd）：
##   1. 选址桥西古渡坪 (-100, 0.05, -60)：半径 22m 零树零田零建筑，距「桥西下河滩」57m / 「张塝大桥桥心」84m
##   2. 直径 36m 青石圆阵 + 外圈 8 根古石灯柱（场内零障碍）
##   3. 3A 表现层：自定义 Fresnel 霜蓝战气+受击闪白+消散 Shader、双悬浮鬼面、天降傀儡丝线、霜刃太刀 + 实时刀光弧带、
##      后撤残影分身、六边形冰霜晶格阵预警 Shader、镜头 FOV 呼吸与微顿帧
##   4. 零代码模型热替换：优先加载 assets/models/bosses/boss_qiaoxi.glb，否则用 npc_opera_xiaosheng.glb (1.58x) 增强骨骼
##   5. 击败同秒刷出实体「桥西征讨宝匣」(物理层 2) → 开箱触发电影黑边横排宣纸奖品卡（免体力）
class_name QiaoxiWorldBossPlugin
extends Node3D

const CONFIG_PATH := "res://data/qiaoxi_world_boss.json"
const MODULE_KEY := "qiaoxi_world_boss"
const AURA_SHADER_PATH := "res://assets/shaders/boss_kenki_aura.gdshader"
const TELEGRAPH_SHADER_PATH := "res://assets/shaders/boss_ground_telegraph.gdshader"
const SLASH_VFX_SHADER_PATH := "res://assets/shaders/vfx_ink_flame_slash.gdshader"
const SPARK_SHADER_PATH := "res://assets/shaders/vfx_spark_particle.gdshader"

enum State {
	DORMANT,
	AWAKENING,
	COMBAT_IDLE,
	CRESCENT_WAVE,
	TWIN_MASK_DASH,
	FROST_HEX_SLAM,
	STUNNED,
	DEFEATED_DISSOLVE,
	CHEST_WAITING,
	RESPAWN_COOLDOWN,
}

signal encounter_started(boss_name: String)
signal phase_changed(phase: int)
signal boss_defeated(clear_time_sec: float)
signal chest_claimed(rewards: Array)
signal party_hp_changed(char_id: String, hp: float, max_hp: float)

const CHAR_MAX_HP := {
	"default": 1000.0,
	"xiaoying": 900.0,
	"kunkun": 1100.0,
}
const CHAR_SHORT_NAMES := {
	"default": "默认主角",
	"xiaoying": "小樱",
	"kunkun": "坤坤",
}
const HEAL_COOLDOWN_SEC := 4.0
const HEAL_RATIO := 0.35

var state: State = State.DORMANT
var phase: int = 1
var hp: float = 960.0
var max_hp: float = 960.0
var char_hp: Dictionary = {"default": 1000.0, "xiaoying": 900.0, "kunkun": 1100.0}
var heal_charges: int = 3
var max_heal_charges: int = 3
var heal_cooldown: float = 0.0
var arena_center: Vector3 = Vector3(-100.0, 0.05, -60.0)
var arena_radius: float = 18.0

var _cfg: Dictionary = {}
var _player: Node3D = null
var _hud: QiaoxiBossHud = null
var _arena_root: Node3D = null
var _boss_root: Node3D = null
var _visual_pivot: Node3D = null
var _sword_pivot: Node3D = null
var _mask_left: Node3D = null
var _mask_right: Node3D = null
var _strings_root: Node3D = null
var _aura_mats: Array[ShaderMaterial] = []
var _telegraph_mesh: MeshInstance3D = null
var _telegraph_mat: ShaderMaterial = null
var _ribbon_mesh: ImmediateMesh = null
var _ribbon_inst: MeshInstance3D = null
var _ribbon_points: Array[Dictionary] = []
var _blade_tip_marker: Node3D = null
var _blade_base_marker: Node3D = null
var _boss_anim_player: AnimationPlayer = null
var _boss_current_anim: String = ""
var _chest: QiaoxiBossChest = null
var _respawn_label: Label3D = null
var _projectiles: Array[Dictionary] = []

var _state_timer: float = 0.0
var _post_respawn_grace: float = 0.0
var _skill_phase_done: bool = false
var _attack_index: int = 0
var _fight_elapsed: float = 0.0
var _banner_shown: bool = false
var _hit_flash_timer: float = 0.0
var _dissolve_val: float = 0.0
var _player_invuln_timer: float = 0.0
var _fov_kick: float = 0.0
var _base_cam_fov: float = 75.0
var _anim_t: float = 0.0
var _is_setup: bool = false
var _used_model_path: String = ""


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	_cfg = j.data as Dictionary
	var ac: Array = _cfg.get("arena_center", [-100.0, 0.05, -60.0])
	if ac.size() >= 3:
		arena_center = Vector3(float(ac[0]), float(ac[1]), float(ac[2]))
	arena_radius = float(_cfg.get("arena_radius", 18.0))
	max_hp = float(_cfg.get("max_hp", 960.0))
	hp = max_hp
	_reset_all_party_hp()
	return true


func setup(player_ref: Node3D) -> void:
	if _is_setup:
		_player = player_ref
		return
	if _cfg.is_empty():
		load_config(CONFIG_PATH)
	_player = player_ref
	_build_arena()
	_build_boss_actor()
	_build_telegraph_and_ribbon()
	_hud = QiaoxiBossHud.new()
	_hud.name = "QiaoxiBossHud"
	add_child(_hud)
	_hud.reward_closed.connect(_on_reward_closed)
	_hud.heal_requested.connect(use_heal_item)
	if GameState != null and not GameState.character_changed.is_connected(_on_active_character_changed):
		GameState.character_changed.connect(_on_active_character_changed)
	_set_dormant_pose()
	_is_setup = true


func _reset_all_party_hp() -> void:
	for cid in CHAR_MAX_HP.keys():
		char_hp[cid] = float(CHAR_MAX_HP[cid])
		party_hp_changed.emit(str(cid), float(char_hp[cid]), float(CHAR_MAX_HP[cid]))
	heal_charges = max_heal_charges
	heal_cooldown = 0.0
	_sync_active_char_hud()


func get_active_char_id() -> String:
	return GameState.selected_character_id if GameState != null else "default"


func get_character_hp(cid: String) -> float:
	var key := cid if CHAR_MAX_HP.has(cid) else "default"
	return float(char_hp.get(key, float(CHAR_MAX_HP[key])))


func get_character_max_hp(cid: String) -> float:
	var key := cid if CHAR_MAX_HP.has(cid) else "default"
	return float(CHAR_MAX_HP[key])


func is_character_alive(cid: String) -> bool:
	return get_character_hp(cid) > 0.5


func get_respawn_remaining() -> float:
	if state == State.RESPAWN_COOLDOWN:
		return maxf(0.0, _state_timer)
	return 0.0


func _sync_active_char_hud() -> void:
	if _hud == null:
		return
	var cid := get_active_char_id()
	_hud.update_player_hp(get_character_hp(cid), get_character_max_hp(cid), str(CHAR_SHORT_NAMES.get(cid, cid)))
	_hud.update_heal_button(heal_charges, heal_cooldown)


func _on_active_character_changed(_cid: String) -> void:
	_sync_active_char_hud()


func use_heal_item() -> bool:
	var cid := get_active_char_id()
	var cur := get_character_hp(cid)
	var mx := get_character_max_hp(cid)
	if heal_charges <= 0 or heal_cooldown > 0.05 or cur <= 0.0 or cur >= mx - 0.5:
		return false
	heal_charges -= 1
	heal_cooldown = HEAL_COOLDOWN_SEC
	var gain := roundf(mx * HEAL_RATIO)
	var next_hp := minf(mx, cur + gain)
	char_hp[cid] = next_hp
	party_hp_changed.emit(cid, next_hp, mx)
	_sync_active_char_hud()
	if _hud != null and _player != null and is_instance_valid(_player):
		_hud.spawn_heal_popup(_player.global_position + Vector3(0.0, 1.9, 0.0), next_hp - cur)
	if AudioBus != null and AudioBus.has_method("play_sfx"):
		AudioBus.play_sfx("ui_click", -2.0)
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not (state in [State.AWAKENING, State.COMBAT_IDLE, State.CRESCENT_WAVE, State.TWIN_MASK_DASH, State.FROST_HEX_SLAM, State.STUNNED]):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_H:
			# 仅非驾车状态响应 H 键使用补给回血
			if _player != null and _player.get("is_in_vehicle") == true:
				return
			if use_heal_item():
				get_viewport().set_input_as_handled()


func get_boss_node() -> Node3D:
	return _boss_root


func get_map_marker_info() -> Dictionary:
	var defeats := int(GameState.get_module_value(MODULE_KEY, "defeats", 0)) if GameState != null else 0
	return {
		"id": str(_cfg.get("boss_id", "qiaoxi_kenki")),
		"name": str(_cfg.get("name", "桥西剑鬼")),
		"region": str(_cfg.get("region_banner", "桥西古渡坪")),
		"position": arena_center,
		"defeated_count": defeats,
		"is_active": state != State.RESPAWN_COOLDOWN and state != State.CHEST_WAITING,
	}


func _build_arena() -> void:
	_arena_root = Node3D.new()
	_arena_root.name = "QiaoxiBluestoneArena"
	_arena_root.position = arena_center
	add_child(_arena_root)

	# 直径 36m 雕刻青石圆阵（复用现有 opera_bluestone PBR 贴图，零新增包体）
	var disc := MeshInstance3D.new()
	disc.name = "ArenaBluestoneDisc"
	var cyl := CylinderMesh.new()
	cyl.top_radius = arena_radius
	cyl.bottom_radius = arena_radius + 0.9
	cyl.height = 0.24
	cyl.radial_segments = 48
	disc.mesh = cyl
	disc.position = Vector3(0.0, 0.06, 0.0)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.56, 0.60, 0.62)
	dmat.roughness = 0.72
	dmat.uv1_scale = Vector3(8.0, 8.0, 1.0)
	if ResourceLoader.exists("res://assets/textures/opera_bluestone_albedo.png"):
		dmat.albedo_texture = load("res://assets/textures/opera_bluestone_albedo.png") as Texture2D
	if ResourceLoader.exists("res://assets/textures/opera_bluestone_normal.png"):
		dmat.normal_enabled = true
		dmat.normal_texture = load("res://assets/textures/opera_bluestone_normal.png") as Texture2D
	disc.material_override = dmat
	_arena_root.add_child(disc)

	# 外圈青石嵌金流动境界环（Shader 驱动，自然融入青石擂台，告别塑料亮管！）
	var rim := MeshInstance3D.new()
	rim.name = "ArenaInlaidGoldRim"
	var rim_quad := QuadMesh.new()
	var rim_diam := (arena_radius + 0.35) * 2.0
	rim_quad.size = Vector2(rim_diam, rim_diam)
	rim_quad.orientation = PlaneMesh.FACE_Y
	rim.mesh = rim_quad
	rim.position = Vector3(0.0, 0.195, 0.0)
	var rim_shader := load(TELEGRAPH_SHADER_PATH) as Shader if ResourceLoader.exists(TELEGRAPH_SHADER_PATH) else null
	if rim_shader != null:
		var rmat := ShaderMaterial.new()
		rmat.shader = rim_shader
		rmat.set_shader_parameter("u_mode", 2)
		rmat.set_shader_parameter("u_color", Color(1.0, 0.64, 0.18, 1.0))
		rmat.set_shader_parameter("u_alpha", 0.88)
		rim.material_override = rmat
	_arena_root.add_child(rim)

	# 外圈柔和霜青境界环（若放入精致石灯柱资产 prop_arena_stone_lantern.glb 则自动热替换挂载；无成品时不放置粗糙方块柱/圆球）
	const LANTERN_GLB := "res://assets/models/props/prop_arena_stone_lantern.glb"
	var lantern_packed := PlatformProfile.load_model_scene(LANTERN_GLB)
	if lantern_packed != null:
		for i in range(8):
			var ang := float(i) * (TAU / 8.0) + 0.2
			var pnode := lantern_packed.instantiate() as Node3D
			if pnode != null:
				pnode.position = Vector3(cos(ang) * (arena_radius + 0.8), 0.0, sin(ang) * (arena_radius + 0.8))
				pnode.rotation.y = -ang + PI * 0.5
				_arena_root.add_child(pnode)


	_respawn_label = Label3D.new()
	_respawn_label.name = "BossRespawnCountdown3D"
	_respawn_label.position = Vector3(0.0, 2.4, 0.0)
	_respawn_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_respawn_label.font_size = 38
	_respawn_label.outline_size = 7
	_respawn_label.modulate = Color(1.0, 0.86, 0.48, 0.96)
	_respawn_label.visible = false
	_arena_root.add_child(_respawn_label)


func _build_boss_actor() -> void:
	_boss_root = _BossHitReceiver.new()
	_boss_root.name = "Boss_QiaoxiKenki"
	_boss_root.position = arena_center
	_boss_root.add_to_group("fantasy_bosses")
	_boss_root.add_to_group("qiaoxi_world_boss")
	(_boss_root as _BossHitReceiver).plugin = self
	add_child(_boss_root)

	_visual_pivot = Node3D.new()
	_visual_pivot.name = "BossVisualPivot"
	_boss_root.add_child(_visual_pivot)

	var aura_shader: Shader = load(AURA_SHADER_PATH) as Shader if ResourceLoader.exists(AURA_SHADER_PATH) else null
	var primary_aura := ShaderMaterial.new()
	if aura_shader != null:
		primary_aura.shader = aura_shader
	_aura_mats.append(primary_aura)

	# 优先热加载专属 GLB，否则加载霸王武士骨架模型并放大至 1.58x 英雄压迫体型
	var loaded_model: Node3D = null
	for raw_p in _cfg.get("model_candidates", []):
		var mp := PlatformProfile.resolve_model_path(str(raw_p))
		if not mp.is_empty():
			var ps := load(mp) as PackedScene
			if ps != null:
				loaded_model = ps.instantiate() as Node3D
				_used_model_path = mp
				break

	if loaded_model != null:
		loaded_model.name = "BossCoreModel"
		loaded_model.scale = Vector3(1.58, 1.58, 1.58)
		_visual_pivot.add_child(loaded_model)
		_apply_aura_overlay_recursive(loaded_model, primary_aura)
	else:
		# 无头/缺模降级兜底高辨识度武士机偶甲胄
		var torso := MeshInstance3D.new()
		var tm := CapsuleMesh.new()
		tm.radius = 0.55
		tm.height = 2.4
		torso.mesh = tm
		torso.position = Vector3(0.0, 1.4, 0.0)
		torso.material_override = primary_aura
		_visual_pivot.add_child(torso)

	# 已移除粗糙三角锥/方眼占位浮空面具；仅在放入真实独立高精度模型后热挂载
	_mask_left = null
	_mask_right = null

	# 武器挂点（优先通过 BoneAttachment3D 挂载至霸王真实右手骨骼 Hand.R，随挥臂/蓄力/重砸物理联动！）
	_sword_pivot = Node3D.new()
	_sword_pivot.name = "OdachiPivot"
	var attached_to_hand := false
	if loaded_model != null:
		var skels := loaded_model.find_children("*", "Skeleton3D", true, false)
		var aps := loaded_model.find_children("*", "AnimationPlayer", true, false)
		if not aps.is_empty():
			_boss_anim_player = aps[0] as AnimationPlayer
			_play_boss_anim("Boss_Idle", true)
		if not skels.is_empty():
			var sk := skels[0] as Skeleton3D
			var hand_idx := sk.find_bone("Hand.R")
			if hand_idx >= 0:
				var ba := BoneAttachment3D.new()
				ba.name = "RightHandHalberdSocket"
				ba.bone_name = "Hand.R"
				sk.add_child(ba)
				# 通过 get_bone_global_rest 逆变换与真实五指指节骨（Index1.R..Pinky1.R）动态算出掌心虎口与握轴，
				# 确保画戟握柄精准穿过握拳环心（PC 高模与 Mobile 压缩模 100% 自适应零浮点/零穿袖）
				var rest_tf := sk.get_bone_global_rest(hand_idx)
				var palm_rest := Vector3(0.505, 0.942, 0.115)
				var shaft_dir_rest := Vector3(0.04, 0.04, 1.0).normalized()
				var i_idx := sk.find_bone("Index1.R")
				var m_idx := sk.find_bone("Middle1.R")
				var r_idx := sk.find_bone("Ring1.R")
				var p_idx := sk.find_bone("Pinky1.R")
				if i_idx >= 0 and m_idx >= 0 and r_idx >= 0 and p_idx >= 0:
					var p_i := sk.get_bone_global_rest(i_idx).origin
					var p_m := sk.get_bone_global_rest(m_idx).origin
					var p_r := sk.get_bone_global_rest(r_idx).origin
					var p_p := sk.get_bone_global_rest(p_idx).origin
					palm_rest = (p_i + p_m + p_r + p_p) * 0.25 + Vector3(-0.012, -0.032, 0.002)
					shaft_dir_rest = (p_i - p_p).normalized()
				var palm_local := rest_tf.affine_inverse() * palm_rest
				var shaft_local := (rest_tf.basis.inverse() * shaft_dir_rest).normalized()
				_sword_pivot.position = palm_local
				_sword_pivot.basis = Basis(Quaternion(Vector3.UP, shaft_local))
				ba.add_child(_sword_pivot)
				attached_to_hand = true
	if not attached_to_hand:
		_sword_pivot.position = Vector3(0.86, 1.50, 0.18)
		_visual_pivot.add_child(_sword_pivot)

	for w_path in [
		"res://assets/models/weapons/boss_qiaoxi_halberd.glb",
		"res://assets/models/weapons/boss_qiaoxi_odachi.glb",
	]:
		var w_packed := PlatformProfile.load_model_scene(w_path)
		if w_packed != null:
			var w_inst := w_packed.instantiate() as Node3D
			if w_inst != null:
				w_inst.name = "BossWeaponModel"
				# 缩放回世界尺寸（若挂在放大 1.58× 的骨架下，抵消父级缩放维持真实 2.65m 长度）
				if attached_to_hand:
					w_inst.scale = Vector3.ONE * (1.12 / 1.58)
				_sword_pivot.add_child(w_inst)
				break

	_blade_base_marker = Node3D.new()
	_blade_base_marker.position = Vector3(0.0, 0.15, 0.0)
	_sword_pivot.add_child(_blade_base_marker)

	_blade_tip_marker = Node3D.new()
	_blade_tip_marker.position = Vector3(0.0, 1.85, 0.0)
	_sword_pivot.add_child(_blade_tip_marker)

	# 天降 4 根流动金焰傀儡丝线（觉醒期 & 二阶段浮空蓄力期点亮，Shader 能量脉动 + 微飘摆）
	_strings_root = Node3D.new()
	_strings_root.name = "PuppetStrings"
	_strings_root.visible = false
	_visual_pivot.add_child(_strings_root)
	var slash_sh := load(SLASH_VFX_SHADER_PATH) as Shader if ResourceLoader.exists(SLASH_VFX_SHADER_PATH) else null
	var smat: Material = null
	if slash_sh != null:
		var ssm := ShaderMaterial.new()
		ssm.shader = slash_sh
		ssm.set_shader_parameter("u_mode", 4)
		ssm.set_shader_parameter("u_intensity", 2.2)
		ssm.set_shader_parameter("u_alpha", 0.82)
		smat = ssm
	else:
		var fb_sm := StandardMaterial3D.new()
		fb_sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb_sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb_sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fb_sm.albedo_color = Color(1.0, 0.72, 0.24, 0.65)
		smat = fb_sm
	for off in [Vector3(-1.35, 2.2, 0), Vector3(1.35, 2.2, 0), Vector3(-0.45, 2.6, 0), Vector3(0.45, 2.6, 0)]:
		var st := MeshInstance3D.new()
		var sc := CylinderMesh.new()
		sc.top_radius = 0.012
		sc.bottom_radius = 0.016
		sc.height = 16.0
		sc.rings = 10
		sc.cap_top = false
		sc.cap_bottom = false
		st.mesh = sc
		st.position = off + Vector3(0.0, 8.0, 0.0)
		st.material_override = smat
		_strings_root.add_child(st)


func _build_floating_mask(mname: String, aura_mat: ShaderMaterial) -> Node3D:
	var root := Node3D.new()
	root.name = mname
	var plate := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.76, 1.05, 0.24)
	plate.mesh = pm
	plate.material_override = aura_mat
	root.add_child(plate)

	var eye := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = Vector3(0.42, 0.12, 0.28)
	eye.mesh = em
	eye.position = Vector3(0.0, 0.08, 0.02)
	var emat := StandardMaterial3D.new()
	emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	emat.albedo_color = Color(0.32, 0.98, 1.0)
	eye.material_override = emat
	root.add_child(eye)
	return root


func _apply_aura_overlay_recursive(node: Node, aura_mat: ShaderMaterial) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		# 用 material_overlay 保留原武士盔甲 PBR 细节，同时叠加 3A 霜蓝 Fresnel 轮廓光 + 受击闪白 + 消散
		mi.material_overlay = aura_mat
	for c in node.get_children():
		_apply_aura_overlay_recursive(c, aura_mat)


func _build_telegraph_and_ribbon() -> void:
	# 贴地预警阵（圆形蓄力 + 二阶段六边形冰霜晶格阵）
	_telegraph_mesh = MeshInstance3D.new()
	_telegraph_mesh.name = "BossGroundTelegraph"
	var qm := QuadMesh.new()
	qm.size = Vector2(12.0, 12.0)
	qm.orientation = PlaneMesh.FACE_Y
	_telegraph_mesh.mesh = qm
	_telegraph_mesh.position = arena_center + Vector3(0.0, 0.22, 0.0)
	_telegraph_mesh.visible = false
	var tshader: Shader = load(TELEGRAPH_SHADER_PATH) as Shader if ResourceLoader.exists(TELEGRAPH_SHADER_PATH) else null
	_telegraph_mat = ShaderMaterial.new()
	if tshader != null:
		_telegraph_mat.shader = tshader
	_telegraph_mesh.material_override = _telegraph_mat
	add_child(_telegraph_mesh)

	# 实时水墨赤焰刀光弧带（ImmediateMesh + UV + 噪点侵蚀 Shader，白热刃尖 + 墨边赤焰拖尾）
	_ribbon_mesh = ImmediateMesh.new()
	_ribbon_inst = MeshInstance3D.new()
	_ribbon_inst.name = "OdachiSlashRibbon"
	_ribbon_inst.mesh = _ribbon_mesh
	var r_shader := load(SLASH_VFX_SHADER_PATH) as Shader if ResourceLoader.exists(SLASH_VFX_SHADER_PATH) else null
	if r_shader != null:
		var rmat := ShaderMaterial.new()
		rmat.shader = r_shader
		rmat.set_shader_parameter("u_mode", 0)
		rmat.set_shader_parameter("u_intensity", 2.65)
		rmat.set_shader_parameter("u_alpha", 0.96)
		_ribbon_inst.material_override = rmat
	else:
		var fb_rmat := StandardMaterial3D.new()
		fb_rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb_rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb_rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fb_rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		fb_rmat.vertex_color_use_as_albedo = true
		_ribbon_inst.material_override = fb_rmat
	add_child(_ribbon_inst)


func _set_dormant_pose() -> void:
	state = State.DORMANT
	phase = 1
	hp = max_hp
	_dissolve_val = 0.0
	_fight_elapsed = 0.0
	_boss_root.visible = true
	_boss_root.position = arena_center
	_visual_pivot.position = Vector3(0.0, -0.32, 0.0) # 单膝跪地休眠姿态
	_visual_pivot.rotation_degrees = Vector3(14.0, 0.0, 0.0)
	_sword_pivot.rotation_degrees = Vector3(145.0, 0.0, -12.0)
	_strings_root.visible = false
	_telegraph_mesh.visible = false
	if _respawn_label != null:
		_respawn_label.visible = false
	_sync_aura_uniforms()


func start_awakening() -> bool:
	if state != State.DORMANT:
		return false
	state = State.AWAKENING
	_state_timer = float(_cfg.get("awakening_sec", 2.8))
	_fight_elapsed = 0.0
	hp = max_hp
	phase = 1
	# 若当前在场角色恰好倒地，自动切至首位存活角色
	if not is_character_alive(get_active_char_id()):
		_switch_to_next_alive_character()
	_strings_root.visible = true
	if _hud != null:
		_hud.show_boss_bar(str(_cfg.get("name", "桥西剑鬼")), str(_cfg.get("subtitle", "万般机巧，风霜旧影")), str(_cfg.get("level_label", "Lv.90")))
		_hud.update_boss_hp(hp, max_hp, "机偶苏醒中 · 可自由切换武器与站位 · 按 H 回血")
		_sync_active_char_hud()
	encounter_started.emit(str(_cfg.get("name", "桥西剑鬼")))
	CombatSfxSynth.play("boss_roar", -6.0, 1.15)
	# 开战时清掉可能带入的警察通缉，保证地域 Boss 战纯净不受干扰
	if is_inside_tree() and get_tree().current_scene != null:
		var pol := get_tree().current_scene.find_child("TownPoliceSystem", true, false)
		if pol != null and pol.has_method("clear_wanted"):
			pol.call("clear_wanted")
	return true


func on_hit_by_player(from_pos: Vector3, _knockback: float = 8.0, damage: float = 40.0, _weapon_name: String = "武器") -> void:
	if state == State.DORMANT:
		start_awakening()
		return
	if state in [State.AWAKENING, State.DEFEATED_DISSOLVE, State.CHEST_WAITING, State.RESPAWN_COOLDOWN]:
		return

	var is_stun_crit: bool = (state == State.STUNNED)
	var mult := float(_cfg.get("stun_damage_mult", 1.55)) if is_stun_crit else 1.0
	var actual := maxf(1.0, damage) * mult
	hp = maxf(0.0, hp - actual)

	# 3A 打击反馈：0.07s 受击闪白 + 描边跳字 + 暴击 FOV 呼吸
	_hit_flash_timer = 0.08
	if _hud != null:
		_hud.spawn_damage_popup(_boss_root.global_position + Vector3(0.0, 2.2, 0.0), actual, is_stun_crit, false)
		var tag := "✦ 破绽硬直 · 暴击增伤！" if is_stun_crit else ("二阶段 · 霜域觉醒" if phase == 2 else "")
		_hud.update_boss_hp(hp, max_hp, tag)
	if is_stun_crit or actual >= 55.0:
		_trigger_fov_breath(3.8)
	CombatSfxSynth.play("parry" if is_stun_crit else "hit_heavy", -4.0, 1.25 if is_stun_crit else 1.0)

	# 二阶段阈值判定（55% 血量立即切入霜域重砸）
	var p2_ratio := float(_cfg.get("phase2_hp_ratio", 0.55))
	if phase == 1 and hp > 0.0 and (hp / maxf(1.0, max_hp)) <= p2_ratio:
		phase = 2
		phase_changed.emit(2)
		_enter_frost_hex_slam()

	if hp <= 0.0:
		_enter_defeated_dissolve()


func _process(delta: float) -> void:
	if not _is_setup:
		return
	_anim_t += delta
	if _player_invuln_timer > 0.0:
		_player_invuln_timer = maxf(0.0, _player_invuln_timer - delta)
	if _post_respawn_grace > 0.0:
		_post_respawn_grace = maxf(0.0, _post_respawn_grace - delta)
	if heal_cooldown > 0.0:
		heal_cooldown = maxf(0.0, heal_cooldown - delta)
		if _hud != null:
			_hud.update_heal_button(heal_charges, heal_cooldown)
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - delta)
	# 脱战期间全队 3 人自然平滑回血并补满补给
	if state in [State.DORMANT, State.CHEST_WAITING, State.RESPAWN_COOLDOWN]:
		for cid in CHAR_MAX_HP.keys():
			var mx := float(CHAR_MAX_HP[cid])
			var ch := float(char_hp.get(cid, mx))
			if ch < mx:
				char_hp[cid] = minf(mx, ch + 85.0 * delta)
				party_hp_changed.emit(str(cid), float(char_hp[cid]), mx)
		if heal_charges < max_heal_charges:
			heal_charges = max_heal_charges
			if _hud != null:
				_hud.update_heal_button(heal_charges, heal_cooldown)
	_tick_fov_breath(delta)
	_tick_projectiles(delta)
	_tick_slash_ribbon(delta)

	var p_dist := 999.0
	if _player != null and is_instance_valid(_player):
		p_dist = Vector2(_player.global_position.x - arena_center.x, _player.global_position.z - arena_center.z).length()

	# 靠近外圈 25m 浮现无框领地名「桥西古渡坪」
	if p_dist <= float(_cfg.get("banner_radius", 25.0)) and not _banner_shown:
		_banner_shown = true
		if _hud != null:
			_hud.show_region_banner(str(_cfg.get("region_banner", "桥西古渡坪")))
	elif p_dist > float(_cfg.get("reset_radius", 36.0)):
		_banner_shown = false

	# 脱离战场重置（绝不强制卡死玩家）
	if state in [State.AWAKENING, State.COMBAT_IDLE, State.CRESCENT_WAVE, State.TWIN_MASK_DASH, State.FROST_HEX_SLAM, State.STUNNED]:
		_fight_elapsed += delta
		if p_dist > float(_cfg.get("reset_radius", 36.0)):
			_reset_encounter_cleanly()
			return

	match state:
		State.DORMANT:
			_animate_masks_orbit(delta, 1.0, 0.0)
			if _post_respawn_grace <= 0.0 and p_dist <= float(_cfg.get("aggro_radius", 16.0)):
				start_awakening()
		State.AWAKENING:
			_state_timer -= delta
			var dur := maxf(0.1, float(_cfg.get("awakening_sec", 2.8)))
			var prog := clampf(1.0 - _state_timer / dur, 0.0, 1.0)
			_visual_pivot.position.y = lerpf(-0.32, 0.0, prog)
			_visual_pivot.rotation_degrees.x = lerpf(14.0, 0.0, prog)
			_sword_pivot.rotation_degrees = Vector3(lerpf(145.0, 32.0, prog), 0.0, lerpf(-12.0, 14.0, prog))
			_face_player(delta * 4.0)
			_animate_masks_orbit(delta, 1.0 + prog * 0.3, 0.0)
			if _state_timer <= 0.0:
				_strings_root.visible = false
				state = State.COMBAT_IDLE
				_play_boss_anim("Boss_Idle", true)
				_state_timer = 0.65
				if _hud != null:
					_hud.update_boss_hp(hp, max_hp, "")
		State.COMBAT_IDLE:
			_face_player(delta * 6.5)
			_animate_masks_orbit(delta, 1.2, 0.0)
			if _boss_anim_player == null:
				_sword_pivot.rotation_degrees = _sword_pivot.rotation_degrees.lerp(Vector3(28.0 + sin(_anim_t * 3.0) * 6.0, 0.0, 12.0), minf(1.0, delta * 8.0))
			# 平滑向玩家逼近保持中近距压迫
			var moving := false
			if _player != null and is_instance_valid(_player):
				var to_p := Vector3(_player.global_position.x - _boss_root.position.x, 0.0, _player.global_position.z - _boss_root.position.z)
				if to_p.length() > 5.5:
					_boss_root.position += to_p.normalized() * 3.4 * delta
					_clamp_boss_to_arena()
					moving = true
			_play_boss_anim("Walk" if moving else "Boss_Idle", true)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_choose_next_attack()
		State.CRESCENT_WAVE:
			_tick_crescent_wave(delta)
		State.TWIN_MASK_DASH:
			_tick_twin_mask_dash(delta)
		State.FROST_HEX_SLAM:
			_tick_frost_hex_slam(delta)
		State.STUNNED:
			_state_timer -= delta
			_visual_pivot.position.y = lerpf(_visual_pivot.position.y, -0.38, minf(1.0, delta * 8.0))
			_visual_pivot.rotation_degrees.x = lerpf(_visual_pivot.rotation_degrees.x, 22.0, minf(1.0, delta * 8.0))
			_animate_masks_orbit(delta, 0.5, 0.0)
			if _state_timer <= 0.0:
				_visual_pivot.position.y = 0.0
				_visual_pivot.rotation_degrees.x = 0.0
				state = State.COMBAT_IDLE
				_state_timer = 0.85
				if _hud != null:
					_hud.update_boss_hp(hp, max_hp, "二阶段 · 霜域觉醒" if phase == 2 else "")
		State.DEFEATED_DISSOLVE:
			_state_timer -= delta
			_dissolve_val = clampf(1.0 - (_state_timer / 1.65), 0.0, 1.0)
			_visual_pivot.position.y = lerpf(0.0, -0.55, _dissolve_val)
			_visual_pivot.rotation_degrees.x = lerpf(0.0, 32.0, _dissolve_val)
			if _state_timer <= 0.0:
				_boss_root.visible = false
				state = State.CHEST_WAITING
		State.RESPAWN_COOLDOWN:
			_state_timer -= delta
			if _respawn_label != null:
				var secs := maxi(0, int(ceilf(_state_timer)))
				_respawn_label.visible = true
				_respawn_label.text = "⏳ 桥西剑鬼 刷新倒计时：%02d:%02d" % [secs / 60, secs % 60]
			if _state_timer <= 0.0:
				_post_respawn_grace = 1.8
				_set_dormant_pose()
				if _hud != null:
					_hud.show_region_banner("桥西剑鬼 · 已重新苏醒")

	_sync_aura_uniforms()


func _choose_next_attack() -> void:
	_attack_index += 1
	_skill_phase_done = false
	if phase == 2 and _attack_index % 3 == 0:
		_enter_frost_hex_slam()
	elif _attack_index % 2 == 1:
		state = State.CRESCENT_WAVE
		_state_timer = 1.35
		_play_boss_anim("Attack_Slash", false)
		_show_telegraph(_boss_root.position, 7.5, 0)
	else:
		state = State.TWIN_MASK_DASH
		_state_timer = 1.45
		_play_boss_anim("Windup_Charge", false)
		_spawn_frost_afterimage(_boss_root.global_position, _boss_root.rotation.y)
		_show_telegraph(_boss_root.position, 9.5, 0)


func _enter_frost_hex_slam() -> void:
	state = State.FROST_HEX_SLAM
	_state_timer = 2.05
	_skill_phase_done = false
	_strings_root.visible = true
	_play_boss_anim("Attack_Slam", false)
	_show_telegraph(_boss_root.position, 13.5, 1) # 六边形冰霜晶格阵！
	if _hud != null:
		_hud.update_boss_hp(hp, max_hp, "⚠ 霜域重砸蓄力 · 速离六边形冰阵！")
	CombatSfxSynth.play("boss_roar", -4.0, 1.35)


func _play_boss_anim(anim_name: String, loop: bool) -> void:
	if _boss_anim_player == null or _boss_current_anim == anim_name:
		return
	if not _boss_anim_player.has_animation(anim_name):
		return
	var anim := _boss_anim_player.get_animation(anim_name)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	_boss_anim_player.play(anim_name, 0.16)
	_boss_current_anim = anim_name


func _tick_crescent_wave(delta: float) -> void:
	_state_timer -= delta
	var elapsed := 1.35 - _state_timer
	if elapsed < 0.72:
		_face_player(delta * 7.0)
		_sword_pivot.rotation_degrees = Vector3(-55.0, -68.0, 20.0)
		_update_telegraph(clampf(elapsed / 0.72, 0.0, 1.0))
	else:
		if not _skill_phase_done:
			_skill_phase_done = true
			_telegraph_mesh.visible = false
			_fire_crescent_projectile()
			CombatSfxSynth.play("swing", -2.0, 0.85)
		var sw := clampf((elapsed - 0.72) / 0.28, 0.0, 1.0)
		_sword_pivot.rotation_degrees = Vector3(20.0, lerpf(-68.0, 95.0, sw), -65.0)
		if sw < 0.98:
			_record_blade_ribbon_point()
	if _state_timer <= 0.0:
		state = State.COMBAT_IDLE
		_state_timer = 0.90


func _tick_twin_mask_dash(delta: float) -> void:
	_state_timer -= delta
	var elapsed := 1.45 - _state_timer
	if elapsed < 0.35:
		# 敏捷后撤步拉开距离（魔偶剑鬼经典拉扯）
		var back := _boss_root.global_transform.basis.z
		_boss_root.position += back * 14.0 * delta
		_clamp_boss_to_arena()
		_update_telegraph(clampf(elapsed / 0.65, 0.0, 1.0))
	elif elapsed < 1.15:
		var orbit_r := lerpf(1.4, 5.8, clampf((elapsed - 0.35) / 0.45, 0.0, 1.0))
		_animate_masks_orbit(delta * 5.2, orbit_r, 1.0)
		_update_telegraph(clampf(elapsed / 0.75, 0.0, 1.0))
		if not _skill_phase_done and elapsed >= 0.65:
			_skill_phase_done = true
			_telegraph_mesh.visible = false
			_damage_player_if_in_radius(_boss_root.position, 6.2, 145.0)
			CombatSfxSynth.play("swing", -3.0, 1.25)
	if _state_timer <= 0.0:
		state = State.COMBAT_IDLE
		_state_timer = 0.95


func _tick_frost_hex_slam(delta: float) -> void:
	_state_timer -= delta
	var elapsed := 2.05 - _state_timer
	if elapsed < 1.25:
		# 悬空 2.6m 蓄力 + 天降丝线 + 六边形晶格填满
		var up_p := clampf(elapsed / 0.65, 0.0, 1.0)
		_visual_pivot.position.y = lerpf(0.0, 2.55, up_p)
		_sword_pivot.rotation_degrees = Vector3(-165.0, 0.0, 0.0)
		_update_telegraph(clampf(elapsed / 1.25, 0.0, 1.0))
		_animate_masks_orbit(delta * 3.5, 2.2, 0.6)
	else:
		_visual_pivot.position.y = lerpf(_visual_pivot.position.y, 0.0, minf(1.0, delta * 18.0))
		_sword_pivot.rotation_degrees = Vector3(68.0, 0.0, 0.0)
		if not _skill_phase_done:
			_skill_phase_done = true
			_strings_root.visible = false
			_telegraph_mesh.visible = false
			_spawn_frost_slam_pillar(_boss_root.position)
			_trigger_fov_breath(6.2)
			_damage_player_if_in_radius(_boss_root.position, 7.2, 230.0)
			CombatSfxSynth.play("explosion", -3.0, 1.1)
	if _state_timer <= 0.0:
		# 大招落地后进入 2.6s 黄金眩晕破绽反击窗！
		state = State.STUNNED
		_play_boss_anim("Boss_Stun", true)
		_state_timer = float(_cfg.get("stun_duration_sec", 2.6))
		if _hud != null:
			_hud.update_boss_hp(hp, max_hp, "✦ 破绽硬直 · 攻击暴击 1.55×！")


func _enter_defeated_dissolve() -> void:
	state = State.DEFEATED_DISSOLVE
	_state_timer = 1.65
	_dissolve_val = 0.0
	_strings_root.visible = false
	_telegraph_mesh.visible = false
	_clear_projectiles()
	if _hud != null:
		_hud.hide_boss_bar()
	_trigger_fov_breath(5.5)
	CombatSfxSynth.play("boss_roar", -5.0, 0.72)
	# 同秒在擂台中央刷出实体「桥西征讨宝匣」（复刻原神 02:21 零空窗期！）
	_spawn_reward_chest()
	boss_defeated.emit(_fight_elapsed)


func _spawn_reward_chest() -> void:
	if _chest != null and is_instance_valid(_chest):
		_chest.queue_free()
	_chest = QiaoxiBossChest.new()
	_chest.name = "QiaoxiRewardChest"
	_chest.position = arena_center + Vector3(0.0, 0.16, 0.0)
	_chest.chest_opened.connect(_on_chest_opened)
	add_child(_chest)


func _on_chest_opened() -> void:
	var rewards: Array = _cfg.get("rewards", [])
	var defeats := 1
	if GameState != null and GameState.has_method("get_module_value"):
		defeats = int(GameState.get_module_value(MODULE_KEY, "defeats", 0)) + 1
		var best_t := float(GameState.get_module_value(MODULE_KEY, "best_time_sec", 9999.0))
		GameState.patch_module(MODULE_KEY, "defeats", defeats, true)
		GameState.patch_module(MODULE_KEY, "best_time_sec", minf(best_t, snappedf(_fight_elapsed, 0.1)), true)
		var prev_cores := int(GameState.get_module_value(MODULE_KEY, "kenki_cores", 0))
		GameState.patch_module(MODULE_KEY, "kenki_cores", prev_cores + 2, true)
		# 同步发放双年代统一钱包货币（免体力白嫖！）
		var prev_rmb := int(GameState.get_module_value("wallet", "rmb_2026", 0))
		var prev_coin := int(GameState.get_module_value("wallet", "coin_2008", 0))
		GameState.patch_module("wallet", "rmb_2026", prev_rmb + 88, true)
		GameState.patch_module("wallet", "coin_2008", prev_coin + 15, true)

	if _hud != null:
		var summary := "桥西古渡试炼达成 · 全队状态已回满 · 累计击败 %d 次 · 用时 %.1fs" % [defeats, _fight_elapsed]
		_hud.show_reward_overlay(rewards, summary)
	_reset_all_party_hp()
	chest_claimed.emit(rewards)


func _on_reward_closed() -> void:
	if _chest != null and is_instance_valid(_chest):
		_chest.queue_free()
		_chest = null
	state = State.RESPAWN_COOLDOWN
	_state_timer = float(_cfg.get("respawn_sec", 60.0))
	if _respawn_label != null:
		var secs := maxi(0, int(ceilf(_state_timer)))
		_respawn_label.text = "⏳ 桥西剑鬼 刷新倒计时：%02d:%02d" % [secs / 60, secs % 60]
		_respawn_label.visible = true


func _reset_encounter_cleanly() -> void:
	_clear_projectiles()
	if _hud != null:
		_hud.hide_boss_bar()
	_reset_all_party_hp()
	_set_dormant_pose()


func _switch_to_next_alive_character() -> String:
	for cid in GameState.CHARACTER_IDS:
		if is_character_alive(cid):
			GameState.selected_character_id = cid
			GameState.character_changed.emit(cid)
			if _player != null and _player.has_method("set_character_skin"):
				_player.call("set_character_skin", cid)
			_sync_active_char_hud()
			return cid
	return ""


func _damage_player_if_in_radius(origin: Vector3, radius: float, dmg: float) -> void:
	if _player == null or not is_instance_valid(_player) or _player_invuln_timer > 0.0:
		return
	var d := Vector2(_player.global_position.x - origin.x, _player.global_position.z - origin.z).length()
	if d > radius:
		return
	_player_invuln_timer = 0.55
	var cid := get_active_char_id()
	var mx := get_character_max_hp(cid)
	var next_hp := maxf(0.0, get_character_hp(cid) - dmg)
	char_hp[cid] = next_hp
	party_hp_changed.emit(cid, next_hp, mx)
	if _hud != null:
		_sync_active_char_hud()
		_hud.spawn_damage_popup(_player.global_position + Vector3(0.0, 1.7, 0.0), dmg, false, true)
	if next_hp <= 0.0:
		var next_alive := _switch_to_next_alive_character()
		var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree() != null and get_tree().current_scene != null else null
		if not next_alive.is_empty():
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "%s倒地！已自动切换至 %s（其余角色血量独立）" % [str(CHAR_SHORT_NAMES.get(cid, cid)), str(CHAR_SHORT_NAMES.get(next_alive, next_alive))], 2.6)
		else:
			# 全队 3 人均倒地：安全退至擂台外并全员回满，零存档污染
			_player.global_position = arena_center + Vector3(arena_radius + 3.0, 0.2, 0.0)
			_reset_encounter_cleanly()
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "全队 3 人力竭撤出桥西古渡坪，已恢复体力可再次挑战！", 3.0)


func _build_crescent_blade_mesh() -> ArrayMesh:
	# 定制弯曲月牙戟气弧面网格（取代压扁 TorusMesh，两翼自然收尖 + 完整 UV 供水墨赤焰侵蚀！）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 18
	var span := deg_to_rad(132.0)
	var outer_r := 2.35
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var a0 := (u0 - 0.5) * span
		var a1 := (u1 - 0.5) * span
		var w0 := sin(u0 * PI) * 1.15
		var w1 := sin(u1 * PI) * 1.15
		var r_in0 := maxf(0.25, outer_r - w0)
		var r_in1 := maxf(0.25, outer_r - w1)
		var f0 := Vector3(sin(a0) * outer_r, 0.0, -cos(a0) * outer_r + outer_r * 0.65)
		var f1 := Vector3(sin(a1) * outer_r, 0.0, -cos(a1) * outer_r + outer_r * 0.65)
		var b0 := Vector3(sin(a0) * r_in0, 0.06, -cos(a0) * r_in0 + outer_r * 0.65)
		var b1 := Vector3(sin(a1) * r_in1, 0.06, -cos(a1) * r_in1 + outer_r * 0.65)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(f1)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(f0)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(b1)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(f1)
	return st.commit()


func _spawn_ember_burst(pos: Vector3, amount: int, speed_min: float, speed_max: float, radius: float = 0.6, up_bias: float = 0.75) -> void:
	var gp := GPUParticles3D.new()
	gp.amount = maxi(8, amount / 2) if PlatformProfile.is_mobile() else amount
	gp.one_shot = true
	gp.explosiveness = 0.92
	gp.lifetime = 0.95
	gp.position = pos
	gp.visibility_aabb = AABB(Vector3(-12.0, -2.0, -12.0), Vector3(24.0, 16.0, 24.0))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
	pm.emission_ring_height = 0.35
	pm.emission_ring_radius = radius
	pm.emission_ring_inner_radius = radius * 0.15
	pm.direction = Vector3(0.0, up_bias, 0.0).normalized()
	pm.spread = 82.0
	pm.initial_velocity_min = speed_min
	pm.initial_velocity_max = speed_max
	pm.gravity = Vector3(0.0, -11.5, 0.0)
	pm.damping_min = 1.6
	pm.damping_max = 3.2
	pm.scale_min = 0.45
	pm.scale_max = 1.25
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.20, 0.68, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.82, 1.0),
		Color(1.0, 0.62, 0.14, 1.0),
		Color(0.92, 0.18, 0.04, 0.82),
		Color(0.20, 0.04, 0.02, 0.0),
	])
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	pm.color_ramp = gtex
	gp.process_material = pm

	var qm := QuadMesh.new()
	qm.size = Vector2(0.18, 0.36)
	var sp_sh := load(SPARK_SHADER_PATH) as Shader if ResourceLoader.exists(SPARK_SHADER_PATH) else null
	if sp_sh != null:
		var smat := ShaderMaterial.new()
		smat.shader = sp_sh
		smat.set_shader_parameter("u_spark_style", 1)
		smat.set_shader_parameter("u_hdr_boost", 2.9)
		qm.material = smat
	else:
		var dmat := StandardMaterial3D.new()
		dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		dmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		dmat.vertex_color_use_as_albedo = true
		qm.material = dmat
	gp.draw_pass_1 = qm
	add_child(gp)
	gp.emitting = true
	var tw := create_tween()
	tw.tween_interval(1.25)
	tw.tween_callback(gp.queue_free)


func _fire_crescent_projectile() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var dir := Vector3(_player.global_position.x - _boss_root.position.x, 0.0, _player.global_position.z - _boss_root.position.z)
	dir = dir.normalized() if dir.length() > 0.1 else -_boss_root.global_transform.basis.z
	var proj_root := Node3D.new()
	proj_root.name = "InkFlameCrescentWave"
	var spawn_pos := _boss_root.position + Vector3(0.0, 1.22, 0.0) + dir * 1.4
	add_child(proj_root)
	proj_root.look_at_from_position(spawn_pos, spawn_pos + dir, Vector3.UP)

	var mi := MeshInstance3D.new()
	mi.mesh = _build_crescent_blade_mesh()
	var sh := load(SLASH_VFX_SHADER_PATH) as Shader if ResourceLoader.exists(SLASH_VFX_SHADER_PATH) else null
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("u_mode", 1)
		sm.set_shader_parameter("u_intensity", 2.8)
		sm.set_shader_parameter("u_alpha", 0.98)
		mi.material_override = sm
	proj_root.add_child(mi)

	# 叠加第二层微倾交叉月牙，增加立体锋芒感
	var mi2 := MeshInstance3D.new()
	mi2.mesh = mi.mesh
	mi2.rotation_degrees = Vector3(0.0, 0.0, 14.0)
	mi2.scale = Vector3(0.92, 1.0, 0.85)
	mi2.material_override = mi.material_override
	proj_root.add_child(mi2)

	# 贴地动态赤金点光，掠过青石板实时投射火光
	var pl := OmniLight3D.new()
	pl.light_color = Color(1.0, 0.48, 0.12)
	pl.light_energy = 4.2
	pl.omni_range = 8.5
	proj_root.add_child(pl)

	_spawn_ember_burst(proj_root.position, 20, 4.0, 9.5, 0.8, 0.35)
	_projectiles.append({"node": proj_root, "dir": dir, "speed": 20.5, "life": 1.35, "hit": false})


func _tick_projectiles(delta: float) -> void:
	for i in range(_projectiles.size() - 1, -1, -1):
		var pr: Dictionary = _projectiles[i]
		var n := pr["node"] as Node3D
		pr["life"] = float(pr["life"]) - delta
		if float(pr["life"]) <= 0.0 or n == null or not is_instance_valid(n):
			if n != null and is_instance_valid(n):
				n.queue_free()
			_projectiles.remove_at(i)
			continue
		n.position += (pr["dir"] as Vector3) * float(pr["speed"]) * delta
		if not bool(pr["hit"]) and _player != null and is_instance_valid(_player):
			if Vector2(n.position.x - _player.global_position.x, n.position.z - _player.global_position.z).length() < 2.2:
				pr["hit"] = true
				_damage_player_if_in_radius(n.position, 2.6, 125.0)


func _clear_projectiles() -> void:
	for pr in _projectiles:
		var n := pr.get("node") as Node3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_projectiles.clear()


func _spawn_frost_afterimage(pos: Vector3, yaw: float) -> void:
	# 墨焰疾退旋风残影（取代生硬 CapsuleMesh）+ 飞散赤金火星
	var sh := load(SLASH_VFX_SHADER_PATH) as Shader if ResourceLoader.exists(SLASH_VFX_SHADER_PATH) else null
	var swirl := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.25
	cyl.bottom_radius = 0.55
	cyl.height = 3.2
	cyl.radial_segments = 24
	cyl.cap_top = false
	cyl.cap_bottom = false
	swirl.mesh = cyl
	swirl.position = pos + Vector3(0.0, 1.65, 0.0)
	swirl.rotation.y = yaw
	var sm: ShaderMaterial = null
	if sh != null:
		sm = ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("u_mode", 2)
		sm.set_shader_parameter("u_intensity", 2.1)
		sm.set_shader_parameter("u_progress", 0.05)
		sm.set_shader_parameter("u_alpha", 0.88)
		swirl.material_override = sm
	add_child(swirl)
	_spawn_ember_burst(pos + Vector3(0.0, 1.1, 0.0), 22, 2.5, 6.5, 0.75, 0.65)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(swirl, "scale", Vector3(1.65, 1.18, 1.65), 0.48)
	tw.tween_property(swirl, "rotation:y", yaw + 2.4, 0.48)
	if sm != null:
		tw.tween_method(func(v: float) -> void: sm.set_shader_parameter("u_progress", v), 0.05, 1.0, 0.48)
	tw.chain().tween_callback(swirl.queue_free)


func _spawn_frost_slam_pillar(pos: Vector3) -> void:
	# 3A 四层重砸爆发编排：0.09s 白热爆闪点光 + 贴地扩散冲击波 + 螺旋墨焰龙卷 + 56 颗溅射火星 + 2.5s 焦裂余烬灼痕
	var sh := load(SLASH_VFX_SHADER_PATH) as Shader if ResourceLoader.exists(SLASH_VFX_SHADER_PATH) else null
	var tsh := load(TELEGRAPH_SHADER_PATH) as Shader if ResourceLoader.exists(TELEGRAPH_SHADER_PATH) else null

	# 1. 短时爆闪点光源（瞬间点亮整片青石擂台）
	var flash_light := OmniLight3D.new()
	flash_light.position = pos + Vector3(0.0, 1.8, 0.0)
	flash_light.light_color = Color(1.0, 0.56, 0.16)
	flash_light.light_energy = 12.0
	flash_light.omni_range = 22.0
	add_child(flash_light)
	var ltw := create_tween()
	ltw.tween_property(flash_light, "light_energy", 0.0, 0.42).set_ease(Tween.EASE_OUT)
	ltw.tween_callback(flash_light.queue_free)

	# 2. 螺旋上升侵蚀墨焰龙卷光柱（无盖开口锥筒，反向菲涅尔软边 + 深度软接触）
	var pillar := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.2
	cyl.bottom_radius = 1.65
	cyl.height = 11.5
	cyl.radial_segments = 32
	cyl.rings = 8
	cyl.cap_top = false
	cyl.cap_bottom = false
	pillar.mesh = cyl
	pillar.position = pos + Vector3(0.0, 5.75, 0.0)
	var pmat: ShaderMaterial = null
	if sh != null:
		pmat = ShaderMaterial.new()
		pmat.shader = sh
		pmat.set_shader_parameter("u_mode", 2)
		pmat.set_shader_parameter("u_intensity", 3.1)
		pmat.set_shader_parameter("u_progress", 0.0)
		pmat.set_shader_parameter("u_alpha", 0.96)
		pillar.material_override = pmat
	add_child(pillar)

	# 3. 贴地高速扩散撕裂冲击波环
	var wave := MeshInstance3D.new()
	var wq := QuadMesh.new()
	wq.size = Vector2(15.5, 15.5)
	wq.orientation = PlaneMesh.FACE_Y
	wave.mesh = wq
	wave.position = Vector3(pos.x, arena_center.y + 0.24, pos.z)
	var wmat: ShaderMaterial = null
	if sh != null:
		wmat = ShaderMaterial.new()
		wmat.shader = sh
		wmat.set_shader_parameter("u_mode", 3)
		wmat.set_shader_parameter("u_intensity", 2.9)
		wmat.set_shader_parameter("u_progress", 0.0)
		wmat.set_shader_parameter("u_alpha", 0.95)
		wave.material_override = wmat
	add_child(wave)

	# 4. 56 颗溅射赤金火星粒子爆发
	_spawn_ember_burst(pos + Vector3(0.0, 0.35, 0.0), 56, 6.5, 14.5, 1.4, 0.72)

	# 5. 地面 2.5s 残留焦裂灼痕（慢慢冷却熄灭）
	if tsh != null:
		var scar := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(11.5, 11.5)
		sq.orientation = PlaneMesh.FACE_Y
		scar.mesh = sq
		scar.position = Vector3(pos.x, arena_center.y + 0.21, pos.z)
		var smat := ShaderMaterial.new()
		smat.shader = tsh
		smat.set_shader_parameter("u_mode", 3)
		smat.set_shader_parameter("u_fill", 0.0)
		smat.set_shader_parameter("u_alpha", 0.92)
		scar.material_override = smat
		add_child(scar)
		var stw := create_tween()
		stw.tween_method(func(v: float) -> void: smat.set_shader_parameter("u_fill", v), 0.0, 1.0, 2.5).set_ease(Tween.EASE_IN)
		stw.tween_callback(scar.queue_free)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(pillar, "scale", Vector3(1.55, 1.15, 1.55), 0.56).set_ease(Tween.EASE_OUT)
	tw.tween_property(pillar, "rotation:y", 2.6, 0.56)
	if pmat != null:
		tw.tween_method(func(v: float) -> void: pmat.set_shader_parameter("u_progress", v), 0.0, 1.0, 0.56)
	if wmat != null:
		tw.tween_method(func(v: float) -> void: wmat.set_shader_parameter("u_progress", v), 0.0, 1.0, 0.44)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(pillar):
			pillar.queue_free()
		if is_instance_valid(wave):
			wave.queue_free()
	)


func _show_telegraph(pos: Vector3, diameter: float, mode: int) -> void:
	if _telegraph_mesh == null or _telegraph_mat == null:
		return
	var qm := _telegraph_mesh.mesh as QuadMesh
	if qm != null:
		qm.size = Vector2(diameter, diameter)
	_telegraph_mesh.position = Vector3(pos.x, arena_center.y + 0.22, pos.z)
	_telegraph_mat.set_shader_parameter("u_mode", mode)
	_telegraph_mat.set_shader_parameter("u_fill", 0.0)
	_telegraph_mesh.visible = true


func _update_telegraph(fill: float) -> void:
	if _telegraph_mat != null:
		_telegraph_mat.set_shader_parameter("u_fill", clampf(fill, 0.0, 1.0))


func _record_blade_ribbon_point() -> void:
	if _blade_base_marker == null or _blade_tip_marker == null:
		return
	_ribbon_points.append({
		"base": _blade_base_marker.global_position,
		"tip": _blade_tip_marker.global_position,
		"age": 0.0,
	})
	if _ribbon_points.size() > 18:
		_ribbon_points.remove_at(0)


func _tick_slash_ribbon(delta: float) -> void:
	if _ribbon_mesh == null:
		return
	for i in range(_ribbon_points.size() - 1, -1, -1):
		_ribbon_points[i]["age"] = float(_ribbon_points[i]["age"]) + delta
		if float(_ribbon_points[i]["age"]) > 0.28:
			_ribbon_points.remove_at(i)
	_ribbon_mesh.clear_surfaces()
	if _ribbon_points.size() < 2:
		return
	_ribbon_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(_ribbon_points.size()):
		var pt: Dictionary = _ribbon_points[i]
		var u_age := clampf(float(pt["age"]) / 0.28, 0.0, 1.0)
		_ribbon_mesh.surface_set_uv(Vector2(u_age, 0.0))
		_ribbon_mesh.surface_add_vertex(pt["base"])
		_ribbon_mesh.surface_set_uv(Vector2(u_age, 1.0))
		_ribbon_mesh.surface_add_vertex(pt["tip"])
	_ribbon_mesh.surface_end()


func _animate_masks_orbit(delta: float, radius_mult: float, spin_boost: float) -> void:
	if _mask_left == null or _mask_right == null:
		return
	var ang := _anim_t * (1.8 + spin_boost * 6.0)
	var bob := sin(_anim_t * 3.2) * 0.14
	var r := 1.35 * radius_mult
	_mask_left.position = _mask_left.position.lerp(Vector3(-cos(ang * 0.35) * r, 2.05 + bob, -sin(ang * 0.35) * r * 0.65), minf(1.0, delta * 8.0))
	_mask_right.position = _mask_right.position.lerp(Vector3(cos(ang * 0.35) * r, 2.05 - bob, sin(ang * 0.35) * r * 0.65), minf(1.0, delta * 8.0))


func _face_player(weight: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var dir := Vector2(_player.global_position.x - _boss_root.position.x, _player.global_position.z - _boss_root.position.z)
	if dir.length() > 0.15:
		var target_y := atan2(dir.x, dir.y)
		_boss_root.rotation.y = lerp_angle(_boss_root.rotation.y, target_y, clampf(weight, 0.0, 1.0))


func _clamp_boss_to_arena() -> void:
	var off := Vector2(_boss_root.position.x - arena_center.x, _boss_root.position.z - arena_center.z)
	if off.length() > arena_radius - 1.8:
		off = off.normalized() * (arena_radius - 1.8)
		_boss_root.position.x = arena_center.x + off.x
		_boss_root.position.z = arena_center.z + off.y


func _sync_aura_uniforms() -> void:
	var flash_v: float = 1.0 if _hit_flash_timer > 0.0 else 0.0
	var p2_v: float = 1.0 if phase >= 2 else 0.0
	var stun_v: float = 1.0 if state == State.STUNNED else 0.0
	for m in _aura_mats:
		if m != null:
			m.set_shader_parameter("u_hit_flash", flash_v)
			m.set_shader_parameter("u_phase2", p2_v)
			m.set_shader_parameter("u_stun", stun_v)
			m.set_shader_parameter("u_dissolve", _dissolve_val)


func _trigger_fov_breath(kick_deg: float) -> void:
	_fov_kick = maxf(_fov_kick, kick_deg)


func _tick_fov_breath(delta: float) -> void:
	if _fov_kick <= 0.01:
		return
	_fov_kick = move_toward(_fov_kick, 0.0, delta * 26.0)
	if _player != null and is_instance_valid(_player):
		var cam := _player.find_child("Camera3D", true, false) as Camera3D
		if cam != null:
			cam.fov = _base_cam_fov + _fov_kick


class _BossHitReceiver extends Node3D:
	var plugin: QiaoxiWorldBossPlugin = null

	func on_hit_by_player(from_pos: Vector3, knockback: float = 8.0, damage: float = 35.0, weapon_name: String = "武器") -> void:
		if plugin != null and is_instance_valid(plugin):
			plugin.on_hit_by_player(from_pos, knockback, damage, weapon_name)
