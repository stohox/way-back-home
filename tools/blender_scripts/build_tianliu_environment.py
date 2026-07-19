"""
田六村环境元素建模脚本 v2

设计目标：还原真实张塝镇田六村风貌
- 连绵村落：多栋老屋沿路排布，不是孤立一栋
- 大别山余脉：远处连绵山脉环绕
- 一望无际稻田：村庄四周大片金黄稻田
- 乡间小路、树木、竹林点缀
"""
import bpy
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_tianliu_2008_house import clear_scene, create_material, add_cube, add_cylinder, add_plane, export_glb


def add_cone(name, location, radius1, radius2, depth, material, rotation=(0,0,0)):
    """添加圆锥体"""
    bpy.ops.mesh.primitive_cone_add(
        radius1=radius1, radius2=radius2, depth=depth,
        location=location, rotation=rotation
    )
    obj = bpy.context.active_object
    obj.name = name
    if material:
        obj.data.materials.append(material)
    return obj


def add_sphere(name, location, radius, material):
    """添加球体"""
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=location)
    obj = bpy.context.active_object
    obj.name = name
    if material:
        obj.data.materials.append(material)
    return obj


def create_materials():
    """创建环境材质"""
    mats = {}
    mats['paddy'] = create_material("稻田", (0.68, 0.58, 0.22), roughness=0.95)
    mats['paddy_water'] = create_material("稻田水", (0.3, 0.4, 0.35), roughness=0.2)
    mats['mountain_far'] = create_material("远山", (0.22, 0.32, 0.28), roughness=0.95)
    mats['mountain_mid'] = create_material("中山", (0.28, 0.38, 0.30), roughness=0.9)
    mats['mountain_near'] = create_material("近山", (0.32, 0.42, 0.32), roughness=0.9)
    mats['dirt_road'] = create_material("土路", (0.48, 0.40, 0.30), roughness=1.0)
    mats['grass'] = create_material("草地", (0.35, 0.45, 0.25), roughness=0.95)
    mats['ridge'] = create_material("田埂", (0.42, 0.34, 0.22), roughness=1.0)
    mats['tree_trunk'] = create_material("树干", (0.25, 0.18, 0.10), roughness=0.9)
    mats['tree_leaves'] = create_material("树叶", (0.20, 0.38, 0.18), roughness=0.9)
    mats['bamboo'] = create_material("竹子", (0.30, 0.48, 0.25), roughness=0.7)
    mats['brick_old'] = create_material("老砖墙", (0.52, 0.40, 0.28), roughness=0.9)
    mats['roof_tile'] = create_material("瓦屋顶", (0.28, 0.25, 0.22), roughness=0.85)
    mats['wood_door'] = create_material("木门", (0.32, 0.20, 0.12), roughness=0.7)
    mats['yard_wall'] = create_material("院墙", (0.48, 0.36, 0.26), roughness=0.9)
    return mats


def build_simple_house(mats, name_prefix, location, rotation_y=0, scale=1.0):
    """建造一栋简化的老屋平房（用于村落连绵效果）

    [param name_prefix] 节点名前缀
    [param location] 房屋中心位置
    [param rotation_y] Y 轴旋转角度（弧度）
    [param scale] 整体缩放
    """
    x, y, z = location
    s = scale
    ry = rotation_y

    # 墙体（简化为四面墙 + 屋顶）
    # 前墙
    add_cube(f"{name_prefix}_前墙", (x, y, 1.5*s), (6*s, 0.3*s, 3*s), mats['brick_old'], rotation=(0, ry, 0))
    # 后墙
    add_cube(f"{name_prefix}_后墙", (x, y - 5*s, 1.5*s), (6*s, 0.3*s, 3*s), mats['brick_old'], rotation=(0, ry, 0))
    # 左墙
    add_cube(f"{name_prefix}_左墙", (x - 3*s, y - 2.5*s, 1.5*s), (0.3*s, 5*s, 3*s), mats['brick_old'], rotation=(0, ry, 0))
    # 右墙
    add_cube(f"{name_prefix}_右墙", (x + 3*s, y - 2.5*s, 1.5*s), (0.3*s, 5*s, 3*s), mats['brick_old'], rotation=(0, ry, 0))
    # 屋顶左坡
    add_cube(f"{name_prefix}_屋顶左", (x - 1.5*s, y - 2.5*s, 3.5*s), (3.5*s, 5.5*s, 0.1*s), mats['roof_tile'],
             rotation=(0, math.radians(25) + ry, 0))
    # 屋顶右坡
    add_cube(f"{name_prefix}_屋顶右", (x + 1.5*s, y - 2.5*s, 3.5*s), (3.5*s, 5.5*s, 0.1*s), mats['roof_tile'],
             rotation=(0, math.radians(-25) + ry, 0))
    # 门
    add_cube(f"{name_prefix}_门", (x, y + 0.15*s, 1.0*s), (1.2*s, 0.05*s, 2.0*s), mats['wood_door'], rotation=(0, ry, 0))


