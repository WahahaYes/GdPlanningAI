# Planning Algorithm

How the GdPlanningAI planner finds a plan, for readers who know GOAP basics. Sections 1 to 6 explain it, and section 7 walks through an example. The Rust source is the reference for the engine's details.

The planner is the Rust crate in `addons/GdPlanningAI/rust/src/`, mainly `planner/` and `scheduler.rs`. Users never touch it. They write `Action`, `Goal`, `Precondition`, `RequirementSpec` and `ProvisionSpec` in GDScript. The agent submits them through `GdPAIPlanScheduler`, and the plan comes back through `agent._on_plan_ready(dict)`.

______________________________________________________________________

## 1. Concept

GdPlanningAI is a backward-chaining GOAP planner. It starts from a goal, finds actions whose effects meet it, then finds actions that meet those actions' needs. The work has two layers.

1. **Symbolic.** Requirements (what an action needs) are matched to provisions (what an action offers), such as `fact("is_food", [])` or `binding("held_item", item_id)`. Backward chaining happens here. It is fast because it is pattern matching.
1. **Simulation.** Each candidate chain is replayed forward on copies of the blackboards, with real costs, effects and custom preconditions. This decides whether the chain becomes a plan.

Every candidate found backward is also checked forward, because symbolic matching misses some failures. A binding can match while the cost rules the action out, or an effect can break a later action's preconditions.

Preconditions must hold before an action runs, so an action's own effect never meets its own preconditions. The forward check tests each action's preconditions against the state just before it. A chain that only works because an action fixes its own precondition is rejected.

______________________________________________________________________

## 2. The two-phase search

A job's search (`step_search`) works through a priority queue of `PlanBranch`es. Each branch holds an action chain, its open needs, its bindings, the cost of each action, and the simulated agent and world state.

Each open need is attached to a position, the chain index of the action that consumes it. The need must hold just before that action runs. Goal preconditions sit at `chain.len()`, the final state.

### Phase 1, backward discovery (`Searching`)

The expander (`find_candidates`) proposes actions that could meet a branch's open requirements and preconditions.

- Actions whose provisions match an open requirement, found through a `provision_index` keyed by `(ProvisionKind, name)`. A `Fact` requirement also pulls in actions that provide the matching `FactWildcard`.
- Every non-wildcard action, because its effect may meet an open precondition that no provision names.

Each candidate must first pass its `validity_checks` against the initial state. Built-in checks run in the engine, and custom ones through a callback.

A wildcard action is considered once per matching pair of requirement and provision, with the match as its bindings. A non-wildcard action is considered once, with no bindings. Discovery simulates the candidate from the initial state. A candidate is kept only if it meets at least one open need.

Each kept candidate is inserted before the earliest action that consumes what it provides. If it only serves the goal, it goes last. It clears every open requirement identical to the one it met and adds its own needs. Needs that are already open, or already true in the initial state, are skipped. The new branch is queued. When a branch has no open needs left, it moves to `Verifying`.

### Phase 2, forward verification (`Verifying`)

`process_simulation` replays the chain from the initial state, one step per queue pop.

1. On entering verification, each action's custom preconditions are reopened at its position, and the goal's preconditions at the end. A later insertion can undo a need that an earlier action met.
1. The current action's built-in preconditions are checked against the simulated state. A failure discards the branch.
1. One open precondition at this position is evaluated per step, and the node is queued again. This lets custom-precondition callbacks run between steps.
1. The action's requirements are checked against the current state (`requirement_holds_in_state`, section 3).
1. The action is simulated. Its cost is the one recorded at discovery, and its effect is applied (section 4). Effects are deterministic, so a step already simulated from the same state, with the same action and bindings, is reused. The first step reuses its discovery result. Branches that reach the same step together wait on one request.
1. At the end of the chain every need has been checked, the goal's last. The branch becomes the best plan if it is the cheapest so far.

______________________________________________________________________

## 3. Requirements and provisions

An `Action` declares requirements, the links it depends on, and provisions, what it offers later actions. All backward chaining runs through these.

| Requirement                  | Meaning                                                                            |
| ---------------------------- | ---------------------------------------------------------------------------------- |
| `BindingExists(name)`        | Some earlier action must have bound `name` (or the agent property already exists). |
| `BindingEquals(name, value)` | `name` must be bound to `value` (or the agent property already equals it).         |
| `BindingInSet(name, set)`    | `name` must resolve to an object in the world-object group `set`.                  |
| `Fact(name, args)`           | A named world fact must hold, optionally with concrete arguments.                  |

| Provision              | Meaning                                                   |
| ---------------------- | --------------------------------------------------------- |
| `Binding(name, value)` | Binds `name` to `value` for consumers later in the chain. |
| `Fact(name, args)`     | Provides a concrete fact, e.g. `fact("is_food", [])`.     |
| `FactWildcard(name)`   | Provides *any* fact with that name, whatever its args.    |

