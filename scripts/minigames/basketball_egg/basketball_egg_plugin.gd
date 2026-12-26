## 校园篮球场「坤坤」1v1 投篮彩蛋插件入口（BasketballEggPlugin）
##
## 挂载于 town_world.gd 任意节点下并调用 setup(player_ref) 即可零侵入部署：
## - 程序化轻量半场球场标线、罚球区与三分弧线
## - 单臂钢架篮球架（篮板、红框、白色篮网）
## - 站姿「坤坤」风格化占位人偶（背带裤造型 + 头顶标签 + 手持篮球）
## - 物理层 2 KunkunCourtTrigger、BasketballDuelController、BasketballEggHud
## 所有持久化均严格走 GameState.modules["basketball_egg"]。
class_name BasketballEggPlugin
extends Node3D

const FEATURE_ID := "kunkun_basketball"
const MODULE_KEY := "basketball_egg"
const CONFIG_PATH := "res://data/basketball_egg.json"

var _config: Dictionary = {}
var _court_center: Vector3 = Vector3(112.0, 0.05, 140.0)
var _controller: BasketballDuelController = null
var _hud: BasketballEggHud = null
var _trigger: KunkunCourtTrigger = null
var _player: CharacterBody3D = null
var _is_setup: bool = false


func setup(player_ref: CharacterBody3D = null) -> void:
	if _is_setup:
		if player_ref != null:
			_player = player_ref
		return
	_is_setup = true
	_player = player_ref
	_load_config()

	var court_cfg: Dictionary = _get_dict(_config, "court")
	_court_center = _parse_vec3(court_cfg.get("center", [112.0, 0.05, 140.0]), Vector3(112.0, 0.05, 140.0))
	if is_inside_tree():
		global_position = _court_center
	else:
		position = _court_center

	var width: float = float(court_cfg.get("width", 11.0))
	var length: float = float(court_cfg.get("length", 12.5))
	var key_w: float = float(court_cfg.get("key_width", 3.8))
	var key_l: float = float(court_cfg.get("key_length", 4.2))
	var three_r: float = float(court_cfg.get("three_point_radius", 4.6))
	var hoop_off: Vector3 = _parse_vec3(court_cfg.get("hoop_offset", [0.0, 0.0, -5.2]), Vector3(0.0, 0.0, -5.2))
	var rim_h: float = float(court_cfg.get("rim_height", 3.05))
	var rim_r: float = float(court_cfg.get("rim_radius", 0.24))
	var kunkun_off: Vector3 = _parse_vec3(court_cfg.get("kunkun_offset", [2.35, 0.0, -1.35]), Vector3(2.35, 0.0, -1.35))
	var trigger_off: Vector3 = _parse_vec3(court_cfg.get("trigger_offset", [0.0, 0.0, 1.4]), Vector3(0.0, 0.0, 1.4))
	var player_shot_off: Vector3 = _parse_vec3(court_cfg.get("player_shot_offset", [0.0, 0.0, 2.2]), Vector3(0.0, 0.0, 2.2))

	_build_half_court(width, length, key_w, key_l, three_r, hoop_off)
	var rim_local: Vector3 = _build_hoop_assembly(hoop_off, rim_h, rim_r)
	var ai_cfg: Dictionary = _get_dict(_config, "kunkun_ai")
	var kunkun_label: String = str(ai_cfg.get("overhead_label", "坤坤 · 练习两年半"))
	_build_kunkun_figure(kunkun_off, kunkun_label)

	var rim_world: Vector3 = _court_center + rim_local
	var p_shot_world: Vector3 = _court_center + player_shot_off + Vector3(0.0, 1.45, 0.0)
	var k_shot_world: Vector3 = _court_center + kunkun_off + Vector3(0.0, 1.55, 0.0)

	_controller = BasketballDuelController.new()
	_controller.name = "BasketballDuelController"
	_controller.setup(_config, _player, rim_world, p_shot_world, k_shot_world)
	add_child(_controller)

	_trigger = KunkunCourtTrigger.new()
	_trigger.name = "KunkunCourtTrigger"
	_trigger.setup(_controller, trigger_off)
	add_child(_trigger)

	_hud = BasketballEggHud.new()
	_hud.name = "BasketballEggHud"
	_hud.bind_controller(_controller)
	add_child(_hud)


