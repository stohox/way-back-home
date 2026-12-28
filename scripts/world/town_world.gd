## 张塝镇无缝主世界控制器（TownWorld）
##
## 负责：
##   - 从 data/town_chunks.json 加载田六村、桥东市场、中心小学区块并拼接连续路网底盘
##   - 统一调度唯一 WorldEnvironment、单一主太阳光、Era2008 / Era2026 同步切换
##   - 按玩家距离流式裁剪远端区块细节灯光/粒子，守住 Iris Xe 60 FPS 红线
##   - 实时监测玩家所在区域，刷新 HUD 地名与自动解锁快速传送地标
##   - 支持 M 键小镇地图快速传送（含过渡遮罩与安全地面落点）
class_name TownWorld
extends Node3D

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_2008: DirectionalLight3D = $Sun2008
@onready var sun_2026: DirectionalLight3D = $Sun2026
@onready var chunks_root: Node3D = $ChunksRoot
@onready var roads_root: Node3D = $RoadsRoot
@onready var player: CharacterBody3D = $Player
@onready var transition_overlay: ColorRect = $TransitionOverlay
@onready var hud: CanvasLayer = $HUD

var scene_id: String = "zhangbang_town"
var current_district_id: String = "tianliu_village"
var detail_cull_radius: float = 125.0

var _env_2008: Environment = null
var _env_2026: Environment = null
var _chunks: Dictionary = {}
var _chunk_order: Array[TownChunk] = []
var _road_mats_2008: Array[Material] = []
var _road_mats_2026: Array[Material] = []
var _road_meshes: Array[MeshInstance3D] = []
var _road_lines_2026: Array[MeshInstance3D] = []
var _era_blocks_2008: Array[Node3D] = []
var _era_blocks_2026: Array[Node3D] = []
var _has_blender_valley: bool = false
var _has_blender_bridge: bool = false
var _has_blender_qiaodong: bool = false
var _cull_timer: float = 0.0
const TownVehicleScript := preload("res://scripts/world/town_vehicle.gd")
const TownResidentScript := preload("res://scripts/world/town_resident_npc.gd")
const TownDressingScript := preload("res://scripts/world/town_dressing_manager.gd")
const TownSceneryOverhaulScript := preload("res://scripts/world/town_scenery_overhaul.gd")
const TownRoadNavigatorScript := preload("res://scripts/world/town_road_navigator.gd")
const DynamicSkyShader := preload("res://assets/shaders/dynamic_town_sky.gdshader")
const RoadDetailShader := preload("res://assets/shaders/world_detail_surface.gdshader")
const GpsRouteShader := preload("res://assets/shaders/gps_route.gdshader")

var _shared_road_mat_2008: Material = null
var _shared_road_mat_2026: Material = null
var _dressing_manager: Node3D = null
var _scenery_overhaul: Node3D = null
var _road_nav: TownRoadNavigator = null
var _gps_route_mesh: MeshInstance3D = null
var _gps_target_pos: Vector3 = Vector3.ZERO
var _has_gps_route: bool = false
var _gps_refresh_timer: float = 0.0

## 高空鸟瞰全景相机状态（N 键一键切换，WASD 平移 + 拖拽环绕 + 滚轮缩放 + P 航拍保存）
var is_aerial_mode: bool = false
var _aerial_cam: Camera3D = null
var _aerial_focus: Vector3 = Vector3(8.0, 0.0, -25.0)
var _aerial_yaw: float = deg_to_rad(-28.0)
var _aerial_pitch: float = deg_to_rad(-44.0)
var _aerial_dist: float = 135.0
var _aerial_dragging: bool = false
var _aerial_taking_photo: bool = false

var _pos_save_timer: float = 0.0
var _is_fast_traveling: bool = false
var _town_map_ui: Node = null
var _waypoint_beacon: MeshInstance3D = null
var _dynamic_env: Environment = null
var _sky_mat: ShaderMaterial = null
var _rain_particles: GPUParticles3D = null
var _billboard_meshes: Array[MeshInstance3D] = []
var _lamp_bulb_meshes: Array[MeshInstance3D] = []
var _street_omni_lights: Array[OmniLight3D] = []
var _sign_labels: Array[Label3D] = []
var _residents: Array[TownResidentNpc] = []


func _ready() -> void:
	SceneManager.current_scene_id = "zhangbang_town"
	_env_2008 = load("res://assets/era_2008_environment.tres")
	_env_2026 = load("res://assets/era_2026_environment.tres")

	_ensure_transition_layer()
	_mount_shared_ui()
	_load_town_layout()
	_road_nav = TownRoadNavigatorScript.new()
	_road_nav.build_from_json("res://data/town_chunks.json")
	_mount_town_dressing()
	_mount_li_shizhen_statue()
	_mount_town_audio_zones()
	_setup_dynamic_sky_and_rain()
	_spawn_town_vehicles()
	_spawn_town_residents()
	_mount_feature_plugins()
	_apply_initial_player_placement()

	toggle_era(EraController.current_era)

	if transition_overlay != null:
		EraController.register_transition_overlay(transition_overlay)
	if hud != null:
		NarrationSystem.register_hud(hud)
		if _town_map_ui != null and hud.has_method("register_town_map_ui"):
			hud.call("register_town_map_ui", _town_map_ui)

	_sync_post_process_visibility()
	GameState.settings_changed.connect(_sync_post_process_visibility)
	EraController.era_changed.connect(_on_era_changed)
	if TimeWeatherManager != null:
		TimeWeatherManager.time_weather_changed.connect(_on_time_weather_changed)

	if AudioBus != null and AudioBus.has_method("ensure_era_audio"):
		AudioBus.call("ensure_era_audio", EraController.current_era)

	_update_district_and_culling(true)
	GameState.on_scene_entered("zhangbang_town")

	if not GameState.intro_played and EraController.current_era == "2008" and current_district_id == "tianliu_village":
		GameState.intro_played = true
		GameState.save_game()
		_play_intro_deferred()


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
		["TownMapUI", "res://scenes/ui/town_map_ui.tscn"],
	]:
		if get_node_or_null(entry[0]) == null:
			var packed := load(entry[1]) as PackedScene
			if packed != null:
				var inst := packed.instantiate()
				add_child(inst)
				if entry[0] == "MobileControls" and inst.has_method("set_combat_mode"):
					inst.call("set_combat_mode", false)
				elif entry[0] == "TownMapUI":
					_town_map_ui = inst


func _mount_feature_plugins() -> void:
	var plugins_root := get_node_or_null("PluginsRoot") as Node3D
	if plugins_root == null:
		plugins_root = Node3D.new()
		plugins_root.name = "PluginsRoot"
		add_child(plugins_root)

	if FeatureFlags.is_enabled("wanted_stars_2008"):
		var ws_sys := WantedStarsSystem.new()
		ws_sys.name = "WantedStarsSystem"
		ws_sys.bind_player(player)
		plugins_root.add_child(ws_sys)

		var ws_hud := WantedStarsHud.new()
		ws_hud.name = "WantedStarsHud"
		plugins_root.add_child(ws_hud)
		ws_hud.bind_system(ws_sys)

		var heist := MelonHeistController.new()
		heist.name = "MelonHeistController"
		plugins_root.add_child(heist)
		heist.bind_system(ws_sys)
		ws_hud.bind_heist(heist)

		var melon_trigger := MischiefTrigger.new()
		melon_trigger.name = "Mischief_StealMelon"
		melon_trigger.setup(ws_sys, "steal_melon", Vector3(-36.0, 0.02, -350.0), "抱走大西瓜（西瓜田大作战）")
		melon_trigger.bind_heist(heist)
		plugins_root.add_child(melon_trigger)

		var dropoff := MelonDropoffArea.new()
		dropoff.name = "Dropoff_SecretBase"
		dropoff.setup(heist, Vector3(-66.5, 0.02, -369.5), 2.8)
		plugins_root.add_child(dropoff)

		var grandma_zone := SafeZoneArea.new()
		grandma_zone.name = "SafeZone_GrandmaHouse"
		grandma_zone.setup(ws_sys, "grandma_house", Vector3(-55.2, 0.02, -375.5), 3.4)
		plugins_root.add_child(grandma_zone)

		var keeper := WantedChaserNpc.new()
		var keeper_wps: Array[Vector3] = [Vector3(-39.5, 0.02, -350.0), Vector3(-41.5, 0.02, -346.5)]
		keeper.setup(ws_sys, "keeper", Vector3(-39.5, 0.02, -350.0), keeper_wps, player)
		plugins_root.add_child(keeper)

		var mom := WantedChaserNpc.new()
		var mom_wps: Array[Vector3] = [Vector3(-54.2, 0.02, -381.0), Vector3(-42.0, 0.02, -381.0)]
		mom.setup(ws_sys, "mom", Vector3(-54.2, 0.02, -381.0), mom_wps, player)
		plugins_root.add_child(mom)

	if FeatureFlags.is_enabled("traffic_police_2026"):
		var tp_sys := TrafficPoliceSystem.new()
		tp_sys.name = "TrafficPoliceSystem"
		plugins_root.add_child(tp_sys)

		var tp_hud := TrafficPoliceHud.new()
		tp_hud.name = "TrafficPoliceHud"
		plugins_root.add_child(tp_hud)
		tp_hud.bind_system(tp_sys)

		var bridge_cam := SpeedCameraArea.new()
		bridge_cam.name = "SpeedCam_ZhangbangBridge"
		bridge_cam.setup("限速 30 · 张塝大桥测速", Vector3(-11.5, 1.85, -18.5))
		plugins_root.add_child(bridge_cam)

		var market_cam := SpeedCameraArea.new()
		market_cam.name = "SpeedCam_QiaodongMarket"
		market_cam.setup("限速 25 · 集市慢行", Vector3(45.0, 0.05, 56.0))
		plugins_root.add_child(market_cam)

		var retake_desk := RetakeDeskTrigger.new()
		retake_desk.name = "RetakeDesk_Dongsheng"
		retake_desk.setup(tp_sys, Vector3(-118.0, 0.08, -234.0))
		plugins_root.add_child(retake_desk)

	if FeatureFlags.is_enabled("river_activities"):
		var river_plugin := RiverActivitiesPlugin.new()
		river_plugin.name = "RiverActivitiesPlugin"
		plugins_root.add_child(river_plugin)
		river_plugin.setup(player)

	if FeatureFlags.is_enabled("driving_school_exam"):
		var ds_plugin := DrivingSchoolPlugin.new()
		ds_plugin.name = "DrivingSchoolPlugin"
		plugins_root.add_child(ds_plugin)
		ds_plugin.setup(player)

	if FeatureFlags.is_enabled("middle_school_campus"):
		var ms_plugin := MiddleSchoolPlugin.new()
		ms_plugin.name = "MiddleSchoolPlugin"
		plugins_root.add_child(ms_plugin)
		ms_plugin.setup(player)

	if FeatureFlags.is_enabled("kunkun_basketball"):
		var bball_plugin := BasketballEggPlugin.new()
		bball_plugin.name = "BasketballEggPlugin"
		plugins_root.add_child(bball_plugin)
		bball_plugin.setup(player)

	if FeatureFlags.is_enabled("butcher_boss_encounter"):
		var boss_plugin := ButcherBossPlugin.new()
		boss_plugin.name = "ButcherBossPlugin"
		plugins_root.add_child(boss_plugin)
		boss_plugin.setup(player)

	if FeatureFlags.is_enabled("town_sandbox_combat"):
		var sandbox_combat := TownSandboxCombatPlugin.new()
		sandbox_combat.name = "TownSandboxCombatPlugin"
		plugins_root.add_child(sandbox_combat)
		sandbox_combat.setup(player)

	if FeatureFlags.is_enabled("old_house_museum"):
		var museum := OldHouseMuseumPlugin.new()
		museum.name = "OldHouseMuseumPlugin"
		museum.museum_mode = "exterior_portal"
		plugins_root.add_child(museum)
		museum.setup(player)

	if FeatureFlags.is_enabled("qichun_dialect"):
		var dialect := QichunDialectPlugin.new()
		dialect.name = "QichunDialectPlugin"
		plugins_root.add_child(dialect)

	if FeatureFlags.is_enabled("fantasy_bosses"):
		var fantasy := FantasyBossesPlugin.new()
		fantasy.name = "FantasyBossesPlugin"
		plugins_root.add_child(fantasy)
		fantasy.setup(player)

	if FeatureFlags.is_enabled("wallet"):
		var wallet := WalletPlugin.new()
		wallet.name = "WalletPlugin"
		plugins_root.add_child(wallet)
		wallet.setup(player)

	if FeatureFlags.is_enabled("retro_phone_radio"):
		var phone_radio := RetroPhoneRadioPlugin.new()
		phone_radio.name = "RetroPhoneRadioPlugin"
		plugins_root.add_child(phone_radio)

	if FeatureFlags.is_enabled("huangmei_opera"):
		var opera_plugin := HuangmeiOperaPlugin.new()
		opera_plugin.name = "HuangmeiOperaPlugin"
		plugins_root.add_child(opera_plugin)
		opera_plugin.setup(player)

	if FeatureFlags.is_enabled("tian_ancestral_hall"):
		var hall_plugin := TianAncestralHallPlugin.new()
		hall_plugin.name = "TianAncestralHallPlugin"
		plugins_root.add_child(hall_plugin)

	if FeatureFlags.is_enabled("huailin_temple"):
		var temple_plugin := HuailinTemplePlugin.new()
		temple_plugin.name = "HuailinTemplePlugin"
		plugins_root.add_child(temple_plugin)
		temple_plugin.setup(player)

	if FeatureFlags.is_enabled("town_minimap"):
		var minimap_plugin := TownMinimapPlugin.new()
		minimap_plugin.name = "TownMinimapPlugin"
		plugins_root.add_child(minimap_plugin)
		minimap_plugin.setup(player)

	if FeatureFlags.is_enabled("quick_character_switch_proto"):
		var switch_plugin := CharacterSwitchPlugin.new()
		switch_plugin.name = "CharacterSwitchPlugin"
		plugins_root.add_child(switch_plugin)
		switch_plugin.setup(player)

	if FeatureFlags.is_enabled("qiaoxi_world_boss"):
		var qx_boss := QiaoxiWorldBossPlugin.new()
		qx_boss.name = "QiaoxiWorldBossPlugin"
		plugins_root.add_child(qx_boss)
		qx_boss.setup(player)


