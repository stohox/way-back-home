# Spec Delta

## Purpose

建立 Tripo 方式 A（手动网页精选放入本地收件箱 + Blender 5.x 一键批处理脚本）的标准化 3D 资产入库管线，自动化完成减面、双面材质与粗糙度校准、脚底归零、NPC 自动 20 骨绑骨迁移与碰撞盒报告输出。

## ADDED Requirements

### Requirement: Local Tripo raw inbox and categorized output structure
The system SHALL define a git-ignored raw inbox directory (`assets/raw_tripo/{characters,props,vehicles,buildings}/`) and process eligible `.glb` files into corresponding categorized Godot-ready output directories under `assets/models/`.

#### Scenario: Running the batch processor on newly dropped Tripo models
- **WHEN** a developer places raw Tripo `.glb` files into `assets/raw_tripo/characters/` or `assets/raw_tripo/props/` and executes the Blender batch processing script
- **THEN** the script processes each model according to its category rules, exports lightweight Godot-ready `.glb` files to `assets/models/`, and writes a JSON diagnostics report summarizing triangle counts, bounding box sizes, and material checks

#### Scenario: Raw high-poly assets excluded from version control
- **WHEN** raw Tripo `.glb` files are placed in `assets/raw_tripo/`
- **THEN** Git ignores the raw files while tracking processed production models in `assets/models/`

### Requirement: Automated AI character rigging and quality guardrails
The system SHALL process character `.glb` files in `assets/raw_tripo/characters/` in strict accordance with the project's `ai-character-rigging` guardrails: preserving original normals, enforcing double-sided materials, decimating to the NPC polygon budget (`≤ 8,000 tris`), grounding feet at `Z = 0`, binding anatomically isolated weights to the unified 20-bone rig, and transferring core animations (`Idle`, `Walk`, `Talk`).

#### Scenario: Processing a static unrigged Tripo NPC mesh
- **WHEN** an unrigged high-poly Tripo character `.glb` is processed through the character pipeline
- **THEN** the exported `.glb` contains `doubleSided: true` materials, `min_z == 0.0` within 1 mm tolerance, triangle count within budget, a valid 20-bone skin with zero unweighted vertices, and playable `Idle`, `Walk`, and `Talk` animations

### Requirement: Automated static prop, vehicle, and building optimization
The system SHALL process static `.glb` assets in `props/`, `vehicles/`, and `buildings/` by decimating within category polygon budgets, calibrating overly glossy AI roughness (`roughness ≥ 0.45`), enforcing double-sided materials, centering the bottom pivot at `Z = 0`, generating an optional `LOD1` variant, and outputting recommended simplified `BoxShape3D` dimensions.

#### Scenario: Processing a Tripo night market stall prop
- **WHEN** a raw stall `.glb` is placed in `assets/raw_tripo/props/` and processed
- **THEN** the script outputs a Godot-ready `.glb` grounded at `Z = 0` within the prop triangle budget (`≤ 6,000 tris`) and records its exact width, height, and depth in the diagnostics JSON so Godot scenes can attach lightweight `BoxShape3D` colliders without `Trimesh` physics overhead
