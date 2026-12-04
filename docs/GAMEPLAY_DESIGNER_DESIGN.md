# Pixel Forge Studio v1.1 — Gameplay Designer (Architectural Blueprint)

**Status:** Design Specification (starting point for **Pixel Forge Studio v1.1**; **not** implemented in v1.0.2)  
**Target Products:** `addons/pixel_forge_gameplay/` + `addons/pixel_forge_studio/` (Editor-only) paired with minimal additive extensions in `addons/pixel_forge/` (Runtime Framework v5.2+)

---

## 1. Core Concept

**Gameplay Designer is a toolkit for designing, simulating, balancing, and debugging gameplay mechanics — not just a visual property inspector for GAS resources.**

In **Studio v1.0.2**, the `Gameplay` Main Screen intentionally stays honest about its scope:
- It renders a **read-only Ability Structure Overview** derived from the flat declarative fields of `PFGameplayAbility`.
- Its **Activation Tester** is explicitly scoped as an isolated single-shot check (`requirements`, `costs`, `cooldown`, `commit`) on fixed sandbox attributes (`health=100, stamina=100, mana=100`), without simulating async `PFAbilityTask` lifecycles, periodic `PFGameplayEffect` ticks, or target interactions.
- Its **Live Debugger** inspects current multi-actor `PFAbilitySystemComponent` snapshots (`pixel_forge:gameplay_snap`), without causal history or transaction replay.

**Studio v1.1** upgrades this workflow into a complete closed-loop design environment:

```text
Author (Ability Composer & Balance Table)
   │
   ▼
Simulate (Deterministic Multi-Actor Gameplay Simulation Lab)
   │
   ▼
Verify (Tag Matrix, Breakpoint & Stacking Audits)
   │
   ▼
Debug Live (Causal Transaction & Gameplay Trace in Godot Debugger)
```

---

## 2. Non-Negotiable Architectural Guardrails (Inherited from v1.0.2)

1. **Native Godot Editor Extension Only:** No monolithic shell, no duplicate Inspector, no duplicate FileSystem browser, no custom global Theme. Every authored resource and step edits through **Godot's native Inspector** and **native `EditorUndoRedoManager`**.
2. **100% Universal / Zero Showcase Coupling:** Zero hardcoded references to any specific game (`res://game/`, actor names, or presets). Must work out-of-the-box in a clean third-party Godot project.
3. **Strict Dependency Direction:**
   - `addons/pixel_forge/` (Runtime Framework) **NEVER** imports, preloads, or references Studio.
   - Any new runtime data resource (such as `PFAbilityPlan`) lives in `addons/pixel_forge/gameplay/` so games ship without Studio.
   - Simulation and trace features incur **zero runtime overhead** in release builds (`OS.is_debug_build()` + `EngineDebugger.is_active()` guards).
4. **Full Backward Compatibility:** Existing flat declarative `PFGameplayAbility` `.tres` assets and GDScript subclasses (`_on_activate`, `_on_tick`, `_on_event`, `_on_cancel`, `_on_end`) continue working identically without migration.

---

## 3. Four Pillars of Pixel Forge Studio v1.1 — Gameplay Designer

### Pillar I — Real Ability Composer (Data-Driven Execution Plans)

#### Why v1.0.2 Cannot Edit Arbitrary Ability Flows
In Framework v5.1.1, `PFGameplayAbility._on_activate()` executes a fixed declarative sequence (self effects -> cues -> movement impulse -> optional single `play_animation` + `wait_animation_event` -> single `_execute_declarative_trigger` -> `wait_animation_completed`). Multi-stage mechanics (e.g., windup -> channel -> conditional combo/branch -> delayed projectile -> conditional refund on interrupt -> secondary cue) currently require writing a GDScript subclass.

#### v1.1 Solution: Composable `PFAbilityPlan`
Inside the `Gameplay` Main Screen, replace the read-only structure summary with an interactive **Ability Composer** operating on an optional `execution_plan: PFAbilityPlan` resource (while still displaying a clear read-only fallback view for flat abilities and offering a one-click **"Convert to Composable Plan"** non-destructive action):