func _load_town_layout() -> void:
	var path := "res://data/town_chunks.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		GameLogger.error("town_chunks.json 不存在")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		GameLogger.error("town_chunks.json 解析失败")
		return
	var data := json.data as Dictionary
	detail_cull_radius = float(data.get("detail_cull_radius", 125.0))

	for c_def in data.get("chunks", []):
		if not (c_def is Dictionary):
			continue
		var cd := c_def as Dictionary
		var chunk := TownChunk.new()
		chunk.chunk_id = str(cd.get("id", ""))
		chunk.name = "Chunk_" + chunk.chunk_id
		chunk.district_name = str(cd.get("name", chunk.chunk_id))
		chunk.source_scene_path = str(cd.get("scene_file", ""))
		var off: Dictionary = cd.get("offset", {})
		chunk.position = Vector3(float(off.get("x", 0.0)), float(off.get("y", 0.0)), float(off.get("z", 0.0)))
		chunk.rotation.y = deg_to_rad(float(cd.get("rotation_y", 0.0)))
		var bc: Dictionary = cd.get("bounds_center", {})
		chunk.bounds_center_local = Vector3(float(bc.get("x", 0.0)), float(bc.get("y", 0.0)), float(bc.get("z", 0.0))) - chunk.position
		chunk.district_radius = float(cd.get("district_radius", 42.0))
		chunks_root.add_child(chunk)
		chunk.load_chunk()
		_chunks[chunk.chunk_id] = chunk
		_chunk_order.append(chunk)

	_mount_blender_environment_assets()
	if not _has_blender_valley:
		_build_valley_and_distant_hills()
	_build_roads(data.get("roads", []))
	if not _has_blender_valley:
		_build_river_strip(data.get("river", {}))
	if not _has_blender_qiaodong:
		_build_qiaodong_plaza(data.get("plaza", {}))
		_build_qiaodong_starter_street_blocks()
	else:
		_mount_qiaodong_chinese_signs()
	_build_reserved_gates(data.get("reserved_gates", []))


## 挂载 Blender 5.3 精建的 1:1 河谷地形、微拱张塝大桥、桥东五岔路口及沿街楼群，并接入双年代材质与显隐切换
func _mount_blender_environment_assets() -> void:
	const VALLEY_GLB := "res://assets/models/environment/env_zhangbang_river_valley.glb"
	const BRIDGE_GLB := "res://assets/models/environment/env_zhangbang_bridge.glb"
	const QIAODONG_GLB := "res://assets/models/environment/env_qiaodong_hub.glb"

	if ResourceLoader.exists(VALLEY_GLB):
		var v_packed := load(VALLEY_GLB) as PackedScene
		if v_packed != null:
			var v_inst := v_packed.instantiate() as Node3D
			if v_inst != null:
				v_inst.name = "Env_ZhangbangRiverValley"
				roads_root.add_child(v_inst)
				_has_blender_valley = true

	if ResourceLoader.exists(BRIDGE_GLB):
		var b_packed := load(BRIDGE_GLB) as PackedScene
		if b_packed != null:
			var b_inst := b_packed.instantiate() as Node3D
			if b_inst != null:
				b_inst.name = "Env_ZhangbangBridge"
				roads_root.add_child(b_inst)
				_has_blender_bridge = true
				_wire_blender_era_nodes(b_inst)

	if ResourceLoader.exists(QIAODONG_GLB):
		var q_packed := load(QIAODONG_GLB) as PackedScene
		if q_packed != null:
			var q_inst := q_packed.instantiate() as Node3D
			if q_inst != null:
				q_inst.name = "Env_QiaodongHub1to1"
				roads_root.add_child(q_inst)
				_has_blender_qiaodong = true
				_wire_blender_era_nodes(q_inst)


func _wire_blender_era_nodes(root: Node) -> void:
	for ch in root.get_children():
		var cname := ch.name
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if cname == "SM_Bridge_RoadDeck" or cname == "SM_Qiaodong_PlazaRoad":
				_road_mats_2008.append(_get_shared_road_material("2008"))
				_road_mats_2026.append(_get_shared_road_material("2026"))
				_road_meshes.append(mi)
			elif cname == "SM_Bridge_YellowLines2026":
				_road_lines_2026.append(mi)
			elif cname.begins_with("SM_QD_08"):
				_era_blocks_2008.append(mi)
				if "Sign" in cname:
					_billboard_meshes.append(mi)
			elif cname.begins_with("SM_QD_26"):
				_era_blocks_2026.append(mi)
				if "Sign" in cname:
					_billboard_meshes.append(mi)
			elif cname == "SM_QD_Shell_LampBulb" or cname == "SM_Bridge_LampBulbs":
				_lamp_bulb_meshes.append(mi)
		if ch is Node3D and (cname == "Qiaodong_Era2008" or cname == "Qiaodong_Era2026"):
			if cname == "Qiaodong_Era2008":
				_era_blocks_2008.append(ch as Node3D)
			else:
				_era_blocks_2026.append(ch as Node3D)
		_wire_blender_era_nodes(ch)


## 从 build_qiaodong_hub_1to1.py 导出的精准坐标 JSON 挂载 1F 商户与 2F/3F 市场广告牌文字，以及 19:00 夜间路灯池
func _mount_qiaodong_chinese_signs() -> void:
	const META_PATH := "res://assets/models/environment/qiaodong_signs_and_lamps.json"
	var signs: Array = []
	var lamps: Array = []
	if FileAccess.file_exists(META_PATH) or ResourceLoader.exists(META_PATH):
		var f := FileAccess.open(META_PATH, FileAccess.READ)
		if f != null:
			var j := JSON.new()
			if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
				var d := j.data as Dictionary
				signs = d.get("signs", [])
				lamps = d.get("lamps", [])

	for sd_v in signs:
		if not (sd_v is Dictionary):
			continue
		var sd := sd_v as Dictionary
		var p_arr: Array = sd.get("pos", [0.0, 3.55, 0.0])
		if p_arr.size() < 3:
			continue
		var pos := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		var yaw := float(sd.get("yaw", 0.0))
		var tier := int(sd.get("tier", 1))
		var is_vert := bool(sd.get("vertical", false))
		for era_idx in [0, 1]:
			var lbl := Label3D.new()
			lbl.text = str(sd.get("s08" if era_idx == 0 else "s26", ""))
			lbl.position = pos
			lbl.rotation.y = deg_to_rad(yaw)
			if is_vert:
				lbl.font_size = 64
				lbl.pixel_size = 0.0135
				lbl.line_spacing = 4.0
			else:
				lbl.font_size = 54 if tier == 1 else (58 if tier == 2 else 64)
				lbl.pixel_size = 0.011 if tier == 1 else 0.0125
			lbl.outline_size = 11
			lbl.modulate = Color(1.0, 0.96, 0.84) if era_idx == 0 else Color(1.0, 1.0, 1.0)
			roads_root.add_child(lbl)
			_sign_labels.append(lbl)
			if era_idx == 0:
				_era_blocks_2008.append(lbl)
			else:
				_era_blocks_2026.append(lbl)

	# 按预算挂载夜间路灯点光源（桥东核心道路 + 广场 + 张塝大桥共约 16 盏，守住 Iris Xe 60 FPS）
	var lamp_pts: Array[Vector3] = []
	var stride := maxi(1, int(ceil(float(lamps.size()) / 13.0)))
	for i in range(0, lamps.size(), stride):
		var lp: Array = lamps[i]
		if lp.size() >= 3:
			lamp_pts.append(Vector3(float(lp[0]), float(lp[1]) - 0.35, float(lp[2])))
	# 补充张塝大桥桥面 3 盏暖黄路灯光晕
	lamp_pts.append(Vector3(0.0, 5.2, 5.8))
	lamp_pts.append(Vector3(-16.0, 6.2, -14.5))
	lamp_pts.append(Vector3(-32.0, 5.2, -34.8))

	for i in range(lamp_pts.size()):
		var light := OmniLight3D.new()
		light.name = "TownStreetLamp_%d" % i
		light.position = lamp_pts[i]
		light.light_color = Color(1.0, 0.82, 0.48)
		light.light_energy = 2.6
		light.omni_range = 21.0
		light.omni_attenuation = 1.35
		light.shadow_enabled = false
		light.visible = false
		roads_root.add_child(light)
		_street_omni_lights.append(light)


