"""
中心小学/华毅学校建模脚本

生成中心小学 2008 和 2026 两个时点。
2008：红砖教学楼 + 土操场
2026：华毅学校瓷砖新楼 + 塑胶操场
"""
import bpy
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_tianliu_2008_house import clear_scene, create_material, add_cube, add_cylinder, add_plane, export_glb


def build_school_2008():
    """中心小学 2008"""
    mats = {}
    mats['red_brick'] = create_material("红砖", (0.55, 0.25, 0.18), roughness=0.9)
    mats['dirt'] = create_material("土操场", (0.40, 0.32, 0.22), roughness=1.0)
    mats['wood'] = create_material("木门窗", (0.30, 0.20, 0.12), roughness=0.7)
    mats['roof'] = create_material("教学楼顶", (0.20, 0.18, 0.18), roughness=0.8)

    # 教学楼主体（两层红砖楼）
    add_cube("教学楼前墙", (0, 0, 3.0), (12, 0.3, 6), mats['red_brick'])
    add_cube("教学楼后墙", (0, -4, 3.0), (12, 0.3, 6), mats['red_brick'])
    add_cube("教学楼左墙", (-6, -2, 3.0), (0.3, 4, 6), mats['red_brick'])
    add_cube("教学楼右墙", (6, -2, 3.0), (0.3, 4, 6), mats['red_brick'])

    # 楼顶
    add_cube("楼顶", (0, -2, 6.1), (12.2, 4.2, 0.2), mats['roof'])

    # 一楼窗户（4 个）
    for x in [-4.5, -1.5, 1.5, 4.5]:
        add_cube(f"一楼窗_{x}", (x, 0.15, 1.5), (1.5, 0.1, 1.5), mats['wood'])
    # 二楼窗户（4 个）
    for x in [-4.5, -1.5, 1.5, 4.5]:
        add_cube(f"二楼窗_{x}", (x, 0.15, 4.5), (1.5, 0.1, 1.5), mats['wood'])

    # 大门（中央）
    add_cube("学校大门", (0, 0.15, 1.0), (2.0, 0.1, 2.0), mats['wood'])

    # 土操场
    add_plane("土操场", (0, 8, 0), (20, 12), mats['dirt'])

    # 旗杆
    mat_metal = create_material("旗杆", (0.5, 0.5, 0.52), roughness=0.3, metallic=0.8)
    add_cylinder("旗杆", (0, 5, 3), 0.05, 6, mat_metal)


def build_school_2026():
    """华毅学校 2026"""
    mats = {}
    mats['tile_wall'] = create_material("瓷砖新楼", (0.88, 0.88, 0.85), roughness=0.3)
    mats['rubber_track'] = create_material("塑胶跑道", (0.65, 0.20, 0.15), roughness=0.8)
    mats['aluminum'] = create_material("铝合金窗", (0.7, 0.7, 0.72), roughness=0.3, metallic=0.8)
    mats['glass'] = create_material("玻璃", (0.6, 0.7, 0.8), roughness=0.1)
    mats['roof'] = create_material("新楼顶", (0.25, 0.25, 0.28), roughness=0.6)
    mats['electric_gate'] = create_material("电动门", (0.30, 0.30, 0.32), roughness=0.5, metallic=0.6)

    # 新教学楼（四层瓷砖楼）
    add_cube("新楼前墙", (0, 0, 6.0), (14, 0.3, 12), mats['tile_wall'])
    add_cube("新楼后墙", (0, -5, 6.0), (14, 0.3, 12), mats['tile_wall'])
    add_cube("新楼左墙", (-7, -2.5, 6.0), (0.3, 5, 12), mats['tile_wall'])
    add_cube("新楼右墙", (7, -2.5, 6.0), (0.3, 5, 12), mats['tile_wall'])

    # 楼顶
    add_cube("新楼顶", (0, -2.5, 12.1), (14.2, 5.2, 0.2), mats['roof'])

    # 每层 5 个铝合金窗（4 层）
    for floor in range(4):
        z = 1.5 + floor * 3
        for x in [-5, -2.5, 0, 2.5, 5]:
            add_cube(f"窗_{floor}_{x}", (x, 0.15, z), (1.8, 0.08, 2.0), mats['aluminum'])
            add_cube(f"窗玻璃_{floor}_{x}", (x, 0.12, z), (1.7, 0.05, 1.9), mats['glass'])

    # 电动伸缩门
    add_cube("电动门", (0, 0.15, 1.0), (4.0, 0.1, 2.0), mats['electric_gate'])

    # 电子屏（门上方）
    mat_screen = create_material("电子屏", (0.05, 0.05, 0.08), roughness=0.2)
    add_cube("电子屏", (0, 0.15, 2.8), (3.0, 0.05, 0.8), mat_screen)

    # 保安室
    add_cube("保安室", (5, 0, 1.2), (2, 2, 2.4), mats['tile_wall'])

    # 塑胶操场
    add_plane("塑胶操场", (0, 8, 0), (22, 14), mats['rubber_track'])

    # 旗杆
    mat_metal = create_material("旗杆2026", (0.6, 0.6, 0.62), roughness=0.2, metallic=0.9)
    add_cylinder("旗杆", (0, 5, 3), 0.05, 6, mat_metal)


def main():
    project_root = r"D:\code\game\way-back-home"

    # 2008
    clear_scene()
    build_school_2008()
    export_glb(os.path.join(project_root, "assets", "models", "school_2008.glb"))
    print("  ✓ school_2008")

    # 2026
    clear_scene()
    build_school_2026()
    export_glb(os.path.join(project_root, "assets", "models", "school_2026.glb"))
    print("  ✓ school_2026")


if __name__ == "__main__":
    main()
