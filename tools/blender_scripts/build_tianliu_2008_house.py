"""
田六村 2008 老屋平房建模脚本

用 Blender Python API (bpy) 程序化生成 2008 年田六村老屋平房。
设计：土黄砖墙、木门、院墙，单层平房。

用法：blender --background --python build_tianliu_2008_house.py
输出：assets/models/tianliu_2008_house.glb
"""

import bpy
import bmesh
import math
import os
from mathutils import Vector

# ============================================================
# 工具函数
# ============================================================

def clear_scene():
    """清空场景中所有对象"""
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    # 清理孤立数据
    for block in bpy.data.meshes:
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for block in bpy.data.materials:
        if block.users == 0:
            bpy.data.materials.remove(block)


def create_material(name, base_color, roughness=0.8, metallic=0.0):
    """创建 Principled BSDF 材质"""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_cube(name, location, scale, material=None, rotation=(0,0,0)):
    """添加立方体"""
    bpy.ops.mesh.primitive_cube_add(size=1, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    if material:
        obj.data.materials.append(material)
    return obj


def add_cylinder(name, location, radius, depth, material=None, rotation=(0,0,0)):
    """添加圆柱体"""
    bpy.ops.mesh.primitive_cylinder_add(
        radius=radius, depth=depth, location=location, rotation=rotation
    )
    obj = bpy.context.active_object
    obj.name = name
    if material:
        obj.data.materials.append(material)
    return obj


def add_plane(name, location, scale, material=None, rotation=(0,0,0)):
    """添加平面（scale 可以是 2D 或 3D）"""
    bpy.ops.mesh.primitive_plane_add(size=1, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    # 自动将 2D scale 转为 3D
    if len(scale) == 2:
        obj.scale = (scale[0], scale[1], 1)
    else:
        obj.scale = scale
    if material:
        obj.data.materials.append(material)
    return obj


# ============================================================
# 材质定义
# ============================================================

def create_materials():
    """创建所有材质"""
    materials = {}
    # 土黄砖墙
    materials['brick_wall'] = create_material("砖墙", (0.55, 0.40, 0.25), roughness=0.9)
    # 灰色水泥地面
    materials['cement_floor'] = create_material("水泥地", (0.45, 0.43, 0.40), roughness=0.95)
    # 深棕木门
    materials['wood_door'] = create_material("木门", (0.30, 0.18, 0.10), roughness=0.7)
    # 深灰瓦屋顶
    materials['tile_roof'] = create_material("瓦屋顶", (0.25, 0.23, 0.22), roughness=0.85)
    # 院墙砖
    materials['yard_wall'] = create_material("院墙", (0.50, 0.38, 0.28), roughness=0.9)
    # 木窗框
    materials['wood_window'] = create_material("木窗框", (0.35, 0.22, 0.12), roughness=0.7)
    # 玻璃
    mat_glass = create_material("玻璃", (0.6, 0.7, 0.8), roughness=0.1)
    mat_glass.use_nodes = True
    bsdf = mat_glass.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        # Blender 4.5 中 Transmission 可能叫 "Transmission Weight"
        if "Transmission Weight" in bsdf.inputs:
            bsdf.inputs["Transmission Weight"].default_value = 0.9
        elif "Transmission" in bsdf.inputs:
            bsdf.inputs["Transmission"].default_value = 0.9
        if "IOR" in bsdf.inputs:
            bsdf.inputs["IOR"].default_value = 1.45
    materials['glass'] = mat_glass
    return materials


# ============================================================
# 建模函数
# ============================================================

def build_house_2008(mats):
    """建造 2008 年老屋平房"""
    # --- 主体墙体（四面墙）---
    # 前墙（南墙，朝向 +Z）
    add_cube("前墙", (0, 0, 1.5), (6, 0.3, 3), mats['brick_wall'])
    # 后墙（北墙）
    add_cube("后墙", (0, -5, 1.5), (6, 0.3, 3), mats['brick_wall'])
    # 左墙（西墙）
    add_cube("左墙", (-3, -2.5, 1.5), (0.3, 5, 3), mats['brick_wall'])
    # 右墙（东墙）
    add_cube("右墙", (3, -2.5, 1.5), (0.3, 5, 3), mats['brick_wall'])

    # --- 门洞（前墙中央挖空，用木门填充）---
    # 门框
    add_cube("门框左", (-0.8, 0.15, 1.0), (0.1, 0.1, 2.0), mats['wood_door'])
    add_cube("门框右", (0.8, 0.15, 1.0), (0.1, 0.1, 2.0), mats['wood_door'])
    add_cube("门框上", (0, 0.15, 2.05), (1.7, 0.1, 0.1), mats['wood_door'])
    # 门板（微开）
    add_cube("门板", (0.35, 0.2, 1.0), (0.7, 0.05, 1.9), mats['wood_door'],
             rotation=(0, 0, math.radians(15)))

    # --- 窗户（前墙左右各一）---
    # 左窗
    add_cube("左窗框", (-2, 0.15, 1.5), (1.0, 0.1, 1.0), mats['wood_window'])
    add_cube("左窗玻璃", (-2, 0.15, 1.5), (0.9, 0.05, 0.9), mats['glass'])
    # 右窗
    add_cube("右窗框", (2, 0.15, 1.5), (1.0, 0.1, 1.0), mats['wood_window'])
    add_cube("右窗玻璃", (2, 0.15, 1.5), (0.9, 0.05, 0.9), mats['glass'])

    # --- 屋顶（人字形）---
    # 左坡
    add_cube("屋顶左", (-1.5, -2.5, 3.5), (3.5, 5.5, 0.1), mats['tile_roof'],
             rotation=(0, math.radians(25), 0))
    # 右坡
    add_cube("屋顶右", (1.5, -2.5, 3.5), (3.5, 5.5, 0.1), mats['tile_roof'],
             rotation=(0, math.radians(-25), 0))

    # --- 室内地面 ---
    add_plane("室内地面", (0, -2.5, 0.01), (6, 5), mats['cement_floor'])


def build_yard_2008(mats):
    """建造 2008 年院子"""
    # 院墙（三面，前墙开大门）
    # 左院墙
    add_cube("左院墙", (-5, -2.5, 1.0), (0.3, 8, 2.0), mats['yard_wall'])
    # 右院墙
    add_cube("右院墙", (5, -2.5, 1.0), (0.3, 8, 2.0), mats['yard_wall'])
    # 后院墙
    add_cube("后院墙", (0, -6.5, 1.0), (10, 0.3, 2.0), mats['yard_wall'])
    # 前院墙左段
    add_cube("前院墙左", (-3.5, 2.5, 1.0), (3, 0.3, 2.0), mats['yard_wall'])
    # 前院墙右段
    add_cube("前院墙右", (3.5, 2.5, 1.0), (3, 0.3, 2.0), mats['yard_wall'])

    # 院子地面（泥土）
    mat_dirt = create_material("院子泥地", (0.35, 0.28, 0.20), roughness=1.0)
    add_plane("院子地面", (0, 0, 0.0), (10, 8), mat_dirt)


def build_2008(mats):
    """建造完整的 2008 田六村老屋"""
    build_house_2008(mats)
    build_yard_2008(mats)


# ============================================================
# 导出函数
# ============================================================

def export_glb(filepath):
    """导出为 .glb 文件"""
    # 确保目录存在
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    # 选择所有对象
    bpy.ops.object.select_all(action='SELECT')
    # 导出
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
    )
    print(f"导出完成: {filepath}")


# ============================================================
# 主函数
# ============================================================

def main():
    clear_scene()
    mats = create_materials()
    build_2008(mats)

    # 导出路径
    script_dir = os.path.dirname(bpy.data.filepath) if bpy.data.filepath else os.getcwd()
    # 如果在命令行运行，使用项目路径
    project_root = r"D:\code\game\way-back-home"
    output_path = os.path.join(project_root, "assets", "models", "tianliu_2008_house.glb")
    export_glb(output_path)


if __name__ == "__main__":
    main()
