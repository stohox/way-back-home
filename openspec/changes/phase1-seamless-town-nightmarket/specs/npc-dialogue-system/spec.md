# Spec Delta

## Purpose

提供双年代可交互 NPC 实体框架与数据驱动分支对话系统，使张塝镇的居民能够根据 2008 与 2026 年代变化呈现不同形象、站位、任务状态与互动对话选项，并完整适配桌面与移动端操作。

## ADDED Requirements

### Requirement: Dual-era interactive NPC entities
The system SHALL allow NPC entities to be placed in any town district or scene using the existing interaction detection layer, supporting era-specific visibility, visual models, idle/talk animations, and automatic orientation toward the player during interaction.

#### Scenario: Interacting with an NPC in 2008 vs 2026
- **WHEN** the player aims at or approaches an NPC within interaction range and presses the interact input (`E` or mobile interact button)
- **THEN** the HUD shows the NPC's localized prompt before interaction, and upon trigger the NPC turns smoothly toward the player and opens the dialogue matching the current era

#### Scenario: NPC appearance and availability change across eras
- **WHEN** the player switches between 2008 and 2026 in the presence of an era-variant NPC
- **THEN** the NPC switches to its target-era model, position, and availability state (hidden and non-interactable if absent in the target era)

#### Scenario: Overhead quest status indicator
- **WHEN** an NPC has an available quest to offer or an active quest ready to turn in
- **THEN** the NPC displays a readable overhead indicator (`!` for available, `?` for turn-in) that updates immediately when quest state changes

### Requirement: Data-driven branching dialogue system
The system SHALL load NPC dialogue trees from structured JSON data, supporting speaker attribution, sequential dialogue lines, conditional branches based on era, quest state, or inventory items, and 2–3 selectable player response options.

#### Scenario: Selecting a dialogue option with side effects
- **WHEN** the player chooses a dialogue option configured with actions (such as accepting a quest, receiving an item, setting a story flag, or triggering a stall action)
- **THEN** the system executes those side effects once, advances to the target dialogue node, and closes the dialogue cleanly when reaching an end node

#### Scenario: Input handling and safety during dialogue
- **WHEN** an NPC dialogue is active
- **THEN** player movement and era-switching hotkeys are locked, the mouse cursor becomes visible on desktop (or large touch option buttons display on Android), and player control restores cleanly upon dialogue completion

#### Scenario: Graceful fallback for missing dialogue entries
- **WHEN** an NPC references a dialogue identifier missing from data files
- **THEN** the system logs an error and displays a short fallback line instead of crashing or leaving player input permanently locked
