# Codebase Overview

Where things live in the GdPlanningAI repository, for contributors: the folder layout, the addon's files, how the Rust engine and the GDScript code work together, what happens at runtime, and how to build and test. Read it first, then ALGORITHM.md, then the examples.

For the search itself, see [ALGORITHM.md](ALGORITHM.md); for class diagrams, [ARCHITECTURE.md](ARCHITECTURE.md); for authoring, [AUTHORING_GUIDE.md](AUTHORING_GUIDE.md).

______________________________________________________________________

## 1. Repository layout

The top-level of the repo:

| Path                | Purpose                                                                                                                      |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `addons/`           | The plugin itself: `addons/GdPlanningAI/` is the installable addon.                                                          |
| `docs/`             | Project documentation (listed in the README).                                                                                |
| `examples/`         | Demo scenes (2D hunger and campfire, 3D campfire, character showcase).                                                       |
| `script_templates/` | Godot script templates for subclassing `Action`, `Goal`, `GdPAIObjectData`, and others.                                      |
| `scripts/`          | Developer scripts (necro checks, docs generation, addon packaging, release tooling, Godot/addon install, compat smoke test). |
| `test/`             | GUT GDScript test suite (`test/unit/`, `test/integration/`).                                                                 |
| `media/`            | The README's illustrations and the brand logos.                                                                              |

