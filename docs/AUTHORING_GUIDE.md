# GdPlanningAI Authoring Guide

How to write goals, actions, world objects and behavior configs. It assumes you know GOAP basics. Goals say what an agent wants, actions say what it can do, and the planner chains actions to reach a goal.

## How Planning Works

You write goals and actions, and the planner decides their order. It starts from a goal's desired state and searches backward for actions whose effects reach it. It then looks for earlier actions that meet those actions' needs.

Prefer built-in preconditions. The planner evaluates them natively during the search. A custom callable makes the planner call back into GDScript for every candidate, which is slower and harder to debug. Built-ins cover any property on the agent blackboard, the world blackboard, or a world object in a known group.

## Goals

A goal returns a reward that grows with urgency, and it declares the state that counts as done.

The reward is computed once per plan request. A hunger goal returns the current hunger (0 to 100), so a starving agent eats before it wanders. A fire goal returns a fixed reward while any campfire is low on fuel and zero otherwise, so a healthy fire is ignored.

The desired state is a list of preconditions. Use `agent_property_less_than("hunger", 15)` for a property of the agent. Use `world_object_property_at_least("CampfireObject", "current_fuel", 60)` for a property of a world object. The planner checks this built-in on its simulated copies of the objects, so it finds that `AddFuelAction` raises `current_fuel` and meets the goal.

Use `Precondition.custom(callable)` only when no built-in can express the check, such as a condition across several unrelated properties. If the check depends on objects that may be freed, use `Precondition.custom_with_deps(callable, [object_refs])`. The planner then confirms the objects still exist before it calls the function.

## Actions

An action has hooks for the planner and the code that runs it in the game.

**Validity checks** decide whether the action is offered at all. They run once, against the starting state. The planner never chains to meet them. Use `Precondition.object_is_valid(ref)` to check that an object still exists, and avoid custom callables here.

**Preconditions** must hold just before the action runs. The planner may add earlier actions to meet them. If an action needs stamina above 20, declare `agent_property_greater_than("stamina", 20)`, and the planner looks for an action that restores stamina. Use built-ins that name properties your simulation writes.

**Requirements** name something an earlier action must provide. The planner matches them to provisions by name and type, without simulating. `binding_exists("held_item")` needs some earlier action to bind `held_item`. `fact("at_target", [location])` needs a `GoToAction`, or another action that provides the fact, to come first. `binding_in_set("held_item", "Food")` needs the bound object to be in the `Food` group.

**Provisions** are what the action gives later actions. `binding("held_item", "wood")` binds an item id. `fact("is_food", [])` states a tag. `fact_wildcard("at_target")` meets any `at_target` requirement and binds its location. `GoToAction` provides it.

An action often declares a need as both a requirement and a precondition. The requirement lets the planner find an action that supplies it, and the precondition checks the result.

**Simulation** (`simulate_effect`) applies the action's effect to copies of the blackboards during the search.

- It must be synchronous (no `await`) and deterministic. It must not touch the scene tree, and it changes only the copies.
- Its property names must match the ones in goal and action preconditions. That is how the planner links actions.
- When an action uses up a binding, clear it, for example `agent_bb.set_property("held_item", "")`. The planner then knows something earlier must provide it again.
- When a requirement is not bound yet during the backward search, simulate a modest, optimistic effect. `EatHeldFood` before the pickup is an example. The planner sees that the action helps, and the forward check rejects the plan if the real value differs.
- When the outcome is only known at run time, do not invent one. Wander picks its target when it runs, so its simulation only sets `wandered`, and the goal checks that flag. This keeps the planner from pricing later steps from a position the agent never reaches.
- Treat objects stored on the blackboard as read-only. The copies hold live handles to the real objects, so a change reaches the real object and every other agent's search. Copy the values you need onto the blackboard, or expose them as `GdPAIObjectData` sim properties.

**Cost** is what the planner minimises. Return a constant or a distance estimate from the copies. Like simulation, it is synchronous and must not touch the scene tree. Return `INF` to rule the action out for now. `AddFuelAction` does this when the fire is full.

**Effect specs** state the same effect as data, so the planner applies it natively without calling GDScript. Override `get_effect_spec()` to return a list of op dictionaries. Keep `simulate_effect` as the fallback. It runs when the spec is empty or invalid, with one warning per action at submit. Ops apply in order.

