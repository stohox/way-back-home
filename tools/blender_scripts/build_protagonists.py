"""
《归乡 way-back-home》风格化主角双年代建模、1K PBR 贴图烘焙、绑骨、动画与校验导出脚本 (v3 精修版)
运行环境：Blender 5.3.1 (headless 或 GUI)

精修要点（基于 v2 多视角渲染审阅）：
  1. 彻底修复背后 UV 接缝条纹（uv_mode="front" 按环段索引单调展开，接缝严格落于正后方边缘，不再跨越正面印花）
  2. 圆润自然斜肩 + 三角肌球帽过渡（消除方形肩角）
  3. 夹克下摆自然包覆高腰裤腰 + 大腿顶段收进骨盆轮廓（消除腰线锯齿与胯部台阶）
  4. 2026 斜挎包改为圆润枕形包体 + 完整斜跨肩带；颈挂耳机改为圆筒耳罩+头梁
  5. 脸部五官放大至标准二次元甜美比例；2008 骷髅印花按圆柱周长校正横向比例；短袖单独映射纯黑区；铆钉腰带与红格子挂带分区不串色
  6. 精准控制双年代身高（2008 顶高 ~1.38m / 2026 顶高 ~1.68m，脚底严格 Z=0.000）
"""

import math
import os
import json
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler


PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT_MODELS_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "characters")
PREVIEW_DIR = os.path.join(PROJECT_ROOT, "temp_protagonist_previews")
TEX_TMP_DIR = os.path.join(PREVIEW_DIR, "textures")

TEX_SIZE = 1024

PROFILES = {
    "2008": {
        "height": 1.38,
        "head_scale": 1.00,
        "shoulder_half": 0.132,
        "hip_half": 0.112,
        "waist_rx": 0.094,
        "chest_rx": 0.108,
        "leg_len": 0.62,
        "arm_len": 0.42,
        "crouch_drop": 0.34,
        "glb_name": "protagonist_2008.glb",
        "blend_name": "protagonist_2008.blend",
    },
    "2026": {
        "height": 1.68,
        "head_scale": 0.97,
        "shoulder_half": 0.152,
        "hip_half": 0.128,
        "waist_rx": 0.100,
        "chest_rx": 0.120,
        "leg_len": 0.85,
        "arm_len": 0.53,
        "crouch_drop": 0.44,
        "glb_name": "protagonist_2026.glb",
        "blend_name": "protagonist_2026.blend",
    },
}

UV_REGIONS = {
    "face":     (0.02, 0.52, 0.48, 0.98),
    "hair":     (0.52, 0.52, 0.98, 0.98),
    "top":      (0.02, 0.26, 0.48, 0.49),
    "sleeves":  (0.52, 0.26, 0.74, 0.49),
    "bottom":   (0.76, 0.26, 0.98, 0.49),
    "skin":     (0.02, 0.02, 0.24, 0.23),
    "shoes":    (0.26, 0.02, 0.56, 0.23),
    "accent":   (0.58, 0.02, 0.78, 0.23),
    "socks":    (0.80, 0.02, 0.98, 0.23),
}


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for col_name in ["COL_Character", "COL_Preview"]:
        col = bpy.data.collections.new(col_name)
        bpy.context.scene.collection.children.link(col)


def link_to_collection(obj, col_name="COL_Character"):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    bpy.data.collections[col_name].objects.link(obj)


# ==============================================================================
# 1K PBR 贴图绘制
# ==============================================================================
def _fill_rect(arr, u0, v0, u1, v1, color):
    H, W = arr.shape[:2]
    x0, x1 = max(0, int(u0 * W)), min(W, int(u1 * W))
    y0, y1 = max(0, int(v0 * H)), min(H, int(v1 * H))
    arr[y0:y1, x0:x1] = color


def _draw_ellipse(arr, cx, cy, rx, ry, color, alpha=1.0, softness=16.0):
    H, W = arr.shape[:2]
    x0 = max(0, int((cx - rx) * W) - 3)
    x1 = min(W, int((cx + rx) * W) + 3)
    y0 = max(0, int((cy - ry) * H) - 3)
    y1 = min(H, int((cy + ry) * H) + 3)
    if x1 <= x0 or y1 <= y0:
        return
    xs = (np.arange(x0, x1) + 0.5) / W
    ys = (np.arange(y0, y1) + 0.5) / H
    X, Y = np.meshgrid(xs, ys)
    d = ((X - cx) / max(rx, 1e-5)) ** 2 + ((Y - cy) / max(ry, 1e-5)) ** 2
    mask = np.clip((1.0 - np.sqrt(d)) * softness, 0.0, 1.0) * alpha
    if arr.ndim == 3:
        for ch in range(arr.shape[2]):
            arr[y0:y1, x0:x1, ch] = arr[y0:y1, x0:x1, ch] * (1.0 - mask) + color[ch] * mask
    else:
        arr[y0:y1, x0:x1] = arr[y0:y1, x0:x1] * (1.0 - mask) + color * mask


def _draw_anime_face(albedo, rough, height_map, era):
    u0, v0, u1, v1 = UV_REGIONS["face"]
    uw, vh = u1 - u0, v1 - v0
    _fill_rect(albedo, u0, v0, u1, v1, [0.98, 0.87, 0.79, 1.0])
    _fill_rect(rough, u0, v0, u1, v1, 0.62)

    # Rosy anime cheek blush
    for side in (-1.0, 1.0):
        _draw_ellipse(albedo, u0 + uw * (0.5 + side * 0.21), v0 + vh * 0.34, uw * 0.095, vh * 0.046, [0.96, 0.62, 0.58, 1.0], 0.34, 4.5)

    # Larger, expressive anime crimson-amber eyes matching reference sheet!
    eye_y = v0 + vh * (0.44 if era == "2008" else 0.46)
    eye_dx = uw * (0.175 if era == "2008" else 0.168)
    eye_rx = uw * (0.100 if era == "2008" else 0.092)
    eye_ry = vh * (0.088 if era == "2008" else 0.072)

    for side in (-1.0, 1.0):
        ex = u0 + uw * 0.5 + side * eye_dx
        # Thick expressive upper lash arch
        _draw_ellipse(albedo, ex, eye_y + eye_ry * 0.34, eye_rx * 1.14, eye_ry * 0.74, [0.15, 0.07, 0.07, 1.0], 1.0, 24.0)
        # Sclera
        _draw_ellipse(albedo, ex, eye_y - eye_ry * 0.08, eye_rx * 1.00, eye_ry * 0.76, [0.99, 0.98, 0.97, 1.0], 1.0, 22.0)
        # Crimson-ruby iris
        _draw_ellipse(albedo, ex, eye_y - eye_ry * 0.06, eye_rx * 0.68, eye_ry * 0.76, [0.60, 0.16, 0.18, 1.0], 1.0, 20.0)
        # Warm amber lower glow
        _draw_ellipse(albedo, ex, eye_y - eye_ry * 0.30, eye_rx * 0.52, eye_ry * 0.40, [0.92, 0.50, 0.34, 1.0], 0.90, 9.0)
        # Deep wine upper shadow
        _draw_ellipse(albedo, ex, eye_y + eye_ry * 0.18, eye_rx * 0.58, eye_ry * 0.32, [0.26, 0.06, 0.07, 1.0], 0.74, 12.0)
        # Pupil
        _draw_ellipse(albedo, ex, eye_y - eye_ry * 0.02, eye_rx * 0.28, eye_ry * 0.35, [0.13, 0.04, 0.05, 1.0], 1.0, 22.0)
        # Crisp dual catchlights
        _draw_ellipse(albedo, ex - side * eye_rx * 0.27, eye_y + eye_ry * 0.24, eye_rx * 0.22, eye_ry * 0.22, [1.0, 1.0, 1.0, 1.0], 0.98, 22.0)
        _draw_ellipse(albedo, ex + side * eye_rx * 0.24, eye_y - eye_ry * 0.28, eye_rx * 0.12, eye_ry * 0.12, [1.0, 0.96, 0.92, 1.0], 0.90, 22.0)
        _draw_ellipse(rough, ex, eye_y, eye_rx * 0.95, eye_ry * 0.84, 0.12, 1.0)
        # Eyebrow
        _draw_ellipse(albedo, ex, eye_y + eye_ry * 1.38, eye_rx * 0.85, eye_ry * 0.13, [0.46, 0.25, 0.15, 1.0], 0.86, 16.0)

    # Delicate nose & calm gentle mouth
    _draw_ellipse(albedo, u0 + uw * 0.5, v0 + vh * 0.31, uw * 0.013, vh * 0.011, [0.80, 0.59, 0.51, 1.0], 0.55, 10.0)
    _draw_ellipse(albedo, u0 + uw * 0.5, v0 + vh * 0.22, uw * 0.048, vh * 0.009, [0.78, 0.42, 0.38, 1.0], 0.88, 18.0)


def _draw_hair_region(albedo, rough, height_map):
    u0, v0, u1, v1 = UV_REGIONS["hair"]
    H, W = albedo.shape[:2]
    x0, x1 = int(u0 * W), int(u1 * W)
    y0, y1 = int(v0 * H), int(v1 * H)
    xs = np.linspace(0.0, 1.0, x1 - x0)
    ys = np.linspace(0.0, 1.0, y1 - y0)
    X, Y = np.meshgrid(xs, ys)

    c_tip = np.array([0.85, 0.36, 0.48], dtype=np.float32)
    c_mid = np.array([0.84, 0.55, 0.32], dtype=np.float32)
    c_top = np.array([0.89, 0.65, 0.42], dtype=np.float32)

    t1 = np.clip(Y / 0.35, 0.0, 1.0)[..., None]
    t2 = np.clip((Y - 0.35) / 0.65, 0.0, 1.0)[..., None]
    base = c_tip * (1.0 - t1) + c_mid * t1
    base = base * (1.0 - t2) + c_top * t2

    strands = 0.042 * np.sin(X * 150.0) + 0.022 * np.sin(X * 320.0 + Y * 6.0)
    halo = 0.12 * np.exp(-((Y - 0.68) / 0.065) ** 2) * (0.72 + 0.28 * np.sin(X * 65.0))
    rgb = np.clip(base + strands[..., None] + halo[..., None], 0.0, 1.0)

    albedo[y0:y1, x0:x1, :3] = rgb
    albedo[y0:y1, x0:x1, 3] = 1.0
    rough[y0:y1, x0:x1] = np.clip(0.48 - halo * 1.4, 0.24, 0.62)
    height_map[y0:y1, x0:x1] = np.clip(0.5 + strands * 2.2, 0.0, 1.0)


