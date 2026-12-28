## 原神风格快捷切人 & 视觉壳层隔离原型控制器（CharacterSwitchProto）
##
## 设计边界：
##   - 严禁侵入修改 player.gd / hud.gd / zhangbang_town.tscn
##   - 通过外部挂接 Player + 订阅 GameState.character_changed 实现状态守卫、冷却、预热与过渡特效
##   - 对比三套实验方案：
##       S1: 现状冷加载直切（基准对照）
##       S2: 预热瞬切 + 暖金竖向光柱/粒子（原神帧结构适配） + 0.8s 全局冷却 + 防抖落盘
##       S3: 预热柔光淡入 + 镜头微缓冲（胶片怀旧风） + 0.8s 全局冷却 + 防抖落盘
class_name CharacterSwitchProto
extends Node

signal switch_started(from_id: String, to_id: String, variant: String)
signal switch_completed(char_id: String, latency_ms: float, variant: String)
signal switch_rejected(reason: String, target_id: String)
signal cooldown_updated(remaining: float, total: float)

enum SwitchVariant {
	S1_BASELINE_COLD,
	S2_GENSHIN_PILLAR,
	S3_FILM_SOFT_FADE,
}

const DEFAULT_COOLDOWN_SEC := 0.80
const SAVE_DEBOUNCE_SEC := 1.50
const S2_VFX_DURATION := 0.55
const S3_FADE_DURATION := 0.22

var variant: SwitchVariant = SwitchVariant.S2_GENSHIN_PILLAR
var cooldown_duration: float = DEFAULT_COOLDOWN_SEC
var cooldown_remaining: float = 0.0
var is_switching: bool = false

## 实验统计指标
var last_switch_latency_ms: float = 0.0
var disk_flush_count: int = 0
var rejected_count: int = 0
var last_reject_reason: String = ""
var last_vfx_node_name: String = ""
var frame0_tree_active: bool = false

var _player: Node = null
var _is_prewarmed: bool = false
var _pending_save_char_id: String = ""
var _save_debounce_timer: float = 0.0
var _vfx_root: Node3D = null
var _vfx_timer: float = 0.0
var _driving_blocked: bool = false
var _dialogue_blocked: bool = false


func attach_player(player_node: Node) -> void:
	_player = player_node


func set_external_guards(in_vehicle: bool, in_dialogue: bool) -> void:
	_driving_blocked = in_vehicle
	_dialogue_blocked = in_dialogue


func prewarm_roster() -> float:
	var t0 := Time.get_ticks_usec()
	if _player != null and is_instance_valid(_player) and _player.has_method("_ensure_extra_model"):
		for cid in GameState.CHARACTER_IDS:
			if cid != "default":
				_player.call("_ensure_extra_model", cid)
	_is_prewarmed = true
	return float(Time.get_ticks_usec() - t0) / 1000.0


func get_off_field_roster(active_id: String = "") -> Array[String]:
	## 借鉴原神移动端“仅显示后台待命角色”原则：3 角色队伍右侧只占 2 行，节省 33% 纵向空间
	var cur := active_id if not active_id.is_empty() else _get_current_char_id()
	var res: Array[String] = []
	for cid in GameState.CHARACTER_IDS:
		if cid != cur:
			res.append(cid)
	return res


func can_switch(target_id: String) -> Dictionary:
	var norm := GameState._normalize_character_id(target_id)
	var cur := _get_current_char_id()
	if norm == cur:
		return {"ok": false, "reason": "already_active"}
	if variant != SwitchVariant.S1_BASELINE_COLD and cooldown_remaining > 0.0:
		return {"ok": false, "reason": "cooldown"}
	if _player == null or not is_instance_valid(_player):
		return {"ok": false, "reason": "no_player"}
	if bool(_player.get("input_locked")):
		return {"ok": false, "reason": "input_locked"}
	if _driving_blocked:
		return {"ok": false, "reason": "in_vehicle"}
	if _dialogue_blocked or (DialogueManager != null and DialogueManager.is_active):
		return {"ok": false, "reason": "in_dialogue"}
	if EraController != null and EraController.is_transitioning:
		return {"ok": false, "reason": "era_transitioning"}
	return {"ok": true, "reason": ""}


func request_switch(target_id: String) -> bool:
	var check := can_switch(target_id)
	if not bool(check.get("ok", false)):
		rejected_count += 1
		last_reject_reason = str(check.get("reason", "unknown"))
		switch_rejected.emit(last_reject_reason, target_id)
		return false

	var from_id := _get_current_char_id()
	var to_id := GameState._normalize_character_id(target_id)
	var vname := _variant_name()
	is_switching = true
	switch_started.emit(from_id, to_id, vname)

	var t0 := Time.get_ticks_usec()
	# 记录切人前姿态与高度不变量（禁止切人篡改下蹲/游泳/飞行/朝向）
	var prev_crouch := bool(_player.get("is_crouching"))
	var prev_swim := bool(_player.get("is_swimming"))
	var prev_fly := bool(_player.get("is_flying"))
	var prev_rot_y := (_player as Node3D).rotation.y if _player is Node3D else 0.0

	if variant == SwitchVariant.S1_BASELINE_COLD:
		# S1 对照：复现现状直调 GameState.set_selected_character（每次立即同步落盘）
		GameState.set_selected_character(to_id)
		disk_flush_count += 1
	else:
		# S2 / S3：仅更新内存态并应用模型，落盘防抖且战斗模式严禁写盘
		GameState.selected_character_id = to_id
		GameState.character_changed.emit(to_id)
		if _player.has_method("set_character_skin"):
			_player.call("set_character_skin", to_id)
		_sync_frame0_animation_pose()
		_spawn_transition_vfx()
		cooldown_remaining = cooldown_duration
		cooldown_updated.emit(cooldown_remaining, cooldown_duration)
		if not GameState.is_combat_session:
			_pending_save_char_id = to_id
			_save_debounce_timer = SAVE_DEBOUNCE_SEC

	# 守卫姿态不变量
	_player.set("is_crouching", prev_crouch)
	_player.set("is_swimming", prev_swim)
	_player.set("is_flying", prev_fly)
	if _player is Node3D:
		(_player as Node3D).rotation.y = prev_rot_y

	frame0_tree_active = _is_active_rig_tree_running()
	last_switch_latency_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	is_switching = false
	switch_completed.emit(to_id, last_switch_latency_ms, vname)
	return true


