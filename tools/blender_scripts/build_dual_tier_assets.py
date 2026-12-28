r"""
《归乡 way-back-home》双端资产批量构建脚本（PC 高保真 WebP + 手机轻量档）

包含两种模式：
  1. static_upgrade：将原始母模 (original-model 或 assets/raw_tripo) 重烘为 PC 高保真版
     （焊缝防破洞 + 精模减面 + 精确对齐原 active bbox + 按贴图槽位导出 4K/2K WebP Q92），
     并自动将旧版轻量 .glb 备份保留为同名 *_mobile.glb。
  2. mobile_rigged：为现役超大绑骨主角 (.glb) 生成保留骨骼权重与全部动画的手机轻量档
     (*_mobile.glb, ~26K tris + 1K JPEG)，不改动原 PC 版文件。

用法：
  & "D:\devkit\Python\Python312\python.exe" tools/blender_scripts/build_dual_tier_assets.py --mode all
  & "D:\devkit\Python\Python312\python.exe" tools/blender_scripts/build_dual_tier_assets.py --only opera_stage
  & "D:\devkit\Python\Python312\python.exe" tools/blender_scripts/build_dual_tier_assets.py --mode mobile_rigged
"""

import argparse
import io
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from PIL import Image

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODELS_ROOT = os.path.join(PROJECT_ROOT, "assets", "models")
RAW_TRIPO_ROOT = os.path.join(PROJECT_ROOT, "assets", "raw_tripo")
BLENDER_EXE = r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"

STATIC_ASSETS = [
    {
        "id": "opera_stage",
        "raw": r"D:\devkit\Godot\original-model\建筑\建筑_古戏台_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "buildings", "bldg_opera_stage_2008.glb"),
        "pc_tris": 240000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "tian_hall",
        "raw": r"D:\devkit\Godot\original-model\建筑\建筑_田氏宗祠_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "buildings", "bldg_tian_ancestral_hall.glb"),
        "pc_tris": 240000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "police_station",
        "raw": r"D:\devkit\Godot\original-model\建筑\建筑_乡镇派出所_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "buildings", "bldg_police_station_2026.glb"),
        "pc_tris": 180000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "li_shizhen",
        "raw": r"D:\devkit\Godot\original-model\建筑\建筑_古人铜像纪念碑_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "props", "statue_li_shizhen.glb"),
        "pc_tris": 160000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "motorcycle",
        "raw": os.path.join(RAW_TRIPO_ROOT, "vehicles", "veh_motorcycle_2008.glb"),
        "active": os.path.join(MODELS_ROOT, "vehicles", "veh_motorcycle_2008.glb"),
        "pc_tris": 90000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "bicycle",
        "raw": os.path.join(RAW_TRIPO_ROOT, "vehicles", "veh_bicycle_2008.glb"),
        "active": os.path.join(MODELS_ROOT, "vehicles", "veh_bicycle_2008.glb"),
        "pc_tris": 90000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "school_car",
        "raw": os.path.join(RAW_TRIPO_ROOT, "vehicles", "veh_driving_school_car_2026.glb"),
        "active": os.path.join(MODELS_ROOT, "vehicles", "veh_driving_school_car_2026.glb"),
        "pc_tris": 80000,
        "albedo_res": 4096,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "opera_chair",
        "raw": r"D:\devkit\Godot\original-model\道具\道具_戏台官帽雕花椅_20261226.glb",
        "active": os.path.join(MODELS_ROOT, "props", "prop_opera_chair.glb"),
        "pc_tris": 48000,
        "albedo_res": 2048,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "bbq_stall",
        "raw": os.path.join(RAW_TRIPO_ROOT, "props", "prop_bbq_stall_2008.glb"),
        "active": os.path.join(MODELS_ROOT, "props", "prop_bbq_stall_2008.glb"),
        "pc_tris": 48000,
        "albedo_res": 2048,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "pingpong_table",
        "raw": os.path.join(RAW_TRIPO_ROOT, "props", "prop_pingpong_table_concrete.glb"),
        "active": os.path.join(MODELS_ROOT, "props", "prop_pingpong_table_concrete.glb"),
        "pc_tris": 48000,
        "albedo_res": 2048,
        "other_res": 2048,
        "webp_q": 92,
    },
    {
        "id": "nightmarket_table",
        "raw": os.path.join(RAW_TRIPO_ROOT, "props", "prop_nightmarket_table_set.glb"),
        "active": os.path.join(MODELS_ROOT, "props", "prop_nightmarket_table_set.glb"),
        "pc_tris": 48000,
        "albedo_res": 2048,
        "other_res": 2048,
        "webp_q": 92,
    },
]