| Op            | Keys                                   | Meaning                                       |
| ------------- | -------------------------------------- | --------------------------------------------- |
| `set`         | `target`, `prop`, (`uid`,) `value`     | Store a bool, int, finite float or string.    |
| `inc` / `dec` | `target`, `prop`, (`uid`,) `amount`    | Add or subtract a finite number.              |
| `clamp`       | `target`, `prop`, (`uid`,) `lo` / `hi` | Clamp into `[lo, hi]` (either end omittable). |
| `copy`        | `from`, `to`                           | Move one property to another.                 |

- `target` is `agent` with `prop`, or `object` with `uid` and `prop`. The `uid` is the instance id as a string.
- `dec` also takes a table amount, `{"binding": "held_item", "table": {...}, "default": 20.0}`, for per-item values such as hunger restored. If the bound key is missing from the table, the effect stops, like an early return in GDScript.
- `copy` reads from `{"object": uid, "prop": p}` or `{"binding": name, "prop": p}`. A binding such as `at_target` resolves to a world object. It writes to `{"agent": p}`, `{"agent_group": group, "prop": p}` or `{"object": uid, "prop": p}`. A copy that cannot resolve does nothing.
- `GdPAIPlanScheduler.get_effect_dispatch_stats()` counts native effects against GDScript fallbacks.

Requirements say what an action needs, and provisions say what it gives. The planner picks which action supplies each need and places it just before the first action that needs it, so you rarely need to order actions yourself.

## Threading and Timing Rules

All hooks run on the main thread.

| Hook                                                                         | When                                                            | Scene tree?                    |
| ---------------------------------------------------------------------------- | --------------------------------------------------------------- | ------------------------------ |
| `get_*` on actions, goal hooks, `get_provided_actions`, `get_sim_properties` | Once per plan request                                           | Yes, keep cheap                |
| `get_cost`, `simulate_effect`, custom preconditions                          | Many times per search                                           | No. Snapshots only, no `await` |
| `pre_perform_action`                                                         | Once per action when a plan starts, before any `perform_action` | Yes                            |
| `perform_action`                                                             | Every frame while the action is current                         | Yes                            |
| `post_perform_action`                                                        | Once per action when the plan ends or is replaced               | Yes                            |

- `post_perform_action` does not run when one action finishes. It runs for every action in the plan when the plan ends or a new plan replaces it. Stop per-action work, such as walking, in `perform_action`.
- Keep per-run data with `set_state`, which keys it by instance and chain position. If the action has mutable members, return a copy from `clone_for_plan()`.
- Define `inject_binding(fact_name, values)` to receive the objects the planner bound to the action's wildcard provisions.

## World Objects

A `GdPAIObjectData` subclass sits on a scene node. `@export var entity: Node` points at the object's top-level node.

- `get_provided_actions()` returns the actions the object offers. Each captures `self`.
- `get_sim_properties()` returns the properties the planner simulates, such as `current_fuel` or `hunger_value`.
- `get_group_labels()` returns the groups that world-object preconditions search. `"CampfireObject"` lets a goal check `current_fuel` on any campfire. `"Food"` lets an action find anything edible.

An offered action usually requires `at_target` for the object's location. It may provide a `held_item` binding and an `is_food` fact. The object's own runtime script handles visuals, cooldowns and freeing picked-up items. The action's `perform_action` makes the same change in the live scene.

## Behavior Composition

A `GdPAIBehaviorConfig` bundles goals, actions and property updaters into a reusable module. Its `_populate(goals, actions, updaters)` appends to the arrays it is given.

A `GdPAIAgentConfig` resource lists behavior configs, and the agent merges them all. Actions are not deduplicated, so two behaviors that each add a `GoToAction` give the agent two. Two behaviors must not write the same property, because each would overwrite the other's value. You assign the config in the inspector, with no code.

## Built-in Base Classes

[API.md](API.md) lists all the addon's base classes. These ones have settings worth knowing.

**GdPAIAgentConfig** holds the behavior configs, the planning strategy, the search budgets and the blackboard plan.

