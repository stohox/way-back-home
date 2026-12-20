## 战斗系统物理碰撞层与导航层常量矩阵
## 严格隔离原版探索层（Layer 1 世界 / Layer 2 记忆物件 / Layer 4 相机阻挡）
class_name CombatLayers
extends Object

## 物理碰撞位掩码
const WORLD := 1          # Layer 1 (bit 0): 静态地形/墙体/玩家身体
const INTERACTABLE := 2   # Layer 2 (bit 1): 原版 MemoryObject / SceneExit
const CAMERA_BLOCK := 8   # Layer 4 (bit 3): 3P 镜头阻挡体
const ENEMY_BODY := 16    # Layer 5 (bit 4): 丧尸 CharacterBody3D
const ENEMY_HURTBOX := 32 # Layer 6 (bit 5): 丧尸部位受击盒（Head/Torso/Legs）
const PLAYER_HURTBOX := 64 # Layer 7 (bit 6): 玩家受击盒
const COMBAT_PICKUP := 128 # Layer 8 (bit 7): 弹药/医疗补给拾取体

## 导航层位掩码（与 DualEraNavBuilder 对齐）
const NAV_ERA_2008 := 1
const NAV_ERA_2026 := 2
