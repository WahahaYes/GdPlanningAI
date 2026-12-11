# GdPlanningAI Examples

Seven runnable demo scenes: how to run them, the order to read them in, and what each one adds. Each script's class doc says what it is for.

## Running

1. From the GitHub source, build the Rust library for your platform once: `make -C addons/GdPlanningAI/rust build-release` (see the main README). A release's examples zip already has it.
1. Open this project in Godot 4.7, the version pinned in `global.json`. The examples use `TileMapLayer` (Godot 4.3+), so they are not part of the addon's 4.2 floor.
1. Enable the addon: Project → Project Settings → Plugins → "GdPlanningAI".
1. Open any `.tscn` at the `examples/` root and press **Play Scene** (F6). The project has no main scene, so F5 does nothing.

## Reading Order

Each scene adds one idea to the previous one.

1. **hunger_basic_2d.tscn**: one agent, one need. A behavior config bundles a goal, actions and a property updater; hunger slowly outranks wandering; a plan is Go To plus an interaction. Open `behaviors/hunger/`, `behaviors/wander/`, `objects/fruit_tree/`, `objects/holdable/`.
1. **hunger_multi_agent_2d.tscn**, **hunger_stress_test_2d.tscn**: more agents on the same prefab. Agents plan independently and contention is accepted (see below). The stress-test scene overrides the spawner's default (`agent_count = 20`) with `agent_count = 5`; raise it to load the planner. Open `shared/many_agents_spawner.gd`.
1. **campfire_2d.tscn**: two goals and a held item. Requirements and provisions chained through a single held-item slot, objects that offer their own actions, and an infinite cost used as a gate. Open `behaviors/campfire/`, `objects/campfire/`, `objects/wood_pile/`, `objects/potato/`.
1. **campfire_3d.tscn**: the same logic in 3D. Only the body, navigation avoidance and navmesh setup change. Open `source_3d/assets/agent/nav_controller_3d.gd`.
1. **campfire_large_3d.tscn**: six agents, three fires. The spawner's `agents_per_campfire = 2` gives each pair a home fire by pointing their `MaintainFireGoal` at a per-fire group. Tab / Shift+Tab switch the followed agent. Open `shared/many_agents_spawner_3d.gd`, `behaviors/campfire/maintain_fire_goal.gd`.
1. **agent_showcase_3d.tscn**: presentation only. Planning is off; agents show skins, animation and carried props. Open `source_3d/assets/agent/`.

## How Plans Form

Plans form backward from the goal through requirements and provisions.

```
Banana:        GoTo → Pick Up Item → Eat Held Food
Tree shake:    GoTo → Shake Tree                    (cost 10, so real food wins)
Fire:          GoTo → Pick Up Wood → GoTo → Add Fuel
Cook and eat:  GoTo → Dig Potato → GoTo → Cook Potato → Eat Held Food
```

Shake Tree's simulated effect lowers hunger directly instead of modelling the fruit that falls; the next plan picks the fruit up. The fire goal asks for a small rise per plan rather than the full threshold, so a nearly dead fire is always one delivery from progress. The campfire config uses `max_recursion = 6` (hunger config: 4) because its chains are longer.

## How the Examples Work

**Configs.** `hunger_wander_agent_config.tres` combines Hunger and Wander, `campfire_agent_config.tres` Hunger and Campfire. Hunger registers the Go To; Wander and Campfire rely on it.

**Wander.** `WanderAction` extends Go To but provides no `at_target`, and its simulation moves nothing: the target is drawn at execution, so it only sets `wandered`, which `WanderGoal` checks.

**Food.** Pick-up provides `is_food` only for objects in the `Food` group, and Eat Held Food requires it, so wood can never be eaten. Eat Held Food also only accepts items in its restore table, which lists `cooked_potato` but not a raw `potato`.

**Infinite cost as a gate.** Cook Potato costs `INF` below the fire's cook threshold, and Add Fuel costs `INF` when the fire is full. This is where the hunger and fire goals meet.

**Contention.** There are no reservations. Two agents may plan for the same item; the second to arrive fails and replans. A game that needs fairness would add a reservation that the validity check consults.

## Property Names

| Domain    | Agent Property               | World Object Property              |
| --------- | ---------------------------- | ---------------------------------- |
| Hunger    | `hunger` (0–100)             | `hunger_value` on `FoodObject`     |
| Campfire  | (none)                       | `current_fuel` on `CampfireObject` |
| Inventory | `held_item` (String)         | `item_id` on `HoldableObject`      |
| Location  | `GdPAILocationData` on agent | `GdPAILocationData` on object      |

## 3D Navigation

- Everything that shapes the navmesh sits under `NavigationRegion3D`. Campfires and wood piles carry a `StaticBody3D` and a `NavigationObstacle3D` with `affect_navigation_mesh` on, so they carve the baked mesh and agents path to its edge. Scenery bodies are carved by their colliders.
- After moving a prop, re-bake the region; the mesh is stored in the scene.
- Navigation avoidance keeps agents apart: the nav controllers send the wanted velocity to the server and apply the safe velocity it returns. Each agent's avoidance radius is its collision shape plus about 10%.
- The 2D bodies have collisions off and rely on avoidance alone.

## Debug Text

Every example shows debug text: a label over each agent and object, and in 3D the controls guide in the top-left corner. One switch hides it all, for screenshots or recordings:

- In the editor: untick **Show Debug Text** on the scene's `CameraRig` (3D) or `DebugTextSwitch` (2D).
- While running: press **H**.
- From code, before or after the scene loads: `DebugText.set_shown(get_tree(), false)`. Labels spawned later follow the switch. A single label can still be shown or hidden through its own `visible`; the switch only touches labels when it changes or when they spawn.

## Look

The 3D scenes share one environment (`source_3d/assets/environment/day_sky_3d.tres`) and a `MeadowBackdrop` prefab: shader grass that sways in the wind, a tree line, hills, mountains and clouds, generated from a seed on load (nothing collides; set its `play_area_size` to the walkable ground). Campfire flames, light and range follow the fuel level.

## Layout

```
examples/
├── behaviors/    Goals, actions, property updaters, behavior configs (no 2D/3D code)
├── objects/      GdPAIObjectData subclasses and their interaction actions
├── shared/       Spawners and UI helpers
├── configs/      Agent config resources
├── source_2d/    2D prefabs, nav controller, animator
├── source_3d/    3D prefabs, nav controller, agent skin, carry visual, camera rig, showcase driver
└── *.tscn        The runnable demo scenes
```

Everything outside `source_2d/` and `source_3d/` is dimension-agnostic.

## Reusing a Behavior

1. Copy the folder (e.g. `behaviors/hunger/`) into your project.
1. Rename the classes and adjust the blackboard property and reward for your domain.
1. Add your behavior config to a `GdPAIAgentConfig`.
