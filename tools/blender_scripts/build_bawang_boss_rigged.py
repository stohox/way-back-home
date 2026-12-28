r"""
使用用户拆分的 18 组件霸王 GLB 作为语义分区标签，给 4K 高清带贴图霸王 (npc_opera_xiaosheng.glb)
做零撕裂 20 骨精准绑定（左/右/后靠旗锁死 Chest、头盔/脸谱锁死 Head、长须平滑 Chest/Neck、
双脚锁死 Foot.L/R、双手锁死 Hand.L/R 以便挂接鎏金盘龙方天画戟！），
并迁移基础动作 + 新增 Boss 专属攻击动作（Windup_Charge / Attack_Slash / Attack_Slam）。

产出双端资产：
  - assets/models/bosses/boss_qiaoxi.glb         (PC HQ: 150K tris, 4K Albedo / 2K Normal+ORM WebP Q92)
  - assets/models/bosses/boss_qiaoxi_mobile.glb  (Mobile: 42K tris, 1K JPEG Q82/Q88)
"""
import json, math, os, subprocess, sys, tempfile, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import build_dual_tier_assets as bda

TEXTURED_BAWANG = os.path.join(bda.MODELS_ROOT, "npcs", "npc_opera_xiaosheng.glb")
PARTS_BAWANG = r"D:\devkit\Godot\original-model\角色\戏曲\角色_戏曲_霸王_组件拆分_20261228.glb"
REF_RIG = os.path.join(bda.MODELS_ROOT, "characters", "protagonist_2026.glb")
OUT_PC = os.path.join(bda.MODELS_ROOT, "bosses", "boss_qiaoxi.glb")
OUT_MOB = os.path.join(bda.MODELS_ROOT, "bosses", "boss_qiaoxi_mobile.glb")