- **Structured Step Palette (No Spaghetti Visual Scripting):**
  Prefer an ordered, nestable **Behavior/Stage Tree** (Sequence, Parallel, Conditional Branch, Race/First-Of) over raw free-form visual programming wires. Each node maps 1:1 to a concrete runtime `PFAbilityTask` or atomic GAS action:
  - **Lifecycle & Flow:** `Sequence`, `Parallel`, `BranchByTagQuery`, `WaitDelay`, `WaitGameplayEvent`, `WaitAnimationEvent`, `EndAbility`, `CancelAbility`.
  - **GAS Operations:** `CommitCostAndCooldown`, `ApplyEffectToSelf`, `ApplyEffectToTargets`, `RemoveEffectsByTag`, `GrantTemporaryTags`, `SendGameplayEvent`.
  - **2D Targeting & Combat Bridge:** `AcquireTargets2D` (`PFTargetingQuery2D`), `TriggerAttackDefinition` (`PFAttackDefinition`), `SpawnProjectile`, `ApplyMovementImpulse`.
  - **Presentation:** `PlayAnimationClip`, `ExecuteGameplayCue`, `AddDurationGameplayCue`.
- **Native Inspector + Stable Identity Proxies:**
  - Every step in `PFAbilityPlan` is a real `Resource` (`PFAbilityStep`), selected directly in **Godot's Inspector** (no index-fragile dictionary proxies needed).
  - Reordering, inserting, wrapping into `Sequence`/`Parallel`, duplicating, or deleting steps uses compound `EditorUndoRedoManager` actions with full `Ctrl+Z` / `Cmd+Z` support.
- **Live Validation:**
  - Detect unreachable steps after `EndAbility`, `Commit` missing when `commit_policy == EXPLICIT_TASK`, `WaitAnimationEvent` without a preceding `PlayAnimationClip`, missing `targeting_query` before `ApplyEffectToTargets`, and invalid/unregistered Gameplay Tags.

---

### Pillar II — Deterministic Gameplay Simulation Lab

Upgrade v1.0.2's single-shot `Activation Tester` into a real **Gameplay Simulation Lab** running inside an isolated `World2D` / `PFGameplayClock` sandbox (never touching open scenes or mutating `.tres` assets):

- **Scenario Setup (Reusable `PFSimulationScenario` Resource or Ephemeral Preset):**
  - **Caster Configuration:** Initial `PFAttributeSet` values (`health`, `max_health`, `stamina`, `mana`, `armor`, custom game attributes), initial Gameplay Tags, active buffs/debuffs, and granted abilities.
  - **Target Roster:** 0, 1, or N dummy targets (configurable position/distance in 2D, attributes, immunity/blocking tags, active effects) so `PFTargetingQuery2D`, `target_effects_on_trigger`, AoE, and stacking policies execute identically to live gameplay.
  - **Seeded Determinism:** Uses `PFDeterministicRng` with an editable seed so crit/chance executions and tie-breaks are 100% reproducible.
- **Interactive Time Controls:**
  - `Play`, `Pause`, `Step +16ms (1 tick)`, `Step +100ms`, `Run 5.0s`, `Reset Scenario`.
  - Manual mid-simulation triggers: `Activate Ability`, `Send Gameplay Event`, `Inject Animation Event`, `Cancel / Interrupt Caster`, `Apply External Effect`.
- **Visual Simulation Output:**
  - **Attribute Curves Over Time:** Compact plot of Caster & Target attributes (`health`, `stamina`, `mana`, `poise`, DPS) across simulated seconds.
  - **State Timeline Swimlanes:** Active Ability phases, Cooldown bars, Active `PFGameplayEffect` durations & stack counts, Granted Tag lifespans, Periodic tick markers, and Gameplay Cue triggers.
  - **Step-by-Step Event Log:** Exact tick, `game_time`, `PFGameplayTransaction` outcome, modifier math breakdown (base -> add -> multiply -> override -> clamp), and stacking resolution (`ADD_STACK`, `REFRESH_DURATION`, `KEEP_STRONGEST`, `APPLY_OVERFLOW_EFFECT`).

---

### Pillar III — Balance Database & Gameplay Tag Matrix

