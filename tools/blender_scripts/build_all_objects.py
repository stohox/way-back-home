"""
10 个记忆物件建模脚本

用 bpy 程序化生成游戏中 10 个核心物件。
每个物件单独导出为 .glb，便于在 Godot 中按需加载。

物件列表：
  1. old_camera - 旧胶片相机（田六村）
  2. water_well - 露天水井（田六村）
  3. calendar_2008 - 2008 年挂历（田六村）
  4. radio - 旧收音机（田六村）
  5. abacus - 木算盘（桥东市场）
  6. old_freezer - 老冰柜（桥东市场）
  7. riverside_bike - 桥边旧自行车（桥东市场）
  8. iron_gate - 铁栅栏校门（中心小学）
  9. blackboard - 黑板报（中心小学）
  10. bike_shed - 自行车棚（中心小学）
"""
import bpy
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_tianliu_2008_house import clear_scene, create_material, add_cube, add_cylinder, add_plane, export_glb


# ============================================================
# 物件 1：旧胶片相机
# ============================================================
def build_old_camera(mats):
    """旧胶片相机——长方体机身 + 圆柱体镜头"""
    mat_body = create_material("相机机身", (0.15, 0.15, 0.18), roughness=0.6)
    mat_lens = create_material("镜头", (0.05, 0.05, 0.08), roughness=0.2)
    mat_leather = create_material("皮革", (0.20, 0.12, 0.08), roughness=0.9)

    # 机身
    add_cube("相机机身", (0, 0, 0.15), (0.3, 0.2, 0.2), mat_body)
    # 皮革包裹
    add_cube("皮革包裹", (0, 0, 0.15), (0.32, 0.22, 0.15), mat_leather)
    # 镜头
    add_cylinder("镜头", (0, 0.12, 0.15), 0.06, 0.12, mat_lens,
                 rotation=(math.radians(90), 0, 0))
    # 镜头前端
    add_cylinder("镜头前端", (0, 0.18, 0.15), 0.07, 0.02, mat_lens,
                 rotation=(math.radians(90), 0, 0))
    # 顶部取景器
    add_cube("取景器", (0, 0, 0.28), (0.08, 0.08, 0.06), mat_body)
    # 闪光灯
    add_cube("闪光灯", (0.1, 0, 0.28), (0.06, 0.06, 0.04), mat_body)


# ============================================================
# 物件 2：露天水井
# ============================================================
def build_water_well(mats):
    """露天水井——圆柱体井壁 + 井水 + 井台"""
    mat_stone = create_material("井石", (0.45, 0.42, 0.38), roughness=0.9)
    mat_water = create_material("井水", (0.1, 0.15, 0.2), roughness=0.1)
    mat_wood = create_material("井架木", (0.35, 0.22, 0.12), roughness=0.8)

    # 井台
    add_cylinder("井台", (0, 0, 0.1), 0.8, 0.2, mat_stone)
    # 井壁
    add_cylinder("井壁", (0, 0, 0.5), 0.6, 0.8, mat_stone)
    # 井水
    add_cylinder("井水", (0, 0, 0.3), 0.55, 0.05, mat_water)
    # 井架立柱（两根）
    add_cube("井架左柱", (-0.7, 0, 1.0), (0.1, 0.1, 1.8), mat_wood)
    add_cube("井架右柱", (0.7, 0, 1.0), (0.1, 0.1, 1.8), mat_wood)
    # 井架横梁
    add_cube("井架横梁", (0, 0, 1.85), (1.5, 0.1, 0.1), mat_wood)


# ============================================================
# 物件 3：2008 年挂历
# ============================================================
def build_calendar(mats):
    """2008 年 8 月挂历——薄板 + 福娃图案占位"""
    mat_paper = create_material("挂历纸", (0.85, 0.82, 0.75), roughness=0.9)
    mat_red = create_material("福娃红", (0.75, 0.15, 0.10), roughness=0.8)
    mat_frame = create_material("挂历框", (0.30, 0.20, 0.12), roughness=0.7)

    # 挂历主体
    add_cube("挂历主体", (0, 0, 0), (0.4, 0.02, 0.6), mat_paper)
    # 福娃图案区（上半部分红色）
    add_cube("福娃图案区", (0, -0.015, 0.15), (0.38, 0.01, 0.25), mat_red)
    # 日期区（下半部分白色，已有底色）
    # 挂历边框
    add_cube("挂历边框", (0, 0, 0), (0.42, 0.03, 0.62), mat_frame)