def _draw_clothing_regions(albedo, rough, height_map, era):
    H, W = albedo.shape[:2]

    # Skin
    u0, v0, u1, v1 = UV_REGIONS["skin"]
    _fill_rect(albedo, u0, v0, u1, v1, [0.97, 0.86, 0.78, 1.0])
    _fill_rect(rough, u0, v0, u1, v1, 0.62)

    if era == "2008":
        # TOP: Black tee (360° wrap: u=0.5 is front chest, u=0.0/1.0 is back center)
        # Aspect ratio: torso circumference ~0.64m vs height ~0.40m -> uw maps 0.64m, vh maps 0.40m
        # So draw skull with wide U radius (0.14*uw) and crisp round proportions!
        u0, v0, u1, v1 = UV_REGIONS["top"]
        uw, vh = u1 - u0, v1 - v0
        _fill_rect(albedo, u0, v0, u1, v1, [0.11, 0.11, 0.13, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.85)
        cx, cy = u0 + uw * 0.50, v0 + vh * 0.56
        # Magenta grunge rock lettering behind skull
        _draw_ellipse(albedo, cx - uw * 0.11, cy + vh * 0.10, uw * 0.11, vh * 0.09, [0.80, 0.18, 0.48, 1.0], 0.85, 8.0)
        _draw_ellipse(albedo, cx + uw * 0.10, cy - vh * 0.08, uw * 0.10, vh * 0.07, [0.74, 0.16, 0.42, 1.0], 0.78, 8.0)
        # Round crisp white skull!
        _draw_ellipse(albedo, cx, cy + vh * 0.03, uw * 0.115, vh * 0.115, [0.93, 0.92, 0.90, 1.0], 1.0, 22.0)
        _draw_ellipse(albedo, cx, cy - vh * 0.10, uw * 0.072, vh * 0.062, [0.91, 0.90, 0.88, 1.0], 1.0, 22.0)
        _draw_ellipse(albedo, cx - uw * 0.042, cy + vh * 0.02, uw * 0.028, vh * 0.032, [0.10, 0.10, 0.12, 1.0], 1.0, 22.0)
        _draw_ellipse(albedo, cx + uw * 0.042, cy + vh * 0.02, uw * 0.028, vh * 0.032, [0.10, 0.10, 0.12, 1.0], 1.0, 22.0)
        # Nose cavity
        _draw_ellipse(albedo, cx, cy - vh * 0.045, uw * 0.012, vh * 0.018, [0.10, 0.10, 0.12, 1.0], 1.0, 22.0)
        # Small enamel badges near collar
        _draw_ellipse(albedo, cx - uw * 0.16, cy + vh * 0.22, uw * 0.024, vh * 0.030, [0.22, 0.78, 0.86, 1.0], 1.0, 20.0)
        _draw_ellipse(albedo, cx + uw * 0.15, cy + vh * 0.20, uw * 0.024, vh * 0.030, [0.96, 0.80, 0.24, 1.0], 1.0, 20.0)

        # SLEEVES: Crisp B&W horizontal striped undershirt
        u0, v0, u1, v1 = UV_REGIONS["sleeves"]
        x0, x1, y0, y1 = int(u0 * W), int(u1 * W), int(v0 * H), int(v1 * H)
        ys = np.linspace(0, 1, y1 - y0)[:, None]
        stripe = (np.sin(ys * math.pi * 16.0) > 0).astype(np.float32)
        col_s = stripe * 0.88 + (1.0 - stripe) * 0.12
        albedo[y0:y1, x0:x1, 0] = col_s
        albedo[y0:y1, x0:x1, 1] = col_s
        albedo[y0:y1, x0:x1, 2] = col_s * 1.01
        albedo[y0:y1, x0:x1, 3] = 1.0
        rough[y0:y1, x0:x1] = 0.82

        # BOTTOM: Distressed dark shorts with subtle red tartan plaid patches on front thighs
        u0, v0, u1, v1 = UV_REGIONS["bottom"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.15, 0.15, 0.16, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.86)
        # Single clean plaid patch centered at u = 0.5 of bottom region (front face of leg)
        px0, px1 = int((u0 + 0.07) * W), int((u0 + 0.145) * W)
        py0, py1 = int((v0 + 0.04) * H), int((v0 + 0.125) * H)
        albedo[py0:py1, px0:px1] = [0.68, 0.15, 0.19, 1.0]
        albedo[py0:py1:6, px0:px1, :3] *= 0.24
        albedo[py0:py1, px0:px1:6, :3] *= 0.24

        # SHOES: Colorful 2008 neon sneakers
        u0, v0, u1, v1 = UV_REGIONS["shoes"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.17, 0.17, 0.21, 1.0])
        _fill_rect(albedo, u0, v0, u1, v0 + 0.055, [0.90, 0.90, 0.92, 1.0])
        _fill_rect(albedo, u0 + 0.02, v0 + 0.055, u0 + 0.15, v0 + 0.14, [0.22, 0.74, 0.86, 1.0])
        _fill_rect(albedo, u0 + 0.15, v0 + 0.055, u0 + 0.28, v0 + 0.14, [0.88, 0.26, 0.56, 1.0])
        _fill_rect(albedo, u0 + 0.06, v0 + 0.14, u0 + 0.22, v0 + 0.20, [0.78, 0.92, 0.26, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.56)

        # ACCENT: Lower half (v 0..0.45) = red tartan strap; Upper half (v 0.55..1.0) = black studded belt
        u0, v0, u1, v1 = UV_REGIONS["accent"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.13, 0.13, 0.15, 1.0])
        _fill_rect(albedo, u0, v0, u1, v0 + 0.10, [0.72, 0.15, 0.20, 1.0])
        # Plaid lines on red strap half
        rx0, rx1, ry0, ry1 = int(u0 * W), int(u1 * W), int(v0 * H), int((v0 + 0.10) * H)
        albedo[ry0:ry1:8, rx0:rx1, :3] *= 0.30
        albedo[ry0:ry1, rx0:rx1:8, :3] *= 0.30
        # Silver studs strictly on upper black belt half
        x0, x1, y0, y1 = int(u0 * W), int(u1 * W), int((v0 + 0.12) * H), int(v1 * H)
        albedo[y0:y1:9, x0:x1:9, :3] = [0.88, 0.89, 0.92]
        albedo[y0+1:y1:9, x0+1:x1:9, :3] = [0.88, 0.89, 0.92]
        _fill_rect(rough, u0, v0, u1, v1, 0.38)

        # SOCKS: Striped brown/charcoal leg warmers
        u0, v0, u1, v1 = UV_REGIONS["socks"]
        x0, x1, y0, y1 = int(u0 * W), int(u1 * W), int(v0 * H), int(v1 * H)
        ys = np.linspace(0, 1, y1 - y0)[:, None]
        st = (np.sin(ys * math.pi * 12.0) > 0).astype(np.float32)
        albedo[y0:y1, x0:x1, 0] = st * 0.40 + (1.0 - st) * 0.17
        albedo[y0:y1, x0:x1, 1] = st * 0.32 + (1.0 - st) * 0.15
        albedo[y0:y1, x0:x1, 2] = st * 0.30 + (1.0 - st) * 0.16
        albedo[y0:y1, x0:x1, 3] = 1.0
        rough[y0:y1, x0:x1] = 0.88
    else:
        # 2026 ADULT MODERN URBAN OUTFIT
        # TOP: Warm khaki bomber jacket; center u=0.50 (width 0.18*uw) = cream ribbed crop top
        u0, v0, u1, v1 = UV_REGIONS["top"]
        uw, vh = u1 - u0, v1 - v0
        _fill_rect(albedo, u0, v0, u1, v1, [0.75, 0.69, 0.58, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.74)
        # Ribbed bottom hem & collar
        _fill_rect(albedo, u0, v0, u1, v0 + vh * 0.15, [0.65, 0.59, 0.49, 1.0])
        _fill_rect(albedo, u0, v1 - vh * 0.10, u1, v1, [0.65, 0.59, 0.49, 1.0])
        # Front open jacket showing cream ribbed crop top + subtle midriff/waistband edge
        _fill_rect(albedo, u0 + uw * 0.42, v0 + vh * 0.04, u0 + uw * 0.58, v1 - vh * 0.06, [0.94, 0.90, 0.84, 1.0])
        _fill_rect(albedo, u0 + uw * 0.412, v0 + vh * 0.04, u0 + uw * 0.422, v1 - vh * 0.06, [0.38, 0.35, 0.31, 1.0])
        _fill_rect(albedo, u0 + uw * 0.578, v0 + vh * 0.04, u0 + uw * 0.588, v1 - vh * 0.06, [0.38, 0.35, 0.31, 1.0])

        # SLEEVES: Khaki bomber sleeves
        u0, v0, u1, v1 = UV_REGIONS["sleeves"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.74, 0.68, 0.57, 1.0])
        _fill_rect(albedo, u0, v0, u1, v0 + 0.038, [0.63, 0.57, 0.47, 1.0])
        _fill_rect(albedo, u0 + 0.06, v0 + 0.11, u0 + 0.15, v0 + 0.17, [0.67, 0.61, 0.51, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.76)

        # BOTTOM: Dark charcoal cargo pants
        u0, v0, u1, v1 = UV_REGIONS["bottom"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.22, 0.23, 0.22, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.84)

        # SHOES: Chunky cream/beige urban sneakers
        u0, v0, u1, v1 = UV_REGIONS["shoes"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.85, 0.82, 0.76, 1.0])
        _fill_rect(albedo, u0, v0, u1, v0 + 0.06, [0.93, 0.91, 0.86, 1.0])
        _fill_rect(albedo, u0 + 0.04, v0 + 0.07, u0 + 0.24, v0 + 0.13, [0.70, 0.66, 0.59, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.64)

        # ACCENT: Matte black nylon sling bag (upper = matte black, center thin line = metal zip)
        u0, v0, u1, v1 = UV_REGIONS["accent"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.15, 0.16, 0.18, 1.0])
        _fill_rect(albedo, u0 + 0.02, v0 + 0.105, u1 - 0.02, v0 + 0.115, [0.42, 0.44, 0.48, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.44)

        # SOCKS / HEADPHONES: Brushed silver-grey headphones + charcoal ear pads
        u0, v0, u1, v1 = UV_REGIONS["socks"]
        _fill_rect(albedo, u0, v0, u1, v1, [0.78, 0.79, 0.82, 1.0])
        _fill_rect(albedo, u0, v0, u1, v0 + 0.08, [0.22, 0.22, 0.25, 1.0])
        _fill_rect(rough, u0, v0, u1, v1, 0.30)

    rng = np.random.default_rng(2008 if era == "2008" else 2026)
    height_map[:] = np.clip(height_map + (rng.random((H, W), dtype=np.float32) - 0.5) * 0.02, 0.0, 1.0)


def _height_to_normal(height_map, strength=1.3):
    gx = np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)
    gy = np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(height_map)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx / length * 0.5 + 0.5, ny / length * 0.5 + 0.5, nz / length * 0.5 + 0.5, np.ones_like(height_map)], axis=-1).astype(np.float32)