RIGGED_MOBILE_ASSETS = [
    {
        "id": "protagonist_2008_mobile",
        "src": os.path.join(MODELS_ROOT, "characters", "protagonist_custom_2008.glb"),
        "dst": os.path.join(MODELS_ROOT, "characters", "protagonist_custom_2008_mobile.glb"),
        "target_tris": 26000,
        "tex_res": 1024,
        "jpeg_q": 82,
        "normal_q": 88,
    },
    {
        "id": "protagonist_2026_mobile",
        "src": os.path.join(MODELS_ROOT, "characters", "protagonist_custom_2026.glb"),
        "dst": os.path.join(MODELS_ROOT, "characters", "protagonist_custom_2026_mobile.glb"),
        "target_tris": 26000,
        "tex_res": 1024,
        "jpeg_q": 82,
        "normal_q": 88,
    },
]


def read_glb_bbox(path):
    with open(path, "rb") as f:
        f.read(12)
        clen, _ = struct.unpack("<II", f.read(8))
        gltf = json.loads(f.read(clen).decode("utf-8"))
    acc = gltf["accessors"]
    bmin = [1e9, 1e9, 1e9]
    bmax = [-1e9, -1e9, -1e9]
    for m in gltf.get("meshes", []):
        for p in m.get("primitives", []):
            a = acc[p["attributes"]["POSITION"]]
            if "min" in a and "max" in a:
                for i in range(3):
                    bmin[i] = min(bmin[i], float(a["min"][i]))
                    bmax[i] = max(bmax[i], float(a["max"][i]))
    return bmin, bmax


def read_glb(path):
    with open(path, "rb") as f:
        magic, ver, _ = struct.unpack("<III", f.read(12))
        assert magic == 0x46546C67, f"Invalid GLB: {path}"
        clen, ctype = struct.unpack("<II", f.read(8))
        assert ctype == 0x4E4F534A
        gltf = json.loads(f.read(clen).decode("utf-8"))
        blen, btype = struct.unpack("<II", f.read(8))
        assert btype == 0x004E4942
        bin_data = f.read(blen)
    return gltf, bin_data


def write_glb(path, gltf, bin_bytes):
    json_bytes = json.dumps(gltf, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    j_pad = (4 - (len(json_bytes) % 4)) % 4
    json_bytes += b" " * j_pad
    b_pad = (4 - (len(bin_bytes) % 4)) % 4
    bin_bytes += b"\x00" * b_pad
    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total_len))
        f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        f.write(json_bytes)
        f.write(struct.pack("<II", len(bin_bytes), 0x004E4942))
        f.write(bin_bytes)


def detect_texture_roles(gltf):
    """Map image index -> role ('albedo', 'normal', 'orm')"""
    textures = gltf.get("textures", [])
    roles = {}

    def _img_idx(tex_idx):
        if tex_idx is None or tex_idx >= len(textures):
            return None
        t = textures[tex_idx]
        if "source" in t:
            return t["source"]
        ext = t.get("extensions", {}).get("EXT_texture_webp", {})
        return ext.get("source")

    for mat in gltf.get("materials", []):
        pbr = mat.get("pbrMetallicRoughness", {})
        if "baseColorTexture" in pbr:
            ii = _img_idx(pbr["baseColorTexture"].get("index"))
            if ii is not None:
                roles[ii] = "albedo"
        if "metallicRoughnessTexture" in pbr:
            ii = _img_idx(pbr["metallicRoughnessTexture"].get("index"))
            if ii is not None:
                roles.setdefault(ii, "orm")
        if "normalTexture" in mat:
            ii = _img_idx(mat["normalTexture"].get("index"))
            if ii is not None:
                roles.setdefault(ii, "normal")
        if "occlusionTexture" in mat:
            ii = _img_idx(mat["occlusionTexture"].get("index"))
            if ii is not None:
                roles.setdefault(ii, "orm")
    return roles


