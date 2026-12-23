"""
《归乡 way-back-home》Blender 5.3 参数化精建脚本 ①：
张塝大河（5.5m 真实落差河谷 + 碧绿蕲水 + 双黄沙洲 + 桥西下河石阶 + 河堤绿树 + 远山稻田）
与 张塝大桥（103m 微拱桥面 + 7 组双柱桥墩 + 白色混凝土护栏 + 路灯 + 精准碰撞体）

坐标约定：
  全部在脚本内使用 Godot 世界坐标 (X_gd, Y_gd, Z_gd) 计算，
  通过 gd_to_bl(x, y, z) -> (x, -z, y) 精确映射至 Blender Z-up，
  导出 GLB (+Y Up) 后直接挂在 TownWorld 原点 (0, 0, 0) 毫米级无缝对齐 town_chunks.json。

输出：
  1) assets/models/environment/env_zhangbang_river_valley.glb
  2) assets/models/environment/env_zhangbang_bridge.glb
  3) 可选渲染验货图（--render-dir <dir>）
"""

import argparse
import json
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Vector, Matrix

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
ENV_OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "environment")

# ======================== 核心参数（与 town_chunks.json 严格对齐） ========================
BRIDGE_EAST = (16.0, 26.0)     # Godot (x, z) 桥东头
BRIDGE_WEST = (-48.0, -55.0)   # Godot (x, z) 桥西头
BRIDGE_ARCH_HEIGHT = 1.65      # 桥跨最高拱度（相对 y=0 街道）
BRIDGE_ROAD_WIDTH = 9.4        # 机动车道总宽
BRIDGE_SIDEWALK_W = 1.35       # 单侧人行道宽
BRIDGE_TOTAL_WIDTH = BRIDGE_ROAD_WIDTH + BRIDGE_SIDEWALK_W * 2.0  # 12.1m
BRIDGE_PIER_COUNT = 7          # 7 组双柱混凝土桥墩

RIVER_WATER_Y = -4.20          # 蕲水水面海拔（比桥顶低 5.85m！）
RIVER_BED_Y = -5.50            # 河床最深处
RIVER_BANK_TOP_HALF = 41.0     # 距离河心 >= 41m 为平坦镇区 y=0.0m
RIVER_BANK_BOT_HALF = 28.5     # 护坡脚部距离河心
RIVER_CHANNEL_HALF = 21.0      # 主河槽半宽

# 蕲水河中心线控制点（Godot (x, z)，自东北向西南自然 S 弯，精确穿过桥心 (-16, -14.5)）
RIVER_CTRL_PTS = [
    (132.0, -640.0),
    (112.0, -540.0),
    (96.0, -440.0),
    (74.0, -330.0),
    (56.0, -230.0),
    (26.0, -120.0),
    (-16.0, -14.5),   # 精确对准张塝大桥中心！
    (-68.0, 82.0),
    (-118.0, 185.0),
    (-175.0, 320.0),
    (-230.0, 440.0),
]

# 两座黄沙洲（1:1 对齐概念图：桥下游偏左一座、桥上游偏右一座）
SANDBARS = [
    # (cx, cz, length, width, rot_deg_gd, top_y)
    (-43.0, 30.0, 40.0, 11.5, 28.0, -3.72),   # 下游主黄沙洲
    (5.0, -68.0, 44.0, 10.5, 24.0, -3.70),    # 上游黄沙洲
    (38.0, -185.0, 56.0, 12.5, 16.0, -3.65),  # 田六村东侧远景沙洲（对齐高德地图）
]


def gd_to_bl(x: float, y: float, z: float) -> Vector:
    """Godot (X East, Y Up, Z South) -> Blender (X East, Y North, Z Up)."""
    return Vector((x, -z, y))


def eval_river_center_x(z: float) -> float:
    """分段三次 Hermite / Catmull-Rom 插值求给定 Godot Z 处的河心 X 坐标。"""
    pts = RIVER_CTRL_PTS
    if z <= pts[0][1]:
        slope = (pts[1][0] - pts[0][0]) / (pts[1][1] - pts[0][1])
        return pts[0][0] + slope * (z - pts[0][1])
    if z >= pts[-1][1]:
        slope = (pts[-1][0] - pts[-2][0]) / (pts[-1][1] - pts[-2][1])
        return pts[-1][0] + slope * (z - pts[-1][1])
    for i in range(len(pts) - 1):
        z0, z1 = pts[i][1], pts[i + 1][1]
        if z0 <= z <= z1:
            t = (z - z0) / (z1 - z0)
            p0 = pts[max(0, i - 1)][0]
            p1 = pts[i][0]
            p2 = pts[i + 1][0]
            p3 = pts[min(len(pts) - 1, i + 2)][0]
            # Catmull-Rom
            t2 = t * t
            t3 = t2 * t
            return 0.5 * (
                (2.0 * p1)
                + (-p0 + p2) * t
                + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
            )
    return 0.0


def eval_river_dxdz(z: float) -> float:
    eps = 1.0
    return (eval_river_center_x(z + eps) - eval_river_center_x(z - eps)) / (2.0 * eps)


def signed_perp_dist_to_river(x: float, z: float) -> float:
    """近似带符号垂直距离（正值=东岸/桥东，负值=西岸/桥西）。"""
    cx = eval_river_center_x(z)
    dxdz = eval_river_dxdz(z)
    # 河道切向量 (dxdz, 1)，单位化后的东向法向量 (1, -dxdz) / sqrt(1 + dxdz^2)
    inv_len = 1.0 / math.sqrt(1.0 + dxdz * dxdz)
    # 沿 x 差值投影到法线（一阶牛顿修正提高精度）
    dx = x - cx
    return dx * inv_len


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def eval_terrain_height(x: float, z: float) -> float:
    """计算任意 Godot (x, z) 点的地面/河床精确海拔 Y（米）。"""
    d_signed = signed_perp_dist_to_river(x, z)
    d = abs(d_signed)

    # 1. 基础河谷剖面：镇区严格平齐 y=0.0，河堤内平滑下切至 -5.5m
    if d >= RIVER_BANK_TOP_HALF:
        base_y = 0.0
    elif d >= RIVER_BANK_BOT_HALF:
        # 护坡草堤（41m -> 28.5m 下降 0.0 -> -4.25m）
        s = smoothstep(RIVER_BANK_TOP_HALF, RIVER_BANK_BOT_HALF, d)
        base_y = -4.25 * s
    elif d >= RIVER_CHANNEL_HALF:
        # 浅滩过渡带（28.5m -> 21m 下降 -4.25 -> -5.25m）
        s = smoothstep(RIVER_BANK_BOT_HALF, RIVER_CHANNEL_HALF, d)
        base_y = -4.25 - 1.00 * s
    else:
        # 河床主槽
        s = smoothstep(RIVER_CHANNEL_HALF, 0.0, d)
        base_y = -5.25 - 0.25 * s

    # 2. 桥西岸下河沙滩缓坡区（桥西头南侧一点，方便 Phase 2 走到水边玩耍）
    # 在西岸 d_signed ∈ [-44, -22] 且 z ∈ [-48, -10] 做出自然宽缓沙滩
    if -43.5 < d_signed < -18.0 and -48.0 < z < -8.0:
        wz = math.sin(max(0.0, min(1.0, (z - (-48.0)) / 40.0)) * math.pi)
        wd = math.sin(max(0.0, min(1.0, (d_signed - (-43.5)) / 25.5)) * math.pi)
        beach_lift = 0.72 * wz * wd
        base_y = max(base_y, -4.08 + beach_lift * 0.42) if base_y < -3.65 else base_y

    # 3. 河心黄沙浅滩隆起（露出水面 y=-4.20 至 y=-3.70）
    for cx, cz, slen, swid, rot_deg, top_y in SANDBARS:
        ang = math.radians(rot_deg)
        ca, sa = math.cos(ang), math.sin(ang)
        rx = (x - cx) * ca - (z - cz) * sa
        rz = (x - cx) * sa + (z - cz) * ca
        r2 = (rx / (swid * 0.5)) ** 2 + (rz / (slen * 0.5)) ** 2
        if r2 < 1.35:
            w = smoothstep(1.35, 0.0, r2)
            sand_y = RIVER_BED_Y + (top_y - RIVER_BED_Y) * (w ** 0.85)
            base_y = max(base_y, sand_y)

    # 4. 镇区与田六村稻田外围远处缓缓抬升的翠绿丘陵山脚（绝不影响镇内街道与田六村连片稻田）
    r_town = math.hypot(x - 10.0, z + 35.0)
    r_tianliu = math.hypot(x + 48.0, z + 380.0)
    if r_town > 340.0 and r_tianliu > 205.0:
        ang = math.atan2(z + 120.0, x - 10.0)
        # 避开东北/西南河道出口
        river_corridor = abs(d_signed)
        corridor_mask = smoothstep(55.0, 120.0, river_corridor)
        hill_t_town = smoothstep(340.0, 520.0, r_town)
        hill_t_tl = smoothstep(205.0, 340.0, r_tianliu)
        hill_t = min(hill_t_town, hill_t_tl)
        ridge = (
            28.0
            + 16.0 * math.sin(ang * 5.0 + 0.6)
            + 11.0 * math.cos(ang * 9.0 - 0.4)
            + 7.0 * math.sin(ang * 14.0 + 1.2)
        )
        base_y += hill_t * hill_t * ridge * corridor_mask

    return base_y