- The budgets are `max_recursion`, `iteration_budget`, `time_slice_ms` and `max_effect_fallbacks`. The last caps GDScript effect fallbacks per search. It defaults to 128, and negative values count as 0.
- `CONTINUOUS` plans whenever there is no plan.
- `ON_INTERVAL` checks every `planning_interval` seconds and plans if there is no plan.
- `ON_INTERVAL_FORCED` plans every interval, and the new plan replaces the running one.
- `ON_DEMAND` plans only when you call `GdPAIAgent.request_plan()`.
- After a failed search, the automatic strategies wait `failure_backoff` seconds before planning again. The default, 0, retries at once. An empty plan is not a failure.

**PropertyUpdater** changes agent properties over time, such as hunger or stamina. Override `initialize(agent)`, called once when the behavior is applied. Override `update_properties(agent, delta)`, called every frame on the main thread and never during planning.

**GoToAction** walks the agent with Godot's navigation. The entity needs a `NavigationAgent2D` or `NavigationAgent3D` and a `GdPAILocationData`. A stuck agent counts as arrived if it is near the end of its path. Otherwise the action fails and the agent replans. It provides `fact_wildcard("at_target")`, so the planner adds a walk before every action that requires `at_target`. For other movement, such as grids, flying or swimming, subclass `GoToAction` or write an action that provides the same wildcard and its own cost.

## Common Patterns

**Pick up, then use.** A pickup action provides `binding("held_item", id)` and `fact("is_food", [])`. An eat action requires `binding_exists("held_item")` and `fact("is_food", [])`. The planner chains GoTo, Pickup and Eat.

**One specific object.** Use `object_is_valid(ref)` in validity checks. World-object preconditions work on groups. To check a property of one instance, use a custom precondition with deps.

## Debugging

`GdPAIPlanScheduler.get_debug_tree(agent)` prints the agent's most recent search as text.

The default log level is Info (2). Each plan logs a `submit_plan` summary, a `Plan complete` line and one `RESULT goal='...' success=... Branches: ... | Time: ...` line. The `RESULT` line is skipped when every goal already held, because nothing was searched.

Call `GdPAIAutoload.get_scheduler().set_log_level(3)` for Debug. It adds search transitions and stall notices, and records the full search tree for `get_debug_tree`. The tree is never printed on its own.

`GdPAIAutoload.get_scheduler().get_engine_version()` returns the Rust library's version. The autoload warns at startup if it differs from `plugin.cfg`, which means the library is stale.

These are the common symptoms and their causes.

- **Empty plan, goal not met.** No action provides a needed provision, or validity checks filter out every action. Check that provisions match requirements exactly, in kind (binding or fact) and in group names.
- **Plan fails at run time.** `perform_action` does something different from `simulate_effect`. Keep them in step, because the simulation is the planner's model of the game.
- **Wrong action chosen.** A cost does not reflect the real expense, or a missing precondition lets an invalid action look cheaper.
- **Plan too deep, or cycles.** A requirement chain has no provider, and `GdPAIAgentConfig.max_recursion` cuts it off. Add the missing provision or fix the requirement.

## Quick Reference: Built-in Preconditions

| Target                   | Operations                                                                                     |
| ------------------------ | ---------------------------------------------------------------------------------------------- |
| Agent                    | `has_property`, `equal_to`, `not_equal_to`, `greater_than`, `at_least`, `less_than`, `at_most` |
| WorldState               | The same                                                                                       |
| WorldObjectProxy (group) | All of the above, evaluated on each object in the group; succeeds if ANY matches               |

Build them with factories such as `Precondition.agent_property_less_than("hunger", 15)` and `Precondition.world_object_property_at_least("CampfireObject", "current_fuel", 60)`.

## Quick Reference: Requirement / Provision Constructors

| Need            | Requirement                       | Provided By                                                            |
| --------------- | --------------------------------- | ---------------------------------------------------------------------- |
| Any binding     | `binding_exists("name")`          | `binding("name", value)`                                               |
| Specific value  | `binding_equals("name", value)`   | `binding("name", value)`                                               |
| Object in group | `binding_in_set("name", "Group")` | `binding("name", obj_ref)` where obj in Group                          |
| Location fact   | `fact("at_target", [location])`   | `fact_wildcard("at_target")` (GoTo) or `fact("at_target", [location])` |
| Custom fact     | `fact("name", [args])`            | `fact("name", [args])`                                                 |
