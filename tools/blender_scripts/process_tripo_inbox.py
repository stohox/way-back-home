"""
《归乡 way-back-home》Tripo / 混元 3D 本地收件箱一键批处理脚本
运行环境：Blender 5.3+ (headless)

用法示例：
  "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/blender_scripts/process_tripo_inbox.py -- --category vehicles
  "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/blender_scripts/process_tripo_inbox.py -- --category all --dry-run
"""

import argparse
import json
import math
import os
import sys
import time

import bpy
import bmesh
from mathutils import Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
RAW_ROOT = os.path.join(PROJECT_ROOT, "assets", "raw_tripo")
OUT_ROOT = os.path.join(PROJECT_ROOT, "assets", "models")
REPORT_PATH = os.path.join(OUT_ROOT, "tripo_batch_report.json")
PROTAGONIST_REF_GLB = os.path.join(OUT_ROOT, "characters", "protagonist_2026.glb")

CATEGORIES = {
    "characters": {
        "out_dir": os.path.join(OUT_ROOT, "npcs"),
        "target_tris": 26000,
        "min_roughness": 0.45,
        "max_tex_size": 2048,
        "default_height": 1.72,
    },
    "props": {
        "out_dir": os.path.join(OUT_ROOT, "props"),
        "target_tris": 5500,
        "min_roughness": 0.45,
        "max_tex_size": 1024,
        "default_height": None,
    },
    "vehicles": {
        "out_dir": os.path.join(OUT_ROOT, "vehicles"),
        "target_tris": 24000,
        "min_roughness": 0.35,
        "max_tex_size": 1024,
        "default_height": None,
    },
    "buildings": {
        "out_dir": os.path.join(OUT_ROOT, "buildings"),
        "target_tris": 11000,
        "min_roughness": 0.55,
        "max_tex_size": 1024,
        "default_height": None,
    },
}

# 按文件名前缀自动校准真实尺度（单位：米）
# longest_horiz: 水平最长边目标长度；height: 目标身高
SCALE_HINTS = {
    "veh_driving_school_car": {"longest_horiz": 4.40},
    "veh_car": {"longest_horiz": 4.40},
    "veh_motorcycle": {"longest_horiz": 2.05},
    "veh_bicycle": {"longest_horiz": 1.75},
    "prop_bbq_stall": {"longest_horiz": 2.40},
    "prop_xinjiang_kebab_stall": {"longest_horiz": 2.60},
    "prop_nightmarket_table_set": {"longest_horiz": 1.65},
    "prop_wooden_river_boat": {"longest_horiz": 4.20},
    "prop_bridge_stone_stele": {"height": 2.20},
    "prop_pingpong_table": {"longest_horiz": 2.74},
    "bldg_dongsheng_gate": {"longest_horiz": 9.00},
    "bldg_zhangbang_middle_gate": {"longest_horiz": 10.00},
    "npc_childhood_friend_2008": {"height": 1.38},
    "npc_classmate_2008": {"height": 1.56},
    "npc_bbq_boss": {"height": 1.72},
    "npc_uyghur_uncle": {"height": 1.75},
    "npc_fishing_elder": {"height": 1.66},
    "npc_driving_coach": {"height": 1.74},
    "npc_school_guard": {"height": 1.68},
    "npc_villager_uncle_base": {"height": 1.72},
    "npc_villager_aunt_base": {"height": 1.62},
    "npc_town_youth_male_base": {"height": 1.75},
    "npc_town_youth_female_base": {"height": 1.64},
    "npc_kunkun_basketball": {"height": 1.78},
    "enemy_zombie_brute": {"height": 2.05},
}


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Process raw Tripo/Hunyuan GLB inbox.")
    parser.add_argument(
        "--category",
        default="all",
        choices=["all", "characters", "props", "vehicles", "buildings"],
        help="Category folder to process.",
    )
    parser.add_argument("--only", default="", help="Only process filenames containing this substring.")
    parser.add_argument("--dry-run", action="store_true", help="List matched files without running Blender ops.")
    parser.add_argument("--lod1", action="store_true", help="Also export _lod1.glb at 40%% triangles.")
    return parser.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_all_mesh_objects():
    return [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]


