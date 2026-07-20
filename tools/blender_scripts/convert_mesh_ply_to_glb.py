"""
PLY 网格转 GLB 脚本（支持顶点颜色）

适用于混元3D 导出的 Collider Mesh（PLY 格式，含顶点+面+RGB颜色）。
将 PLY 转换为 Godot 支持的 GLB，保留顶点颜色。

用法：
  blender --background --python convert_mesh_ply_to_glb.py -- input.ply output.glb
"""
import bpy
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
        # 检查顶点颜色
        if mesh.color_attributes and len(mesh.color_attributes) > 0:
            print(f"  顶点颜色属性: {mesh.color_attributes[0].name}")
        else:
            print(f"  无顶点颜色")
    return obj


def setup_vertex_color_material(obj):
    """为模型设置顶点颜色材质

    使用 Vertex Color 节点将顶点颜色连接到 Principled BSDF 的 Base Color。

    [param obj] 网格对象
    """
    mesh = obj.data

    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")

    if mesh.color_attributes and len(mesh.color_attributes) > 0:
        color_attr = mesh.color_attributes[0]
        print(f"  使用顶点颜色: {color_attr.name}")

        # 创建 Vertex Color 节点并连接到 Base Color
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
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
    )
    size_mb = os.path.getsize(filepath) / (1024 * 1024)
    print(f"  导出完成: {filepath} ({size_mb:.1f} MB)")


def convert(input_ply, output_glb):
    """转换单个 PLY 为 GLB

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

    setup_vertex_color_material(obj)
    export_glb(output_glb)
    return True


def main():
    """主函数"""
    project_root = r"D:\code\game\way-back-home"
    models_dir = os.path.join(project_root, "assets", "models")

    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 2:
            convert(args[0], args[1])
            return
        elif len(args) == 1:
            input_ply = args[0]
            glb_name = os.path.splitext(os.path.basename(input_ply))[0] + '.glb'
            output_glb = os.path.join(models_dir, glb_name)
            convert(input_ply, output_glb)
            return


if __name__ == "__main__":
    main()