# ============================================================
# 物件 4：旧收音机
# ============================================================
def build_radio(mats):
    """旧收音机——长方体机身 + 喇叭网 + 旋钮"""
    mat_body = create_material("收音机壳", (0.45, 0.35, 0.20), roughness=0.7)
    mat_speaker = create_material("喇叭网", (0.15, 0.15, 0.15), roughness=0.9)
    mat_knob = create_material("旋钮", (0.20, 0.15, 0.10), roughness=0.6)

    # 机身
    add_cube("收音机机身", (0, 0, 0.1), (0.5, 0.3, 0.2), mat_body)
    # 喇叭网
    add_cube("喇叭网", (0, -0.16, 0.1), (0.35, 0.01, 0.15), mat_speaker)
    # 旋钮 1
    add_cylinder("音量旋钮", (0.2, 0.16, 0.1), 0.03, 0.04, mat_knob,
                 rotation=(math.radians(90), 0, 0))
    # 旋钮 2
    add_cylinder("调频旋钮", (-0.2, 0.16, 0.1), 0.03, 0.04, mat_knob,
                 rotation=(math.radians(90), 0, 0))
    # 天线
    add_cylinder("天线", (0.2, 0, 0.35), 0.01, 0.3, mat_knob)


# ============================================================
# 物件 5：木算盘
# ============================================================
def build_abacus(mats):
    """木算盘——木框 + 算珠"""
    mat_frame = create_material("算盘框", (0.40, 0.25, 0.15), roughness=0.7)
    mat_bead = create_material("算珠", (0.50, 0.35, 0.20), roughness=0.5)

    # 外框
    add_cube("算盘外框", (0, 0, 0.02), (0.4, 0.3, 0.06), mat_frame)
    # 中梁
    add_cube("算盘中梁", (0, 0, 0.04), (0.38, 0.02, 0.02), mat_frame)

    # 算珠（简化——每档 2 颗上珠 + 5 颗下珠，共 7 档）
    for col in range(-3, 4):
        x = col * 0.05
        # 上珠 2 颗
        for i in range(2):
            add_cylinder(f"上珠_{col}_{i}", (x, 0.08, 0.06), 0.018, 0.015, mat_bead)
        # 下珠 5 颗
        for i in range(5):
            add_cylinder(f"下珠_{col}_{i}", (x, -0.05 - i * 0.04, 0.06), 0.018, 0.015, mat_bead)


# ============================================================
# 物件 6：老冰柜
# ============================================================
def build_old_freezer(mats):
    """老冰柜——立方体柜身 + 玻璃门"""
    mat_body = create_material("冰柜壳", (0.30, 0.30, 0.32), roughness=0.5)
    mat_glass = create_material("冰柜玻璃", (0.6, 0.7, 0.8), roughness=0.1)
    mat_frame = create_material("冰柜框", (0.20, 0.20, 0.22), roughness=0.6)

    # 柜身
    add_cube("冰柜柜身", (0, 0, 0.4), (0.8, 0.5, 0.8), mat_body)
    # 玻璃门
    add_cube("冰柜玻璃门", (0, 0.26, 0.5), (0.7, 0.02, 0.5), mat_glass)
    # 门框
    add_cube("冰柜门框上", (0, 0.26, 0.78), (0.75, 0.05, 0.05), mat_frame)
    add_cube("冰柜门框下", (0, 0.26, 0.22), (0.75, 0.05, 0.05), mat_frame)


# ============================================================
# 物件 7：旧自行车
# ============================================================
def build_riverside_bike(mats):
    """旧自行车——两个轮子 + 车架"""
    mat_frame = create_material("车架", (0.15, 0.20, 0.35), roughness=0.6)
    mat_tire = create_material("轮胎", (0.08, 0.08, 0.08), roughness=0.9)
    mat_seat = create_material("车座", (0.15, 0.10, 0.08), roughness=0.8)

    # 前轮
    add_cylinder("前轮", (0.6, 0, 0.35), 0.35, 0.04, mat_tire,
                 rotation=(0, math.radians(90), 0))
    # 后轮
    add_cylinder("后轮", (-0.6, 0, 0.35), 0.35, 0.04, mat_tire,
                 rotation=(0, math.radians(90), 0))
    # 车架（简化为几根杆）
    add_cube("车架主梁", (0, 0, 0.6), (1.0, 0.04, 0.04), mat_frame)
    add_cube("车架前叉", (0.6, 0, 0.5), (0.04, 0.04, 0.3), mat_frame,
             rotation=(0, math.radians(20), 0))
    add_cube("车架后叉", (-0.6, 0, 0.5), (0.04, 0.04, 0.3), mat_frame,
             rotation=(0, math.radians(-20), 0))
    # 车座
    add_cube("车座", (-0.2, 0, 0.8), (0.15, 0.08, 0.05), mat_seat)
    # 车把
    add_cube("车把", (0.6, 0, 0.85), (0.04, 0.3, 0.04), mat_frame)


