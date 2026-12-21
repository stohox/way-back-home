# Spec Delta

## Purpose

提供张塝镇无缝开放主世界、区域区块距离流式调度、命名出生点分区切换以及手绘小镇地图快速传送能力，让玩家能够在不中断沉浸感的情况下自由穿行于各生活区域并兼容既有分区场景。

## ADDED Requirements

### Requirement: Seamless town traversal across connected districts
The system SHALL connect Tianliu Village, Qiaodong Market, and Central School within a single continuous outdoor town world via walkable and drive-ready main roads without loading screens between outdoor districts.

#### Scenario: Walking seamlessly from Qiaodong Market to Tianliu Village
- **WHEN** the player walks along the connecting main road from Qiaodong Market toward Tianliu Village
- **THEN** the player transitions into Tianliu Village without a black-screen scene reload and the HUD location title updates automatically to the current district

#### Scenario: Dual-era switching across the seamless town
- **WHEN** the player switches between 2008 and 2026 anywhere in the seamless town world
- **THEN** all active district chunks, road props, lighting, environment audio, and era-specific collisions synchronize to the target era simultaneously

### Requirement: Distance-based district chunk scheduling
The system SHALL manage each town district as an independent modular chunk and dynamically toggle detailed props, particles, and ambient updates based on distance to the player to maintain target frame rate on integrated GPUs and mobile devices.

#### Scenario: Approaching and leaving a district chunk
- **WHEN** the player moves within the active radius of a district chunk
- **THEN** that district's detailed props, interactive entities, and era visuals become active while distant chunks beyond the cull radius suspend non-essential updates

#### Scenario: Preserving future district road connectors
- **WHEN** the player approaches the western, southeastern, or southern town boundary reserved for Phase 2–3 districts (Zhangbang Bridge, Zhangbang Middle School, Dongsheng Driving School)
- **THEN** the road visibly continues to a clear roadblock signage indicating the upcoming district rather than an open void or falling out of bounds

### Requirement: Fast travel via interactive town map
The system SHALL provide an interactive town map accessible via keyboard shortcut (`M`) and mobile HUD button that allows instant fast travel to any unlocked district landmark.

#### Scenario: Unlocking and fast traveling to a landmark
- **WHEN** the player enters an unlocked district landmark for the first time and later opens the town map to select that landmark
- **THEN** the system plays a brief fade transition and places the player safely at that landmark's designated ground-aligned arrival point facing the main street

#### Scenario: Fast travel blocked during transitions or dialogue
- **WHEN** an era transition, narration playback, or NPC dialogue is currently in progress and the player attempts to open the town map
- **THEN** the system rejects opening the map until the blocking sequence finishes

### Requirement: Partitioned scene transitions with named spawn points
The system SHALL support transitioning between the seamless outdoor world and partitioned special scenes (such as standalone interiors or legacy scenes) using named entry spawn points, while keeping the standalone zombie combat mode completely isolated.

#### Scenario: Entering and exiting a partitioned scene
- **WHEN** the player triggers a scene doorway configured with a target scene and named spawn identifier
- **THEN** the target scene loads and places the player at the exact transform matching that spawn identifier instead of a single hardcoded default point

#### Scenario: Combat mode isolation preserved
- **WHEN** the player launches the standalone Tianliu zombie combat mode from the main menu
- **THEN** town world state, unlocked fast-travel landmarks, and exploration save data remain completely untouched