func get_controller() -> BasketballDuelController:
	return _controller


func get_hud() -> BasketballEggHud:
	return _hud


func get_trigger() -> KunkunCourtTrigger:
	return _trigger


func get_config() -> Dictionary:
	return _config.duplicate(true)


func get_court_center() -> Vector3:
	return _court_center


func start_duel() -> bool:
	if _controller == null:
		return false
	return _controller.start_duel()


func get_stats() -> Dictionary:
	var raw: Dictionary = GameState.get_module(MODULE_KEY) if GameState != null else {}
	return {
		"wins": int(raw.get("wins", 0)),
		"games_played": int(raw.get("games_played", 0)),
		"high_score": int(raw.get("high_score", 0)),
		"perfect_swishes": int(raw.get("perfect_swishes", 0)),
		"badge_unlocked": bool(raw.get("badge_unlocked", false)),
	}


func _load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var file: FileAccess = FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return
	var json: JSON = JSON.new()
	if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
		_config = (json.data as Dictionary).duplicate(true)


func _build_half_court(
	width: float,
	length: float,
	key_w: float,
	key_l: float,
	three_r: float,
	hoop_off: Vector3
) -> void:
	var court_root: Node3D = Node3D.new()
	court_root.name = "HalfCourtVisuals"
	add_child(court_root)

	# 球场绿色底板
	var slab_mat: StandardMaterial3D = _make_mat(Color(0.20, 0.42, 0.34), 0.88)
	_add_box(court_root, "CourtSlab", Vector3(width, 0.06, length), Vector3(0.0, -0.03, 0.0), slab_mat)

	# 红色油漆三秒区
	var key_mat: StandardMaterial3D = _make_mat(Color(0.68, 0.28, 0.22), 0.84)
	var key_z: float = hoop_off.z + key_l * 0.5
	_add_box(court_root, "PaintedKey", Vector3(key_w, 0.014, key_l), Vector3(0.0, 0.008, key_z), key_mat)

	# 白色边线
	var line_mat: StandardMaterial3D = _make_mat(Color(0.95, 0.96, 0.92), 0.72)
	var lw: float = 0.10
	var hw: float = width * 0.5 - 0.18
	var hl: float = length * 0.5 - 0.18
	_add_box(court_root, "LineNorth", Vector3(width - 0.36, 0.016, lw), Vector3(0.0, 0.012, -hl), line_mat)
	_add_box(court_root, "LineSouth", Vector3(width - 0.36, 0.016, lw), Vector3(0.0, 0.012, hl), line_mat)
	_add_box(court_root, "LineWest", Vector3(lw, 0.016, length - 0.36), Vector3(-hw, 0.012, 0.0), line_mat)
	_add_box(court_root, "LineEast", Vector3(lw, 0.016, length - 0.36), Vector3(hw, 0.012, 0.0), line_mat)

	# 三秒区白框
	var key_front_z: float = hoop_off.z + key_l
	_add_box(court_root, "KeyFront", Vector3(key_w, 0.018, lw), Vector3(0.0, 0.015, key_front_z), line_mat)
	_add_box(court_root, "KeyLeft", Vector3(lw, 0.018, key_l), Vector3(-key_w * 0.5, 0.015, key_z), line_mat)
	_add_box(court_root, "KeyRight", Vector3(lw, 0.018, key_l), Vector3(key_w * 0.5, 0.015, key_z), line_mat)

	# 罚球圆弧与三分弧线合并进单个 SurfaceTool 网格（由 38 次 Draw Call 降为 1 次）
	var rim_ground: Vector3 = Vector3(hoop_off.x, 0.016, hoop_off.z + 0.55)
	var arc_st := SurfaceTool.new()
	arc_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_arc_quads(arc_st, Vector3(0.0, 0.016, key_front_z), 1.45, 0.0, PI, 14, 0.08)
	_append_arc_quads(arc_st, rim_ground, three_r, -0.32 * PI, 1.32 * PI, 24, 0.10)
	arc_st.generate_normals()
	var arc_mi := MeshInstance3D.new()
	arc_mi.name = "CourtArcLinesMerged"
	arc_mi.mesh = arc_st.commit()
	arc_mi.material_override = line_mat
	arc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	court_root.add_child(arc_mi)


