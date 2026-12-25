"""
无头 Blender 5.3 锻造《归乡》4 件高精 PBR 贴图武器 .glb（带程序化 Albedo + Roughness 贴图打包内嵌）：
  1. boss_butcher_cleaver.glb   — 巨型弧刃镇屠血刃（经典中式屠刀上角挂孔、锻铁锤纹与血锈贴图、护手铆钉、缠布柄与尾环）
  2. player_fire_axe.glb        — 精钢弧刃消防斧（胡桃木纹 S 曲柄、钢护颈圈、掉漆红漆斧颊、抛光弧刃与破窗弯镐）
  3. player_pistol_9mm.glb      — 9mm 旧式手枪（滑套后防滑锯齿槽、抛壳窗内腔、真实黑孔枪口、外露击锤、弯扳机与菱格木握把）
  4. player_double_shotgun.glb  — 老式双管猎枪（双真实枪口内孔、顶部瞄准肋条与黄铜珠星、中折扳手、双外露击锤、雕花铜机匣与胡桃木托）
"""
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix

OUT_DIR = r"D:\devkit\Godot\way-back-home\assets\models\weapons"
os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def hash2(x, y):
    n = math.sin(x * 127.1 + y * 311.7) * 43758.5453123
    return n - math.floor(n)


def vnoise(x, y):
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    a = hash2(ix, iy)
    b = hash2(ix + 1, iy)
    c = hash2(ix, iy + 1)
    d = hash2(ix + 1, iy + 1)
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy


def fbm(x, y, octaves=4):
    val = 0.0
    amp = 0.5
    freq = 1.0
    for _ in range(octaves):
        val += amp * vnoise(x * freq, y * freq)
        freq *= 2.07
        amp *= 0.5
    return val


def build_pbr_image(name, size, pixel_fn, is_data=False):
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=False)
    if is_data:
        img.colorspace_settings.name = 'Non-Color'
    pixels = [0.0] * (size * size * 4)
    inv = 1.0 / float(size)
    idx = 0
    for y in range(size):
        v = y * inv
        for x in range(size):
            u = x * inv
            r, g, b = pixel_fn(u, v)
            pixels[idx] = max(0.0, min(1.0, r))
            pixels[idx + 1] = max(0.0, min(1.0, g))
            pixels[idx + 2] = max(0.0, min(1.0, b))
            pixels[idx + 3] = 1.0
            idx += 4
    img.pixels.foreach_set(pixels)
    img.pack()
    return img