def build_village_2008(mats):
    """建造连绵村落——多栋老屋沿路排布

    村落布局：主路南北向，房屋沿路两侧排布
    玩家出生点在 (0, 0, 5) 附近，面朝南
    """
    # 主路两侧的房屋（2008 老屋）
    # 西侧房屋（面朝东，rotation_y = 90°）
    build_simple_house(mats, "屋西1", (-8, -2, 0), math.radians(90))
    build_simple_house(mats, "屋西2", (-8, -12, 0), math.radians(90))
    build_simple_house(mats, "屋西3", (-8, -22, 0), math.radians(90))

    # 东侧房屋（面朝西，rotation_y = -90°）
    build_simple_house(mats, "屋东1", (8, -2, 0), math.radians(-90))
    build_simple_house(mats, "屋东2", (8, -12, 0), math.radians(-90))
    build_simple_house(mats, "屋东3", (8, -22, 0), math.radians(-90))

    # 南侧房屋（面朝北，玩家出生点前方远处）
    build_simple_house(mats, "屋南1", (-8, 15, 0), math.radians(0), scale=0.9)
    build_simple_house(mats, "屋南2", (8, 15, 0), math.radians(0), scale=0.9)

    # 院墙（部分房屋带院墙）
    for y_pos in [-2, -12, -22]:
        # 西侧院墙
        add_cube(f"院墙西_{y_pos}_前", (-5, y_pos + 3, 0.8), (0.3, 4, 1.6), mats['yard_wall'])
        add_cube(f"院墙西_{y_pos}_后", (-5, y_pos - 5, 0.8), (0.3, 4, 1.6), mats['yard_wall'])
        # 东侧院墙
        add_cube(f"院墙东_{y_pos}_前", (5, y_pos + 3, 0.8), (0.3, 4, 1.6), mats['yard_wall'])
        add_cube(f"院墙东_{y_pos}_后", (5, y_pos - 5, 0.8), (0.3, 4, 1.6), mats['yard_wall'])


def build_paddy_fields(mats):
    """建造一望无际稻田——村庄四周大片稻田"""
    # 东侧大片稻田
    for i, x in enumerate([15, 23, 31, 39]):
        add_plane(f"稻田东_{i}", (x, 0, 0.01), (7, 50), mats['paddy'])

    # 西侧大片稻田
    for i, x in enumerate([-15, -23, -31, -39]):
        add_plane(f"稻田西_{i}", (x, 0, 0.01), (7, 50), mats['paddy'])

    # 南侧大片稻田
    for i, y in enumerate([22, 30, 38]):
        add_plane(f"稻田南_{i}", (0, y, 0.01), (80, 7), mats['paddy'])

    # 北侧大片稻田
    for i, y in enumerate([-30, -38, -46]):
        add_plane(f"稻田北_{i}", (0, y, 0.01), (80, 7), mats['paddy'])

    # 田埂（网格状分隔稻田）
    # 东西向田埂
    for y in [22, 30, 38, -30, -38, -46]:
        add_cube(f"田埂H_{y}", (0, y, 0.05), (80, 0.3, 0.1), mats['ridge'])
    # 南北向田埂
    for x in [15, 23, 31, 39, -15, -23, -31, -39]:
        add_cube(f"田埂V_{x}", (x, 0, 0.05), (0.3, 50, 0.1), mats['ridge'])