Matching (`provision_satisfies_requirement`) compares structure only.

| Provision         | Requirement            | Matches when                                         |
| ----------------- | ---------------------- | ---------------------------------------------------- |
| `Binding(n, v)`   | `BindingExists(n)`     | names equal                                          |
| `Binding(n, v)`   | `BindingEquals(n, v2)` | names and values equal                               |
| `Binding(n, obj)` | `BindingInSet(n, set)` | names equal and `obj` is in world group `set`        |
| `Fact(n, args)`   | `Fact(n, args2)`       | names equal and args equal (or the consumer's empty) |
| `FactWildcard(n)` | `Fact(n, _)`           | names equal, any args                                |

`GoToAction` works through `FactWildcard`. It provides `fact_wildcard("at_target")`, and interaction actions require `fact("at_target", [location])`. Matching the wildcard binds the consumer's arguments, so GoTo becomes one candidate per target. During verification each GoTo meets `at_target` only for its own target. The bindings come back with the plan, which tells the agent where to go.

During verification, a requirement holds in the current state (`requirement_holds_in_state`) as follows.

| Requirement              | Holds when                                                                       |
| ------------------------ | -------------------------------------------------------------------------------- |
| `BindingExists(n)`       | `n` is bound, or the agent property `n` is neither null nor an empty string      |
| `BindingEquals(n, v)`    | `n` is bound to `v`, or the agent property `n` equals `v`                        |
| `BindingInSet(n, set)`   | `n`'s first bound value (or the agent property) is a world object in group `set` |
| `Fact("at_target", [t])` | the agent's location equals target `t`'s in the world (falling back to bindings) |
| any other `Fact`         | assumed true (preconditions cover it)                                            |

Bindings are written to the agent blackboard only, never the world's. Each binding contributes its first value.

______________________________________________________________________

## 4. The simulation layer

**Preconditions.** A built-in precondition compares a property on the agent or world blackboard, such as `agent_property_less_than("hunger", 15)`. The engine evaluates it directly. A custom precondition wraps a GDScript callable, which must run on the main thread. Custom preconditions run twice.

- During discovery, against the state the action would produce from the initial state. The result is cached per action, precondition and bindings.
- During verification, against the simulated state. This result is not cached.

A goal's desired state is a list of preconditions. The unmet ones become the open preconditions of the first branch.

**Costs.** `get_cost()` is evaluated against the initial state during discovery. That cost is stored on the branch, so a plan's cost is the sum of its actions' initial-state costs. Verification reuses the stored cost and in practice never calls `get_cost()` again.

- An action without a cost callable costs 1.0.
- An int or float is accepted. Anything else counts as `INFINITY`.
- An infinite cost makes the action unusable. It never becomes a candidate, and an infinite cost during verification discards the branch. `AddFuelAction` uses this to rule itself out when the campfire is full.

**Effects.** An action declares its effect as data in `get_effect_spec()`, and the engine applies it to the copies with no callback. An action without a usable spec falls back to `simulate_effect()` through an `ApplyEffect` callback. These fallbacks are capped per job by `max_effect_fallbacks` (default 128). Past the cap, the branch is dropped and one warning is logged. An action with neither changes nothing.

Effects touch only the simulated copies, never the live scene. An effect may be optimistic. It can report a plausible result before every binding is known, as the examples' `optimistic_unbound_restore` does, and the real value is settled when the plan runs. This lets GoTo chain in front of an interaction before its target is known.

______________________________________________________________________

## 5. Search control

- **Priority.** The queue is a binary heap ordered by branch cost (Dijkstra, or uniform-cost search). A branch's cost is always recomputed as the sum of its `action_costs`, so reordering the chain cannot corrupt it.
- **Termination.** `BestCost`, the default, keeps searching after it finds a plan. It prunes branches that cannot beat that plan and keeps only strictly cheaper ones, so the result is the cheapest under the declared costs. `FirstComplete` returns the first verified plan. It is faster but may not be cheapest.
- **Iteration budget.** One engine step pops at most `iteration_budget` nodes (default 20000, at least 100). It then queues the node again and returns `Pending(0)`, which the scheduler always resumes next frame.
- **Time slice.** `time_slice_ms` (default 10, 0 disables) limits a step's wall-clock time. It is checked every 128 pops and yields `Pending(0)` the same way. It changes how the work spreads across frames, never the result.
- **Depth and cycles.** `max_depth` (`max_recursion` in GDScript, at least 1) drops a branch whose chain reaches it. It also prunes a branch with more open requirements than that, which stops actions that need each other from growing a branch forever.
- **Dedup.** A fingerprint of goal, open needs, bindings and state skips a branch already visited at equal or lower cost.

The search is sound but bounded. Depth, budget and the cycle guard give up completeness to keep frame times steady.

______________________________________________________________________

## 6. Threads, callbacks and goals

**Threads.** The engine runs on a Rayon worker thread. GDScript callables must run on the Godot main thread, and Godot values are not thread-safe. So the worker only sees `BlackboardSnapshot`s, which the main thread converts in both directions.

- A `VariantSnapshot` stores primitives directly.
- Live objects become instance-id handles, which read as `null` once the object is freed.
- Everything else is stored as `var_to_bytes` data.

The scheduler registers each `Callable` in a per-job `callable_registry`, and the engine's specs carry only the ids. The engine is moved between threads, never shared. A worker step takes it and sends it back with its result.

**Callbacks.** When the engine needs a callable, it sends a `CallbackRequest`, parks the node and returns `Pending(id)`. Each frame, the main thread runs the pending requests and answers on the job's channel. A parked job resumes only when it can make progress. That is always true for `Pending(0)`. Otherwise its response must have been sent this frame or already be in `completed_request_ids`. A finished job is cleaned up a frame later. Its engine is dropped on a background thread, because freeing a large search can take about 1.5 s.

**Cancellation.** Each job has a cancel flag. Resubmitting sets it, and so do `cancel_agent_jobs`, `clear_active_jobs` and `cancel_all_jobs`. `step_search` checks it at three points. A cancelled job returns `Complete(None)` without a plan. Its engine is still recovered, so the debug tree can be read.

**Goals.** `submit_plan` receives every goal the agent has.

- Goals already met in the initial state are dropped. The one with the highest reward is remembered.
- The rest are searched from the highest reward down. A goal with no plan hands over to the next.
- If every goal was already met, the result is an empty, successful plan for the remembered goal.
- The first goal with a plan ends the run, so the agent pursues the most rewarding goal it can reach.

______________________________________________________________________

## 7. Worked example of GoTo -> PickUp -> EatHeldFood

In the hunger examples, this chain meets the hunger goal. Suppose the agent is hungry (hunger = 60) and not near a banana.

| Action              | Validity              | Preconditions                        | Requirements                                         | Provisions                                                          |
| ------------------- | --------------------- | ------------------------------------ | ---------------------------------------------------- | ------------------------------------------------------------------- |
| `EatHeldFoodAction` | agent has `hunger`    | hunger > 0; custom "is holding food" | `binding_exists("held_item")`; `fact("is_food", [])` | none                                                                |
| `PickupAction`      | object valid          | `held_item == ""`                    | `fact("at_target", [banana_location])`               | `binding("held_item", item_id)`; `fact("is_food", [])` (Food group) |
| `GoToAction`        | entity, location data | none                                 | none                                                 | `fact_wildcard("at_target")`                                        |

`HungerGoal`'s reward is `max(0, hunger)`. It wants hunger below `max(sated_hunger, current - hunger_drop)`, where both default to 15.0. Here that is `agent_property_less_than("hunger", 45)`.

**Backward.**

1. The goal's precondition is open at position 0, the end of the empty chain.
1. `EatHeldFoodAction` comes in as a non-wildcard action. It passes validity, and its simulation lowers hunger. It adds `binding_exists("held_item")`, `fact("is_food", [])` and its custom "is holding food" precondition. Custom preconditions are never assumed true at the start.
1. `PickupAction` provides both requirements, and its simulated effect meets the custom check. Its `held_item == ""` precondition already holds, so it adds only `fact("at_target", [banana_location])`.
1. That `Fact` pulls in `GoToAction`, the `FactWildcard` provider. It is bound to the banana's location and inserted first. GoTo needs nothing, so the chain is complete.

```
goal: hunger < 45
  <- EatHeldFoodAction  (needs held_item bound, is_food)
    <- PickupAction     (needs at_target [banana_location])
      <- GoToAction     (needs nothing)
```

**Forward.** Verification replays the chain from the initial state. GoTo moves the agent to its bound target, which meets Pickup's `at_target`. Pickup binds `held_item` and provides `is_food`. EatHeldFood's "is holding food" check passes, and its effect lowers hunger and clears `held_item`. The goal holds at the end, so the branch becomes the best plan. BestCost keeps looking for a strictly cheaper plan, such as shaking a tree (`ShakeTreeAction` costs 10.0). It then delivers the cheapest to `agent._on_plan_ready(dict)`.

The campfire scene's chains work the same way. In `GoTo -> Pick Up Wood -> Add Fuel`, `AddFuelAction` requires `binding_equals("held_item", "wood")`, which `PickUpWoodAction` provides. In cook-and-eat, `CookPotatoAction` costs `INFINITY` while the fire is low, which ties hunger to keeping the fire going.
