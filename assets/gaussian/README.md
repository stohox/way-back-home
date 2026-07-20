"""
高斯泼溅配置说明

## 当前配置

田六村 2008 场景使用 GDGS 插件渲染混元3D 生成的高斯泼溅数据。

## 文件说明

- `tianliu_village_2008.ply` — 原始高斯点云（68.5万点，36.6MB）
  - 适合：独立显卡（NVIDIA RTX 3060+ / AMD RX 6600+）
  - 画质：最佳

- `tianliu_village_2008_lite.ply` — 降采样点云（5万点，2.7MB）
  - 适合：中端显卡或集成显卡
  - 画质：中等（细节减少但整体形状保留）

## 切换方法

在 `scenes/locations/tianliu_village.tscn` 中修改 id=9 的资源引用：

- 高质量（独立显卡）：
  [ext_resource type="Resource" path="res://assets/gaussian/tianliu_village_2008.ply" id="9"]

- 低质量（集成显卡）：
  [ext_resource type="Resource" path="res://assets/gaussian/tianliu_village_2008_lite.ply" id="9"]

## 硬件要求

高斯泼溅需要 Vulkan compute shader 支持：
- NVIDIA：GTX 1060+ / RTX 系列
- AMD：RX 580+ / RX 6000+ 系列
- Intel：Arc 系列（UHD 770 不支持，会崩溃）

## 降采样工具

`tools/blender_scripts/downsample_ply_v3.py` 可以调整点数：

  python downsample_ply_v3.py input.ply output.ply 20000

点数越少性能越好但画质越低。
"""