func _append_arc_quads(st: SurfaceTool, center: Vector3, radius: float, start_ang: float, end_ang: float, segs: int, line_w: float) -> void:
	var hw := line_w * 0.5
	for i in range(segs):
		var a0 := lerpf(start_ang, end_ang, float(i) / float(segs))
		var a1 := lerpf(start_ang, end_ang, float(i + 1) / float(segs))
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p0i := center + d0 * (radius - hw)
		var p0o := center + d0 * (radius + hw)
		var p1i := center + d1 * (radius - hw)
		var p1o := center + d1 * (radius + hw)
		st.add_vertex(p0i); st.add_vertex(p1o); st.add_vertex(p0o)
		st.add_vertex(p0i); st.add_vertex(p1i); st.add_vertex(p1o)


func _build_hoop_assembly(hoop_off: Vector3, rim_h: float, rim_r: float) -> Vector3:
	var hoop_root: Node3D = Node3D.new()
	hoop_root.name = "BasketballHoop"
	hoop_root.position = hoop_off
	add_child(hoop_root)

	var steel_mat: StandardMaterial3D = _make_mat(Color(0.22, 0.25, 0.28), 0.45, 0.72)
	var base_mat: StandardMaterial3D = _make_mat(Color(0.56, 0.56, 0.54), 0.90)
	var board_mat: StandardMaterial3D = _make_mat(Color(0.95, 0.96, 0.98), 0.28)
	var rim_mat: StandardMaterial3D = _make_mat(Color(0.88, 0.18, 0.10), 0.35, 0.55)
	var net_mat: StandardMaterial3D = _make_mat(Color(0.96, 0.96, 0.94, 0.78), 0.85)
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# 水泥底座
	_add_box(hoop_root, "BasePad", Vector3(0.95, 0.26, 0.95), Vector3(0.0, 0.13, -0.58), base_mat)

	# 立柱物理碰撞
	var post_body: StaticBody3D = StaticBody3D.new()
	post_body.name = "PostCollider"
	var post_cs: CollisionShape3D = CollisionShape3D.new()
	var post_box: BoxShape3D = BoxShape3D.new()
	post_box.size = Vector3(0.42, 3.4, 0.42)
	post_cs.shape = post_box
	post_cs.position = Vector3(0.0, 1.7, -0.58)
	post_body.add_child(post_cs)
	hoop_root.add_child(post_body)

	# 主立柱与悬臂
	_add_box(hoop_root, "UprightPost", Vector3(0.20, 3.45, 0.20), Vector3(0.0, 1.72, -0.58), steel_mat)
	_add_box(hoop_root, "CantileverArm", Vector3(0.16, 0.16, 0.98), Vector3(0.0, 3.22, -0.10), steel_mat)
	var brace: MeshInstance3D = _add_box(hoop_root, "SupportBrace", Vector3(0.10, 0.10, 0.92), Vector3(0.0, 2.86, -0.18), steel_mat)
	brace.rotation_degrees.x = -34.0

	# 篮板与红色瞄准框
	var board_z: float = 0.36
	_add_box(hoop_root, "Backboard", Vector3(1.80, 1.05, 0.06), Vector3(0.0, rim_h + 0.38, board_z), board_mat)
	_add_box(hoop_root, "TargetTop", Vector3(0.56, 0.045, 0.075), Vector3(0.0, rim_h + 0.46, board_z + 0.01), rim_mat)
	_add_box(hoop_root, "TargetBot", Vector3(0.56, 0.045, 0.075), Vector3(0.0, rim_h + 0.06, board_z + 0.01), rim_mat)
	_add_box(hoop_root, "TargetLeft", Vector3(0.045, 0.44, 0.075), Vector3(-0.26, rim_h + 0.26, board_z + 0.01), rim_mat)
	_add_box(hoop_root, "TargetRight", Vector3(0.045, 0.44, 0.075), Vector3(0.26, rim_h + 0.26, board_z + 0.01), rim_mat)

	# 红色篮筐
	var rim_local: Vector3 = Vector3(0.0, rim_h, board_z + 0.06 + rim_r + 0.10)
	var rim_inst: MeshInstance3D = MeshInstance3D.new()
	rim_inst.name = "Rim"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = maxf(0.14, rim_r - 0.025)
	torus.outer_radius = rim_r + 0.02
	torus.rings = 24
	torus.ring_segments = 10
	rim_inst.mesh = torus
	rim_inst.position = rim_local
	rim_inst.material_override = rim_mat
	hoop_root.add_child(rim_inst)

	# 篮筐支架
	_add_box(hoop_root, "RimBracket", Vector3(0.16, 0.05, 0.18), Vector3(0.0, rim_h, board_z + 0.10), rim_mat)

	# 白色篮网（中空圆台网格条）
	var net_inst: MeshInstance3D = MeshInstance3D.new()
	net_inst.name = "NetMesh"
	var net_cyl: CylinderMesh = CylinderMesh.new()
	net_cyl.top_radius = rim_r - 0.01
	net_cyl.bottom_radius = rim_r * 0.56
	net_cyl.height = 0.46
	net_cyl.radial_segments = 12
	net_cyl.cap_top = false
	net_cyl.cap_bottom = false
	net_inst.mesh = net_cyl
	net_inst.position = rim_local + Vector3(0.0, -0.23, 0.0)
	net_inst.material_override = net_mat
	hoop_root.add_child(net_inst)

	return hoop_off + rim_local