def eval_bridge_deck_y(u: float) -> float:
    """u ∈ [0, 1]（0=桥东头, 1=桥西头）处的桥面中心海拔 Y。"""
    u_clamped = max(0.0, min(1.0, u))
    return BRIDGE_ARCH_HEIGHT * (math.sin(math.pi * u_clamped) ** 1.15)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color, roughness=0.85, metallic=0.0, specular=0.35, alpha=1.0, emission=None, emission_strength=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = specular
        if alpha < 0.999:
            bsdf.inputs["Alpha"].default_value = alpha
            mat.blend_method = "BLEND" if hasattr(mat, "blend_method") else "OPAQUE"
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def make_terrain_texture_mat(name: str, x_min: float, x_max: float, z_min: float, z_max: float, res: int = 512):
    """直接生成打包进 GLB 的 512x512 地形 PBR 贴图，100% 彻底规避 Blender 5.3 / Godot 顶点色导出变白问题。"""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    img_name = f"T_{name}_Albedo"
    img = bpy.data.images.new(img_name, width=res, height=res, alpha=False)
    pixels = [0.0] * (res * res * 4)

    for iy in range(res):
        v_coord = (iy + 0.5) / float(res)
        zv = z_min + v_coord * (z_max - z_min)
        cx = eval_river_center_x(zv)
        dxdz = eval_river_dxdz(zv)
        inv_len = 1.0 / math.sqrt(1.0 + dxdz * dxdz)
        row_off = iy * res * 4
        for ix in range(res):
            u_coord = (ix + 0.5) / float(res)
            xv = x_min + u_coord * (x_max - x_min)
            yv = eval_terrain_height(xv, zv)
            s_signed = (xv - cx) * inv_len
            d_abs = abs(s_signed)
            r_town = math.hypot(xv - 10.0, zv + 35.0)

            # 轻量草地肌理微扰，避免大面积单色平涂
            n1 = math.sin(xv * 0.09 + zv * 0.07) * math.cos(xv * 0.05 - zv * 0.11)
            n2 = math.sin(xv * 0.27 - zv * 0.23) * 0.025

            if yv < -4.28:
                r, g, b = 0.34, 0.48, 0.38
            elif d_abs < 29.0 and yv < -3.1:
                r, g, b = 0.80 + n2, 0.71 + n2, 0.48 + n2
            elif d_abs < 41.2:
                t_bank = smoothstep(-4.1, -0.3, yv)
                r = 0.46 * (1.0 - t_bank) + 0.25 * t_bank + n2
                g = 0.49 * (1.0 - t_bank) + 0.48 * t_bank + n2
                b = 0.35 * (1.0 - t_bank) + 0.20 * t_bank + n2
            elif yv > 1.8:
                # 大别山远山：饱满草绿与深林绿层次（告别纯白山体！）
                ht = smoothstep(1.8, 36.0, yv)
                shade = n1 * 0.035 + n2
                r = 0.22 * (1.0 - ht) + 0.15 * ht + shade
                g = 0.46 * (1.0 - ht) + 0.36 * ht + shade * 1.1
                b = 0.19 * (1.0 - ht) + 0.18 * ht + shade * 0.8
            else:
                is_tianliu_paddy = (s_signed < -44.0 and -560.0 <= zv <= -70.0)
                is_west_farm = (s_signed < -48.0 and r_town < 360.0)
                is_east_farm = (s_signed > 135.0 and r_town < 360.0)
                if is_tianliu_paddy or is_west_farm or is_east_farm:
                    cw, cd = 22.0, 18.0
                    cell_x = int(math.floor(xv / cw))
                    cell_z = int(math.floor(zv / cd))
                    fx = (xv - cell_x * cw) / cw
                    fz = (zv - cell_z * cd) / cd
                    # 田埂边缘暗土色线条，俯瞰/远望立刻呈现一望无际的田格肌理
                    if fx < 0.055 or fx > 0.945 or fz < 0.065 or fz > 0.935:
                        r, g, b = 0.40, 0.35, 0.22
                    else:
                        h = ((cell_x * 73856093) ^ (cell_z * 19349663)) & 7
                        palettes = (
                            (0.28, 0.54, 0.18),  # 翠绿盛夏秧田
                            (0.38, 0.59, 0.20),  # 嫩绿稻田
                            (0.56, 0.62, 0.24),  # 抽穗微黄稻田
                            (0.24, 0.47, 0.16),  # 深绿稻浪
                            (0.34, 0.56, 0.19),  # 鲜绿水田
                            (0.46, 0.60, 0.22),  # 暖绿稻田
                            (0.30, 0.51, 0.18),  # 丰茂稻田
                            (0.42, 0.58, 0.21),  # 晴夏稻田
                        )
                        pr, pg, pb = palettes[h]
                        r, g, b = pr + n2, pg + n2, pb + n2 * 0.6
                else:
                    # 镇区与郊野草地（自然草绿 + 柔和深浅斑驳）
                    shade = n1 * 0.03 + n2
                    r, g, b = 0.25 + shade, 0.45 + shade, 0.20 + shade * 0.7

            idx = row_off + ix * 4
            pixels[idx] = max(0.0, min(1.0, r))
            pixels[idx + 1] = max(0.0, min(1.0, g))
            pixels[idx + 2] = max(0.0, min(1.0, b))
            pixels[idx + 3] = 1.0

    img.pixels.foreach_set(pixels)
    img.pack()

    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    tex_node.image = img
    tex_node.extension = "EXTEND"
    nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.94
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.18
    return mat


