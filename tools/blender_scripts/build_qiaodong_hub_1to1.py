"""
《归乡 way-back-home》Blender 5.3 参数化精建脚本 ②：
1:1 还原航拍概念图 —— 桥东五岔路口广场、抬高石砌三角绿岛公园、
桥头弧形转角绿标主楼、东口蓝牌转角楼、沿街 2~4 层鄂东乡镇楼群（共享楼壳 + 2008/2026 双年代底商层）、
中景红蓝屋顶民居群与远景塑胶操场。

坐标约定：
  全程使用 Godot 世界坐标 (X_gd, Y_gd, Z_gd)，经 gd_to_bl(x, y, z) -> (x, -z, y)
  精确对齐张塝大桥桥东头 (16, 26) 与 town_chunks.json 路网。

输出：
  - assets/models/environment/env_qiaodong_hub.glb
  - 可选同概念图角度全景合图渲染（--render-dir <dir>）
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


def gd_to_bl(x: float, y: float, z: float) -> Vector:
    return Vector((x, -z, y))


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color, roughness=0.84, metallic=0.0, specular=0.35, emission=None, emission_strength=0.0):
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
        if emission is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


class MeshCollector:
    """按材质分桶合并静态几何体，大幅压低 Draw Call（守住 Intel Iris Xe 60 FPS）。"""
    def __init__(self, prefix: str = "SM"):
        self.prefix = prefix
        self.buckets = {}  # mat_name -> (bmesh, material)

    def get_bm(self, mat_name: str, mat_obj) -> bmesh.types.BMesh:
        if mat_name not in self.buckets:
            self.buckets[mat_name] = (bmesh.new(), mat_obj)
        return self.buckets[mat_name][0]

    def add_local_box(self, mat_name: str, mat_obj, cx, cy, cz, yaw_deg, lx, ly, lz, sx, sy, sz):
        """
        在局部坐标系（原点 (cx, cy, cz)，Godot 绕 Y 旋转 yaw_deg）放置一个盒子：
        lx, ly, lz 为盒子中心在局部坐标的位置，sx, sy, sz 为长/高/深。
        """
        bm = self.get_bm(mat_name, mat_obj)
        rad = math.radians(yaw_deg)
        ca, sa = math.cos(rad), math.sin(rad)

        def to_world(px, py, pz):
            # Godot Y 旋转：x' = x*cos + z*sin, z' = -x*sin + z*cos
            wx = cx + px * ca + pz * sa
            wz = cz - px * sa + pz * ca
            return gd_to_bl(wx, cy + py, wz)

        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        c_local = [
            (lx - hx, ly - hy, lz - hz),
            (lx + hx, ly - hy, lz - hz),
            (lx + hx, ly - hy, lz + hz),
            (lx - hx, ly - hy, lz + hz),
            (lx - hx, ly + hy, lz - hz),
            (lx + hx, ly + hy, lz - hz),
            (lx + hx, ly + hy, lz + hz),
            (lx - hx, ly + hy, lz + hz),
        ]
        vs = [bm.verts.new(to_world(*p)) for p in c_local]
        bm.faces.new((vs[4], vs[7], vs[6], vs[5]))  # top
        bm.faces.new((vs[0], vs[1], vs[2], vs[3]))  # bot
        bm.faces.new((vs[0], vs[4], vs[5], vs[1]))
        bm.faces.new((vs[1], vs[5], vs[6], vs[2]))
        bm.faces.new((vs[2], vs[6], vs[7], vs[3]))
        bm.faces.new((vs[3], vs[7], vs[4], vs[0]))

    def add_local_hip_roof(self, mat_name: str, mat_obj, cx, cy, cz, yaw_deg, lx, y_base, lz, sx, sz, ridge_h, ridge_inset=2.2):
        """带出檐的四坡歇山/庑殿感坡屋顶（还原鄂东乡镇彩色瓦顶与铁皮顶）。"""
        bm = self.get_bm(mat_name, mat_obj)
        rad = math.radians(yaw_deg)
        ca, sa = math.cos(rad), math.sin(rad)

        def to_world(px, py, pz):
            wx = cx + px * ca + pz * sa
            wz = cz - px * sa + pz * ca
            return gd_to_bl(wx, cy + py, wz)

        hx = sx * 0.5 + 0.35
        hz = sz * 0.5 + 0.35
        rx = max(0.3, hx - min(ridge_inset, hx * 0.65))
        # 底圈 4 角
        b0 = bm.verts.new(to_world(lx - hx, y_base, lz - hz))
        b1 = bm.verts.new(to_world(lx + hx, y_base, lz - hz))
        b2 = bm.verts.new(to_world(lx + hx, y_base, lz + hz))
        b3 = bm.verts.new(to_world(lx - hx, y_base, lz + hz))
        # 屋脊两端
        t0 = bm.verts.new(to_world(lx - rx, y_base + ridge_h, lz))
        t1 = bm.verts.new(to_world(lx + rx, y_base + ridge_h, lz))
        # 4 个坡面 + 底盖
        bm.faces.new((b0, b1, t1, t0))  # back slope
        bm.faces.new((b2, b3, t0, t1))  # front slope
        bm.faces.new((b1, b2, t1))      # right hip
        bm.faces.new((b3, b0, t0))      # left hip
        bm.faces.new((b0, b3, b2, b1))  # bottom cap

    def add_polygon_prism(self, mat_name: str, mat_obj, pts_xz, y_bot, y_top):
        """按 Godot XZ 逆时针/顺时针多边形挤出棱柱（用于广场路面、三角绿岛台基、草坪）。"""
        bm = self.get_bm(mat_name, mat_obj)
        n = len(pts_xz)
        bot_v = [bm.verts.new(gd_to_bl(px, y_bot, pz)) for (px, pz) in pts_xz]
        top_v = [bm.verts.new(gd_to_bl(px, y_top, pz)) for (px, pz) in pts_xz]
        bm.faces.new(tuple(top_v))
        bm.faces.new(tuple(reversed(bot_v)))
        for i in range(n):
            ni = (i + 1) % n
            bm.faces.new((bot_v[i], bot_v[ni], top_v[ni], top_v[i]))

    def commit_all(self, parent_empty=None, smooth_names=None):
        smooth_names = smooth_names or set()
        created = []
        for mat_name, (bm, mat_obj) in self.buckets.items():
            if len(bm.faces) == 0:
                bm.free()
                continue
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            obj_name = f"{self.prefix}_{mat_name}"
            mesh = bpy.data.meshes.new(obj_name)
            bm.to_mesh(mesh)
            bm.free()
            if mat_name in smooth_names:
                for p in mesh.polygons:
                    p.use_smooth = True
            obj = bpy.data.objects.new(obj_name, mesh)
            bpy.context.scene.collection.objects.link(obj)
            if mat_obj is not None:
                obj.data.materials.append(mat_obj)
            if parent_empty is not None:
                obj.parent = parent_empty
            created.append(obj)
        return created


def rounded_polygon(corners_xz, radius=2.6, arc_steps=4):
    """对多边形顶点做圆角倒圆，生成柔顺的三角绿岛/广场边界点集。"""
    n = len(corners_xz)
    out = []
    for i in range(n):
        p_prev = Vector(corners_xz[(i - 1) % n])
        p_curr = Vector(corners_xz[i])
        p_next = Vector(corners_xz[(i + 1) % n])
        d1 = (p_prev - p_curr)
        d2 = (p_next - p_curr)
        l1, l2 = d1.length, d2.length
        r = min(radius, l1 * 0.35, l2 * 0.35)
        v1 = d1.normalized()
        v2 = d2.normalized()
        a = p_curr + v1 * r
        b = p_curr + v2 * r
        # 二次贝塞尔平滑圆角
        for s in range(arc_steps + 1):
            t = s / arc_steps
            pt = (1 - t) * (1 - t) * a + 2 * (1 - t) * t * p_curr + t * t * b
            out.append((pt.x, pt.y))
    return out


# ==============================================================================
# 建筑精建函数：鄂东乡镇沿街 2~4 层骑楼/商住楼（共享楼壳 + 双年代底商）
# ==============================================================================
def build_town_shophouse(
    shell_col: MeshCollector,
    era08_col: MeshCollector,
    era26_col: MeshCollector,
    col_bm: bmesh.types.BMesh,
    mats: dict,
    cx: float,
    cz: float,
    yaw_deg: float,
    width: float,
    depth: float,
    floors: int,
    wall_mat_key: str,
    roof_mat_key: str,
    sign08_color_key: str,
    sign26_color_key: str,
    has_balcony: bool = True,
    roof_type: str = "hip",
    is_landmark_corner: bool = False,
    big_billboard: bool = False,
):
    """
    构建一栋细节丰富的鄂东乡镇商住楼：
    - 局部 +Z 为正面朝街立面！
    - 底层 3.8m 退台店面门柱 + 玻璃橱窗 + 门头底梁
    - 上层每层 3.1m：窗洞凹框 + 深青蓝玻璃 + 白色窗台 + 楼层腰线 + 外挑阳台护栏
    - 顶部出檐彩色坡屋顶或平顶女儿墙+彩钢雨棚
    - 2008 / 2026 双年代独立底商招牌与雨棚
    """
    gf_h = 3.85
    fl_h = 3.10
    total_h = gf_h + (floors - 1) * fl_h
    hz = depth * 0.5

    # 1) 碰撞盒（紧凑包络楼体主体，不向外凸出阻塞人行道）
    rad = math.radians(yaw_deg)
    ca, sa = math.cos(rad), math.sin(rad)
    hx_c, hz_c = width * 0.49, depth * 0.49
    pts_c = [
        (-hx_c, 0.0, -hz_c), (hx_c, 0.0, -hz_c), (hx_c, 0.0, hz_c), (-hx_c, 0.0, hz_c),
        (-hx_c, total_h, -hz_c), (hx_c, total_h, -hz_c), (hx_c, total_h, hz_c), (-hx_c, total_h, hz_c),
    ]
    vs_c = [col_bm.verts.new(gd_to_bl(cx + px * ca + pz * sa, py, cz - px * sa + pz * ca)) for (px, py, pz) in pts_c]
    col_bm.faces.new((vs_c[4], vs_c[7], vs_c[6], vs_c[5]))
    col_bm.faces.new((vs_c[0], vs_c[1], vs_c[2], vs_c[3]))
    col_bm.faces.new((vs_c[0], vs_c[4], vs_c[5], vs_c[1]))
    col_bm.faces.new((vs_c[1], vs_c[5], vs_c[6], vs_c[2]))
    col_bm.faces.new((vs_c[2], vs_c[6], vs_c[7], vs_c[3]))
    col_bm.faces.new((vs_c[3], vs_c[7], vs_c[4], vs_c[0]))

    # 2) 主体墙壳（略微内收 0.25m 留出骑楼门柱与腰线层次）
    shell_col.add_local_box(
        wall_mat_key, mats[wall_mat_key],
        cx, 0.0, cz, yaw_deg,
        0.0, total_h * 0.5, -0.10,
        width, total_h, depth - 0.20
    )

    # 3) 底层商铺门柱 + 深色橱窗玻璃门面
    bay_count = max(2, int(round(width / 3.6)))
    bay_w = width / bay_count
    # 底层基座踢脚
    shell_col.add_local_box(
        "ConcreteTrim", mats["ConcreteTrim"],
        cx, 0.0, cz, yaw_deg,
        0.0, 0.22, hz - 0.02,
        width + 0.08, 0.44, 0.22
    )
    for bi in range(bay_count + 1):
        px = -width * 0.5 + bi * bay_w
        shell_col.add_local_box(
            "ConcreteTrim", mats["ConcreteTrim"],
            cx, 0.0, cz, yaw_deg,
            px, gf_h * 0.5, hz - 0.05,
            0.46, gf_h, 0.46
        )
    # 底层门面玻璃/卷帘门底色
    shell_col.add_local_box(
        "ShopGlass", mats["ShopGlass"],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h * 0.44, hz - 0.14,
        width - 0.60, gf_h * 0.74, 0.14
    )

    # 4) 各层水平装饰腰线 & 二层以上窗户阵列 + 阳台
    for fl in range(1, floors):
        y_fl = gf_h + (fl - 1) * fl_h
        # 楼层挑出腰线
        shell_col.add_local_box(
            "ConcreteTrim", mats["ConcreteTrim"],
            cx, 0.0, cz, yaw_deg,
            0.0, y_fl, hz + 0.06,
            width + 0.16, 0.24, 0.26
        )
        # 窗户（正面 + 背面简窗）
        win_cols = max(2, int(round(width / 2.6)))
        win_step = (width - 1.2) / win_cols
        for wi in range(win_cols):
            wx = -(width - 1.2) * 0.5 + (wi + 0.5) * win_step
            wy = y_fl + fl_h * 0.54
            # 白色窗框
            shell_col.add_local_box(
                "WindowFrame", mats["WindowFrame"],
                cx, 0.0, cz, yaw_deg,
                wx, wy, hz + 0.02,
                1.48, 1.56, 0.14
            )
            # 深蓝反光玻璃
            shell_col.add_local_box(
                "WindowGlass", mats["WindowGlass"],
                cx, 0.0, cz, yaw_deg,
                wx, wy, hz + 0.07,
                1.28, 1.36, 0.08
            )
            # 突出窗台
            shell_col.add_local_box(
                "ConcreteTrim", mats["ConcreteTrim"],
                cx, 0.0, cz, yaw_deg,
                wx, wy - 0.82, hz + 0.12,
                1.60, 0.12, 0.24
            )
            # 背面窗口（防绕后看穿成白墙）
            shell_col.add_local_box(
                "WindowGlass", mats["WindowGlass"],
                cx, 0.0, cz, yaw_deg,
                wx, wy, -hz - 0.02,
                1.22, 1.28, 0.10
            )
        # 外挑小阳台（给中间楼层增加立体剪影）
        if has_balcony and fl == 1 and width >= 9.0:
            bal_w = min(width * 0.45, 5.2)
            shell_col.add_local_box(
                "ConcreteTrim", mats["ConcreteTrim"],
                cx, 0.0, cz, yaw_deg,
                0.0, y_fl + 0.10, hz + 0.55,
                bal_w, 0.20, 1.10
            )
            shell_col.add_local_box(
                "BalconyRail", mats["BalconyRail"],
                cx, 0.0, cz, yaw_deg,
                0.0, y_fl + 0.65, hz + 1.04,
                bal_w, 0.92, 0.10
            )

    # 5) 屋顶檐口 + 彩色坡屋顶（还原概念图蓝/红/灰屋顶天际线！）
    shell_col.add_local_box(
        "ConcreteTrim", mats["ConcreteTrim"],
        cx, 0.0, cz, yaw_deg,
        0.0, total_h + 0.15, 0.0,
        width + 0.36, 0.32, depth + 0.36
    )
    if roof_type == "hip":
        shell_col.add_local_hip_roof(
            roof_mat_key, mats[roof_mat_key],
            cx, 0.0, cz, yaw_deg,
            0.0, total_h + 0.28, 0.0,
            width, depth, ridge_h=2.25, ridge_inset=2.4
        )
    elif roof_type == "flat_shed":
        # 鄂东常见平顶加蓝色/红褐色防漏彩钢坡棚（概念图随处可见！）
        shell_col.add_local_box(
            "ConcreteTrim", mats["ConcreteTrim"],
            cx, 0.0, cz, yaw_deg,
            0.0, total_h + 0.55, 0.0,
            width + 0.10, 0.65, depth + 0.10
        )
        shell_col.add_local_hip_roof(
            roof_mat_key, mats[roof_mat_key],
            cx, 0.0, cz, yaw_deg,
            0.0, total_h + 0.85, 0.0,
            width * 0.86, depth * 0.82, ridge_h=1.55, ridge_inset=1.6
        )

    # 6) 桥头标志性绿色弧角塔楼附加装饰（概念图正中央 C 位主楼！）
    if is_landmark_corner:
        # 顶部淡蓝银色多面攒尖帽顶 + 绿色立面竖招牌框
        shell_col.add_local_box(
            "WallWhite", mats["WallWhite"],
            cx, 0.0, cz, yaw_deg,
            0.0, total_h + 0.9, 0.0,
            width * 0.72, 1.8, depth * 0.72
        )
        shell_col.add_local_hip_roof(
            "RoofSteelBlue", mats["RoofSteelBlue"],
            cx, 0.0, cz, yaw_deg,
            0.0, total_h + 1.8, 0.0,
            width * 0.78, depth * 0.78, ridge_h=2.4, ridge_inset=0.8
        )

    # 7) 二楼 & 三楼临街大幅商业广告牌（白天清晰彩印，晚上 19:00 后统一亮灯！）
    # 二楼广告牌：每栋连排临街楼二楼居中悬挂宽幅广告牌 + 金属边框
    bb2_w = width * 0.78
    bb2_h = 1.65
    bb2_y = gf_h + fl_h * 0.56
    shell_col.add_local_box(
        "BillboardFrame", mats["BillboardFrame"],
        cx, 0.0, cz, yaw_deg,
        0.0, bb2_y, hz + 0.14,
        bb2_w + 0.22, bb2_h + 0.22, 0.14
    )
    era08_col.add_local_box(
        sign08_color_key, mats[sign08_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, bb2_y, hz + 0.22,
        bb2_w, bb2_h, 0.10
    )
    era26_col.add_local_box(
        sign26_color_key, mats[sign26_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, bb2_y, hz + 0.22,
        bb2_w, bb2_h, 0.10
    )

    # 三楼广告牌：所有 ≥3 层临街楼在三楼挂大幅市场/商贸广告牌（支持夜间 19:00 同步亮灯）
    if floors >= 3:
        bb3_w = width * (0.86 if (big_billboard or is_landmark_corner) else 0.70)
        bb3_h = 2.05 if (big_billboard or is_landmark_corner) else 1.55
        bb3_y = gf_h + fl_h * 1.56
        # 选用对比色灯箱让二楼与三楼广告牌色彩层次分明
        alt08 = {"Sign08Red": "Sign08Blue", "Sign08Blue": "Sign08Yellow", "Sign08Green": "Sign08Red", "Sign08Yellow": "Sign08Green"}.get(sign08_color_key, "Sign08Blue")
        alt26 = {"Sign26RedLit": "Sign26BlueLit", "Sign26BlueLit": "Sign26GoldLit", "Sign26GreenLit": "Sign26RedLit", "Sign26GoldLit": "Sign26BlueLit"}.get(sign26_color_key, "Sign26BlueLit")
        shell_col.add_local_box(
            "BillboardFrame", mats["BillboardFrame"],
            cx, 0.0, cz, yaw_deg,
            0.0, bb3_y, hz + 0.14,
            bb3_w + 0.24, bb3_h + 0.24, 0.14
        )
        era08_col.add_local_box(
            alt08, mats[alt08],
            cx, 0.0, cz, yaw_deg,
            0.0, bb3_y, hz + 0.22,
            bb3_w, bb3_h, 0.10
        )
        era26_col.add_local_box(
            alt26, mats[alt26],
            cx, 0.0, cz, yaw_deg,
            0.0, bb3_y, hz + 0.22,
            bb3_w, bb3_h, 0.10
        )

    # 8) 双年代一楼底商门头招牌与雨棚（同一栋楼壳，切 2008 / 2026 无缝换店招！）
    # 2008：复古窄条喷绘店招 + 斜面布艺遮阳篷
    era08_col.add_local_box(
        sign08_color_key, mats[sign08_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 0.35, hz + 0.14,
        width * 0.96, 0.95, 0.18
    )
    era08_col.add_local_box(
        "Awning08", mats["Awning08"],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 1.05, hz + 0.85,
        width * 0.96, 0.16, 1.55
    )

    # 2026：加宽现代高亮亚克力灯箱招牌 + 简洁深灰铝板雨棚
    era26_col.add_local_box(
        sign26_color_key, mats[sign26_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 0.28, hz + 0.16,
        width * 0.98, 1.25, 0.22
    )
    era26_col.add_local_box(
        "Awning26", mats["Awning26"],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 1.05, hz + 0.72,
        width * 0.96, 0.14, 1.25
    )


def build_qiaodong_hub_scene():
    clear_scene()

    # ======================== 统一概念图暖阳调色板 ========================
    mats = {
        # 建筑外墙（鄂东乡镇瓷砖/粉刷墙真实色系）
        "WallWhite": make_mat("WallWhite", (0.89, 0.88, 0.84), roughness=0.84),
        "WallCream": make_mat("WallCream", (0.88, 0.82, 0.70), roughness=0.85),
        "WallOchre": make_mat("WallOchre", (0.82, 0.71, 0.56), roughness=0.86),
        "WallGrey": make_mat("WallGrey", (0.78, 0.79, 0.80), roughness=0.84),
        "WallBrick": make_mat("WallBrick", (0.76, 0.58, 0.48), roughness=0.88),
        "ConcreteTrim": make_mat("ConcreteTrim", (0.76, 0.75, 0.72), roughness=0.86),
        "WindowFrame": make_mat("WindowFrame", (0.93, 0.94, 0.95), roughness=0.55),
        "WindowGlass": make_mat("WindowGlass", (0.20, 0.34, 0.44), roughness=0.16, metallic=0.15, specular=0.75),
        "ShopGlass": make_mat("ShopGlass", (0.16, 0.22, 0.28), roughness=0.22, specular=0.65),
        "BalconyRail": make_mat("BalconyRail", (0.34, 0.38, 0.42), roughness=0.50, metallic=0.45),
        "BillboardFrame": make_mat("BillboardFrame", (0.24, 0.26, 0.30), roughness=0.55, metallic=0.40),
        "LampPole": make_mat("LampPole", (0.30, 0.33, 0.36), roughness=0.48, metallic=0.55),
        "LampBulb": make_mat("LampBulb", (1.0, 0.92, 0.72), roughness=0.25, emission=(1.0, 0.86, 0.54), emission_strength=0.05),

        # 屋顶（概念图标志性的青灰瓦 / 砖红瓦 / 蓝彩钢！饱和度适配 AgX/Godot ACES）
        "RoofSlate": make_mat("RoofSlate", (0.20, 0.23, 0.27), roughness=0.82),
        "RoofRed": make_mat("RoofRed", (0.62, 0.22, 0.16), roughness=0.78),
        "RoofBlue": make_mat("RoofBlue", (0.16, 0.40, 0.68), roughness=0.58, metallic=0.20),
        "RoofSteelBlue": make_mat("RoofSteelBlue", (0.38, 0.56, 0.68), roughness=0.52, metallic=0.25),

        # 2008 年底商招牌（柔和怀旧色）
        "Sign08Red": make_mat("Sign08Red", (0.72, 0.18, 0.15), roughness=0.78),
        "Sign08Green": make_mat("Sign08Green", (0.14, 0.48, 0.24), roughness=0.78),
        "Sign08Blue": make_mat("Sign08Blue", (0.16, 0.36, 0.64), roughness=0.78),
        "Sign08Yellow": make_mat("Sign08Yellow", (0.80, 0.58, 0.14), roughness=0.78),
        "Awning08": make_mat("Awning08", (0.70, 0.26, 0.20), roughness=0.88),

        # 2026 年底商灯箱（明亮自发光现代感）
        "Sign26RedLit": make_mat("Sign26RedLit", (0.90, 0.14, 0.18), roughness=0.35, emission=(0.90, 0.14, 0.18), emission_strength=0.45),
        "Sign26GreenLit": make_mat("Sign26GreenLit", (0.12, 0.62, 0.28), roughness=0.35, emission=(0.12, 0.62, 0.28), emission_strength=0.42),
        "Sign26BlueLit": make_mat("Sign26BlueLit", (0.10, 0.38, 0.84), roughness=0.35, emission=(0.10, 0.38, 0.84), emission_strength=0.45),
        "Sign26GoldLit": make_mat("Sign26GoldLit", (0.94, 0.68, 0.12), roughness=0.35, emission=(0.94, 0.68, 0.12), emission_strength=0.38),
        "Awning26": make_mat("Awning26", (0.20, 0.24, 0.30), roughness=0.60, metallic=0.25),

        # 广场与三角绿岛公园
        "PlazaRoad": make_mat("PlazaRoad", (0.60, 0.59, 0.56), roughness=0.86),
        "CrosswalkWhite": make_mat("CrosswalkWhite", (0.94, 0.94, 0.92), roughness=0.82),
        "ParkCurb": make_mat("ParkCurb", (0.80, 0.78, 0.72), roughness=0.86),
        "ParkPath": make_mat("ParkPath", (0.82, 0.75, 0.62), roughness=0.88),
        "ParkGrass": make_mat("ParkGrass", (0.18, 0.48, 0.16), roughness=0.90),
        "ParkHedge": make_mat("ParkHedge", (0.12, 0.38, 0.13), roughness=0.88),
        "ParkTrunk": make_mat("ParkTrunk", (0.30, 0.20, 0.12), roughness=0.92),
        "ScooterBody": make_mat("ScooterBody", (0.24, 0.36, 0.52), roughness=0.45, metallic=0.25),
        "ScooterRed": make_mat("ScooterRed", (0.76, 0.22, 0.20), roughness=0.45, metallic=0.20),
        "ScooterDark": make_mat("ScooterDark", (0.16, 0.17, 0.19), roughness=0.75),
        "TrackRed": make_mat("TrackRed", (0.72, 0.34, 0.26), roughness=0.88),
        "TrackGrass": make_mat("TrackGrass", (0.26, 0.58, 0.26), roughness=0.90),
    }

    # 节点分组：Shell（共用）、Era2008（复古底商）、Era2026（现代底商）
    root_shell = bpy.data.objects.new("Qiaodong_Shared", None)
    root_08 = bpy.data.objects.new("Qiaodong_Era2008", None)
    root_26 = bpy.data.objects.new("Qiaodong_Era2026", None)
    for r in (root_shell, root_08, root_26):
        bpy.context.scene.collection.objects.link(r)

    shell_col = MeshCollector("SM_QD_Shell")
    era08_col = MeshCollector("SM_QD_08")
    era26_col = MeshCollector("SM_QD_26")
    col_bm = bmesh.new()

    # ==========================================================================
    # 1. 桥东五岔路口整体平顺广场路面（无缝衔接 5 条干道，零硬折角！）
    # ==========================================================================
    plaza_apron = rounded_polygon([
        (10.0, 22.0),   # 桥东头左侧
        (23.0, 16.0),   # 桥头绿楼前
        (46.0, 16.0),   # 东北河街口
        (56.0, 32.0),   # 东大街北侧
        (54.0, 48.0),   # 东大街南侧 / 东南大楼前
        (42.0, 62.0),   # 236 省道东南口
        (24.0, 56.0),   # 236 省道西南侧
        (4.0, 48.0),    # 政府路西南口
        (4.0, 32.0),    # 桥南拐角前
    ], radius=4.5, arc_steps=4)
    # 单独建对象 SM_Qiaodong_PlazaRoad 以便 TownWorld 同步切换 2008 水泥 / 2026 沥青材质
    bm_pr = bmesh.new()
    bot_v = [bm_pr.verts.new(gd_to_bl(px, -0.02, pz)) for (px, pz) in plaza_apron]
    top_v = [bm_pr.verts.new(gd_to_bl(px, 0.026, pz)) for (px, pz) in plaza_apron]
    bm_pr.faces.new(tuple(top_v))
    for i in range(len(plaza_apron)):
        ni = (i + 1) % len(plaza_apron)
        bm_pr.faces.new((bot_v[i], bot_v[ni], top_v[ni], top_v[i]))
    bmesh.ops.recalc_face_normals(bm_pr, faces=bm_pr.faces)
    pr_mesh = bpy.data.meshes.new("SM_Qiaodong_PlazaRoad")
    bm_pr.to_mesh(pr_mesh)
    bm_pr.free()
    pr_obj = bpy.data.objects.new("SM_Qiaodong_PlazaRoad", pr_mesh)
    bpy.context.scene.collection.objects.link(pr_obj)
    pr_obj.data.materials.append(mats["PlazaRoad"])
    pr_obj.parent = root_shell

    # 5 处路口白色斑马线（条纹严格垂直于各自道路走向，与概念图 1:1 对齐！）
    crosswalk_spots = [
        # (cx, cz, yaw_deg, road_w)  局部 +Z 沿行车方向，条纹沿局部 X 排列
        (19.0, 29.2, -38.0, 9.2),   # 大桥入口斑马线（退在桥头前 3.8m）
        (39.0, 20.5, -54.0, 8.8),   # 东北沿河街斑马线
        (51.5, 39.5, 84.0, 9.2),    # 东市场大街斑马线
        (35.0, 54.5, -42.0, 10.2),  # 236 省道东南斑马线
        (7.5, 44.0, 32.0, 8.0),     # 西南政府路斑马线
    ]
    for cw_x, cw_z, cw_yaw, cw_w in crosswalk_spots:
        stripes = 7
        for si in range(stripes):
            off = -cw_w * 0.44 + (si / (stripes - 1)) * (cw_w * 0.88)
            shell_col.add_local_box(
                "CrosswalkWhite", mats["CrosswalkWhite"],
                cw_x, 0.0, cw_z, cw_yaw,
                off, 0.026, 0.0,
                0.52, 0.016, 2.8
            )

    # ==========================================================================
    # 2. 桥东核心地标：抬高石砌三角绿岛公园（1:1 复刻概念图正中三角公园！）
    # ==========================================================================
    tri_outer = rounded_polygon([(22.5, 32.5), (43.0, 31.0), (34.5, 47.0)], radius=3.2, arc_steps=5)
    tri_inner = rounded_polygon([(24.2, 33.4), (41.0, 32.2), (34.2, 45.2)], radius=2.4, arc_steps=5)
    tri_center = (33.3, 36.8)

    # 石砌路缘台基（高 0.28m）
    shell_col.add_polygon_prism("ParkCurb", mats["ParkCurb"], tri_outer, -0.05, 0.28)
    # 公园碰撞体（让车辆顺着三角绿岛外缘绕行，不可压穿花坛）
    n_t = len(tri_outer)
    tb = [col_bm.verts.new(gd_to_bl(px, 0.0, pz)) for (px, pz) in tri_outer]
    tt = [col_bm.verts.new(gd_to_bl(px, 0.9, pz)) for (px, pz) in tri_outer]
    col_bm.faces.new(tuple(tt))
    for i in range(n_t):
        ni = (i + 1) % n_t
        col_bm.faces.new((tb[i], tb[ni], tt[ni], tt[i]))

    # 内部抬高草坪
    shell_col.add_polygon_prism("ParkGrass", mats["ParkGrass"], tri_inner, 0.26, 0.38)
    # 内部石板步径（Y 形三叉曲径直通中心小圆坛，对齐概念图公园小路！）
    for tip in ((26.0, 34.2), (39.5, 33.2), (34.2, 43.8)):
        dxp = tip[0] - tri_center[0]
        dzp = tip[1] - tri_center[1]
        plen = math.hypot(dxp, dzp)
        pyaw = math.degrees(math.atan2(dxp, dzp))
        shell_col.add_local_box(
            "ParkPath", mats["ParkPath"],
            (tip[0] + tri_center[0]) * 0.5, 0.0, (tip[1] + tri_center[1]) * 0.5, pyaw,
            0.0, 0.395, 0.0,
            1.45, 0.06, plen
        )
    # 公园中心石砌花坛圈
    m_ring = Matrix.Translation(gd_to_bl(tri_center[0], 0.44, tri_center[1]))
    bmesh.ops.create_cone(
        shell_col.get_bm("ParkPath", mats["ParkPath"]),
        cap_ends=True, cap_tris=False, segments=16, radius1=2.4, radius2=2.3, depth=0.16, matrix=m_ring
    )

    # 三角公园内 1 棵中心大香樟 + 3 棵景观中树 + 12 簇修剪圆灌木
    def add_park_tree(gx, gy, gz, sc=1.0):
        bm_tr = shell_col.get_bm("ParkTrunk", mats["ParkTrunk"])
        bm_fo = shell_col.get_bm("ParkGrass", mats["ParkGrass"])
        th = 2.6 * sc
        bmesh.ops.create_cone(
            bm_tr, cap_ends=True, cap_tris=False, segments=7,
            radius1=0.26 * sc, radius2=0.14 * sc, depth=th,
            matrix=Matrix.Translation(gd_to_bl(gx, gy + th * 0.5, gz))
        )
        for ox, oy, oz, rad in (
            (0.0, th + 1.45 * sc, 0.0, 2.25 * sc),
            (0.95 * sc, th + 0.95 * sc, 0.55 * sc, 1.55 * sc),
            (-0.85 * sc, th + 1.05 * sc, -0.55 * sc, 1.50 * sc),
        ):
            bmesh.ops.create_icosphere(
                bm_fo, subdivisions=2, radius=rad,
                matrix=Matrix.Translation(gd_to_bl(gx + ox, gy + oy, gz + oz))
            )

    add_park_tree(tri_center[0], 0.48, tri_center[1], sc=1.22)
    add_park_tree(28.5, 0.36, 34.5, sc=0.72)
    add_park_tree(37.8, 0.36, 33.8, sc=0.76)
    add_park_tree(33.8, 0.36, 41.2, sc=0.70)

    bm_hedge = shell_col.get_bm("ParkHedge", mats["ParkHedge"])
    shrub_pts = [
        (25.2, 33.6), (27.4, 36.8), (30.2, 33.0), (32.5, 32.8),
        (35.8, 32.5), (39.6, 34.8), (38.2, 38.0), (36.4, 41.2),
        (31.4, 41.8), (29.8, 39.2), (35.5, 36.2), (31.5, 35.8),
    ]
    for sx_p, sz_p in shrub_pts:
        m_sh = Matrix.Translation(gd_to_bl(sx_p, 0.72, sz_p)) @ Matrix.Scale(0.68, 4, (0, 0, 1))
        bmesh.ops.create_icosphere(bm_hedge, subdivisions=2, radius=0.92, matrix=m_sh)

    # 概念图招牌细节：沿三角绿岛外圈整齐停放一排电动摩托/摩托车（低面氛围集群！）
    scooter_spots = []
    # 沿北边和东南边外沿排布 14 辆小电驴
    for i in range(6):
        t = 0.16 + (i / 5.0) * 0.68
        sx_m = 22.5 + (43.0 - 22.5) * t
        sz_m = 32.5 + (31.0 - 32.5) * t - 1.15
        scooter_spots.append((sx_m, sz_m, 175.0, i % 2 == 0))
    for i in range(5):
        t = 0.18 + (i / 4.0) * 0.64
        sx_m = 43.0 + (34.5 - 43.0) * t + 1.05
        sz_m = 31.0 + (47.0 - 31.0) * t + 0.65
        scooter_spots.append((sx_m, sz_m, -58.0, i % 2 == 1))
    for i in range(4):
        t = 0.22 + (i / 3.0) * 0.56
        sx_m = 22.5 + (34.5 - 22.5) * t - 1.05
        sz_m = 32.5 + (47.0 - 32.5) * t + 0.72
        scooter_spots.append((sx_m, sz_m, 50.0, i % 2 == 0))

    for mx, mz, myaw, is_red in scooter_spots:
        bkey = "ScooterRed" if is_red else "ScooterBody"
        # 车身踏板 + 坐垫 + 前挡风立板 + 车把 + 前后轮（近看也有小电驴剪影）
        shell_col.add_local_box(bkey, mats[bkey], mx, 0.0, mz, myaw, 0.0, 0.42, -0.08, 0.44, 0.24, 1.18)
        shell_col.add_local_box("ScooterDark", mats["ScooterDark"], mx, 0.0, mz, myaw, 0.0, 0.62, -0.26, 0.36, 0.16, 0.68)
        shell_col.add_local_box(bkey, mats[bkey], mx, 0.0, mz, myaw, 0.0, 0.68, 0.40, 0.42, 0.56, 0.22)
        shell_col.add_local_box("ScooterDark", mats["ScooterDark"], mx, 0.0, mz, myaw, 0.0, 0.98, 0.36, 0.64, 0.08, 0.10)
        shell_col.add_local_box("ScooterDark", mats["ScooterDark"], mx, 0.0, mz, myaw, 0.0, 0.22, 0.46, 0.14, 0.42, 0.42)
        shell_col.add_local_box("ScooterDark", mats["ScooterDark"], mx, 0.0, mz, myaw, 0.0, 0.22, -0.46, 0.14, 0.42, 0.42)

    # ==========================================================================
    # 3. 沿街紧密连排建筑群（严格面向各自街道、楼体零缝隙紧挨、一楼商户 + 二三楼广告牌！）
    # ==========================================================================
    buildings = []
    sign_records = []

    def add_building_with_signs(b_dict, label_1f=None, label_2f=None, label_3f=None):
        buildings.append(b_dict)
        rad = math.radians(b_dict["yaw_deg"])
        nx, nz = math.sin(rad), math.cos(rad)
        hz = b_dict["depth"] * 0.5
        if label_1f is not None:
            s08, s26 = label_1f
            sign_records.append({
                "pos": [round(b_dict["cx"] + nx * (hz + 0.32), 2), 3.55, round(b_dict["cz"] + nz * (hz + 0.32), 2)],
                "yaw": round(b_dict["yaw_deg"], 1),
                "s08": s08, "s26": s26, "tier": 1,
            })
        if label_2f is not None:
            s08, s26 = label_2f
            sign_records.append({
                "pos": [round(b_dict["cx"] + nx * (hz + 0.34), 2), 5.58, round(b_dict["cz"] + nz * (hz + 0.34), 2)],
                "yaw": round(b_dict["yaw_deg"], 1),
                "s08": s08, "s26": s26, "tier": 2,
            })
        if label_3f is not None and b_dict.get("floors", 3) >= 3:
            s08, s26 = label_3f
            sign_records.append({
                "pos": [round(b_dict["cx"] + nx * (hz + 0.34), 2), 8.68, round(b_dict["cz"] + nz * (hz + 0.34), 2)],
                "yaw": round(b_dict["yaw_deg"], 1),
                "s08": s08, "s26": s26, "tier": 3,
            })

    wall_cycle = ["WallWhite", "WallCream", "WallOchre", "WallGrey", "WallBrick"]
    roof_cycle = ["RoofRed", "RoofSlate", "RoofBlue", "RoofSteelBlue"]
    sign08_cycle = ["Sign08Red", "Sign08Blue", "Sign08Green", "Sign08Yellow"]
    sign26_cycle = ["Sign26RedLit", "Sign26BlueLit", "Sign26GreenLit", "Sign26GoldLit"]

    def add_street_row(p0, p1, side, setback, depth, start_along, shop_specs, row_seed=0):
        """
        沿街道 p0->p1 的一侧（side=+1 或 -1）生成严格面向街道、彼此零缝隙紧挨的连排商住楼。
        - outward normal: ox, oz = (-uz * side, ux * side)
        - front normal (朝向街道中心): nx, nz = -ox, -oz
        - yaw_deg = atan2(nx, nz)
        """
        dx = p1[0] - p0[0]
        dz = p1[1] - p0[1]
        seg_len = math.hypot(dx, dz)
        ux, uz = dx / seg_len, dz / seg_len
        ox, oz = -uz * side, ux * side
        nx, nz = -ox, -oz
        yaw_deg = math.degrees(math.atan2(nx, nz))
        cursor = start_along
        for idx, spec in enumerate(shop_specs):
            w = float(spec["w"])
            floors = int(spec.get("floors", 3))
            along = cursor + w * 0.5
            cx = p0[0] + ux * along + ox * (setback + depth * 0.5)
            cz = p0[1] + uz * along + oz * (setback + depth * 0.5)
            k = row_seed + idx
            b_dict = dict(
                cx=cx, cz=cz, yaw_deg=yaw_deg, width=w, depth=depth, floors=floors,
                wall_mat_key=spec.get("wall", wall_cycle[k % len(wall_cycle)]),
                roof_mat_key=spec.get("roof", roof_cycle[k % len(roof_cycle)]),
                sign08_color_key=spec.get("s08c", sign08_cycle[k % len(sign08_cycle)]),
                sign26_color_key=spec.get("s26c", sign26_cycle[k % len(sign26_cycle)]),
                has_balcony=False,  # 二三楼以醒目连排广告牌为主，避免阳台与广告牌穿插
                roof_type=spec.get("roof_type", "flat_shed" if idx % 2 == 1 else "hip"),
                is_landmark_corner=spec.get("landmark", False),
                big_billboard=spec.get("big_bb", idx % 2 == 0),
            )
            add_building_with_signs(
                b_dict,
                label_1f=spec.get("l1"),
                label_2f=spec.get("l2"),
                label_3f=spec.get("l3"),
            )
            cursor += w  # 零缝隙紧密相连！

    # 桥头正北 C 位绿标主楼（正对五岔路口广场，面向桥头）
    add_building_with_signs(
        dict(cx=25.5, cz=6.2, yaw_deg=-18.0, width=11.5, depth=9.5, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSteelBlue",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit",
             has_balcony=False, roof_type="flat_shed", is_landmark_corner=True),
        label_1f=("张塝百货供销社", "中国邮政 · 农业银行"),
        label_2f=("供销社综合门市", "惠民金融服务站"),
        label_3f=("张塝镇农贸百货大楼", "中国邮政储蓄 · 24H"),
    )

    # Row 1: 东北沿河商业街北排（严格面向东北街，无缝紧挨 6 栋）
    add_street_row(
        (40.0, 19.0), (118.0, -42.0), side=+1, setback=8.2, depth=9.0, start_along=-1.0,
        shop_specs=[
            {"w": 11.5, "floors": 3, "s08c": "Sign08Red", "s26c": "Sign26RedLit",
             "l1": ("张塝副食百货", "蜜雪冰城 · 张塝镇店"), "l2": ("烟酒副食批发部", "现磨咖啡 · 冰鲜柠檬水"), "l3": ("张塝桥东商业街", "蜜雪冰城 甜蜜蜜")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Blue", "s26c": "Sign26BlueLit",
             "l1": ("红星家电维修", "格力 · 美的专卖店"), "l2": ("彩电冰箱以旧换新", "全屋家电直销中心")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Green", "s26c": "Sign26GreenLit",
             "l1": ("张塝镇大药房", "益丰大药房 · 医保定点"), "l2": ("中西成药 惠民便民", "执业药师 24小时服务")},
            {"w": 11.5, "floors": 4, "s08c": "Sign08Yellow", "s26c": "Sign26GoldLit",
             "l1": ("顺风农资种子站", "金正大复合肥总代理"), "l2": ("化肥农药 良种直销", "乡村振兴农资服务中心"), "l3": ("蕲春农资大市场", "丰收万家 诚信经营")},
            {"w": 11.5, "floors": 3, "l1": ("宏达五金水暖", "公牛开关 · 管材批发"), "l2": ("装饰建材一站配齐", "全屋定制水电安装")},
            {"w": 11.5, "floors": 3, "l1": ("桥东大众早点", "老面馒头 · 牛肉面馆"), "l2": ("二楼特色家常小炒", "婚宴包席 空调雅座")},
        ], row_seed=1,
    )

    # Row 2: 东北沿河商业街南排（避开东大街交口，紧挨 5 栋面向东北街）
    add_street_row(
        (40.0, 19.0), (118.0, -42.0), side=-1, setback=8.2, depth=8.8, start_along=34.0,
        shop_specs=[
            {"w": 11.5, "floors": 3, "l1": ("东风理发店", "潮流造型 · 美容美发"), "l2": ("精致洗剪吹", "专业烫染护理")},
            {"w": 11.5, "floors": 3, "l1": ("兴旺粮油干货", "蕲春土特产商行"), "l2": ("菜籽油 · 蕲艾批发", "现榨香油 礼盒团购")},
            {"w": 11.5, "floors": 3, "l1": ("新世纪文具书店", "晨光文具 · 办公耗材"), "l2": ("中小学教辅资料", "图文快印 证件照")},
            {"w": 11.5, "floors": 3, "l1": ("永康摩托车行", "雅迪 · 爱玛电动车"), "l2": ("摩托维修配件", "以旧换新 售后无忧")},
            {"w": 11.5, "floors": 3, "l1": ("老街裁缝铺", "品牌男女装工厂店"), "l2": ("成衣修改定做", "换季特卖全场折扣")},
        ], row_seed=7,
    )

    # Row 3: 东市场大街北排（东口大蓝广告牌起无缝紧挨 7 栋，面向东大街）
    add_street_row(
        (52.0, 40.0), (180.0, 28.0), side=+1, setback=8.2, depth=9.0, start_along=16.0,
        shop_specs=[
            {"w": 12.0, "floors": 3, "big_bb": True, "s08c": "Sign08Blue", "s26c": "Sign26BlueLit",
             "l1": ("天天网吧 · 2元/小时", "百事有购物中心 · 超市"), "l2": ("张塝农贸综合大市场", "海尔家电 · 百货广场"), "l3": ("欢迎光临桥东大市场", "百事有购物广场 · 盛大开业")},
            {"w": 11.5, "floors": 3, "l1": ("通讯话费代办点", "中国移动 · 5G营业厅"), "l2": ("小灵通手机大卖场", "华为 · 荣耀授权店")},
            {"w": 11.5, "floors": 4, "l1": ("大众平价鞋城", "特步 · 鸿星尔克专柜"), "l2": ("男女皮鞋运动鞋", "国潮运动 品质之选")},
            {"w": 11.5, "floors": 3, "l1": ("桥东熟食卤味", "绝味鸭脖 · 现捞卤味"), "l2": ("喜庆烟酒糖茶", "地道风味 每日鲜卤")},
            {"w": 11.5, "floors": 3, "l1": ("光明眼镜钟表", "精准验光 · 眼镜超市"), "l2": ("学生配镜优惠", "防蓝光隐形专配")},
            {"w": 11.5, "floors": 3, "l1": ("顺意床上用品", "水星家纺 · 婚庆棉被"), "l2": ("弹棉花 · 喜被定制", "品质家纺 温馨万家")},
            {"w": 11.5, "floors": 3, "l1": ("康乐诊所", "张塝口腔 · 牙科诊所"), "l2": ("便民医疗服务", "专业洁牙种植")},
        ], row_seed=12,
    )

    # Row 4: 东市场大街南排（无缝紧挨 7 栋，正对北排面向东大街）
    add_street_row(
        (52.0, 40.0), (180.0, 28.0), side=-1, setback=8.2, depth=9.0, start_along=18.0,
        shop_specs=[
            {"w": 12.0, "floors": 3, "big_bb": True, "s08c": "Sign08Red", "s26c": "Sign26RedLit",
             "l1": ("春风商贸城", "张塝综合商贸城 · 零食很忙"), "l2": ("服装百货 批发零售", "量贩零食 开心选购"), "l3": ("桥东综合商贸中心", "逛桥东市场 享实惠生活")},
            {"w": 11.5, "floors": 3, "l1": ("鑫源茶庄", "大别山云雾名茶"), "l2": ("新茶上市 礼盒批发", "产地直供 欢迎品茗")},
            {"w": 11.5, "floors": 3, "l1": ("张塝照相馆", "微风摄影 · 全家福"), "l2": ("彩照冲印 婚纱艺术", "高端旅拍 证件精修")},
            {"w": 11.5, "floors": 3, "l1": ("利民副食批发", "好又多生鲜超市"), "l2": ("烟酒饮料 整箱批发", "新鲜蔬果 天天平价")},
            {"w": 11.5, "floors": 3, "l1": ("旺角台球厅", "星牌台球 · 休闲棋牌"), "l2": ("二楼台球 欢迎切磋", "空调包间 24小时营业")},
            {"w": 11.5, "floors": 3, "l1": ("诚实建材瓷砖", "马可波罗瓷砖卫浴"), "l2": ("地板油漆 室内装潢", "一站式整装展厅")},
            {"w": 11.5, "floors": 3, "l1": ("金穗蛋糕房", "现烤面包 · 生日蛋糕"), "l2": ("传统糕点 现做现卖", "手工烘焙 甜蜜时刻")},
        ], row_seed=19,
    )

    # Row 5: 236 省道（夜市/往中心小学方向）西南侧连排商铺（严格面向 236 省道东北方向！零缝隙！）
    add_street_row(
        (36.0, 56.0), (123.0, 152.0), side=+1, setback=10.5, depth=9.0, start_along=12.0,
        shop_specs=[
            {"w": 11.5, "floors": 3, "s08c": "Sign08Yellow", "s26c": "Sign26GoldLit",
             "l1": ("老王五金杂货", "桥东夜市大排档 · 冰啤"), "l2": ("烟酒冷饮 宵夜供应", "桥东炭火烧烤一条街"), "l3": ("桥东农贸夜市街区", "越夜越热闹 · 欢迎光临")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Green", "s26c": "Sign26GreenLit",
             "l1": ("张塝土菜馆", "蕲春老字号土菜馆"), "l2": ("地道吊锅 腊肉鲜鱼", "二楼大包间 聚餐首选")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Blue", "s26c": "Sign26BlueLit",
             "l1": ("捷安特自行车行", "菜鸟驿站 · 快递超市"), "l2": ("凤凰永久 车胎修补", "全镇快递 寄取便捷")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Red", "s26c": "Sign26RedLit",
             "l1": ("桥东宾馆 · 旅社", "张塝商务快捷酒店"), "l2": ("热水空调 干净实惠", "舒适大床 停车方便"), "l3": ("桥东旅社 欢迎入住", "张塝快捷酒店 · 24H")},
            {"w": 11.5, "floors": 3, "l1": ("新潮音像店", "名创优品 · 日用百货"), "l2": ("磁带VCD 流行金曲", "精品百货 时尚生活")},
            {"w": 11.5, "floors": 3, "l1": ("学子书店", "文博教育 · 书画培训"), "l2": ("课外读物 文具批发", "专注青少年素质教育")},
        ], row_seed=26,
    )

    # Row 6: 236 省道东北侧连排商铺（严格面向 236 省道西南方向！正对西南排，零缝隙！）
    add_street_row(
        (36.0, 56.0), (123.0, 152.0), side=-1, setback=10.5, depth=9.0, start_along=18.0,
        shop_specs=[
            {"w": 11.5, "floors": 3, "s08c": "Sign08Red", "s26c": "Sign26RedLit",
             "l1": ("桥东夜市冷饮厅", "古茗 · 霸王茶姬镇店"), "l2": ("刨冰绿豆沙 消暑佳品", "现萃原叶鲜奶茶"), "l3": ("清凉一夏 夜市广场", "桥东美食新地标")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Blue", "s26c": "Sign26BlueLit",
             "l1": ("红叶录像厅", "极速电竞网咖 · 2F"), "l2": ("港片武侠 每日连映", "高端显卡 畅爽开黑")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Green", "s26c": "Sign26GreenLit",
             "l1": ("惠民粮店", "钱大妈 · 社区生鲜"), "l2": ("大米面粉 现称现卖", "不卖隔夜肉 每日新鲜")},
            {"w": 11.5, "floors": 3, "s08c": "Sign08Yellow", "s26c": "Sign26GoldLit",
             "l1": ("大众澡堂 · 理发", "足浴养生 · 艾灸馆"), "l2": ("热水淋浴 舒心解乏", "正宗蕲春艾灸理疗")},
            {"w": 11.5, "floors": 3, "l1": ("飞翔电脑维修", "数码装机 · 监控安装"), "l2": ("宽带办理 耗材配件", "智能安防 一站服务")},
            {"w": 11.5, "floors": 3, "l1": ("香满园米粉店", "沙县小吃 · 兰州拉面"), "l2": ("手工现煮 经济实惠", "营养快餐 全天供应")},
        ], row_seed=32,
    )

    # Row 7: 西南政府路西侧连排商铺（严格面向政府路，稳坐东岸平地，零缝隙！）
    add_street_row(
        (7.0, 45.0), (-44.0, 120.0), side=-1, setback=7.6, depth=8.2, start_along=2.0,
        shop_specs=[
            {"w": 11.0, "floors": 3, "s08c": "Sign08Red", "s26c": "Sign26RedLit",
             "l1": ("桥南早点铺", "华阳土菜 · 特色早点"), "l2": ("热干面豆浆 现炸油条", "河鲜土菜 家庭聚餐")},
            {"w": 11.0, "floors": 3, "l1": ("顺达汽修配", "途虎养车 · 轮胎洗车"), "l2": ("电瓶更换 补胎保养", "专业快修 安心出行")},
            {"w": 11.0, "floors": 3, "l1": ("桥南供销门市", "美宜佳 · 24H便利店"), "l2": ("日用烟酒 便民超市", "随时随地 便利生活")},
            {"w": 11.0, "floors": 3, "l1": ("恒信铝合金门窗", "断桥铝封阳台定制"), "l2": ("防盗网护栏加工", "静音节能 品质门窗")},
            {"w": 11.0, "floors": 3, "l1": ("老张修鞋配钥匙", "便民家政 · 开锁配钥"), "l2": ("专业维修 热情服务", "全镇上门 快速响应")},
        ], row_seed=38,
    )

    # Row 8: 西南政府路东侧连排商铺（面向政府路，紧挨 4 栋）
    add_street_row(
        (7.0, 45.0), (-44.0, 120.0), side=+1, setback=7.6, depth=8.4, start_along=24.0,
        shop_specs=[
            {"w": 11.0, "floors": 3, "l1": ("张塝农机配件", "农机补贴服务站"), "l2": ("拖拉机收割机配件", "现代化农业机械")},
            {"w": 11.0, "floors": 3, "l1": ("好再来饭店", "柴火灶农家乐"), "l2": ("经济快餐 欢迎品尝", "乡土味道 宾至如归")},
            {"w": 11.0, "floors": 3, "l1": ("华美布艺窗帘", "全屋软装窗帘城"), "l2": ("上门测量 免费安装", "精致布艺 装点新家")},
            {"w": 11.0, "floors": 3, "l1": ("和平烟酒店", "名烟名酒 喜宴团购"), "l2": ("正品保障 诚信经营", "礼盒批发 全镇配送")},
        ], row_seed=44,
    )

    for b in buildings:
        build_town_shophouse(shell_col, era08_col, era26_col, col_bm, mats, **b)

    # ==========================================================================
    # 3.5 桥东五条街道双侧路灯（灯杆 + 晚 19:00 后自动亮起的暖黄灯头！）
    # ==========================================================================
    lamp_positions = []

    def add_street_lamp(gx, gz, yaw_deg):
        rad = math.radians(yaw_deg)
        nx, nz = math.sin(rad), math.cos(rad)
        # 金属灯杆（高 6.0m）
        shell_col.add_local_box("LampPole", mats["LampPole"], gx, 0.0, gz, yaw_deg, 0.0, 3.0, 0.0, 0.16, 6.0, 0.16)
        # 挑臂（伸向路面 1.4m）
        shell_col.add_local_box("LampPole", mats["LampPole"], gx, 0.0, gz, yaw_deg, 0.0, 5.95, 0.72, 0.10, 0.10, 1.45)
        # 发光灯头（供 Godot 晚 19:00 后点亮自发光！）
        shell_col.add_local_box("LampBulb", mats["LampBulb"], gx, 0.0, gz, yaw_deg, 0.0, 5.82, 1.38, 0.42, 0.14, 0.62)
        bx = gx + nx * 1.38
        bz = gz + nz * 1.38
        lamp_positions.append([round(bx, 2), 5.65, round(bz, 2)])

    lamp_streets = [
        ((40.0, 19.0), (118.0, -42.0), 5.8, 8.0, 88.0, 22.0),   # 东北沿河街
        ((52.0, 40.0), (170.0, 29.0), 6.0, 18.0, 102.0, 22.0),  # 东市场大街
        ((36.0, 56.0), (123.0, 152.0), 6.6, 16.0, 96.0, 22.0),  # 236 省道夜市街
        ((7.0, 45.0), (-44.0, 120.0), 5.2, 12.0, 72.0, 22.0),   # 西南政府路
    ]
    for p0, p1, lat, s_start, s_end, step in lamp_streets:
        dx, dz = p1[0] - p0[0], p1[1] - p0[1]
        slen = math.hypot(dx, dz)
        ux, uz = dx / slen, dz / slen
        cur = s_start
        while cur <= s_end:
            for side in (-1, 1):
                ox, oz = -uz * side, ux * side
                nx, nz = -ox, -oz
                lyaw = math.degrees(math.atan2(nx, nz))
                lx = p0[0] + ux * cur + ox * lat
                lz = p0[1] + uz * cur + oz * lat
                add_street_lamp(lx, lz, lyaw)
            cur += step
    # 三角绿岛广场补 3 盏核心路灯
    for px, pz, pyaw in ((23.0, 32.0, -135.0), (42.5, 31.0, 120.0), (34.5, 46.5, 10.0)):
        add_street_lamp(px, pz, pyaw)

    # ==========================================================================
    # 4. 概念图右上中景标志物：绿色操场与红褐跑道（位于东北街北侧后排教学楼旁）
    # ==========================================================================
    tr_cx, tr_cz, tr_yaw = 96.0, -76.0, -35.0
    shell_col.add_local_box("TrackRed", mats["TrackRed"], tr_cx, 0.0, tr_cz, tr_yaw, 0.0, 0.025, 0.0, 34.0, 0.05, 19.0)
    shell_col.add_local_box("TrackGrass", mats["TrackGrass"], tr_cx, 0.0, tr_cz, tr_yaw, 0.0, 0.045, 0.0, 26.0, 0.05, 12.5)

    # ==========================================================================
    # 5. 沿街行道树（退在广场外缘与后院空地，绝不挡商铺门面或路网）
    # ==========================================================================
    street_trees = [
        (17.0, 12.0, 0.82), (48.0, 15.0, 0.78), (58.0, 30.0, 0.76),
        (16.0, 49.0, 0.80), (45.0, 56.0, 0.78), (74.0, -54.0, 0.90),
    ]
    for stx, stz, stsc in street_trees:
        add_park_tree(stx, 0.0, stz, sc=stsc)

    # 导出招牌与路灯精确世界坐标 JSON 供 town_world.gd 挂载文字与 19:00 夜间灯光
    os.makedirs(ENV_OUT_DIR, exist_ok=True)
    meta_path = os.path.join(ENV_OUT_DIR, "qiaodong_signs_and_lamps.json")
    with open(meta_path, "w", encoding="utf-8") as mf:
        json.dump({"signs": sign_records, "lamps": lamp_positions}, mf, ensure_ascii=False, indent=2)
    print(f"[QiaodongHub] Exported signs({len(sign_records)}) & lamps({len(lamp_positions)}) -> {meta_path}")

    # 提交所有分桶网格与碰撞代理
    shell_col.commit_all(parent_empty=root_shell, smooth_names={"ParkGrass", "ParkHedge"})
    era08_col.commit_all(parent_empty=root_08)
    era26_col.commit_all(parent_empty=root_26)

    bmesh.ops.recalc_face_normals(col_bm, faces=col_bm.faces)
    col_mesh = bpy.data.meshes.new("COL_Qiaodong_Buildings-colonly")
    col_bm.to_mesh(col_mesh)
    col_bm.free()
    col_obj = bpy.data.objects.new("COL_Qiaodong_Buildings-colonly", col_mesh)
    bpy.context.scene.collection.objects.link(col_obj)
    col_obj.parent = root_shell

    os.makedirs(ENV_OUT_DIR, exist_ok=True)
    out_hub = os.path.join(ENV_OUT_DIR, "env_qiaodong_hub.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_hub,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
    )
    print(f"[QiaodongHub] Exported -> {out_hub} ({os.path.getsize(out_hub)/1024:.1f} KB)")
    return out_hub


# ==============================================================================
# 同概念图角度全景联调渲染（河谷 + 张塝大桥 + 桥东 1:1 街区 三合一同框！）
# ==============================================================================
def render_combined_qa(render_dir: str):
    os.makedirs(render_dir, exist_ok=True)
    clear_scene()
    for fname in (
        "env_zhangbang_river_valley.glb",
        "env_zhangbang_bridge.glb",
        "env_qiaodong_hub.glb",
    ):
        p = os.path.join(ENV_OUT_DIR, fname)
        if os.path.exists(p):
            bpy.ops.import_scene.gltf(filepath=p)

    # 隐藏碰撞代理 & 隐藏 2008 招牌（展示更贴近概念图的 2026 彩色招牌态）
    for obj in bpy.context.scene.objects:
        if "-colonly" in obj.name or obj.name.startswith("SM_QD_08"):
            obj.hide_render = True
            obj.hide_viewport = True

    world = bpy.data.worlds.new("SkyWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.56, 0.78, 0.98, 1.0)
        bg.inputs["Strength"].default_value = 1.15

    sun_d = bpy.data.lights.new("Sun", type="SUN")
    sun_d.energy = 3.5
    sun_d.color = (1.0, 0.94, 0.82)
    sun = bpy.data.objects.new("Sun", sun_d)
    bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(40), math.radians(15), math.radians(32))

    cam_d = bpy.data.cameras.new("QACam")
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
        # 1) 1:1 概念图同款东南高空鸟瞰（前景三角绿岛 + 左侧张塝大桥与碧绿大河 + 中景楼群与操场）
        ("qiaodong_concept_match.png", gd_to_bl(68.0, 44.0, 92.0), gd_to_bl(8.0, 2.0, 4.0), 26.0),
        # 2) 桥东路口人眼平视视角（站在三角绿岛南侧看桥头绿标楼与张塝大桥）
        ("qiaodong_street_level.png", gd_to_bl(40.0, 3.2, 56.0), gd_to_bl(18.0, 3.5, 16.0), 30.0),
        # 3) 俯瞰正交感检查建筑与路口间距（验证零堵路、零穿模）
        ("qiaodong_topdown.png", gd_to_bl(35.0, 145.0, 42.0), gd_to_bl(32.0, 0.0, 30.0), 34.0),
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
    parser.add_argument("--render-dir", default="", help="Optional directory to render combined QA PNGs.")
    args = parser.parse_args(argv)

    build_qiaodong_hub_scene()
    if args.render_dir:
        render_combined_qa(args.render_dir)


if __name__ == "__main__":
    main()
