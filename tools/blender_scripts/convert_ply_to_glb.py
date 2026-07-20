"""
PLY 转 GLB 转换脚本

将混元3D 导出的 PLY 格式模型转换为 Godot 支持的 GLB 格式。

用法：
  blender --background --python convert_ply_to_glb.py -- <input.ply> <output.glb>

示例：
  blender --background --python convert_ply_to_glb.py -- "D:\models\village.ply" "D:\output\village.glb"

如果不带参数，则批量转换 assets/models/raw/ 目录下所有 .ply 文件。
"""
import bpy
import os
import sys


def clear_scene():
    """清空场景中所有对象"""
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
    """
    # Blender 4.x 使用 wm.ply_import
    bpy.ops.wm.ply_import(filepath=filepath)
    obj = bpy.context.active_object
    if obj is None:
        # 尝试获取最新导入的对象
        for o in bpy.context.scene.objects:
            if o.type == 'MESH':
                obj = o
                break
    if obj:
        obj.name = os.path.splitext(os.path.basename(filepath))[0]
        print(f"  导入完成: {obj.name}, 顶点数: {len(obj.data.vertices)}")
    else:
        print(f"  导入失败: 未找到网格对象")
    return obj


def setup_material(obj):
    """为模型设置基础材质（如果 PLY 没有带材质）"""
    if len(obj.data.materials) > 0:
        return  # 已有材质
    mat = bpy.data.materials.new(name=obj.name + "_mat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.7, 0.65, 0.6, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.8
    obj.data.materials.append(mat)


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
    print(f"  导出完成: {filepath}")


def convert_single(input_ply, output_glb):
    """转换单个 PLY 文件为 GLB

    [param input_ply] 输入 PLY 文件路径
    [param output_glb] 输出 GLB 文件路径
    """
    if not os.path.exists(input_ply):
        print(f"  错误: 文件不存在 {input_ply}")
        return False

    clear_scene()
    obj = import_ply(input_ply)
    setup_material(obj)
    export_glb(output_glb)
    return True


def convert_batch(raw_dir, output_dir):
    """批量转换目录下所有 PLY 文件

    [param raw_dir] PLY 文件所在目录
    [param output_dir] GLB 输出目录
    """
    ply_files = [f for f in os.listdir(raw_dir) if f.lower().endswith('.ply')]
    if not ply_files:
        print(f"  目录 {raw_dir} 中没有 .ply 文件")
        return

    print(f"\n找到 {len(ply_files)} 个 PLY 文件，开始批量转换...\n")

    success = 0
    for ply_file in ply_files:
        input_path = os.path.join(raw_dir, ply_file)
        glb_name = os.path.splitext(ply_file)[0] + '.glb'
        output_path = os.path.join(output_dir, glb_name)
        print(f"转换: {ply_file} -> {glb_name}")
        if convert_single(input_path, output_path):
            success += 1

    print(f"\n批量转换完成: {success}/{len(ply_files)} 成功")


def main():
    """主函数

    支持两种模式：
    1. 命令行带参数：convert_ply_to_glb.py -- input.ply output.glb
    2. 无参数：批量转换 raw 目录
    """
    project_root = r"D:\code\game\way-back-home"
    raw_dir = os.path.join(project_root, "assets", "models", "raw")
    models_dir = os.path.join(project_root, "assets", "models")

    # 检查命令行参数（blender --python script.py -- arg1 arg2）
    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 2:
            convert_single(args[0], args[1])
            return
        elif len(args) == 1:
            # 只指定输入，输出到 models 目录同名 glb
            input_ply = args[0]
            glb_name = os.path.splitext(os.path.basename(input_ply))[0] + '.glb'
            output_glb = os.path.join(models_dir, glb_name)
            convert_single(input_ply, output_glb)
            return

    # 无参数：批量转换
    convert_batch(raw_dir, models_dir)


if __name__ == "__main__":
    main()
