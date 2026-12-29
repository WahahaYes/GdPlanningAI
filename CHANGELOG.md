# Changelog

## Unreleased

- **Runnable examples download.** Each release also attaches `GdPlanningAI-examples-X.Y.Z.zip`, a Godot project with the example scenes and the built addon, so the examples run without a Rust toolchain.

### For contributors

- **The repository's project moves to Godot 4.8.** Development, CI and the examples download use 4.8. The addon still supports 4.2 and newer. The exit crash after a project's first headless import, listed under 1.0.0's known issues, also happens on 4.8.
- **necro 0.6.0 runs Godot's own analyzer.** `make necro` and the commit hook now report scripts Godot can't load and the warnings `project.godot` turns on, so they need the pinned Godot on `PATH` (or `$GODOT`), the built library and the addons (`make addons-install`). CI's precommit job builds a debug library for it.
- **necro 0.6.1 checks the behavior catalog.** Its behaviors pack replaces `scripts/check_behaviors.py`. `docs/BEHAVIORS.md` names the tests that prove each entry, and tests, fixtures and scene cases no longer name entries, so planner fixtures are named for their subject.
- **`scripts/` is checked by necro's Python packs.** Ruff, ty type checking, annotations, docstrings, pathlib and a complexity limit replace the ruff hooks; ruff and ty come pinned with necronomicon.
- **Goal fallback is covered.** `goals-by-priority` now has cases where the highest-reward goal has no plan and the agent falls through to a lower-reward one, and where no goal has a plan and the job fails.

## 1.0.0 - 2026-11-16

- **The API is stable.** [docs/API.md](docs/API.md) lists the public API, and from 1.0 it changes only under semantic versioning. Plumbing tagged `@experimental` (the Rust bridge, the spec subclasses and `to_bridge_dict`, the scheduler's job control, `Action`'s state cleanup) is listed apart as internal: reachable, but not covered by semver.
- **Breaking: renames for 1.0.** Update your scripts:
  - `Action.get_action_cost()` is `get_cost()` and `Goal.compute_reward()` is `get_reward()`; rename the overrides in your actions and goals.
  - `GdPAIAgent.manually_start_plan()` is `request_plan()`.
  - `GdPAIUTILS` is `GdPAIUtils`.
  - Precondition constructors: `*_geq_than` is `*_at_least`, `*_leq_than` is `*_at_most` (agent, world state and world object), and `check_is_object_valid` is `object_is_valid`. `world_state_property_not_equal_to` is new, so every target has the full set.