Other files of note at the root: `Makefile` (see [section 5](#5-build-system)), `project.godot` (the dev project, on the pinned Godot 4.7; the addon floor is 4.2, see [section 2.1](#21-godot-version-floor)), `addons.jsonc` (third-party addon manifest, `gut` v9.6.0 + `GdTimeMachine` tracking `main`), and `.pre-commit-config.yaml` (hooks config, run with prek).

______________________________________________________________________

## 2. Addon files

`addons/GdPlanningAI/` is the Godot addon that gets copied into a user's project. It is also a full Godot project in its own right when opened at the repo root. The key files:

```text
addons/GdPlanningAI/
├── plugin.gd                 # EditorPlugin; registers the autoload singleton
├── plugin.cfg                # Plugin metadata (name, version, log_level)
├── gdpai_autoload.gd         # Autoload singleton GdPAIAutoload
├── gdpai_utils.gd            # GdPAIUtils helpers (get_child_of_type, etc.)
├── gdplanningai.gdextension  # GDExtension config; points at bin/<platform> libs
├── bin/                      # Built Rust shared libraries (linux/macos/windows)
├── rust/                     # Rust planning engine crate (see section 3)
└── scripts/
    ├── gdpai_rust_bridge.gd      # GdPAIRustBridge serialization layer
    ├── gdpai_blackboard_plan.gd  # GdPAIBlackboardPlan resource
    ├── nodes/                    # GdPAIAgent, GdPAIWorldNode, GdPAIObjectData,
    │                             #   GdPAILocationData, GdPAIInteractable
    ├── refcounteds/              # Action, Goal, Precondition, specs, PropertyUpdater
    └── resources/                # GdPAIAgentConfig, GdPAIBehaviorConfig
```

- `plugin.gd` is `@tool extends EditorPlugin`. Its only job is to register the `GdPAIAutoload` autoload in `_enter_tree`.
- `gdpai_autoload.gd` creates the `GdPAIPlanScheduler` in `_ready` and calls `_scheduler.process_callbacks()` every frame in `_process`. This call passes results and callback requests between the background planner threads and the main thread. It also applies the log level from `plugin.cfg`.
- `gdplanningai.gdextension` declares the entry symbol `gdext_rust_init`, `compatibility_minimum` (the oldest supported Godot, equal to the godot crate's `api-4-N` feature; `make test-compat` runs on it), and loads the platform shared library from `addons/GdPlanningAI/bin/{linux,macos,windows}/`.
- The Rust-exposed classes (`GdPAIBlackboard`, `SimObjectProxy`, `GdPAIPlanScheduler`) are registered via the `.gdextension`; they have no `.gd` file.

### 2.1 Godot version floor

The addon's supported floor is Godot 4.2. `addons/GdPlanningAI/rust/Cargo.toml` builds against the `api-4-2` feature and `gdplanningai.gdextension` sets `compatibility_minimum = "4.2"`; both are set to 4.2. `make test-compat` and the CI `compat` job run `test/compat/smoke.gd` on that 4.2 editor, so the shipped library and the GDScript it calls are exercised at the floor.

The repository around the addon is not 4.2. `global.json` pins the development and test engine (4.7.2); `project.godot` carries its 4.7 features (and 4.4+ UID paths), GUT and GdTimeMachine need a newer editor, and the 2D example prefabs (`examples/source_2d/prefabs/scenery.tscn` and `huge_scenery.tscn`) use `TileMapLayer` (Godot 4.3+) in format-4 scenes (4.4+). Those are dev-only: the addon copied into a user's project, and `script_templates/`, keep to the 4.2 API. The `godot` CI matrix runs the pinned 4.7 on Linux, Windows and macOS; the `compat` job is the 4.2 leg.

______________________________________________________________________

## 3. Rust and GDScript

The planner is written in Rust; everything users write is GDScript.

### 3.1 GDScript API (what users write)

Everything under `scripts/` is the user-facing API. Users subclass `Action`, `Goal`, `GdPAIObjectData`, `Precondition`, `RequirementSpec`, `ProvisionSpec`, `PropertyUpdater`, `GdPAIBehaviorConfig`, and `GdPAIAgentConfig` to describe what their agents can do. `GdPAIAgent` and `GdPAIWorldNode` are the runtime nodes. `GdPAIRustBridge` converts GDScript objects into the data the Rust engine reads. [API.md](API.md) lists every class.

### 3.2 Rust planning engine

The Rust crate lives in `addons/GdPlanningAI/rust/`. Crate `gdplanningai-rust`, edition 2024, `crate-type = ["cdylib", "lib"]`. It depends on `godot` (gdext), built against the API of the oldest supported Godot through an `api-4-N` feature, and `rayon` for its thread pool. The GDExtension entry point `GdPlanningAIExt` calls `logger::init_log_channel()` at `InitLevel::Servers`.

### 3.3 How the two languages communicate

`GdPAIRustBridge.serialize_actions()` and `serialize_goals()` turn GDScript actions and goals into dictionaries that embed their `Callable`s; `GdPAIPlanScheduler.submit_plan` registers those callables, snapshots the blackboards and runs the search on a Rayon worker. Each frame, `GdPAIAutoload._process()` calls `scheduler.process_callbacks()`, which answers the worker's callback requests on the main thread and delivers finished plans to `agent._on_plan_ready(dict)`. [ALGORITHM.md](ALGORITHM.md) section 6 covers the protocol, snapshots and threading.

______________________________________________________________________

## 4. Runtime flow

The agent lifecycle, from configuration to execution:

1. **Config to blackboard**: `GdPAIAgent._ready()` builds the agent blackboard from `config.blackboard_plan`, sets `entity` and the `GDPAI_OBJECTS` entry (children in the `GdPAIObjectData` group under the entity), applies each behavior config via `apply_to_agent` (which appends goals/self actions and calls `initialize` on property updaters), finds the world node, and creates the Rust bridge.
1. **Per-frame updates**: `_process(delta)` runs property updaters (hunger decay, stamina regen), checks the planning strategy, and drives plan execution.
1. **Plan submit**: `_start_plan_async()` refreshes `GDPAI_OBJECTS`, collects `self_actions + world-provided actions`, bumps a generation counter, and calls `scheduler.submit_plan(...)` with the serialized actions and goals and the limits from `GdPAIAgentConfig` (`max_recursion`, `iteration_budget`, `time_slice_ms`, `max_effect_fallbacks`). The search runs on a background thread.
1. **Plan ready**: `_on_plan_ready(result)` is generation-guarded so stale results from a superseded submission are discarded. It deserializes the plan into `{action_chain, bindings_by_position}`, sets the current goal from `result.goal_index`, and clones the actions via `clone_for_plan()`.
1. **Execution**: plans run in three phases. **Pre**: every action's `pre_perform_action` runs; any FAILURE aborts the plan. **Action**: the current action's `perform_action(agent, delta)` returns SUCCESS (advance), RUNNING (stay), or FAILURE (abort). **Post**: every action's `post_perform_action` runs as guaranteed cleanup.

______________________________________________________________________

## 5. Build system

`make help` lists every target. The root `Makefile` runs tests, checks and docs; `addons/GdPlanningAI/rust/Makefile` builds the library (`build-release`, `build-debug`) and runs `cargo test`.

Every Rust target sets `RUSTFLAGS` with `--remap-path-prefix`, so the built binaries carry no local paths. Build through these targets; a plain `cargo` call without the flags rebuilds everything.

### Build artifact flow

`make build-release` produces the shared library for the current OS and copies it into `addons/GdPlanningAI/bin/<platform>/`. `gdplanningai.gdextension` loads the platform-appropriate file at runtime (`.so` on Linux, `.dll` on Windows, `.dylib` on macOS). Built libraries are never committed: `bin/` ignores them, a hook in `.pre-commit-config.yaml` rejects them, and CI runs the hooks over every file.

Release binaries are built by CI (`build.yml`): Linux and macOS (universal, `lipo` of aarch64 and x86_64) on their runners, Windows natively with MSVC. The release workflow packages those fresh builds into `GdPlanningAI-X.Y.Z.zip`; nothing under `bin/` is committed or shipped from git, so there is no committed copy to lag the Rust sources.

**Local development:** there is no committed library, so build it for your platform with `make -C addons/GdPlanningAI/rust build-release` before running the editor or the GDScript tests, and again after any Rust change or pull. A mismatched library shows up as a startup warning and as a failing `test_engine_version`. Do not commit the result; CI builds the release binaries.

______________________________________________________________________

## 6. Testing

Two independent suites, plus a smoke test on the oldest supported Godot. Each test proves a behavior listed in [BEHAVIORS.md](BEHAVIORS.md).

`make test-compat` (Linux; the compat job in CI) installs the Godot in `compatibility_minimum`, lays the addon out as the release zip does in a throwaway project, and runs `test/compat/smoke.gd`: one agent plans and runs a two-step chain. GUT is not used there, since it needs a newer Godot.

### GDScript suite (GUT)

Configured by `.gutconfig.json` (`dirs ["res://test"]`, `include_subdirs true`). Run with `make test-godot` (headless GUT via `addons/gut/gut_cmdln.gd`).

- `test/unit/`: blackboard and `SimObjectProxy` property operations; agent config (planning strategy switching, failure backoff, log level); and single example classes (`GoToAction`, pickup, hunger and fire goals).
- `test/integration/`: async planner behavior (empty plans, satisfied goals, cheapest plan selection, cancellation of stale submissions); requirements/provisions chaining (Pickup to Eat, GoTo wildcard chaining, binding sets, cost comparisons); and example scenes as data: `test_scene_scenarios.gd` runs each case in `test/scenarios/scenes.cfg` (every scene loads and settles; `hunger_basic_2d` and `campfire_2d` run sped up until each loop action has completed), and `test_example_scenes.gd` holds the checks that look inside a scene (camera rig, guide, home-fire pairs). End-to-end multi-agent cases (`e2e=true`) run only in `make test-e2e` (CI runs it on the Linux leg of the godot job): a minute each at 60 fps, then every agent must have finished plans, nobody starved and every fire kept burning.

### Rust suite

In `addons/GdPlanningAI/rust/tests/` (plus `common/mod.rs` helpers), run with `make test-rust`. Tests build engines through `PlannerEngine::new`, as the scheduler does, and answer callbacks from `common`'s responder thread, so no Godot runtime is needed. Planner cases are data: `tests/scenarios/<slug>.toml`, one per behavior in BEHAVIORS.md, run by `tests/scenarios.rs` (format in `tests/scenarios/README.md`); the other test files cover what fixtures can't express (time slices, budgets, cancellation, callback counts, logging, the debug tree). The few states `PlannerEngine::new` can't reach are white-box `#[cfg(test)]` modules beside the code.

Coverage: `make test-rust-coverage` measures `src/` under the Rust tests, and `make -C addons/GdPlanningAI/rust coverage-behavioral` (Linux) under the GUT and e2e suites against an instrumented library. CI uploads both to Codecov (flags `rust-tests`, `behavioral`) as a signal, never a gate.

______________________________________________________________________

## 7. Developer tooling

- `make necro` checks every file against `necro.yaml`: formatters, linters, Godot compile errors, and the house rules in `scripts/`. `make necro-fix` applies the fixes it can. The Godot rules need the built library and `make addons-install`.
- `necro/header.txt` is the license header every source file opens with; `make necro-fix` writes it.
- Commit hooks are in `.pre-commit-config.yaml` (run with prek) and CI in `.github/workflows/`. Tests are run by hand and in CI.
- `project.godot` is the dev project, with no main scene: run scenes directly.