func _build_valley_and_distant_hills() -> void:
	# 1. 统一无缝谷地草地底盘（y = -0.025，避免与各个区块局部地面冲突）
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "TownValleyFloor"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(1050.0, 1050.0)
	floor_mi.mesh = pmesh
	floor_mi.position = Vector3(0.0, -0.025, -40.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.28, 0.42, 0.24)
	fmat.roughness = 0.96
	floor_mi.material_override = fmat
	roads_root.add_child(floor_mi)

	# 2. 远处大别山外围环绕群山（R = 420–470m，绝不遮挡镇内街道）
	var hill_mat := StandardMaterial3D.new()
	hill_mat.albedo_color = Color(0.24, 0.38, 0.26)
	hill_mat.roughness = 0.95
	var count := 28
	for i in range(count):
		var ang := (float(i) / float(count)) * TAU
		var radius := 430.0 + sin(float(i) * 1.7) * 32.0
		var hill := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 18.0 + fmod(float(i) * 7.0, 16.0)
		cone.bottom_radius = 78.0 + fmod(float(i) * 11.0, 26.0)
		cone.height = 46.0 + fmod(float(i) * 13.0, 28.0)
		cone.radial_segments = 10
		hill.mesh = cone
		hill.material_override = hill_mat
		hill.position = Vector3(cos(ang) * radius, cone.height * 0.42 - 4.0, sin(ang) * radius - 40.0)
		roads_root.add_child(hill)


func _build_roads(roads: Array) -> void:
	for r_def in roads:
		if not (r_def is Dictionary):
			continue
		var rd := r_def as Dictionary
		var w := float(rd.get("width", 9.0))
		var is_bridge := bool(rd.get("is_bridge", false))
		if is_bridge and _has_blender_bridge:
			continue
		var pts := _sample_smooth_road_points(rd)
		if pts.size() < 2:
			continue

		var mat08 := _get_shared_road_material("2008")
		var mat26 := _get_shared_road_material("2026")

		var road_mi := _build_ribbon_mesh(str(rd.get("id", "Road")), pts, w, 0.032 if is_bridge else 0.024)
		_road_mats_2008.append(mat08)
		_road_mats_2026.append(mat26)
		_road_meshes.append(road_mi)
		roads_root.add_child(road_mi)

		# 道路中央虚线（仅 2026 年柏油路显示现代黄标线）
		for i in range(pts.size() - 1):
			if i % 2 == 0:
				var pair: Array[Vector3] = [pts[i], pts[i + 1]]
				var seg_mesh := _build_ribbon_mesh("Line_%d" % i, pair, 0.16, 0.042 if is_bridge else 0.034)
				var lmat := StandardMaterial3D.new()
				lmat.albedo_color = Color(0.92, 0.78, 0.28)
				lmat.roughness = 0.8
				lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
				seg_mesh.material_override = lmat
				roads_root.add_child(seg_mesh)
				_road_lines_2026.append(seg_mesh)

		# 两侧人行路肩或大桥护栏
		var side_offset := w * 0.5 + (0.28 if is_bridge else 0.65)
		var rail_w := 0.42 if is_bridge else 1.25
		var rail_h := 0.92 if is_bridge else 0.06
		var curb_mat := StandardMaterial3D.new()
		curb_mat.albedo_color = Color(0.84, 0.84, 0.82) if is_bridge else Color(0.56, 0.54, 0.50)
		curb_mat.roughness = 0.88

		for side in [-1.0, 1.0]:
			var side_pts: Array[Vector3] = []
			for i in range(pts.size()):
				var tangent := _get_tangent(pts, i)
				var right := Vector3(tangent.z, 0.0, -tangent.x).normalized()
				side_pts.append(pts[i] + right * (side * side_offset))
			var curb_mi := _build_wall_ribbon_mesh("Curb_%s" % str(side), side_pts, rail_w, rail_h, 0.0)
			curb_mi.material_override = curb_mat
			roads_root.add_child(curb_mi)


func _sample_smooth_road_points(rd: Dictionary) -> Array[Vector3]:
	var raw_pts: Array[Vector3] = []
	if rd.has("points"):
		for p in rd.get("points", []):
			if p is Dictionary:
				raw_pts.append(Vector3(float(p.get("x", 0.0)), 0.0, float(p.get("z", 0.0))))
	elif rd.has("from") and rd.has("to"):
		raw_pts.append(Vector3(float(rd["from"].get("x", 0.0)), 0.0, float(rd["from"].get("z", 0.0))))
		raw_pts.append(Vector3(float(rd["to"].get("x", 0.0)), 0.0, float(rd["to"].get("z", 0.0))))
	if raw_pts.size() < 2:
		return raw_pts

	var curve := Curve3D.new()
	curve.bake_interval = 4.0
	for i in range(raw_pts.size()):
		var prev_p := raw_pts[maxi(0, i - 1)]
		var next_p := raw_pts[mini(raw_pts.size() - 1, i + 1)]
		var tangent := (next_p - prev_p) * 0.28
		if i == 0 or i == raw_pts.size() - 1:
			tangent = Vector3.ZERO
		curve.add_point(raw_pts[i], -tangent, tangent)

	var baked := curve.get_baked_points()
	var out: Array[Vector3] = []
	for bp in baked:
		out.append(bp)
	return out


func _get_tangent(pts: Array[Vector3], idx: int) -> Vector3:
	if idx == 0:
		return (pts[1] - pts[0]).normalized()
	elif idx == pts.size() - 1:
		return (pts[idx] - pts[idx - 1]).normalized()
	return (pts[idx + 1] - pts[idx - 1]).normalized()


