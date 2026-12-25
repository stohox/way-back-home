"""
《归乡 way-back-home》Blender 5.3 批量道具轻量化与标准化管线（Track P0）

处理 assets/models/props/ 与 vehicles/ 中 18 个高模闲置资产：
  1) 统一居中 XY + 底部严格贴地 min_z = 0.0
  2) 按真实鄂东生活尺度校准高度/长度（消除 AI 生成模型 0.3m 巨缩或 5m 巨化）
  3) 按严格三角形预算 Decimate 减面（保留 UV 与法线平滑）
  4) 贴图压缩至 <= 512px 并强制 doubleSided = true（兼容 Godot Forward+ / 移动端）
  5) 输出至 assets/models/props_opt/（非破坏式，保护原高模）
"""

import math
import os
import bpy
from mathutils import Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
PROPS_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "props")
VEH_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "vehicles")
OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "props_opt")
os.makedirs(OUT_DIR, exist_ok=True)

# (src_dir, filename, out_name, target_tris, target_height_m, target_longest_xy_m, tex_size)
# target_height_m > 0 时按高度缩放；否则按 target_longest_xy_m 缩放；均为 0 时保持原尺寸
JOBS = [
    (PROPS_DIR, "prop_town_tree.glb", "prop_town_tree_lod0.glb", 4200, 7.2, 0.0, 512),
    (PROPS_DIR, "prop_town_tree.glb", "prop_town_tree_lod1.glb", 1400, 7.2, 0.0, 256),
    (PROPS_DIR, "prop_wild_grass.glb", "prop_wild_grass.glb", 420, 0.52, 0.0, 256),
    (PROPS_DIR, "prop_river_boulder.glb", "prop_river_boulder.glb", 580, 0.0, 1.85, 512),
    (PROPS_DIR, "prop_moss_rocks.glb", "prop_moss_rocks.glb", 560, 0.0, 1.35, 512),
    (PROPS_DIR, "prop_park_bench.glb", "prop_park_bench.glb", 1200, 0.84, 0.0, 512),
    (PROPS_DIR, "prop_street_trashcan.glb", "prop_street_trashcan.glb", 1100, 0.96, 0.0, 512),
    (PROPS_DIR, "prop_fire_hydrant.glb", "prop_fire_hydrant.glb", 950, 0.82, 0.0, 512),
    (PROPS_DIR, "prop_road_barrier.glb", "prop_road_barrier.glb", 1100, 1.05, 0.0, 512),
    (PROPS_DIR, "prop_hand_truck.glb", "prop_hand_truck.glb", 1200, 1.18, 0.0, 512),
    (PROPS_DIR, "prop_wicker_basket.glb", "prop_wicker_basket.glb", 950, 0.44, 0.0, 512),
    (PROPS_DIR, "prop_wooden_bucket.glb", "prop_wooden_bucket.glb", 900, 0.46, 0.0, 512),
    (PROPS_DIR, "prop_cardboard_box.glb", "prop_cardboard_box.glb", 700, 0.48, 0.0, 512),
    (PROPS_DIR, "prop_chinese_stool.glb", "prop_chinese_stool.glb", 850, 0.46, 0.0, 512),
    (PROPS_DIR, "prop_fuel_barrel.glb", "prop_fuel_barrel.glb", 950, 0.92, 0.0, 512),
    (PROPS_DIR, "prop_market_plastic_crate.glb", "prop_market_plastic_crate.glb", 1000, 0.38, 0.0, 512),
    (PROPS_DIR, "prop_trash_bag.glb", "prop_trash_bag.glb", 650, 0.56, 0.0, 512),
    (PROPS_DIR, "prop_wooden_crate.glb", "prop_wooden_crate.glb", 850, 0.58, 0.0, 512),
    (VEH_DIR, "veh_parked_covered_car.glb", "veh_parked_covered_car.glb", 2200, 0.0, 4.35, 512),
]


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_mesh_objs():
    return [o for o in bpy.context.scene.objects if o.type == "MESH" and len(o.data.polygons) > 0]