func step_simulation(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining = maxf(0.0, cooldown_remaining - delta)
		cooldown_updated.emit(cooldown_remaining, cooldown_duration)
	if _vfx_timer > 0.0:
		_vfx_timer = maxf(0.0, _vfx_timer - delta)
		if _vfx_root != null and is_instance_valid(_vfx_root):
			var denom := S2_VFX_DURATION if variant == SwitchVariant.S2_GENSHIN_PILLAR else S3_FADE_DURATION
			var ratio := clampf(_vfx_timer / maxf(denom, 0.01), 0.0, 1.0)
			_vfx_root.scale = Vector3(1.0 + (1.0 - ratio) * 0.15, 0.35 + ratio * 0.85, 1.0 + (1.0 - ratio) * 0.15)
			if _vfx_timer <= 0.0:
				_vfx_root.queue_free()
				_vfx_root = null
	if not _pending_save_char_id.is_empty():
		_save_debounce_timer -= delta
		if _save_debounce_timer <= 0.0:
			flush_pending_save()


func flush_pending_save() -> bool:
	if _pending_save_char_id.is_empty():
		return false
	if GameState.is_combat_session:
		_pending_save_char_id = ""
		return false
	var cid := _pending_save_char_id
	_pending_save_char_id = ""
	var cfg := ConfigFile.new()
	cfg.load(GameState.SETTINGS_PATH)
	cfg.set_value("player", "selected_character_id", cid)
	cfg.save(GameState.SETTINGS_PATH)
	disk_flush_count += 1
	return true


func _process(delta: float) -> void:
	step_simulation(delta)


func _get_current_char_id() -> String:
	if GameState != null:
		return GameState.selected_character_id
	return "default"


func _variant_name() -> String:
	match variant:
		SwitchVariant.S1_BASELINE_COLD:
			return "S1_BASELINE_COLD"
		SwitchVariant.S2_GENSHIN_PILLAR:
			return "S2_GENSHIN_PILLAR"
		SwitchVariant.S3_FILM_SOFT_FADE:
			return "S3_FILM_SOFT_FADE"
	return "UNKNOWN"


func _sync_frame0_animation_pose() -> void:
	## 强制新激活角色的 AnimationTree 在第 0 帧立刻 advance(0.0)，避免出现 1 帧绑定姿态/T-pose 闪帧
	if _player == null or not _player.has_method("_get_active_rig_key"):
		return
	var rigs_v = _player.get("_rigs")
	if not (rigs_v is Dictionary):
		return
	var active_key := str(_player.call("_get_active_rig_key"))
	var rigs: Dictionary = rigs_v
	if not rigs.has(active_key):
		return
	var tree = (rigs[active_key] as Dictionary).get("anim_tree")
	if tree is AnimationTree:
		var at := tree as AnimationTree
		at.active = true
		at.advance(0.0)


func _is_active_rig_tree_running() -> bool:
	if _player == null or not _player.has_method("_get_active_rig_key"):
		return false
	var rigs_v = _player.get("_rigs")
	if not (rigs_v is Dictionary):
		return false
	var active_key := str(_player.call("_get_active_rig_key"))
	if not (rigs_v as Dictionary).has(active_key):
		return false
	var rig: Dictionary = (rigs_v as Dictionary)[active_key]
	var tree = rig.get("anim_tree")
	if tree is AnimationTree:
		return (tree as AnimationTree).active
	var root_n = rig.get("root")
	return root_n is Node3D and (root_n as Node3D).visible


func _spawn_transition_vfx() -> void:
	if _vfx_root != null and is_instance_valid(_vfx_root):
		_vfx_root.queue_free()
		_vfx_root = null
	if _player == null or not (_player is Node3D):
		return
	var vp := (_player as Node3D).get_node_or_null("VisualPivot") as Node3D
	if vp == null:
		return
	var root := Node3D.new()
	if variant == SwitchVariant.S2_GENSHIN_PILLAR:
		root.name = "ProtoSwitchPillarVFX"
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.42
		cyl.bottom_radius = 0.56
		cyl.height = 1.95
		cyl.radial_segments = 12
		mi.mesh = cyl
		mi.position = Vector3(0.0, 0.98, 0.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = Color(1.0, 0.88, 0.52, 0.42)
		mi.material_override = mat
		root.add_child(mi)
		_vfx_timer = S2_VFX_DURATION
	else:
		root.name = "ProtoSwitchFilmHaloVFX"
		var mi := MeshInstance3D.new()
		var ring := TorusMesh.new()
		ring.inner_radius = 0.34
		ring.outer_radius = 0.50
		mi.mesh = ring
		mi.position = Vector3(0.0, 0.14, 0.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.96, 0.91, 0.78, 0.50)
		mi.material_override = mat
		root.add_child(mi)
		_vfx_timer = S3_FADE_DURATION
	vp.add_child(root)
	_vfx_root = root
	last_vfx_node_name = root.name