Designers balancing 20–200 abilities and effects cannot tune numbers efficiently one Inspector resource at a time.

- **Balance Table View (Tab inside `Gameplay` Main Screen):**
  - Reads directly from `PFStudioResourceIndex` (zero showcase hardcoding, scoped by project folder or Actor ownership).
  - Switchable tables:
    1. **Abilities Table:** `ability_id`, `activation_policy`, `costs`, `cooldown_sec`, `duration_sec`, `commit_policy`, `required_tags`, `blocked_tags`, linked `self_effects` / `target_effects`, computed theoretical **Cost/sec** and **Max Casts/min**.
    2. **Effects Table:** `effect_id`, `duration_policy`, `duration_sec`, `period_sec`, `stacking_policy`, `max_stacks`, modifier deltas, computed **Total Magnitude / Full Duration** & **Magnitude/sec (DPS/HPS)** at 1 stack and `max_stacks`.
    3. **Combat Attacks Cross-View (Optional when Combat present):** `attack_id`, Startup/Active/Recovery frame totals, `base_damage`, `poise_damage`, `stamina_cost`, linked `PFGameplayEffect` payloads.
  - Inline cell edits mutate the real `.tres` resource through `EditorUndoRedoManager` and mark dirty through `PFStudioDocumentManager`.
  - Filtering, multi-column sorting, and one-click CSV/Markdown balance report export.
- **Tag Interaction Matrix & Dependency Auditor:**
  - Matrix showing which Abilities/Effects **Grant**, **Require**, **Block**, **Cancel**, **Dispel (`remove_effects_with_tags`)**, or grant **Immunity (`immunity_tags`)** for every Gameplay Tag in the project.
  - Automatic design diagnostics:
    - **Dead Requirements:** Tag required by an Ability/Effect, but never granted anywhere in indexed resources.
    - **Orphan Immunity / Dispel:** Immunity/removal tag with zero producers.
    - **Contradictory Gate:** Ability requiring a tag that is simultaneously blocked by its own `blocked_tags` or parent tag hierarchy.
    - **Unreachable Overflow Effect:** `overflow_policy == APPLY_OVERFLOW_EFFECT` with `overflow_effect == null`.

---

### Pillar IV — Unified Causal Gameplay Debugging (Godot Debugger)

Extend v1.0.2's multi-actor live snapshot tab (`Pixel Forge` in Godot `Debugger`) with causal tracing:

- **Causal Trace Stream (`pixel_forge:gameplay_trace`):**
  - Bounded ring buffer of structured gameplay events per `actor_key`:
    - `ABILITY_ACTIVATION_REJECTED` (with exact `reason_code`, blocking tag + **which active effect/ability granted that blocking tag**, missing attribute delta, remaining cooldown).
    - `TRANSACTION_COMMITTED` / `TRANSACTION_ROLLED_BACK` (cost atomicity audit).
    - `EFFECT_APPLIED` / `EFFECT_STACKED` / `EFFECT_PERIODIC_TICK` / `EFFECT_DISPELLED` / `EFFECT_EXPIRED`.
    - `TAG_COUNT_CHANGED` (delta + exact source label).
    - `CUE_EXECUTED`.
- **Cross-Domain Correlation:**
  - Click a Combat Hit (`pixel_forge:combat_hit`) in the `Combat` debugger sub-tab -> highlight the exact `PFGameplayEffect` applications and Attribute deltas triggered at that `world_simulation_tick` in the `Gameplay` sub-tab.
- **Pause-and-Inspect Capture:**
  - Snapshot Freeze toggle inside the Debugger panel so designers can inspect fast 1-frame interactions without losing the ring buffer while the game continues running.

---

## 4. Minimal Runtime Extensions Required in Framework v5.2+ (NOT Implemented in v1.0.2)

To keep Studio 100% decoupled from gameplay execution while avoiding fake editor-only logic, **only four minimal, additive, Studio-free runtime additions** are required in `addons/pixel_forge/gameplay/`:

| # | Runtime Addition (`addons/pixel_forge/gameplay/`) | Purpose | Impact on Existing v5.1.1 API |
| :--- | :--- | :--- | :--- |
| 1 | **`PFAbilityPlan` + `PFAbilityStep` (`Resource` classes)** + optional `@export var execution_plan: PFAbilityPlan = null` on `PFGameplayAbility` | Allows `PFGameplayAbility._on_activate()` to compile and run a data-authored `PFAbilityTask` tree natively at runtime without requiring GDScript subclasses. | **100% additive.** When `execution_plan == null`, `_on_activate()` executes the exact existing v5.1.1 declarative path unchanged. |
| 2 | **`PFGameplayTraceBuffer` (opt-in debug ring buffer on `PFAbilitySystemComponent`)** | Records causal events (activation rejection sources, effect stack/tick/dispel events, transaction commit/rollback) and forwards batched deltas via `EngineDebugger.send_message("pixel_forge:gameplay_trace", ...)` strictly when `OS.is_debug_build() and not Engine.is_editor_hint() and EngineDebugger.is_active()` (or when explicitly enabled in a Simulation Lab instance). | **Zero release overhead.** Disabled by default unless debugger or simulation flag is active. |
| 3 | **`PFGameplaySimulationRunner` (`RefCounted` runtime harness)** | Encapsulates deterministic multi-actor `PFGameplayClock` + `PFDeterministicRng` stepping, synthetic animation-event injection, and structured timeline frame recording. Lives in Framework so both Studio Simulation Lab AND headless automated game balance tests can run the exact same simulation engine. | **100% additive.** Reuses existing `PFAbilitySystemComponent`, `PFGameplayEffect`, `PFTargetingQuery2D`, and `PFAbilityTask`. |
| 4 | **`PFGameplayEffect.estimate_balance_summary()` / `PFAttributeModifier.evaluate_preview()` helpers** | Deterministic pure read-only helpers computing single-tick, full-duration, and max-stack attribute impact without duplicating modifier math inside Studio. | **100% additive.** Pure read-only methods on existing `Resource` classes. |

### Explicitly NOT Required in Runtime
- **No** node-graph visual coordinates stored in runtime logic (if a graph layout ever exists, store editor metadata only under optional `metadata["editor_layout"]` or sidecar, never affecting gameplay).
- **No** Studio imports, editor signals, or `EditorInterface` references anywhere in `addons/pixel_forge/`.
- **No** changes to `PFGameplayTransaction` semantics or `PFAbilityInstance` ownership contracts.

---

## 5. Phased Implementation Plan for Studio v1.1

1. **Phase 1 — Minimal Framework v5.2 Runtime Foundation:**
   - Implement `PFAbilityPlan` + core `PFAbilityStep` subclasses + runtime compiler to `PFAbilityTasks` in `addons/pixel_forge/gameplay/plans/`.
   - Implement `PFGameplaySimulationRunner` and opt-in `PFGameplayTraceBuffer`.
   - Verify with headless Framework QA (`G25–G34`) and zero regression on `G01–G24`, `C01–C32`, `T1–T43`.
2. **Phase 2 — Ability Composer UI (Native `Gameplay` Main Screen):**
   - Step tree editor with drag-reorder, `Add Step`, `Wrap in Sequence/Parallel`, `Delete`, native Godot Inspector selection of `PFAbilityStep`, full `EditorUndoRedoManager`, and non-destructive flat-to-plan conversion.
3. **Phase 3 — Gameplay Simulation Lab:**
   - Multi-actor scenario editor, deterministic clock controls (`Play/Pause/Step/Reset`), manual event/cancel injection, attribute curve plot, and effect/tag swimlane timeline.
4. **Phase 4 — Balance Database & Tag Interaction Matrix:**
   - Indexed tabular editor for Abilities & Effects with inline undoable edits, Tag Matrix conflict/dead-tag diagnostics, and CSV/Markdown export.
5. **Phase 5 — Causal Debugger Trace & Clean-Project Verification:**
   - Upgrade `PFStudioDebuggerPlugin` + `PFStudioDebuggerSessionModel` to ingest `pixel_forge:gameplay_trace` and cross-link with `pixel_forge:combat_hit`.
   - Validate all v1.1 workflows in a fresh clean third-party Godot project with zero showcase files and full graphical Godot Editor visual QA.