func _build_ribbon_mesh(mname: String, pts: Array[Vector3], width: float, y_elev: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	for i in range(pts.size() - 1):
		var t0 := _get_tangent(pts, i)
		var t1 := _get_tangent(pts, i + 1)
		var r0 := Vector3(t0.z, 0.0, -t0.x).normalized() * half_w
		var r1 := Vector3(t1.z, 0.0, -t1.x).normalized() * half_w
		var p0_l := pts[i] - r0 + Vector3(0.0, y_elev, 0.0)
		var p0_r := pts[i] + r0 + Vector3(0.0, y_elev, 0.0)
		var p1_l := pts[i + 1] - r1 + Vector3(0.0, y_elev, 0.0)
		var p1_r := pts[i + 1] + r1 + Vector3(0.0, y_elev, 0.0)

		# Godot 正面为顺时针（从 +Y 向下看）：p0_l -> p1_r -> p1_l 与 p0_l -> p0_r -> p1_r
		st.set_normal(Vector3.UP)
		st.add_vertex(p0_l)
		st.add_vertex(p1_r)
		st.add_vertex(p1_l)

		st.set_normal(Vector3.UP)
		st.add_vertex(p0_l)
		st.add_vertex(p0_r)
		st.add_vertex(p1_r)

	var mi := MeshInstance3D.new()
	mi.name = mname
	mi.mesh = st.commit()
	return mi


func _build_wall_ribbon_mesh(mname: String, pts: Array[Vector3], width: float, height: float, y_base: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	for i in range(pts.size() - 1):
		var t0 := _get_tangent(pts, i)
		var t1 := _get_tangent(pts, i + 1)
		var r0 := Vector3(t0.z, 0.0, -t0.x).normalized() * half_w
		var r1 := Vector3(t1.z, 0.0, -t1.x).normalized() * half_w

		var b0_l := pts[i] - r0 + Vector3(0.0, y_base, 0.0)
		var b0_r := pts[i] + r0 + Vector3(0.0, y_base, 0.0)
		var b1_l := pts[i + 1] - r1 + Vector3(0.0, y_base, 0.0)
		var b1_r := pts[i + 1] + r1 + Vector3(0.0, y_base, 0.0)

		var u0_l := b0_l + Vector3(0.0, height, 0.0)
		var u0_r := b0_r + Vector3(0.0, height, 0.0)
		var u1_l := b1_l + Vector3(0.0, height, 0.0)
		var u1_r := b1_r + Vector3(0.0, height, 0.0)

		# 顶面
		st.set_normal(Vector3.UP)
		st.add_vertex(u0_l); st.add_vertex(u1_l); st.add_vertex(u1_r)
		st.add_vertex(u0_l); st.add_vertex(u1_r); st.add_vertex(u0_r)
		# 左侧面
		st.add_vertex(b0_l); st.add_vertex(b1_l); st.add_vertex(u1_l)
		st.add_vertex(b0_l); st.add_vertex(u1_l); st.add_vertex(u0_l)
		# 右侧面
		st.add_vertex(b0_r); st.add_vertex(u1_r); st.add_vertex(b1_r)
		st.add_vertex(b0_r); st.add_vertex(u0_r); st.add_vertex(u1_r)

	var mi := MeshInstance3D.new()
	mi.name = mname
	mi.mesh = st.commit()
	return mi


func _build_qiaodong_plaza(plaza_def: Dictionary) -> void:
	var raw_pts: Array = plaza_def.get("points", [])
	if raw_pts.size() < 3:
		return
	var p0 := Vector3(float(raw_pts[0].get("x", 0.0)), 0.08, float(raw_pts[0].get("z", 0.0)))
	var p1 := Vector3(float(raw_pts[1].get("x", 0.0)), 0.08, float(raw_pts[1].get("z", 0.0)))
	var p2 := Vector3(float(raw_pts[2].get("x", 0.0)), 0.08, float(raw_pts[2].get("z", 0.0)))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "QiaodongTriangularPlaza"
	plaza_mi.mesh = st.commit()
	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.24, 0.50, 0.25)
	grass_mat.roughness = 0.88
	plaza_mi.material_override = grass_mat
	roads_root.add_child(plaza_mi)

	# 广场中心景观树
	var center := (p0 + p1 + p2) / 3.0
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.22; tm.bottom_radius = 0.30; tm.height = 3.2
	trunk.mesh = tm
	trunk.position = center + Vector3(0.0, 1.6, 0.0)
	var tmat := StandardMaterial3D.new(); tmat.albedo_color = Color(0.36, 0.25, 0.16)
	trunk.material_override = tmat
	roads_root.add_child(trunk)

	var crown := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 2.4; cm.height = 3.8
	crown.mesh = cm
	crown.position = center + Vector3(0.0, 3.8, 0.0)
	var cmat := StandardMaterial3D.new(); cmat.albedo_color = Color(0.20, 0.48, 0.22)
	crown.material_override = cmat
	roads_root.add_child(crown)


## 沿桥东多岔路口与 236 省道两侧放置全新模块化沿街建筑地块（共享楼壳 + 双年代换底商招牌，绝不遮挡新路网）
func _build_qiaodong_starter_street_blocks() -> void:
	var shops := [
		{"pos": Vector3(56.4, 0.0, 54.9), "yaw": -49.7, "size": Vector3(11.0, 8.2, 6.0), "roof": Color(0.68, 0.28, 0.24), "s08": "张塝副食百货 · 2008", "c08": Color(0.86, 0.24, 0.20), "s26": "蜜雪冰城 · 张塝镇店", "c26": Color(0.94, 0.22, 0.24)},
		{"pos": Vector3(72.4, 0.0, 73.9), "yaw": -49.7, "size": Vector3(11.0, 8.5, 6.0), "roof": Color(0.28, 0.42, 0.62), "s08": "天天网吧 · 2元/小时", "c08": Color(0.22, 0.48, 0.82), "s26": "百事有购物中心", "c26": Color(0.24, 0.45, 0.78)},
		{"pos": Vector3(39.6, 0.0, 69.1), "yaw": 130.3, "size": Vector3(11.0, 7.8, 6.0), "roof": Color(0.58, 0.34, 0.26), "s08": "老王五金家电维修", "c08": Color(0.75, 0.42, 0.18), "s26": "沙县小吃 · 中国邮政", "c26": Color(0.18, 0.56, 0.34)},
		{"pos": Vector3(55.6, 0.0, 88.1), "yaw": 130.3, "size": Vector3(11.0, 8.2, 6.0), "roof": Color(0.32, 0.48, 0.58), "s08": "春风理发店 · 农资站", "c08": Color(0.72, 0.32, 0.44), "s26": "华阳土菜 · 农业银行", "c26": Color(0.18, 0.52, 0.46)},
	]
	for i in range(shops.size()):
		var sd: Dictionary = shops[i]
		var sz: Vector3 = sd["size"]
		var block := Node3D.new()
		block.name = "QiaodongBlock_%d" % i
		block.position = sd["pos"]
		block.rotation.y = deg_to_rad(float(sd["yaw"]))
		roads_root.add_child(block)

		# 共享楼壳（2008 & 2026 不变的主体与碰撞）
		var sb := StaticBody3D.new()
		sb.collision_layer = 1; sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new(); bs.size = sz
		cs.shape = bs; cs.position = Vector3(0.0, sz.y * 0.5, 0.0)
		sb.add_child(cs)
		block.add_child(sb)

		var wall := MeshInstance3D.new()
		var wm := BoxMesh.new(); wm.size = sz
		wall.mesh = wm; wall.position = Vector3(0.0, sz.y * 0.5, 0.0)
		var wmat := StandardMaterial3D.new()
		wmat.albedo_color = Color(0.84, 0.81, 0.76); wmat.roughness = 0.86
		wall.material_override = wmat
		block.add_child(wall)

		var roof := MeshInstance3D.new()
		var rm := BoxMesh.new(); rm.size = Vector3(sz.x + 0.4, 0.55, sz.z + 0.4)
		roof.mesh = rm; roof.position = Vector3(0.0, sz.y + 0.25, 0.0)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = sd["roof"]; rmat.roughness = 0.78
		roof.material_override = rmat
		block.add_child(roof)

		# 2008 底商招牌（复古喷绘布质感）
		var front08 := _make_storefront_addon(sz, sd["s08"], sd["c08"], false)
		block.add_child(front08)
		_era_blocks_2008.append(front08)

		# 2026 底商招牌（自发光亚克力灯箱）
		var front26 := _make_storefront_addon(sz, sd["s26"], sd["c26"], true)
		block.add_child(front26)
		_era_blocks_2026.append(front26)


func _make_storefront_addon(sz: Vector3, sign_text: String, accent: Color, lit: bool) -> Node3D:
	var root := Node3D.new()
	var z_face := sz.z * 0.5 + 0.08
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(sz.x * 0.90, 1.05, 0.14)
	board.mesh = bm; board.position = Vector3(0.0, 3.65, z_face)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = accent; bmat.roughness = 0.45 if lit else 0.82
	if lit:
		bmat.emission_enabled = true
		bmat.emission = accent
		bmat.emission_energy_multiplier = 0.55
	board.material_override = bmat
	root.add_child(board)

	var lbl := Label3D.new()
	lbl.text = sign_text
	lbl.position = Vector3(0.0, 3.65, z_face + 0.10)
	lbl.font_size = 54
	lbl.pixel_size = 0.011
	lbl.outline_size = 10
	lbl.modulate = Color(1.0, 0.98, 0.90)
	root.add_child(lbl)

	var awning := MeshInstance3D.new()
	var am := BoxMesh.new(); am.size = Vector3(sz.x * 0.88, 0.16, 1.35)
	awning.mesh = am; awning.position = Vector3(0.0, 2.95, z_face + 0.65)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = accent.darkened(0.25); amat.roughness = 0.78
	awning.material_override = amat
	root.add_child(awning)
	return root


func _build_river_strip(river_def: Dictionary) -> void:
	if river_def.is_empty():
		return
	var p1 := Vector3(float(river_def.get("from", {}).get("x", 0.0)), 0.0, float(river_def.get("from", {}).get("z", 0.0)))
	var p2 := Vector3(float(river_def.get("to", {}).get("x", 0.0)), 0.0, float(river_def.get("to", {}).get("z", 0.0)))
	var diff := p2 - p1
	var length := diff.length()
	if length < 1.0:
		return
	var water := MeshInstance3D.new()
	water.name = "QishuiRiverPreview"
	var wbox := BoxMesh.new()
	wbox.size = Vector3(float(river_def.get("width", 52.0)), 0.02, length)
	water.mesh = wbox
	water.position = (p1 + p2) * 0.5 + Vector3(0.0, -0.015, 0.0)
	water.rotation.y = atan2(diff.x, diff.z)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.18, 0.54, 0.58, 0.94)
	wmat.roughness = 0.16
	water.material_override = wmat
	roads_root.add_child(water)

	# 河道内浅滩沙洲（对齐卫星图与概念图中的黄沙洲）
	var sand_mat := StandardMaterial3D.new()
	sand_mat.albedo_color = Color(0.76, 0.68, 0.48)
	sand_mat.roughness = 0.95
	for sb_pos in [Vector3(12.0, -0.002, -55.0), Vector3(-48.0, -0.002, 46.0)]:
		var sb := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 9.0; sm.bottom_radius = 12.0; sm.height = 0.08
		sb.mesh = sm
		sb.scale = Vector3(0.8, 1.0, 2.8)
		sb.rotation.y = water.rotation.y
		sb.position = sb_pos
		sb.material_override = sand_mat
		roads_root.add_child(sb)


func _build_reserved_gates(gates: Array) -> void:
	for g_def in gates:
		if not (g_def is Dictionary):
			continue
		var gd := g_def as Dictionary
		var pos_d: Dictionary = gd.get("position", {})
		var gate_root := Node3D.new()
		gate_root.name = str(gd.get("id", "Gate"))
		gate_root.position = Vector3(float(pos_d.get("x", 0.0)), float(pos_d.get("y", 0.0)), float(pos_d.get("z", 0.0)))
		gate_root.rotation.y = deg_to_rad(float(gd.get("rotation_y", 0.0)))

		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = Vector3(8.4, 1.8, 0.8)
		cs.shape = box_shape
		cs.position = Vector3(0.0, 0.9, 0.0)
		sb.add_child(cs)
		gate_root.add_child(sb)

		# 使用真实落地式工地路障（prop_road_barrier.glb，三联并排，脚撑贴地 y=0.0，告别悬空橙条！）
		var barrier_packed := load("res://assets/models/props_opt/prop_road_barrier.glb") as PackedScene if ResourceLoader.exists("res://assets/models/props_opt/prop_road_barrier.glb") else null
		if barrier_packed != null:
			for bx in [-2.5, 0.0, 2.5]:
				var b_inst := barrier_packed.instantiate() as Node3D
				if b_inst != null:
					b_inst.position = Vector3(bx, 0.0, 0.0)
					gate_root.add_child(b_inst)
		else:
			var bar := MeshInstance3D.new()
			var bmesh := BoxMesh.new()
			bmesh.size = Vector3(7.6, 1.0, 0.28)
			bar.mesh = bmesh
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = Color(0.84, 0.56, 0.14)
			bmat.roughness = 0.72
			bar.material_override = bmat
			bar.position = Vector3(0.0, 0.50, 0.0)
			gate_root.add_child(bar)

		var lbl := Label3D.new()
		lbl.text = str(gd.get("label", "前方建设中"))
		lbl.position = Vector3(0.0, 1.85, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 40
		lbl.pixel_size = 0.011
		lbl.outline_size = 10
		lbl.modulate = Color(1.0, 0.90, 0.52, 1.0)
		gate_root.add_child(lbl)
		roads_root.add_child(gate_root)


func _apply_initial_player_placement() -> void:
	if player == null:
		return
	if not SceneManager.pending_fast_travel_id.is_empty():
		var lid := SceneManager.pending_fast_travel_id
		SceneManager.pending_fast_travel_id = ""
		var lm := SceneManager.get_fast_travel_target(lid)
		if not lm.is_empty():
			var pd: Dictionary = lm.get("position", {})
			player.global_position = Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.02)), float(pd.get("z", 90.0)))
			player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))
			return

	var spawn := SceneManager.consume_pending_spawn("zhangbang_town")
	if not spawn.is_empty():
		player.global_position = Vector3(float(spawn.get("x", 0.0)), float(spawn.get("y", 0.02)), float(spawn.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(spawn.get("rotation_y", 0.0)))
		return

	if not GameState.town_player_pos.is_empty():
		var tp := GameState.town_player_pos
		player.global_position = Vector3(float(tp.get("x", 0.0)), maxf(0.02, float(tp.get("y", 0.02))), float(tp.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(tp.get("rotation_y", 0.0)))
		return

	# 默认出生在田六村村口
	var tianliu_lm := SceneManager.get_fast_travel_target("tianliu_village")
	if not tianliu_lm.is_empty():
		var pd: Dictionary = tianliu_lm.get("position", {})
		player.global_position = Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.02)), float(pd.get("z", 90.0)))
		player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))