def build_mountains(mats):
    """建造大别山余脉——远处连绵山脉环绕

    用多个圆锥体模拟连绵山脊，分三层（远/中/近）营造层次感
    """
    # 远山（最远，最大，最深色）——环绕整个村庄
    far_mountains = [
        # (x, y, radius, height)
        (-45, -35, 12, 8), (-25, -45, 14, 10), (0, -50, 13, 9), (25, -45, 14, 11), (45, -35, 12, 8),
        (-55, -15, 13, 9), (55, -15, 13, 10),
        (-55, 10, 14, 11), (55, 10, 14, 10),
        (-45, 35, 12, 8), (-20, 45, 15, 12), (10, 48, 13, 10), (35, 42, 14, 11), (50, 30, 12, 8),
    ]
    for i, (x, y, r, h) in enumerate(far_mountains):
        add_cone(f"远山_{i}", (x, y, h/2), r, 0, h, mats['mountain_far'])

    # 中山（中等距离，中等大小，中等色）
    mid_mountains = [
        (-35, -25, 8, 5), (-15, -32, 9, 6), (10, -33, 8, 5), (30, -28, 9, 6),
        (-40, 0, 9, 6), (40, 0, 9, 7),
        (-35, 25, 8, 5), (-10, 32, 9, 6), (15, 33, 8, 5), (35, 28, 9, 6),
    ]
    for i, (x, y, r, h) in enumerate(mid_mountains):
        add_cone(f"中山_{i}", (x, y, h/2), r, 0, h, mats['mountain_mid'])

    # 近山（最近，最小，最浅色）
    near_mountains = [
        (-25, -18, 5, 3), (25, -18, 5, 3),
        (-28, 18, 6, 4), (28, 18, 6, 4),
    ]
    for i, (x, y, r, h) in enumerate(near_mountains):
        add_cone(f"近山_{i}", (x, y, h/2), r, 0, h, mats['mountain_near'])


def build_roads(mats):
    """建造乡间道路系统"""
    # 主路（南北向，贯穿村庄）
    add_plane("主路", (0, 0, 0.02), (2.5, 60), mats['dirt_road'])
    # 通往东侧稻田的小路
    add_plane("东小路", (20, 0, 0.02), (1.5, 30), mats['dirt_road'])
    # 通往西侧稻田的小路
    add_plane("西小路", (-20, 0, 0.02), (1.5, 30), mats['dirt_road'])


def build_trees_and_bamboo(mats):
    """建造树木和竹林"""
    # 路边树木
    trees = [
        (-4, 3, 1.0), (4, 3, 0.8),
        (-4, -8, 1.2), (4, -8, 1.0),
        (-4, -18, 1.1), (4, -18, 1.3),
        (-12, 5, 1.5), (12, 5, 1.3),
        (-12, -15, 1.4), (12, -15, 1.2),
        (-3, 20, 1.0), (3, 20, 1.1),
        (-18, 10, 1.6), (18, 10, 1.4),
        (-18, -25, 1.5), (18, -25, 1.3),
    ]
    for i, (x, y, s) in enumerate(trees):
        add_cylinder(f"树干_{i}", (x, y, 0.8*s), 0.1*s, 1.6*s, mats['tree_trunk'])
        add_sphere(f"树冠_{i}", (x, y, 1.8*s), 0.8*s, mats['tree_leaves'])

    # 竹林（村庄北端后方）
    for i in range(10):
        x = -12 + i * 2.5
        for j in range(4):
            y = -28 - j * 1.5
            add_cylinder(f"竹子_{i}_{j}", (x, y, 2.0), 0.06, 4.0, mats['bamboo'])
            add_sphere(f"竹叶_{i}_{j}", (x, y, 4.2), 0.4, mats['bamboo'])


def build_ground(mats):
    """建造大面积草地地面（村庄区域）"""
    # 村庄区域草地
    add_plane("村庄草地", (0, 0, 0.005), (20, 60), mats['grass'])


def build_2008_environment():
    """建造完整的 2008 田六村环境"""
    mats = create_materials()
    build_ground(mats)
    build_village_2008(mats)
    build_paddy_fields(mats)
    build_mountains(mats)
    build_roads(mats)
    build_trees_and_bamboo(mats)


def main():
    clear_scene()
    build_2008_environment()
    project_root = r"D:\code\game\way-back-home"
    output_path = os.path.join(project_root, "assets", "models", "tianliu_2008_env.glb")
    export_glb(output_path)


if __name__ == "__main__":
    main()