def make_textured_pbr_mat(name, albedo_img, rough_img=None, metallic=0.0, base_rough=0.5, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = base_rough

    tex_a = nt.nodes.new("ShaderNodeTexImage")
    tex_a.image = albedo_img
    nt.links.new(tex_a.outputs["Color"], bsdf.inputs["Base Color"])

    if rough_img is not None:
        tex_r = nt.nodes.new("ShaderNodeTexImage")
        tex_r.image = rough_img
        nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])

    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def make_solid_mat(name, color, metallic=0.0, roughness=0.5, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def apply_box_uv(bm, scale=2.2):
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if ax >= ay and ax >= az:
                loop[uv_layer].uv = (co.y * scale + 0.5, co.z * scale + 0.5)
            elif ay >= ax and ay >= az:
                loop[uv_layer].uv = (co.x * scale + 0.5, co.z * scale + 0.5)
            else:
                loop[uv_layer].uv = (co.x * scale + 0.5, co.y * scale + 0.5)


def create_obj_from_bm(name, bm, mat, smooth=True, uv_scale=2.2):
    bm.normal_update()
    apply_box_uv(bm, uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        for p in mesh.polygons:
            p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def add_beveled_profile_extrude(name, pts_yz, half_thickness_fn, mat, uv_scale=2.0):
    bm = bmesh.new()
    n = len(pts_yz)
    fv, bv = [], []
    for (yb, zb) in pts_yz:
        hx = half_thickness_fn(yb, zb)
        fv.append(bm.verts.new((hx, yb, zb)))
        bv.append(bm.verts.new((-hx, yb, zb)))
    bm.verts.ensure_lookup_table()
    bm.faces.new(fv)
    bm.faces.new(list(reversed(bv)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([fv[i], bv[i], bv[j], fv[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return create_obj_from_bm(name, bm, mat, smooth=False, uv_scale=uv_scale)


def add_lathe_handle(name, rings, mat, segments=18, uv_scale=2.6):
    bm = bmesh.new()
    ring_verts = []
    for (zb, rx, ry, yoff) in rings:
        row = []
        for s in range(segments):
            ang = 2.0 * math.pi * s / segments
            row.append(bm.verts.new((math.cos(ang) * rx, yoff + math.sin(ang) * ry, zb)))
        ring_verts.append(row)
    for r in range(len(ring_verts) - 1):
        for s in range(segments):
            sn = (s + 1) % segments
            bm.faces.new([ring_verts[r][s], ring_verts[r][sn], ring_verts[r + 1][sn], ring_verts[r + 1][s]])
    bm.faces.new(list(reversed(ring_verts[0])))
    bm.faces.new(ring_verts[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return create_obj_from_bm(name, bm, mat, smooth=True, uv_scale=uv_scale)


def add_cylinder_y(name, radius, length, center, mat, segments=18, r_front=None):
    bm = bmesh.new()
    r2 = radius if r_front is None else r_front
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=segments,
        radius1=radius, radius2=r2, depth=length,
        matrix=Matrix.Translation(center) @ Matrix.Rotation(math.radians(90.0), 4, 'X'),
    )
    return create_obj_from_bm(name, bm, mat, smooth=True, uv_scale=3.0)


def add_hollow_barrel_y(name, outer_r, inner_r, length, center, mat_outer, mat_bore, segments=18):
    # 外管
    add_cylinder_y(name, outer_r, length, center, mat_outer, segments=segments)
    # 枪口深黑膛孔（略突出 1mm，杜绝实心圆柱塑料感！）
    bore_c = (center[0], center[1] + length * 0.5 - 0.004, center[2])
    add_cylinder_y(name + "_Bore", inner_r, 0.012, bore_c, mat_bore, segments=14)


def add_box(name, size, center, mat, rot_deg=(0, 0, 0), bevel_width=0.003, uv_scale=3.0):
    bm = bmesh.new()
    mat_t = (
        Matrix.Translation(center)
        @ Matrix.Rotation(math.radians(rot_deg[2]), 4, 'Z')
        @ Matrix.Rotation(math.radians(rot_deg[1]), 4, 'Y')
        @ Matrix.Rotation(math.radians(rot_deg[0]), 4, 'X')
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat_t)
    if bevel_width > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel_width, segments=2, affect='EDGES', clamp_overlap=True)
    return create_obj_from_bm(name, bm, mat, smooth=True, uv_scale=uv_scale)


def add_rivet(name, radius, pos, mat):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=radius, matrix=Matrix.Translation(pos))
    return create_obj_from_bm(name, bm, mat, smooth=True)


def make_wood_mats(prefix="Wood", dark=False):
    def wood_col(u, v):
        grain = math.sin((u * 18.0 + fbm(u * 4.0, v * 12.0, 3) * 3.8) * math.pi)
        grain = 0.5 + 0.5 * grain
        fine = fbm(u * 26.0, v * 6.0, 3)
        t = grain * 0.65 + fine * 0.35
        if dark:
            return (0.14 + 0.16 * t, 0.07 + 0.09 * t, 0.035 + 0.04 * t)
        return (0.24 + 0.24 * t, 0.13 + 0.14 * t, 0.06 + 0.07 * t)
    def wood_rough(u, v):
        r = 0.56 + 0.26 * fbm(u * 14.0, v * 8.0, 3)
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 192, wood_col)
    ir = build_pbr_image(prefix + "_Rgh", 128, wood_rough, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.0)


def make_wrap_mat(prefix="Wrap"):
    def wrap_col(u, v):
        stripe = abs(math.sin((u * 5.0 + v * 16.0) * math.pi))
        wear = fbm(u * 12.0, v * 12.0, 3)
        base = 0.09 + 0.11 * stripe + 0.05 * wear
        return (base * 1.15, base * 0.92, base * 0.78)
    def wrap_rgh(u, v):
        r = 0.80 + 0.16 * fbm(u * 10.0, v * 10.0, 2)
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 128, wrap_col)
    ir = build_pbr_image(prefix + "_Rgh", 96, wrap_rgh, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.0)


def make_forged_blood_blade_mat(prefix="CleaverSteel"):
    def col_fn(u, v):
        hammer = fbm(u * 18.0, v * 18.0, 4)
        scratch = fbm(u * 48.0, v * 5.0, 3)
        rust = max(0.0, fbm(u * 7.5 + 3.1, v * 7.5 + 1.4, 4) - 0.54) * 2.2
        blood = max(0.0, fbm(u * 5.5 + 8.2, v * 9.0 + 4.7, 3) - 0.56) * 2.6
        metal = 0.16 + 0.18 * hammer + 0.10 * scratch
        r = metal * (1.0 - rust) + 0.28 * rust
        g = metal * (1.0 - rust) + 0.12 * rust
        b = metal * (1.0 - rust) + 0.07 * rust
        r = r * (1.0 - min(0.85, blood)) + 0.34 * min(0.85, blood)
        g = g * (1.0 - min(0.85, blood)) + 0.03 * min(0.85, blood)
        b = b * (1.0 - min(0.85, blood)) + 0.025 * min(0.85, blood)
        return (r, g, b)
    def rgh_fn(u, v):
        n = fbm(u * 14.0, v * 14.0, 3)
        r = 0.28 + 0.42 * n
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 256, col_fn)
    ir = build_pbr_image(prefix + "_Rgh", 128, rgh_fn, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.84)


def make_chipped_enamel_mat(prefix="FireEnamel"):
    def col_fn(u, v):
        n = fbm(u * 12.0, v * 12.0, 4)
        scratch = fbm(u * 36.0, v * 8.0, 3)
        chip = 1.0 if (n > 0.69 or scratch > 0.76) else 0.0
        if chip > 0.5:
            return (0.48, 0.49, 0.52) # 露底金属刮痕
        return (0.50 + 0.14 * n, 0.08 + 0.04 * n, 0.06 + 0.03 * n)
    def rgh_fn(u, v):
        n = fbm(u * 12.0, v * 12.0, 3)
        r = 0.28 + 0.30 * n
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 192, col_fn)
    ir = build_pbr_image(prefix + "_Rgh", 128, rgh_fn, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.42)


def make_gunmetal_mat(prefix="Gunmetal"):
    def col_fn(u, v):
        brush = fbm(u * 40.0, v * 6.0, 3)
        wear = fbm(u * 9.0, v * 9.0, 3)
        v_lum = 0.11 + 0.09 * brush + 0.06 * wear
        return (v_lum * 0.96, v_lum * 1.00, v_lum * 1.12)
    def rgh_fn(u, v):
        r = 0.26 + 0.26 * fbm(u * 16.0, v * 10.0, 3)
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 192, col_fn)
    ir = build_pbr_image(prefix + "_Rgh", 128, rgh_fn, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.88)


def make_checkered_grip_mat(prefix="CheckeredWood"):
    def col_fn(u, v):
        chk = abs(math.sin((u + v) * 28.0 * math.pi) * math.sin((u - v) * 28.0 * math.pi))
        grain = fbm(u * 8.0, v * 18.0, 3)
        t = 0.55 * chk + 0.45 * grain
        return (0.18 + 0.22 * t, 0.09 + 0.12 * t, 0.045 + 0.055 * t)
    def rgh_fn(u, v):
        r = 0.58 + 0.24 * fbm(u * 14.0, v * 14.0, 2)
        return (r, r, r)
    ia = build_pbr_image(prefix + "_Alb", 192, col_fn)
    ir = build_pbr_image(prefix + "_Rgh", 128, rgh_fn, is_data=True)
    return make_textured_pbr_mat(prefix + "_Mat", ia, ir, metallic=0.0)


def export_glb(filename):
    path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format='GLB',
        use_selection=False,
        export_yup=True,
        export_apply=True,
        export_materials='EXPORT',
        export_image_format='AUTO',
    )
    print(f"[EXPORTED] {path}")