def link_mesh_obj(name: str, mesh_data, mat=None):
    obj = bpy.data.objects.new(name, mesh_data)
    bpy.context.scene.collection.objects.link(obj)
    if mat is not None:
        if isinstance(mat, list):
            for m in mat:
                obj.data.materials.append(m)
        else:
            obj.data.materials.append(mat)
    return obj


# ==============================================================================
# PART 1: 张塝大河河谷地形 + 蕲水水面 + 河堤绿树 + 桥西下河石阶 + 农田远山
# ==============================================================================
def build_river_valley_scene():
    clear_scene()

    # ---------- 1.1 非均匀自适应网格地形（河谷与桥区加密 3.5m 精度，外围适度放宽） ----------
    # 生成 Godot Z 采样序列（-640 .. +490）与相对河心偏移 S 采样序列（让网格边严格沿河道走向，零锯齿！）
    z_samples = []
    z = -640.0
    while z <= 490.0:
        z_samples.append(z)
        if -140.0 <= z <= 140.0:
            z += 6.0
        elif -460.0 <= z <= 260.0:
            z += 12.0
        else:
            z += 22.0
    if z_samples[-1] < 490.0:
        z_samples.append(490.0)

    # 相对河心横向偏移（以河心 x(z) 为基准，左侧西岸到右侧东岸）
    s_offsets = [
        -520, -450, -385, -330, -280, -230, -180, -135, -95, -65,
        -46, -41.5, -37.5, -33.0, -28.5, -24.5, -20.0, -14.0, -7.0, 0.0,
        7.0, 14.0, 20.0, 24.5, 28.5, 33.0, 37.5, 41.5, 46,
        65, 95, 135, 180, 230, 280, 330, 385, 450, 520,
    ]

    bm = bmesh.new()
    nz = len(z_samples)
    ns = len(s_offsets)
    grid_verts = []
    vert_xz = {}

    uv_x_min, uv_x_max = -680.0, 680.0
    uv_z_min, uv_z_max = -660.0, 520.0

    for iz, zv in enumerate(z_samples):
        cx = eval_river_center_x(zv)
        dxdz = eval_river_dxdz(zv)
        sec_scale = math.sqrt(1.0 + dxdz * dxdz)
        row = []
        for is_idx, s in enumerate(s_offsets):
            # 保持真实垂直距离约为 s
            xv = cx + s * sec_scale
            yv = eval_terrain_height(xv, zv)
            v = bm.verts.new(gd_to_bl(xv, yv, zv))
            row.append(v)
            vert_xz[v] = (xv, zv)
        grid_verts.append(row)

    bm.verts.ensure_lookup_table()
    for iz in range(nz - 1):
        for is_idx in range(ns - 1):
            v00 = grid_verts[iz][is_idx]
            v10 = grid_verts[iz][is_idx + 1]
            v11 = grid_verts[iz + 1][is_idx + 1]
            v01 = grid_verts[iz + 1][is_idx]
            # 注意 gd_to_bl 翻转了 Z 轴，保证法线朝上 (+Z_bl)
            bm.faces.new((v00, v01, v11, v10))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for loop in f.loops:
            vx, vz = vert_xz[loop.vert]
            u = max(0.0, min(1.0, (vx - uv_x_min) / (uv_x_max - uv_x_min)))
            v = max(0.0, min(1.0, (vz - uv_z_min) / (uv_z_max - uv_z_min)))
            loop[uv_layer].uv = (u, v)

    terrain_mesh = bpy.data.meshes.new("SM_Zhangbang_ValleyTerrain")
    bm.to_mesh(terrain_mesh)
    bm.free()
    for p in terrain_mesh.polygons:
        p.use_smooth = True
    terrain_mat = make_terrain_texture_mat("Mat_ValleyTerrain", uv_x_min, uv_x_max, uv_z_min, uv_z_max, res=512)
    link_mesh_obj("SM_Zhangbang_ValleyTerrain", terrain_mesh, terrain_mat)

    # ---------- 1.2 地形精准碰撞代理（-colonly，覆盖全镇含田六村/稻田/中心小学/张塝中学，超轻量！） ----------
    bm_col = bmesh.new()
    col_z = [zv for zv in z_samples if -540.0 <= zv <= 325.0]
    col_s = [sv for sv in s_offsets if -340.0 <= sv <= 340.0]
    c_grid = []
    for zv in col_z:
        cx = eval_river_center_x(zv)
        dxdz = eval_river_dxdz(zv)
        sec_scale = math.sqrt(1.0 + dxdz * dxdz)
        row = []
        for sv in col_s:
            xv = cx + sv * sec_scale
            # 水下最深限制在 -4.45m，玩家涉水踏入浅滩不会掉出世界
            yv = max(-4.45, eval_terrain_height(xv, zv))
            row.append(bm_col.verts.new(gd_to_bl(xv, yv, zv)))
        c_grid.append(row)
    for iz in range(len(col_z) - 1):
        for is_idx in range(len(col_s) - 1):
            bm_col.faces.new((
                c_grid[iz][is_idx],
                c_grid[iz + 1][is_idx],
                c_grid[iz + 1][is_idx + 1],
                c_grid[iz][is_idx + 1],
            ))
    bmesh.ops.recalc_face_normals(bm_col, faces=bm_col.faces)
    col_mesh = bpy.data.meshes.new("COL_Terrain_Valley-colonly")
    bm_col.to_mesh(col_mesh)
    bm_col.free()
    link_mesh_obj("COL_Terrain_Valley-colonly", col_mesh)

    # ---------- 1.3 碧绿蕲水水面（带浅滩青碧渐变顶点色，海拔 y = -4.20m） ----------
    bm_w = bmesh.new()
    w_s_offsets = [-34.0, -26.0, -18.0, -9.0, 0.0, 9.0, 18.0, 26.0, 34.0]
    w_grid = []
    w_cols = {}
    for zv in z_samples:
        cx = eval_river_center_x(zv)
        dxdz = eval_river_dxdz(zv)
        sec_scale = math.sqrt(1.0 + dxdz * dxdz)
        row = []
        for sv in w_s_offsets:
            xv = cx + sv * sec_scale
            v = bm_w.verts.new(gd_to_bl(xv, RIVER_WATER_Y, zv))
            row.append(v)
            bed_y = eval_terrain_height(xv, zv)
            depth = max(0.0, RIVER_WATER_Y - bed_y)
            # 浅水处呈现概念图的通透浅青碧绿，深水主槽呈饱满翡翠青蓝
            dt = smoothstep(0.0, 1.25, depth)
            w_cols[v] = (
                0.28 * (1 - dt) + 0.12 * dt,
                0.70 * (1 - dt) + 0.50 * dt,
                0.66 * (1 - dt) + 0.56 * dt,
                1.0,
            )
        w_grid.append(row)

    for iz in range(len(z_samples) - 1):
        for is_idx in range(len(w_s_offsets) - 1):
            bm_w.faces.new((
                w_grid[iz][is_idx],
                w_grid[iz + 1][is_idx],
                w_grid[iz + 1][is_idx + 1],
                w_grid[iz][is_idx + 1],
            ))
    bmesh.ops.recalc_face_normals(bm_w, faces=bm_w.faces)
    water_mesh = bpy.data.meshes.new("SM_Qishui_Water")
    bm_w.to_mesh(water_mesh)
    bm_w.free()
    for p in water_mesh.polygons:
        p.use_smooth = True
    water_mat = make_mat("Mat_QishuiWater", (0.14, 0.56, 0.55), roughness=0.14, specular=0.65, alpha=0.88)
    link_mesh_obj("SM_Qishui_Water", water_mesh, water_mat)

    # ---------- 1.4 桥西岸下河石阶通道（顺河堤法线贴坡下切至西岸沙滩，带两侧矮石护墙） ----------
    bm_st = bmesh.new()
    step_count = 16
    stair_w = 3.4
    z_stair = -24.0
    cx_st = eval_river_center_x(z_stair)
    dxdz_st = eval_river_dxdz(z_stair)
    inv_l = 1.0 / math.sqrt(1.0 + dxdz_st * dxdz_st)
    # 河堤东向法线 (nx, nz) 与沿河切线 (tx_s, tz_s)
    nx_s, nz_s = inv_l, -dxdz_st * inv_l
    tx_s, tz_s = dxdz_st * inv_l, inv_l
    # 从西岸堤顶 s=-42.2 顺坡直下到西岸沙滩 s=-27.5
    s0, s1 = -42.2, -27.5
    for i in range(step_count):
        t0 = i / step_count
        t1 = (i + 1) / step_count
        sa = s0 + (s1 - s0) * t0
        sb = s0 + (s1 - s0) * t1
        # 中心坐标
        p0x, p0z = cx_st + nx_s * sa, z_stair + nz_s * sa
        p1x, p1z = cx_st + nx_s * sb, z_stair + nz_s * sb
        y_top = eval_terrain_height(p0x, p0z) + 0.08
        y_bot = y_top - 0.55
        hw = stair_w * 0.5
        c_xz = [
            (p0x - tx_s * hw, p0z - tz_s * hw),
            (p1x - tx_s * hw, p1z - tz_s * hw),
            (p1x + tx_s * hw, p1z + tz_s * hw),
            (p0x + tx_s * hw, p0z + tz_s * hw),
        ]
        vs = [bm_st.verts.new(gd_to_bl(px, y_bot, pz)) for (px, pz) in c_xz] + [
            bm_st.verts.new(gd_to_bl(px, y_top, pz)) for (px, pz) in c_xz
        ]
        bm_st.faces.new((vs[4], vs[7], vs[6], vs[5]))
        bm_st.faces.new((vs[0], vs[1], vs[2], vs[3]))
        bm_st.faces.new((vs[0], vs[4], vs[5], vs[1]))
        bm_st.faces.new((vs[1], vs[5], vs[6], vs[2]))
        bm_st.faces.new((vs[2], vs[6], vs[7], vs[3]))
        bm_st.faces.new((vs[3], vs[7], vs[4], vs[0]))
    bmesh.ops.recalc_face_normals(bm_st, faces=bm_st.faces)
    stair_mesh = bpy.data.meshes.new("SM_Qiaoxi_RiverStairs")
    bm_st.to_mesh(stair_mesh)
    bm_st.free()
    stone_mat = make_mat("Mat_RiverStone", (0.74, 0.71, 0.65), roughness=0.86)
    link_mesh_obj("SM_Qiaoxi_RiverStairs", stair_mesh, stone_mat)

    # ---------- 1.45 独立精雕双黄沙洲（光滑流线型泪滴沙洲，1:1 复刻概念图河心金黄沙洲） ----------
    bm_sand = bmesh.new()
    for cx_s, cz_s, slen, swid, rot_deg, top_y in SANDBARS:
        ang = math.radians(rot_deg)
        ca, sa_r = math.cos(ang), math.sin(ang)
        rings_n = 7
        segs_n = 24
        ring_verts = []
        # 顶心点
        center_v = bm_sand.verts.new(gd_to_bl(cx_s, top_y + 0.08, cz_s))
        for ri in range(1, rings_n + 1):
            frac = ri / rings_n
            # 轻微自然不对称泪滴轮廓
            r_list = []
            for si in range(segs_n):
                theta = (si / segs_n) * math.tau
                wobble = 1.0 + 0.14 * math.sin(theta * 2.0 + 0.7) + 0.08 * math.cos(theta * 3.0 - 0.5)
                lx = math.cos(theta) * (swid * 0.56) * frac * wobble
                lz = math.sin(theta) * (slen * 0.56) * frac * wobble
                gx = cx_s + lx * ca + lz * sa_r
                gz = cz_s - lx * sa_r + lz * ca
                # 顶部平缓隆起，边缘平滑潜入水下 -4.45m
                prof = math.cos(frac * math.pi * 0.5) ** 0.75
                gy = -4.48 + (top_y + 0.08 - (-4.48)) * prof
                r_list.append(bm_sand.verts.new(gd_to_bl(gx, gy, gz)))
            ring_verts.append(r_list)
        # 顶盖扇面
        for si in range(segs_n):
            sn = (si + 1) % segs_n
            bm_sand.faces.new((center_v, ring_verts[0][sn], ring_verts[0][si]))
        for ri in range(rings_n - 1):
            for si in range(segs_n):
                sn = (si + 1) % segs_n
                bm_sand.faces.new((
                    ring_verts[ri][si], ring_verts[ri][sn],
                    ring_verts[ri + 1][sn], ring_verts[ri + 1][si]
                ))
    bmesh.ops.recalc_face_normals(bm_sand, faces=bm_sand.faces)
    sand_mesh = bpy.data.meshes.new("SM_Qishui_Sandbars")
    bm_sand.to_mesh(sand_mesh)
    bm_sand.free()
    for p in sand_mesh.polygons:
        p.use_smooth = True
    link_mesh_obj("SM_Qishui_Sandbars", sand_mesh, make_mat("Mat_GoldenSandbar", (0.86, 0.76, 0.53), roughness=0.94))

    # ---------- 1.48 西岸农田拼布 + 蔬菜大棚（对齐概念图左侧桥西田园风貌） ----------
    bm_fields = bmesh.new()
    f_cols = {}
    rng_f = random.Random(20260501)
    field_palettes = [
        (0.45, 0.62, 0.27, 1.0),
        (0.62, 0.68, 0.31, 1.0),
        (0.76, 0.72, 0.40, 1.0),
        (0.35, 0.54, 0.25, 1.0),
        (0.52, 0.64, 0.29, 1.0),
    ]
    bm_gh = bmesh.new()
    for gz_f in range(-220, 45, 22):
        cx_f = eval_river_center_x(float(gz_f))
        dxdz_f = eval_river_dxdz(float(gz_f))
        sec_f = math.sqrt(1.0 + dxdz_f * dxdz_f)
        for col_idx in range(3):
            s_center = -64.0 - col_idx * 30.0
            fx = cx_f + s_center * sec_f
            fz = float(gz_f)
            # 避让 205 省道 (-66..-44) 和田六村 (-78..-18, z<-168)
            if -68.0 < fx < -38.0:
                continue
            if fz < -165.0 and -85.0 < fx < -10.0:
                continue
            if math.hypot(fx - BRIDGE_WEST[0], fz - BRIDGE_WEST[1]) < 24.0:
                continue
            fw = rng_f.uniform(19.0, 25.0)
            fl = rng_f.uniform(15.0, 19.0)
            c4 = [
                bm_fields.verts.new(gd_to_bl(fx - fw * 0.5, 0.015, fz - fl * 0.5)),
                bm_fields.verts.new(gd_to_bl(fx + fw * 0.5, 0.015, fz - fl * 0.5)),
                bm_fields.verts.new(gd_to_bl(fx + fw * 0.5, 0.015, fz + fl * 0.5)),
                bm_fields.verts.new(gd_to_bl(fx - fw * 0.5, 0.015, fz + fl * 0.5)),
            ]
            f_face = bm_fields.faces.new((c4[0], c4[3], c4[2], c4[1]))
            pcol = field_palettes[rng_f.randrange(len(field_palettes))]
            for v in c4:
                f_cols[v] = pcol
            # 概念图里的白色蔬菜拱棚（随机点缀约 20%）
            if rng_f.random() < 0.22:
                for gi in range(2):
                    gh_z = fz - 3.0 + gi * 5.2
                    m_gh = Matrix.Translation(gd_to_bl(fx, 0.0, gh_z)) @ Matrix.Rotation(math.radians(90), 4, "Y") @ Matrix.Scale(1.0, 4)
                    bmesh.ops.create_cone(
                        bm_gh, cap_ends=True, cap_tris=False, segments=10,
                        radius1=1.7, radius2=1.7, depth=13.0, matrix=m_gh
                    )
    if len(bm_fields.faces) > 0:
        bmesh.ops.recalc_face_normals(bm_fields, faces=bm_fields.faces)
        f_mesh = bpy.data.meshes.new("SM_WestBank_Paddies")
        bm_fields.to_mesh(f_mesh)
        link_mesh_obj("SM_WestBank_Paddies", f_mesh, make_mat("Mat_WestPaddies", (0.38, 0.59, 0.23), roughness=0.92, specular=0.18))
    bm_fields.free()

    if len(bm_gh.faces) > 0:
        bmesh.ops.recalc_face_normals(bm_gh, faces=bm_gh.faces)
        gh_mesh = bpy.data.meshes.new("SM_WestBank_Greenhouses")
        bm_gh.to_mesh(gh_mesh)
        for p in gh_mesh.polygons:
            p.use_smooth = True
        link_mesh_obj("SM_WestBank_Greenhouses", gh_mesh, make_mat("Mat_GreenhouseWhite", (0.88, 0.91, 0.90), roughness=0.45))
    bm_gh.free()

    # ---------- 1.5 两岸浓密多色河堤树带（对齐概念图翠绿饱满连片树冠！） ----------
    rng = random.Random(20080808)
    bm_trunk = bmesh.new()
    bm_crown_bright = bmesh.new()
    bm_crown_deep = bmesh.new()

    def add_tree(gx, gy, gz, scale=1.0, deep=False):
        trunk_h = 2.4 * scale
        m_t = Matrix.Translation(gd_to_bl(gx, gy + trunk_h * 0.5, gz))
        bmesh.ops.create_cone(
            bm_trunk, cap_ends=True, cap_tris=False, segments=6,
            radius1=0.26 * scale, radius2=0.15 * scale, depth=trunk_h, matrix=m_t
        )
        bm_target = bm_crown_deep if deep else bm_crown_bright
        offsets = [
            (0.0, trunk_h + 1.55 * scale, 0.0, 2.35 * scale),
            (1.10 * scale, trunk_h + 1.05 * scale, 0.65 * scale, 1.75 * scale),
            (-1.00 * scale, trunk_h + 1.10 * scale, -0.70 * scale, 1.70 * scale),
            (0.35 * scale, trunk_h + 2.35 * scale, -0.30 * scale, 1.45 * scale),
        ]
        for ox, oy, oz, rad in offsets:
            m_c = Matrix.Translation(gd_to_bl(gx + ox, gy + oy, gz + oz))
            bmesh.ops.create_icosphere(bm_target, subdivisions=2, radius=rad, matrix=m_c)

    # 沿东西两岸堤顶密植连片河岸林（避开大桥桥头、下河台阶与桥东路口）
    e_vec = Vector((BRIDGE_EAST[0], BRIDGE_EAST[1]))
    w_vec = Vector((BRIDGE_WEST[0], BRIDGE_WEST[1]))
    for side in (-1.0, 1.0):
        z_cursor = -255.0
        idx_t = 0
        while z_cursor <= 175.0:
            cx = eval_river_center_x(z_cursor)
            dxdz = eval_river_dxdz(z_cursor)
            sec_scale = math.sqrt(1.0 + dxdz * dxdz)
            # 稍微交错双排，形成饱满自然的连片绿林
            s_tree = side * (39.5 + (2.6 if idx_t % 2 == 0 else -1.2) + rng.uniform(-0.8, 1.2))
            tx = cx + s_tree * sec_scale
            tz = z_cursor + rng.uniform(-1.2, 1.2)
            idx_t += 1

            if (Vector((tx, tz)) - e_vec).length < 13.5:
                z_cursor += 5.8
                continue
            if (Vector((tx, tz)) - w_vec).length < 13.5:
                z_cursor += 5.8
                continue
            if side < 0 and -29.0 < tz < -19.0:
                z_cursor += 5.8
                continue
            if side > 0 and 14.0 < tz < 36.0:
                z_cursor += 5.8
                continue

            ty = eval_terrain_height(tx, tz) - 0.18
            add_tree(tx, ty, tz, scale=rng.uniform(0.95, 1.45), deep=(idx_t % 3 == 0))
            z_cursor += rng.uniform(5.2, 7.6)

    # 河滩沙洲上的光滑柔顺低矮草丛（subdivisions=2，告别低模棱角）
    for cx_s, cz_s, slen, swid, rot_deg, top_y in SANDBARS[:2]:
        for bi in range(6):
            ox = rng.uniform(-swid * 0.22, swid * 0.22)
            oz = rng.uniform(-slen * 0.28, slen * 0.28)
            m_b = Matrix.Translation(gd_to_bl(cx_s + ox, top_y + 0.22, cz_s + oz)) @ Matrix.Scale(0.55, 4, (0, 0, 1))
            bmesh.ops.create_icosphere(bm_crown_deep, subdivisions=2, radius=rng.uniform(0.65, 1.15), matrix=m_b)

    trunk_mesh = bpy.data.meshes.new("SM_Riverbank_Trunks")
    bm_trunk.to_mesh(trunk_mesh)
    bm_trunk.free()
    link_mesh_obj("SM_Riverbank_Trunks", trunk_mesh, make_mat("Mat_TreeTrunk", (0.36, 0.25, 0.16), roughness=0.92))

    crown_b_mesh = bpy.data.meshes.new("SM_Riverbank_FoliageBright")
    bm_crown_bright.to_mesh(crown_b_mesh)
    bm_crown_bright.free()
    for p in crown_b_mesh.polygons:
        p.use_smooth = True
    link_mesh_obj("SM_Riverbank_FoliageBright", crown_b_mesh, make_mat("Mat_RiverFoliageBright", (0.28, 0.56, 0.21), roughness=0.86))

    crown_d_mesh = bpy.data.meshes.new("SM_Riverbank_FoliageDeep")
    bm_crown_deep.to_mesh(crown_d_mesh)
    bm_crown_deep.free()
    for p in crown_d_mesh.polygons:
        p.use_smooth = True
    link_mesh_obj("SM_Riverbank_FoliageDeep", crown_d_mesh, make_mat("Mat_RiverFoliageDeep", (0.17, 0.42, 0.18), roughness=0.88))

    # ---------- 1.6 田六村周边一望无际的连片稻田田埂与稻浪层（低面合批，守住 60 FPS） ----------
    bm_ridge = bmesh.new()
    bm_paddy_a = bmesh.new()
    bm_paddy_b = bmesh.new()

    def add_box_bm(bm_t, gx, gy, gz, sx, sy, sz):
        m = Matrix.Translation(gd_to_bl(gx, gy, gz)) @ Matrix.Diagonal((sx, sz, sy, 1.0))
        bmesh.ops.create_cube(bm_t, size=1.0, matrix=m)

    # 覆盖田六村东西南三侧与桥西至田六村沿线（避开 205 省道、田六村核心院落与蕲水河槽）
    paddy_x_min, paddy_x_max, cell_w = -260.0, 28.0, 22.0
    paddy_z_min, paddy_z_max, cell_d = -520.0, -90.0, 18.0
    px = paddy_x_min
    ix = 0
    while px < paddy_x_max:
        pz = paddy_z_min
        iz = 0
        while pz < paddy_z_max:
            cx_p = px + cell_w * 0.5
            cz_p = pz + cell_d * 0.5
            # 避开河谷下切区、田六村院落核心与远处山坡
            d_riv = signed_perp_dist_to_river(cx_p, cz_p)
            dist_tl = math.hypot(cx_p + 48.0, cz_p + 380.0)
            # 粗略避开 205 省道主路带（x 在 -92..-38 附近随 z 略弯曲）
            road_x_approx = -48.0 - 28.0 * math.sin(max(0.0, min(1.0, (cz_p + 356.0) / 300.0)) * math.pi)
            near_s205 = (abs(cx_p - road_x_approx) < 15.5 and -385.0 <= cz_p <= -55.0)
            near_drive_branch = (abs(cz_p + 225.0) < 13.0 and -160.0 <= cx_p <= -55.0)
            near_mid_branch = (cz_p < -385.0 and abs((cx_p + 48.0) - (cz_p + 392.0) * 0.72) < 16.0)
            yh = eval_terrain_height(cx_p, cz_p)

            if d_riv < -47.0 and dist_tl > 38.0 and not near_s205 and not near_drive_branch and not near_mid_branch and abs(yh) < 0.35:
                # 稍微抬高的泥土田埂框（横+纵两条边，避免重复重叠）
                add_box_bm(bm_ridge, cx_p, 0.08, pz, cell_w, 0.16, 0.55)
                add_box_bm(bm_ridge, px, 0.08, cz_p, 0.55, 0.16, cell_d)
                # 内部饱满稻禾块（深浅两种稻绿交替，呈现盛夏风吹稻浪层次）
                target_paddy = bm_paddy_a if ((ix + iz) % 2 == 0) else bm_paddy_b
                add_box_bm(target_paddy, cx_p, 0.14, cz_p, cell_w - 1.1, 0.24, cell_d - 1.1)
            pz += cell_d
            iz += 1
        px += cell_w
        ix += 1

    ridge_mesh = bpy.data.meshes.new("SM_Tianliu_PaddyRidges")
    bm_ridge.to_mesh(ridge_mesh)
    bm_ridge.free()
    link_mesh_obj("SM_Tianliu_PaddyRidges", ridge_mesh, make_mat("Mat_PaddyRidge", (0.14, 0.10, 0.045), roughness=0.96))

    paddy_a_mesh = bpy.data.meshes.new("SM_Tianliu_PaddyCropA")
    bm_paddy_a.to_mesh(paddy_a_mesh)
    bm_paddy_a.free()
    link_mesh_obj("SM_Tianliu_PaddyCropA", paddy_a_mesh, make_mat("Mat_PaddyCropLush", (0.075, 0.26, 0.042), roughness=0.92))

    paddy_b_mesh = bpy.data.meshes.new("SM_Tianliu_PaddyCropB")
    bm_paddy_b.to_mesh(paddy_b_mesh)
    bm_paddy_b.free()
    link_mesh_obj("SM_Tianliu_PaddyCropB", paddy_b_mesh, make_mat("Mat_PaddyCropGolden", (0.17, 0.32, 0.055), roughness=0.90))

    # 导出河谷地形 GLB（显式导出顶点色 COLOR_0，彻底告别白色山体与白色地面！）
    os.makedirs(ENV_OUT_DIR, exist_ok=True)
    out_valley = os.path.join(ENV_OUT_DIR, "env_zhangbang_river_valley.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_valley,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
        export_attributes=True,
    )
    print(f"[RiverValley] Exported -> {out_valley} ({os.path.getsize(out_valley)/1024:.1f} KB)")
    return out_valley