def reencode_glb_textures(src_glb, dst_glb, fmt="WEBP", albedo_res=4096, other_res=2048, q=92, normal_q=92):
    gltf, bin_data = read_glb(src_glb)
    roles = detect_texture_roles(gltf)
    bvs = gltf.get("bufferViews", [])
    images = gltf.get("images", [])
    if not images:
        shutil.copy2(src_glb, dst_glb)
        return []

    img_bv_set = {im["bufferView"] for im in images if "bufferView" in im}
    new_bin = bytearray()
    bv_remap = {}

    # Preserve non-image bufferViews verbatim
    for i, bv in enumerate(bvs):
        if i in img_bv_set:
            continue
        off = bv.get("byteOffset", 0)
        length = bv["byteLength"]
        pad = (4 - (len(new_bin) % 4)) % 4
        if pad:
            new_bin.extend(b"\x00" * pad)
        new_off = len(new_bin)
        new_bin.extend(bin_data[off : off + length])
        bv_new = dict(bv)
        bv_new["byteOffset"] = new_off
        bv_remap[i] = bv_new

    summary = []
    for idx, im in enumerate(images):
        bv_i = im["bufferView"]
        bv = bvs[bv_i]
        off = bv.get("byteOffset", 0)
        raw = bin_data[off : off + bv["byteLength"]]
        role = roles.get(idx, "albedo")
        target_res = albedo_res if role == "albedo" else other_res

        pil = Image.open(io.BytesIO(raw))
        has_alpha = pil.mode in ("RGBA", "LA") or ("transparency" in pil.info)
        if fmt == "JPEG":
            pil = pil.convert("RGB")
        else:
            pil = pil.convert("RGBA" if has_alpha else "RGB")

        w, h = pil.size
        if max(w, h) > target_res:
            scale = target_res / float(max(w, h))
            nw = max(64, int(round(w * scale)))
            nh = max(64, int(round(h * scale)))
            pil = pil.resize((nw, nh), Image.Resampling.LANCZOS)

        buf = io.BytesIO()
        if fmt == "WEBP":
            quality = q if role != "normal" else normal_q
            pil.save(buf, format="WEBP", quality=quality, method=4)
            im["mimeType"] = "image/webp"
        elif fmt == "JPEG":
            quality = q if role != "normal" else normal_q
            pil.save(buf, format="JPEG", quality=quality, optimize=True)
            im["mimeType"] = "image/jpeg"
        else:
            raise ValueError(f"Unsupported fmt: {fmt}")

        enc = buf.getvalue()
        pad = (4 - (len(new_bin) % 4)) % 4
        if pad:
            new_bin.extend(b"\x00" * pad)
        new_off = len(new_bin)
        new_bin.extend(enc)
        bv_new = {"buffer": 0, "byteOffset": new_off, "byteLength": len(enc)}
        bv_remap[bv_i] = bv_new
        summary.append(f"{role}:{pil.size[0]}x{pil.size[1]} {fmt} {len(enc)/1048576:.2f}MB")

    gltf["bufferViews"] = [bv_remap[i] for i in range(len(bvs))]
    gltf["buffers"][0]["byteLength"] = len(new_bin)

    if fmt == "WEBP":
        ext_used = gltf.setdefault("extensionsUsed", [])
        if "EXT_texture_webp" not in ext_used:
            ext_used.append("EXT_texture_webp")
        ext_req = gltf.setdefault("extensionsRequired", [])
        if "EXT_texture_webp" not in ext_req:
            ext_req.append("EXT_texture_webp")
        for tex in gltf.get("textures", []):
            src_idx = tex.pop("source", None)
            if src_idx is None:
                src_idx = tex.get("extensions", {}).get("EXT_texture_webp", {}).get("source")
            if src_idx is not None:
                tex.setdefault("extensions", {})["EXT_texture_webp"] = {"source": src_idx}

    write_glb(dst_glb, gltf, bytes(new_bin))
    return summary