def count_tris(mesh_objs):
    total = 0
    for obj in mesh_objs:
        total += sum(max(0, len(p.vertices) - 2) for p in obj.data.polygons)
    return total


def compute_world_bbox(mesh_objs):
    min_v = Vector((math.inf, math.inf, math.inf))
    max_v = Vector((-math.inf, -math.inf, -math.inf))
    for obj in mesh_objs:
        mat = obj.matrix_world
        for corner in obj.bound_box:
            wc = mat @ Vector(corner)
            min_v.x = min(min_v.x, wc.x)
            min_v.y = min(min_v.y, wc.y)
            min_v.z = min(min_v.z, wc.z)
            max_v.x = max(max_v.x, wc.x)
            max_v.y = max(max_v.y, wc.y)
            max_v.z = max(max_v.z, wc.z)
    return min_v, max_v


def apply_all_transforms(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def join_meshes(mesh_objs, target_name):
    if not mesh_objs:
        return None
    if len(mesh_objs) == 1:
        mesh_objs[0].name = target_name
        return mesh_objs[0]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in mesh_objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh_objs[0]
    bpy.ops.object.join()
    joined = bpy.context.active_object
    joined.name = target_name
    return joined


def resolve_scale_hint(filename, default_height=None):
    stem = os.path.splitext(filename)[0].lower()
    for prefix, hint in SCALE_HINTS.items():
        if stem.startswith(prefix):
            return hint
    if default_height is not None:
        return {"height": default_height}
    return {}


def normalize_scale_and_ground(mesh_obj, scale_hint):
    apply_all_transforms([mesh_obj])
    min_v, max_v = compute_world_bbox([mesh_obj])
    size = max_v - min_v

    scale_factor = 1.0
    if "height" in scale_hint and size.z > 0.001:
        scale_factor = scale_hint["height"] / size.z
    elif "longest_horiz" in scale_hint:
        horiz = max(size.x, size.y)
        if horiz > 0.001:
            scale_factor = scale_hint["longest_horiz"] / horiz

    if abs(scale_factor - 1.0) > 0.0001:
        mesh_obj.scale = (scale_factor, scale_factor, scale_factor)
        apply_all_transforms([mesh_obj])
        min_v, max_v = compute_world_bbox([mesh_obj])

    # X/Y 居中，Z 脚底严格归零
    center_x = 0.5 * (min_v.x + max_v.x)
    center_y = 0.5 * (min_v.y + max_v.y)
    mesh_obj.location = Vector((-center_x, -center_y, -min_v.z))
    apply_all_transforms([mesh_obj])

    # 删除冗余空父节点，保持导出层级干净
    for obj in list(bpy.context.scene.objects):
        if obj != mesh_obj and obj.type == "EMPTY":
            bpy.data.objects.remove(obj, do_unlink=True)


def weld_coincident_vertices(mesh_obj, dist=0.0001):
    """
    焊接 AI 生成 GLB 导入后沿 UV 接缝拆开的重合顶点（不重算法线！），
    防止 DECIMATE 把几十万个孤立 UV 碎片各自向内缩成满屏三角形破洞。
    """
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    b_before = sum(1 for e in bm.edges if e.is_boundary)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    b_after = sum(1 for e in bm.edges if e.is_boundary)
    bm.to_mesh(mesh_obj.data)
    bm.free()
    mesh_obj.data.update()
    return b_before, b_after


def decimate_mesh(mesh_obj, target_tris, min_ratio=0.015):
    current_tris = count_tris([mesh_obj])
    if current_tris <= target_tris or current_tris == 0:
        return current_tris
    ratio = max(min_ratio, min(1.0, float(target_tris) / float(current_tris)))
    mod = mesh_obj.modifiers.new(name="TripoDecimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    bpy.ops.object.select_all(action="DESELECT")
    mesh_obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh_obj
    bpy.ops.object.modifier_apply(modifier=mod.name)
    return count_tris([mesh_obj])


def calibrate_materials_and_textures(mesh_obj, min_roughness, max_tex_size):
    double_sided_count = 0
    resized_textures = 0
    seen_imgs = set()

    for mat in mesh_obj.data.materials:
        if mat is None:
            continue
        # 铁律：强制双面渲染，防止 AI 非流形薄片在 Godot 剔除镂空
        mat.use_backface_culling = False
        double_sided_count += 1

        if not mat.use_nodes or mat.node_tree is None:
            continue
        for node in mat.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                rough_inp = node.inputs.get("Roughness")
                if rough_inp is not None and not rough_inp.is_linked:
                    rough_inp.default_value = max(float(rough_inp.default_value), min_roughness)
                spec_inp = node.inputs.get("Specular IOR Level")
                if spec_inp is not None and not spec_inp.is_linked:
                    spec_inp.default_value = min(float(spec_inp.default_value), 0.35)
            elif node.type == "TEX_IMAGE" and node.image is not None:
                img = node.image
                if img.name in seen_imgs:
                    continue
                seen_imgs.add(img.name)
                w, h = img.size[0], img.size[1]
                if w > max_tex_size or h > max_tex_size:
                    scale = float(max_tex_size) / float(max(w, h))
                    nw = max(64, int(round(w * scale)))
                    nh = max(64, int(round(h * scale)))
                    img.scale(nw, nh)
                    resized_textures += 1
    return double_sided_count, resized_textures


def bind_npc_rig_if_available(mesh_obj, filename):
    """
    若工程内存在 protagonist_2026.glb 参考骨架，按 ai-character-rigging 铁律：
    1) 按 poly.center.z 分离 SM_Char_Head 与 SM_Char_Body（防颈部破洞）
    2) 解剖区域隔离反距离权重绑定 20 骨
    3) 迁移 Idle / Walk / Interact 动画
    """
    if not os.path.exists(PROTAGONIST_REF_GLB):
        return False, "protagonist_2026.glb not found; exported static mesh"

    min_v, max_v = compute_world_bbox([mesh_obj])
    char_h = max(0.5, max_v.z - min_v.z)
    neck_z = min_v.z + char_h * 0.815
    hip_z = min_v.z + char_h * 0.48
    shoulder_z = min_v.z + char_h * 0.80
    wrist_min_z = min_v.z + char_h * 0.35
    ankle_z = min_v.z + char_h * 0.06
    arm_inner_x = char_h * 0.115

    # 导入参考骨架与动画
    existing_objs = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=PROTAGONIST_REF_GLB)
    ref_objs = [o for o in bpy.context.scene.objects if o not in existing_objs]
    ref_arm = next((o for o in ref_objs if o.type == "ARMATURE"), None)
    for o in ref_objs:
        if o != ref_arm:
            bpy.data.objects.remove(o, do_unlink=True)
    if ref_arm is None:
        return False, "No armature in protagonist_2026.glb"

    # 按参考骨架身高比例缩放骨架以贴合当前 NPC
    ref_bones = ref_arm.data.bones
    ref_head_top = max((ref_arm.matrix_world @ b.tail_local).z for b in ref_bones)
    ref_min_z = min((ref_arm.matrix_world @ b.head_local).z for b in ref_bones)
    ref_h = max(0.5, ref_head_top - ref_min_z)
    arm_scale = char_h / ref_h
    ref_arm.location = Vector((0.0, 0.0, 0.0))
    ref_arm.scale = Vector((arm_scale, arm_scale, arm_scale))
    apply_all_transforms([ref_arm])

    # 清除参考骨架自带的 custom_shape 引用，避免导出冗余 Icosphere 节点
    for pb in ref_arm.pose.bones:
        pb.custom_shape = None
    for o in list(bpy.data.objects):
        if o.type == "MESH" and o != mesh_obj and "icosphere" in o.name.lower():
            bpy.data.objects.remove(o, do_unlink=True)

    # 计算各骨骼世界坐标中点（将 Hips 的权重中心下移至骨盆重心，避免围裙/衣摆被大腿撕裂）
    bone_pos = {}
    for b in ref_arm.data.bones:
        bone_pos[b.name] = 0.5 * ((ref_arm.matrix_world @ b.head_local) + (ref_arm.matrix_world @ b.tail_local))
    if "Hips" in bone_pos:
        bone_pos["Hips"] = Vector((0.0, 0.0, min_v.z + char_h * 0.51))

    def allowed_bones_for_vert(co):
        rel_z = co.z - min_v.z
        if co.z > neck_z:
            return ["Head", "Neck"]
        # 贴合 A-Pose 腋下与腰臀轮廓的手臂隔离线：腰胯区稍宽(0.135H)保住围裙口袋，胸腋区收至(0.112H)避免夹住袖子
        t_waist = max(0.0, min(1.0, (char_h * 0.65 - rel_z) / (char_h * 0.25)))
        arm_cut_x = char_h * (0.112 + 0.025 * t_waist)
        if wrist_min_z <= co.z <= shoulder_z and abs(co.x) > arm_cut_x:
            side = ".L" if co.x < 0.0 else ".R"
            cands = [f"Shoulder{side}", f"UpperArm{side}", f"LowerArm{side}", f"Hand{side}"]
            # 腋下过渡带平滑衔接，避免刚性切边拉扯
            if rel_z >= char_h * 0.66 and abs(co.x) < arm_cut_x + 0.022:
                cands.extend(["Chest", "Spine"])
            return cands
        # 骨盆 / 围裙 / 衬衫下摆过渡带（0.40H ~ 0.54H）：混入 Hips 并在中缝附近双腿柔化过渡，防止走动时撕裂
        if char_h * 0.40 <= rel_z <= char_h * 0.54:
            side = ".L" if co.x < 0.0 else ".R"
            cands = ["Hips", f"UpperLeg{side}"]
            if rel_z >= char_h * 0.46:
                cands.append("Spine")
            if abs(co.x) < char_h * 0.065:
                other = ".R" if side == ".L" else ".L"
                cands.append(f"UpperLeg{other}")
            return cands
        if co.z < hip_z:
            side = ".L" if co.x < 0.0 else ".R"
            cands = [f"UpperLeg{side}", f"LowerLeg{side}"]
            if co.z <= ankle_z:
                cands.append(f"Foot{side}")
            return cands
        cands = ["Hips", "Spine", "Chest", "Neck"]
        if co.z >= char_h * 0.76 and abs(co.x) > char_h * 0.085:
            side = ".L" if co.x < 0.0 else ".R"
            cands.append(f"Shoulder{side}")
            if abs(co.x) > char_h * 0.105:
                cands.append(f"UpperArm{side}")
        return cands

    # 清理 Idle 动画中小臂与手腕的过度内扣旋转，保持 AI 生成手部自然舒展不弯曲
    def _clean_idle_hand_fcurves(action):
        locked_bones = ("Hand.L", "Hand.R", "LowerArm.L", "LowerArm.R")
        fcurve_collections = []
        if hasattr(action, "fcurves") and action.fcurves is not None:
            fcurve_collections.append(action.fcurves)
        if hasattr(action, "layers"):
            for layer in action.layers:
                for strip in getattr(layer, "strips", []):
                    for cb in getattr(strip, "channelbags", []):
                        if hasattr(cb, "fcurves"):
                            fcurve_collections.append(cb.fcurves)
        for fcs in fcurve_collections:
            to_remove = [
                fc for fc in list(fcs)
                if any(f'pose.bones["{bn}"]' in fc.data_path for bn in locked_bones)
            ]
            for fc in to_remove:
                fcs.remove(fc)

    for act in bpy.data.actions:
        if act.name.lower() == "idle":
            _clean_idle_hand_fcurves(act)

    # 权重绑定（先绑定整网再按三角面中心拆头身）
    mesh_obj.parent = ref_arm
    mod = mesh_obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = ref_arm

    for b in ref_arm.data.bones:
        if b.name not in mesh_obj.vertex_groups:
            mesh_obj.vertex_groups.new(name=b.name)

    for v in mesh_obj.data.vertices:
        co = mesh_obj.matrix_world @ v.co
        cands = [bn for bn in allowed_bones_for_vert(co) if bn in bone_pos]
        if not cands:
            cands = ["Hips"]
        scored = []
        for bn in cands:
            d = (co - bone_pos[bn]).length
            w = 1.0 / ((d * d + 0.00025) ** 2.4)
            scored.append((bn, w))
        scored.sort(key=lambda x: x[1], reverse=True)
        top_k = scored[:3]
        s_w = sum(x[1] for x in top_k)
        if s_w > 0.0:
            for bn, w in top_k:
                mesh_obj.vertex_groups[bn].add([v.index], w / s_w, "REPLACE")

    # 按三角面中心高度分离头身（不删面、零破洞）
    bpy.ops.object.select_all(action="DESELECT")
    mesh_obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh_obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")

    head_polys = 0
    for poly in mesh_obj.data.polygons:
        if (mesh_obj.matrix_world @ poly.center).z > neck_z:
            poly.select = True
            head_polys += 1

    if 0 < head_polys < len(mesh_obj.data.polygons):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.separate(type="SELECTED")
        bpy.ops.object.mode_set(mode="OBJECT")
        parts = [o for o in bpy.context.selected_objects if o.type == "MESH"]
        for p in parts:
            _, p_max = compute_world_bbox([p])
            if p_max.z > neck_z + 0.04 and count_tris([p]) < count_tris([mesh_obj]) * 0.6:
                p.name = "SM_Char_Head"
            else:
                p.name = "SM_Char_Body"
    else:
        mesh_obj.name = "SM_Char_Body"

    # 默认激活 Idle 站姿，避免导出时停留在 Crouch 下蹲动作
    if ref_arm.animation_data is not None:
        for act in bpy.data.actions:
            if act.name.lower() == "idle":
                ref_arm.animation_data.action = act
                break
        bpy.context.scene.frame_set(1)
        bpy.context.view_layer.update()

    return True, f"Rigged to 20-bone armature ({os.path.basename(filename)})"


def export_glb(filepath, export_anims=False):
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
        export_animations=export_anims,
        export_nla_strips=export_anims,
        export_skins=export_anims,
        export_image_format="AUTO",
    )


