# Spec Delta

## Purpose

提供 GTA 风格的数据驱动多线任务与故事线追踪引擎、HUD 目标指引与方向罗盘，以及向后兼容 v1 旧档的 v2 存档持久化能力，为后续多条张塝镇故事线提供统一状态管理。

## ADDED Requirements

### Requirement: Multi-storyline quest state machine
The system SHALL load quest definitions from JSON data and track each quest through `LOCKED`, `AVAILABLE`, `ACTIVE`, and `COMPLETED` states with ordered objective steps supporting NPC dialogue, item collection, district arrival, and cross-era interaction conditions.

#### Scenario: Accepting and advancing a multi-step cross-era quest
- **WHEN** the player accepts an available quest through NPC dialogue and completes its current step objective (including switching to 2008 or 2026 to satisfy a condition)
- **THEN** the quest automatically advances to the next objective step, displays a brief objective update toast, and transitions to `COMPLETED` once the final step is finished

#### Scenario: Tracking one active quest among multiple storylines
- **WHEN** multiple quests are active simultaneously and the player selects a different tracked quest
- **THEN** the HUD objective tracker and directional compass switch to point toward the newly selected quest's current target location

### Requirement: GTA-style HUD objective tracker and directional compass
The system SHALL display the currently tracked quest title and concise objective text on the HUD along with a lightweight top directional compass indicator showing bearing and distance to the active waypoint.

#### Scenario: Waypoint updates dynamically with player movement and era
- **WHEN** a quest is tracked and has an active target in the town world
- **THEN** the compass indicator updates its horizontal bearing and meter distance continuously as the player turns or moves, and indicates when the target requires switching to the other era

#### Scenario: Non-intrusive mobile and photo-mode compatibility
- **WHEN** the player enters photo mode or plays on Android
- **THEN** the quest tracker and compass hide cleanly in photo mode and position themselves without overlapping Android touch controls

### Requirement: Backward-compatible Save Version 2 persistence
The system SHALL extend save serialization to `SAVE_VERSION = 2` to persist quest states, active tracked quest, NPC story flags, unlocked fast-travel landmarks, and last town world position, while seamlessly loading and upgrading existing `SAVE_VERSION = 1` save files.

#### Scenario: Upgrading a v1.1.0 save file
- **WHEN** the game loads an existing `SAVE_VERSION = 1` save file containing triggered memory objects and backpack items
- **THEN** all previously collected memory objects, backpack items, travel count, and ending flags are preserved losslessly and new v2 fields initialize to valid defaults

#### Scenario: Preserving original 10-object homecoming ending compatibility
- **WHEN** the player triggers all 10 original memory objects and returns to Tianliu Village
- **THEN** the original homecoming ending condition remains intact and unaffected by optional side storylines