BLENDER_STATIC_SCRIPT = r'''
import bmesh, bpy, json, math, os, sys
from mathutils import Vector

cfg = json.loads(sys.argv[sys.argv.index("--") + 1])
src_path = cfg["src"]
tmp_out = cfg["tmp_out"]
target_tris = int(cfg["pc_tris"])
t_bmin = cfg["target_bmin"]
t_bmax = cfg["target_bmax"]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src_path)

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
if not meshes:
    raise RuntimeError("No meshes found in " + src_path)

bpy.ops.object.select_all(action="DESELECT")
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
obj = bpy.context.active_object

def world_bbox(o):
    mn = Vector((math.inf, math.inf, math.inf))
    mx = Vector((-math.inf, -math.inf, -math.inf))
    for c in o.bound_box:
        wc = o.matrix_world @ Vector(c)
        mn.x, mn.y, mn.z = min(mn.x, wc.x), min(mn.y, wc.y), min(mn.z, wc.z)
        mx.x, mx.y, mx.z = max(mx.x, wc.x), max(mx.y, wc.y), max(mx.z, wc.z)
    return mn, mx

# Match exact target glTF Y-up bbox in Blender Z-up space:
# glTF (x, y, z) == Blender (x, z, -y)
rmn, rmx = world_bbox(obj)
rsz = rmx - rmn
target_gx = t_bmax[0] - t_bmin[0]
target_gy = t_bmax[1] - t_bmin[1]
target_gz = t_bmax[2] - t_bmin[2]
sx = target_gx / max(1e-6, rsz.x)
sy = target_gz / max(1e-6, rsz.y)
sz = target_gy / max(1e-6, rsz.z)
uniform_s = (sx + sy + sz) / 3.0
obj.scale = (uniform_s, uniform_s, uniform_s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# Re-align exact center X/Y and min Z
rmn, rmx = world_bbox(obj)
target_bx_center = 0.5 * (t_bmin[0] + t_bmax[0])
target_by_center = -0.5 * (t_bmin[2] + t_bmax[2])
target_bz_min = t_bmin[1]
cur_bx_center = 0.5 * (rmn.x + rmx.x)
cur_by_center = 0.5 * (rmn.y + rmx.y)
obj.location = Vector((target_bx_center - cur_bx_center, target_by_center - cur_by_center, target_bz_min - rmn.z))
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# NOTE: Do NOT call remove_doubles across UV seams — preserve UV boundaries so
# high-contrast calligraphy plaques, couplets, and window panes stay razor-sharp.
tris_before = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
if tris_before > target_tris:
    ratio = max(0.01, min(1.0, float(target_tris) / float(tris_before)))
    mod = obj.modifiers.new("HQDecimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    mod.delimit = {"UV"}
    bpy.ops.object.modifier_apply(modifier=mod.name)

tris_after = sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)

# Double-sided rendering to prevent thin AI sheets culling in Godot
for mat in obj.data.materials:
    if mat is not None:
        mat.use_backface_culling = False

# Remove stray empty parents
for o in list(bpy.context.scene.objects):
    if o != obj and o.type == "EMPTY":
        bpy.data.objects.remove(o, do_unlink=True)

bpy.ops.export_scene.gltf(
    filepath=tmp_out,
    export_format="GLB",
    use_selection=False,
    export_apply=True,
    export_materials="EXPORT",
    export_animations=False,
    export_image_format="AUTO",
)
print(f"[RESULT] tris={tris_before}->{tris_after}")
'''


BLENDER_RIGGED_MOBILE_SCRIPT = r'''
import bpy, json, os, sys

cfg = json.loads(sys.argv[sys.argv.index("--") + 1])
src_path = cfg["src"]
tmp_out = cfg["tmp_out"]
target_tris = int(cfg["target_tris"])

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src_path)

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
total_tris = sum(sum(max(0, len(p.vertices) - 2) for p in o.data.polygons) for o in meshes)
if total_tris > target_tris and total_tris > 0:
    ratio = max(0.12, min(1.0, float(target_tris) / float(total_tris)))
    for o in meshes:
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        mod = o.modifiers.new("MobileDecimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        # Move decimate ABOVE armature modifier so weights/skin stay valid
        arm_idx = next((i for i, m in enumerate(o.modifiers) if m.type == "ARMATURE"), None)
        if arm_idx is not None:
            while o.modifiers.find(mod.name) > arm_idx:
                bpy.ops.object.modifier_move_up(modifier=mod.name)
        bpy.ops.object.modifier_apply(modifier=mod.name)

tris_after = sum(sum(max(0, len(p.vertices) - 2) for p in o.data.polygons) for o in meshes)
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
print(f"[RESULT] tris={total_tris}->{tris_after} anims={len(anims)}")
'''


def run_blender_inline(script_code, payload, tmp_dir, tag):
    py_path = os.path.join(tmp_dir, f"job_{tag}.py")
    with open(py_path, "w", encoding="utf-8") as f:
        f.write(script_code)
    cmd = [BLENDER_EXE, "--background", "--python", py_path, "--", json.dumps(payload)]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0:
        print(proc.stdout[-2500:])
        raise RuntimeError(f"Blender failed for {tag} (rc={proc.returncode})")
    for line in proc.stdout.splitlines():
        if line.startswith("[RESULT]"):
            return line
    return ""