func _process(delta: float) -> void:
	_cull_timer += delta
	if _cull_timer >= 0.25:
		_cull_timer = 0.0
		_update_district_and_culling(false)

	_pos_save_timer += delta
	if _pos_save_timer >= 2.0 and player != null:
		_pos_save_timer = 0.0
		GameState.set_town_player_pos(player.global_position, player.rotation.y)

	if _rain_particles != null and _rain_particles.emitting and player != null:
		_rain_particles.global_position = player.global_position + Vector3(0.0, 14.0, 0.0)

	# 定期刷新 3D 沿路 GPS 光带（低频 0.6s 几乎零开销）
	if _has_gps_route and player != null:
		_gps_refresh_timer += delta
		if _gps_refresh_timer >= 0.6:
			_gps_refresh_timer = 0.0
			_rebuild_gps_route_mesh()

	# 高空鸟瞰全景相机平移与更新
	if is_aerial_mode:
		_update_aerial_camera(delta)


func _setup_dynamic_sky_and_rain() -> void:
	if world_env != null:
		_dynamic_env = (_env_2008.duplicate() as Environment) if _env_2008 != null else Environment.new()
		_dynamic_env.background_mode = Environment.BG_SKY
		_dynamic_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_dynamic_env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_dynamic_env.fog_enabled = true
		_dynamic_env.fog_sky_affect = 0.32

		_sky_mat = ShaderMaterial.new()
		_sky_mat.shader = DynamicSkyShader
		var sky := Sky.new()
		sky.sky_material = _sky_mat
		_dynamic_env.sky = sky
		world_env.environment = _dynamic_env

	# 轻量雨幕粒子（仅阴雨天气启用，跟随玩家周边 24m）
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "TownRainParticles"
	_rain_particles.amount = 240
	_rain_particles.lifetime = 0.95
	_rain_particles.emitting = false
	_rain_particles.visibility_aabb = AABB(Vector3(-24, -18, -24), Vector3(48, 22, 48))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(18.0, 0.5, 18.0)
	pmat.direction = Vector3(0.08, -1.0, 0.04)
	pmat.spread = 3.0
	pmat.initial_velocity_min = 18.0
	pmat.initial_velocity_max = 24.0
	pmat.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_particles.process_material = pmat

	var drop_mesh := BoxMesh.new()
	drop_mesh.size = Vector3(0.022, 0.65, 0.022)
	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.76, 0.84, 0.94, 0.42)
	drop_mesh.material = drop_mat
	_rain_particles.draw_pass_1 = drop_mesh
	add_child(_rain_particles)


func _on_time_weather_changed(hour: float, _weather: String, _night_lights: bool) -> void:
	_apply_time_and_weather()
	if AudioBus != null and AudioBus.has_method("ensure_bgm_for_context"):
		var pol := find_child("TownPoliceSystem", true, false)
		var in_pursuit := pol != null and int(pol.get("stars")) > 0
		var era := EraController.current_era if EraController != null else "2008"
		AudioBus.call("ensure_bgm_for_context", era, hour, in_pursuit)


