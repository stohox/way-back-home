"""
PLY 点云转 GLB 网格脚本

混元3D 导出的 PLY 是点云格式（只有顶点没有面）。
本脚本将点云转换为网格后导出为 GLB。

转换方法：
1. 导入 PLY 点云
2. 用 Convex Hull 包裹点云生成面（快速但粗糙）
   或用 Delaunay 三角化（精细但慢）
3. 添加顶点颜色作为材质
4. 导出 GLB

用法：
  blender --background --python convert_pointcloud_to_glb.py -- input.ply output.glb
"""
import bpy
import bmesh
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
    """导入 PLY 点云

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
        print(f"  导入点云: {obj.name}")
        print(f"  顶点数: {len(mesh.vertices)}")
        print(f"  面数: {len(mesh.polygons)}")
    return obj


def pointcloud_to_mesh(obj):
    """将点云转换为网格

    策略：用 bmesh 的 Convex Hull 包裹所有顶点生成面。
    对于密集点云效果较好，能保留整体形状。

    [param obj] 点云对象
    [return] 转换后的网格对象
    """
    mesh = obj.data

    # 创建 bmesh 并添加所有顶点
    bm = bmesh.new()
    bm.from_mesh(mesh)

    # 方法：Convex Hull（凸包）——快速但只生成外轮廓
    # 适合整体形状的模型
    print("  正在生成凸包网格...")
    # Blender 4.x bmesh.ops.convex_hull 参数名是 'input'
    bmesh.ops.convex_hull(bm, input=bm.verts)

    # 删除松散的顶点（不在面上的孤立点）
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')

    # 将 bmesh 写回网格
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    # Blender 4.x 不再需要 calc_normals，normal_update 已处理
    print(f"  网格生成完成: 顶点={len(mesh.vertices)}, 面={len(mesh.polygons)}")
    return obj


def setup_vertex_color_material(obj):
    """为模型设置顶点颜色材质

    如果 PLY 带有顶点颜色，使用顶点颜色作为材质颜色。
    否则使用默认灰色材质。

    [param obj] 网格对象
    """
    mesh = obj.data

    # 创建材质
    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")

    # 检查是否有顶点颜色
    if mesh.color_attributes and len(mesh.color_attributes) > 0:
        color_attr = mesh.color_attributes[0]
        print(f"  发现顶点颜色属性: {color_attr.name}")

        # 启用顶点颜色渲染
        if bsdf:
            # 创建 Vertex Color 节点并连接到 Base Color
            vcol_node = mat.node_tree.nodes.new("ShaderNodeVertexColor")
            vcol_node.layer_name = color_attr.name
            mat.node_tree.links.new(vcol_node.outputs["Color"], bsdf.inputs["Base Color"])
            bsdf.inputs["Roughness"].default_value = 0.8
    else:
        print("  无顶点颜色，使用默认材质")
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
    """转换单个 PLY 点云为 GLB 网格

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

    mesh = obj.data
    if len(mesh.polygons) == 0:
        # 点云——需要转换为网格
        pointcloud_to_mesh(obj)
    else:
        print("  PLY 已有面数据，无需转换")

    setup_vertex_color_material(obj)
    export_glb(output_glb)
    return True


def main():
    """主函数"""
    project_root = r"D:\code\game\way-back-home"
    raw_dir = os.path.join(project_root, "assets", "models", "raw")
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

    # 批量转换
    ply_files = [f for f in os.listdir(raw_dir) if f.lower().endswith('.ply')]
    if not ply_files:
        print(f"目录 {raw_dir} 中没有 .ply 文件")
        return

    print(f"\n找到 {len(ply_files)} 个 PLY 文件，开始批量转换...\n")
    for ply_file in ply_files:
        input_path = os.path.join(raw_dir, ply_file)
        glb_name = os.path.splitext(ply_file)[0] + '.glb'
        output_path = os.path.join(models_dir, glb_name)
        print(f"转换: {ply_file} -> {glb_name}")
        convert(input_path, output_path)
        print()


if __name__ == "__main__":
    main()
