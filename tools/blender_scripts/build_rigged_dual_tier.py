r"""
《归乡 way-back-home》Scheme 2：4 名主角/戏曲角色双端高保真构建脚本

1. 静态戏曲名角（原现役 GLB 为 bones=0 静态网格，零绑骨风险）：
   - npc_opera_huadan.glb   (虞姬)  150K tris + 4K Albedo / 2K Normal+ORM WebP Q92
   - npc_opera_xiaosheng.glb (霸王) 150K tris + 4K Albedo / 2K Normal+ORM WebP Q92（同时为桥西 BOSS 模型）
2. 20 骨绑骨可操控角色（复用现役已验证骨架、全部 6 套动画、精确头身拆分与顶点权重迁移）：
   - protagonist_xiaoying.glb (小樱)  110K tris + 4K Albedo / 2K Normal+ORM WebP Q92；mobile 档压掉未压缩 1K PNG
   - npc_kunkun_basketball.glb (坤坤) 110K tris + 4K Albedo / 2K Normal+ORM WebP Q92；mobile 档压掉未压缩 1K PNG

用法：
  & "D:\devkit\Python\Python312\python.exe" -u tools/blender_scripts/build_rigged_dual_tier.py
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import build_dual_tier_assets as bda

MODELS_ROOT = bda.MODELS_ROOT
RAW_TRIPO_ROOT = bda.RAW_TRIPO_ROOT

OPERA_STATIC_ITEMS = [
    {
        "id": "opera_huadan",
        "raw": r"D:\devkit\Godot\original-model\角色\戏曲\角色_戏曲_虞姬_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "npcs", "npc_opera_huadan.glb"),
        "pc_tris": 150000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "opera_xiaosheng",
        "raw": r"D:\devkit\Godot\original-model\角色\戏曲\角色_戏曲_霸王_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "npcs", "npc_opera_xiaosheng.glb"),
        "pc_tris": 150000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
]

RIGGED_CHAR_ITEMS = [
    {
        "id": "xiaoying",
        "raw": os.path.join(RAW_TRIPO_ROOT, "characters", "protagonist_xiaoying.glb"),
        "active": os.path.join(MODELS_ROOT, "characters", "protagonist_xiaoying.glb"),
        "pc_tris": 110000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "kunkun",
        "raw": os.path.join(RAW_TRIPO_ROOT, "characters", "npc_kunkun_basketball.glb"),
        "active": os.path.join(MODELS_ROOT, "npcs", "npc_kunkun_basketball.glb"),
        "pc_tris": 110000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
]


BLENDER_RIG_TRANSFER_SCRIPT = r'''
import bpy, json, math, os, sys
from mathutils import Vector

cfg = json.loads(sys.argv[sys.argv.index("--") + 1])
ref_path = cfg["ref"]
raw_path = cfg["raw"]
tmp_out = cfg["tmp_out"]
target_tris = int(cfg["pc_tris"])
t_bmin = cfg["target_bmin"]
t_bmax = cfg["target_bmax"]

bpy.ops.wm.read_factory_settings(use_empty=True)

# 1. Import verified active rigged GLB (keeps exact 20-bone Armature, 6 anims, weights & head/body split)
bpy.ops.import_scene.gltf(filepath=ref_path)
ref_arm = next((o for o in bpy.context.scene.objects if o.type == "ARMATURE"), None)
ref_meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
if ref_arm is None or not ref_meshes:
    raise RuntimeError("Missing armature or meshes in ref: " + ref_path)

# Reset armature to rest pose briefly for exact spatial weight transfer
prev_action = ref_arm.animation_data.action if ref_arm.animation_data else None
if ref_arm.animation_data:
    ref_arm.animation_data.action = None
for pb in ref_arm.pose.bones:
    pb.matrix_basis.identity()
bpy.context.view_layer.update()

def world_bbox(o):
    mn = Vector((math.inf, math.inf, math.inf))
    mx = Vector((-math.inf, -math.inf, -math.inf))
    mw = o.matrix_world
    for v in o.data.vertices:
        wc = mw @ v.co
        mn.x, mn.y, mn.z = min(mn.x, wc.x), min(mn.y, wc.y), min(mn.z, wc.z)
        mx.x, mx.y, mx.z = max(mx.x, wc.x), max(mx.y, wc.y), max(mx.z, wc.z)
    return mn, mx

# Identify ref head vs ref body (higher max_z smaller mesh = Head)
ref_info = []
for rm in ref_meshes:
    mn, mx = world_bbox(rm)
    tris = sum(max(0, len(p.vertices) - 2) for p in rm.data.polygons)
    ref_info.append((mx.z, tris, rm, mn))
ref_info.sort(key=lambda x: (x[0], -x[1]), reverse=True)

if len(ref_info) >= 2:
    ref_head = ref_info[0][2]
    ref_body = ref_info[1][2]
    neck_z = ref_info[0][3].z
    # Ensure we actually picked the higher part
    h_mn, _ = world_bbox(ref_head)
    b_mn, b_mx = world_bbox(ref_body)
    if h_mn.z < b_mn.z:
        ref_head, ref_body = ref_body, ref_head
        h_mn, _ = world_bbox(ref_head)
    neck_z = h_mn.z
else:
    ref_head = None
    ref_body = ref_info[0][2]
    neck_z = None

# Overall ref bbox in Blender space
r_all_mn = Vector((math.inf, math.inf, math.inf))
r_all_mx = Vector((-math.inf, -math.inf, -math.inf))
for rm in ref_meshes:
    mn, mx = world_bbox(rm)
    for i in range(3):
        r_all_mn[i] = min(r_all_mn[i], mn[i])
        r_all_mx[i] = max(r_all_mx[i], mx[i])

# 2. Import raw 2M-tri GLB
existing = set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=raw_path)
new_objs = [o for o in bpy.context.scene.objects if o not in existing]
raw_meshes = [o for o in new_objs if o.type == "MESH"]
if not raw_meshes:
    raise RuntimeError("No meshes in raw: " + raw_path)

bpy.ops.object.select_all(action="DESELECT")
for o in raw_meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = raw_meshes[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(raw_meshes) > 1:
    bpy.ops.object.join()
hq = bpy.context.active_object

# Delete any stray empties brought in from raw
for o in new_objs:
    if o != hq and o.name in bpy.data.objects and o.type == "EMPTY":
        bpy.data.objects.remove(o, do_unlink=True)

# 3. Align raw mesh strictly to reference rest-pose vertex bbox (using exact glTF target bbox guard)
bpy.context.view_layer.update()
r_all_mn, r_all_mx = Vector((t_bmin[0], -t_bmax[2], t_bmin[1])), Vector((t_bmax[0], -t_bmin[2], t_bmax[1]))
rsz = r_all_mx - r_all_mn
hmn, hmx = world_bbox(hq)
hsz = hmx - hmn
s = rsz.z / max(1e-6, hsz.z)
hq.scale = (s, s, s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

hmn, hmx = world_bbox(hq)
dx = 0.5 * (r_all_mn.x + r_all_mx.x) - 0.5 * (hmn.x + hmx.x)
dy = 0.5 * (r_all_mn.y + r_all_mx.y) - 0.5 * (hmn.y + hmx.y)
dz = r_all_mn.z - hmn.z
hq.location = Vector((dx, dy, dz))
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
hmn, hmx = world_bbox(hq)
print(f"[ALIGN] ref_z=[{r_all_mn.z:.4f},{r_all_mx.z:.4f}] hq_z=[{hmn.z:.4f},{hmx.z:.4f}] ref_sz={[round(x,3) for x in rsz]} hq_sz={[round(x,3) for x in (hmx-hmn)]}")
assert abs((hmx.z - hmn.z) - rsz.z) < 0.01, f"Height mismatch after align: {hmx.z-hmn.z} vs {rsz.z}"
assert abs(hmn.z - r_all_mn.z) < 0.01, f"Min Z mismatch after align: {hmn.z} vs {r_all_mn.z}"

# 4. UV-safe DECIMATE (NO remove_doubles!)
tris_before = sum(max(0, len(p.vertices) - 2) for p in hq.data.polygons)
if tris_before > target_tris:
    ratio = max(0.015, min(1.0, float(target_tris) / float(tris_before)))
    mod = hq.modifiers.new("HQDecimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    mod.delimit = {"UV"}
    bpy.ops.object.select_all(action="DESELECT")
    hq.select_set(True)
    bpy.context.view_layer.objects.active = hq
    bpy.ops.object.modifier_apply(modifier=mod.name)

tris_after = sum(max(0, len(p.vertices) - 2) for p in hq.data.polygons)

for mat in hq.data.materials:
    if mat is not None:
        mat.use_backface_culling = False

# 5. Split Head & Body at exact neck_z to preserve 1P head hiding & clean per-part weights
parts = []
if ref_head is not None and neck_z is not None:
    bpy.ops.object.select_all(action="DESELECT")
    hq.select_set(True)
    bpy.context.view_layer.objects.active = hq
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    head_polys = 0
    for poly in hq.data.polygons:
        if (hq.matrix_world @ poly.center).z > neck_z:
            poly.select = True
            head_polys += 1
    if 0 < head_polys < len(hq.data.polygons):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.separate(type="SELECTED")
        bpy.ops.object.mode_set(mode="OBJECT")
        sel = [o for o in bpy.context.selected_objects if o.type == "MESH"]
        for p in sel:
            p_mn, p_mx = world_bbox(p)
            if p_mx.z > neck_z + 0.05 and p_mn.z >= neck_z - 0.12:
                p.name = "SM_Char_Head"
                parts.append((p, ref_head))
            else:
                p.name = "SM_Char_Body"
                parts.append((p, ref_body))
    else:
        hq.name = "SM_Char_Body"
        parts.append((hq, ref_body))
else:
    hq.name = "SM_Char_Body"
    parts.append((hq, ref_body))

# 6. Transfer exact 20-bone vertex group weights from ref_head / ref_body
bone_names = [b.name for b in ref_arm.data.bones]
bone_mids = {
    b.name: 0.5 * ((ref_arm.matrix_world @ b.head_local) + (ref_arm.matrix_world @ b.tail_local))
    for b in ref_arm.data.bones
}

for dest, src_ref in parts:
    for bn in bone_names:
        if bn not in dest.vertex_groups:
            dest.vertex_groups.new(name=bn)

    bpy.ops.object.select_all(action="DESELECT")
    dest.select_set(True)
    bpy.context.view_layer.objects.active = dest

    dt = dest.modifiers.new("WeightTransfer", type="DATA_TRANSFER")
    dt.object = src_ref
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    dt.layers_vgroup_select_src = "ALL"
    dt.layers_vgroup_select_dst = "NAME"
    dt.mix_mode = "REPLACE"
    bpy.ops.object.modifier_apply(modifier=dt.name)

    # Guarantee zero unweighted vertices (fallback nearest bone)
    fallback_fixed = 0
    for v in dest.data.vertices:
        total_w = sum(g.weight for g in v.groups)
        if total_w <= 1e-5:
            wc = dest.matrix_world @ v.co
            best_b = min(bone_names, key=lambda bn: (wc - bone_mids[bn]).length_squared)
            dest.vertex_groups[best_b].add([v.index], 1.0, "REPLACE")
            fallback_fixed += 1

    # Limit to 4 influences and normalize per vertex for GPU skinning stability
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.object.vertex_group_limit_total(limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    dest.parent = ref_arm
    arm_mod = dest.modifiers.new("Armature", type="ARMATURE")
    arm_mod.object = ref_arm
    print(f"[PART] {dest.name} <- {src_ref.name} fallback_fixed={fallback_fixed} tris={sum(max(0,len(p.vertices)-2) for p in dest.data.polygons)}")

# 7. Delete reference meshes & stray non-armature helpers, then restore clean mesh names
for rm in ref_meshes:
    if rm.name in bpy.data.objects:
        bpy.data.objects.remove(rm, do_unlink=True)
for dest, _ in parts:
    if "head" in dest.name.lower():
        dest.name = "SM_Char_Head"
    else:
        dest.name = "SM_Char_Body"
for o in list(bpy.data.objects):
    if o.type == "MESH" and "icosphere" in o.name.lower():
        bpy.data.objects.remove(o, do_unlink=True)

# 8. Restore Idle action as default pose for clean export
if ref_arm.animation_data is not None:
    idle_act = next((a for a in bpy.data.actions if a.name.lower() == "idle"), prev_action)
    ref_arm.animation_data.action = idle_act
    bpy.context.scene.frame_set(1)
bpy.context.view_layer.update()

anims = [a.name for a in bpy.data.actions]
bpy.ops.export_scene.gltf(
    filepath=tmp_out,
    export_format="GLB",
    use_selection=False,
    export_apply=False,
    export_materials="EXPORT",
    export_animations=True,
    export_nla_strips=True,
    export_skins=True,
    export_image_format="AUTO",
)
print(f"[RESULT] tris={tris_before}->{tris_after} bones={len(bone_names)} anims={len(anims)} neck_z={neck_z}")
'''


def process_rigged_char(item, tmp_dir):
    aid = item["id"]
    raw_path = item["raw"]
    active_path = item["active"]
    mobile_path = active_path[:-4] + "_mobile.glb"
    t0 = time.time()

    # Backup original active rigged GLB to *_mobile.glb and compress its uncompressed 1K PNGs -> JPEG
    if not os.path.exists(mobile_path):
        shutil.copy2(active_path, mobile_path)
        tmp_mob = mobile_path + ".tmp.glb"
        mob_tex = bda.reencode_glb_textures(mobile_path, tmp_mob, fmt="JPEG", albedo_res=1024, other_res=1024, q=82, normal_q=88)
        os.replace(tmp_mob, mobile_path)
        print(f"[BACKUP+OPT] {os.path.basename(mobile_path)} ({os.path.getsize(mobile_path)/1048576:.2f} MB) {mob_tex}")

    t_bmin, t_bmax = bda.read_glb_bbox(mobile_path)
    tmp_glb = os.path.join(tmp_dir, f"{aid}_rig_pc.glb")
    payload = {
        "ref": mobile_path,
        "raw": raw_path,
        "tmp_out": tmp_glb,
        "pc_tris": item["pc_tris"],
        "target_bmin": t_bmin,
        "target_bmax": t_bmax,
    }
    py_path = os.path.join(tmp_dir, f"job_{aid}.py")
    with open(py_path, "w", encoding="utf-8") as f:
        f.write(BLENDER_RIG_TRANSFER_SCRIPT)
    proc = subprocess.run(
        [bda.BLENDER_EXE, "--background", "--python", py_path, "--", json.dumps(payload)],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        print(proc.stdout[-3000:])
        raise RuntimeError(f"Blender failed for {aid} (rc={proc.returncode})")
    for ln in proc.stdout.splitlines():
        if ln.startswith("[PART]") or ln.startswith("[RESULT]"):
            print(" ", ln)

    tex_summary = bda.reencode_glb_textures(
        tmp_glb,
        active_path,
        fmt="WEBP",
        albedo_res=item["albedo_res"],
        other_res=item["other_res"],
        q=item["webp_q"],
        normal_q=item["webp_q"],
    )
    os.remove(tmp_glb)

    pc_mb = os.path.getsize(active_path) / 1048576.0
    mob_mb = os.path.getsize(mobile_path) / 1048576.0
    print(f"[OK] {aid:16s} PC={pc_mb:5.2f}MB  MOB={mob_mb:4.2f}MB  {tex_summary}  ({time.time()-t0:.1f}s)")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", default="")
    args = parser.parse_args()
    filters = [s.strip().lower() for s in args.only.split(",") if s.strip()]
    def match(aid):
        return not filters or any(f in aid.lower() for f in filters)

    with tempfile.TemporaryDirectory(prefix="wbh_rigged_") as tmp_dir:
        for item in OPERA_STATIC_ITEMS:
            if match(item["id"]):
                bda.process_static(item, tmp_dir)
        for item in RIGGED_CHAR_ITEMS:
            if match(item["id"]):
                process_rigged_char(item, tmp_dir)


if __name__ == "__main__":
    main()