# =====================================================================
# 1. Boss 镇屠血刃 (boss_butcher_cleaver.glb)
# =====================================================================
def build_boss_butcher_cleaver():
    clear_scene()
    mat_wrap = make_wrap_mat("CleaverWrap")
    mat_wood = make_wood_mats("CleaverWood", dark=True)
    mat_iron = make_gunmetal_mat("CleaverIron")
    mat_blade = make_forged_blood_blade_mat("CleaverForged")
    mat_brass = make_solid_mat("CleaverBrass", (0.64, 0.48, 0.22), metallic=0.88, roughness=0.32)
    mat_edge = make_solid_mat("CleaverEdge", (0.76, 0.30, 0.20), metallic=0.92, roughness=0.20, emission=(0.75, 0.14, 0.06), emission_strength=0.35)

    # 椭圆木柄 + 缠布握区 + 尾铁箍
    add_lathe_handle("Cleaver_WoodCore", [
        (-0.165, 0.020, 0.025, 0.0),
        (-0.120, 0.017, 0.022, 0.0),
        (0.000,  0.018, 0.024, 0.0),
        (0.115,  0.019, 0.025, 0.0),
        (0.155,  0.024, 0.032, 0.004),
    ], mat_wood)
    add_lathe_handle("Cleaver_Wrap", [
        (-0.10, 0.0195, 0.0245, 0.0),
        (-0.04, 0.0205, 0.0255, 0.0),
        (0.03,  0.0200, 0.0250, 0.0),
        (0.10,  0.0205, 0.0255, 0.0),
    ], mat_wrap)
    # 缠绳凸环
    for rz in [-0.08, -0.04, 0.00, 0.04, 0.08]:
        bpy.ops.mesh.primitive_torus_add(
            major_radius=0.022, minor_radius=0.0042, major_segments=16, minor_segments=8,
            location=(0.0, 0.0, rz)
        )
        o = bpy.context.active_object
        o.scale = (0.92, 1.15, 1.0)
        o.data.materials.append(mat_wrap)

    # 尾环
    bpy.ops.mesh.primitive_torus_add(
        major_radius=0.038, minor_radius=0.0085, major_segments=22, minor_segments=10,
        location=(0.0, 0.0, -0.195), rotation=(0.0, math.radians(90.0), 0.0)
    )
    bpy.context.active_object.data.materials.append(mat_iron)

    # 重铁护手 + 3 枚黄铜铆钉
    add_box("Cleaver_Guard", (0.062, 0.135, 0.026), (0.0, 0.025, 0.165), mat_iron, bevel_width=0.005)
    for rz in [0.22, 0.28, 0.34]:
        for sx in [-0.012, 0.012]:
            add_rivet(f"Rivet_{rz}_{sx}", 0.0065, (sx, 0.008, rz), mat_brass)

    # 弧形屠骨刀本体（带经典上角悬挂孔镂空感：刀身主面 + 上角圆孔铁环边框！）
    blade_pts = [
        (-0.022, 0.178),
        (-0.028, 0.380),
        (-0.020, 0.620),
        (0.006,  0.840),
        (0.140,  0.875),
        (0.184,  0.720),
        (0.172,  0.510),
        (0.144,  0.320),
        (0.112,  0.186),
    ]
    def blade_thick(yb, zb):
        t = max(0.0, min(1.0, (yb + 0.028) / 0.21))
        return 0.0115 * (1.0 - t) + 0.0018 * t

    blade_obj = add_beveled_profile_extrude("Cleaver_BladeBody", blade_pts, blade_thick, mat_blade, uv_scale=1.9)

    # 用布尔切出中式杀猪刀标志性的上角圆挂孔！
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=20, radius=0.026, depth=0.08,
        location=(0.0, 0.092, 0.785), rotation=(0.0, math.radians(90.0), 0.0)
    )
    cutter = bpy.context.active_object
    mod = blade_obj.modifiers.new(name="HoleCut", type='BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.object = cutter
    bpy.context.view_layer.objects.active = blade_obj
    bpy.ops.object.modifier_apply(modifier="HoleCut")
    bpy.data.objects.remove(cutter, do_unlink=True)

    # 挂孔周边倒角铁圈装饰
    bpy.ops.mesh.primitive_torus_add(
        major_radius=0.028, minor_radius=0.0045, major_segments=18, minor_segments=8,
        location=(0.0, 0.092, 0.785), rotation=(0.0, math.radians(90.0), 0.0)
    )
    bpy.context.active_object.data.materials.append(mat_iron)

    # 血钢开刃条
    edge_pts = [
        (0.112, 0.186),
        (0.144, 0.320),
        (0.172, 0.510),
        (0.184, 0.720),
        (0.140, 0.875),
        (0.162, 0.858),
        (0.204, 0.712),
        (0.192, 0.502),
        (0.162, 0.312),
        (0.128, 0.190),
    ]
    add_beveled_profile_extrude("Cleaver_GlowingEdge", edge_pts, lambda yb, zb: 0.0032 if yb < 0.18 else 0.0011, mat_edge)
    add_box("Cleaver_SpineRib", (0.026, 0.032, 0.64), (0.0, -0.018, 0.50), mat_iron, rot_deg=(-1.8, 0, 0), bevel_width=0.004)

    export_glb("boss_butcher_cleaver.glb")


# =====================================================================
# 2. 主角精钢弧刃消防斧 (player_fire_axe.glb)
# =====================================================================
def build_player_fire_axe():
    clear_scene()
    mat_wood = make_wood_mats("AxeHickory", dark=False)
    mat_tape = make_wrap_mat("AxeTape")
    mat_red = make_chipped_enamel_mat("AxeEnamel")
    mat_steel = make_gunmetal_mat("AxeCollar")
    mat_edge = make_solid_mat("AxePolishedEdge", (0.82, 0.85, 0.88), metallic=0.94, roughness=0.16)

    # S 形曲木柄（带木纹贴图）
    add_lathe_handle("Axe_Handle", [
        (-0.12, 0.020, 0.028, -0.015),
        (-0.06, 0.016, 0.022, -0.005),
        (0.06,  0.016, 0.021,  0.002),
        (0.24,  0.015, 0.020,  0.009),
        (0.46,  0.016, 0.022,  0.002),
        (0.62,  0.019, 0.028, -0.004),
        (0.735, 0.020, 0.030, -0.004),
    ], mat_wood)
    # 握把防滑缠带
    add_lathe_handle("Axe_GripTape", [
        (-0.075, 0.0185, 0.024, -0.008),
        (0.000,  0.0182, 0.0235, 0.000),
        (0.120,  0.0176, 0.0228, 0.004),
    ], mat_tape)
    # 斧颈钢制防撞护套
    add_lathe_handle("Axe_SteelCollar", [
        (0.515, 0.0185, 0.025, 0.000),
        (0.575, 0.0200, 0.027, -0.002),
        (0.612, 0.0210, 0.029, -0.003),
    ], mat_steel)

    # 掉漆红漆消防斧主头
    head_pts = [
        (-0.032, 0.620),
        (-0.032, 0.712),
        (0.048,  0.722),
        (0.122,  0.768),
        (0.132,  0.668),
        (0.116,  0.568),
        (0.048,  0.610),
    ]
    def head_thick(yb, zb):
        t = max(0.0, min(1.0, (yb + 0.032) / 0.165))
        return 0.023 * (1.0 - t) + 0.0042 * t

    add_beveled_profile_extrude("Axe_HeadRed", head_pts, head_thick, mat_red, uv_scale=3.2)

    # 抛光新月弧刃
    edge_pts = [
        (0.116, 0.568),
        (0.132, 0.668),
        (0.122, 0.768),
        (0.152, 0.782),
        (0.172, 0.668),
        (0.148, 0.556),
    ]
    add_beveled_profile_extrude("Axe_SteelEdge", edge_pts, lambda yb, zb: 0.0055 if yb < 0.14 else 0.0011, mat_edge)

    # 后背破窗弧形尖镐
    pick_pts = [
        (-0.030, 0.704),
        (-0.122, 0.684),
        (-0.154, 0.650),
        (-0.095, 0.648),
        (-0.030, 0.638),
    ]
    add_beveled_profile_extrude("Axe_BackPick", pick_pts, lambda yb, zb: 0.012 if yb > -0.05 else 0.0028, mat_steel)

    export_glb("player_fire_axe.glb")


# =====================================================================
# 3. 9mm 旧式手枪 (player_pistol_9mm.glb)
# =====================================================================
def build_player_pistol():
    clear_scene()
    mat_slide = make_gunmetal_mat("PistolSlide")
    mat_frame = make_solid_mat("PistolFrame", (0.09, 0.10, 0.12), metallic=0.72, roughness=0.42)
    mat_bore = make_solid_mat("PistolBore", (0.015, 0.015, 0.018), metallic=0.1, roughness=0.95)
    mat_chrome = make_solid_mat("PistolChamber", (0.68, 0.70, 0.74), metallic=0.94, roughness=0.22)
    mat_grip = make_checkered_grip_mat("PistolWoodGrip")
    mat_brass = make_solid_mat("PistolScrew", (0.72, 0.56, 0.24), metallic=0.88, roughness=0.28)
    mat_sight = make_solid_mat("PistolSight", (0.95, 0.90, 0.45), metallic=0.2, roughness=0.3, emission=(0.95, 0.88, 0.35), emission_strength=1.8)

    # 倒角主滑套 + 真实抛壳窗镀铬枪膛
    add_box("Pistol_Slide", (0.032, 0.240, 0.039), (0.0, 0.095, 0.044), mat_slide, bevel_width=0.005)
    add_box("Pistol_Chamber", (0.0335, 0.044, 0.022), (0.001, 0.105, 0.052), mat_chrome, bevel_width=0.002)
    # 滑套后部 6 道防滑拉机锯齿槽
    for i in range(6):
        add_box(f"Serration_{i}", (0.0345, 0.0032, 0.026), (0.0, -0.005 + i * 0.007, 0.043), mat_frame, rot_deg=(0, 0, 0), bevel_width=0.0005)

    # 下机匣 + 战术防尘槽 + 真实黑孔枪管 + 复进簧导杆
    add_box("Pistol_Frame", (0.027, 0.208, 0.020), (0.0, 0.080, 0.017), mat_frame, bevel_width=0.003)
    add_hollow_barrel_y("Pistol_Barrel", 0.009, 0.0052, 0.048, (0.0, 0.222, 0.046), mat_slide, mat_bore)
    add_cylinder_y("Pistol_GuideRod", 0.0045, 0.028, (0.0, 0.210, 0.026), mat_chrome, segments=10)

    # 三点荧光机械照门与准星 + 外露击锤 + 保险拨片
    add_box("Pistol_FrontSight", (0.005, 0.012, 0.011), (0.0, 0.202, 0.068), mat_sight, bevel_width=0.001)
    for rx in [-0.009, 0.009]:
        add_box(f"RearSight_{rx}", (0.006, 0.010, 0.010), (rx, -0.015, 0.067), mat_slide, bevel_width=0.001)
    add_box("Pistol_Hammer", (0.010, 0.022, 0.020), (0.0, -0.032, 0.046), mat_frame, rot_deg=(-28.0, 0, 0), bevel_width=0.002)
    add_box("Pistol_Safety", (0.036, 0.022, 0.008), (0.0, -0.008, 0.028), mat_frame, bevel_width=0.001)

    # 握把核心 + 菱格木纹护片 + 黄铜固定螺丝 + 弹匣底板（后倾 -15° 贴合人体工学！）
    add_box("Pistol_GripCore", (0.028, 0.052, 0.116), (0.0, 0.002, -0.038), mat_frame, rot_deg=(-15.0, 0, 0), bevel_width=0.004)
    add_box("Pistol_GripWood", (0.035, 0.042, 0.094), (0.0, 0.002, -0.039), mat_grip, rot_deg=(-15.0, 0, 0), bevel_width=0.005)
    add_box("Pistol_MagBase", (0.030, 0.054, 0.014), (0.0, -0.014, -0.096), mat_frame, rot_deg=(-15.0, 0, 0), bevel_width=0.003)
    for sx in [-0.0175, 0.0175]:
        add_rivet(f"GripScrewT_{sx}", 0.0035, (sx, 0.008, -0.014), mat_brass)
        add_rivet(f"GripScrewB_{sx}", 0.0035, (sx, -0.005, -0.064), mat_brass)

    # 镂空扳机护圈 + 弯曲扳机
    add_box("Guard_Bot", (0.010, 0.052, 0.005), (0.0, 0.062, -0.022), mat_frame, bevel_width=0.001)
    add_box("Guard_Front", (0.010, 0.005, 0.034), (0.0, 0.088, -0.005), mat_frame, rot_deg=(-12.0, 0, 0), bevel_width=0.001)
    add_box("Pistol_Trigger", (0.006, 0.008, 0.026), (0.0, 0.060, -0.002), mat_chrome, rot_deg=(24.0, 0, 0), bevel_width=0.001)

    export_glb("player_pistol_9mm.glb")


# =====================================================================
# 4. 老式双管猎枪 (player_double_shotgun.glb)
# =====================================================================
def build_player_shotgun():
    clear_scene()
    mat_barrel = make_gunmetal_mat("ShotgunSteel")
    mat_bore = make_solid_mat("ShotgunBore", (0.015, 0.015, 0.018), metallic=0.1, roughness=0.95)
    mat_brass = make_solid_mat("ShotgunBrass", (0.66, 0.50, 0.22), metallic=0.88, roughness=0.28)
    mat_wood = make_wood_mats("ShotgunWalnut", dark=True)
    mat_grip = make_checkered_grip_mat("ShotgunForend")
    mat_pad = make_solid_mat("ShotgunRubberPad", (0.10, 0.09, 0.09), metallic=0.0, roughness=0.90)

    # 双真实黑孔枪管 + 顶部通风瞄准肋条 + 黄铜圆珠准星
    add_hollow_barrel_y("Shotgun_BarrelL", 0.0138, 0.0095, 0.58, (-0.0155, 0.35, 0.044), mat_barrel, mat_bore)
    add_hollow_barrel_y("Shotgun_BarrelR", 0.0138, 0.0095, 0.58, (0.0155, 0.35, 0.044), mat_barrel, mat_bore)
    add_box("Shotgun_Rib", (0.009, 0.56, 0.008), (0.0, 0.35, 0.059), mat_barrel, bevel_width=0.001)
    add_rivet("Shotgun_BeadSight", 0.0045, (0.0, 0.625, 0.066), mat_brass)

    # 黄铜雕花机匣 + 顶部中折开锁拨杆 + 双外露击锤
    add_box("Shotgun_Receiver", (0.052, 0.140, 0.048), (0.0, 0.032, 0.028), mat_brass, bevel_width=0.007)
    add_box("Shotgun_BreakLever", (0.014, 0.052, 0.008), (0.0, -0.025, 0.055), mat_barrel, rot_deg=(0, 0, -10.0), bevel_width=0.002)
    for hx in [-0.018, 0.018]:
        add_box(f"Shotgun_Hammer_{hx}", (0.009, 0.022, 0.028), (hx, -0.018, 0.058), mat_barrel, rot_deg=(-26.0, 0, 0), bevel_width=0.002)

    # 菱格雕刻护木 + 一体化流线胡桃木握颈与枪托（零阶梯接缝！）+ 橡胶减震托底
    add_box("Shotgun_Forend", (0.052, 0.22, 0.035), (0.0, 0.25, 0.016), mat_grip, bevel_width=0.009)
    stock_pts = [
        (-0.025,  0.046), # 接机匣上沿
        (-0.095,  0.020), # 握颈上弧
        (-0.195,  0.014), # 枪托腮垫上沿
        (-0.335,  0.006), # 托尾顶角
        (-0.345, -0.105), # 托尾底角
        (-0.185, -0.068), # 枪托下腹
        (-0.092, -0.026), # 握颈下弧
        (-0.025,  0.004), # 接机匣下沿
    ]
    add_beveled_profile_extrude("Shotgun_WoodStock", stock_pts, lambda yb, zb: 0.022 if yb < -0.12 else 0.019, mat_wood, uv_scale=2.8)
    pad_pts = [
        (-0.335,  0.007),
        (-0.354,  0.005),
        (-0.364, -0.107),
        (-0.345, -0.106),
    ]
    add_beveled_profile_extrude("Shotgun_Pad", pad_pts, lambda yb, zb: 0.023, mat_pad)

    # 镂空双扳机护圈 + 双扳机
    add_box("SG_GuardBot", (0.014, 0.068, 0.005), (0.0, 0.012, -0.022), mat_brass, bevel_width=0.001)
    add_box("SG_GuardFront", (0.014, 0.005, 0.030), (0.0, 0.046, -0.006), mat_brass, bevel_width=0.001)
    add_box("SG_Trig1", (0.006, 0.006, 0.024), (0.0, 0.024, -0.005), mat_barrel, rot_deg=(20.0, 0, 0), bevel_width=0.001)
    add_box("SG_Trig2", (0.006, 0.006, 0.024), (0.0, 0.006, -0.005), mat_barrel, rot_deg=(20.0, 0, 0), bevel_width=0.001)

    export_glb("player_double_shotgun.glb")


if __name__ == "__main__":
    build_boss_butcher_cleaver()
    build_player_fire_axe()
    build_player_pistol()
    build_player_shotgun()
    print("[DONE] All 4 high-detail PBR textured weapons forged.")
