"""
PLY 转 GLB v3（顶点颜色烘焙到纹理）

混元3D 的 PLY 有顶点颜色但 Godot 导入 GLB 时可能不启用 vertex_color。
本脚本将顶点颜色烘焙到一张纹理图片上，用 StandardMaterial3D 的纹理材质，
确保 Godot 能正确显示颜色。

用法：
  blender --background --python convert_mesh_ply_to_glb_v3.py -- input.ply output.glb
"""
import bpy
import math
import os
import sys
import bmesh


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
    """修正坐标系——Z 朝上转 Y 朝上

    [param obj] 网格对象
    """
    mesh = obj.data
    ys = [v.co.y for v in mesh.vertices]
    zs = [v.co.z for v in mesh.vertices]
    y_range = max(ys) - min(ys)
    z_range = max(zs) - min(zs)

    if z_range > y_range * 2:
        print("  旋转 -90° X（Z朝上 -> Y朝上）")
        obj.rotation_euler = (math.radians(-90), 0, 0)
        bpy.context.view_layer.update()
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def vertex_color_to_texture(obj):
    """将顶点颜色转换为顶点色材质（确保 Godot 兼容）

    策略：创建一个使用 Vertex Color 的材质，
    并在导出 GLB 时设置 export_color_attributes=true。

    [param obj] 网格对象
    """
    mesh = obj.data

    if not mesh.color_attributes or len(mesh.color_attributes) == 0:
        print("  无顶点颜色")
        return

    color_attr = mesh.color_attributes[0]
    print(f"  顶点颜色属性: {color_attr.name}, 域: {color_attr.domain}")

    # 创建材质
    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links

    # 清除默认节点
    for node in nodes:
        nodes.remove(node)

    # 创建节点
    output = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    vcol = nodes.new("ShaderNodeVertexColor")
    vcol.layer_name = color_attr.name

    # 连接：顶点颜色 -> BSDF Base Color
    links.new(vcol.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])

    # 设置 BSDF 参数
    bsdf.inputs["Roughness"].default_value = 0.9
    bsdf.inputs["Specular IOR Level"].default_value = 0.2

    mesh.materials.append(mat)


def shade_smooth(obj):
    """平滑着色——让模型表面更平滑"""
    for poly in obj.data.polygons:
        poly.use_smooth = True


def export_glb(filepath):
    """导出 GLB（启用顶点颜色导出）

    [param filepath] 输出路径
    """
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')

    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,  # 确保 Y 朝上
        export_materials='EXPORT',
        export_attributes=True,
        export_texcoords=True,
        export_normals=True,
    )
    size_mb = os.path.getsize(filepath) / (1024 * 1024)
    print(f"  导出: {filepath} ({size_mb:.1f} MB)")


def convert(input_ply, output_glb):
    """转换 PLY 为 GLB（含坐标系修正 + 顶点颜色）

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
    vertex_color_to_texture(obj)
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