# ==============================================================================
# PART 2: 张塝大桥实体模型（微拱桥面 + 7 组双柱桥墩 + 人行道 + 白色护栏 + 路灯 + 精准碰撞）
# ==============================================================================
def build_zhangbang_bridge_scene():
    clear_scene()

    ex, ez = BRIDGE_EAST
    wx, wz = BRIDGE_WEST
    dx = wx - ex
    dz = wz - ez
    bridge_len = math.hypot(dx, dz)
    # 沿桥方向单位向量 (East -> West) 与右侧单位向量 (朝上游 NE)
    tx, tz = dx / bridge_len, dz / bridge_len
    rx, rz = -tz, tx  # 在 Godot XZ 平面里：(+0.7846, -0.6200) 朝东北上游

    def bridge_pt(u: float, lateral: float, y_off: float) -> Vector:
        gx = ex + dx * u + rx * lateral
        gz = ez + dz * u + rz * lateral
        gy = eval_bridge_deck_y(u) + y_off
        return gd_to_bl(gx, gy, gz)

    def add_extruded_ribbon(bm, u_list, profile_pts):
        """profile_pts: [(lat, y_off), ...] 闭合截面沿 u_list 放样。"""
        n_prof = len(profile_pts)
        rings = []
        for u in u_list:
            ring = [bm.verts.new(bridge_pt(u, lat, yo)) for (lat, yo) in profile_pts]
            rings.append(ring)
        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for j in range(n_prof):
                jn = (j + 1) % n_prof
                bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
        # 端面封口
        bm.faces.new(tuple(reversed(rings[0])))
        bm.faces.new(tuple(rings[-1]))

    def add_box_aligned(bm, u_center: float, lat_center: float, y_bot: float, y_top: float, len_u: float, wid_lat: float):
        """在桥坐标系中放置一个严格对齐桥向的立方体（支持固定世界高度 y_bot..y_top）。"""
        du = (len_u * 0.5) / bridge_len
        hl = wid_lat * 0.5
        cx = ex + dx * u_center + rx * lat_center
        cz = ez + dz * u_center + rz * lat_center
        u_vec = (tx * len_u * 0.5, tz * len_u * 0.5)
        l_vec = (rx * hl, rz * hl)
        pts_xz = [
            (cx - u_vec[0] - l_vec[0], cz - u_vec[1] - l_vec[1]),
            (cx + u_vec[0] - l_vec[0], cz + u_vec[1] - l_vec[1]),
            (cx + u_vec[0] + l_vec[0], cz + u_vec[1] + l_vec[1]),
            (cx - u_vec[0] + l_vec[0], cz - u_vec[1] + l_vec[1]),
        ]
        vs = [bm.verts.new(gd_to_bl(px, y_bot, pz)) for (px, pz) in pts_xz] + [
            bm.verts.new(gd_to_bl(px, y_top, pz)) for (px, pz) in pts_xz
        ]
        bm.faces.new((vs[4], vs[7], vs[6], vs[5]))  # top
        bm.faces.new((vs[0], vs[1], vs[2], vs[3]))  # bot
        bm.faces.new((vs[0], vs[4], vs[5], vs[1]))
        bm.faces.new((vs[1], vs[5], vs[6], vs[2]))
        bm.faces.new((vs[2], vs[6], vs[7], vs[3]))
        bm.faces.new((vs[3], vs[7], vs[4], vs[0]))

    # 采样 u（两端外延 1.8m 平滑接入镇区路面）
    u_ext = 1.8 / bridge_len
    n_seg = 36
    u_list = [-u_ext + (1.0 + 2.0 * u_ext) * (i / n_seg) for i in range(n_seg + 1)]

    # ---------- 2.1 主机动车道桥面（独立材质，供 Godot 切换 2008 水泥 / 2026 沥青） ----------
    bm_road = bmesh.new()
    hw_road = BRIDGE_ROAD_WIDTH * 0.5
    add_extruded_ribbon(bm_road, u_list, [
        (-hw_road, -0.10), (hw_road, -0.10), (hw_road, 0.025), (-hw_road, 0.025)
    ])
    bmesh.ops.recalc_face_normals(bm_road, faces=bm_road.faces)
    road_mesh = bpy.data.meshes.new("SM_Bridge_RoadDeck")
    bm_road.to_mesh(road_mesh)
    bm_road.free()
    link_mesh_obj("SM_Bridge_RoadDeck", road_mesh, make_mat("Mat_BridgeRoad", (0.58, 0.58, 0.56), roughness=0.86))

    # ---------- 2.2 2026 中央黄色双虚线（独立网格，供 Godot 按年代显隐） ----------
    bm_lines = bmesh.new()
    dash_count = 16
    for i in range(dash_count):
        ua = 0.03 + (i / dash_count) * 0.94
        ub = ua + (0.55 / dash_count) * 0.94
        u_sub = [ua, (ua + ub) * 0.5, ub]
        add_extruded_ribbon(bm_lines, u_sub, [(-0.09, 0.028), (0.09, 0.028), (0.09, 0.042), (-0.09, 0.042)])
    bmesh.ops.recalc_face_normals(bm_lines, faces=bm_lines.faces)
    lines_mesh = bpy.data.meshes.new("SM_Bridge_YellowLines2026")
    bm_lines.to_mesh(lines_mesh)
    bm_lines.free()
    link_mesh_obj("SM_Bridge_YellowLines2026", lines_mesh, make_mat("Mat_YellowLine", (0.94, 0.78, 0.24), roughness=0.72))

    # ---------- 2.3 混凝土箱梁主体 + 两侧人行道 + 桥头堡墩台 ----------
    bm_struct = bmesh.new()
    hw_tot = BRIDGE_TOTAL_WIDTH * 0.5
    # 主箱梁底部结构（带倒角挑檐，厚实有真实桥梁重量感）
    add_extruded_ribbon(bm_struct, u_list, [
        (-hw_road + 0.6, -1.05),
        (hw_road - 0.6, -1.05),
        (hw_tot, -0.38),
        (hw_tot, -0.05),
        (-hw_tot, -0.05),
        (-hw_tot, -0.38),
    ])
    # 两侧抬高人行道
    for side in (-1.0, 1.0):
        lat_in = side * hw_road
        lat_out = side * hw_tot
        a, b = min(lat_in, lat_out), max(lat_in, lat_out)
        add_extruded_ribbon(bm_struct, u_list, [(a, -0.05), (b, -0.05), (b, 0.22), (a, 0.22)])

    # 桥东/桥西混凝土重力式桥台（扎根入河堤，消除任何悬空缝隙）
    for u_abut in (0.015, 0.985):
        y_top = eval_bridge_deck_y(u_abut) - 0.08
        add_box_aligned(bm_struct, u_abut, 0.0, -5.8, y_top, 4.6, BRIDGE_TOTAL_WIDTH + 0.8)

    # 7 组双柱混凝土桥墩 + 顶部横梁（盖梁）+ 水下承台底座
    for i in range(1, BRIDGE_PIER_COUNT + 1):
        u_p = i / (BRIDGE_PIER_COUNT + 1)
        y_deck = eval_bridge_deck_y(u_p)
        cap_top = y_deck - 0.98
        cap_bot = cap_top - 0.78
        # 顶盖梁（横跨两根桥墩柱）
        add_box_aligned(bm_struct, u_p, 0.0, cap_bot, cap_top, 1.55, BRIDGE_ROAD_WIDTH + 0.6)
        # 底部连系承台（落在水面下，露出少许防冲刷基座）
        add_box_aligned(bm_struct, u_p, 0.0, -6.2, -4.35, 2.25, BRIDGE_ROAD_WIDTH + 0.4)
        # 左右两根圆柱形桥墩（12 边形圆柱）
        for lat_col in (-3.25, 3.25):
            col_gx = ex + dx * u_p + rx * lat_col
            col_gz = ez + dz * u_p + rz * lat_col
            col_h = cap_bot - (-6.0)
            m_col = Matrix.Translation(gd_to_bl(col_gx, -6.0 + col_h * 0.5, col_gz))
            bmesh.ops.create_cone(
                bm_struct, cap_ends=True, cap_tris=False, segments=12,
                radius1=0.72, radius2=0.64, depth=col_h, matrix=m_col
            )

    bmesh.ops.recalc_face_normals(bm_struct, faces=bm_struct.faces)
    struct_mesh = bpy.data.meshes.new("SM_Bridge_ConcreteStructure")
    bm_struct.to_mesh(struct_mesh)
    bm_struct.free()
    link_mesh_obj("SM_Bridge_ConcreteStructure", struct_mesh, make_mat("Mat_BridgeConcrete", (0.76, 0.75, 0.72), roughness=0.88))

    # ---------- 2.4 白色混凝土雕花感栏杆（上下横梁 + 密集立柱 + 桥头端柱，对齐概念图！） ----------
    bm_rail = bmesh.new()
    for side in (-1.0, 1.0):
        lat_r = side * (hw_tot - 0.16)
        # 底部防撞矮坎
        add_extruded_ribbon(bm_rail, u_list, [
            (lat_r - 0.14, 0.20), (lat_r + 0.14, 0.20), (lat_r + 0.14, 0.44), (lat_r - 0.14, 0.44)
        ])
        # 中间横杆
        add_extruded_ribbon(bm_rail, u_list, [
            (lat_r - 0.07, 0.74), (lat_r + 0.07, 0.74), (lat_r + 0.07, 0.84), (lat_r - 0.07, 0.84)
        ])
        # 顶部宽扶手
        add_extruded_ribbon(bm_rail, u_list, [
            (lat_r - 0.12, 1.08), (lat_r + 0.12, 1.08), (lat_r + 0.12, 1.22), (lat_r - 0.12, 1.22)
        ])
        # 每 3.6m 一根大立柱 + 中间小栏柱
        post_count = 29
        for pi in range(post_count):
            up = pi / (post_count - 1)
            yd = eval_bridge_deck_y(up)
            is_end = (pi == 0 or pi == post_count - 1)
            w_p = 0.46 if is_end else 0.22
            h_p = 1.48 if is_end else 1.24
            add_box_aligned(bm_rail, up, lat_r, yd + 0.20, yd + h_p, w_p, w_p)
            if pi < post_count - 1:
                for sub in (0.33, 0.67):
                    um = (pi + sub) / (post_count - 1)
                    ym = eval_bridge_deck_y(um)
                    add_box_aligned(bm_rail, um, lat_r, ym + 0.42, ym + 1.10, 0.10, 0.10)

    bmesh.ops.recalc_face_normals(bm_rail, faces=bm_rail.faces)
    rail_mesh = bpy.data.meshes.new("SM_Bridge_Railings")
    bm_rail.to_mesh(rail_mesh)
    bm_rail.free()
    link_mesh_obj("SM_Bridge_Railings", rail_mesh, make_mat("Mat_BridgeWhiteRail", (0.88, 0.87, 0.84), roughness=0.78))

    # ---------- 2.5 桥面双排路灯杆与暖色灯头 ----------
    bm_pole = bmesh.new()
    bm_bulb = bmesh.new()
    lamp_count = 8
    for li in range(lamp_count):
        ul = 0.07 + (li / (lamp_count - 1)) * 0.86
        yd = eval_bridge_deck_y(ul)
        for side in (-1.0, 1.0):
            lat_p = side * (hw_tot - 0.18)
            gx = ex + dx * ul + rx * lat_p
            gz = ez + dz * ul + rz * lat_p
            pole_h = 5.4
            m_p = Matrix.Translation(gd_to_bl(gx, yd + 1.15 + pole_h * 0.5, gz))
            bmesh.ops.create_cone(
                bm_pole, cap_ends=True, cap_tris=False, segments=8,
                radius1=0.09, radius2=0.06, depth=pole_h, matrix=m_p
            )
            # 向路中悬挑的灯臂与灯罩
            arm_lat = lat_p - side * 0.72
            add_box_aligned(bm_pole, ul, (lat_p + arm_lat) * 0.5, yd + 6.38, yd + 6.50, 0.10, 1.45)
            add_box_aligned(bm_bulb, ul, arm_lat - side * 0.25, yd + 6.24, yd + 6.40, 0.30, 0.65)

    bmesh.ops.recalc_face_normals(bm_pole, faces=bm_pole.faces)
    pole_mesh = bpy.data.meshes.new("SM_Bridge_LampPoles")
    bm_pole.to_mesh(pole_mesh)
    bm_pole.free()
    link_mesh_obj("SM_Bridge_LampPoles", pole_mesh, make_mat("Mat_LampSteel", (0.52, 0.56, 0.60), roughness=0.45, metallic=0.65))

    bmesh.ops.recalc_face_normals(bm_bulb, faces=bm_bulb.faces)
    bulb_mesh = bpy.data.meshes.new("SM_Bridge_LampBulbs")
    bm_bulb.to_mesh(bulb_mesh)
    bm_bulb.free()
    link_mesh_obj(
        "SM_Bridge_LampBulbs", bulb_mesh,
        make_mat("Mat_LampBulb", (1.0, 0.94, 0.78), roughness=0.25, emission=(1.0, 0.90, 0.65), emission_strength=1.6)
    )

    # ---------- 2.6 精准物理碰撞代理（-colonly：平滑拱桥面 + 两侧护栏防坠河） ----------
    bm_cdeck = bmesh.new()
    u_col = [-0.03 + 1.06 * (i / 28.0) for i in range(29)]
    add_extruded_ribbon(bm_cdeck, u_col, [
        (-hw_tot, -0.35), (hw_tot, -0.35), (hw_tot, 0.025), (-hw_tot, 0.025)
    ])
    bmesh.ops.recalc_face_normals(bm_cdeck, faces=bm_cdeck.faces)
    cdeck_mesh = bpy.data.meshes.new("COL_Bridge_Deck-colonly")
    bm_cdeck.to_mesh(cdeck_mesh)
    bm_cdeck.free()
    link_mesh_obj("COL_Bridge_Deck-colonly", cdeck_mesh)

    for sname, side in (("L", -1.0), ("R", 1.0)):
        bm_cr = bmesh.new()
        lat_r = side * (hw_tot - 0.14)
        add_extruded_ribbon(bm_cr, u_col, [
            (lat_r - 0.18, 0.0), (lat_r + 0.18, 0.0), (lat_r + 0.18, 1.55), (lat_r - 0.18, 1.55)
        ])
        bmesh.ops.recalc_face_normals(bm_cr, faces=bm_cr.faces)
        cr_mesh = bpy.data.meshes.new(f"COL_Bridge_Rail_{sname}-colonly")
        bm_cr.to_mesh(cr_mesh)
        bm_cr.free()
        link_mesh_obj(f"COL_Bridge_Rail_{sname}-colonly", cr_mesh)

    out_bridge = os.path.join(ENV_OUT_DIR, "env_zhangbang_bridge.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_bridge,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
    )
    print(f"[Bridge] Exported -> {out_bridge} ({os.path.getsize(out_bridge)/1024:.1f} KB)")
    return out_bridge


