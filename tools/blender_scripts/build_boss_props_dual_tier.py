r"""
Build dual-tier PC HQ (WebP Q92) + Mobile (JPEG) GLBs for:
  1. 鎏金盘龙方天画戟 -> assets/models/weapons/boss_qiaoxi_halberd{,_mobile}.glb (scaled to 2.65m length, grip at origin y=0)
  2. 雕花古风宝箱     -> assets/models/props/prop_boss_treasure_chest{,_mobile}.glb (scaled to 1.32m wide, base at y=0)
"""
import json, math, os, shutil, subprocess, sys, tempfile, time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import build_dual_tier_assets as bda

MODELS_ROOT = bda.MODELS_ROOT

ITEMS = [
    {
        "id": "boss_halberd",
        "raw": r"D:\devkit\Godot\original-model\武器\武器_鎏金盘龙方天画戟_20261228.glb",
        "pc_out": os.path.join(MODELS_ROOT, "weapons", "boss_qiaoxi_halberd.glb"),
        "mob_out": os.path.join(MODELS_ROOT, "weapons", "boss_qiaoxi_halberd_mobile.glb"),
        "scale_mode": "height",
        "target_val": 2.65,
        "grip_offset_ratio": 0.30,  # pivot at 30% up shaft so Boss hand grips the shaft cleanly
        "pc_tris": 80000,
        "mob_tris": 18000,
        "pc_alb": 4096,
        "pc_oth": 2048,
        "mob_res": 1024,
    },
    {
        "id": "boss_chest",
        "raw": r"D:\devkit\Godot\original-model\道具\道具_雕花古风宝箱_20261228.glb",
        "pc_out": os.path.join(MODELS_ROOT, "props", "prop_boss_treasure_chest.glb"),
        "mob_out": os.path.join(MODELS_ROOT, "props", "prop_boss_treasure_chest_mobile.glb"),
        "scale_mode": "width",
        "target_val": 1.32,
        "grip_offset_ratio": 0.0,   # base sits flush on y=0
        "pc_tris": 100000,
        "mob_tris": 20000,
        "pc_alb": 4096,
        "pc_oth": 2048,
        "mob_res": 1024,
    },
]

BLENDER_SCRIPT = r'''
import bpy, json, math, sys
from mathutils import Vector

cfg = json.loads(sys.argv[sys.argv.index("--") + 1])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=cfg["raw"])

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")
for o in meshes: o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.active_object

def vbox(o):
    mn = Vector((math.inf,)*3); mx = Vector((-math.inf,)*3)
    mw = o.matrix_world
    for v in o.data.vertices:
        wc = mw @ v.co
        mn.x, mn.y, mn.z = min(mn.x, wc.x), min(mn.y, wc.y), min(mn.z, wc.z)
        mx.x, mx.y, mx.z = max(mx.x, wc.x), max(mx.y, wc.y), max(mx.z, wc.z)
    return mn, mx

mn, mx = vbox(obj)
sz = mx - mn
if cfg["scale_mode"] == "height":
    s = cfg["target_val"] / max(1e-6, sz.z)
else:
    s = cfg["target_val"] / max(1e-6, max(sz.x, sz.y))
obj.scale = (s, s, s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

mn, mx = vbox(obj)
sz = mx - mn
cx = 0.5 * (mn.x + mx.x)
cy = 0.5 * (mn.y + mx.y)
pivot_z = mn.z + sz.z * float(cfg["grip_offset_ratio"])
obj.location = Vector((-cx, -cy, -pivot_z))
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

for mat in obj.data.materials:
    if mat: mat.use_backface_culling = False
for o in list(bpy.context.scene.objects):
    if o != obj and o.type == "EMPTY":
        bpy.data.objects.remove(o, do_unlink=True)

def decimate_and_export(target_tris, out_path):
    cur = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
    if cur > target_tris:
        mod = obj.modifiers.new("UVSafeDec", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = max(0.005, min(1.0, float(target_tris) / float(cur)))
        mod.use_collapse_triangulate = True
        mod.delimit = {"UV"}
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    after = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
    bpy.ops.export_scene.gltf(filepath=out_path, export_format="GLB", export_apply=True, export_materials="EXPORT", export_animations=False)
    return cur, after

c1, a1 = decimate_and_export(int(cfg["pc_tris"]), cfg["pc_tmp"])
c2, a2 = decimate_and_export(int(cfg["mob_tris"]), cfg["mob_tmp"])
print(f"[RESULT] pc={c1}->{a1} mob={c2}->{a2}")
'''

def main():
    with tempfile.TemporaryDirectory(prefix="wbh_props_") as tmp:
        for it in ITEMS:
            t0 = time.time()
            os.makedirs(os.path.dirname(it["pc_out"]), exist_ok=True)
            pc_tmp = os.path.join(tmp, it["id"] + "_pc.glb")
            mob_tmp = os.path.join(tmp, it["id"] + "_mob.glb")
            pyf = os.path.join(tmp, it["id"] + ".py")
            with open(pyf, "w", encoding="utf-8") as f:
                f.write(BLENDER_SCRIPT)
            payload = dict(it, pc_tmp=pc_tmp, mob_tmp=mob_tmp)
            p = subprocess.run([bda.BLENDER_EXE, "--background", "--python", pyf, "--", json.dumps(payload)],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
            if p.returncode != 0:
                print(p.stdout[-2500:])
                raise RuntimeError(f"Blender failed for {it['id']}")
            res = next((ln for ln in p.stdout.splitlines() if ln.startswith("[RESULT]")), "")
            pc_tex = bda.reencode_glb_textures(pc_tmp, it["pc_out"], fmt="WEBP", albedo_res=it["pc_alb"], other_res=it["pc_oth"], q=92, normal_q=92)
            mob_tex = bda.reencode_glb_textures(mob_tmp, it["mob_out"], fmt="JPEG", albedo_res=it["mob_res"], other_res=it["mob_res"], q=82, normal_q=88)
            print(f"[OK] {it['id']:14s} PC={os.path.getsize(it['pc_out'])/1048576:5.2f}MB MOB={os.path.getsize(it['mob_out'])/1048576:4.2f}MB  {res}  pc_tex={pc_tex}  mob_tex={mob_tex}  ({time.time()-t0:.1f}s)")

if __name__ == "__main__":
    main()