def world_bounds(objs):
    min_v = Vector((1e9, 1e9, 1e9))
    max_v = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        for corner in o.bound_box:
            wc = o.matrix_world @ Vector(corner)
            min_v.x = min(min_v.x, wc.x)
            min_v.y = min(min_v.y, wc.y)
            min_v.z = min(min_v.z, wc.z)
            max_v.x = max(max_v.x, wc.x)
            max_v.y = max(max_v.y, wc.y)
            max_v.z = max(max_v.z, wc.z)
    return min_v, max_v


def count_tris(objs):
    total = 0
    for o in objs:
        for p in o.data.polygons:
            total += max(1, len(p.vertices) - 2)
    return total


def optimize_one(src_dir, filename, out_name, target_tris, target_h, target_xy, tex_size):
    src_path = os.path.join(src_dir, filename)
    out_path = os.path.join(OUT_DIR, out_name)
    if not os.path.exists(src_path):
        print(f"[SKIP] Missing: {src_path}")
        return

    clear_scene()
    bpy.ops.import_scene.gltf(filepath=src_path)

    # Clear parenting keeping transforms, delete empties/lights/cameras
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            continue
        mat_w = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mat_w
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)

    meshes = get_mesh_objs()
    if not meshes:
        print(f"[WARN] No mesh in {filename}")
        return

    # Apply existing transforms before measuring/decimating
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    before_tris = count_tris(meshes)
    min_v, max_v = world_bounds(meshes)
    dims = max_v - min_v

    # Compute uniform real-world scale
    scale_factor = 1.0
    if target_h > 0.0 and dims.z > 1e-4:
        scale_factor = target_h / dims.z
    elif target_xy > 0.0 and max(dims.x, dims.y) > 1e-4:
        scale_factor = target_xy / max(dims.x, dims.y)

    # Center XY, snap min_z = 0.0
    cx = (min_v.x + max_v.x) * 0.5
    cy = (min_v.y + max_v.y) * 0.5
    mz = min_v.z
    for o in meshes:
        for v in o.data.vertices:
            v.co.x = (v.co.x - cx) * scale_factor
            v.co.y = (v.co.y - cy) * scale_factor
            v.co.z = (v.co.z - mz) * scale_factor
        o.data.update()

    # Decimate proportionally across meshes if over budget
    if before_tris > target_tris:
        ratio = max(0.03, min(1.0, float(target_tris) / float(before_tris)))
        for o in meshes:
            mod = o.modifiers.new(name="OptDecimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = ratio
            mod.use_collapse_triangulate = True
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=mod.name)

    # Ensure double-sided materials and resize embedded textures <= tex_size
    for mat in bpy.data.materials:
        mat.use_backface_culling = False
        if mat.use_nodes and mat.node_tree:
            bsdf = mat.node_tree.nodes.get("Principled BSDF")
            if bsdf and "Roughness" in bsdf.inputs and not bsdf.inputs["Roughness"].is_linked:
                bsdf.inputs["Roughness"].default_value = max(0.55, bsdf.inputs["Roughness"].default_value)

    for img in bpy.data.images:
        if img.size[0] > tex_size or img.size[1] > tex_size:
            img.scale(tex_size, tex_size)
        try:
            img.pack()
        except Exception:
            pass

    after_tris = count_tris(meshes)
    nmin, nmax = world_bounds(meshes)
    ndims = nmax - nmin

    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_jpeg_quality=82,
    )
    src_kb = os.path.getsize(src_path) / 1024.0
    out_kb = os.path.getsize(out_path) / 1024.0
    print(
        f"[OPT] {out_name:32s} tris: {before_tris:6d} -> {after_tris:5d} | "
        f"size: {src_kb:6.0f}KB -> {out_kb:5.0f}KB | dim=({ndims.x:.2f},{ndims.y:.2f},{ndims.z:.2f}) minZ={nmin.z:.3f}"
    )


def main():
    for job in JOBS:
        optimize_one(*job)
    print("ALL_PROPS_OPTIMIZED")


if __name__ == "__main__":
    main()