func _apply_time_and_weather() -> void:
	if TimeWeatherManager == null:
		return
	var era := EraController.current_era if EraController != null else "2008"
	var p: Dictionary = TimeWeatherManager.get_lighting_profile(era)

	if _sky_mat != null:
		_sky_mat.set_shader_parameter("sky_top_color", p["sky_top"])
		_sky_mat.set_shader_parameter("sky_horizon_color", p["sky_horizon"])
		_sky_mat.set_shader_parameter("ground_bottom_color", p["ground_bottom"])
		_sky_mat.set_shader_parameter("ground_horizon_color", p["ground_horizon"])
		_sky_mat.set_shader_parameter("sun_direction", p["sun_dir"])
		_sky_mat.set_shader_parameter("sun_visibility", float(p["sun_vis"]))
		_sky_mat.set_shader_parameter("moon_direction", p["moon_dir"])
		_sky_mat.set_shader_parameter("moon_visibility", float(p["moon_vis"]))
		_sky_mat.set_shader_parameter("star_visibility", float(p["star_vis"]))
		_sky_mat.set_shader_parameter("cloud_coverage", float(p["cloud_coverage"]))
		_sky_mat.set_shader_parameter("cloud_color", p["cloud_color"])

	if _dynamic_env != null:
		_dynamic_env.ambient_light_color = p["ambient_color"]
		_dynamic_env.ambient_light_energy = float(p["ambient_energy"])
		_dynamic_env.fog_light_color = p["fog_color"]
		_dynamic_env.fog_density = float(p["fog_density"])
		if world_env != null:
			world_env.environment = _dynamic_env

	var active_sun: DirectionalLight3D = sun_2008 if era == "2008" else sun_2026
	if active_sun != null:
		var light_dir: Vector3 = p["active_light_dir"]
		active_sun.light_color = p["dir_color"]
		active_sun.light_energy = float(p["dir_energy"])
		if active_sun.is_inside_tree():
			var target_pos := -light_dir * 40.0
			var up_vec := Vector3.UP if absf(light_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
			active_sun.look_at_from_position(light_dir * 40.0, target_pos, up_vec)
	PlatformProfile.apply_to_scene_lights(self, GameState.quality_preset if GameState != null else PlatformProfile.default_quality_preset())

	if _rain_particles != null:
		_rain_particles.emitting = bool(p["rain_active"])

	# 19:00 之后街道路灯与市场 1F/2F/3F 广告牌统一亮灯！
	var night_on := bool(p["night_lights_on"])
	for lnode in _street_omni_lights:
		if is_instance_valid(lnode):
			lnode.visible = night_on

	for bmi in _lamp_bulb_meshes:
		if is_instance_valid(bmi) and bmi.mesh != null:
			for si in range(bmi.mesh.get_surface_count()):
				var mat := bmi.get_surface_override_material(si) as StandardMaterial3D
				if mat == null:
					var base_m := bmi.get_active_material(si)
					mat = (base_m.duplicate() as StandardMaterial3D) if base_m is StandardMaterial3D else StandardMaterial3D.new()
					bmi.set_surface_override_material(si, mat)
				mat.albedo_color = Color(1.0, 0.93, 0.72) if night_on else Color(0.72, 0.72, 0.70)
				mat.emission_enabled = night_on
				mat.emission = Color(1.0, 0.84, 0.46)
				mat.emission_energy_multiplier = 4.5 if night_on else 0.0

	var bb_energy := 1.45 if era == "2026" else 0.95
	for smi in _billboard_meshes:
		if is_instance_valid(smi) and smi.mesh != null:
			for si in range(smi.mesh.get_surface_count()):
				var mat := smi.get_surface_override_material(si) as StandardMaterial3D
				if mat == null:
					var base_m := smi.get_active_material(si)
					mat = (base_m.duplicate() as StandardMaterial3D) if base_m is StandardMaterial3D else StandardMaterial3D.new()
					smi.set_surface_override_material(si, mat)
				mat.emission_enabled = night_on
				mat.emission = mat.albedo_color
				mat.emission_energy_multiplier = bb_energy if night_on else 0.0

	for lbl in _sign_labels:
		if is_instance_valid(lbl):
			lbl.shaded = not night_on

	if _dressing_manager != null and _dressing_manager.has_method("update_water_lighting"):
		var dl := clampf(((p["sun_dir"] as Vector3).y + 0.08) / 0.38, 0.0, 1.0)
		_dressing_manager.call("update_water_lighting", p["sky_horizon"], dl)
	if _scenery_overhaul != null and _scenery_overhaul.has_method("update_night_state"):
		_scenery_overhaul.call("update_night_state", night_on)


func _update_district_and_culling(force: bool) -> void:
	if player == null or _chunk_order.is_empty():
		return
	var ppos := player.global_position
	var best_chunk: TownChunk = null
	var best_dist := INF
	for chunk in _chunk_order:
		var center := chunk.get_bounds_center_world()
		var dist := Vector2(ppos.x - center.x, ppos.z - center.z).length()
		chunk.set_detail_active(dist <= detail_cull_radius)
		if dist < best_dist:
			best_dist = dist
			best_chunk = chunk

	if best_chunk != null and (force or best_chunk.chunk_id != current_district_id):
		var prev_district := current_district_id
		current_district_id = best_chunk.chunk_id
		if hud != null and hud.has_method("set_location_and_era"):
			hud.call("set_location_and_era", current_district_id, EraController.current_era)
		if not GameState.is_landmark_unlocked(current_district_id):
			GameState.unlock_landmark(current_district_id)
			if hud != null and hud.has_method("show_toast"):
				hud.call("show_toast", "✦ 已解锁地标：%s（按 M 可快速传送）" % best_chunk.district_name, 2.8)
		# 若集齐 10 件老物件后走回田六村，兼容触发原版归乡结局
		if current_district_id == "tianliu_village" and prev_district != "tianliu_village":
			if GameState.triggered_objects.size() >= GameState.ALL_OBJECTS.size() and not GameState.ending_triggered:
				GameState.ending_triggered = true
				GameState.save_game()
				GameState.ending_condition_met.emit()

	# 按距离对派生路人做模拟休眠与显隐裁剪（守住 Iris Xe / 手机端 60 FPS）
	for res in _residents:
		if is_instance_valid(res):
			var rdist := Vector2(ppos.x - res.global_position.x, ppos.z - res.global_position.z).length()
			res.set_sim_active(rdist <= 85.0, rdist <= 135.0)


func toggle_era(era: String) -> void:
	if sun_2008 != null:
		sun_2008.visible = (era == "2008")
	if sun_2026 != null:
		sun_2026.visible = (era == "2026")
	if world_env != null:
		if _dynamic_env != null:
			world_env.environment = _dynamic_env
		else:
			world_env.environment = _env_2008 if era == "2008" else _env_2026
	for i in range(_road_meshes.size()):
		_road_meshes[i].material_override = _road_mats_2008[i] if era == "2008" else _road_mats_2026[i]
	_apply_time_and_weather()
	for lm in _road_lines_2026:
		lm.visible = (era == "2026")
	for b08 in _era_blocks_2008:
		b08.visible = (era == "2008")
	for b26 in _era_blocks_2026:
		b26.visible = (era == "2026")
	for chunk in _chunk_order:
		chunk.toggle_era(era)
	if _dressing_manager != null and _dressing_manager.has_method("apply_era"):
		_dressing_manager.call("apply_era", era)
	if _scenery_overhaul != null and _scenery_overhaul.has_method("apply_era"):
		_scenery_overhaul.call("apply_era", era)
	# 同步刷新夜市摊位双年代外观与招牌（确保测试脚本直接调用 toggle_era 时也即时切换）
	for st in get_tree().get_nodes_in_group("nightmarket_stalls"):
		if st.has_method("_apply_era"):
			st.call("_apply_era", era)
	if hud != null and hud.has_method("set_location_and_era"):
		hud.call("set_location_and_era", current_district_id, era)


func teleport_to_landmark(landmark_id: String) -> bool:
	if _is_fast_traveling or EraController.is_transitioning or NarrationSystem.is_playing:
		return false
	if DialogueManager != null and DialogueManager.is_active:
		return false
	var target := SceneManager.get_fast_travel_target(landmark_id)
	if target.is_empty():
		return false
	var allowed := GameState.is_landmark_unlocked(landmark_id) or bool(target.get("direct_teleport", false))
	if not allowed:
		return false
	if is_aerial_mode:
		exit_aerial_overview()

	# 若正在驾驶载具，先安全下车再传送
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v.get("is_occupied") == true and v.has_method("dismount_driver"):
			v.call("dismount_driver")

	_teleport_async(target)
	return true


func _spawn_town_vehicles() -> void:
	var specs := [
		{
			"id": "car_driving_school",
			"name": "东升教练车",
			"type": "car",
			"model": "res://assets/models/vehicles/veh_driving_school_car_2026.glb",
			"pos": Vector3(-50.5, 0.10, -340.0),
			"rot_y": 170.0,
			"yaw_offset": 180.0,
			"max_speed": 19.0,
			"turn_speed": 62.0,
			"box": Vector3(1.75, 1.42, 4.30),
			"cam_dist": 6.2,
			"cam_h": 2.4,
			"seat_offset": Vector3(0.0, 0.45, 0.10),
		},
		{
			"id": "moto_village",
			"name": "125 跨骑摩托",
			"type": "moto",
			"model": "res://assets/models/vehicles/veh_motorcycle_2008.glb",
			"pos": Vector3(-43.5, 0.10, -360.5),
			"rot_y": 180.0,
			"yaw_offset": 90.0,
			"max_speed": 15.5,
			"turn_speed": 78.0,
			"box": Vector3(0.84, 1.25, 2.05),
			"cam_dist": 4.2,
			"cam_h": 1.9,
			"seat_offset": Vector3(0.0, 0.84, 0.28),
		},
		{
			"id": "bike_qiaodong",
			"name": "二八大杠自行车",
			"type": "bike",
			"model": "res://assets/models/vehicles/veh_bicycle_2008.glb",
			"pos": Vector3(20.5, 0.05, 48.0),
			"rot_y": -145.0,
			"yaw_offset": 90.0,
			"max_speed": 9.5,
			"turn_speed": 84.0,
			"box": Vector3(0.55, 1.05, 1.75),
			"cam_dist": 3.6,
			"cam_h": 1.7,
			"seat_offset": Vector3(0.0, 0.84, 0.20),
		},
	]
	for sp in specs:
		var veh := TownVehicleScript.new()
		veh.name = "Vehicle_" + str(sp["id"])
		veh.vehicle_id = str(sp["id"])
		veh.vehicle_name = str(sp["name"])
		veh.vehicle_type = str(sp["type"])
		veh.model_path = str(sp["model"])
		veh.model_yaw_offset_deg = float(sp["yaw_offset"])
		veh.max_forward_speed = float(sp["max_speed"])
		veh.turn_speed_deg = float(sp["turn_speed"])
		veh.collider_size = sp["box"]
		veh.cam_distance_3p = float(sp["cam_dist"])
		veh.cam_height_3p = float(sp["cam_h"])
		veh.seat_offset = sp["seat_offset"]
		veh.position = sp["pos"]
		veh.rotation.y = deg_to_rad(float(sp["rot_y"]))
		roads_root.add_child(veh)


func _spawn_town_residents() -> void:
	var specs := [
		# 田六村（沿拓宽后的东西两侧村街与宗祠前广场漫步）
		{"id": "tl_01", "name": "田六村老乡", "types": ["uncle"], "seed": 101, "speed": 1.28, "loop": false, "pts": [Vector3(-42.0, 0.02, -386.0), Vector3(-42.0, 0.02, -352.0)]},
		{"id": "tl_02", "name": "田六村大婶", "types": ["aunt"], "seed": 102, "speed": 1.22, "loop": false, "pts": [Vector3(-54.0, 0.02, -386.0), Vector3(-54.0, 0.02, -352.0)]},
		{"id": "tl_03", "name": "赶集村民", "types": ["uncle"], "seed": 103, "speed": 1.36, "loop": false, "pts": [Vector3(-51.5, 0.02, -338.0), Vector3(-56.5, 0.02, -306.0)]},
		{"id": "tl_04", "name": "下地大妈", "types": ["aunt"], "seed": 104, "speed": 1.18, "loop": true, "pts": [Vector3(-56.0, 0.02, -385.0), Vector3(-48.0, 0.02, -388.0), Vector3(-40.5, 0.02, -385.0)]},
		{"id": "tl_05", "name": "返乡青年", "types": ["youth_male"], "seed": 105, "speed": 1.44, "loop": false, "pts": [Vector3(-64.0, 0.02, -408.0), Vector3(-72.0, 0.02, -445.0)]},
		# 桥东市场（镇民 + 周边赶集村民混合）
		{"id": "qd_01", "name": "逛街姑娘", "types": ["youth_female"], "seed": 201, "speed": 1.35, "loop": true, "pts": [Vector3(18.0, 0.02, 42.0), Vector3(29.0, 0.02, 47.0), Vector3(36.0, 0.02, 37.0)]},
		{"id": "qd_02", "name": "张塝小伙", "types": ["youth_male"], "seed": 202, "speed": 1.46, "loop": false, "pts": [Vector3(24.5, 0.02, 16.0), Vector3(20.5, 0.02, 24.5), Vector3(17.5, 0.02, 32.0)]},
		{"id": "qd_03", "name": "买布大妈", "types": ["aunt"], "seed": 203, "speed": 1.24, "loop": false, "pts": [Vector3(49.5, 0.02, 50.5), Vector3(56.8, 0.02, 58.0), Vector3(64.5, 0.02, 66.0)]},
		{"id": "qd_04", "name": "买奶茶姑娘", "types": ["youth_female"], "seed": 204, "speed": 1.32, "loop": false, "pts": [Vector3(46.8, 0.02, 20.6), Vector3(55.8, 0.02, 13.6), Vector3(63.5, 0.02, 7.2)]},
		{"id": "qd_05", "name": "桥东老街坊", "types": ["uncle"], "seed": 205, "speed": 1.26, "loop": false, "pts": [Vector3(56.0, 0.02, 33.5), Vector3(82.0, 0.02, 32.0), Vector3(114.0, 0.02, 29.0)]},
		{"id": "qd_06", "name": "散步镇民", "types": ["youth_male"], "seed": 206, "speed": 1.42, "loop": false, "pts": [Vector3(58.0, 0.02, 45.8), Vector3(86.0, 0.02, 44.0), Vector3(116.0, 0.02, 40.5)]},
		{"id": "qd_07", "name": "菜场大婶", "types": ["aunt"], "seed": 207, "speed": 1.20, "loop": false, "pts": [Vector3(34.5, 0.02, 65.0), Vector3(48.0, 0.02, 81.0), Vector3(64.0, 0.02, 99.0)]},
		{"id": "qd_08", "name": "遛弯大叔", "types": ["uncle"], "seed": 208, "speed": 1.25, "loop": false, "pts": [Vector3(14.5, 0.02, 34.0), Vector3(6.5, 0.02, 44.0), Vector3(-6.0, 0.02, 58.0)]},
		# 中心小学沿线
		{"id": "xx_01", "name": "接娃家长", "types": ["aunt"], "seed": 301, "speed": 1.24, "loop": false, "pts": [Vector3(116.0, 0.02, 149.0), Vector3(124.0, 0.02, 157.0)]},
		{"id": "xx_02", "name": "年轻家长", "types": ["youth_female"], "seed": 302, "speed": 1.34, "loop": false, "pts": [Vector3(128.0, 0.02, 146.0), Vector3(138.0, 0.02, 155.0)]},
		{"id": "xx_03", "name": "路过小伙", "types": ["youth_male"], "seed": 303, "speed": 1.45, "loop": false, "pts": [Vector3(88.0, 0.02, 118.0), Vector3(106.0, 0.02, 138.0)]},
	]

	var container := Node3D.new()
	container.name = "TownResidents"
	roads_root.add_child(container)

	for sp in specs:
		var res := TownResidentScript.new()
		var pts: Array[Vector3] = []
		for p in sp["pts"]:
			pts.append(p as Vector3)
		var recipe := NpcVariantFactory.build_random_recipe(int(sp["seed"]), sp["types"], false)
		res.setup_resident(str(sp["id"]), str(sp["name"]), recipe, pts, bool(sp["loop"]), float(sp["speed"]))
		container.add_child(res)
		_residents.append(res)


func get_available_vehicles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		var vtype := str(v.get("vehicle_type"))
		var icon := "🚗"
		var desc := "稳重四轮 · 适合长途兜风"
		if vtype == "moto":
			icon = "🏍"
			desc = "灵巧提速 · 穿越稻田乡道"
		elif vtype == "bike":
			icon = "🚲"
			desc = "2008 怀旧 · 慢逛桥东老街"
		out.append({
			"id": str(v.get("vehicle_id")),
			"name": str(v.get("vehicle_name")),
			"type": vtype,
			"icon": icon,
			"desc": desc,
		})
	return out


func summon_vehicle_by_id(vehicle_id: String) -> bool:
	if player == null:
		return false
	var target_veh: Node3D = null
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		if v.get("is_occupied") == true and v.has_method("dismount_driver"):
			v.call("dismount_driver")
		if str(v.get("vehicle_id")) == vehicle_id:
			target_veh = v as Node3D
	if target_veh == null:
		return false
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	var right_dir := player.global_transform.basis.x
	right_dir.y = 0.0
	var dest := player.global_position + right_dir.normalized() * 3.0 + fwd.normalized() * 1.8
	dest = snap_to_ground(dest, maxf(0.05, player.global_position.y + 0.05))
	target_veh.global_position = dest
	target_veh.rotation.y = player.rotation.y
	if hud != null and hud.has_method("show_toast"):
		var action_tip := "点右侧「交互」上车" if OS.has_feature("android") else "按 E 上车驾驶"
		hud.call("show_toast", "已将「%s」召唤到身旁，%s" % [str(target_veh.get("vehicle_name")), action_tip], 2.6)
	return true


func summon_nearest_vehicle() -> void:
	if player == null:
		return
	var best_id := ""
	var best_dist := INF
	for v in get_tree().get_nodes_in_group("town_vehicles"):
		var vn := v as Node3D
		if vn == null:
			continue
		var d := vn.global_position.distance_to(player.global_position)
		if d < best_dist:
			best_dist = d
			best_id = str(v.get("vehicle_id"))
	if not best_id.is_empty():
		summon_vehicle_by_id(best_id)


func set_waypoint_beacon(world_pos: Vector3) -> void:
	clear_waypoint_beacon()
	_gps_target_pos = world_pos
	_has_gps_route = true
	_gps_refresh_timer = 0.0

	_waypoint_beacon = MeshInstance3D.new()
	_waypoint_beacon.name = "WaypointSkyBeacon"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.85
	cyl.height = 65.0
	_waypoint_beacon.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.18, 0.90, 1.0, 0.32)
	mat.emission_enabled = true
	mat.emission = Color(0.22, 0.92, 1.0)
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_waypoint_beacon.material_override = mat
	_waypoint_beacon.position = Vector3(world_pos.x, 32.5, world_pos.z)
	roads_root.add_child(_waypoint_beacon)

	_rebuild_gps_route_mesh()


