"""
田六村 2026 新房建模脚本

用 bpy 程序化生成 2026 年田六村新房。
设计：白瓷砖外墙、铝合金门窗、两层小楼。
"""
import bpy
import math
import os
import sys

# 添加脚本目录到路径
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_tianliu_2008_house import clear_scene, create_material, add_cube, add_cylinder, add_plane, export_glb


def create_materials_2026():
    """创建 2026 材质"""
    materials = {}
    # 白瓷砖外墙
    materials['tile_wall'] = create_material("白瓷砖", (0.92, 0.92, 0.90), roughness=0.3)
    # 铝合金窗框
    mat_alu = create_material("铝合金", (0.7, 0.7, 0.72), roughness=0.3, metallic=0.8)
    materials['aluminum'] = mat_alu
    # 玻璃
    mat_glass = create_material("玻璃2026", (0.5, 0.6, 0.7), roughness=0.05)
    mat_glass.use_nodes = True
    bsdf = mat_glass.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        if "Transmission Weight" in bsdf.inputs:
            bsdf.inputs["Transmission Weight"].default_value = 0.95
        if "IOR" in bsdf.inputs:
            bsdf.inputs["IOR"].default_value = 1.45
    materials['glass'] = mat_glass
    # 水泥院子
    materials['cement_yard'] = create_material("水泥院子", (0.55, 0.55, 0.53), roughness=0.8)
    # 灰色屋顶
    materials['roof_2026'] = create_material("屋顶2026", (0.3, 0.3, 0.3), roughness=0.7)
    # 铜牌
    mat_bronze = create_material("铜牌", (0.72, 0.45, 0.20), roughness=0.3, metallic=0.9)
    materials['bronze'] = mat_bronze
    return materials


def build_house_2026(mats):
    """建造 2026 年两层新房"""
    # --- 一楼墙体 ---
    add_cube("一楼前墙", (0, 0, 1.5), (6, 0.3, 3), mats['tile_wall'])
    add_cube("一楼后墙", (0, -5, 1.5), (6, 0.3, 3), mats['tile_wall'])
    add_cube("一楼左墙", (-3, -2.5, 1.5), (0.3, 5, 3), mats['tile_wall'])
    add_cube("一楼右墙", (3, -2.5, 1.5), (0.3, 5, 3), mats['tile_wall'])

    # --- 二楼墙体 ---
    add_cube("二楼前墙", (0, 0, 4.5), (6, 0.3, 3), mats['tile_wall'])
    add_cube("二楼后墙", (0, -5, 4.5), (6, 0.3, 3), mats['tile_wall'])
    add_cube("二楼左墙", (-3, -2.5, 4.5), (0.3, 5, 3), mats['tile_wall'])
    add_cube("二楼右墙", (3, -2.5, 4.5), (0.3, 5, 3), mats['tile_wall'])

    # --- 铝合金大门 ---
    add_cube("大门框左", (-0.9, 0.15, 1.0), (0.08, 0.1, 2.0), mats['aluminum'])
    add_cube("大门框右", (0.9, 0.15, 1.0), (0.08, 0.1, 2.0), mats['aluminum'])
    add_cube("大门玻璃", (0, 0.15, 1.0), (1.8, 0.05, 1.9), mats['glass'])

    # --- 一楼窗户 ---
    add_cube("一楼左窗框", (-2, 0.15, 1.5), (1.2, 0.08, 1.2), mats['aluminum'])
    add_cube("一楼左窗玻璃", (-2, 0.15, 1.5), (1.1, 0.05, 1.1), mats['glass'])
    add_cube("一楼右窗框", (2, 0.15, 1.5), (1.2, 0.08, 1.2), mats['aluminum'])
    add_cube("一楼右窗玻璃", (2, 0.15, 1.5), (1.1, 0.05, 1.1), mats['glass'])

    # --- 二楼窗户 ---
    add_cube("二楼左窗框", (-2, 0.15, 4.5), (1.2, 0.08, 1.2), mats['aluminum'])
    add_cube("二楼左窗玻璃", (-2, 0.15, 4.5), (1.1, 0.05, 1.1), mats['glass'])
    add_cube("二楼中窗框", (0, 0.15, 4.5), (1.2, 0.08, 1.2), mats['aluminum'])
    add_cube("二楼中窗玻璃", (0, 0.15, 4.5), (1.1, 0.05, 1.1), mats['glass'])
    add_cube("二楼右窗框", (2, 0.15, 4.5), (1.2, 0.08, 1.2), mats['aluminum'])
    add_cube("二楼右窗玻璃", (2, 0.15, 4.5), (1.1, 0.05, 1.1), mats['glass'])

    # --- 平屋顶 ---
    add_cube("屋顶", (0, -2.5, 6.05), (6.2, 5.2, 0.2), mats['roof_2026'])

    # --- 室内地面 ---
    add_plane("室内地面", (0, -2.5, 0.01), (6, 5), mats['cement_yard'])

    # --- 2017 生态村铜牌（挂在前墙右侧）---
    add_cube("生态村铜牌", (2.5, 0.35, 2.5), (0.6, 0.05, 0.4), mats['bronze'])


def build_yard_2026(mats):
    """建造 2026 年院子"""
    # 院墙（矮墙）
    add_cube("左院墙", (-5, -2.5, 0.6), (0.2, 8, 1.2), mats['tile_wall'])
    add_cube("右院墙", (5, -2.5, 0.6), (0.2, 8, 1.2), mats['tile_wall'])
    add_cube("后院墙", (0, -6.5, 0.6), (10, 0.2, 1.2), mats['tile_wall'])
    add_cube("前院墙左", (-3.5, 2.5, 0.6), (3, 0.2, 1.2), mats['tile_wall'])
    add_cube("前院墙右", (3.5, 2.5, 0.6), (3, 0.2, 1.2), mats['tile_wall'])

    # 水泥院子地面
    add_plane("院子地面", (0, 0, 0.0), (10, 8), mats['cement_yard'])

    # 封口水井（石板盖）
    mat_stone = create_material("石板", (0.4, 0.38, 0.36), roughness=0.9)
    add_cylinder("水井壁", (-3.5, 1.5, 0.4), 0.5, 0.8, mat_stone)
    add_cube("水井盖", (-3.5, 1.5, 0.85), (1.0, 1.0, 0.1), mat_stone)


def main():
    clear_scene()
    mats = create_materials_2026()
    build_house_2026(mats)
    build_yard_2026(mats)
    project_root = r"D:\code\game\way-back-home"
    output_path = os.path.join(project_root, "assets", "models", "tianliu_2026_house.glb")
    export_glb(output_path)


if __name__ == "__main__":
    main()
