"""
PLY 点云降采样脚本

将混元3D 的高密度点云（68.5万点）降采样到适合 Intel UHD 770 的规模（约10万点）。
降采样方法：均匀间隔采样，保留整体形状但减少数据量。

用法：
  blender --background --python downsample_ply.py -- input.ply output.ply 100000
"""
import bpy
import bmesh
import os
import sys
import random


def clear_scene():
    """清空场景"""
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in bpy.data.meshes:
        if block.users == 0:
            bpy.data.meshes.remove(block)


def downsample_ply(input_path, output_path, target_count):
    """降采样 PLY 点云

    [param input_path] 输入 PLY 路径
    [param output_path] 输出 PLY 路径
    [param target_count] 目标点数
    """
    # 导入 PLY
    bpy.ops.wm.ply_import(filepath=input_path)
    obj = bpy.context.active_object
    mesh = obj.data
    total = len(mesh.vertices)
    print(f"  原始点数: {total}")

    if total <= target_count:
        print(f"  点数已少于目标，无需降采样")
        bpy.ops.wm.ply_export(filepath=output_path, ascii_format=False)
        return

    # 均匀采样：每隔 N 个顶点取一个
    step = total / target_count
    indices_to_keep = set()
    i = 0.0
    while int(i) < total:
        indices_to_keep.add(int(i))
        i += step

    print(f"  保留点数: {len(indices_to_keep)}")

    # 用 bmesh 删除不需要的顶点
    bm = bmesh.new()
    bm.from_mesh(mesh)
    verts_to_remove = [v for idx, v in enumerate(bm.verts) if idx not in indices_to_keep]
    bmesh.ops.delete(bm, geom=verts_to_remove, context='VERTS')
    bm.to_mesh(mesh)
    bm.free()

    print(f"  降采样后点数: {len(mesh.vertices)}")

    # 导出 PLY（保留顶点颜色）
    bpy.ops.wm.ply_export(filepath=output_path, ascii_format=False)
    print(f"  导出: {output_path}")


def main():
    """主函数

    参数：input.ply output.ply target_count
    """
    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 3:
            downsample_ply(args[0], args[1], int(args[2]))
        elif len(args) >= 2:
            downsample_ply(args[0], args[1], 100000)


if __name__ == "__main__":
    main()
