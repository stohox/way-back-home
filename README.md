# 归乡 (Way Back Home)

一款慢节奏 3D 怀旧探索步行模拟游戏。玩家回到故乡——**湖北省蕲春县张塝镇**（田六村、桥东市场、中心小学 / 华毅学校），通过触碰记忆老物件，在 **2008 年（10 岁童年）** 与 **2026 年（十八年后归乡）** 两个时点间原地往返穿越，感受时间流逝下的变与不变。

---

## 核心特性

- **双年代原地时空穿越（2008 ↔ 2026）**：同一片土地在 18 年间的建筑、光影、天空、环境音与生活细节无缝切换。
- **双年代风格化主角与双视角体验**：
  - **2008 孩童形态**（身高 `1.38 m` / 眼高 `1.24 m`，2008 年杀马特穿搭）↔ **2026 现代都市形态**（身高 `1.68 m` / 眼高 `1.54 m`，现代都市穿搭）。
  - 默认 **第一人称沉浸见身视角**（低头可见衣摆、双手与双鞋，地面保留完整人物阴影），按 **V 键** 可随时平滑切换至 **第三人称越肩视角**。
- **丰富的慢节奏探索手感**：平滑漫步与轻跑、下蹲平视桌面老物（含防卡顶检测）、右键胶片感凝视缩放、伸手拾取交互动作、拍照留念（自动隐藏 HUD 保存至相册并播放快门音效），以及与角色步伐锁相的泥路/水泥路脚步声。
- **三处实景取材地点与 10 段归乡记忆**：
  - **田六村**：旧胶片相机、露天水井、2008 年 8 月挂历、旧收音机
  - **桥东市场**：木算盘、老冰柜、桥边旧自行车
  - **中心小学 / 华毅学校**：铁栅栏校门、黑板报、自行车棚

---

## 下载游玩（Windows 64-bit）

前往仓库右侧 **[Releases](https://github.com/stohox/way-back-home/releases)** 页面下载最新版 `way-back-home-v1.0.0-win64.zip`：

1. 解压压缩包到任意目录（路径尽量不含特殊符号）
2. 双击运行 `way-back-home.exe`（若遇显卡驱动兼容问题可运行同目录 `启动游戏_D3D12.bat`）
3. 拍照留念图片保存在 `%APPDATA%\Godot\app_userdata\way-back-home\photos\`

---

## 操作说明

### 桌面端（Windows）

| 按键 | 功能 |
|---|---|
| `W / A / S / D` | 漫步移动 |
| `Shift`（按住） | 轻跑 |
| `Ctrl`（按住）或 `C`（切换） | 下蹲（可平视桌面旧物） |
| `鼠标移动` | 视角控制 |
| `V` | 平滑切换 第一人称见身 ↔ 第三人称越肩视角 |
| `鼠标右键`（按住） | 凝视缩放（Focus Zoom，FOV `70° → 42°`） |
| `E` | 交互（拾起老物件 / 触发回忆 / 前往下一地点） |
| `P` | 拍照留念（隐藏 HUD 截屏 + 胶片快门音效） |
| `T` | 快捷切换 2008 ↔ 2026 年代 |
| `Tab` | 打开 / 合上「归乡记忆手账」 |
| `ESC` | 暂停菜单 / 释放鼠标 |
| `F1 ~ F5` | 调试快捷键（仅开发构建） |

### 移动端（Android）

- 左下虚拟摇杆：移动
- 右半屏拖动：视角控制
- 屏幕中央按钮：交互
- 右上角按钮：暂停

---

## 项目结构

```text
way-back-home/
├── assets/
│   ├── audio/                     # 音乐、双年代环境音、脚步与快门音效
│   ├── models/
│   │   ├── characters/            # protagonist_2008.glb / protagonist_2026.glb (1K PBR + 6 动画)
│   │   ├── objects/               # 10 件记忆老物件 GLB
│   │   └── *.glb                  # 田六村 / 桥东市场 / 中心小学双年代场景模型
│   └── shaders/                   # 双年代复古胶片后处理 Shader
├── data/                          # scenes.json / objects.json / narration.json
├── docs/                          # 游戏设计规范、3C 与主角设计文档、D3D12 实机测试报告
├── scenes/                        # 3 处场景、player.tscn 及全套 UI
├── scripts/                       # autoload 单例、3C 玩家控制器、场景与 UI 脚本
├── tests/                         # GUT 单元测试与集成测试（含 test_player_3c.gd）
├── tools/blender_scripts/         # Blender 建模/贴图/绑骨/导出脚本（含 build_protagonists.py）
└── project.godot                  # Godot 4.7.1 工程配置
```

---

## 开发与测试

### 环境要求
- **Godot Engine**：`4.7.1-stable`（Forward+ / D3D12）
- **Blender**（可选，重生成角色模型）：`5.3.x`

### 常用命令

```bash
# 导入资源
godot --headless --import --path .

# 启动游戏（D3D12）
godot --path . --rendering-driver d3d12

# 运行全套 GUT 单元测试与集成测试
godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit

# （可选）重新生成双年代风格化主角 GLB
blender -b --factory-startup --python tools/blender_scripts/build_protagonists.py
```

---

## 设计与测试文档

- [完整游戏设计规范](docs/superpowers/specs/2026-07-18-hometown-2008-2026-design.md)
- [3C 操作体验与双年代风格化主角设计文档](docs/3c-and-protagonist-design.md)
- [3C 基线盘点与灰盒实机实验报告（Phase 1）](docs/3c-greybox-report.md)
- [3C 灰盒实验与 Godot 4.7.1 D3D12 终版验收测试报告](docs/test-report-3c-d3d12.md)
- [角色设定参考图、Blender 渲染与 D3D12 实机截图归档](docs/images/)
