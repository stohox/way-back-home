"""
PLY 点云降采样脚本 v3（保留所有 3DGS 属性）

3DGS 的 PLY 文件包含特殊属性：f_dc_0/1/2（球谐颜色）、opacity、scale、rot。
本脚本保留所有原始属性，只做均匀采样减少点数。

用法：
  python downsample_ply_v3.py input.ply output.ply 50000
"""
import os
import sys
import struct
import shutil


def read_ply_header(filepath):
    """读取 PLY 头部信息

    [param filepath] PLY 文件路径
    [return] (header_str, vertex_count, properties, face_section, header_bytes)
    """
    with open(filepath, 'rb') as f:
        header_bytes = b''
        while True:
            line = f.readline()
            header_bytes += line
            if line.strip() == b'end_header':
                break

        header_str = header_bytes.decode('ascii')

        # 解析顶点属性
        vertex_count = 0
        properties = []
        in_vertex = False
        face_section = []

        for line in header_str.split('\n'):
            line = line.strip()
            if not line:
                continue
            if line.startswith('format'):
                continue
            if line == 'ply':
                continue
            if line == 'end_header':
                continue
            if line.startswith('comment'):
                continue
            if line.startswith('element vertex'):
                in_vertex = True
                vertex_count = int(line.split()[-1])
            elif line.startswith('element face'):
                in_vertex = False
                face_section.append(line)
            elif line.startswith('property') and in_vertex:
                parts = line.split()
                if len(parts) >= 3:
                    properties.append((parts[1], parts[2]))  # (type, name)
            elif line.startswith('property list'):
                face_section.append(line)

        return header_str, vertex_count, properties, face_section, len(header_bytes)


def get_type_size(type_name):
    """获取数据类型的字节大小

    [param type_name] 类型名
    [return] 字节大小
    """
    sizes = {
        'double': 8, 'float': 4, 'int': 4, 'uint': 4,
        'short': 2, 'ushort': 2, 'char': 1, 'uchar': 1,
        'int8': 1, 'uint8': 1, 'int16': 2, 'uint16': 2,
        'int32': 4, 'uint32': 4, 'float32': 4, 'float64': 8,
    }
    return sizes.get(type_name, 4)


def downsample(input_path, output_path, target_count):
    """降采样 PLY 点云（保留所有属性）

    [param input_path] 输入 PLY 路径
    [param output_path] 输出 PLY 路径
    [param target_count] 目标点数
    """
    print(f"  读取: {input_path}")
    header_str, vertex_count, properties, face_section, header_len = read_ply_header(input_path)
    print(f"  原始顶点数: {vertex_count}")
    print(f"  属性: {[(t, n) for t, n in properties]}")

    if vertex_count <= target_count:
        print(f"  点数已少于目标，直接复制")
        shutil.copy2(input_path, output_path)
        return

    # 计算每个顶点的字节大小
    vertex_size = sum(get_type_size(t) for t, _ in properties)
    print(f"  每顶点字节数: {vertex_size}")

    # 均匀采样：计算要保留的顶点索引
    step = vertex_count / target_count
    keep_indices = set()
    i = 0.0
    while int(i) < vertex_count:
        keep_indices.add(int(i))
        i += step

    new_count = len(keep_indices)
    print(f"  降采样后顶点数: {new_count}")

    # 写入新的 PLY 文件
    with open(input_path, 'rb') as fin, open(output_path, 'wb') as fout:
        # 跳过原始头部
        fin.seek(header_len)

        # 写入新头部（只保留顶点，不保留面）
        header_lines = [
            'ply',
            'format binary_little_endian 1.0',
            'comment Downsampled by downsample_ply_v3.py',
            f'element vertex {new_count}',
        ]
        for prop_type, prop_name in properties:
            header_lines.append(f'property {prop_type} {prop_name}')
        header_lines.append('end_header')
        new_header = '\n'.join(header_lines) + '\n'
        fout.write(new_header.encode('ascii'))

        # 复制保留的顶点数据
        kept = 0
        for idx in range(vertex_count):
            data = fin.read(vertex_size)
            if idx in keep_indices:
                fout.write(data)
                kept += 1

    print(f"  导出: {output_path} ({kept} 顶点)")


def main():
    """主函数

    参数：input.ply output.ply target_count
    """
    if len(sys.argv) >= 4:
        downsample(sys.argv[1], sys.argv[2], int(sys.argv[3]))
    elif len(sys.argv) >= 3:
        downsample(sys.argv[1], sys.argv[2], 50000)
    else:
        print("用法: python downsample_ply_v3.py input.ply output.ply [target_count]")
        print("默认 target_count=50000")


if __name__ == "__main__":
    main()
