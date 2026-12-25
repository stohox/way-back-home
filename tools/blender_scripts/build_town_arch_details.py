"""
《归乡 way-back-home》Blender 5.3 建筑细部、夜市真摊位与街区生活道具精建脚本（Track P2 + P0）

生成 10 套模块化低面高细节资产至 assets/models/props_opt/：
  1) prop_xinjiang_kebab_stall.glb — 真实新疆羊肉串推车摊位（炭槽红火+串架+红棚+串灯+胶轮，告别橙色占位盒！）
  2) prop_bbq_stall_2026.glb       — 2026 无烟不锈钢烧烤车（排烟罩+灯箱+调料架）
  3) arch_utility_pole.glb         — 8.5m 鄂东乡村混凝土电线杆（钢横担+陶瓷绝缘子+接线盒）
  4) arch_courtyard_fence.glb      — 农家竹篱笆段（2.4m 宽，带竖竹桩与交叉捆绳横杆）
  5) arch_clothesline.glb          — 乡间竹竿晾衣架（带悬挂衣衫与毛巾剪影）
  6) arch_shop_table.glb           — 2008 老木头小店柜台桌（0.78m 高，专供桥东木算盘落座，告别悬空！）
  7) veh_parked_scooter.glb        — 精雕乡镇电动车（流畅车头挡风+反光镜+坐垫+前后胎，告别像素方块电驴！）
  8) arch_sign_supermarket.glb     — 2008 复古铁皮招牌「便民超市 烟酒副食 公用电话」（AI 高清贴图）
  9) arch_sign_hardware.glb        — 2008 复古搪瓷招牌「五金水电 农机修理」（AI 高清贴图）
 10) arch_sign_slogan.glb          — 乡村蓝白围墙标语牌「建设美丽乡村」（AI 高清贴图）
 11) arch_couplet_frame.glb        — 农家大门褪色春联套件「迎春接福」（AI 高清贴图）
"""

