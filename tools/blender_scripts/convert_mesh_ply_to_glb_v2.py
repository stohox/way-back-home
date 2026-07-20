"""
PLY 网格转 GLB 脚本 v2（修正坐标系 + 顶点颜色）

混元3D 导出的 PLY 坐标系可能和 Godot 不一致（Z 朝上 vs Y 朝上）。
本脚本在导出前旋转模型 -90° 绕 X 轴，使 Z 朝上变为 Y 朝上。

用法：
  blender --background --python convert_mesh_ply_to_glb_v2.py -- input.ply output.glb
"""
import bpy
import math
import os
import sys


def clear_scene():
    """清空场景"""
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in bpy.data.meshes:
        if block.users == 0:
            bpy.data.meshes.remove(block)
    for block in bpy.data.materials:
        if block.users == 0:
            bpy.data.materials.remove(block)


def import_ply(filepath):
    """导入 PLY 文件

    [param filepath] PLY 文件路径
    [return] 导入的网格对象
    """
    bpy.ops.wm.ply_import(filepath=filepath)
    obj = bpy.context.active_object
    if obj is None:
        for o in bpy.context.scene.objects:
            if o.type == 'MESH':
                obj = o
                break
    if obj:
        obj.name = os.path.splitext(os.path.basename(filepath))[0]
        mesh = obj.data
        print(f"  导入完成: {obj.name}")
        print(f"  顶点数: {len(mesh.vertices)}")
        print(f"  面数: {len(mesh.polygons)}")

        # 打印原始边界
        xs = [v.co.x for v in mesh.vertices]
        ys = [v.co.y for v in mesh.vertices]
        zs = [v.co.z for v in mesh.vertices]
        print(f"  原始边界 X: {min(xs):.1f}~{max(xs):.1f}")
        print(f"  原始边界 Y: {min(ys):.1f}~{max(ys):.1f}")
        print(f"  原始边界 Z: {min(zs):.1f}~{max(zs):.1f}")
        print(f"  Y范围={max(ys)-min(ys):.1f} Z范围={max(zs)-min(zs):.1f}")
        # 判断哪个轴是高度
        y_range = max(ys) - min(ys)
        z_range = max(zs) - min(zs)
        if z_range > y_range * 2:
            print("  >>> Z 轴范围远大于 Y，模型可能是 Z 朝上，需要旋转 -90° X")
        else:
            print("  >>> Y 轴范围正常，模型可能已经是 Y 朝上")
    return obj


def fix_coordinate_system(obj):
    """修正坐标系——如果模型是 Z 朝上，旋转 -90° 绕 X 轴

    Blender/Godot 都是 Y 朝上。如果 PLY 是 Z 朝上，
    旋转后 Z 变 Y，Y 变 -Z。

    [param obj] 网格对象
    """
    mesh = obj.data
    xs = [v.co.x for v in mesh.vertices]
    ys = [v.co.y for v in mesh.vertices]
    zs = [v.co.z for v in mesh.vertices]
    y_range = max(ys) - min(ys)
    z_range = max(zs) - min(zs)

    # 如果 Z 范围远大于 Y 范围，说明 Z 是高度轴，需要旋转
    if z_range > y_range * 2:
        print("  正在旋转模型 -90° 绕 X 轴（Z朝上 -> Y朝上）...")
        obj.rotation_euler = (math.radians(-90), 0, 0)
        bpy.context.view_layer.update()

        # 旋转后重新检查
        mesh = obj.data
        xs = [v.co.x for v in mesh.vertices]
        ys = [v.co.y for v in mesh.vertices]
        zs = [v.co.z for v in mesh.vertices]
        print(f"  旋转后边界 X: {min(xs):.1f}~{max(xs):.1f}")
        print(f"  旋转后边界 Y: {min(ys):.1f}~{max(ys):.1f}")
        print(f"  旋转后边界 Z: {min(zs):.1f}~{max(zs):.1f}")
    else:
        print("  无需旋转，模型已是 Y 朝上")


def setup_vertex_color_material(obj):
    """为模型设置顶点颜色材质

    [param obj] 网格对象
    """
    mesh = obj.data

    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")

    if mesh.color_attributes and len(mesh.color_attributes) > 0:
        color_attr = mesh.color_attributes[0]
        print(f"  使用顶点颜色: {color_attr.name}")

        vcol_node = mat.node_tree.nodes.new("ShaderNodeVertexColor")
        vcol_node.layer_name = color_attr.name
        mat.node_tree.links.new(vcol_node.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.8
    else:
        print("  无顶点颜色，使用默认灰色材质")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (0.7, 0.65, 0.6, 1.0)
            bsdf.inputs["Roughness"].default_value = 0.8

    mesh.materials.append(mat)


def export_glb(filepath):
    """导出为 GLB 文件

    [param filepath] 输出 GLB 文件路径
    """
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    # 应用变换后再导出（确保旋转被烘焙到网格）
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
    )
    size_mb = os.path.getsize(filepath) / (1024 * 1024)
    print(f"  导出完成: {filepath} ({size_mb:.1f} MB)")


def convert(input_ply, output_glb):
    """转换单个 PLY 为 GLB（含坐标系修正）

    [param input_ply] 输入 PLY 文件路径
    [param output_glb] 输出 GLB 文件路径
    """
    if not os.path.exists(input_ply):
        print(f"  错误: 文件不存在 {input_ply}")
        return False

    clear_scene()
    obj = import_ply(input_ply)
    if obj is None:
        print("  错误: 导入失败")
        return False

    fix_coordinate_system(obj)
    setup_vertex_color_material(obj)
    export_glb(output_glb)
    return True


def main():
    """主函数"""
    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 2:
            convert(args[0], args[1])
            return


if __name__ == "__main__":
    main()