# ============================================================
# 物件 8：铁栅栏校门
# ============================================================
def build_iron_gate(mats):
    """铁栅栏校门——两扇铁门"""
    mat_iron = create_material("铁门", (0.20, 0.20, 0.22), roughness=0.7, metallic=0.6)
    mat_post = create_material("门柱", (0.15, 0.15, 0.17), roughness=0.8)

    # 左门柱
    add_cube("左门柱", (-2, 0, 1.0), (0.2, 0.2, 2.0), mat_post)
    # 右门柱
    add_cube("右门柱", (2, 0, 1.0), (0.2, 0.2, 2.0), mat_post)

    # 左门扇（铁栅栏）
    for i in range(5):
        x = -1.8 + i * 0.35
        add_cube(f"左栅栏_{i}", (x, 0, 1.0), (0.04, 0.04, 1.9), mat_iron)
    # 左门框
    add_cube("左门框上", (-1.1, 0, 1.95), (1.5, 0.04, 0.04), mat_iron)
    add_cube("左门框下", (-1.1, 0, 0.05), (1.5, 0.04, 0.04), mat_iron)

    # 右门扇
    for i in range(5):
        x = 0.1 + i * 0.35
        add_cube(f"右栅栏_{i}", (x, 0, 1.0), (0.04, 0.04, 1.9), mat_iron)
    # 右门框
    add_cube("右门框上", (1.1, 0, 1.95), (1.5, 0.04, 0.04), mat_iron)
    add_cube("右门框下", (1.1, 0, 0.05), (1.5, 0.04, 0.04), mat_iron)


# ============================================================
# 物件 9：黑板报
# ============================================================
def build_blackboard(mats):
    """黑板报——黑色板面 + 木框"""
    mat_board = create_material("黑板", (0.08, 0.08, 0.10), roughness=0.9)
    mat_frame = create_material("黑板框", (0.30, 0.20, 0.12), roughness=0.7)
    mat_chalk = create_material("粉笔字", (0.9, 0.9, 0.85), roughness=0.95)

    # 黑板面
    add_cube("黑板面", (0, 0, 1.0), (2.0, 0.05, 1.2), mat_board)
    # 木框
    add_cube("黑板框上", (0, 0, 1.65), (2.1, 0.08, 0.05), mat_frame)
    add_cube("黑板框下", (0, 0, 0.35), (2.1, 0.08, 0.05), mat_frame)
    add_cube("黑板框左", (-1.05, 0, 1.0), (0.05, 0.08, 1.3), mat_frame)
    add_cube("黑板框右", (1.05, 0, 1.0), (0.05, 0.08, 1.3), mat_frame)
    # 粉笔字占位（白色线条）
    add_cube("粉笔字占位", (0, -0.04, 1.1), (1.5, 0.01, 0.3), mat_chalk)


# ============================================================
# 物件 10：自行车棚
# ============================================================
def build_bike_shed(mats):
    """自行车棚——铁皮顶棚 + 立柱"""
    mat_roof = create_material("棚顶铁皮", (0.25, 0.25, 0.28), roughness=0.6, metallic=0.5)
    mat_post = create_material("棚柱", (0.20, 0.15, 0.10), roughness=0.8)

    # 顶棚
    add_cube("棚顶", (0, 0, 2.2), (4.0, 2.0, 0.1), mat_roof,
             rotation=(0, math.radians(5), 0))
    # 四根立柱
    add_cube("柱1", (-1.8, -0.9, 1.1), (0.1, 0.1, 2.2), mat_post)
    add_cube("柱2", (1.8, -0.9, 1.1), (0.1, 0.1, 2.2), mat_post)
    add_cube("柱3", (-1.8, 0.9, 1.1), (0.1, 0.1, 2.2), mat_post)
    add_cube("柱4", (1.8, 0.9, 1.1), (0.1, 0.1, 2.2), mat_post)


# ============================================================
# 批量构建与导出
# ============================================================

# 物件构建函数映射
OBJECT_BUILDERS = {
    "old_camera": build_old_camera,
    "water_well": build_water_well,
    "calendar_2008": build_calendar,
    "radio": build_radio,
    "abacus": build_abacus,
    "old_freezer": build_old_freezer,
    "riverside_bike": build_riverside_bike,
    "iron_gate": build_iron_gate,
    "blackboard": build_blackboard,
    "bike_shed": build_bike_shed,
}


def main():
    """批量构建并导出所有物件"""
    project_root = r"D:\code\game\way-back-home"
    models_dir = os.path.join(project_root, "assets", "models", "objects")
    os.makedirs(models_dir, exist_ok=True)

    mats = {}  # 共享材质字典

    for obj_id, builder in OBJECT_BUILDERS.items():
        clear_scene()
        builder(mats)
        output_path = os.path.join(models_dir, f"{obj_id}.glb")
        export_glb(output_path)
        print(f"  ✓ {obj_id}")

    print(f"\n全部 {len(OBJECT_BUILDERS)} 个物件导出完成到 {models_dir}")


if __name__ == "__main__":
    main()
