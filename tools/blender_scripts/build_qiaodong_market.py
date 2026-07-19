"""
桥东市场建模脚本

生成桥东市场 2008 和 2026 两个时点的建筑。
2008：铁皮棚集市 + 砖墙店铺
2026：玻璃门商铺 + 卷闸门（部分歇业）
"""
import bpy
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_tianliu_2008_house import clear_scene, create_material, add_cube, add_cylinder, add_plane, export_glb


def build_qiaodong_2008():
    """桥东市场 2008"""
    mats = {}
    mats['iron_roof'] = create_material("铁皮顶", (0.30, 0.25, 0.20), roughness=0.7, metallic=0.4)
    mats['brick'] = create_material("砖墙", (0.50, 0.38, 0.28), roughness=0.9)
    mats['wood'] = create_material("木板", (0.35, 0.22, 0.12), roughness=0.8)
    mats['ground'] = create_material("市场地面", (0.35, 0.30, 0.25), roughness=1.0)

    # 铁皮棚顶（人字形）
    add_cube("棚顶左", (0, 0, 3.5), (12, 8, 0.1), mats['iron_roof'],
             rotation=(0, math.radians(15), 0))
    add_cube("棚顶右", (0, 0, 3.5), (12, 8, 0.1), mats['iron_roof'],
             rotation=(0, math.radians(-15), 0))

    # 铁皮棚立柱
    for x in [-5, -2.5, 0, 2.5, 5]:
        add_cube(f"立柱_{x}", (x, -3.5, 1.8), (0.15, 0.15, 3.6), mats['wood'])
        add_cube(f"立柱后_{x}", (x, 3.5, 1.8), (0.15, 0.15, 3.6), mats['wood'])

    # 砖墙店铺（后排 3 间）
    for i, x in enumerate([-3.5, 0, 3.5]):
        # 店铺墙体
        add_cube(f"店铺墙_{i}", (x, 4, 1.5), (3, 0.3, 3), mats['brick'])
        # 木门
        add_cube(f"店铺门_{i}", (x, 3.85, 1.0), (1.2, 0.1, 2.0), mats['wood'])

    # 地面
    add_plane("市场地面", (0, 0, 0), (12, 8), mats['ground'])

    # 蕲河（市场南侧，简化为蓝色平面）
    mat_water = create_material("蕲河水", (0.2, 0.3, 0.4), roughness=0.1)
    add_plane("蕲河", (0, -6, 0), (15, 3), mat_water)

    # 老石桥
    mat_stone = create_material("桥石", (0.4, 0.38, 0.35), roughness=0.9)
    add_cube("老石桥", (0, -4.5, 1.0), (4, 3, 0.3), mat_stone)
    # 桥栏
    add_cube("桥栏左", (-2, -4.5, 1.3), (0.2, 3, 0.5), mat_stone)
    add_cube("桥栏右", (2, -4.5, 1.3), (0.2, 3, 0.5), mat_stone)


def build_qiaodong_2026():
    """桥东市场 2026"""
    mats = {}
    mats['glass_wall'] = create_material("玻璃幕墙", (0.7, 0.75, 0.8), roughness=0.2)
    mats['tile'] = create_material("瓷砖", (0.85, 0.85, 0.82), roughness=0.4)
    mats['rolling_door'] = create_material("卷闸门", (0.25, 0.25, 0.28), roughness=0.6, metallic=0.3)
    mats['ground'] = create_material("市场地面2026", (0.50, 0.48, 0.45), roughness=0.8)
    mats['closed'] = create_material("歇业铺", (0.40, 0.38, 0.35), roughness=0.9)

    # 玻璃门商铺（前排）
    for i, x in enumerate([-4, 0, 4]):
        if i == 1:  # 中间一间歇业
            add_cube(f"歇业铺_{i}", (x, 0, 1.5), (3.5, 0.3, 3), mats['closed'])
            add_cube(f"卷闸门_{i}", (x, -0.15, 1.0), (3.2, 0.05, 2.0), mats['rolling_door'])
        else:
            add_cube(f"商铺墙_{i}", (x, 0, 1.5), (3.5, 0.3, 3), mats['tile'])
            add_cube(f"商铺玻璃门_{i}", (x, -0.15, 1.0), (3.2, 0.05, 2.0), mats['glass_wall'])

    # 后排商铺
    for i, x in enumerate([-4, 0, 4]):
        add_cube(f"后排墙_{i}", (x, 5, 1.5), (3.5, 0.3, 3), mats['tile'])
        add_cube(f"后排门_{i}", (x, 4.85, 1.0), (3.2, 0.05, 2.0), mats['rolling_door'])

    # 地面
    add_plane("市场地面", (0, 2.5, 0), (12, 10), mats['ground'])

    # 新桥（加宽）
    mat_concrete = create_material("混凝土桥", (0.55, 0.55, 0.53), roughness=0.8)
    add_cube("新桥", (0, -2, 1.0), (6, 4, 0.3), mat_concrete)
    # 水泥护坡
    add_cube("护坡左", (-3.5, -2, 0.8), (0.3, 4, 1.5), mat_concrete)
    add_cube("护坡右", (3.5, -2, 0.8), (0.3, 4, 1.5), mat_concrete)

    # 蕲河
    mat_water = create_material("蕲河水2026", (0.25, 0.35, 0.45), roughness=0.1)
    add_plane("蕲河", (0, -5, 0), (15, 3), mat_water)


def main():
    project_root = r"D:\code\game\way-back-home"

    # 2008
    clear_scene()
    build_qiaodong_2008()
    export_glb(os.path.join(project_root, "assets", "models", "qiaodong_2008.glb"))
    print("  ✓ qiaodong_2008")

    # 2026
    clear_scene()
    build_qiaodong_2026()
    export_glb(os.path.join(project_root, "assets", "models", "qiaodong_2026.glb"))
    print("  ✓ qiaodong_2026")


if __name__ == "__main__":
    main()
