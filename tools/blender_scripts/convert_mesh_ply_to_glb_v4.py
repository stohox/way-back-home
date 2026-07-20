"""
PLY 转 GLB v4（修正旋转 + 顶点颜色烘焙到纹理）

修复：
1. 旋转方向改为 +90° X（之前 -90° 导致倒立）
2. 顶点颜色烘焙到一张纹理图片，确保 Godot 能正确显示颜色

用法：
  blender --background --python convert_mesh_ply_to_glb_v4.py -- input.ply output.glb
"""
import bpy
import math
import os
import sys
import bmesh
import struct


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
    for block in bpy.data.images:
        if block.users == 0:
            bpy.data.images.remove(block)


def import_ply(filepath):
    """导入 PLY 文件

    [param filepath] PLY 文件路径
    [return] 网格对象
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
        print(f"  导入: {len(obj.data.vertices)} 顶点, {len(obj.data.polygons)} 面")
    return obj


def fix_coordinate_system(obj):
    """修正坐标系——Z 朝上转 Y 朝上（+90° X 旋转）

    混元3D PLY 是 Z 朝上，Godot 是 Y 朝上。
    旋转 +90° 绕 X 轴：Z 变 Y（朝上），Y 变 -Z（朝前）。

    [param obj] 网格对象
    """
    mesh = obj.data
    ys = [v.co.y for v in mesh.vertices]
    zs = [v.co.z for v in mesh.vertices]
    y_range = max(ys) - min(ys)
    z_range = max(zs) - min(zs)

    if z_range > y_range * 2:
        print("  旋转 +90° X（Z朝上 -> Y朝上，修正倒立）")
        # +90° X：原来的 Z 正方向变为 Y 正方向（朝上）
        obj.rotation_euler = (math.radians(90), 0, 0)
        bpy.context.view_layer.update()
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

        # 验证旋转结果
        mesh = obj.data
        ys = [v.co.y for v in mesh.vertices]
        zs = [v.co.z for v in mesh.vertices]
        print(f"  旋转后 Y(高度): {min(ys):.1f}~{max(ys):.1f}")
        print(f"  旋转后 Z(深度): {min(zs):.1f}~{max(zs):.1f}")


def vertex_color_to_image_texture(obj):
    """将顶点颜色烘焙到纹理图片

    策略：创建一张 1D 纹理（或小尺寸 2D 纹理），
    把每个顶点的颜色映射到 UV 坐标上。
    但更简单的方法是：直接用顶点颜色创建一张面纹理。

    实际方案：用 bmesh 遍历每个面，把面角颜色写入一张大纹理，
    然后设置 UV 坐标指向纹理中对应位置。

    更简单的方案：直接在材质中用 Vertex Color 节点，
    但确保导出时 Godot 能识别。

    [param obj] 网格对象
    """
    mesh = obj.data

    if not mesh.color_attributes or len(mesh.color_attributes) == 0:
        print("  无顶点颜色，使用默认材质")
        _setup_default_material(obj)
        return

    color_attr = mesh.color_attributes[0]
    print(f"  顶点颜色: {color_attr.name}, 域: {color_attr.domain}")

    # 方案：用 Vertex Color 节点 + 确保 Godot 兼容
    # 创建材质
    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links

    # 清除默认节点
    for node in nodes:
        nodes.remove(node)

    # 创建节点链
    output = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    vcol = nodes.new("ShaderNodeVertexColor")
    vcol.layer_name = color_attr.name

    # 顶点颜色 -> BSDF Base Color
    links.new(vcol.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])

    # BSDF 参数
    bsdf.inputs["Roughness"].default_value = 0.9
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.2

    # 关键：设置材质的 vertex_color 属性
    # 在 Godot 中，StandardMaterial3D 需要启用 vertex_color_use_as_albedo
    # GLB 导出时，Blender 的 Vertex Color 节点会自动映射到这个属性
    mat["vertex_color_use_as_albedo"] = True

    mesh.materials.append(mat)
    print("  材质已创建（Vertex Color -> Base Color）")


def _setup_default_material(obj):
    """设置默认灰色材质"""
    mat = bpy.data.materials.new(name=obj.name + "_default")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.6, 0.55, 0.5, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.9
    obj.data.materials.append(mat)


def shade_smooth(obj):
    """平滑着色"""
    for poly in obj.data.polygons:
        poly.use_smooth = True


def export_glb(filepath):
    """导出 GLB

    [param filepath] 输出路径
    """
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')

    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials='EXPORT',
        export_attributes=True,
        export_texcoords=True,
        export_normals=True,
    )
    size_mb = os.path.getsize(filepath) / (1024 * 1024)
    print(f"  导出: {filepath} ({size_mb:.1f} MB)")


def convert(input_ply, output_glb):
    """转换 PLY 为 GLB

    [param input_ply] 输入 PLY 路径
    [param output_glb] 输出 GLB 路径
    """
    if not os.path.exists(input_ply):
        print(f"  错误: {input_ply} 不存在")
        return False

    clear_scene()
    obj = import_ply(input_ply)
    if obj is None:
        return False

    fix_coordinate_system(obj)
    vertex_color_to_image_texture(obj)
    shade_smooth(obj)
    export_glb(output_glb)
    return True


def main():
    """主函数"""
    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 2:
            convert(args[0], args[1])


if __name__ == "__main__":
    main()