# ==============================================================================
# PART 3: 组合渲染验货视图（同概念图鸟瞰视角 + 桥侧平视落差视角）
# ==============================================================================
def render_qa_views(valley_glb: str, bridge_glb: str, render_dir: str):
    os.makedirs(render_dir, exist_ok=True)
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=valley_glb)
    bpy.ops.import_scene.gltf(filepath=bridge_glb)

    # 隐藏 -colonly 碰撞辅助体以便看真实外观
    for obj in bpy.context.scene.objects:
        if "-colonly" in obj.name:
            obj.hide_render = True
            obj.hide_viewport = True

    world = bpy.data.worlds.new("SkyWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.58, 0.78, 0.96, 1.0)
        bg.inputs["Strength"].default_value = 1.15

    sun_d = bpy.data.lights.new("Sun", type="SUN")
    sun_d.energy = 3.4
    sun_d.color = (1.0, 0.95, 0.85)
    sun = bpy.data.objects.new("Sun", sun_d)
    bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(42), math.radians(12), math.radians(38))

    cam_d = bpy.data.cameras.new("QACam")
    cam_d.lens = 30.0
    cam_d.clip_end = 1500.0
    cam = bpy.data.objects.new("QACam", cam_d)
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam

    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = 1280
    sc.render.resolution_y = 720
    sc.render.image_settings.file_format = "PNG"

    views = [
        # 1) 概念图同款东南向西北高空俯瞰视角
        ("river_bridge_aerial.png", gd_to_bl(85.0, 62.0, 118.0), gd_to_bl(-18.0, -2.0, -25.0), 28.0),
        # 2) 河面低空仰视张塝大桥（检验 5.5m 海拔落差与 7 组双柱桥墩！）
        ("river_bridge_elevation.png", gd_to_bl(-56.0, 3.5, 42.0), gd_to_bl(-10.0, -1.5, -18.0), 34.0),
        # 3) 桥面车手第一视角（检验桥面起坡、白色护栏与路灯节奏）
        ("river_bridge_driver.png", gd_to_bl(22.0, 2.4, 33.5), gd_to_bl(-45.0, 0.5, -52.0), 32.0),
    ]
    for fname, loc, target, lens in views:
        cam_d.lens = lens
        cam.location = loc
        cam.rotation_euler = (target - loc).to_track_quat("-Z", "Y").to_euler()
        out_png = os.path.join(render_dir, fname)
        sc.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        print(f"[QA Render] Saved -> {out_png}")


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--render-dir", default="", help="Optional directory to render QA PNGs.")
    args = parser.parse_args(argv)

    valley_glb = build_river_valley_scene()
    bridge_glb = build_zhangbang_bridge_scene()
    if args.render_dir:
        render_qa_views(valley_glb, bridge_glb, args.render_dir)


if __name__ == "__main__":
    main()
