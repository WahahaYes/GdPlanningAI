# Codebase Overview

Where things live in the GdPlanningAI repository, for contributors. It covers the folder layout, the addon's files, how Rust and GDScript work together, what happens at run time, and how to build and test. Read it first, then [ALGORITHM.md](ALGORITHM.md), then the examples.

[AUTHORING_GUIDE.md](AUTHORING_GUIDE.md) covers writing behaviors, and [ARCHITECTURE.md](ARCHITECTURE.md) has the class diagrams.

______________________________________________________________________

## 1. Repository layout

| Path                | Purpose                                                                                                                      |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `addons/`           | The plugin. `addons/GdPlanningAI/` is the installable addon.                                                                 |
| `docs/`             | Project documentation (listed in the README).                                                                                |
| `examples/`         | Demo scenes (2D hunger and campfire, 3D campfire, character showcase).                                                       |
| `script_templates/` | Godot script templates for subclassing `Action`, `Goal`, `GdPAIObjectData`, and others.                                      |
| `scripts/`          | Developer scripts (necro checks, docs generation, addon packaging, release tooling, Godot/addon install, compat smoke test). |
| `test/`             | GUT GDScript test suite (`test/unit/`, `test/integration/`).                                                                 |
| `media/`            | The README's illustrations and the brand logos.                                                                              |

Other files at the root:

- `Makefile` runs builds, tests and checks ([section 5](#5-build-system)).
- `project.godot` is the dev project, on the pinned Godot 4.7. The addon itself supports 4.2 ([section 2.1](#21-godot-version-floor)).
- `addons.jsonc` lists third-party addons, `gut` v9.6.0 and `GdTimeMachine` on `main`.
- `.pre-commit-config.yaml` configures the commit hooks, run with prek.

______________________________________________________________________

## 2. Addon files

`addons/GdPlanningAI/` is the folder copied into a user's project.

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

- `plugin.gd` is an `@tool` `EditorPlugin`. It only registers the `GdPAIAutoload` autoload, in `_enter_tree`.
- `gdpai_autoload.gd` creates the `GdPAIPlanScheduler` in `_ready` and applies the log level from `plugin.cfg`. Every frame, `_process` calls `process_callbacks()`, which passes results and callback requests between the planner threads and the main thread.
- `gdplanningai.gdextension` declares the entry symbol `gdext_rust_init` and loads the platform's library from `bin/{linux,macos,windows}/`. Its `compatibility_minimum` is the oldest supported Godot.
- `GdPAIBlackboard`, `SimObjectProxy` and `GdPAIPlanScheduler` are Rust classes registered through the `.gdextension`. They have no `.gd` file.

### 2.1 Godot version floor

The addon supports Godot 4.2 and newer. `rust/Cargo.toml` builds against the `api-4-2` feature, and the `.gdextension` sets `compatibility_minimum = "4.2"`. `make test-compat` and the CI `compat` job run `test/compat/smoke.gd` on Godot 4.2, which exercises the shipped library and the GDScript it calls.

The rest of the repository needs a newer Godot. `global.json` pins the development engine, 4.7.2.

- `project.godot` uses 4.7 features and 4.4+ UID paths.
- GUT and GdTimeMachine need a newer editor.
- The 2D example prefabs use `TileMapLayer` (4.3+) in format-4 scenes (4.4+).

These are for development only. The addon and `script_templates/` keep to the 4.2 API. The `godot` CI matrix runs 4.7 on Linux, Windows and macOS, and the `compat` job covers 4.2.

______________________________________________________________________

## 3. Rust and GDScript

The planner is written in Rust. Everything users write is GDScript.

### 3.1 GDScript API

Everything under `scripts/` is the user-facing API. Users subclass `Action`, `Goal`, `GdPAIObjectData`, `Precondition`, `RequirementSpec`, `ProvisionSpec`, `PropertyUpdater`, `GdPAIBehaviorConfig` and `GdPAIAgentConfig`. `GdPAIAgent` and `GdPAIWorldNode` are the run-time nodes. `GdPAIRustBridge` converts GDScript objects into data the engine reads. [API.md](API.md) lists every class.

### 3.2 Rust planning engine

The crate `gdplanningai-rust` lives in `addons/GdPlanningAI/rust/`. It uses edition 2024 and builds as both `cdylib` and `lib`. It depends on `godot` (gdext), built against the oldest supported Godot through an `api-4-N` feature, and on `rayon` for its thread pool. The entry point `GdPlanningAIExt` calls `logger::init_log_channel()` at `InitLevel::Servers`.

### 3.3 How the two languages talk

1. `GdPAIRustBridge.serialize_actions()` and `serialize_goals()` turn actions and goals into dictionaries that hold their `Callable`s.
1. `GdPAIPlanScheduler.submit_plan` registers those callables, copies the blackboards and starts the search on a Rayon worker.
1. Each frame, `GdPAIAutoload._process()` calls `scheduler.process_callbacks()`. It answers the worker's callback requests on the main thread and delivers finished plans to `agent._on_plan_ready(dict)`.

[ALGORITHM.md](ALGORITHM.md) section 6 covers the protocol, the copies and the threads.

______________________________________________________________________

## 4. Runtime flow

1. **Setup.** `GdPAIAgent._ready()` builds the agent blackboard from `config.blackboard_plan`. It sets `entity` and the `GDPAI_OBJECTS` entry, which lists the entity's children in the `GdPAIObjectData` group. It applies each behavior config with `apply_to_agent`, which adds goals and actions and calls `initialize` on property updaters. It then finds the world node and creates the Rust bridge.
1. **Every frame.** `_process(delta)` runs the property updaters, checks the planning strategy and runs the current plan.
1. **Submit.** `_start_plan_async()` refreshes `GDPAI_OBJECTS` and collects the agent's own actions plus those the world offers. It bumps a generation counter and calls `scheduler.submit_plan(...)` with the limits from `GdPAIAgentConfig` (`max_recursion`, `iteration_budget`, `time_slice_ms`, `max_effect_fallbacks`). The search runs on a background thread.
1. **Plan ready.** `_on_plan_ready(result)` drops results from an older submission, using the generation counter. It unpacks the plan into `{action_chain, bindings_by_position}`, sets the current goal from `result.goal_index` and clones the actions with `clone_for_plan()`.
1. **Run.** A plan runs in three phases.
   - Pre. Every action's `pre_perform_action` runs. Any FAILURE aborts the plan.
   - Action. The current action's `perform_action(agent, delta)` returns SUCCESS to advance, RUNNING to stay, or FAILURE to abort.
   - Post. Every action's `post_perform_action` runs as cleanup, always.

______________________________________________________________________

## 5. Build system

`make help` lists every target. The root `Makefile` runs tests, checks and docs. `addons/GdPlanningAI/rust/Makefile` builds the library (`build-release`, `build-debug`) and runs `cargo test`.

Every Rust target sets `RUSTFLAGS` with `--remap-path-prefix`, so built binaries hold no local paths. Build through these targets. A plain `cargo` call uses other flags and rebuilds everything.

### Building the library

`make build-release` builds the library for the current OS and copies it into `addons/GdPlanningAI/bin/<platform>/`. The `.gdextension` loads the right file for the platform (`.so`, `.dll` or `.dylib`).

Built libraries are never committed. `bin/` ignores them, a commit hook rejects them, and CI runs the hooks on every file. So a fresh clone has no library. Build it with `make -C addons/GdPlanningAI/rust build-release` before running the editor or the GDScript tests, and again after any Rust change or pull. A mismatched library causes a startup warning and fails `test_engine_version`.

Release binaries come from CI (`build.yml`). Linux and macOS build on their own runners, macOS as a universal binary (`lipo` of aarch64 and x86_64). Windows builds natively with MSVC. The release workflow packs these builds into `GdPlanningAI-X.Y.Z.zip`.

______________________________________________________________________

## 6. Testing

There are two independent suites, plus a smoke test on the oldest supported Godot. [BEHAVIORS.md](BEHAVIORS.md) names the tests that prove each behavior, and nothing in a test refers back to it.

`make test-compat` runs the smoke test on Linux, as the CI compat job does. It installs the Godot named in `compatibility_minimum`, lays out the addon as the release zip does in a throwaway project, and runs `test/compat/smoke.gd`. One agent plans and runs a two-step chain. GUT is not used there, because it needs a newer Godot.

### GDScript suite (GUT)

`.gutconfig.json` points GUT at `res://test` and its subfolders. `make test-godot` runs it headless.

- `test/unit/` covers blackboard and `SimObjectProxy` operations, agent config (strategy switching, failure backoff, log level), and single example classes (`GoToAction`, pickup, the hunger and fire goals).
- `test/integration/` covers the async planner (empty plans, satisfied goals, cheapest plan, cancelling stale submissions) and requirement/provision chaining.
- `test_scene_scenarios.gd` runs each case in `test/scenarios/scenes.cfg`. Every scene must load and settle. `hunger_basic_2d` and `campfire_2d` run sped up until each action in their loop has completed.
- `test_example_scenes.gd` holds checks that look inside a scene, such as the camera rig, the guide and home-fire pairs.
- End-to-end multi-agent cases (`e2e=true`) run only in `make test-e2e`, which CI runs on the Linux leg of the godot job. Each runs a minute at 60 fps. Every agent must have finished plans, nobody may starve, and every fire must keep burning.

### Rust suite

The tests are in `addons/GdPlanningAI/rust/tests/`, with helpers in `common/mod.rs`. Run them with `make test-rust`.

- Tests build engines through `PlannerEngine::new`, as the scheduler does. A responder thread in `common` answers callbacks, so no Godot is needed.
- Planner cases are data, one `tests/scenarios/<subject>.toml` per subject, run by `tests/scenarios.rs`. `tests/scenarios/README.md` describes the format.
- The other test files cover what fixtures cannot express, such as time slices, budgets, cancellation, callback counts, logging and the debug tree.
- Unit tests sit beside the code only for private kernels: the effect, precondition and requirement evaluators, the snapshot diff-back, and the scheduler's helpers, which only Godot can run.

### Coverage

`make test-rust-coverage` measures `src/` under the Rust tests. `make -C addons/GdPlanningAI/rust coverage-behavioral` (Linux) measures it under the GUT and e2e suites, with an instrumented library. CI uploads both to Codecov (flags `rust-tests` and `behavioral`) as a signal, never a gate.

______________________________________________________________________

## 7. Developer tooling

- `make necro` checks every file against `necro.yaml`. It runs formatters, linters, Godot's compile checks and the house rules in `scripts/`. `make necro-fix` applies the fixes it can. The Godot rules need the built library and `make addons-install`.
- `necro/header.txt` is the license header every source file opens with. `make necro-fix` writes it.
- Commit hooks are in `.pre-commit-config.yaml`, run with prek. CI is in `.github/workflows/`. Tests are run by hand and in CI.
- `project.godot` has no main scene. Run scenes directly.