def build_character_material(era):
    os.makedirs(TEX_TMP_DIR, exist_ok=True)
    H = W = TEX_SIZE
    albedo = np.ones((H, W, 4), dtype=np.float32) * 0.5
    albedo[:, :, 3] = 1.0
    rough = np.ones((H, W), dtype=np.float32) * 0.72
    height_map = np.ones((H, W), dtype=np.float32) * 0.5

    _draw_anime_face(albedo, rough, height_map, era)
    _draw_hair_region(albedo, rough, height_map)
    _draw_clothing_regions(albedo, rough, height_map, era)
    normal = _height_to_normal(height_map, strength=1.35)
    rough_rgba = np.stack([rough, rough, rough, np.ones_like(rough)], axis=-1).astype(np.float32)

    def make_and_save_img(name, arr, colorspace="sRGB"):
        png_path = os.path.join(TEX_TMP_DIR, f"{name}.png")
        img = bpy.data.images.new(name, width=W, height=H, alpha=True)
        img.pixels.foreach_set(arr.ravel())
        img.update()
        img.filepath_raw = png_path
        img.file_format = 'PNG'
        img.save()
        bpy.data.images.remove(img)
        loaded = bpy.data.images.load(png_path)
        loaded.name = name
        loaded.colorspace_settings.name = colorspace
        loaded.pack()
        return loaded

    img_albedo = make_and_save_img(f"T_Protag_{era}_Albedo", albedo, "sRGB")
    img_rough = make_and_save_img(f"T_Protag_{era}_Roughness", rough_rgba, "Non-Color")
    img_normal = make_and_save_img(f"T_Protag_{era}_Normal", normal, "Non-Color")

    mat = bpy.data.materials.new(name=f"M_Protag_{era}")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    tex_a = nt.nodes.new("ShaderNodeTexImage")
    tex_a.image = img_albedo
    nt.links.new(tex_a.outputs["Color"], bsdf.inputs["Base Color"])

    tex_r = nt.nodes.new("ShaderNodeTexImage")
    tex_r.image = img_rough
    nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])

    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = img_normal
    norm_node = nt.nodes.new("ShaderNodeNormalMap")
    norm_node.inputs["Strength"].default_value = 0.22
    nt.links.new(tex_n.outputs["Color"], norm_node.inputs["Color"])
    nt.links.new(norm_node.outputs["Normal"], bsdf.inputs["Normal"])

    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.20
    return mat


# ==============================================================================
# 几何原语（接缝无串色 UV 展开 + 严格流形闭壳）
# ==============================================================================
def add_loft_part(bm, uv_layer, rings, region_key, uv_mode="cyl", cap_bottom=True, cap_top=True,
                  bone_tag_fn=None, tags_list=None, face_span=None, uv_sub=(0.04, 0.04, 0.96, 0.96)):
    """uv_mode:
      - 'cyl'   : 标准环向展开（si=0 起于 +Y 正后方，si=segs/2 位于 -Y 正前方 -> u=0.5 严格居中于正面，绝无背后拉伸条纹！）
      - 'front' : 等同于上面已对齐正面的单调环向展开
      - 'face'  : 正脸平面投影
    """
    u0, v0, u1, v1 = UV_REGIONS[region_key]
    su0, sv0, su1, sv1 = uv_sub
    ru0 = u0 + (u1 - u0) * su0
    ru1 = u0 + (u1 - u0) * su1
    rv0 = v0 + (v1 - v0) * sv0
    rv1 = v0 + (v1 - v0) * sv1
    uw, vh = ru1 - ru0, rv1 - rv0

    segs = rings[0][3]
    ring_verts = []
    for ri, rinfo in enumerate(rings):
        center, rx, ry, _, rot_x, rot_y, deform = rinfo
        rot_m = Euler((rot_x, rot_y, 0.0), 'XYZ').to_matrix()
        verts = []
        for si in range(segs):
            # Start at +Y (pi/2, back center) and wind counterclockwise:
            # si=0 -> +Y (back), si=segs/4 -> -X (left), si=segs/2 -> -Y (front center, u=0.50!), si=3*segs/4 -> +X (right)
            ang = math.pi * 0.5 + 2.0 * math.pi * si / segs
            p = Vector((rx * math.cos(ang), ry * math.sin(ang), 0.0))
            if deform is not None:
                p = deform(p, ang, ri)
            wp = center + rot_m @ p
            v = bm.verts.new(wp)
            verts.append(v)
            if tags_list is not None:
                tags_list.append(bone_tag_fn(wp, ri) if bone_tag_fn else None)
        ring_verts.append(verts)

    n_rings = len(ring_verts)
    for ri in range(n_rings - 1):
        r0 = ring_verts[ri]
        r1 = ring_verts[ri + 1]
        tv0 = ri / max(1, n_rings - 1)
        tv1 = (ri + 1) / max(1, n_rings - 1)
        for si in range(segs):
            sn = (si + 1) % segs
            v_a, v_b, v_c, v_d = r0[si], r0[sn], r1[sn], r1[si]
            # Monotonic U across EVERY quad (including final seam quad si=segs-1 -> sn=0 uses 1.0 instead of 0.0!)
            fu_l = si / float(segs)
            fu_r = (si + 1) / float(segs)
            try:
                f = bm.faces.new((v_a, v_b, v_c, v_d))
                f.smooth = True
                for l_idx, loop in enumerate(f.loops):
                    co = loop.vert.co
                    if uv_mode == "face":
                        zmin, zmax, half_w = face_span
                        if co.y < 0.015:
                            fu = 0.5 + co.x / (2.0 * half_w)
                            fv = (co.z - zmin) / max(0.01, zmax - zmin)
                        else:
                            fu, fv = 0.04, 0.04
                        loop[uv_layer].uv = (ru0 + uw * max(0.02, min(0.98, fu)), rv0 + vh * max(0.02, min(0.98, fv)))
                    else:
                        fu = fu_l if l_idx in (0, 3) else fu_r
                        fv = tv0 if l_idx in (0, 1) else tv1
                        loop[uv_layer].uv = (ru0 + uw * fu, rv0 + vh * fv)
            except ValueError:
                pass

    if cap_bottom:
        c_pos = sum((v.co for v in ring_verts[0]), Vector()) / segs
        vc = bm.verts.new(c_pos)
        if tags_list is not None:
            tags_list.append(bone_tag_fn(c_pos, 0) if bone_tag_fn else None)
        for si in range(segs):
            sn = (si + 1) % segs
            f = bm.faces.new((vc, ring_verts[0][sn], ring_verts[0][si]))
            f.smooth = True
            for loop in f.loops:
                loop[uv_layer].uv = (ru0 + uw * 0.04, rv0 + vh * 0.04)

    if cap_top:
        c_pos = sum((v.co for v in ring_verts[-1]), Vector()) / segs
        vc = bm.verts.new(c_pos)
        if tags_list is not None:
            tags_list.append(bone_tag_fn(c_pos, n_rings - 1) if bone_tag_fn else None)
        for si in range(segs):
            sn = (si + 1) % segs
            f = bm.faces.new((vc, ring_verts[-1][si], ring_verts[-1][sn]))
            f.smooth = True
            for loop in f.loops:
                loop[uv_layer].uv = (ru0 + uw * 0.04, rv0 + vh * 0.96)


def add_hair_lock(bm, uv_layer, points, widths, thicknesses, region_key="hair", tags_list=None, ref_dir=None, tag_name="Head", uv_sub=(0.04, 0.04, 0.96, 0.96)):
    segs = 6
    rings = []
    n = len(points)
    for i in range(n):
        p = Vector(points[i])
        if i == 0:
            tangent = (Vector(points[1]) - p).normalized()
        elif i == n - 1:
            tangent = (p - Vector(points[i - 1])).normalized()
        else:
            tangent = (Vector(points[i + 1]) - Vector(points[i - 1])).normalized()

        ref = Vector(ref_dir).normalized() if ref_dir is not None else (Vector((0, -1, 0)) if abs(tangent.y) < 0.85 else Vector((0, 0, 1)))
        if abs(tangent.dot(ref)) > 0.95:
            ref = Vector((1, 0, 0))
        side_v = tangent.cross(ref).normalized()
        norm_v = side_v.cross(tangent).normalized()

        w = max(0.002, widths[i])
        t = max(0.002, thicknesses[i])
        verts = []
        for si in range(segs):
            ang = 2.0 * math.pi * si / segs
            v = bm.verts.new(p + side_v * (w * math.cos(ang)) + norm_v * (t * math.sin(ang)))
            verts.append(v)
            if tags_list is not None:
                tags_list.append(tag_name)
        rings.append(verts)

    u0, v0, u1, v1 = UV_REGIONS[region_key]
    su0, sv0, su1, sv1 = uv_sub
    ru0, ru1 = u0 + (u1 - u0) * su0, u0 + (u1 - u0) * su1
    rv0, rv1 = v0 + (v1 - v0) * sv0, v0 + (v1 - v0) * sv1
    uw, vh = ru1 - ru0, rv1 - rv0

    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        tv0 = 0.96 - 0.92 * (i / max(1, n - 1))
        tv1 = 0.96 - 0.92 * ((i + 1) / max(1, n - 1))
        for si in range(segs):
            sn = (si + 1) % segs
            f = bm.faces.new((r0[si], r0[sn], r1[sn], r1[si]))
            f.smooth = True
            for l_idx, loop in enumerate(f.loops):
                fu = (si / segs) if l_idx in (0, 3) else ((si + 1) / segs)
                fv = tv0 if l_idx in (0, 1) else tv1
                loop[uv_layer].uv = (ru0 + uw * fu, rv0 + vh * fv)

    for end_idx, rev in [(0, True), (-1, False)]:
        ring = rings[end_idx]
        cp = sum((v.co for v in ring), Vector()) / segs
        vc = bm.verts.new(cp)
        if tags_list is not None:
            tags_list.append(tag_name)
        tv = 0.95 if end_idx == 0 else 0.05
        for si in range(segs):
            sn = (si + 1) % segs
            tri = (vc, ring[sn], ring[si]) if rev else (vc, ring[si], ring[sn])
            f = bm.faces.new(tri)
            f.smooth = True
            for loop in f.loops:
                loop[uv_layer].uv = (ru0 + uw * 0.5, rv0 + vh * tv)