def process_single_file(category, src_path, cfg, dry_run=False, make_lod1=False):
    filename = os.path.basename(src_path)
    out_path = os.path.join(cfg["out_dir"], filename)
    if dry_run:
        return {
            "category": category,
            "file": filename,
            "status": "dry_run",
            "src": src_path,
            "out": out_path,
        }

    t0 = time.time()
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=src_path)
    meshes = get_all_mesh_objects()
    if not meshes:
        return {"category": category, "file": filename, "status": "error", "error": "No mesh found"}

    tris_before = count_tris(meshes)
    apply_all_transforms(meshes)
    stem = os.path.splitext(filename)[0]
    main_mesh = join_meshes(meshes, stem)

    scale_hint = resolve_scale_hint(filename, cfg.get("default_height"))
    normalize_scale_and_ground(main_mesh, scale_hint)

    # 关键修复：减面前先焊接重合顶点（保留原始法线），彻底根治混元3D UV碎片撕裂破洞
    b_before, b_after = weld_coincident_vertices(main_mesh, dist=0.0001)
    print(f"[TripoBatch] Welded seams: boundary_edges {b_before} -> {b_after}")

    # 细框架载具（自行车/摩托）保底至少保留 2.5% 面数，角色保底 1.3%（~26k tris 保持衣物与手部精细）
    is_thin_frame = ("bicycle" in stem.lower() or "bike" in stem.lower() or "motorcycle" in stem.lower())
    target_budget = 42000 if "bicycle" in stem.lower() else (28000 if "motorcycle" in stem.lower() else cfg["target_tris"])
    min_rat = 0.020 if "bicycle" in stem.lower() else (0.014 if is_thin_frame else (0.013 if category == "characters" else 0.008))
    tris_after = decimate_mesh(main_mesh, target_budget, min_ratio=min_rat)
    double_sided, resized_tex = calibrate_materials_and_textures(
        main_mesh, cfg["min_roughness"], cfg["max_tex_size"]
    )

    rig_note = ""
    export_anims = False
    if category == "characters":
        ok_rig, rig_note = bind_npc_rig_if_available(main_mesh, filename)
        export_anims = ok_rig

    all_meshes_after = get_all_mesh_objects()
    min_v, max_v = compute_world_bbox(all_meshes_after)
    size_bl = max_v - min_v
    # Blender (X, Y, Z) -> Godot (X, Z, Y)
    godot_box = [round(size_bl.x, 3), round(size_bl.z, 3), round(size_bl.y, 3)]

    export_glb(out_path, export_anims=export_anims)
    out_size_mb = round(os.path.getsize(out_path) / (1024.0 * 1024.0), 2)

    lod1_path = ""
    if make_lod1 and category != "characters":
        lod_tris = max(600, int(cfg["target_tris"] * 0.4))
        decimate_mesh(main_mesh, lod_tris)
        lod1_path = os.path.join(cfg["out_dir"], f"{stem}_lod1.glb")
        export_glb(lod1_path, export_anims=False)

    return {
        "category": category,
        "file": filename,
        "status": "ok",
        "tris_before": tris_before,
        "tris_after": tris_after,
        "min_z": round(min_v.z, 4),
        "godot_box_size": godot_box,
        "double_sided_materials": double_sided,
        "resized_textures": resized_tex,
        "out_size_mb": out_size_mb,
        "rig_note": rig_note,
        "lod1": lod1_path,
        "elapsed_sec": round(time.time() - t0, 2),
        "out": out_path,
    }


def main():
    args = parse_args()
    cats = list(CATEGORIES.keys()) if args.category == "all" else [args.category]
    results = []

    for cat in cats:
        in_dir = os.path.join(RAW_ROOT, cat)
        if not os.path.isdir(in_dir):
            continue
        files = sorted(f for f in os.listdir(in_dir) if f.lower().endswith(".glb"))
        for fname in files:
            if args.only and args.only.lower() not in fname.lower():
                continue
            src_path = os.path.join(in_dir, fname)
            print(f"[TripoBatch] Processing {cat}/{fname} ...")
            res = process_single_file(cat, src_path, CATEGORIES[cat], dry_run=args.dry_run, make_lod1=args.lod1)
            results.append(res)
            print(f"[TripoBatch] Result: {json.dumps(res, ensure_ascii=False)}")

    if not args.dry_run:
        os.makedirs(OUT_ROOT, exist_ok=True)
        with open(REPORT_PATH, "w", encoding="utf-8") as f:
            json.dump({"generated_at": time.strftime("%Y-%m-%d %H:%M:%S"), "items": results}, f, ensure_ascii=False, indent=2)
        print(f"[TripoBatch] Report written to {REPORT_PATH}")


if __name__ == "__main__":
    main()