func clear_waypoint_beacon() -> void:
	_has_gps_route = false
	if _waypoint_beacon != null and is_instance_valid(_waypoint_beacon):
		_waypoint_beacon.queue_free()
	_waypoint_beacon = null
	if _gps_route_mesh != null and is_instance_valid(_gps_route_mesh):
		_gps_route_mesh.queue_free()
	_gps_route_mesh = null


func get_route_distance_to(world_pos: Vector3) -> float:
	if _road_nav == null or player == null:
		return Vector2(world_pos.x - (player.global_position.x if player != null else 0.0), world_pos.z - (player.global_position.z if player != null else 0.0)).length()
	var route := _road_nav.compute_route(player.global_position, world_pos)
	return TownRoadNavigatorScript.compute_route_length(route)


func _rebuild_gps_route_mesh() -> void:
	if not _has_gps_route or _road_nav == null or player == null:
		return
	var route := _road_nav.compute_route(player.global_position, _gps_target_pos)
	if route.size() < 2:
		return

	if _gps_route_mesh == null or not is_instance_valid(_gps_route_mesh):
		_gps_route_mesh = MeshInstance3D.new()
		_gps_route_mesh.name = "RoadGpsRouteRibbon"
		var rmat := ShaderMaterial.new()
		rmat.shader = GpsRouteShader
		_gps_route_mesh.material_override = rmat
		_gps_route_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		roads_root.add_child(_gps_route_mesh)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 0.92
	var acc_len := 0.0
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var seg := b - a
		var seg_l := Vector2(seg.x, seg.z).length()
		if seg_l < 0.05:
			continue
		var dir := Vector3(seg.x, 0.0, seg.z).normalized()
		var right := Vector3(dir.z, 0.0, -dir.x) * half_w
		var ay := a.y + 0.14
		var by := b.y + 0.14
		var p0_l := Vector3(a.x, ay, a.z) - right
		var p0_r := Vector3(a.x, ay, a.z) + right
		var p1_l := Vector3(b.x, by, b.z) - right
		var p1_r := Vector3(b.x, by, b.z) + right
		var v0 := acc_len
		var v1 := acc_len + seg_l
		acc_len = v1

		st.set_uv(Vector2(0.0, v0)); st.add_vertex(p0_l)
		st.set_uv(Vector2(1.0, v1)); st.add_vertex(p1_r)
		st.set_uv(Vector2(0.0, v1)); st.add_vertex(p1_l)

		st.set_uv(Vector2(0.0, v0)); st.add_vertex(p0_l)
		st.set_uv(Vector2(1.0, v0)); st.add_vertex(p0_r)
		st.set_uv(Vector2(1.0, v1)); st.add_vertex(p1_r)

	_gps_route_mesh.mesh = st.commit()


func _teleport_async(target: Dictionary) -> void:
	_is_fast_traveling = true
	if player != null:
		player.set("input_locked", true)

	if transition_overlay != null:
		var tw := transition_overlay.create_tween()
		tw.tween_property(transition_overlay, "color:a", 1.0, 0.25)
		await tw.finished

	var pd: Dictionary = target.get("position", {})
	if player != null:
		# 传送前先脱离载具与飞行，避免旧载具拉回或高空悬停偏差
		if player.get("is_flying") == true and player.has_method("set_flight_mode"):
			player.call("set_flight_mode", false)
		for v in get_tree().get_nodes_in_group("town_vehicles"):
			if v != null and v.get("is_occupied") == true and v.has_method("dismount_driver"):
				v.call("dismount_driver")
		var raw_pos := Vector3(float(pd.get("x", 0.0)), float(pd.get("y", 0.08)), float(pd.get("z", 0.0)))
		player.global_position = snap_to_ground(raw_pos, maxf(0.08, raw_pos.y))
		player.rotation.y = deg_to_rad(float(pd.get("rotation_y", 0.0)))
		GameState.set_town_player_pos(player.global_position, player.rotation.y)
		GameState.save_game()

	_update_district_and_culling(true)
	await get_tree().physics_frame

	if transition_overlay != null:
		var tw2 := transition_overlay.create_tween()
		tw2.tween_property(transition_overlay, "color:a", 0.0, 0.35)
		await tw2.finished

	if player != null:
		player.set("input_locked", false)
	_is_fast_traveling = false
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "已抵达：%s" % str(target.get("name", "")), 2.0)


func resolve_landmark_world_pos(landmark_id: String, local_pos: Vector3) -> Vector3:
	if _chunks.has(landmark_id):
		return (_chunks[landmark_id] as TownChunk).to_global(local_pos)
	return local_pos


func get_chunk(chunk_id: String) -> TownChunk:
	return _chunks.get(chunk_id, null) as TownChunk