BLENDER_SCRIPT = r'''
import bpy, json, math, os, sys
from mathutils import Vector, Euler, Quaternion
from mathutils.bvhtree import BVHTree

cfg = json.loads(sys.argv[sys.argv.index("--") + 1])
bpy.ops.wm.read_factory_settings(use_empty=True)

def vbox(o):
    mn = Vector((math.inf,)*3); mx = Vector((-math.inf,)*3)
    mw = o.matrix_world
    for v in o.data.vertices:
        wc = mw @ v.co
        mn.x, mn.y, mn.z = min(mn.x, wc.x), min(mn.y, wc.y), min(mn.z, wc.z)
        mx.x, mx.y, mx.z = max(mx.x, wc.x), max(mx.y, wc.y), max(mx.z, wc.z)
    return mn, mx

# 1. Import 4K-textured Bawang PC HQ mesh (150K tris, 2.062m tall)
bpy.ops.import_scene.gltf(filepath=cfg["textured"])
tex_meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")
for o in tex_meshes: o.select_set(True)
bpy.context.view_layer.objects.active = tex_meshes[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(tex_meshes) > 1:
    bpy.ops.object.join()
hero = bpy.context.active_object
hero.name = "SM_Boss_Bawang"
h_mn, h_mx = vbox(hero)
h_sz = h_mx - h_mn
hero_h = h_sz.z
print(f"[HERO] h={hero_h:.3f}m mn={[round(x,3) for x in h_mn]} mx={[round(x,3) for x in h_mx]} verts={len(hero.data.vertices)}")

# 2. Import 18 semantic parts GLB and align EXACTLY to hero height & center
prev_objs = set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=cfg["parts"])
part_objs = [o for o in bpy.context.scene.objects if o not in prev_objs and o.type == "MESH"]
p_all_mn = Vector((math.inf,)*3); p_all_mx = Vector((-math.inf,)*3)
for po in part_objs:
    bpy.ops.object.select_all(action="DESELECT")
    po.select_set(True)
    bpy.context.view_layer.objects.active = po
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    mn, mx = vbox(po)
    for i in range(3):
        p_all_mn[i] = min(p_all_mn[i], mn[i])
        p_all_mx[i] = max(p_all_mx[i], mx[i])

p_sz = p_all_mx - p_all_mn
ps = hero_h / max(1e-6, p_sz.z)
p_cx = 0.5 * (p_all_mn.x + p_all_mx.x)
p_cy = 0.5 * (p_all_mn.y + p_all_mx.y)
h_cx = 0.5 * (h_mn.x + h_mx.x)
h_cy = 0.5 * (h_mn.y + h_mx.y)

for po in part_objs:
    po.scale = (ps, ps, ps)
    po.location = Vector((h_cx - p_cx * ps, h_cy - p_cy * ps, h_mn.z - p_all_mn.z * ps))
    bpy.ops.object.select_all(action="DESELECT")
    po.select_set(True)
    bpy.context.view_layer.objects.active = po
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# Build BVH trees per semantic part using glTF part index name (part_0..part_17)
# Classify each part automatically by its geometry & name
PART_CLASSES = {
    "part_0": "FLAG",    # left war flag
    "part_3": "FLAG",    # rear-left war flag
    "part_16": "FLAG",   # right war flag
    "part_2": "HEAD",    # helmet pom-pom
    "part_4": "HEAD",    # face / mask
    "part_6": "HEAD",    # helmet crown
    "part_1": "NECK",    # collar / neck
    "part_10": "BEARD",  # long beard
    "part_8": "HAND_R",  # +X hand (matches Shoulder.R/Hand.R)
    "part_17": "HAND_L", # -X hand (matches Shoulder.L/Hand.L)
    "part_13": "FOOT_R", # +X foot
    "part_5": "FOOT_L",  # -X foot
}

bvh_entries = []
for po in part_objs:
    pname = po.name.split(".")[0].lower()
    pcls = PART_CLASSES.get(pname, "BODY")
    mw = po.matrix_world
    verts = [mw @ v.co for v in po.data.vertices]
    polys = [tuple(p.vertices) for p in po.data.polygons]
    tree = BVHTree.FromPolygons(verts, polys)
    bvh_entries.append((pname, pcls, tree))
print(f"[PARTS] Loaded {len(bvh_entries)} semantic BVHs")

# 3. Import 20-bone reference armature & animations
prev_objs = set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=cfg["ref_rig"])
ref_objs = [o for o in bpy.context.scene.objects if o not in prev_objs]
arm = next((o for o in ref_objs if o.type == "ARMATURE"), None)
for o in ref_objs:
    if o != arm:
        bpy.data.objects.remove(o, do_unlink=True)
if arm is None:
    raise RuntimeError("No armature in ref_rig")

# Scale armature strictly to hero height
bones = arm.data.bones
r_top = max((arm.matrix_world @ b.tail_local).z for b in bones)
r_bot = min((arm.matrix_world @ b.head_local).z for b in bones)
arm_s = hero_h / max(0.5, r_top - r_bot)
arm.location = Vector((0.0, 0.0, 0.0))
arm.scale = (arm_s, arm_s, arm_s)
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

for pb in arm.pose.bones:
    pb.custom_shape = None
for o in list(bpy.data.objects):
    if o.type == "MESH" and o != hero and "icosphere" in o.name.lower():
        bpy.data.objects.remove(o, do_unlink=True)

# Align Armature shoulder/elbow/wrist edit bones to Bawang's real wide arm span
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
eb = arm.data.edit_bones
hand_r_x = 0.45 * (hero_h / 2.061)
arm_z = h_mn.z + hero_h * 0.675
hand_z = h_mn.z + hero_h * 0.54
if "UpperArm.R" in eb and "LowerArm.R" in eb and "Hand.R" in eb:
    eb["UpperArm.R"].head = Vector((0.18 * (hero_h / 2.061), 0.0, arm_z))
    eb["UpperArm.R"].tail = Vector((0.32 * (hero_h / 2.061), 0.0, h_mn.z + hero_h * 0.605))
    eb["LowerArm.R"].head = eb["UpperArm.R"].tail.copy()
    eb["LowerArm.R"].tail = Vector((hand_r_x, -0.04, hand_z))
    eb["Hand.R"].head = eb["LowerArm.R"].tail.copy()
    eb["Hand.R"].tail = Vector((hand_r_x + 0.07, -0.05, hand_z - 0.06))
if "UpperArm.L" in eb and "LowerArm.L" in eb and "Hand.L" in eb:
    eb["UpperArm.L"].head = Vector((-0.18 * (hero_h / 2.061), 0.0, arm_z))
    eb["UpperArm.L"].tail = Vector((-0.32 * (hero_h / 2.061), 0.0, h_mn.z + hero_h * 0.605))
    eb["LowerArm.L"].head = eb["UpperArm.L"].tail.copy()
    eb["LowerArm.L"].tail = Vector((-hand_r_x, -0.04, hand_z))
    eb["Hand.L"].head = eb["LowerArm.L"].tail.copy()
    eb["Hand.L"].tail = Vector((-hand_r_x - 0.07, -0.05, hand_z - 0.06))

# Add 10 articulated finger bones parented to Hand.R (EXACT measured 5-finger clusters from hand_r_pts.json!)
s_f = hero_h / 2.061
FINGER_DEFS = {
    "Index":  (Vector((0.515, -0.150, 0.975)) * s_f, Vector((0.529, -0.158, 0.925)) * s_f, Vector((0.532, -0.166, 0.878)) * s_f),
    "Middle": (Vector((0.522, -0.128, 0.975)) * s_f, Vector((0.538, -0.132, 0.920)) * s_f, Vector((0.545, -0.135, 0.875)) * s_f),
    "Ring":   (Vector((0.520, -0.100, 0.975)) * s_f, Vector((0.534, -0.104, 0.922)) * s_f, Vector((0.533, -0.108, 0.878)) * s_f),
    "Pinky":  (Vector((0.512, -0.074, 0.972)) * s_f, Vector((0.530, -0.076, 0.925)) * s_f, Vector((0.535, -0.075, 0.880)) * s_f),
}
FINGER_BONE_NAMES = []
if "Hand.R" in eb:
    parent_hr = eb["Hand.R"]
    for fname, (p0, p1, p2) in FINGER_DEFS.items():
        b1 = eb.new(f"{fname}1.R")
        b1.parent = parent_hr
        b1.head = p0
        b1.tail = p1
        b2 = eb.new(f"{fname}2.R")
        b2.parent = b1
        b2.use_connect = True
        b2.head = p1
        b2.tail = p2
        FINGER_BONE_NAMES.extend([f"{fname}1.R", f"{fname}2.R"])
    # REAL Thumb chain measured at front-inner edge (x~0.467, y=-0.145 -> -0.182, z=0.995 -> 0.916)
    tb1 = eb.new("Thumb1.R")
    tb1.parent = parent_hr
    tb1.head = Vector((0.467, -0.145, 0.995)) * s_f
    tb1.tail = Vector((0.467, -0.168, 0.955)) * s_f
    tb2 = eb.new("Thumb2.R")
    tb2.parent = tb1
    tb2.use_connect = True
    tb2.head = tb1.tail.copy()
    tb2.tail = Vector((0.468, -0.182, 0.916)) * s_f
    FINGER_BONE_NAMES.extend(["Thumb1.R", "Thumb2.R"])

bpy.ops.object.mode_set(mode="OBJECT")

# Clean pose bone centers
bone_pos = {
    b.name: 0.5 * ((arm.matrix_world @ b.head_local) + (arm.matrix_world @ b.tail_local))
    for b in arm.data.bones
}
bone_names = list(bone_pos.keys())
if "Hips" in bone_pos:
    bone_pos["Hips"] = Vector((0.0, 0.0, h_mn.z + hero_h * 0.48))

# Reset any existing pose before assigning weights
if arm.animation_data:
    arm.animation_data.action = None
for pb in arm.pose.bones:
    pb.matrix_basis.identity()

for bn in bone_names:
    if bn not in hero.vertex_groups:
        hero.vertex_groups.new(name=bn)

# 4. Component-aware surgical skin weighting (ZERO war-flag/beard/fingertip tearing!)
counts = {}
mw_h = hero.matrix_world
min_z = h_mn.z
s_ref = hero_h / 2.061

for v in hero.data.vertices:
    wc = mw_h @ v.co
    rel_z = wc.z - min_z
    best_dist = math.inf
    best_cls = "BODY"
    for pname, pcls, tree in bvh_entries:
        loc, nrm, idx, dist = tree.find_nearest(wc)
        if dist is not None and dist < best_dist:
            best_dist = dist
            best_cls = pcls
    counts[best_cls] = counts.get(best_cls, 0) + 1

    # Rigid semantic locks first (hands extend down to ~0.35H at wide |x| >= 0.33!)
    if best_cls == "FLAG":
        weights = [("Chest", 1.0)]
    elif best_cls == "HEAD":
        weights = [("Head", 1.0)]
    elif best_cls == "NECK":
        weights = [("Neck", 0.55), ("Chest", 0.45)]
    elif best_cls == "BEARD":
        t = max(0.0, min(1.0, (rel_z - hero_h * 0.68) / (hero_h * 0.14)))
        weights = [("Neck", 0.40 * t), ("Chest", 1.0 - 0.40 * t)]
    elif best_cls == "HAND_R" or (wc.x > 0.34 * s_ref and 0.30 * hero_h < rel_z < 0.64 * hero_h):
        weights = [("Hand.R", 1.0)]
    elif best_cls == "HAND_L" or (wc.x < -0.34 * s_ref and 0.30 * hero_h < rel_z < 0.64 * hero_h):
        weights = [("Hand.L", 1.0)]
    elif best_cls == "FOOT_R":
        weights = [("Foot.R", 1.0)]
    elif best_cls == "FOOT_L":
        weights = [("Foot.L", 1.0)]
    else:
        # Strict spatial zones for sleeves/arms vs torso vs lower robe (no Hips/Chest bleed onto cuffs or fingers!)
        if rel_z > hero_h * 0.80:
            cands = ["Head", "Neck"]
        elif hero_h * 0.36 <= rel_z <= hero_h * 0.78 and abs(wc.x) > 0.21 * s_ref:
            side = ".R" if wc.x > 0.0 else ".L"
            cands = [f"UpperArm{side}", f"LowerArm{side}", f"Hand{side}"]
        elif hero_h * 0.58 <= rel_z <= hero_h * 0.78 and abs(wc.x) > 0.19 * s_ref:
            side = ".R" if wc.x > 0.0 else ".L"
            cands = [f"Shoulder{side}", f"UpperArm{side}", "Chest"]
        elif rel_z < hero_h * 0.45:
            # Keep heavy armored ceremonial robe gracefully anchored to Hips so warlord silhouette stays monumental!
            cands = ["Hips", "UpperLeg.L" if wc.x < 0.0 else "UpperLeg.R"]
        else:
            cands = ["Hips", "Spine", "Chest", "Neck"]

        scored = []
        for bn in cands:
            if bn in bone_pos:
                d = (wc - bone_pos[bn]).length
                w = 1.0 / ((d * d + 0.0005) ** 2.4)
                scored.append((bn, w))
        scored.sort(key=lambda x: x[1], reverse=True)
        top = scored[:3]
        s_w = sum(x[1] for x in top) or 1.0
        weights = [(bn, w / s_w) for bn, w in top]

    for bn, w in weights:
        if w > 0.001:
            hero.vertex_groups[bn].add([v.index], w, "REPLACE")

print("[WEIGHTS] semantic counts:", counts)

# 4b. Weight ONLY the 5 finger tips/segments of Hand.R to our 10 new articulated finger bones!
#     Keep back-of-hand & wrist cuff strictly on Hand.R -> ZERO cuff folding!
def point_to_seg_dist(p, a, b):
    ab = b - a
    denom = ab.length_squared
    if denom < 1e-8:
        return (p - a).length
    t = max(0.0, min(1.0, (p - a).dot(ab) / denom))
    return (p - (a + ab * t)).length

finger_segs = {}
for fn in FINGER_BONE_NAMES:
    b = arm.data.bones[fn]
    finger_segs[fn] = (arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local)

vg_hr = hero.vertex_groups["Hand.R"]
reweighted_f = 0
for v in hero.data.vertices:
    wc = mw_h @ v.co
    is_hr = any(g.group == vg_hr.index and g.weight > 0.7 for g in v.groups)
    if not is_hr or wc.x < 0.445 * s_f:
        continue
    # REAL Thumb zone: front-inner finger hanging from palm (x < 0.494, y < -0.138, z < 1.005)
    if wc.x < 0.494 * s_f and wc.y < -0.138 * s_f and wc.z < 1.005 * s_f:
        t_segs = [(fn, point_to_seg_dist(wc, seg[0], seg[1])) for fn, seg in finger_segs.items() if fn.startswith("Thumb")]
        t_segs.sort(key=lambda x: x[1])
        scored_t = [(fn, 1.0 / ((d * d + 0.00025) ** 1.8)) for fn, d in t_segs]
        sw_t = sum(w for _, w in scored_t) or 1.0
        base_blend = max(0.0, min(1.0, (wc.z - 0.962 * s_f) / (0.043 * s_f)))
        vg_hr.remove([v.index])
        if base_blend > 0.01:
            vg_hr.add([v.index], base_blend, "REPLACE")
        for fn, w in scored_t:
            hero.vertex_groups[fn].add([v.index], (1.0 - base_blend) * (w / sw_t), "REPLACE")
        reweighted_f += 1
    # 4 fingers zone: cleanly below knuckles (x >= 0.492, z < 0.996) — back of hand & wrist stay 100% rigid!
    elif wc.x >= 0.492 * s_f and wc.z < 0.996 * s_f:
        dists = [(fn, point_to_seg_dist(wc, seg[0], seg[1])) for fn, seg in finger_segs.items() if not fn.startswith("Thumb")]
        dists.sort(key=lambda x: x[1])
        best_f = dists[0][0][:-3]  # e.g. "Index"
        same_chain = [(fn, d) for fn, d in dists if fn.startswith(best_f)]
        scored = [(fn, 1.0 / ((d * d + 0.00028) ** 1.8)) for fn, d in same_chain]
        sw = sum(w for _, w in scored) or 1.0
        # Wider smooth knuckle gradient (0.955..0.996) prevents hairline seam cracks
        knuckle_blend = max(0.0, min(1.0, (wc.z - 0.955 * s_f) / (0.041 * s_f)))
        vg_hr.remove([v.index])
        if knuckle_blend > 0.01:
            vg_hr.add([v.index], knuckle_blend, "REPLACE")
        for fn, w in scored:
            hero.vertex_groups[fn].add([v.index], (1.0 - knuckle_blend) * (w / sw), "REPLACE")
        reweighted_f += 1

print(f"[FINGERS] Weighted {reweighted_f} vertices across {len(FINGER_BONE_NAMES)} articulated finger bones.")

# Precompute bone-local rotation quaternions that curl fingers INWARD toward the palm (+Y world axis!)
# Right-hand rule in Blender (+X outer, -Y front, +Z up): +Y x (0,0,-1) = (-1,0,0) = inward toward palm!
def world_rot_to_bone_local_quat(bone_name, world_axis, deg):
    b = arm.data.bones[bone_name]
    b_rot_3 = (arm.matrix_world.to_3x3() @ b.matrix_local.to_3x3()).normalized()
    local_axis = (b_rot_3.inverted() @ world_axis.normalized()).normalized()
    return Quaternion(local_axis, math.radians(deg))

GRIP_FINGER_QUATS = {}
curl_y = Vector((0.0, 1.0, 0.0))  # curl fingers tightly INWARD (-X) around the halberd shaft!
for fname in ("Index", "Middle", "Ring", "Pinky"):
    extra = {"Index": 0.0, "Middle": 4.0, "Ring": 8.0, "Pinky": 12.0}[fname]
    GRIP_FINGER_QUATS[f"{fname}1.R"] = world_rot_to_bone_local_quat(f"{fname}1.R", curl_y, 76.0 + extra)
    GRIP_FINGER_QUATS[f"{fname}2.R"] = world_rot_to_bone_local_quat(f"{fname}2.R", curl_y, 100.0 + extra * 0.5)
# Real thumb sits at front-inner side (x=0.467, y=-0.145 -> -0.182, z=0.995 -> 0.916):
# Rotate backward around -X (pulls forward thumb back toward palm/shaft!) and slightly outward +X/curl -Y
GRIP_FINGER_QUATS["Thumb1.R"] = world_rot_to_bone_local_quat("Thumb1.R", Vector((-0.25, -0.97, 0.0)).normalized(), 32.0)
GRIP_FINGER_QUATS["Thumb2.R"] = world_rot_to_bone_local_quat("Thumb2.R", Vector((-0.35, -0.94, 0.0)).normalized(), 52.0)

# Delete temporary 18-part helper meshes
for po in part_objs:
    bpy.data.objects.remove(po, do_unlink=True)

# 5. Author crisp Boss combat animations (Euler -> Quaternion) on top of ref animations
def create_boss_action(name, keyframes_by_frame):
    if name in bpy.data.actions:
        bpy.data.actions.remove(bpy.data.actions[name])
    act = bpy.data.actions.new(name=name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for f, pose_dict in sorted(keyframes_by_frame.items()):
        bpy.context.scene.frame_set(f)
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            if pb.name in pose_dict:
                rx, ry, rz = pose_dict[pb.name]
                pb.rotation_quaternion = Euler((math.radians(rx), math.radians(ry), math.radians(rz)), "XYZ").to_quaternion()
            elif pb.name in GRIP_FINGER_QUATS:
                pb.rotation_quaternion = GRIP_FINGER_QUATS[pb.name]
            else:
                pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
            pb.keyframe_insert(data_path="rotation_quaternion", frame=f)
    # Register into NLA track so glTF exports EVERY action cleanly
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    track.strips.new(name, 1, act)
    track.mute = True
    return act

# Keep Boss right arm proudly holding the halberd forward/up
# Note: in ref rig, local +Y runs down limb, X pitches forward/back, Z rolls out/in
create_boss_action("Boss_Idle", {
    1:  {"UpperArm.R": (-22, 0, -14), "LowerArm.R": (-34, 0, 0), "UpperArm.L": (-10, 0, 12), "LowerArm.L": (-18, 0, 0), "Spine": (2, 0, 0)},
    25: {"UpperArm.R": (-28, 0, -14), "LowerArm.R": (-38, 0, 0), "UpperArm.L": (-14, 0, 14), "LowerArm.L": (-20, 0, 0), "Spine": (-2, 0, 0), "Chest": (-2, 0, 0)},
    50: {"UpperArm.R": (-22, 0, -14), "LowerArm.R": (-34, 0, 0), "UpperArm.L": (-10, 0, 12), "LowerArm.L": (-18, 0, 0), "Spine": (2, 0, 0)},
})

create_boss_action("Windup_Charge", {
    1:  {"UpperArm.R": (-28, 0, -18), "LowerArm.R": (-42, 0, 0), "Spine": (0, 0, 0)},
    18: {"UpperArm.R": (-118, -24, -36), "LowerArm.R": (-38, 0, 0), "UpperArm.L": (-55, 0, 28), "Spine": (-12, -26, 0), "Chest": (-8, -18, 0), "Head": (6, 22, 0)},
    36: {"UpperArm.R": (-124, -26, -38), "LowerArm.R": (-42, 0, 0), "UpperArm.L": (-60, 0, 30), "Spine": (-14, -28, 0), "Chest": (-10, -20, 0), "Head": (8, 24, 0)},
})

create_boss_action("Attack_Slash", {
    1:  {"UpperArm.R": (-92, -32, -48), "LowerArm.R": (-24, 0, 0), "Spine": (4, -30, 0), "Chest": (4, -24, 0)},
    10: {"UpperArm.R": (-56, 38, 28),  "LowerArm.R": (-18, 0, 0), "Spine": (10, 34, 0), "Chest": (8, 28, 0), "UpperArm.L": (22, 0, 32)},
    22: {"UpperArm.R": (-46, 48, 38),  "LowerArm.R": (-26, 0, 0), "Spine": (8, 38, 0),  "Chest": (6, 30, 0), "UpperArm.L": (20, 0, 28)},
    36: {"UpperArm.R": (-28, 0, -18),  "LowerArm.R": (-42, 0, 0), "Spine": (2, 0, 0),   "Chest": (0, 0, 0)},
})

create_boss_action("Attack_Slam", {
    1:  {"UpperArm.R": (-30, 0, -18), "LowerArm.R": (-40, 0, 0)},
    14: {"UpperArm.R": (-145, 0, -12), "LowerArm.R": (-20, 0, 0), "UpperArm.L": (-130, 0, 14), "Spine": (-16, 0, 0), "Chest": (-10, 0, 0)},
    22: {"UpperArm.R": (-18, 0, -8),   "LowerArm.R": (-12, 0, 0), "UpperArm.L": (-16, 0, 10),  "Spine": (24, 0, 0),  "Chest": (16, 0, 0), "UpperLeg.R": (-22, 0, 0), "UpperLeg.L": (-18, 0, 0)},
    38: {"UpperArm.R": (-28, 0, -18),  "LowerArm.R": (-42, 0, 0), "Spine": (2, 0, 0)},
})

create_boss_action("Boss_Stun", {
    1:  {"Spine": (18, 0, 0), "Chest": (12, 0, 0), "Head": (24, 0, 0), "UpperArm.R": (16, 0, -28), "UpperArm.L": (16, 0, 28), "UpperLeg.L": (-28, 0, 0), "UpperLeg.R": (-28, 0, 0), "LowerLeg.L": (34, 0, 0), "LowerLeg.R": (34, 0, 0)},
    28: {"Spine": (22, -6, 0), "Chest": (14, -4, 0), "Head": (28, 0, 0), "UpperArm.R": (22, 0, -32), "UpperArm.L": (22, 0, 32), "UpperLeg.L": (-30, 0, 0), "UpperLeg.R": (-30, 0, 0), "LowerLeg.L": (36, 0, 0), "LowerLeg.R": (36, 0, 0)},
    56: {"Spine": (18, 0, 0), "Chest": (12, 0, 0), "Head": (24, 0, 0), "UpperArm.R": (16, 0, -28), "UpperArm.L": (16, 0, 28), "UpperLeg.L": (-28, 0, 0), "UpperLeg.R": (-28, 0, 0), "LowerLeg.L": (34, 0, 0), "LowerLeg.R": (34, 0, 0)},
})

# Activate Boss_Idle as default exported pose
arm.animation_data.action = bpy.data.actions["Boss_Idle"]
bpy.context.scene.frame_set(1)

hero.parent = arm
arm_mod = hero.modifiers.new("Armature", type="ARMATURE")
arm_mod.object = arm

for mat in hero.data.materials:
    if mat:
        mat.use_backface_culling = False

# Export PC HQ (150K tris)
bpy.ops.export_scene.gltf(
    filepath=cfg["pc_tmp"],
    export_format="GLB",
    use_selection=False,
    export_apply=False,
    export_materials="EXPORT",
    export_animations=True,
    export_nla_strips=True,
    export_skins=True,
    export_image_format="AUTO",
)

# Decimate for Mobile (42K tris, preserving ALL semantic weights & UV seams!)
tris_pc = sum(max(0, len(p.vertices) - 2) for p in hero.data.polygons)
bpy.ops.object.select_all(action="DESELECT")
hero.select_set(True)
bpy.context.view_layer.objects.active = hero
mod = hero.modifiers.new("MobDec", type="DECIMATE")
mod.decimate_type = "COLLAPSE"
mod.ratio = max(0.05, min(1.0, 42000.0 / float(tris_pc)))
mod.use_collapse_triangulate = True
mod.delimit = {"UV"}
arm_idx = next((i for i, m in enumerate(hero.modifiers) if m.type == "ARMATURE"), None)
if arm_idx is not None:
    while hero.modifiers.find(mod.name) > arm_idx:
        bpy.ops.object.modifier_move_up(modifier=mod.name)
bpy.ops.object.modifier_apply(modifier=mod.name)
tris_mob = sum(max(0, len(p.vertices) - 2) for p in hero.data.polygons)

bpy.ops.export_scene.gltf(
    filepath=cfg["mob_tmp"],
    export_format="GLB",
    use_selection=False,
    export_apply=False,
    export_materials="EXPORT",
    export_animations=True,
    export_nla_strips=True,
    export_skins=True,
    export_image_format="AUTO",
)
print(f"[RESULT] pc_tris={tris_pc} mob_tris={tris_mob} bones={len(bone_names)} anims={len(bpy.data.actions)}")
'''