import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
TEX_DIR = os.path.join(PROJECT_ROOT, "assets", "textures", "hubei_pbr")
OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "props_opt")
PROPS_MAIN_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "props")
os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, color, roughness=0.82, metallic=0.0, emission=None, emission_strength=0.0):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (emission[0], emission[1], emission[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def make_image_mat(name: str, tex_file: str, roughness=0.72, metallic=0.12):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    img = bpy.data.images.load(os.path.join(TEX_DIR, tex_file))
    img.pack()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_box(bm, cx, cy, cz, sx, sy, sz, rot=(0.0, 0.0, 0.0)):
    m = Matrix.Translation((cx, cy, cz)) @ Euler(rot, "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def add_cyl(bm, cx, cy, cz, r1, r2, h, segs=12, rot=(0.0, 0.0, 0.0)):
    m = Matrix.Translation((cx, cy, cz)) @ Euler(rot, "XYZ").to_matrix().to_4x4()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=h, matrix=m)


def finish_bm(name: str, bm: bmesh.types.BMesh, mat, smooth=False):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def export_glb(out_path: str):
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
    )
    print(f"[ARCH] Exported -> {out_path} ({os.path.getsize(out_path)/1024:.1f} KB)")


# ==============================================================================
# 1. 新疆羊肉串推车摊位 (prop_xinjiang_kebab_stall.glb) -> 存入 assets/models/props/ 热替换占位！
# ==============================================================================
def build_xinjiang_kebab_stall():
    clear_scene()
    m_steel = make_mat("Steel", (0.72, 0.74, 0.76), roughness=0.38, metallic=0.78)
    m_dark = make_mat("DarkIron", (0.18, 0.17, 0.17), roughness=0.68, metallic=0.45)
    m_wood = make_mat("WoodPanel", (0.44, 0.26, 0.14), roughness=0.80)
    m_canopy = make_mat("RedCanopy", (0.76, 0.14, 0.11), roughness=0.82)
    m_gold = make_mat("GoldTrim", (0.86, 0.66, 0.20), roughness=0.50, metallic=0.35)
    m_ember = make_mat("EmberGlow", (0.95, 0.26, 0.05), roughness=0.85, emission=(1.0, 0.34, 0.06), emission_strength=3.2)
    m_meat = make_mat("Skewers", (0.58, 0.25, 0.12), roughness=0.62)
    m_bulb = make_mat("WarmBulb", (1.0, 0.90, 0.64), roughness=0.25, emission=(1.0, 0.84, 0.45), emission_strength=3.6)

    # Cart body (X width=2.30, Y depth=0.80, Z up, min_z=0.0)
    bm_w = bmesh.new()
    add_box(bm_w, 0.0, 0.0, 0.56, 2.15, 0.72, 0.68)  # cabinet
    add_box(bm_w, 0.0, 0.0, 0.92, 2.28, 0.82, 0.06)  # counter lip
    finish_bm("StallWoodBody", bm_w, m_wood)

    bm_s = bmesh.new()
    # Charcoal trough on left-center
    add_box(bm_s, -0.22, 0.0, 1.00, 1.38, 0.52, 0.16)
    # Condiment shelf on right
    add_box(bm_s, 0.78, 0.0, 1.00, 0.54, 0.64, 0.04)
    # 4 canopy steel poles
    for sx in (-1.08, 1.08):
        for sy in (-0.36, 0.36):
            add_cyl(bm_s, sx, sy, 1.54, 0.022, 0.022, 1.32, segs=8)
    # Push handlebar on left end
    add_cyl(bm_s, -1.24, 0.0, 0.94, 0.018, 0.018, 0.68, segs=8, rot=(math.pi * 0.5, 0.0, 0.0))
    finish_bm("StallSteel", bm_s, m_steel, smooth=True)

    # 4 cart wheels + legs touching z=0.0
    bm_d = bmesh.new()
    for sx in (-0.88, 0.88):
        for sy in (-0.34, 0.34):
            add_cyl(bm_d, sx, sy, 0.16, 0.16, 0.16, 0.07, segs=14, rot=(math.pi * 0.5, 0.0, 0.0))
    # Spice jars & tongs on right shelf
    for jx, jy in ((0.64, -0.14), (0.82, -0.14), (0.96, -0.14), (0.74, 0.12)):
        add_cyl(bm_d, jx, jy, 1.11, 0.048, 0.045, 0.18, segs=10)
    finish_bm("StallWheelsAndJars", bm_d, m_dark, smooth=True)

    # Glowing charcoal bed
    bm_e = bmesh.new()
    add_box(bm_e, -0.22, 0.0, 1.05, 1.28, 0.42, 0.06)
    finish_bm("StallEmbers", bm_e, m_ember)

    # 12 rows of skewers roasting above charcoal
    bm_m = bmesh.new()
    for i in range(12):
        kx = -0.78 + i * 0.105
        add_cyl(bm_m, kx, 0.0, 1.11, 0.016, 0.016, 0.44, segs=6, rot=(math.pi * 0.5, 0.0, 0.0))
    finish_bm("StallSkewers", bm_m, m_meat)

    # Sloped red fabric canopy + decorative valance flaps
    bm_c = bmesh.new()
    add_box(bm_c, 0.0, 0.0, 2.24, 2.48, 1.18, 0.06, rot=(math.radians(8.0), 0.0, 0.0))
    add_box(bm_c, 0.0, 0.58, 2.09, 2.48, 0.04, 0.24)
    add_box(bm_c, 0.0, -0.58, 2.18, 2.48, 0.04, 0.22)
    finish_bm("StallCanopy", bm_c, m_canopy)

    # Gold ethnic decorative trim strip across canopy front
    bm_g = bmesh.new()
    add_box(bm_g, 0.0, 0.60, 2.02, 2.46, 0.03, 0.06)
    finish_bm("StallGoldTrim", bm_g, m_gold)

    # 3 hanging warm market bulbs under awning
    bm_b = bmesh.new()
    for bx in (-0.75, 0.0, 0.75):
        bmesh.ops.create_icosphere(bm_b, subdivisions=1, radius=0.055, matrix=Matrix.Translation((bx, 0.26, 2.06)))
    finish_bm("StallBulbs", bm_b, m_bulb, smooth=True)

    export_glb(os.path.join(PROPS_MAIN_DIR, "prop_xinjiang_kebab_stall.glb"))


# ==============================================================================
# 2. 2026 无烟不锈钢烧烤车 (prop_bbq_stall_2026.glb) -> 存入 assets/models/props/
# ==============================================================================
def build_bbq_stall_2026():
    clear_scene()
    m_ss = make_mat("Stainless26", (0.78, 0.80, 0.83), roughness=0.30, metallic=0.82)
    m_dark = make_mat("DarkTrim26", (0.16, 0.18, 0.22), roughness=0.58, metallic=0.35)
    m_accent = make_mat("AccentOrange", (0.86, 0.34, 0.12), roughness=0.45)
    m_ember = make_mat("Glow26", (0.95, 0.36, 0.08), roughness=0.8, emission=(1.0, 0.42, 0.12), emission_strength=2.2)
    m_led = make_mat("LedStrip", (1.0, 0.94, 0.82), roughness=0.25, emission=(1.0, 0.92, 0.75), emission_strength=3.4)

    bm_ss = bmesh.new()
    add_box(bm_ss, 0.0, 0.0, 0.54, 2.25, 0.78, 0.74)
    add_box(bm_ss, 0.0, 0.0, 0.94, 2.34, 0.86, 0.06)
    # Smokeless exhaust hood & chimney duct
    add_box(bm_ss, -0.15, -0.04, 1.84, 1.65, 0.68, 0.34)
    add_cyl(bm_ss, -0.15, -0.12, 2.24, 0.12, 0.12, 0.50, segs=12)
    for sx in (-1.08, 1.08):
        for sy in (-0.36, 0.36):
            add_cyl(bm_ss, sx, sy, 1.48, 0.024, 0.024, 1.12, segs=8)
    finish_bm("BBQ26Stainless", bm_ss, m_ss, smooth=True)

    bm_dk = bmesh.new()
    for sx in (-0.92, 0.92):
        for sy in (-0.34, 0.34):
            add_cyl(bm_dk, sx, sy, 0.10, 0.10, 0.10, 0.06, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
    add_box(bm_dk, 0.0, 0.0, 2.12, 2.40, 1.04, 0.12)
    finish_bm("BBQ26Frame", bm_dk, m_dark, smooth=True)

    bm_ac = bmesh.new()
    add_box(bm_ac, 0.0, 0.40, 0.54, 2.10, 0.04, 0.54)
    add_box(bm_ac, 0.0, 0.53, 2.12, 2.32, 0.05, 0.28)
    finish_bm("BBQ26Accent", bm_ac, m_accent)

    bm_em = bmesh.new()
    add_box(bm_em, -0.15, 0.0, 0.99, 1.42, 0.44, 0.05)
    finish_bm("BBQ26Grill", bm_em, m_ember)

    bm_led = bmesh.new()
    add_box(bm_led, 0.0, 0.38, 1.98, 2.16, 0.05, 0.05)
    finish_bm("BBQ26Led", bm_led, m_led)

    export_glb(os.path.join(PROPS_MAIN_DIR, "prop_bbq_stall_2026.glb"))


# ==============================================================================
# 3. 8.5m 鄂东混凝土电线杆 (arch_utility_pole.glb)
# ==============================================================================
def build_utility_pole():
    clear_scene()
    m_conc = make_mat("PoleConcrete", (0.64, 0.63, 0.60), roughness=0.90)
    m_rust = make_mat("CrossarmSteel", (0.36, 0.28, 0.24), roughness=0.72, metallic=0.65)
    m_ins = make_mat("CeramicInsulator", (0.86, 0.82, 0.76), roughness=0.25)

    bm_c = bmesh.new()
    add_cyl(bm_c, 0.0, 0.0, 4.25, 0.155, 0.095, 8.50, segs=10)
    finish_bm("PoleShaft", bm_c, m_conc, smooth=True)

    bm_r = bmesh.new()
    # Two crossarms at z=7.95 and z=7.25 + diagonal braces + climbing rungs + junction box
    for az in (7.95, 7.25):
        add_box(bm_r, 0.0, 0.0, az, 1.75, 0.08, 0.08)
        add_box(bm_r, -0.32, 0.0, az - 0.24, 0.56, 0.04, 0.04, rot=(0.0, math.radians(-38.0), 0.0))
        add_box(bm_r, 0.32, 0.0, az - 0.24, 0.56, 0.04, 0.04, rot=(0.0, math.radians(38.0), 0.0))
    # Meter/distribution box on lower pole
    add_box(bm_r, 0.18, 0.0, 2.10, 0.16, 0.32, 0.44)
    finish_bm("PoleHardware", bm_r, m_rust)

    bm_i = bmesh.new()
    for az in (8.06, 7.36):
        for ix in (-0.75, -0.30, 0.30, 0.75):
            add_cyl(bm_i, ix, 0.0, az, 0.045, 0.036, 0.14, segs=8)
    finish_bm("PoleInsulators", bm_i, m_ins, smooth=True)

    export_glb(os.path.join(OUT_DIR, "arch_utility_pole.glb"))


# ==============================================================================
# 4. 农家竹篱笆 (arch_courtyard_fence.glb)
# ==============================================================================
def build_courtyard_fence():
    clear_scene()
    m_bam = make_mat("DryBamboo", (0.56, 0.48, 0.30), roughness=0.86)
    m_dark = make_mat("BambooKnot", (0.34, 0.28, 0.18), roughness=0.90)

    bm = bmesh.new()
    # 13 vertical weathered bamboo stakes spanning X ∈ [-1.2, 1.2], height ~1.05m
    for i in range(13):
        x = -1.2 + i * 0.20
        h = 1.02 + (0.06 if i % 3 == 0 else -0.04 if i % 2 == 0 else 0.0)
        add_cyl(bm, x, 0.0, h * 0.5, 0.026, 0.022, h, segs=6)
    # Two horizontal crossrails
    add_cyl(bm, 0.0, 0.03, 0.28, 0.022, 0.022, 2.50, segs=6, rot=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm, 0.0, 0.03, 0.78, 0.022, 0.022, 2.50, segs=6, rot=(0.0, math.pi * 0.5, 0.0))
    finish_bm("BambooFence", bm, m_bam, smooth=True)

    bm_p = bmesh.new()
    for sx in (-1.22, 1.22):
        add_cyl(bm_p, sx, -0.02, 0.58, 0.045, 0.042, 1.16, segs=7)
    finish_bm("FencePosts", bm_p, m_dark, smooth=True)

    export_glb(os.path.join(OUT_DIR, "arch_courtyard_fence.glb"))


# ==============================================================================
# 5. 乡间晾衣架 (arch_clothesline.glb)
# ==============================================================================
def build_clothesline():
    clear_scene()
    m_bam = make_mat("BambooPole", (0.58, 0.50, 0.32), roughness=0.82)
    m_c1 = make_mat("ShirtBlue", (0.34, 0.50, 0.68), roughness=0.92)
    m_c2 = make_mat("ShirtCream", (0.86, 0.83, 0.75), roughness=0.92)
    m_c3 = make_mat("TowelRed", (0.74, 0.28, 0.26), roughness=0.94)

    bm_p = bmesh.new()
    # Two A-frame end supports + horizontal bamboo bar at z=1.92m
    for sx in (-1.45, 1.45):
        add_cyl(bm_p, sx, -0.22, 1.0, 0.026, 0.022, 2.04, segs=6, rot=(math.radians(-12), 0.0, 0.0))
        add_cyl(bm_p, sx, 0.22, 1.0, 0.026, 0.022, 2.04, segs=6, rot=(math.radians(12), 0.0, 0.0))
    add_cyl(bm_p, 0.0, 0.0, 1.90, 0.022, 0.022, 3.20, segs=6, rot=(0.0, math.pi * 0.5, 0.0))
    finish_bm("ClotheslineFrame", bm_p, m_bam, smooth=True)

    for cname, mat, cx, w, h in (
        ("Cloth1", m_c1, -0.78, 0.56, 0.72),
        ("Cloth2", m_c2, 0.02, 0.62, 0.78),
        ("Cloth3", m_c3, 0.76, 0.42, 0.58),
    ):
        bm_c = bmesh.new()
        add_box(bm_c, cx, 0.0, 1.90 - h * 0.5 - 0.02, w, 0.05, h, rot=(math.radians(3.0), 0.0, 0.0))
        finish_bm(cname, bm_c, mat)

    export_glb(os.path.join(OUT_DIR, "arch_clothesline.glb"))


# ==============================================================================
# 6. 老木头商铺小桌/柜台 (arch_shop_table.glb, 0.78m 高，稳托桥东木算盘)
# ==============================================================================
def build_shop_table():
    clear_scene()
    m_wood = make_mat("WeatheredWood", (0.40, 0.26, 0.15), roughness=0.84)
    m_dark = make_mat("TableTrim", (0.28, 0.18, 0.10), roughness=0.88)

    bm = bmesh.new()
    # Tabletop top face at exactly z = 0.78m
    add_box(bm, 0.0, 0.0, 0.755, 1.16, 0.68, 0.05)
    # Apron & drawer front
    add_box(bm, 0.0, 0.0, 0.64, 1.04, 0.58, 0.18)
    # 4 legs touching z = 0.0
    for sx in (-0.49, 0.49):
        for sy in (-0.26, 0.26):
            add_box(bm, sx, sy, 0.365, 0.065, 0.065, 0.73)
    # Lower stretcher rails
    add_box(bm, 0.0, -0.26, 0.18, 0.96, 0.04, 0.045)
    add_box(bm, 0.0, 0.26, 0.18, 0.96, 0.04, 0.045)
    finish_bm("ShopTableWood", bm, m_wood)

    bm_t = bmesh.new()
    add_box(bm_t, 0.0, 0.30, 0.64, 0.14, 0.03, 0.03)  # drawer pull
    finish_bm("ShopTableHandle", bm_t, m_dark)

    export_glb(os.path.join(OUT_DIR, "arch_shop_table.glb"))


# ==============================================================================
# 7. 精雕乡镇电动车 (veh_parked_scooter.glb) — 替换方块电驴！
# ==============================================================================
def build_parked_scooter():
    clear_scene()
    m_body = make_mat("ScooterPaint", (0.24, 0.42, 0.62), roughness=0.34, metallic=0.28)
    m_dark = make_mat("ScooterRubber", (0.14, 0.15, 0.17), roughness=0.78)
    m_seat = make_mat("ScooterSeat", (0.16, 0.14, 0.13), roughness=0.62)
    m_chrome = make_mat("ScooterChrome", (0.78, 0.80, 0.82), roughness=0.22, metallic=0.88)
    m_lamp = make_mat("ScooterLamp", (0.96, 0.94, 0.85), roughness=0.18, emission=(1.0, 0.95, 0.80), emission_strength=0.35)

    # Scooter faces +Y in Blender (-> -Z in Godot), length ~1.62m, min_z=0.0
    bm_d = bmesh.new()
    # Front & rear wheels (radius 0.23m, resting cleanly on z=0.0)
    add_cyl(bm_d, 0.0, 0.56, 0.23, 0.23, 0.23, 0.11, segs=16, rot=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_d, 0.0, -0.52, 0.23, 0.23, 0.23, 0.11, segs=16, rot=(0.0, math.pi * 0.5, 0.0))
    # Footboard floor & kickstand
    add_box(bm_d, 0.0, 0.04, 0.27, 0.42, 0.52, 0.07)
    add_cyl(bm_d, -0.18, -0.05, 0.14, 0.014, 0.014, 0.30, segs=6, rot=(0.0, math.radians(-24.0), 0.0))
    # Handlebar grips
    add_cyl(bm_d, -0.32, 0.42, 0.98, 0.022, 0.022, 0.14, segs=8, rot=(0.0, math.pi * 0.5, 0.0))
    add_cyl(bm_d, 0.32, 0.42, 0.98, 0.022, 0.022, 0.14, segs=8, rot=(0.0, math.pi * 0.5, 0.0))
    finish_bm("ScooterTiresAndFloor", bm_d, m_dark, smooth=True)

    bm_b = bmesh.new()
    # Curved front leg shield + nose fairing + rear cowling + front mudguard
    add_box(bm_b, 0.0, 0.46, 0.62, 0.42, 0.20, 0.64, rot=(math.radians(-16.0), 0.0, 0.0))
    add_box(bm_b, 0.0, 0.55, 0.39, 0.20, 0.30, 0.08, rot=(math.radians(18.0), 0.0, 0.0))
    add_box(bm_b, 0.0, -0.34, 0.52, 0.44, 0.72, 0.36)
    add_box(bm_b, 0.0, 0.42, 0.96, 0.30, 0.18, 0.14)  # handlebar cowl
    bmesh.ops.bevel(bm_b, geom=list(bm_b.edges), offset=0.035, segments=2, affect="EDGES")
    finish_bm("ScooterBodyPaint", bm_b, m_body, smooth=True)

    bm_s = bmesh.new()
    add_box(bm_s, 0.0, -0.32, 0.74, 0.34, 0.66, 0.14)
    bmesh.ops.bevel(bm_s, geom=list(bm_s.edges), offset=0.03, segments=2, affect="EDGES")
    finish_bm("ScooterSeatMesh", bm_s, m_seat, smooth=True)

    bm_ch = bmesh.new()
    # Fork tubes + rearview mirror stalks + rear grab rail
    for sx in (-0.09, 0.09):
        add_cyl(bm_ch, sx, 0.51, 0.42, 0.018, 0.018, 0.44, segs=8, rot=(math.radians(-16.0), 0.0, 0.0))
    for sx in (-0.22, 0.22):
        add_cyl(bm_ch, sx, 0.43, 1.08, 0.008, 0.008, 0.20, segs=6, rot=(0.0, math.radians(-15.0 if sx < 0 else 15.0), 0.0))
        add_box(bm_ch, sx * 1.15, 0.43, 1.18, 0.11, 0.025, 0.07)
    add_box(bm_ch, 0.0, -0.72, 0.72, 0.36, 0.04, 0.04)
    finish_bm("ScooterChrome", bm_ch, m_chrome, smooth=True)

    bm_l = bmesh.new()
    add_cyl(bm_l, 0.0, 0.53, 0.96, 0.075, 0.075, 0.04, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
    finish_bm("ScooterHeadlight", bm_l, m_lamp, smooth=True)

    export_glb(os.path.join(OUT_DIR, "veh_parked_scooter.glb"))


# ==============================================================================
# 8-11. AI 2008 乡土牌匾/标语/春联实体板 (arch_sign_*.glb)
# ==============================================================================
def build_sign_board(out_name: str, tex_file: str, width: float, height: float, depth: float = 0.05, frame_col=(0.24, 0.22, 0.20)):
    clear_scene()
    m_frame = make_mat("BoardFrame", frame_col, roughness=0.75, metallic=0.35)
    m_face = make_image_mat("BoardFace", tex_file, roughness=0.72, metallic=0.08)

    bm_f = bmesh.new()
    add_box(bm_f, 0.0, 0.0, height * 0.5, width + 0.06, depth, height + 0.06)
    finish_bm("SignBacking", bm_f, m_frame)

    bm_p = bmesh.new()
    uv_l = bm_p.loops.layers.uv.new("UVMap")
    hw = width * 0.5
    fy = depth * 0.5 + 0.008
    v0 = bm_p.verts.new(Vector((-hw, fy, 0.0)))
    v1 = bm_p.verts.new(Vector((hw, fy, 0.0)))
    v2 = bm_p.verts.new(Vector((hw, fy, height)))
    v3 = bm_p.verts.new(Vector((-hw, fy, height)))
    f = bm_p.faces.new((v0, v1, v2, v3))
    for loop, uv in zip(f.loops, ((1.0, 0.0), (0.0, 0.0), (0.0, 1.0), (1.0, 1.0))):
        loop[uv_layer := uv_l].uv = uv
    bmesh.ops.recalc_face_normals(bm_p, faces=bm_p.faces)
    finish_bm("SignArtwork", bm_p, m_face)

    export_glb(os.path.join(OUT_DIR, out_name))


def main():
    build_xinjiang_kebab_stall()
    build_bbq_stall_2026()
    build_utility_pole()
    build_courtyard_fence()
    build_clothesline()
    build_shop_table()
    build_parked_scooter()
    build_sign_board("arch_sign_supermarket.glb", "tex_sign_supermarket.png", 2.2, 1.65)
    build_sign_board("arch_sign_hardware.glb", "tex_sign_hardware.png", 2.0, 1.55)
    build_sign_board("arch_sign_slogan.glb", "tex_sign_slogan.png", 2.6, 1.45, depth=0.04, frame_col=(0.76, 0.76, 0.74))
    build_sign_board("arch_couplet_board.glb", "tex_sign_couplets.png", 1.55, 1.55, depth=0.025, frame_col=(0.30, 0.22, 0.16))
    print("ALL_ARCH_DETAILS_BUILT")


if __name__ == "__main__":
    main()
