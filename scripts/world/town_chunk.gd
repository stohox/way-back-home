## 无缝主世界区域区块控制器（TownChunk）
##
## 封装一个已有独立地点场景（如田六村/桥东市场/中心小学），
## 自动剥离重复的 Player / HUD / WorldEnvironment / 方向光 / 无限平板碰撞 / 户外切图出口，
## 保留 Era2008 / Era2026 / SharedProps 实体与内存物件，并支持按距离裁剪细节与局部灯光。
class_name TownChunk
extends Node3D

@export var chunk_id: String = ""
@export var district_name: String = ""
@export var source_scene_path: String = ""
@export var bounds_center_local: Vector3 = Vector3.ZERO
@export var district_radius: float = 42.0

var era_2008: Node3D = null
var era_2026: Node3D = null
var shared_props: Node3D = null
var _detail_active: bool = true
var _loaded_root: Node3D = null
var _cullable_lights: Array[Light3D] = []
var _cullable_particles: Array[GPUParticles3D] = []
var _cullable_npcs: Array[Node] = []


func load_chunk() -> bool:
	if _loaded_root != null:
		return true
	if source_scene_path.is_empty() or not ResourceLoader.exists(source_scene_path):
		GameLogger.error("TownChunk 场景不存在: %s" % source_scene_path)
		return false
	var packed := load(source_scene_path) as PackedScene
	if packed == null:
		return false
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return false

	# 剥离外围脚本，防止子场景内部运行 SceneBase._ready() 覆盖主世界 HUD 与状态
	inst.set_script(null)
	inst.name = "DistrictContent"
	add_child(inst)
	_loaded_root = inst

	era_2008 = inst.get_node_or_null("Era2008") as Node3D
	era_2026 = inst.get_node_or_null("Era2026") as Node3D
	shared_props = inst.get_node_or_null("SharedProps") as Node3D

	# 移除重复的独立运行时节点
	for redundant_name in ["Player", "HUD", "TransitionOverlay", "PostProcessLayer", "WorldEnvironment", "PauseMenu", "DebugKeys", "MobileControls", "DialogueUI"]:
		var r := inst.get_node_or_null(redundant_name)
		if r != null:
			r.queue_free()

	# 移除各子场景自己的 Sun 方向光（主世界统一由 TownWorld 调度 1 盏主太阳光）
	for era_node in [era_2008, era_2026]:
		if era_node != null:
			for ch in era_node.get_children():
				if ch is DirectionalLight3D:
					ch.queue_free()

	if shared_props != null:
		# 移除 200x200 独立地面碰撞（主世界统一使用整张小镇地面）与户外传送门口（路网直接连通）
		var gnd := shared_props.get_node_or_null("Ground")
		if gnd != null:
			gnd.queue_free()
		for ch in shared_props.get_children():
			if ch is Area3D and ch.get_script() != null and ch.get("target_scene_id") != null:
				ch.queue_free()

	# 剥离旧单体 GLB 内部会遮挡新路网的山体、局部大地板、旧桥栏杆与外围杂景
	# 对于桥东市场，直接移除旧的整体街道/桥梁模型，改由新镇路网与模块化沿街建筑承接（保留夜市摊位/NPC/老物件）
	_strip_seamless_conflicts(inst)
	if chunk_id == "qiaodong_market":
		for env_path in ["Era2008/Env2008", "Era2026/Env2026", "SharedProps/EnvShared"]:
			var old_env := inst.get_node_or_null(env_path)
			if old_env != null:
				old_env.queue_free()

	_collect_cullables(inst)
	return true


func _strip_seamless_conflicts(node: Node) -> void:
	const EXACT_STRIP_PREFIXES := [
		"SM_Shared_Hills",
		"SM_Shared_Terrain",
		"SM_Shared_BankMeadow",
		"SM_Shared_CountrysideGround",
		"SM_Shared_QishuiRiver",
		"SM_Shared_VillagePond",
		"SM_Shared_Paddies",
		"SM_Shared_GreenhouseHoops",
		"SM_Shared_TownHouses",
		"SM_Shared_BgTree",
		"SM_Past_BridgeAndRoads",
		"SM_Past_Road_",
		"SM_Present_Road_",
		"SM_Past_Wooden_Bridge",
		"SM_Present_Concrete_Bridge",
		"COL_Past_BridgeRail",
		"COL_Present_BridgeRail",
		"COL_Shared_Tree_Bridge",
	]
	for ch in node.get_children():
		var cname := ch.name
		var should_strip := false
		for pref in EXACT_STRIP_PREFIXES:
			if cname.begins_with(pref):
				should_strip = true
				break
		if should_strip:
			ch.queue_free()
		else:
			_strip_seamless_conflicts(ch)


func _collect_cullables(node: Node) -> void:
	for ch in node.get_children():
		if ch is OmniLight3D or ch is SpotLight3D:
			_cullable_lights.append(ch as Light3D)
		elif ch is GPUParticles3D:
			_cullable_particles.append(ch as GPUParticles3D)
		elif ch is NpcBase or ch is NightmarketStall:
			_cullable_npcs.append(ch)
		_collect_cullables(ch)


func toggle_era(era: String) -> void:
	if era_2008 != null:
		era_2008.visible = (era == "2008")
		_set_era_static_collisions(era_2008, era == "2008")
	if era_2026 != null:
		era_2026.visible = (era == "2026")
		_set_era_static_collisions(era_2026, era == "2026")


func _set_era_static_collisions(root: Node, enabled: bool) -> void:
	for child in root.get_children():
		if child is StaticBody3D:
			for sub in child.get_children():
				if sub is CollisionShape3D:
					(sub as CollisionShape3D).disabled = not enabled
		_set_era_static_collisions(child, enabled)


func set_detail_active(active: bool) -> void:
	if _detail_active == active:
		return
	_detail_active = active
	for l in _cullable_lights:
		if is_instance_valid(l):
			l.visible = active
	for p in _cullable_particles:
		if is_instance_valid(p):
			p.visible = active
	for n in _cullable_npcs:
		if is_instance_valid(n):
			if n.has_method("set_detail_active"):
				n.call("set_detail_active", active)
			n.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func is_detail_active() -> bool:
	return _detail_active


func get_bounds_center_world() -> Vector3:
	return to_global(bounds_center_local)