def add_closed_box(bm, uv_layer, center, size, rot_euler, region_key, tag, tags_list, uv_bias=(0.5, 0.5)):
    mat = Matrix.Translation(center) @ Euler(rot_euler, 'XYZ').to_matrix().to_4x4()
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    sx, sy, sz = size
    for v in verts:
        v.co = mat @ Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz))
        tags_list.append(tag)
    u0, v0, u1, v1 = UV_REGIONS[region_key]
    uw, vh = u1 - u0, v1 - v0
    vset = set(verts)
    for f in bm.faces:
        if all(v in vset for v in f.verts):
            f.smooth = False
            for idx, loop in enumerate(f.loops):
                lu = 0.15 if idx in (0, 3) else 0.85
                lv = 0.15 if idx in (0, 1) else 0.85
                loop[uv_layer].uv = (u0 + uw * (lu * 0.25 + uv_bias[0] * 0.75), v0 + vh * (lv * 0.25 + uv_bias[1] * 0.75))


# ==============================================================================
# 构建头部 SM_Char_Head
# ==============================================================================
def build_head_mesh(era, prof, mat):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    tags = []

    H = prof["height"]
    hs = prof["head_scale"]
    head_r = 0.105 * hs
    # Keep crown + ahoge right at target H (~1.38m / 1.68m)
    head_cz = H - head_r * 1.48
    chin_z = head_cz - head_r * 1.00
    crown_z = head_cz + head_r * 0.96

    def face_deform(p, ang, ri):
        if p.y < 0:
            p.y *= 0.88
        if ri <= 1 and p.y < 0:
            p.y *= 1.08
        return p

    head_rings = [
        (Vector((0, -0.008 * hs, chin_z)),                 0.025 * hs, 0.024 * hs, 20, 0, 0, face_deform),
        (Vector((0, -0.008 * hs, chin_z + 0.026 * hs)),    0.066 * hs, 0.064 * hs, 20, 0, 0, face_deform),
        (Vector((0, -0.005 * hs, chin_z + 0.062 * hs)),    0.094 * hs, 0.092 * hs, 20, 0, 0, face_deform),
        (Vector((0,  0.000,      head_cz)),                0.103 * hs, 0.105 * hs, 20, 0, 0, face_deform),
        (Vector((0,  0.004 * hs, head_cz + 0.048 * hs)),   0.101 * hs, 0.105 * hs, 20, 0, 0, face_deform),
        (Vector((0,  0.005 * hs, head_cz + 0.082 * hs)),   0.078 * hs, 0.082 * hs, 20, 0, 0, face_deform),
        (Vector((0,  0.004 * hs, crown_z)),                0.030 * hs, 0.032 * hs, 20, 0, 0, face_deform),
    ]
    # Tighter face_span half_w=0.092*hs makes anime eyes fill the face with adorable proportions!
    add_loft_part(bm, uv_layer, head_rings, "face", uv_mode="face",
                  bone_tag_fn=lambda p, ri: "Head", tags_list=tags,
                  face_span=(chin_z, crown_z, 0.092 * hs))

    def hair_dome_deform(p, ang, ri):
        if p.y < 0 and ri <= 2:
            p.y = max(p.y, -0.015 * hs)
        elif p.y < 0 and ri == 3:
            p.y *= 0.88
        return p

    dome_rings = [
        (Vector((0,  0.024 * hs, chin_z + 0.005 * hs)),    0.094 * hs, 0.078 * hs, 20, 0, 0, hair_dome_deform),
        (Vector((0,  0.020 * hs, head_cz - 0.032 * hs)),   0.118 * hs, 0.106 * hs, 20, 0, 0, hair_dome_deform),
        (Vector((0,  0.013 * hs, head_cz + 0.018 * hs)),   0.123 * hs, 0.120 * hs, 20, 0, 0, hair_dome_deform),
        (Vector((0,  0.007 * hs, head_cz + 0.068 * hs)),   0.114 * hs, 0.118 * hs, 20, 0, 0, hair_dome_deform),
        (Vector((0,  0.004 * hs, crown_z + 0.010 * hs)),   0.080 * hs, 0.084 * hs, 20, 0, 0, hair_dome_deform),
        (Vector((0,  0.002 * hs, crown_z + 0.022 * hs)),   0.022 * hs, 0.024 * hs, 20, 0, 0, hair_dome_deform),
    ]
    add_loft_part(bm, uv_layer, dome_rings, "hair", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Head", tags_list=tags)

    # Layered feathered front bangs
    bang_specs = [
        (-0.082, -0.070, 0.024, 0.007, 0.018),
        (-0.056, -0.095, 0.024, 0.007, 0.006),
        (-0.026, -0.105, 0.022, 0.006, 0.012),
        ( 0.000, -0.108, 0.020, 0.006, 0.016),
        ( 0.026, -0.105, 0.022, 0.006, 0.010),
        ( 0.056, -0.095, 0.024, 0.007, 0.006),
        ( 0.082, -0.070, 0.024, 0.007, 0.018),
    ]
    for bx, by, bw, bt, tip_dz in bang_specs:
        pts = [
            (bx * 0.45 * hs, -0.018 * hs, crown_z + 0.015 * hs),
            (bx * 0.85 * hs, by * 0.86 * hs, head_cz + 0.068 * hs),
            (bx * 0.99 * hs, by * 1.03 * hs, head_cz + 0.034 * hs),
            (bx * 0.96 * hs, by * 0.99 * hs, head_cz + tip_dz * hs),
        ]
        add_hair_lock(bm, uv_layer, pts,
                      [bw*0.9*hs, bw*1.05*hs, bw*0.72*hs, 0.003*hs],
                      [bt*hs, bt*hs, bt*0.75*hs, 0.002*hs], "hair", tags, ref_dir=(0, -1, 0))

    # Signature ear-like flared side hair wings (rose-pink tips!)
    for side in (-1.0, 1.0):
        pts_e1 = [
            (side * 0.072 * hs,  0.006 * hs, head_cz + 0.066 * hs),
            (side * 0.132 * hs, -0.004 * hs, head_cz + 0.044 * hs),
            (side * 0.184 * hs, -0.008 * hs, head_cz + 0.022 * hs),
            (side * 0.214 * hs, -0.004 * hs, head_cz + 0.008 * hs),
        ]
        add_hair_lock(bm, uv_layer, pts_e1,
                      [0.030*hs, 0.038*hs, 0.024*hs, 0.003*hs],
                      [0.014*hs, 0.015*hs, 0.010*hs, 0.003*hs], "hair", tags, ref_dir=(0, -1, 0))

        pts_e2 = [
            (side * 0.084 * hs,  0.014 * hs, head_cz + 0.028 * hs),
            (side * 0.136 * hs,  0.004 * hs, head_cz + 0.000 * hs),
            (side * 0.168 * hs, -0.002 * hs, head_cz - 0.028 * hs),
            (side * 0.180 * hs,  0.004 * hs, head_cz - 0.052 * hs),
        ]
        add_hair_lock(bm, uv_layer, pts_e2,
                      [0.026*hs, 0.028*hs, 0.018*hs, 0.003*hs],
                      [0.012*hs, 0.013*hs, 0.009*hs, 0.003*hs], "hair", tags, ref_dir=(0, -1, 0))

        pts_ch = [
            (side * 0.094 * hs, -0.034 * hs, head_cz + 0.042 * hs),
            (side * 0.102 * hs, -0.048 * hs, head_cz - 0.012 * hs),
            (side * 0.086 * hs, -0.044 * hs, chin_z - 0.005 * hs),
            (side * 0.066 * hs, -0.034 * hs, chin_z - 0.038 * hs),
        ]
        add_hair_lock(bm, uv_layer, pts_ch,
                      [0.018*hs, 0.020*hs, 0.015*hs, 0.003*hs],
                      [0.008*hs, 0.009*hs, 0.007*hs, 0.002*hs], "hair", tags, ref_dir=(side, -0.4, 0))

    # Rich layered back bob locks
    for i in range(9):
        ang = math.radians(-76 + i * 19)
        sx, cy_b = math.sin(ang), math.cos(ang)
        r_mid = 0.121 * hs
        pts_b = [
            (sx * 0.060 * hs, cy_b * 0.060 * hs, crown_z + 0.004 * hs),
            (sx * r_mid,      cy_b * r_mid,      head_cz + 0.016 * hs),
            (sx * r_mid * 1.05, cy_b * r_mid * 1.06, chin_z + 0.008 * hs),
            (sx * r_mid * 0.94, cy_b * r_mid * 0.95, chin_z - 0.042 * hs),
        ]
        add_hair_lock(bm, uv_layer, pts_b,
                      [0.024*hs, 0.032*hs, 0.026*hs, 0.004*hs],
                      [0.012*hs, 0.013*hs, 0.009*hs, 0.003*hs], "hair", tags, ref_dir=(sx, cy_b, 0))

    # Crown ahoge
    add_hair_lock(bm, uv_layer, [
        (0.0, 0.004 * hs, crown_z + 0.016 * hs),
        (0.012 * hs, -0.004 * hs, crown_z + 0.048 * hs),
        (0.028 * hs, -0.010 * hs, crown_z + 0.056 * hs),
        (0.042 * hs, -0.006 * hs, crown_z + 0.044 * hs),
    ], [0.008*hs, 0.007*hs, 0.005*hs, 0.002*hs], [0.005*hs, 0.005*hs, 0.003*hs, 0.002*hs], "hair", tags)

    if era == "2008":
        add_closed_box(bm, uv_layer, Vector((0.072 * hs, -0.090 * hs, head_cz + 0.052 * hs)),
                       (0.028 * hs, 0.006 * hs, 0.007 * hs), (0.0, 0.25, -0.45), "shoes", "Head", tags, uv_bias=(0.72, 0.50))
        add_closed_box(bm, uv_layer, Vector((0.080 * hs, -0.084 * hs, head_cz + 0.038 * hs)),
                       (0.028 * hs, 0.006 * hs, 0.007 * hs), (0.0, 0.25, -0.45), "shoes", "Head", tags, uv_bias=(0.25, 0.50))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(f"SM_Char_{era}_Head_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.update()

    obj = bpy.data.objects.new("SM_Char_Head", mesh)
    link_to_collection(obj)
    return obj, tags, {"head_cz": head_cz, "chin_z": chin_z, "crown_z": crown_z}


# ==============================================================================
# 构建身体与穿搭 SM_Char_Body（柔滑斜肩 + 干净腰线 + 枕形斜挎包 + 圆筒耳机）
# ==============================================================================
def build_body_mesh(era, prof, mat, head_info):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    tags = []

    chin_z = head_info["chin_z"]
    neck_top = chin_z + 0.014
    neck_bot = chin_z - (0.048 if era == "2008" else 0.062)
    hip_z = prof["leg_len"]
    waist_z = hip_z + (neck_bot - hip_z) * 0.42
    chest_z = hip_z + (neck_bot - hip_z) * 0.78
    sh_x = prof["shoulder_half"]
    sh_z = neck_bot - 0.030
    hip_x = prof["hip_half"] * 0.52

    # 1) Neck
    add_loft_part(bm, uv_layer, [
        (Vector((0, 0.003, neck_bot - 0.018)), 0.042, 0.040, 14, 0, 0, None),
        (Vector((0, 0.002, (neck_bot + neck_top) * 0.5)), 0.034, 0.034, 14, 0, 0, None),
        (Vector((0, 0.000, neck_top)), 0.037, 0.037, 14, 0, 0, None),
    ], "skin", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Neck", tags_list=tags)

    # 2) Torso + Pelvis + Accessories
    if era == "2008":
        # Oversized black graphic tee (soft sloping shoulder curve + clean hem covering shorts waist!)
        torso_rings = [
            (Vector((0, 0.000, hip_z + 0.002)),    prof["hip_half"] * 1.14, 0.092, 20, 0, 0, None),
            (Vector((0, 0.000, hip_z + 0.055)),    prof["waist_rx"] * 1.12, 0.084, 20, 0, 0, None),
            (Vector((0, 0.000, waist_z)),          prof["waist_rx"] * 1.10, 0.082, 20, 0, 0, None),
            (Vector((0, -0.004, chest_z)),         prof["chest_rx"] * 1.12, 0.086, 20, 0, 0, None),
            (Vector((0, 0.000, sh_z)),             prof["shoulder_half"] * 1.02, 0.072, 20, 0, 0, None),
            (Vector((0, 0.001, neck_bot - 0.010)), prof["shoulder_half"] * 0.78, 0.062, 20, 0, 0, None),
            (Vector((0, 0.002, neck_bot + 0.006)), 0.052, 0.050, 20, 0, 0, None),
        ]
        add_loft_part(bm, uv_layer, torso_rings, "top", uv_mode="front",
                      bone_tag_fn=lambda p, ri: "Hips" if ri == 0 else ("Spine" if ri <= 2 else "Chest"), tags_list=tags)

        # Connected cargo-shorts pelvis seat (tucked cleanly inside tee hem!)
        add_loft_part(bm, uv_layer, [
            (Vector((0, 0.000, hip_z - 0.072)), prof["hip_half"] * 1.02, 0.084, 18, 0, 0, None),
            (Vector((0, 0.000, hip_z - 0.022)), prof["hip_half"] * 1.08, 0.088, 18, 0, 0, None),
            (Vector((0, 0.000, hip_z + 0.028)), prof["hip_half"] * 1.04, 0.084, 18, 0, 0, None),
        ], "bottom", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Hips", tags_list=tags, uv_sub=(0.04, 0.04, 0.30, 0.96))

        # Black choker (upper black band of accent)
        add_loft_part(bm, uv_layer, [
            (Vector((0, 0.002, (neck_bot + neck_top)*0.5 - 0.009)), 0.040, 0.040, 14, 0, 0, None),
            (Vector((0, 0.002, (neck_bot + neck_top)*0.5 + 0.007)), 0.040, 0.040, 14, 0, 0, None),
        ], "accent", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Neck", tags_list=tags, uv_sub=(0.05, 0.62, 0.95, 0.95))

        # Double criss-cross studded black belts (strictly upper studded band of accent!)
        for tilt in (-0.11, 0.11):
            add_loft_part(bm, uv_layer, [
                (Vector((0, 0.000, hip_z - 0.002)), prof["hip_half"] * 1.18, 0.096, 18, 0.0, tilt, None),
                (Vector((0, 0.000, hip_z + 0.026)), prof["hip_half"] * 1.17, 0.095, 18, 0.0, tilt, None),
            ], "accent", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Hips", tags_list=tags, uv_sub=(0.05, 0.58, 0.95, 0.96))

        # Red tartan hanging hip straps (strictly lower red plaid band of accent!)
        for side in (-1.0, 1.0):
            add_hair_lock(bm, uv_layer, [
                (side * prof["hip_half"] * 1.12, -0.025, hip_z + 0.005),
                (side * prof["hip_half"] * 1.22, -0.015, hip_z - 0.075),
                (side * prof["hip_half"] * 1.16,  0.015, hip_z - 0.155),
            ], [0.018, 0.020, 0.016], [0.007, 0.007, 0.006], "accent", tags,
                ref_dir=(side, 0, 0), tag_name="Hips", uv_sub=(0.05, 0.05, 0.95, 0.42))
    else:
        # 2026 Cropped khaki bomber jacket (cleanly wider at hem so zero Z-fighting/jagged edge with pants!)
        torso_rings = [
            (Vector((0, 0.000, hip_z + 0.052)),    prof["waist_rx"] * 1.16, 0.096, 20, 0, 0, None),
            (Vector((0, 0.000, waist_z + 0.02)),   prof["waist_rx"] * 1.26, 0.106, 20, 0, 0, None),
            (Vector((0, -0.005, chest_z - 0.02)),  prof["chest_rx"] * 1.26, 0.112, 20, 0, 0, None),
            (Vector((0, -0.003, chest_z + 0.05)),  prof["chest_rx"] * 1.18, 0.104, 20, 0, 0, None),
            (Vector((0, 0.000, sh_z)),             prof["shoulder_half"] * 1.00, 0.084, 20, 0, 0, None),
            (Vector((0, 0.001, neck_bot - 0.012)), prof["shoulder_half"] * 0.76, 0.070, 20, 0, 0, None),
            (Vector((0, 0.002, neck_bot + 0.008)), 0.058, 0.056, 20, 0, 0, None),
        ]
        add_loft_part(bm, uv_layer, torso_rings, "top", uv_mode="front",
                      bone_tag_fn=lambda p, ri: "Spine" if ri <= 1 else "Chest", tags_list=tags)

        # High-waisted dark cargo pelvis (narrower waist tucked cleanly INSIDE bomber hem!)
        add_loft_part(bm, uv_layer, [
            (Vector((0, 0.000, hip_z - 0.072)), prof["hip_half"] * 1.04, 0.088, 18, 0, 0, None),
            (Vector((0, 0.000, hip_z - 0.005)), prof["hip_half"] * 1.08, 0.092, 18, 0, 0, None),
            (Vector((0, 0.000, hip_z + 0.068)), prof["waist_rx"] * 1.02, 0.084, 18, 0, 0, None),
        ], "bottom", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Hips", tags_list=tags)

        # Over-ear rounded silver headphones resting around neck!
        for side in (-1.0, 1.0):
            # Rounded cylindrical earcup
            add_loft_part(bm, uv_layer, [
                (Vector((side * 0.052, -0.044, neck_bot + 0.014)), 0.022, 0.030, 12, 0.18, side * 0.35, None),
                (Vector((side * 0.068, -0.040, neck_bot + 0.016)), 0.032, 0.036, 12, 0.18, side * 0.35, None),
                (Vector((side * 0.080, -0.036, neck_bot + 0.018)), 0.026, 0.030, 12, 0.18, side * 0.35, None),
            ], "socks", uv_mode="cyl", bone_tag_fn=lambda p, ri: "Chest", tags_list=tags)
        # Smooth curved neckband connecting earcups behind neck
        add_hair_lock(bm, uv_layer, [
            (-0.064, -0.036, neck_bot + 0.022),
            (-0.058,  0.032, neck_bot + 0.026),
            ( 0.000,  0.058, neck_bot + 0.028),
            ( 0.058,  0.032, neck_bot + 0.026),
            ( 0.064, -0.036, neck_bot + 0.022),
        ], [0.010, 0.011, 0.012, 0.011, 0.010], [0.006, 0.006, 0.007, 0.006, 0.006],
            "socks", tags, ref_dir=(0, 0, 1), tag_name="Chest", uv_sub=(0.10, 0.55, 0.90, 0.95))

        # Sleek pillow-curved crossbody sling bag + continuous diagonal strap!
        # Strap wrapping smoothly over right shoulder -> across front chest -> left waist -> around back!
        strap_pts = [
            ( 0.064, -0.048, sh_z + 0.026),
            ( 0.064,  0.048, sh_z + 0.026),
            ( 0.040,  0.114, chest_z - 0.010),
            (-0.045,  0.116, waist_z + 0.055),
            (-0.118,  0.030, waist_z + 0.005),
            (-0.114, -0.045, waist_z + 0.005),
            (-0.035, -0.114, waist_z + 0.065),
            ( 0.038, -0.108, chest_z + 0.005),
            ( 0.064, -0.048, sh_z + 0.026),
        ]
        add_hair_lock(bm, uv_layer, strap_pts,
                      [0.015]*len(strap_pts), [0.005]*len(strap_pts),
                      "accent", tags, ref_dir=(0, 0, 1), tag_name="Chest", uv_sub=(0.05, 0.05, 0.95, 0.45))

        # Rounded front crossbody pouch (sleek contoured sling bag on front chest!)
        add_hair_lock(bm, uv_layer, [
            ( 0.032, -0.116, waist_z + 0.115),
            (-0.015, -0.124, waist_z + 0.072),
            (-0.065, -0.116, waist_z + 0.030),
        ], [0.032, 0.048, 0.032], [0.020, 0.030, 0.020],
            "accent", tags, ref_dir=(0, -1, 0), tag_name="Chest", uv_sub=(0.05, 0.05, 0.95, 0.95))

        # Rounded back sling pouch (matches reference right-most back view!)
        add_hair_lock(bm, uv_layer, [
            ( 0.042,  0.116, waist_z + 0.105),
            (-0.012,  0.126, waist_z + 0.062),
            (-0.068,  0.115, waist_z + 0.022),
        ], [0.034, 0.052, 0.034], [0.022, 0.032, 0.022],
            "accent", tags, ref_dir=(0, 1, 0), tag_name="Chest", uv_sub=(0.05, 0.05, 0.95, 0.95))

    # 3) Arms with SMOOTH ROUNDED DELTOID SHOULDERS (zero boxy square corners!)
    arm_len = prof["arm_len"]
    upper_arm = arm_len * 0.48
    lower_arm = arm_len * 0.52
    a_ang = math.radians(14.0)

    for side, s_lbl in [(-1.0, "L"), (1.0, "R")]:
        p_socket = Vector((side * (sh_x - 0.032), 0.002, sh_z + 0.008))
        p_deltoid = Vector((side * (sh_x - 0.005), 0.002, sh_z - 0.002))
        p_sh = Vector((side * (sh_x + 0.010), 0.002, sh_z - 0.022))
        arm_dir = Vector((side * math.sin(a_ang), 0.0, -math.cos(a_ang))).normalized()
        p_mid_u = p_sh + arm_dir * (upper_arm * 0.55)
        p_elbow = p_sh + arm_dir * upper_arm
        p_wrist = p_elbow + arm_dir * lower_arm
        p_hand = p_wrist + arm_dir * (0.072 if era == "2008" else 0.088)
        ry_arm = -side * a_ang

        if era == "2008":
            r_sh = 0.040
            # Solid black short tee sleeve (mapped strictly to pure-black corner of "top" UV!)
            add_loft_part(bm, uv_layer, [
                (p_socket,  r_sh * 0.65, r_sh * 0.72, 12, 0, ry_arm * 0.2, None),
                (p_deltoid, r_sh * 0.96, r_sh * 0.96, 12, 0, ry_arm * 0.6, None),
                (p_sh,      r_sh * 1.02, r_sh * 1.00, 12, 0, ry_arm, None),
                (p_mid_u,   r_sh * 0.96, r_sh * 0.96, 12, 0, ry_arm, None),
                (p_elbow - arm_dir * 0.012, r_sh * 1.00, r_sh * 1.00, 12, 0, ry_arm, None),
            ], "top", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: "Chest" if ri <= 1 else f"UpperArm.{sl}",
                tags_list=tags, uv_sub=(0.02, 0.04, 0.14, 0.30))

            r_sl = 0.028
            add_loft_part(bm, uv_layer, [
                (p_mid_u, r_sl * 1.04, r_sl * 1.04, 12, 0, ry_arm, None),
                (p_elbow, r_sl * 0.96, r_sl * 0.96, 12, 0, ry_arm, None),
                (p_elbow + arm_dir * (lower_arm * 0.5), r_sl * 0.88, r_sl * 0.88, 12, 0, ry_arm, None),
                (p_wrist, r_sl * 0.80, r_sl * 0.80, 12, 0, ry_arm, None),
            ], "sleeves", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"UpperArm.{sl}" if ri == 0 else f"LowerArm.{sl}", tags_list=tags)

            add_loft_part(bm, uv_layer, [
                (p_wrist - arm_dir * 0.036, 0.031, 0.031, 10, 0, ry_arm, None),
                (p_wrist + arm_dir * 0.004, 0.031, 0.031, 10, 0, ry_arm, None),
            ], "shoes", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"LowerArm.{sl}", tags_list=tags)
        else:
            r_b = 0.052
            add_loft_part(bm, uv_layer, [
                (p_socket,  r_b * 0.65, r_b * 0.72, 12, 0, ry_arm * 0.2, None),
                (p_deltoid, r_b * 0.94, r_b * 0.94, 12, 0, ry_arm * 0.6, None),
                (p_sh,      r_b * 1.04, r_b * 1.02, 12, 0, ry_arm, None),
                (p_mid_u,   r_b * 1.08, r_b * 1.06, 12, 0, ry_arm, None),
                (p_elbow,   r_b * 1.02, r_b * 1.02, 12, 0, ry_arm, None),
                (p_elbow + arm_dir * (lower_arm * 0.65), r_b * 0.90, r_b * 0.90, 12, 0, ry_arm, None),
                (p_wrist,   r_b * 0.56, r_b * 0.56, 12, 0, ry_arm, None),
            ], "sleeves", uv_mode="cyl",
                bone_tag_fn=lambda p, ri, sl=s_lbl: "Chest" if ri <= 1 else (f"UpperArm.{sl}" if ri <= 3 else f"LowerArm.{sl}"), tags_list=tags)
            if s_lbl == "L":
                add_closed_box(bm, uv_layer, p_wrist + arm_dir * 0.004, (0.042, 0.042, 0.020),
                               (0, ry_arm, 0), "accent", "LowerArm.L", tags, uv_bias=(0.5, 0.2))

        r_h = 0.024 if era == "2008" else 0.026
        add_loft_part(bm, uv_layer, [
            (p_wrist, r_h * 0.85, r_h * 0.72, 10, 0, ry_arm, None),
            (p_wrist + arm_dir * 0.034, r_h * 1.05, r_h * 0.70, 10, 0, ry_arm, None),
            (p_hand, r_h * 0.55, r_h * 0.42, 10, 0, ry_arm, None),
        ], "skin", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"Hand.{sl}", tags_list=tags)

    # 4) Legs & Chunky Sneakers (thigh top smoothly tucked into pelvis, zero hip ledges!)
    ankle_z = 0.076 if era == "2008" else 0.090
    knee_z = ankle_z + (hip_z - ankle_z) * 0.49

    def sneaker_deform(p, ang, ri):
        if p.y < 0:
            p.y *= 1.15
        return p

    for side, s_lbl in [(-1.0, "L"), (1.0, "R")]:
        lx = side * hip_x
        if era == "2008":
            shorts_bot = knee_z - 0.022
            add_loft_part(bm, uv_layer, [
                (Vector((lx, 0, shorts_bot)),              0.066, 0.068, 14, 0, 0, None),
                (Vector((lx, 0, (shorts_bot + hip_z)*0.5)), 0.068, 0.070, 14, 0, 0, None),
                (Vector((lx, 0, hip_z - 0.020)),           0.066, 0.068, 14, 0, 0, None),
                (Vector((lx * 0.85, 0, hip_z + 0.012)),    0.056, 0.060, 14, 0, 0, None),
            ], "bottom", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"UpperLeg.{sl}", tags_list=tags)

            sock_top = ankle_z + (knee_z - ankle_z) * 0.68
            add_loft_part(bm, uv_layer, [
                (Vector((lx, 0, sock_top - 0.02)), 0.036, 0.038, 12, 0, 0, None),
                (Vector((lx, 0, knee_z + 0.02)),   0.042, 0.044, 12, 0, 0, None),
            ], "skin", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"LowerLeg.{sl}", tags_list=tags)

            add_loft_part(bm, uv_layer, [
                (Vector((lx, 0, ankle_z - 0.006)),          0.054, 0.056, 14, 0, 0, None),
                (Vector((lx, 0, (ankle_z + sock_top)*0.5)), 0.048, 0.050, 14, 0, 0, None),
                (Vector((lx, 0, sock_top)),                 0.042, 0.044, 14, 0, 0, None),
            ], "socks", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"LowerLeg.{sl}", tags_list=tags)
        else:
            # 2026 Relaxed cargo pants flowing seamlessly out of pelvis!
            add_loft_part(bm, uv_layer, [
                (Vector((lx, 0, ankle_z - 0.006)),          0.060, 0.064, 14, 0, 0, None),
                (Vector((lx, 0, (ankle_z + knee_z)*0.5)),   0.068, 0.072, 14, 0, 0, None),
                (Vector((lx, 0, knee_z)),                   0.072, 0.076, 14, 0, 0, None),
                (Vector((lx, 0, (knee_z + hip_z)*0.5)),     0.074, 0.078, 14, 0, 0, None),
                (Vector((lx * 0.92, 0, hip_z - 0.015)),     0.070, 0.074, 14, 0, 0, None),
                (Vector((lx * 0.80, 0, hip_z + 0.015)),     0.058, 0.064, 14, 0, 0, None),
            ], "bottom", uv_mode="cyl",
                bone_tag_fn=lambda p, ri, sl=s_lbl: f"LowerLeg.{sl}" if ri <= 1 else f"UpperLeg.{sl}", tags_list=tags)

            add_closed_box(bm, uv_layer, Vector((lx + side * 0.070, 0.0, (knee_z + hip_z) * 0.48)),
                           (0.022, 0.086, 0.140), (0, 0, 0), "bottom", f"UpperLeg.{s_lbl}", tags)

        shoe_w = 0.052 if era == "2008" else 0.056
        shoe_l = 0.098 if era == "2008" else 0.114
        add_loft_part(bm, uv_layer, [
            (Vector((lx, -0.032, 0.000)),           shoe_w * 0.98, shoe_l * 0.98, 14, 0, 0, sneaker_deform),
            (Vector((lx, -0.034, ankle_z * 0.34)),  shoe_w * 1.04, shoe_l * 1.02, 14, 0, 0, sneaker_deform),
            (Vector((lx, -0.022, ankle_z * 0.72)),  shoe_w * 0.88, shoe_l * 0.78, 14, 0, 0, None),
            (Vector((lx, -0.004, ankle_z + 0.008)), shoe_w * 0.76, shoe_l * 0.56, 14, 0, 0, None),
        ], "shoes", uv_mode="cyl", bone_tag_fn=lambda p, ri, sl=s_lbl: f"Foot.{sl}", tags_list=tags)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(f"SM_Char_{era}_Body_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.update()

    obj = bpy.data.objects.new("SM_Char_Body", mesh)
    link_to_collection(obj)

    joints = {
        "hip_z": hip_z,
        "waist_z": waist_z,
        "chest_z": chest_z,
        "neck_bot": neck_bot,
        "neck_top": neck_top,
        "head_cz": head_info["head_cz"],
        "crown_z": head_info["crown_z"],
        "sh_x": sh_x,
        "sh_z": sh_z,
        "hip_x": hip_x,
        "knee_z": knee_z,
        "ankle_z": ankle_z,
        "upper_arm": upper_arm,
        "lower_arm": lower_arm,
        "a_ang": a_ang,
    }
    return obj, tags, joints


# ==============================================================================
# 骨架、权重、6 套动画、诊断与导出（沿用已验证零错管线）
# ==============================================================================
def build_armature(era, joints):
    arm_data = bpy.data.armatures.new(f"SK_Protag_{era}_Data")
    arm_obj = bpy.data.objects.new("Armature", arm_data)
    link_to_collection(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode='EDIT')

    eb = arm_data.edit_bones

    def add_bone(name, head, tail, parent=None, connect=False):
        b = eb.new(name)
        b.head = Vector(head)
        b.tail = Vector(tail)
        if parent is not None:
            b.parent = eb[parent]
            b.use_connect = connect
        return b

    hz, wz, cz = joints["hip_z"], joints["waist_z"], joints["chest_z"]
    nb, nt, crz = joints["neck_bot"], joints["neck_top"], joints["crown_z"]
    sx, sz, hx = joints["sh_x"], joints["sh_z"], joints["hip_x"]
    kz, az = joints["knee_z"], joints["ankle_z"]
    ua, la, aa = joints["upper_arm"], joints["lower_arm"], joints["a_ang"]

    add_bone("Root",  (0, 0, 0.0), (0, 0, 0.12))
    add_bone("Hips",  (0, 0, hz),  (0, 0, wz), parent="Root")
    add_bone("Spine", (0, 0, wz),  (0, 0, cz), parent="Hips", connect=True)
    add_bone("Chest", (0, 0, cz),  (0, 0, nb), parent="Spine", connect=True)
    add_bone("Neck",  (0, 0, nb),  (0, 0, nt), parent="Chest", connect=True)
    add_bone("Head",  (0, 0, nt),  (0, 0, crz + 0.02), parent="Neck", connect=True)

    for side, sl in [(-1.0, "L"), (1.0, "R")]:
        p_sh = Vector((side * (sx + 0.005), 0.002, sz - 0.018))
        adir = Vector((side * math.sin(aa), 0.0, -math.cos(aa))).normalized()
        p_el = p_sh + adir * ua
        p_wr = p_el + adir * la
        p_hd = p_wr + adir * 0.082

        add_bone(f"Shoulder.{sl}", (side * 0.03, 0.002, sz), p_sh, parent="Chest")
        add_bone(f"UpperArm.{sl}", p_sh, p_el, parent=f"Shoulder.{sl}", connect=True)
        add_bone(f"LowerArm.{sl}", p_el, p_wr, parent=f"UpperArm.{sl}", connect=True)
        add_bone(f"Hand.{sl}",     p_wr, p_hd, parent=f"LowerArm.{sl}", connect=True)

        add_bone(f"UpperLeg.{sl}", (side * hx, 0.0, hz), (side * hx, 0.0, kz), parent="Hips")
        add_bone(f"LowerLeg.{sl}", (side * hx, 0.0, kz), (side * hx, 0.0, az), parent=f"UpperLeg.{sl}", connect=True)
        add_bone(f"Foot.{sl}",     (side * hx, 0.0, az), (side * hx, -0.10, 0.02), parent=f"LowerLeg.{sl}", connect=True)

    bpy.ops.object.mode_set(mode='OBJECT')
    return arm_obj


def bind_and_paint_weights(mesh_obj, arm_obj, vertex_tags, joints):
    mesh_obj.parent = arm_obj
    mod = mesh_obj.modifiers.new(name="Armature", type='ARMATURE')
    mod.object = arm_obj

    bone_names = [b.name for b in arm_obj.data.bones]
    vgroups = {bn: mesh_obj.vertex_groups.new(name=bn) for bn in bone_names}

    hz, wz, cz = joints["hip_z"], joints["waist_z"], joints["chest_z"]
    nb, kz = joints["neck_bot"], joints["knee_z"]

    for vi, v in enumerate(mesh_obj.data.vertices):
        tag = vertex_tags[vi] if vi < len(vertex_tags) and vertex_tags[vi] in vgroups else "Hips"
        z = v.co.z
        weights = {}

        if tag == "Head":
            weights["Head"] = 1.0
        elif tag == "Neck":
            t = max(0.0, min(1.0, (z - nb) / max(0.02, joints["neck_top"] - nb)))
            weights["Chest"] = (1.0 - t) * 0.45
            weights["Neck"] = 0.55 + 0.25 * (1.0 - abs(t - 0.5) * 2.0)
            weights["Head"] = t * 0.35
        elif tag in ("Hips", "Spine", "Chest"):
            if z < wz:
                t = max(0.0, min(1.0, (z - (hz - 0.04)) / max(0.05, wz - (hz - 0.04))))
                weights["Hips"] = 1.0 - 0.4 * t
                weights["Spine"] = 0.4 * t
            elif z < cz:
                t = max(0.0, min(1.0, (z - wz) / max(0.05, cz - wz)))
                weights["Spine"] = 1.0 - t
                weights["Chest"] = t
            else:
                weights["Chest"] = 1.0
        elif tag.startswith("UpperLeg.") or tag.startswith("LowerLeg."):
            sl = tag.split(".")[1]
            band = 0.045
            if abs(z - kz) < band:
                t = (z - (kz - band)) / (2.0 * band)
                weights[f"UpperLeg.{sl}"] = t
                weights[f"LowerLeg.{sl}"] = 1.0 - t
            elif z >= kz:
                if z > hz - 0.04:
                    t = min(0.35, (z - (hz - 0.04)) / 0.12 * 0.35)
                    weights["Hips"] = t
                    weights[f"UpperLeg.{sl}"] = 1.0 - t
                else:
                    weights[f"UpperLeg.{sl}"] = 1.0
            else:
                weights[f"LowerLeg.{sl}"] = 1.0
        else:
            weights[tag] = 1.0

        s = sum(weights.values())
        if s <= 1e-6:
            weights = {"Hips": 1.0}
            s = 1.0
        for bn, w in weights.items():
            if w > 1e-5:
                vgroups[bn].add([vi], w / s, 'REPLACE')


def _set_pose_rot(pb, rx_deg=0.0, ry_deg=0.0, rz_deg=0.0):
    pb.rotation_mode = 'XYZ'
    pb.rotation_euler = Euler((math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)), 'XYZ')


def _key_all_bones(arm_obj, frame):
    for pb in arm_obj.pose.bones:
        pb.keyframe_insert(data_path="rotation_euler", frame=frame)
        if pb.name in ("Hips", "Root"):
            pb.keyframe_insert(data_path="location", frame=frame)


def _reset_pose(arm_obj):
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = Euler((0.0, 0.0, 0.0), 'XYZ')
        pb.location = Vector((0.0, 0.0, 0.0))


def build_animations(arm_obj, prof):
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode='POSE')
    arm_obj.animation_data_create()
    pbs = arm_obj.pose.bones

    crouch_drop = prof["crouch_drop"]
    bpy.context.scene.render.fps = 30

    def create_clip(name, total_frames, eval_fn):
        act = bpy.data.actions.new(name=name)
        arm_obj.animation_data.action = act
        for f in range(0, total_frames + 1, 2):
            t = f / float(total_frames)
            _reset_pose(arm_obj)
            eval_fn(t)
            _key_all_bones(arm_obj, f)
        if total_frames % 2 != 0:
            _reset_pose(arm_obj)
            eval_fn(1.0)
            _key_all_bones(arm_obj, total_frames)
        track = arm_obj.animation_data.nla_tracks.new()
        track.name = name
        strip = track.strips.new(name, 0, act)
        strip.action_frame_start = 0
        strip.action_frame_end = total_frames
        arm_obj.animation_data.action = None
        return act

    def anim_idle(t):
        s = math.sin(2.0 * math.pi * t)
        s2 = math.sin(2.0 * math.pi * t + 0.8)
        pbs["Hips"].location.z = 0.006 * s
        _set_pose_rot(pbs["Spine"], 1.5 + 1.2 * s, 0, 0.8 * s2)
        _set_pose_rot(pbs["Chest"], -1.0 + 1.5 * s, 0, 0)
        _set_pose_rot(pbs["Head"], -1.5 * s, 0, 2.5 * s2)
        _set_pose_rot(pbs["UpperArm.L"], 2.0 + 1.5 * s, 0, 4.0)
        _set_pose_rot(pbs["UpperArm.R"], 2.0 + 1.5 * s, 0, -4.0)
        _set_pose_rot(pbs["LowerArm.L"], -8.0 - 2.0 * s, 0, 0)
        _set_pose_rot(pbs["LowerArm.R"], -8.0 - 2.0 * s, 0, 0)

    def anim_walk(t):
        ph = 2.0 * math.pi * t
        s, c = math.sin(ph), math.cos(ph)
        pbs["Hips"].location.z = -0.014 + abs(s) * 0.024
        _set_pose_rot(pbs["Hips"], 2.5, 2.5 * s, -4.5 * s)
        _set_pose_rot(pbs["Spine"], 3.0, -1.5 * s, 3.0 * s)
        _set_pose_rot(pbs["Chest"], 1.5, -1.5 * s, 3.5 * s)
        _set_pose_rot(pbs["Head"], -3.0, 0, -2.0 * s)
        l_hip, r_hip = -26.0 * s, 26.0 * s
        l_knee = max(0.0, 34.0 * (-c + 0.25))
        r_knee = max(0.0, 34.0 * (c + 0.25))
        _set_pose_rot(pbs["UpperLeg.L"], l_hip, 0, 0)
        _set_pose_rot(pbs["LowerLeg.L"], l_knee, 0, 0)
        _set_pose_rot(pbs["Foot.L"], -l_hip * 0.35 - l_knee * 0.35, 0, 0)
        _set_pose_rot(pbs["UpperLeg.R"], r_hip, 0, 0)
        _set_pose_rot(pbs["LowerLeg.R"], r_knee, 0, 0)
        _set_pose_rot(pbs["Foot.R"], -r_hip * 0.35 - r_knee * 0.35, 0, 0)
        _set_pose_rot(pbs["UpperArm.L"], 22.0 * s, 0, 4.0)
        _set_pose_rot(pbs["LowerArm.L"], -14.0 - 8.0 * max(0.0, -s), 0, 0)
        _set_pose_rot(pbs["UpperArm.R"], -22.0 * s, 0, -4.0)
        _set_pose_rot(pbs["LowerArm.R"], -14.0 - 8.0 * max(0.0, s), 0, 0)

    def anim_run(t):
        ph = 2.0 * math.pi * t
        s, c = math.sin(ph), math.cos(ph)
        pbs["Hips"].location.z = -0.030 + abs(s) * 0.044
        _set_pose_rot(pbs["Hips"], 8.0, 3.5 * s, -7.0 * s)
        _set_pose_rot(pbs["Spine"], 6.0, -2.0 * s, 4.5 * s)
        _set_pose_rot(pbs["Chest"], 4.0, -2.0 * s, 5.0 * s)
        _set_pose_rot(pbs["Head"], -12.0, 0, -3.0 * s)
        l_hip, r_hip = -42.0 * s - 4.0, 42.0 * s - 4.0
        l_knee = max(8.0, 62.0 * (-c + 0.35))
        r_knee = max(8.0, 62.0 * (c + 0.35))
        _set_pose_rot(pbs["UpperLeg.L"], l_hip, 0, 0)
        _set_pose_rot(pbs["LowerLeg.L"], l_knee, 0, 0)
        _set_pose_rot(pbs["Foot.L"], -10.0 - l_hip * 0.25, 0, 0)
        _set_pose_rot(pbs["UpperLeg.R"], r_hip, 0, 0)
        _set_pose_rot(pbs["LowerLeg.R"], r_knee, 0, 0)
        _set_pose_rot(pbs["Foot.R"], -10.0 - r_hip * 0.25, 0, 0)
        _set_pose_rot(pbs["UpperArm.L"], 38.0 * s, 0, 6.0)
        _set_pose_rot(pbs["LowerArm.L"], -52.0 - 12.0 * max(0.0, -s), 0, 0)
        _set_pose_rot(pbs["UpperArm.R"], -38.0 * s, 0, -6.0)
        _set_pose_rot(pbs["LowerArm.R"], -52.0 - 12.0 * max(0.0, s), 0, 0)

    def anim_crouch(t):
        s = math.sin(2.0 * math.pi * t)
        pbs["Hips"].location.z = -crouch_drop + 0.008 * s
        _set_pose_rot(pbs["Hips"], 14.0, 0, 0)
        _set_pose_rot(pbs["Spine"], 10.0 + 1.5 * s, 0, 0)
        _set_pose_rot(pbs["Chest"], 6.0 + 1.0 * s, 0, 0)
        _set_pose_rot(pbs["Head"], -24.0 - 1.5 * s, 0, 2.0 * s)
        _set_pose_rot(pbs["UpperLeg.L"], -62.0, 0, -5.0)
        _set_pose_rot(pbs["LowerLeg.L"], 92.0, 0, 0)
        _set_pose_rot(pbs["Foot.L"], -30.0, 0, 0)
        _set_pose_rot(pbs["UpperLeg.R"], -54.0, 0, 5.0)
        _set_pose_rot(pbs["LowerLeg.R"], 84.0, 0, 0)
        _set_pose_rot(pbs["Foot.R"], -30.0, 0, 0)
        _set_pose_rot(pbs["UpperArm.L"], -16.0, 0, 8.0)
        _set_pose_rot(pbs["LowerArm.L"], -32.0, 0, 0)
        _set_pose_rot(pbs["UpperArm.R"], -16.0, 0, -8.0)
        _set_pose_rot(pbs["LowerArm.R"], -32.0, 0, 0)

    def anim_crouch_walk(t):
        ph = 2.0 * math.pi * t
        s, c = math.sin(ph), math.cos(ph)
        pbs["Hips"].location.z = -crouch_drop + abs(s) * 0.022
        _set_pose_rot(pbs["Hips"], 16.0, 2.5 * s, -4.0 * s)
        _set_pose_rot(pbs["Spine"], 10.0, 0, 3.0 * s)
        _set_pose_rot(pbs["Chest"], 6.0, 0, 2.0 * s)
        _set_pose_rot(pbs["Head"], -26.0, 0, -2.0 * s)
        _set_pose_rot(pbs["UpperLeg.L"], -58.0 - 18.0 * s, 0, -4.0)
        _set_pose_rot(pbs["LowerLeg.L"], 86.0 + 16.0 * (-c), 0, 0)
        _set_pose_rot(pbs["Foot.L"], -28.0, 0, 0)
        _set_pose_rot(pbs["UpperLeg.R"], -58.0 + 18.0 * s, 0, 4.0)
        _set_pose_rot(pbs["LowerLeg.R"], 86.0 + 16.0 * c, 0, 0)
        _set_pose_rot(pbs["Foot.R"], -28.0, 0, 0)
        _set_pose_rot(pbs["UpperArm.L"], -14.0 + 14.0 * s, 0, 8.0)
        _set_pose_rot(pbs["LowerArm.L"], -32.0, 0, 0)
        _set_pose_rot(pbs["UpperArm.R"], -14.0 - 14.0 * s, 0, -8.0)
        _set_pose_rot(pbs["LowerArm.R"], -32.0, 0, 0)

    def anim_interact(t):
        reach = math.sin(math.pi * min(1.0, t / 0.90)) ** 1.3
        pbs["Hips"].location.z = -0.045 * reach
        _set_pose_rot(pbs["Spine"], 12.0 * reach, 0, -8.0 * reach)
        _set_pose_rot(pbs["Chest"], 10.0 * reach, 0, -10.0 * reach)
        _set_pose_rot(pbs["Head"], -10.0 * reach, 0, 8.0 * reach)
        _set_pose_rot(pbs["Shoulder.R"], 0, 0, -10.0 * reach)
        _set_pose_rot(pbs["UpperArm.R"], -74.0 * reach, 10.0 * reach, -12.0 * reach)
        _set_pose_rot(pbs["LowerArm.R"], -26.0 * reach, 0, 0)
        _set_pose_rot(pbs["Hand.R"], 14.0 * reach, 0, 0)
        _set_pose_rot(pbs["UpperArm.L"], 10.0 * reach, 0, 8.0 * reach)
        _set_pose_rot(pbs["LowerArm.L"], -20.0 * reach, 0, 0)
        _set_pose_rot(pbs["UpperLeg.L"], -10.0 * reach, 0, 0)
        _set_pose_rot(pbs["LowerLeg.L"], 18.0 * reach, 0, 0)
        _set_pose_rot(pbs["UpperLeg.R"], -12.0 * reach, 0, 0)
        _set_pose_rot(pbs["LowerLeg.R"], 20.0 * reach, 0, 0)

    create_clip("Idle", 72, anim_idle)
    create_clip("Walk", 30, anim_walk)
    create_clip("Run", 20, anim_run)
    create_clip("Crouch", 60, anim_crouch)
    create_clip("CrouchWalk", 34, anim_crouch_walk)
    create_clip("Interact", 26, anim_interact)

    _reset_pose(arm_obj)
    bpy.ops.object.mode_set(mode='OBJECT')


def validate_character(objs, era):
    total_tris = 0
    non_manifold_edges = 0
    degenerate_faces = 0
    unweighted_verts = 0
    total_verts = 0
    min_z, max_z = 999.0, -999.0

    for obj in objs:
        if obj.type != 'MESH':
            continue
        mesh = obj.data
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.edges.ensure_lookup_table()
        bm.faces.ensure_lookup_table()
        for e in bm.edges:
            if not e.is_manifold:
                non_manifold_edges += 1
        for f in bm.faces:
            if f.calc_area() < 1e-8:
                degenerate_faces += 1
            total_tris += max(1, len(f.verts) - 2)
        bm.free()

        for v in mesh.vertices:
            total_verts += 1
            min_z = min(min_z, v.co.z)
            max_z = max(max_z, v.co.z)
            if sum(g.weight for g in v.groups) < 0.001:
                unweighted_verts += 1

    return {
        "era": era,
        "total_verts": total_verts,
        "total_triangles": total_tris,
        "non_manifold_edges": non_manifold_edges,
        "degenerate_faces": degenerate_faces,
        "unweighted_verts": unweighted_verts,
        "min_z": round(min_z, 4),
        "max_z": round(max_z, 4),
        "height": round(max_z - min_z, 4),
        "passed": (non_manifold_edges == 0 and unweighted_verts == 0 and total_tris <= 10000),
    }


def render_previews(era, prof, arm_obj):
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    scene = bpy.context.scene
    for eng in ["BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"]:
        try:
            scene.render.engine = eng
            break
        except TypeError:
            continue

    scene.render.resolution_x = 540
    scene.render.resolution_y = 720
    scene.render.film_transparent = False

    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.88, 0.86, 0.82, 1.0)
    bg.inputs["Strength"].default_value = 0.85

    def add_light(name, ltype, loc, rot_deg, energy, color=(1, 1, 1)):
        ld = bpy.data.lights.new(name, type=ltype)
        ld.energy = energy
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = Euler([math.radians(a) for a in rot_deg], 'XYZ')
        link_to_collection(lo, "COL_Preview")

    add_light("KeySun", 'SUN', (2, -3, 4), (48, 0, 28), 2.5, (1.0, 0.96, 0.90))
    add_light("FillSun", 'SUN', (-3, -2, 2), (65, 0, -45), 1.2, (0.90, 0.93, 1.0))
    add_light("RimSun", 'SUN', (0, 3, 3), (58, 0, 180), 1.3, (1.0, 0.92, 0.84))

    cam_d = bpy.data.cameras.new("PreviewCam")
    cam_o = bpy.data.objects.new("PreviewCam", cam_d)
    link_to_collection(cam_o, "COL_Preview")
    scene.camera = cam_o

    H = prof["height"]
    mid_z = H * 0.49

    def aim_and_render(loc, target, fname, lens=52.0):
        cam_d.lens = lens
        cam_o.location = Vector(loc)
        cam_o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(PREVIEW_DIR, fname)
        bpy.ops.render.render(write_still=True)

    dist = H * 1.65
    aim_and_render((0.0, -dist, mid_z), (0.0, 0.0, mid_z), f"protag_{era}_front.png")
    aim_and_render((dist * 0.65, -dist * 0.78, mid_z + 0.04), (0.0, 0.0, mid_z), f"protag_{era}_34.png")
    aim_and_render((0.0, dist, mid_z + 0.04), (0.0, 0.0, mid_z), f"protag_{era}_back.png")

    col_p = bpy.data.collections.get("COL_Preview")
    if col_p:
        for o in list(col_p.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(col_p)


def build_era(era):
    clear_scene()
    prof = PROFILES[era]
    mat = build_character_material(era)

    head_obj, head_tags, head_info = build_head_mesh(era, prof, mat)
    body_obj, body_tags, joints = build_body_mesh(era, prof, mat, head_info)
    arm_obj = build_armature(era, joints)

    bind_and_paint_weights(head_obj, arm_obj, head_tags, joints)
    bind_and_paint_weights(body_obj, arm_obj, body_tags, joints)
    build_animations(arm_obj, prof)

    diag = validate_character([head_obj, body_obj], era)
    print(f"[DIAG {era}] {json.dumps(diag, ensure_ascii=False)}")

    render_previews(era, prof, arm_obj)

    os.makedirs(OUT_MODELS_DIR, exist_ok=True)
    bpy.ops.object.select_all(action='DESELECT')
    for obj in [arm_obj, head_obj, body_obj]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj

    glb_path = os.path.join(OUT_MODELS_DIR, prof["glb_name"])
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format='GLB',
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_animations=True,
        export_nla_strips=True,
        export_nla_strips_merged_animation_name="",
        export_def_bones=True,
        export_skins=True,
        export_materials='EXPORT',
        export_image_format='AUTO',
    )
    print(f"[EXPORTED GLB] {glb_path} ({os.path.getsize(glb_path)} bytes)")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(PREVIEW_DIR, prof["blend_name"]))
    return diag


def main():
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    results = {}
    for era in ["2008", "2026"]:
        results[era] = build_era(era)
    diag_path = os.path.join(PREVIEW_DIR, "protagonists_diagnostics.json")
    with open(diag_path, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2, ensure_ascii=False)
    print("=== ALL PROTAGONISTS BUILT (v3) ===")
    print(json.dumps(results, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
