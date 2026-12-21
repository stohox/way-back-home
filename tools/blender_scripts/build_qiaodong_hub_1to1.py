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
        # 标志性二三层竖向绿底招牌块
        era08_col.add_local_box(
            "Sign08Green", mats["Sign08Green"],
            cx, 0.0, cz, yaw_deg,
            0.0, gf_h + 2.6, hz + 0.18,
            3.6, 3.8, 0.24
        )
        era26_col.add_local_box(
            "Sign26GreenLit", mats["Sign26GreenLit"],
            cx, 0.0, cz, yaw_deg,
            0.0, gf_h + 2.6, hz + 0.18,
            3.8, 4.0, 0.26
        )

    # 7) 东口标志性巨大蓝色广告牌转角楼（概念图右侧路口 C 位主楼！）
    if big_billboard:
        era08_col.add_local_box(
            "Sign08Blue", mats["Sign08Blue"],
            cx, 0.0, cz, yaw_deg,
            0.0, gf_h + 2.5, hz + 0.22,
            width * 0.82, 3.2, 0.24
        )
        era26_col.add_local_box(
            "Sign26BlueLit", mats["Sign26BlueLit"],
            cx, 0.0, cz, yaw_deg,
            0.0, gf_h + 2.5, hz + 0.22,
            width * 0.86, 3.4, 0.26
        )

    # 8) 双年代底商门头招牌与雨棚（同一栋楼壳，切 2008 / 2026 无缝换店招！）
    # 2008：复古窄条喷绘店招 + 斜面布艺遮阳篷
    era08_col.add_local_box(
        sign08_color_key, mats[sign08_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 0.35, hz + 0.14,
        width * 0.92, 0.95, 0.18
    )
    era08_col.add_local_box(
        "Awning08", mats["Awning08"],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 1.05, hz + 0.85,
        width * 0.90, 0.16, 1.55
    )

    # 2026：加宽现代高亮亚克力灯箱招牌 + 简洁深灰铝板雨棚
    era26_col.add_local_box(
        sign26_color_key, mats[sign26_color_key],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 0.28, hz + 0.16,
        width * 0.96, 1.25, 0.22
    )
    era26_col.add_local_box(
        "Awning26", mats["Awning26"],
        cx, 0.0, cz, yaw_deg,
        0.0, gf_h - 1.05, hz + 0.72,
        width * 0.94, 0.14, 1.25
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
    top_v = [bm_pr.verts.new(gd_to_bl(px, 0.018, pz)) for (px, pz) in plaza_apron]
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
    # 3. 五大沿街建筑群（1:1 对齐概念图位置、高度、屋顶配色与门面朝向！）
    #    注意：全部建筑严格退让路网边缘，且为桥东夜市摊位 (56..66, 76..84) 留足宽阔广场！
    # ==========================================================================
    buildings = [
        # ---- Cluster A: 桥头正北 C 位弧角绿招牌地标楼 + 东北沿河商业一排 ----
        dict(cx=28.0, cz=9.5, yaw_deg=-22.0, width=11.0, depth=10.0, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSteelBlue",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit",
             roof_type="flat_shed", is_landmark_corner=True),
        dict(cx=41.5, cz=3.5, yaw_deg=-35.0, width=12.5, depth=9.2, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit"),
        dict(cx=53.5, cz=-5.0, yaw_deg=-36.0, width=12.0, depth=9.2, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit"),
        dict(cx=65.5, cz=-13.8, yaw_deg=-36.0, width=12.0, depth=9.0, floors=3,
             wall_mat_key="WallGrey", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Yellow", sign26_color_key="Sign26RedLit", roof_type="flat_shed"),
        dict(cx=77.5, cz=-22.8, yaw_deg=-37.0, width=12.5, depth=9.0, floors=4,
             wall_mat_key="WallOchre", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),

        # ---- Cluster B: 东口 C 位大蓝广告牌转角楼 + 东市场大街北排商铺 ----
        dict(cx=62.0, cz=22.5, yaw_deg=-52.0, width=13.0, depth=10.5, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit",
             big_billboard=True),
        dict(cx=78.0, cz=25.5, yaw_deg=-6.0, width=12.5, depth=9.2, floors=3,
             wall_mat_key="WallBrick", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Yellow", sign26_color_key="Sign26GoldLit", roof_type="flat_shed"),
        dict(cx=91.5, cz=24.2, yaw_deg=-6.0, width=12.5, depth=9.2, floors=4,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit"),
        dict(cx=105.0, cz=22.8, yaw_deg=-6.0, width=12.5, depth=9.2, floors=3,
             wall_mat_key="WallOchre", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),
        dict(cx=118.5, cz=21.2, yaw_deg=-6.0, width=12.0, depth=9.0, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit"),

        # ---- Cluster C: 桥南西侧转角暖黄主楼 + 沿河西南商业街一排（稳坐东岸平地 y=0，背靠河堤绿树带！） ----
        dict(cx=1.0, cz=34.0, yaw_deg=56.0, width=10.5, depth=8.2, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit", roof_type="flat_shed"),
        dict(cx=-8.2, cz=47.5, yaw_deg=55.0, width=12.0, depth=8.2, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", roof_type="flat_shed"),
        dict(cx=-17.0, cz=61.0, yaw_deg=56.0, width=12.0, depth=8.2, floors=3,
             wall_mat_key="WallGrey", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),
        dict(cx=-26.0, cz=74.8, yaw_deg=56.0, width=12.0, depth=8.2, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit", roof_type="flat_shed"),

        # ---- Cluster D: 东南前景大型商住综合楼（概念图右下角！） + 东大街南排 ----
        dict(cx=54.5, cz=56.5, yaw_deg=-138.0, width=16.5, depth=12.0, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit", roof_type="flat_shed"),
        dict(cx=74.5, cz=53.5, yaw_deg=174.0, width=13.0, depth=9.5, floors=3,
             wall_mat_key="WallGrey", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", roof_type="flat_shed"),
        dict(cx=88.5, cz=52.0, yaw_deg=174.0, width=12.5, depth=9.2, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Yellow", sign26_color_key="Sign26GoldLit"),
        dict(cx=102.5, cz=50.5, yaw_deg=174.0, width=12.5, depth=9.2, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),

        # ---- Cluster E: 236 省道（蜜雪/夜市/往华一学校方向）东西两侧商铺 ----
        # 严格退让 236 省道中心线 ±14.5m，让烧烤摊/新疆羊肉串摊拥有宽阔热闹的夜市人行道！
        dict(cx=16.5, cz=62.0, yaw_deg=48.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Yellow", sign26_color_key="Sign26RedLit"),
        dict(cx=27.0, cz=74.5, yaw_deg=48.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),
        dict(cx=38.0, cz=87.5, yaw_deg=48.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallOchre", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", roof_type="flat_shed"),
        dict(cx=73.5, cz=73.0, yaw_deg=-132.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Red", sign26_color_key="Sign26RedLit"),
        dict(cx=84.5, cz=86.0, yaw_deg=-132.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallGrey", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", roof_type="flat_shed"),
        dict(cx=95.5, cz=99.0, yaw_deg=-132.0, width=12.5, depth=9.0, floors=3,
             wall_mat_key="WallCream", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit"),

        # ---- Cluster F: 河东中景校园教学楼与后排居民楼（对齐概念图中景层次与天际线！） ----
        dict(cx=66.0, cz=-44.0, yaw_deg=-35.0, width=18.0, depth=9.0, floors=4,
             wall_mat_key="WallWhite", roof_mat_key="RoofSlate",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", has_balcony=False),
        dict(cx=84.0, cz=-58.0, yaw_deg=-35.0, width=18.0, depth=9.0, floors=4,
             wall_mat_key="WallCream", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Green", sign26_color_key="Sign26GreenLit", has_balcony=False),
        dict(cx=108.0, cz=-20.0, yaw_deg=-35.0, width=14.0, depth=9.5, floors=3,
             wall_mat_key="WallOchre", roof_mat_key="RoofRed",
             sign08_color_key="Sign08Yellow", sign26_color_key="Sign26GoldLit"),
        dict(cx=124.0, cz=-34.0, yaw_deg=-35.0, width=14.0, depth=9.5, floors=3,
             wall_mat_key="WallWhite", roof_mat_key="RoofBlue",
             sign08_color_key="Sign08Blue", sign26_color_key="Sign26BlueLit", roof_type="flat_shed"),
    ]

    for b in buildings:
        build_town_shophouse(shell_col, era08_col, era26_col, col_bm, mats, **b)

    # ==========================================================================
    # 4. 概念图右上中景标志物：绿色操场与红褐跑道（位于东北街北侧后排教学楼旁）
    # ==========================================================================
    tr_cx, tr_cz, tr_yaw = 96.0, -76.0, -35.0
    shell_col.add_local_box("TrackRed", mats["TrackRed"], tr_cx, 0.0, tr_cz, tr_yaw, 0.0, 0.025, 0.0, 34.0, 0.05, 19.0)
    shell_col.add_local_box("TrackGrass", mats["TrackGrass"], tr_cx, 0.0, tr_cz, tr_yaw, 0.0, 0.045, 0.0, 26.0, 0.05, 12.5)

    # ==========================================================================
    # 5. 沿街行道树（错落点缀在街角与宽阔人行道外缘，增加概念图生机！）
    # ==========================================================================
    street_trees = [
        (18.0, 14.5, 0.85), (49.5, 8.5, 0.82), (56.0, 31.0, 0.78),
        (42.5, 58.0, 0.82), (14.5, 51.0, 0.85), (-0.5, 47.0, 0.80),
        (70.5, 34.5, 0.80), (96.0, 32.5, 0.82), (82.0, 45.0, 0.80),
        (60.0, -18.0, 0.88), (44.0, -28.0, 0.92), (76.0, -40.0, 0.90),
    ]
    for stx, stz, stsc in street_trees:
        add_park_tree(stx, 0.0, stz, sc=stsc)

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