def process_static(item, tmp_dir, dry_run=False):
    aid = item["id"]
    raw_path = item["raw"]
    active_path = item["active"]
    mobile_path = active_path[:-4] + "_mobile.glb"
    if not os.path.exists(raw_path):
        print(f"[SKIP] {aid}: raw missing: {raw_path}")
        return None
    if not os.path.exists(active_path) and not os.path.exists(mobile_path):
        print(f"[SKIP] {aid}: active & mobile both missing")
        return None

    if dry_run:
        print(f"[DRY] static {aid}: {os.path.basename(raw_path)} -> {os.path.basename(active_path)} ({item['pc_tris']} tris, {item['albedo_res']}/{item['other_res']} WebP Q{item['webp_q']})")
        return None

    t0 = time.time()
    # Backup original lightweight active GLB to *_mobile.glb (idempotent)
    if not os.path.exists(mobile_path):
        shutil.copy2(active_path, mobile_path)
        print(f"[BACKUP] {os.path.basename(active_path)} -> {os.path.basename(mobile_path)} ({os.path.getsize(mobile_path)/1048576:.2f} MB)")

    t_bmin, t_bmax = read_glb_bbox(mobile_path)
    tmp_glb = os.path.join(tmp_dir, f"{aid}_pc_raw.glb")
    payload = {
        "src": raw_path,
        "tmp_out": tmp_glb,
        "pc_tris": item["pc_tris"],
        "target_bmin": t_bmin,
        "target_bmax": t_bmax,
    }
    bl_res = run_blender_inline(BLENDER_STATIC_SCRIPT, payload, tmp_dir, aid)
    tex_summary = reencode_glb_textures(
        tmp_glb,
        active_path,
        fmt="WEBP",
        albedo_res=item["albedo_res"],
        other_res=item["other_res"],
        q=item["webp_q"],
        normal_q=item["webp_q"],
    )
    os.remove(tmp_glb)

    new_bmin, new_bmax = read_glb_bbox(active_path)
    drift = max(abs(new_bmin[i] - t_bmin[i]) for i in range(3))
    pc_mb = os.path.getsize(active_path) / 1048576.0
    mob_mb = os.path.getsize(mobile_path) / 1048576.0
    print(f"[OK] {aid:18s} PC={pc_mb:5.2f}MB  MOB={mob_mb:4.2f}MB  drift={drift:.4f}m  {bl_res}  {tex_summary}  ({time.time()-t0:.1f}s)")
    return {"id": aid, "pc_mb": round(pc_mb, 2), "mob_mb": round(mob_mb, 2), "drift_m": round(drift, 4)}


def process_rigged_mobile(item, tmp_dir, dry_run=False):
    aid = item["id"]
    src = item["src"]
    dst = item["dst"]
    if not os.path.exists(src):
        print(f"[SKIP] {aid}: src missing: {src}")
        return None
    if dry_run:
        print(f"[DRY] mobile_rigged {aid}: {os.path.basename(src)} -> {os.path.basename(dst)} ({item['target_tris']} tris, {item['tex_res']}px JPEG)")
        return None

    t0 = time.time()
    tmp_glb = os.path.join(tmp_dir, f"{aid}_raw.glb")
    payload = {
        "src": src,
        "tmp_out": tmp_glb,
        "target_tris": item["target_tris"],
    }
    bl_res = run_blender_inline(BLENDER_RIGGED_MOBILE_SCRIPT, payload, tmp_dir, aid)
    tex_summary = reencode_glb_textures(
        tmp_glb,
        dst,
        fmt="JPEG",
        albedo_res=item["tex_res"],
        other_res=item["tex_res"],
        q=item["jpeg_q"],
        normal_q=item["normal_q"],
    )
    os.remove(tmp_glb)

    src_mb = os.path.getsize(src) / 1048576.0
    dst_mb = os.path.getsize(dst) / 1048576.0
    print(f"[OK] {aid:24s} PC={src_mb:5.2f}MB  MOB={dst_mb:4.2f}MB  saved={src_mb-dst_mb:5.2f}MB  {bl_res}  {tex_summary}  ({time.time()-t0:.1f}s)")
    return {"id": aid, "pc_mb": round(src_mb, 2), "mob_mb": round(dst_mb, 2)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", default="all", choices=["all", "static_upgrade", "mobile_rigged"])
    parser.add_argument("--only", default="", help="Comma-separated substring filter")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    filters = [s.strip().lower() for s in args.only.split(",") if s.strip()]
    def match(aid):
        return not filters or any(f in aid.lower() for f in filters)

    with tempfile.TemporaryDirectory(prefix="wbh_dual_") as tmp_dir:
        if args.mode in ("all", "static_upgrade"):
            for item in STATIC_ASSETS:
                if match(item["id"]):
                    process_static(item, tmp_dir, dry_run=args.dry_run)
        if args.mode in ("all", "mobile_rigged"):
            for item in RIGGED_MOBILE_ASSETS:
                if match(item["id"]):
                    process_rigged_mobile(item, tmp_dir, dry_run=args.dry_run)


if __name__ == "__main__":
    main()
