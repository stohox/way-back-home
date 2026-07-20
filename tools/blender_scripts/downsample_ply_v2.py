"""
PLY 点云降采样脚本 v2（纯 Python 写入，不导出面数据）

GDGS 插件只支持纯点云 PLY（顶点+颜色），不支持面数据。
Blender 的 PLY 导出会加面数据，导致 GDGS 无法导入。
本脚本用 Python 直接写入 PLY 文件，只保留顶点和颜色。

用法：
  blender --background --python downsample_ply_v2.py -- input.ply output.ply 50000
"""
import os
import sys
import struct


def read_ply_vertices(filepath):
    """读取 PLY 文件中的顶点数据（位置+颜色）

    [param filepath] PLY 文件路径
    [return] 顶点列表 [(x, y, z, r, g, b), ...]
    """
    vertices = []
    with open(filepath, 'rb') as f:
        # 读取头部
        header = b''
        while True:
            line = f.readline()
            header += line
            if line.strip() == b'end_header':
                break

        # 解析头部
        header_str = header.decode('ascii')
        vertex_count = 0
        properties = []
        in_vertex = False
        for line in header_str.split('\n'):
            line = line.strip()
            if line == 'element vertex':
                in_vertex = True
            elif line.startswith('element vertex '):
                vertex_count = int(line.split()[-1])
                in_vertex = True
            elif line.startswith('element face'):
                in_vertex = False
            elif line.startswith('property') and in_vertex:
                parts = line.split()
                if len(parts) >= 3:
                    prop_type = parts[1]
                    prop_name = parts[2]
                    properties.append((prop_type, prop_name))

        print(f"  顶点数: {vertex_count}")
        print(f"  属性: {properties}")

        # 读取顶点数据
        # 判断是 ASCII 还是 binary
        is_binary = 'binary_little_endian' in header_str

        if is_binary:
            # 计算每个顶点的字节大小
            type_sizes = {'double': 8, 'float': 4, 'int': 4, 'uint': 4,
                         'short': 2, 'ushort': 2, 'char': 1, 'uchar': 1}
            vertex_size = sum(type_sizes.get(t, 4) for t, _ in properties)

            for i in range(vertex_count):
                data = f.read(vertex_size)
                offset = 0
                x = y = z = 0.0
                r = g = b = 128
                for prop_type, prop_name in properties:
                    size = type_sizes.get(prop_type, 4)
                    raw = data[offset:offset+size]
                    offset += size
                    if prop_type == 'double':
                        val = struct.unpack('<d', raw)[0]
                    elif prop_type == 'float':
                        val = struct.unpack('<f', raw)[0]
                    elif prop_type in ('int', 'uint'):
                        val = struct.unpack('<I', raw)[0]
                    elif prop_type in ('short', 'ushort'):
                        val = struct.unpack('<H', raw)[0]
                    elif prop_type in ('char', 'uchar'):
                        val = struct.unpack('<B', raw)[0]
                    else:
                        val = 0

                    if prop_name == 'x': x = val
                    elif prop_name == 'y': y = val
                    elif prop_name == 'z': z = val
                    elif prop_name == 'red': r = val
                    elif prop_name == 'green': g = val
                    elif prop_name == 'blue': b = val

                vertices.append((x, y, z, r, g, b))
        else:
            # ASCII 格式
            for i in range(vertex_count):
                line = f.readline().decode('ascii').strip()
                parts = line.split()
                x = y = z = 0.0
                r = g = b = 128
                for j, (prop_type, prop_name) in enumerate(properties):
                    if j < len(parts):
                        val = parts[j]
                        if prop_name == 'x': x = float(val)
                        elif prop_name == 'y': y = float(val)
                        elif prop_name == 'z': z = float(val)
                        elif prop_name == 'red': r = int(val)
                        elif prop_name == 'green': g = int(val)
                        elif prop_name == 'blue': b = int(val)
                vertices.append((x, y, z, r, g, b))

    return vertices


def write_ply_pointcloud(filepath, vertices):
    """写入纯点云 PLY 文件（只有顶点+颜色，无面数据）

    [param filepath] 输出路径
    [param vertices] 顶点列表 [(x, y, z, r, g, b), ...]
    """
    with open(filepath, 'wb') as f:
        # 写入头部（ASCII）
        header = f"""ply
format binary_little_endian 1.0
comment Downsampled by downsample_ply_v2.py
element vertex {len(vertices)}
property float x
property float y
property float z
property uchar red
property uchar green
property uchar blue
end_header
"""
        f.write(header.encode('ascii'))

        # 写入顶点数据（binary）
        for x, y, z, r, g, b in vertices:
            f.write(struct.pack('<fffBBB', float(x), float(y), float(z), int(r), int(g), int(b)))


def downsample(input_path, output_path, target_count):
    """降采样 PLY 点云

    [param input_path] 输入 PLY 路径
    [param output_path] 输出 PLY 路径
    [param target_count] 目标点数
    """
    print(f"  读取: {input_path}")
    vertices = read_ply_vertices(input_path)
    total = len(vertices)
    print(f"  原始点数: {total}")

    if total <= target_count:
        print(f"  点数已少于目标，直接写入")
        write_ply_pointcloud(output_path, vertices)
        return

    # 均匀采样
    step = total / target_count
    sampled = []
    i = 0.0
    while int(i) < total:
        sampled.append(vertices[int(i)])
        i += step

    print(f"  降采样后点数: {len(sampled)}")
    write_ply_pointcloud(output_path, sampled)
    print(f"  导出: {output_path}")


def main():
    """主函数"""
    argv = sys.argv
    if "--" in argv:
        args = argv[argv.index("--") + 1:]
        if len(args) >= 3:
            downsample(args[0], args[1], int(args[2]))
        elif len(args) >= 2:
            downsample(args[0], args[1], 50000)


if __name__ == "__main__":
    main()