func _build_kunkun_figure(offset: Vector3, overhead_text: String) -> void:
	var fig: Node3D = Node3D.new()
	fig.name = "KunkunFigure"
	fig.position = offset
	fig.rotation_degrees.y = -28.0
	add_child(fig)

	var ball_mat: StandardMaterial3D = _make_mat(Color(0.92, 0.42, 0.10), 0.60)
	var loaded_glb := false
	const KUNKUN_GLB := "res://assets/models/npcs/npc_kunkun_basketball.glb"
	if ResourceLoader.exists(KUNKUN_GLB):
		var packed := load(KUNKUN_GLB) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				inst.name = "KunkunModel"
				fig.add_child(inst)
				var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
				if ap == null:
					for c in inst.find_children("*", "AnimationPlayer", true, false):
						ap = c as AnimationPlayer
						break
				if ap != null and ap.has_animation("Idle"):
					var anim := ap.get_animation("Idle")
					if anim != null:
						anim.loop_mode = Animation.LOOP_LINEAR
					ap.play("Idle")
				loaded_glb = true

	if not loaded_glb:
		var skin_mat: StandardMaterial3D = _make_mat(Color(0.95, 0.80, 0.68), 0.72)
		var hair_mat: StandardMaterial3D = _make_mat(Color(0.76, 0.78, 0.82), 0.65)
		var shirt_mat: StandardMaterial3D = _make_mat(Color(0.88, 0.89, 0.90), 0.82)
		var pants_mat: StandardMaterial3D = _make_mat(Color(0.10, 0.10, 0.12), 0.80)
		var strap_mat: StandardMaterial3D = _make_mat(Color(0.06, 0.06, 0.08), 0.55)
		var shoe_mat: StandardMaterial3D = _make_mat(Color(0.92, 0.92, 0.90), 0.70)
		_add_box(fig, "LeftLeg", Vector3(0.16, 0.72, 0.18), Vector3(-0.12, 0.44, 0.0), pants_mat)
		_add_box(fig, "RightLeg", Vector3(0.16, 0.72, 0.18), Vector3(0.12, 0.44, 0.0), pants_mat)
		_add_box(fig, "LeftShoe", Vector3(0.18, 0.10, 0.28), Vector3(-0.12, 0.05, 0.04), shoe_mat)
		_add_box(fig, "RightShoe", Vector3(0.18, 0.10, 0.28), Vector3(0.12, 0.05, 0.04), shoe_mat)
		_add_box(fig, "Torso", Vector3(0.42, 0.58, 0.24), Vector3(0.0, 1.09, 0.0), shirt_mat)
		_add_box(fig, "PantsWaist", Vector3(0.44, 0.14, 0.26), Vector3(0.0, 0.82, 0.0), pants_mat)
		_add_box(fig, "SuspenderLeftFront", Vector3(0.065, 0.56, 0.03), Vector3(-0.11, 1.12, 0.125), strap_mat)
		_add_box(fig, "SuspenderRightFront", Vector3(0.065, 0.56, 0.03), Vector3(0.11, 1.12, 0.125), strap_mat)
		_add_box(fig, "LeftArm", Vector3(0.13, 0.54, 0.14), Vector3(-0.29, 1.08, 0.02), shirt_mat)
		var right_arm: MeshInstance3D = _add_box(fig, "RightArm", Vector3(0.13, 0.50, 0.14), Vector3(0.29, 1.08, 0.10), shirt_mat)
		right_arm.rotation_degrees.x = -26.0
		var head: MeshInstance3D = MeshInstance3D.new()
		head.name = "Head"
		var head_mesh: SphereMesh = SphereMesh.new()
		head_mesh.radius = 0.165
		head_mesh.height = 0.34
		head.mesh = head_mesh
		head.position = Vector3(0.0, 1.58, 0.0)
		head.material_override = skin_mat
		fig.add_child(head)
		var hair_l: MeshInstance3D = _add_box(fig, "HairLeftPart", Vector3(0.18, 0.14, 0.30), Vector3(-0.09, 1.71, 0.02), hair_mat)
		hair_l.rotation_degrees.z = 16.0
		var hair_r: MeshInstance3D = _add_box(fig, "HairRightPart", Vector3(0.18, 0.14, 0.30), Vector3(0.09, 1.71, 0.02), hair_mat)
		hair_r.rotation_degrees.z = -16.0

	# 手持/脚边橙色篮球道具
	var held_ball: MeshInstance3D = MeshInstance3D.new()
	held_ball.name = "HeldBasketball"
	var b_mesh: SphereMesh = SphereMesh.new()
	b_mesh.radius = 0.125
	b_mesh.height = 0.25
	held_ball.mesh = b_mesh
	held_ball.position = Vector3(0.42, 0.13, 0.28) if loaded_glb else Vector3(0.32, 0.94, 0.22)
	held_ball.material_override = ball_mat
	fig.add_child(held_ball)

	# 头顶标签
	var lbl: Label3D = Label3D.new()
	lbl.name = "KunkunLabel"
	lbl.position = Vector3(0.0, 2.08, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 40
	lbl.pixel_size = 0.0034
	lbl.outline_size = 7
	lbl.modulate = Color(1.0, 0.90, 0.50, 1.0)
	lbl.text = overhead_text
	fig.add_child(lbl)


func _add_box(
	parent: Node3D,
	node_name: String,
	size: Vector3,
	pos: Vector3,
	mat: StandardMaterial3D
) -> MeshInstance3D:
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = node_name
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	inst.mesh = box
	inst.position = pos
	inst.material_override = mat
	parent.add_child(inst)
	return inst


func _add_arc_segments(
	parent: Node3D,
	prefix: String,
	center: Vector3,
	radius: float,
	start_angle: float,
	end_angle: float,
	segments: int,
	mat: StandardMaterial3D,
	line_width: float
) -> void:
	for i: int in range(segments):
		var t0: float = float(i) / float(segments)
		var t1: float = float(i + 1) / float(segments)
		var a0: float = lerpf(start_angle, end_angle, t0)
		var a1: float = lerpf(start_angle, end_angle, t1)
		var p0: Vector3 = center + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1: Vector3 = center + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var mid: Vector3 = (p0 + p1) * 0.5
		var seg_len: float = p0.distance_to(p1) + 0.03
		var seg: MeshInstance3D = _add_box(parent, "%s_%d" % [prefix, i], Vector3(seg_len, 0.016, line_width), mid, mat)
		var yaw: float = atan2(-(p1.z - p0.z), p1.x - p0.x)
		seg.rotation.y = yaw


func _make_mat(color: Color, roughness: float = 0.78, metallic: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _get_dict(src: Dictionary, key: String) -> Dictionary:
	var raw: Variant = src.get(key, {})
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func _parse_vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Array:
		var arr: Array = raw as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback
