# 归乡 (Way Back Home)

一款第一人称 3D 探索游戏，玩家在自己的家乡（湖北蕲春张榜镇田六村）穿越 2008 与 2026 两个时点，体验"生活与变迁"。

## 故事背景

2008 年的夏天，你离开了田六村。十八年后的 2026 年，你回到故乡，发现一切都变了——又似乎什么都没变。通过触碰老物件，你能在 2008 与 2026 之间穿越，重新看见那些消失的、新生的、和始终如一的事物。

## 操作说明

### 桌面端（Windows）

| 按键 | 功能 |
|------|------|
| W/A/S/D | 移动 |
| 鼠标 | 视角控制 |
| E | 交互（拾起物件 / 触发回忆） |
| ESC | 暂停 / 释放鼠标 |
| F1-F5 | 调试快捷键（仅开发版） |

### 移动端（Android）

- 左下虚拟摇杆：移动
- 右半屏拖动：视角控制
- 屏幕中央按钮：交互
- 右上角按钮：暂停

## 游戏流程

1. 从主菜单选择"新游戏"或"继续"
2. 在田六村探索，寻找老物件
3. 靠近物件时按 E 拾起，触发穿越
4. 在 2008 与 2026 之间切换，体验变迁
5. 触发全部 10 个物件后回到田六村，触发结局

## 技术栈

- **引擎**：Godot Engine 4.7.1
- **脚本语言**：GDScript
- **3D 建模**：Blender（导出 .glb）
- **版本管理**：Git + OpenSpec 工作流
- **目标平台**：Windows / Android

## 项目结构

```
way-back-home/
├── assets/              # 资源文件
│   ├── shaders/         # 后处理 shader
│   ├── era_2008_environment.tres  # 2008 环境配置
│   ├── era_2026_environment.tres  # 2026 环境配置
│   ├── default_bus_layout.tres    # 音频总线布局
│   └── default_theme.tres         # UI 主题
├── data/                # 数据文件
│   ├── scenes.json      # 场景元数据
│   ├── objects.json     # 物件元数据
│   └── narration.json   # 旁白数据
├── scenes/              # 场景文件
│   ├── locations/       # 游戏场景
│   ├── ui/              # UI 场景
│   └── world/           # 世界系统场景
├── scripts/             # GDScript 脚本
│   ├── autoload/        # 自动加载单例
│   ├── player/          # 玩家控制
│   ├── world/           # 世界系统
│   └── ui/              # UI 控制
├── tests/               # GUT 测试
│   ├── unit/            # 单元测试
│   └── integration/     # 集成测试
├── openspec/            # OpenSpec 工作流
└── project.godot        # 项目配置
```

## 开发

### 环境要求

- Godot Engine 4.7.1（标准版）
- （可选）Blender 4.x（用于 3D 建模）
- （可选）GUT 插件（用于运行测试）

### 运行项目

```bash
# 导入项目
godot --headless --import --path path/to/way-back-home

# 运行游戏
godot --path path/to/way-back-home

# 运行特定场景
godot --path path/to/way-back-home --scene res://scenes/locations/tianliu_village.tscn
```

### 测试

测试使用 GUT（Godot Unit Test）框架。安装 GUT 后：

```bash
# 运行所有测试
godot --path path/to/way-back-home -gdir=res://tests -gexit
```

## 致谢

- 引擎：Godot Engine 团队
- 家乡：湖北蕲春张榜镇田六村
- 开发工具：Devin AI

## 许可证

私有项目，未公开发布。