func _input(event: InputEvent) -> void:
	if not is_aerial_mode:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_aerial_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_aerial_dist = clampf(_aerial_dist - 12.0, 22.0, 210.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_aerial_dist = clampf(_aerial_dist + 12.0, 22.0, 210.0)
	elif event is InputEventMouseMotion and _aerial_dragging:
		var mm := event as InputEventMouseMotion
		_aerial_yaw -= mm.relative.x * 0.0055
		_aerial_pitch = clampf(_aerial_pitch - mm.relative.y * 0.0045, deg_to_rad(-82.0), deg_to_rad(-14.0))
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_aerial_yaw -= sd.relative.x * 0.0065
		_aerial_pitch = clampf(_aerial_pitch - sd.relative.y * 0.0052, deg_to_rad(-82.0), deg_to_rad(-14.0))


func _unhandled_input(event: InputEvent) -> void:
	if is_aerial_mode:
		if event is InputEventKey and event.pressed and not event.echo:
			var ak := event as InputEventKey
			if ak.physical_keycode == KEY_N or ak.physical_keycode == KEY_ESCAPE:
				exit_aerial_overview()
				get_viewport().set_input_as_handled()
			elif ak.physical_keycode == KEY_P or ak.physical_keycode == KEY_SPACE:
				capture_aerial_photo()
				get_viewport().set_input_as_handled()
		return
	if DialogueManager != null and DialogueManager.is_active:
		return
	if hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open")):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_N or event.keycode == KEY_N:
			enter_aerial_overview()
			get_viewport().set_input_as_handled()
			return
	var trigger_era := false
	if event.is_action_pressed("debug_switch_era"):
		trigger_era = true
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T or event.physical_keycode == KEY_T:
			trigger_era = true
	if trigger_era:
		var target_era := "2026" if EraController.current_era == "2008" else "2008"
		EraController.travel_to(target_era)


func enter_aerial_overview() -> void:
	if is_aerial_mode or EraController.is_transitioning:
		return
	is_aerial_mode = true
	_aerial_dragging = false
	if _aerial_cam == null:
		_aerial_cam = Camera3D.new()
		_aerial_cam.name = "AerialOverviewCamera"
		_aerial_cam.fov = 60.0
		_aerial_cam.far = 1100.0
		add_child(_aerial_cam)

	# 默认从高空俯瞰全镇黄金中轴（桥东五岔路口 ↔ 张塝大桥 ↔ 碧绿蕲水 ↔ 田六村稻田）
	if player != null:
		player.set("input_locked", true)
	_aerial_focus = Vector3(12.0, 0.0, -8.0)
	_aerial_dist = 152.0
	_aerial_yaw = deg_to_rad(32.0)
	_aerial_pitch = deg_to_rad(-36.0)
	_update_aerial_camera(0.0)
	_aerial_cam.make_current()

	if not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if hud != null and hud.has_method("set_aerial_mode_ui"):
		hud.call("set_aerial_mode_ui", true)


func exit_aerial_overview() -> void:
	if not is_aerial_mode:
		return
	is_aerial_mode = false
	_aerial_dragging = false
	if _aerial_cam != null:
		_aerial_cam.current = false
	if player != null:
		var p_cam := player.get_node_or_null("Head/CameraSpringArm/Camera3D") as Camera3D
		if p_cam != null:
			p_cam.make_current()
		player.set("input_locked", false)
	if hud != null and hud.has_method("set_aerial_mode_ui"):
		hud.call("set_aerial_mode_ui", false)
	if not OS.has_feature("android") and not get_tree().paused:
		var any_open := hud != null and hud.has_method("is_any_overlay_open") and bool(hud.call("is_any_overlay_open"))
		if not any_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func zoom_aerial(delta_dist: float) -> void:
	_aerial_dist = clampf(_aerial_dist + delta_dist, 22.0, 210.0)


func capture_aerial_photo() -> void:
	if not is_aerial_mode or _aerial_taking_photo:
		return
	_aerial_taking_photo = true
	var hide_list: Array = []
	if hud != null:
		hide_list.append(hud)
	var mc := get_node_or_null("MobileControls")
	if mc != null:
		hide_list.append(mc)
	var res := await PhotoSaver.capture_and_save(get_tree(), EraController.current_era, hide_list, "way_back_home_aerial")
	if hud != null:
		if hud.has_method("play_photo_flash"):
			hud.call("play_photo_flash")
		if hud.has_method("show_toast"):
			if bool(res.get("ok", false)):
				hud.call("show_toast", "📸 鸟瞰航拍已保存至 %s/%s" % [str(res.get("label", "相册")), str(res.get("filename", ""))], 3.2)
			else:
				hud.call("show_toast", "航拍保存失败，请检查存储权限", 2.6)
	AudioBus.play_sfx("shutter", -4.0, 1.0)
	_aerial_taking_photo = false


func _update_aerial_camera(delta: float) -> void:
	if _aerial_cam == null:
		return
	if delta > 0.0:
		var inp := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var mc := get_node_or_null("MobileControls")
		if mc != null and mc.visible and mc.has_method("get_joystick_vector"):
			var joy: Vector2 = mc.call("get_joystick_vector")
			if joy.length() > 0.08:
				inp = joy
		if inp.length_squared() > 0.001:
			var spd := 85.0 * clampf(_aerial_dist / 100.0, 0.45, 1.8)
			var fwd := Vector3(-sin(_aerial_yaw), 0.0, -cos(_aerial_yaw))
			var right := Vector3(cos(_aerial_yaw), 0.0, -sin(_aerial_yaw))
			_aerial_focus += (right * inp.x - fwd * inp.y) * spd * delta
			_aerial_focus.x = clampf(_aerial_focus.x, -430.0, 240.0)
			_aerial_focus.z = clampf(_aerial_focus.z, -490.0, 220.0)

	var h_dist := _aerial_dist * cos(_aerial_pitch)
	var v_dist := -_aerial_dist * sin(_aerial_pitch)
	var cam_pos := _aerial_focus + Vector3(sin(_aerial_yaw) * h_dist, maxf(8.0, v_dist), cos(_aerial_yaw) * h_dist)
	_aerial_cam.look_at_from_position(cam_pos, _aerial_focus, Vector3.UP)


func _on_era_changed(new_era: String) -> void:
	toggle_era(new_era)


func _sync_post_process_visibility() -> void:
	var pp := get_node_or_null("PostProcessLayer")
	if pp != null:
		pp.visible = GameState.retro_filter_enabled
		if pp is CanvasLayer:
			(pp as CanvasLayer).layer = 1


func _play_intro_deferred() -> void:
	await get_tree().create_timer(1.0).timeout
	if is_inside_tree() and not NarrationSystem.is_playing and not EraController.is_transitioning:
		NarrationSystem.play("intro_tianliu_2008")


func _mount_town_audio_zones() -> void:
	if get_node_or_null("TownAudioZones") != null:
		return
	var zones := TownAudioZones.new()
	zones.name = "TownAudioZones"
	add_child(zones)


## 在桥东市场三角公园内敬立「大明医圣 · 李时珍」雕像（含花岗岩基座、金色铭牌与按 E 阅览典故交互）
func _mount_li_shizhen_statue() -> void:
	const STATUE_GLB := "res://assets/models/props/statue_li_shizhen.glb"
	var root := Node3D.new()
	root.name = "LiShizhenStatueMonument"
	root.position = Vector3(29.8, 0.30, 39.2)
	root.rotation_degrees.y = -32.0
	roads_root.add_child(root)

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.68, 0.66, 0.62)
	stone_mat.roughness = 0.84
	var dark_stone := StandardMaterial3D.new()
	dark_stone.albedo_color = Color(0.42, 0.40, 0.38)
	dark_stone.roughness = 0.80
	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.86, 0.70, 0.32)
	gold_mat.metallic = 0.72
	gold_mat.roughness = 0.34

	# 雕像自带精致汉白玉石阶与栏杆，仅铺设一层薄石坪垫高与公园草坪齐平
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var csh := CollisionShape3D.new()
	var cbx := BoxShape3D.new()
	cbx.size = Vector3(2.9, 3.2, 2.9)
	csh.shape = cbx
	csh.position = Vector3(0.0, 1.6, 0.0)
	sb.add_child(csh)
	root.add_child(sb)

	var pad_mi := MeshInstance3D.new()
	var pad_bm := BoxMesh.new()
	pad_bm.size = Vector3(3.45, 0.16, 3.45)
	pad_mi.mesh = pad_bm
	pad_mi.position = Vector3(0.0, 0.08, 0.0)
	pad_mi.material_override = dark_stone
	root.add_child(pad_mi)

	# 雕像本体（直接落在薄石坪 y=0.16 上，适度放大至气势庄重）
	var sp := PlatformProfile.load_model_scene(STATUE_GLB)
	if sp != null:
		var inst := sp.instantiate() as Node3D
		if inst != null:
			inst.name = "LiShizhenModel"
			inst.position = Vector3(0.0, 0.16, 0.0)
			inst.scale = Vector3.ONE * 1.18
			root.add_child(inst)

	# 前方低矮铭牌（不遮挡汉白玉台阶与浮雕）
	var plaque_post := MeshInstance3D.new()
	var ppm := BoxMesh.new()
	ppm.size = Vector3(1.62, 0.48, 0.12)
	plaque_post.mesh = ppm
	plaque_post.position = Vector3(0.0, 0.36, 2.08)
	plaque_post.material_override = dark_stone
	root.add_child(plaque_post)

	var lbl := Label3D.new()
	lbl.text = "大明医圣 · 李时珍\n（1518—1593 · 湖北蕲春）"
	lbl.position = Vector3(0.0, 0.36, 2.18)
	lbl.font_size = 34
	lbl.pixel_size = 0.0028
	lbl.outline_size = 6
	lbl.modulate = Color(1.0, 0.88, 0.48, 1.0)
	lbl.outline_modulate = Color(0.14, 0.10, 0.05, 0.96)
	root.add_child(lbl)

	# 物理层 2 典故瞻仰交互
	var area := Area3D.new()
	area.name = "LiShizhenPlaqueTrigger"
	area.position = Vector3(0.0, 1.1, 1.9)
	area.collision_layer = 2
	area.collision_mask = 0
	area.set_meta("town_owner", self)
	var acs := CollisionShape3D.new()
	var ash := BoxShape3D.new()
	ash.size = Vector3(3.2, 2.2, 2.2)
	acs.shape = ash
	area.add_child(acs)
	var proxy := GDScript.new()
	proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return "按 E 瞻仰「大明医圣 · 李时珍」铭文"
func on_pickup() -> void:
	var tw := get_meta("town_owner", null) as Node
	if tw != null and tw.has_method("show_li_shizhen_lore"):
		tw.call("show_li_shizhen_lore")
"""
	proxy.reload()
	area.set_script(proxy)
	root.add_child(area)


func show_li_shizhen_lore() -> void:
	if hud != null and hud.has_method("show_toast"):
		hud.call("show_toast", "李时珍（1518—1593），湖北蕲春人，历时二十七载著《本草纲目》，誉满天下。", 4.6)


func _mount_town_dressing() -> void:
	_dressing_manager = TownDressingScript.new()
	_dressing_manager.name = "TownDressingManager"
	roads_root.add_child(_dressing_manager)
	_dressing_manager.call("build_all", self)

	_scenery_overhaul = TownSceneryOverhaulScript.new()
	_scenery_overhaul.name = "TownSceneryOverhaul"
	roads_root.add_child(_scenery_overhaul)
	_scenery_overhaul.call("build_all", self)


func _get_shared_road_material(era: String) -> Material:
	if era == "2008":
		if _shared_road_mat_2008 != null:
			return _shared_road_mat_2008
		var smat := ShaderMaterial.new()
		smat.shader = RoadDetailShader
		var alb := load("res://assets/textures/hubei_pbr/tex_rural_cement_road.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_rural_cement_road.png") else null
		var nrm := load("res://assets/textures/hubei_pbr/tex_rural_cement_road_normal.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_rural_cement_road_normal.png") else null
		var rgh := load("res://assets/textures/hubei_pbr/tex_rural_cement_road_roughness.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_rural_cement_road_roughness.png") else null
		if alb != null and nrm != null and rgh != null:
			smat.set_shader_parameter("albedo_tex", alb)
			smat.set_shader_parameter("normal_tex", nrm)
			smat.set_shader_parameter("roughness_tex", rgh)
			smat.set_shader_parameter("tint_color", Vector3(0.84, 0.82, 0.78))
			smat.set_shader_parameter("uv_scale", 0.16)
			smat.set_shader_parameter("normal_strength", 0.90)
			smat.set_shader_parameter("roughness_bias", 0.88)
			_shared_road_mat_2008 = smat
			return _shared_road_mat_2008
		var fb08 := StandardMaterial3D.new()
		fb08.albedo_color = Color(0.56, 0.54, 0.51)
		fb08.roughness = 0.90
		fb08.cull_mode = BaseMaterial3D.CULL_DISABLED
		_shared_road_mat_2008 = fb08
		return _shared_road_mat_2008
	else:
		if _shared_road_mat_2026 != null:
			return _shared_road_mat_2026
		var smat26 := ShaderMaterial.new()
		smat26.shader = RoadDetailShader
		var alb26 := load("res://assets/textures/hubei_pbr/tex_asphalt_road_2026.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_asphalt_road_2026.png") else null
		var nrm26 := load("res://assets/textures/hubei_pbr/tex_asphalt_road_2026_normal.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_asphalt_road_2026_normal.png") else null
		var rgh26 := load("res://assets/textures/hubei_pbr/tex_asphalt_road_2026_roughness.png") as Texture2D if ResourceLoader.exists("res://assets/textures/hubei_pbr/tex_asphalt_road_2026_roughness.png") else null
		if alb26 != null and nrm26 != null and rgh26 != null:
			smat26.set_shader_parameter("albedo_tex", alb26)
			smat26.set_shader_parameter("normal_tex", nrm26)
			smat26.set_shader_parameter("roughness_tex", rgh26)
			smat26.set_shader_parameter("tint_color", Vector3(0.86, 0.88, 0.92))
			smat26.set_shader_parameter("uv_scale", 0.24)
			smat26.set_shader_parameter("normal_strength", 1.05)
			smat26.set_shader_parameter("roughness_bias", 0.82)
			_shared_road_mat_2026 = smat26
			return _shared_road_mat_2026
		var fb26 := StandardMaterial3D.new()
		fb26.albedo_color = Color(0.20, 0.21, 0.24)
		fb26.roughness = 0.84
		fb26.cull_mode = BaseMaterial3D.CULL_DISABLED
		_shared_road_mat_2026 = fb26
		return _shared_road_mat_2026


## 向下物理射线自动贴地工具（用于传送、载具召唤与动态放置，兼容 36m+ 西山顶平场，避免斜坡/桥头悬空或落到山脚）
func snap_to_ground(world_pos: Vector3, fallback_y: float = 0.04) -> Vector3:
	if not is_inside_tree() or get_world_3d() == null:
		return Vector3(world_pos.x, fallback_y, world_pos.z)
	var space := get_world_3d().direct_space_state
	var ray_top := maxf(world_pos.y + 6.0, 8.0)
	var ray_bot := minf(world_pos.y - 12.0, -8.0)
	var rq := PhysicsRayQueryParameters3D.create(
		Vector3(world_pos.x, ray_top, world_pos.z),
		Vector3(world_pos.x, ray_bot, world_pos.z),
		1
	)
	var hit := space.intersect_ray(rq)
	if not hit.is_empty():
		var hit_y := (hit["position"] as Vector3).y
		# 对山顶等显式高海拔地标（fallback_y > 8m），若射线偏离台面误打山坡底部则保留标定高程防掉山下
		if fallback_y > 8.0 and hit_y < fallback_y - 3.5:
			return Vector3(world_pos.x, fallback_y, world_pos.z)
		return Vector3(world_pos.x, hit_y + 0.05, world_pos.z)
	return Vector3(world_pos.x, fallback_y, world_pos.z)