def main():
    os.makedirs(os.path.dirname(OUT_PC), exist_ok=True)
    t0 = time.time()
    with tempfile.TemporaryDirectory(prefix="wbh_bawang_") as tmp:
        pc_tmp = os.path.join(tmp, "boss_pc.glb")
        mob_tmp = os.path.join(tmp, "boss_mob.glb")
        pyf = os.path.join(tmp, "rig.py")
        with open(pyf, "w", encoding="utf-8") as f:
            f.write(BLENDER_SCRIPT)
        payload = {
            "textured": TEXTURED_BAWANG,
            "parts": PARTS_BAWANG,
            "ref_rig": REF_RIG,
            "pc_tmp": pc_tmp,
            "mob_tmp": mob_tmp,
        }
        p = subprocess.run([bda.BLENDER_EXE, "--background", "--python", pyf, "--", json.dumps(payload)],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
        if p.returncode != 0:
            print(p.stdout[-3500:])
            raise RuntimeError(f"Blender failed (rc={p.returncode})")
        for ln in p.stdout.splitlines():
            if ln.startswith(("[HERO]", "[PARTS]", "[WEIGHTS]", "[FINGERS]", "[RESULT]")):
                print(" ", ln)
        pc_tex = bda.reencode_glb_textures(pc_tmp, OUT_PC, fmt="WEBP", albedo_res=4096, other_res=2048, q=92, normal_q=92)
        mob_tex = bda.reencode_glb_textures(mob_tmp, OUT_MOB, fmt="JPEG", albedo_res=1024, other_res=1024, q=82, normal_q=88)
        print(f"[OK] boss_qiaoxi  PC={os.path.getsize(OUT_PC)/1048576:.2f}MB  MOB={os.path.getsize(OUT_MOB)/1048576:.2f}MB  pc={pc_tex}  mob={mob_tex}  ({time.time()-t0:.1f}s)")

if __name__ == "__main__":
    main()
