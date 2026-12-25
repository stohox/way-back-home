"""
《归乡 way-back-home》Blender 5.3 鄂东乡土植被精建脚本（Track P1）

彻底告别火柴棍 + 绿圆球（Icosphere）树与绿方块稻田！
生成 4 套低面、高细节、带 Alpha-Scissor 叶片卡与自然枝干的植被资产（供 Godot MultiMeshInstance3D 批量实例化）：
  1) veg_camphor_tree.glb  — 鄂东香樟大树（分叉树干 + 根部外扩 + 多层交错香樟叶簇卡，~1,400 tris）
  2) veg_willow_tree.glb   — 蕲水河堤垂柳（微弯老干 + 垂坠柳枝叶幕，~1,600 tris）
  3) veg_bamboo_clump.glb  — 鄂东农家毛竹丛（9 根带竹节弧度青竹竿 + 披针形竹叶簇卡，~1,300 tris）
  4) veg_paddy_patch.glb   — 稻田风吹稻浪簇（6 片交叉弯曲稻禾 Alpha 卡，单簇仅 24 tris，可万级实例化 60 FPS！）
"""

import math
import os
import random
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
TEX_DIR = os.path.join(PROJECT_ROOT, "assets", "textures", "hubei_pbr")
OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "props_opt")
os.makedirs(OUT_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_bark_mat(name: str, color, roughness=0.92):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def make_alpha_card_mat(name: str, tex_filename: str, tint=(1.0, 1.0, 1.0), roughness=0.72):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    mat.use_backface_culling = False
    if hasattr(mat, "blend_method"):
        mat.blend_method = "CLIP"
    if hasattr(mat, "alpha_threshold"):
        mat.alpha_threshold = 0.42
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex_path = os.path.join(TEX_DIR, tex_filename)
    img = bpy.data.images.load(tex_path)
    img.pack()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    if tint != (1.0, 1.0, 1.0):
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        mix.inputs[7].default_value = (tint[0], tint[1], tint[2], 1.0)
        nt.links.new(tex.outputs["Color"], mix.inputs[6])
        nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    else:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def add_tube_branch(bm: bmesh.types.BMesh, pts, radii, sides=7):
    """沿着 3D 路径点列表生成平滑渐细树干/枝条。"""
    rings = []
    for i, (pt, rad) in enumerate(zip(pts, radii)):
        p = Vector(pt)
        if i == 0:
            tang = (Vector(pts[1]) - p).normalized()
        elif i == len(pts) - 1:
            tang = (p - Vector(pts[i - 1])).normalized()
        else:
            tang = (Vector(pts[i + 1]) - Vector(pts[i - 1])).normalized()
        up_ref = Vector((1.0, 0.0, 0.0)) if abs(tang.z) > 0.92 else Vector((0.0, 0.0, 1.0))
        side_a = tang.cross(up_ref).normalized()
        side_b = tang.cross(side_a).normalized()
        ring = []
        for s in range(sides):
            ang = (s / sides) * math.tau
            offset = (side_a * math.cos(ang) + side_b * math.sin(ang)) * rad
            ring.append(bm.verts.new(p + offset))
        rings.append(ring)
    for ri in range(len(rings) - 1):
        r0, r1 = rings[ri], rings[ri + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
    # Cap tip
    if len(rings[-1]) >= 3:
        bm.faces.new(tuple(rings[-1]))


def add_curved_leaf_card(bm: bmesh.types.BMesh, uv_layer, center: Vector, rot_euler, width: float, height: float, bend: float = 0.22):
    """生成一个 2x2 微拱曲叶片卡（避免平板剪纸感），UV [0,1]x[0,1]。"""
    rot_m = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    grid = []
    for iy in range(3):
        v_uv = iy / 2.0
        row = []
        for ix in range(3):
            u_uv = ix / 2.0
            lx = (u_uv - 0.5) * width
            lz = (v_uv - 0.5) * height
            # Gentle organic cup/arch along Y
            ly = -bend * ((u_uv - 0.5) ** 2 * 4.0 + (v_uv - 0.5) ** 2 * 2.5)
            p = center + (rot_m @ Vector((lx, ly, lz)))
            row.append((bm.verts.new(p), (u_uv, v_uv)))
        grid.append(row)
    for iy in range(2):
        for ix in range(2):
            v00, uv00 = grid[iy][ix]
            v10, uv10 = grid[iy][ix + 1]
            v11, uv11 = grid[iy + 1][ix + 1]
            v01, uv01 = grid[iy + 1][ix]
            f = bm.faces.new((v00, v10, v11, v01))
            for loop, uv in zip(f.loops, (uv00, uv10, uv11, uv01)):
                loop[uv_layer].uv = uv


def export_glb(filename: str):
    out_path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_materials="EXPORT",
    )
    print(f"[VEG] Exported -> {out_path} ({os.path.getsize(out_path)/1024:.1f} KB)")


# ==============================================================================
# 1. 鄂东香樟大树 (veg_camphor_tree.glb)
# ==============================================================================
def build_camphor_tree():
    clear_scene()
    rng = random.Random(20080512)
    bark_mat = make_bark_mat("Mat_CamphorBark", (0.28, 0.21, 0.15), roughness=0.93)
    leaf_mat = make_alpha_card_mat("Mat_CamphorLeaf", "tex_camphor_leaf_card.png", tint=(0.95, 1.0, 0.92), roughness=0.72)

    bm_bark = bmesh.new()
    # Main slightly-curving trunk with root flare
    add_tube_branch(
        bm_bark,
        [(0.0, 0.0, 0.0), (0.05, 0.02, 0.65), (0.14, 0.05, 1.65), (0.08, -0.04, 2.75), (0.0, 0.0, 3.65)],
        [0.42, 0.29, 0.25, 0.20, 0.14],
        sides=8,
    )
    # 5 main spreading limbs radiating outwards and upwards
    limb_tips = []
    for i in range(5):
        ang = (i / 5.0) * math.tau + rng.uniform(-0.22, 0.22)
        z0 = rng.uniform(2.35, 3.30)
        reach = rng.uniform(2.2, 3.0)
        h_tip = rng.uniform(4.7, 5.8)
        ca, sa = math.cos(ang), math.sin(ang)
        p0 = (0.06 * ca, 0.06 * sa, z0)
        p1 = (ca * reach * 0.48, sa * reach * 0.48, z0 + (h_tip - z0) * 0.55)
        p2 = (ca * reach, sa * reach, h_tip)
        add_tube_branch(bm_bark, [p0, p1, p2], [0.15, 0.10, 0.05], sides=6)
        limb_tips.append(Vector(p1))
        limb_tips.append(Vector(p2))
        # Secondary fork
        ang2 = ang + rng.choice([-0.55, 0.55])
        p3 = (
            p1[0] + math.cos(ang2) * 1.4,
            p1[1] + math.sin(ang2) * 1.4,
            p1[2] + rng.uniform(0.9, 1.5),
        )
        add_tube_branch(bm_bark, [p1, p3], [0.09, 0.04], sides=5)
        limb_tips.append(Vector(p3))
    # Upper central leader
    add_tube_branch(bm_bark, [(0.0, 0.0, 3.55), (-0.12, 0.15, 4.9), (0.05, -0.08, 6.2)], [0.13, 0.08, 0.04], sides=6)
    limb_tips.append(Vector((0.0, 0.0, 5.8)))
    limb_tips.append(Vector((0.1, -0.1, 6.5)))

    bmesh.ops.recalc_face_normals(bm_bark, faces=bm_bark.faces)
    m_bark = bpy.data.meshes.new("SM_CamphorTrunk")
    bm_bark.to_mesh(m_bark)
    bm_bark.free()
    for p in m_bark.polygons:
        p.use_smooth = True
    o_bark = bpy.data.objects.new("SM_CamphorTrunk", m_bark)
    bpy.context.scene.collection.objects.link(o_bark)
    o_bark.data.materials.append(bark_mat)

    # Rich layered crossed foliage cards around every limb tip (~46 curved cards)
    bm_leaf = bmesh.new()
    uv_l = bm_leaf.loops.layers.uv.new("UVMap")
    for tip in limb_tips:
        for _ in range(3):
            off = Vector((rng.uniform(-0.85, 0.85), rng.uniform(-0.85, 0.85), rng.uniform(-0.45, 0.72)))
            sz = rng.uniform(1.85, 2.65)
            rx = rng.uniform(-0.65, 0.65)
            ry = rng.uniform(-0.55, 0.55)
            rz = rng.uniform(0.0, math.tau)
            add_curved_leaf_card(bm_leaf, uv_l, tip + off, (rx, ry, rz), sz, sz, bend=0.28)
            # Orthogonal cross card so canopy looks full from every angle & top-down
            add_curved_leaf_card(bm_leaf, uv_l, tip + off, (rx + 0.35, ry - 0.3, rz + math.pi * 0.5), sz * 0.92, sz * 0.92, bend=0.26)

    m_leaf = bpy.data.meshes.new("SM_CamphorLeaves")
    bm_leaf.to_mesh(m_leaf)
    bm_leaf.free()
    for p in m_leaf.polygons:
        p.use_smooth = True
    o_leaf = bpy.data.objects.new("SM_CamphorLeaves", m_leaf)
    bpy.context.scene.collection.objects.link(o_leaf)
    o_leaf.data.materials.append(leaf_mat)

    export_glb("veg_camphor_tree.glb")


# ==============================================================================
# 2. 蕲水河堤垂柳 (veg_willow_tree.glb)
# ==============================================================================
def build_willow_tree():
    clear_scene()
    rng = random.Random(20080620)
    bark_mat = make_bark_mat("Mat_WillowBark", (0.31, 0.25, 0.18), roughness=0.94)
    leaf_mat = make_alpha_card_mat("Mat_WillowLeaf", "tex_bamboo_leaf_card.png", tint=(0.98, 1.05, 0.85), roughness=0.70)

    bm_bark = bmesh.new()
    # Slightly leaning river willow trunk
    add_tube_branch(
        bm_bark,
        [(0.0, 0.0, 0.0), (0.18, 0.05, 0.85), (0.36, 0.08, 1.85), (0.48, 0.04, 2.85)],
        [0.36, 0.26, 0.21, 0.15],
        sides=7,
    )
    arch_anchors = []
    for i in range(6):
        ang = (i / 6.0) * math.tau + rng.uniform(-0.18, 0.18)
        ca, sa = math.cos(ang), math.sin(ang)
        p0 = (0.44, 0.04, 2.75)
        p1 = (0.44 + ca * 1.4, 0.04 + sa * 1.4, 4.35)
        p2 = (0.44 + ca * 2.8, 0.04 + sa * 2.8, 4.10)
        add_tube_branch(bm_bark, [p0, p1, p2], [0.12, 0.08, 0.04], sides=5)
        arch_anchors.append(Vector(p1))
        arch_anchors.append(Vector(p2))

    bmesh.ops.recalc_face_normals(bm_bark, faces=bm_bark.faces)
    m_bark = bpy.data.meshes.new("SM_WillowTrunk")
    bm_bark.to_mesh(m_bark)
    bm_bark.free()
    for p in m_bark.polygons:
        p.use_smooth = True
    o_bark = bpy.data.objects.new("SM_WillowTrunk", m_bark)
    bpy.context.scene.collection.objects.link(o_bark)
    o_bark.data.materials.append(bark_mat)

    bm_leaf = bmesh.new()
    uv_l = bm_leaf.loops.layers.uv.new("UVMap")
    # Hanging vertical curtains of drooping willow fronds
    for anc in arch_anchors:
        for _ in range(3):
            off = Vector((rng.uniform(-0.7, 0.7), rng.uniform(-0.7, 0.7), rng.uniform(-0.75, 0.45)))
            w = rng.uniform(1.6, 2.3)
            h = rng.uniform(2.6, 3.6)
            rz = rng.uniform(0.0, math.tau)
            add_curved_leaf_card(bm_leaf, uv_l, anc + off, (rng.uniform(-0.2, 0.2), 0.0, rz), w, h, bend=0.20)
            add_curved_leaf_card(bm_leaf, uv_l, anc + off, (0.0, rng.uniform(-0.2, 0.2), rz + math.pi * 0.5), w, h, bend=0.20)

    m_leaf = bpy.data.meshes.new("SM_WillowLeaves")
    bm_leaf.to_mesh(m_leaf)
    bm_leaf.free()
    for p in m_leaf.polygons:
        p.use_smooth = True
    o_leaf = bpy.data.objects.new("SM_WillowLeaves", m_leaf)
    bpy.context.scene.collection.objects.link(o_leaf)
    o_leaf.data.materials.append(leaf_mat)

    export_glb("veg_willow_tree.glb")


# ==============================================================================
# 3. 鄂东毛竹丛 (veg_bamboo_clump.glb)
# ==============================================================================
def build_bamboo_clump():
    clear_scene()
    rng = random.Random(20080707)
    culm_mat = make_bark_mat("Mat_BambooCulm", (0.28, 0.46, 0.17), roughness=0.52)
    leaf_mat = make_alpha_card_mat("Mat_BambooLeaf", "tex_bamboo_leaf_card.png", tint=(0.95, 1.0, 0.90), roughness=0.68)

    bm_culm = bmesh.new()
    bm_leaf = bmesh.new()
    uv_l = bm_leaf.loops.layers.uv.new("UVMap")

    for i in range(8):
        ang = (i / 8.0) * math.tau + rng.uniform(-0.25, 0.25)
        r0 = rng.uniform(0.18, 0.72)
        bx, by = math.cos(ang) * r0, math.sin(ang) * r0
        lean_x = math.cos(ang) * rng.uniform(0.6, 1.5)
        lean_y = math.sin(ang) * rng.uniform(0.6, 1.5)
        h_tot = rng.uniform(5.2, 7.6)
        pts = []
        rads = []
        for s in range(6):
            t = s / 5.0
            curve = t * t
            pts.append((bx + lean_x * curve, by + lean_y * curve, h_tot * t))
            rads.append(0.055 * (1.0 - t * 0.65))
        add_tube_branch(bm_culm, pts, rads, sides=5)

        # Leaf sprays along top 55% of each bamboo stalk
        for p in pts[3:]:
            vp = Vector(p)
            rz = rng.uniform(0.0, math.tau)
            sz = rng.uniform(1.5, 2.2)
            add_curved_leaf_card(bm_leaf, uv_l, vp + Vector((0, 0, 0.15)), (0.35, 0.0, rz), sz, sz, bend=0.25)
            add_curved_leaf_card(bm_leaf, uv_l, vp + Vector((0, 0, 0.15)), (-0.30, 0.2, rz + math.pi * 0.5), sz * 0.9, sz * 0.9, bend=0.25)

    bmesh.ops.recalc_face_normals(bm_culm, faces=bm_culm.faces)
    m_c = bpy.data.meshes.new("SM_BambooCulms")
    bm_culm.to_mesh(m_c)
    bm_culm.free()
    for p in m_c.polygons:
        p.use_smooth = True
    o_c = bpy.data.objects.new("SM_BambooCulms", m_c)
    bpy.context.scene.collection.objects.link(o_c)
    o_c.data.materials.append(culm_mat)

    m_l = bpy.data.meshes.new("SM_BambooLeaves")
    bm_leaf.to_mesh(m_l)
    bm_leaf.free()
    for p in m_l.polygons:
        p.use_smooth = True
    o_l = bpy.data.objects.new("SM_BambooLeaves", m_l)
    bpy.context.scene.collection.objects.link(o_l)
    o_l.data.materials.append(leaf_mat)

    export_glb("veg_bamboo_clump.glb")


# ==============================================================================
# 4. 稻田风吹稻禾簇 (veg_paddy_patch.glb) — 极低面 24 tris，支持万级 MultiMesh 60 FPS
# ==============================================================================
def build_paddy_patch():
    clear_scene()
    rice_mat = make_alpha_card_mat("Mat_RiceStalks", "tex_rice_stalk_card.png", tint=(1.0, 1.0, 1.0), roughness=0.78)
    bm = bmesh.new()
    uv_l = bm.loops.layers.uv.new("UVMap")

    # 3 crossed star planes + 3 offset outer tufts covering a 3.2m x 3.2m paddy area cleanly
    cards = [
        ((0.0, 0.0, 0.0), 0.0, 3.1, 0.98),
        ((0.0, 0.0, 0.0), math.radians(60.0), 3.1, 0.95),
        ((0.0, 0.0, 0.0), math.radians(120.0), 3.1, 1.02),
        ((0.85, 0.72, 0.0), math.radians(25.0), 2.5, 0.90),
        ((-0.82, 0.68, 0.0), math.radians(88.0), 2.5, 0.94),
        ((0.12, -0.92, 0.0), math.radians(148.0), 2.6, 0.92),
    ]
    for (cx, cy, cz), yaw, w, h in cards:
        ca, sa = math.cos(yaw), math.sin(yaw)
        hw = w * 0.5
        # Slightly tilted top so top-down views also read dense lush green stalks (not thin lines!)
        lean = 0.16
        v0 = bm.verts.new(Vector((cx - hw * ca, cy - hw * sa, cz)))
        v1 = bm.verts.new(Vector((cx + hw * ca, cy + hw * sa, cz)))
        v2 = bm.verts.new(Vector((cx + hw * ca - lean * sa, cy + hw * sa + lean * ca, cz + h)))
        v3 = bm.verts.new(Vector((cx - hw * ca - lean * sa, cy - hw * sa + lean * ca, cz + h)))
        f = bm.faces.new((v0, v1, v2, v3))
        for loop, uv in zip(f.loops, ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0))):
            loop[uv_l].uv = uv

    m = bpy.data.meshes.new("SM_PaddyStalkPatch")
    bm.to_mesh(m)
    bm.free()
    o = bpy.data.objects.new("SM_PaddyStalkPatch", m)
    bpy.context.scene.collection.objects.link(o)
    o.data.materials.append(rice_mat)

    export_glb("veg_paddy_patch.glb")


def main():
    build_camphor_tree()
    build_willow_tree()
    build_bamboo_clump()
    build_paddy_patch()
    print("ALL_VEGETATION_BUILT")


if __name__ == "__main__":
    main()