- **Breaking: `plan_delivered` passes the plan, not the planner's result.** The signal is now `plan_delivered(success: bool, goal: Goal, plan: Array[Action], cost: float)`; handlers that read `result["success"]` take the arguments instead, and a failure passes `null`, an empty plan and `0.0`.
- **Blackboard keys as constants.** `GdPAIAgent.KEY_ENTITY` (`"entity"`) and `GdPAIAgent.KEY_OBJECTS` (`"GDPAI_OBJECTS"`) name the keys the agent and world node write; the values are unchanged.
- **Go To gives up when the NPC stops getting closer.** An NPC that keeps moving without shortening its path for `GoToAction.PROGRESS_WINDOW` (3 s), for example jostled near a crowded target, now arrives if it is near the path's end and otherwise fails and replans, instead of walking forever.
- **No save prompt after a clean editor start.** The plugin registers its autoload only when enabled, not on every launch ([#106](https://github.com/WahahaYes/GdPlanningAI/issues/106)).

### Known issues

- **Godot 4.7 can crash on exit after a project's first headless import with the addon** (`godot --headless --import`). The import itself completes, and later runs exit cleanly. It happens with every godot-rust build we tried, 0.3.0's included, and not on Godot 4.2.

### For contributors

- **`docs/API.md` is generated from the code** (`make api`), and necro fails while it's stale, so a change to the API shows up as a diff in review. It replaces the hand-kept `docs/generated/api-spec.json`.
- **No comments in Godot data files.** A necro rule rejects `;` comments in scenes, resources and config files.
- **Failed CI jobs upload their step logs** (artifact `logs-<job>`).
- **The Godot test targets import first.** `make godot-import` refreshes the class-name cache, so a new `class_name` or a fresh clone no longer leaves GUT running nothing.
- **Godot 4.2 floor documented.** The addon's floor stays 4.2 (the `api-4-2` crate feature and `compatibility_minimum`, smoke-tested by `make test-compat`); the repository's own project, tests and examples use the pinned Godot 4.7, and the docs now say so.
- **Style checks come from necronomicon's packs.** necro 0.5 runs its `rust`, `rust-style`, `gdscript` and `gdscript-style` packs (gdformat, gdlint, `.gd.uid` tracking, the style guide) beside this repo's own rules; `scripts/lint_style.py` and the gdtoolkit wrapper are gone, and the Makefile's GDScript, style and catalog targets fold into `make necro` (check) and `make necro-fix` (spacing fixer, then `necro --fix`). The hook runs `necro --fix` on the changed files, so gdformat fixes are applied and the commit fails until they're re-staged.

## 0.4.0 - 2026-11-06

- **Plan delivery for turn-based games.** `GdPAIAgent` emits `plan_delivered(result)` whenever a plan result is installed, and adds `get_current_action()` and `is_waiting_for_plan()`.
- **Godot 4.2 and newer.** The library is built with godot-rust 0.5 against the Godot 4.2 API, so the addon loads on 4.2 and later (it claimed 4.5); CI tests it on 4.2.
- **Built libraries are no longer in the repository.** Install from the release zip `GdPlanningAI-X.Y.Z.zip`, or build from source with `make -C addons/GdPlanningAI/rust build-release`.
- **Faster planning.** Actions that declare `get_effect_spec` apply their effects in Rust, snapshots are shared instead of copied, and a plan's first step is no longer simulated twice. `GdPAIAgentConfig.max_effect_fallbacks` (default 128) caps GDScript effect calls per search.
- **Clearer logs.** Malformed spec entries now warn instead of being dropped silently, and the freed-object callback notice moved to debug.
- **Objects on a blackboard are read-only in simulation.** Changing one in `simulate_effect` changes the real object for every NPC; see [docs/AUTHORING_GUIDE.md](docs/AUTHORING_GUIDE.md).
- **Example scenes.** The 3D examples get a visual pass (heavier on the GPU), and one switch hides every debug label: `show_debug_text`, the H key or `DebugText.set_shown()`. It replaces `ManyAgentsSpawner3D.hide_debug_labels`.

## 0.3.0 - 2026-10-18

- **The planner is written in Rust.** Searches run on background threads, off the main thread; agents, goals and actions are still written in GDScript. The addon now needs its native library, so a release ships `GdPlanningAI-X.Y.Z.zip` with Linux, Windows and macOS (universal) binaries in `addons/GdPlanningAI/bin`. GitHub's own source archives hold Git LFS pointers instead of binaries, so install from the zip. [docs/ALGORITHM.md](docs/ALGORITHM.md) explains how a plan is found.
- **macOS support.** The universal macOS library is new; before this release no macOS binary was shipped.
- **Library version check.** The Rust library reports its version (`GdPAIPlanScheduler.get_engine_version`), and the addon warns at startup when it differs from `plugin.cfg`, which means a stale or mismatched binary.
- **Planning is cheaper and steadier.** Verified steps are reused across branches that share a chain prefix, branch snapshots are shared instead of cloned, each planning cycle has a time slice (`time_slice_ms`), and finished engines are freed off the main thread. A failed plan backs off before the agent plans again (`failure_backoff`), and the backoff clears on success.
- **Plans are checked more carefully.** Verification re-checks custom action preconditions and the goal after the last action, an action that only serves the goal is placed at the end of the chain, plans with open requirements are never chosen as the best plan, and goals are processed by priority. Provisions and bindings chain through the plan, so plan costs use the binding that execution uses, and the example wander action plans as a step instead of a simulated position.
- **Debugging.** `GdPAIPlanScheduler.get_debug_tree(agent)` prints the agent's last planning search, including which precondition failed verification. Log verbosity is one level in `plugin.cfg` (`log_level`, 0 to 3), and each plan logs a one-line `RESULT` summary. The interactive debugger tab from 0.2.0 is gone and has not been brought back.
- **Breaking: custom preconditions are created inline.** Build one with `Precondition.custom(func(blackboard, world_state): ...)` directly in an `append()` call, instead of making an object and setting `eval_func` first. Existing code that sets up preconditions the old way needs updating.
- **New 3D examples and a rewritten tutorial.** `campfire_3d`, `campfire_large_3d` (agents tend fires in pairs, with navmesh carving around campfires and wood piles) and `agent_showcase_3d`, alongside the 2D scenes. The docs are rewritten: the authoring guide with the timing contract of every GDScript hook, the examples as a tutorial with a reading order, and the planning algorithm.
- **Release archive.** Each release attaches `GdPlanningAI-X.Y.Z.zip`, the addon with its binaries for all three platforms.

### For contributors

- **CI.** Every PR runs the hooks in `.pre-commit-config.yaml`, Rust format, clippy and tests, and the GUT suite on Linux, Windows and macOS against binaries built in the job. One `ci` check gates merging into main.
- **Releases are one command.** `scripts/release.sh X.Y.Z` bumps `plugin.cfg`, `Cargo.toml` and `Cargo.lock`, opens and merges the release PR, tags it, and the tag builds and publishes the release.
- **Quiet and verbose tests.** `make test`, `test-rust` and `test-godot` keep their short output; CI runs `test-rust-verbose` and `test-godot-verbose` for full logs.
- **Rust toolchain pinned** in `addons/GdPlanningAI/rust/rust-toolchain.toml`, and the Godot version in `global.json`.
