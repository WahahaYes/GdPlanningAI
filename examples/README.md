# GdPlanningAI Examples

This page covers the seven demo scenes. It says how to run them, which order to read them in, and what each one adds. Each script's class doc says what the script is for.

## Running

1. From a clone, build the Rust library for your platform once with `make -C addons/GdPlanningAI/rust build-release`. The examples zip on each release already has it.
1. Open this project in Godot 4.8, the version pinned in `global.json`. The examples use `TileMapLayer`, which needs Godot 4.3 or newer, so they need more than the addon's 4.2 floor.
1. Enable the addon under **Project > Project Settings > Plugins > GdPlanningAI**.
1. Open any `.tscn` at the top of `examples/` and press **Run Current Scene** (F6). The project has no main scene, so F5 does nothing.

## Reading Order

Each scene adds one idea to the one before.

1. **hunger_basic_2d.tscn** has one NPC with one need. A behavior config bundles a goal, actions and a property updater. Hunger slowly outranks wandering, and a plan is a Go To plus an interaction. Open `behaviors/hunger/`, `behaviors/wander/`, `objects/fruit_tree/` and `objects/holdable/`.
1. **hunger_multi_agent_2d.tscn** and **hunger_stress_test_2d.tscn** spawn more NPCs from the same prefab. Each plans on its own, and they may compete for food (see Contention below). The stress test sets `agent_count = 5`, below the spawner's default of 20. Raise it to load the planner. Open `shared/many_agents_spawner.gd`.
1. **campfire_2d.tscn** adds a second goal and a held item. Requirements and provisions chain through one held-item slot. Objects offer their own actions, and an infinite cost works as a gate. Open `behaviors/campfire/`, `objects/campfire/`, `objects/wood_pile/` and `objects/potato/`.
1. **campfire_3d.tscn** runs the same logic in 3D. Only the body, avoidance and navmesh setup change. Open `source_3d/assets/agent/nav_controller_3d.gd`.
1. **campfire_large_3d.tscn** has six NPCs and three fires. The spawner's `agents_per_campfire = 2` gives each pair a home fire, by pointing their `MaintainFireGoal` at a group for that fire. Tab and Shift+Tab switch which NPC the camera follows. Open `shared/many_agents_spawner_3d.gd` and `behaviors/campfire/maintain_fire_goal.gd`.
1. **agent_showcase_3d.tscn** is presentation only, with planning off. NPCs show skins, animations and carried props. Open `source_3d/assets/agent/`.

## How Plans Form

Plans form backward from the goal, through requirements and provisions.

```
Banana        GoTo -> Pick Up Item -> Eat Held Food
Tree shake    GoTo -> Shake Tree                    (cost 10, so real food wins)
Fire          GoTo -> Pick Up Wood -> GoTo -> Add Fuel
Cook and eat  GoTo -> Dig Potato -> GoTo -> Cook Potato -> Eat Held Food
```

- Shake Tree's simulated effect lowers hunger directly. It does not model the fruit that falls. The next plan picks the fruit up.
- The fire goal asks for a small rise per plan, not the full threshold. A nearly dead fire is then always one delivery from progress.
- The campfire config uses `max_recursion = 6`, and the hunger config 4, because the campfire chains are longer.

## How the Examples Work

**Configs.** `hunger_wander_agent_config.tres` combines Hunger and Wander. `campfire_agent_config.tres` combines Hunger and Campfire. Hunger adds the Go To action, and Wander and Campfire rely on it.

**Wander.** `WanderAction` extends Go To but provides no `at_target`. Its simulation does not move the NPC, because the target is picked when the action runs. It only sets `wandered`, which `WanderGoal` checks.

**Food.** Pick-up provides `is_food` only for objects in the `Food` group, and Eat Held Food requires it, so wood is never eaten. Eat Held Food also accepts only items in its restore table. The table lists `cooked_potato` but not a raw `potato`.

**Infinite cost as a gate.** Cook Potato costs `INF` while the fire is below its cooking threshold. Add Fuel costs `INF` when the fire is full. This is where the hunger and fire goals meet.

**Contention.** Nothing reserves an item. Two NPCs may plan for the same one, and the second to arrive fails and replans. A game that needs fairness would add a reservation and check it in the validity check.

## Property Names

| Domain    | Agent Property               | World Object Property              |
| --------- | ---------------------------- | ---------------------------------- |
| Hunger    | `hunger` (0 to 100)          | `hunger_value` on `FoodObject`     |
| Campfire  | (none)                       | `current_fuel` on `CampfireObject` |
| Inventory | `held_item` (String)         | `item_id` on `HoldableObject`      |
| Location  | `GdPAILocationData` on agent | `GdPAILocationData` on object      |

## 3D Navigation

- Everything that shapes the navmesh sits under `NavigationRegion3D`. Campfires and wood piles carry a `StaticBody3D` and a `NavigationObstacle3D` with `affect_navigation_mesh` on. They cut holes in the baked mesh, and NPCs walk to the edge. Scenery is cut out by its colliders.
- After moving a prop, bake the region again. The mesh is stored in the scene.
- Avoidance keeps NPCs apart. The nav controllers send the velocity they want to the navigation server and apply the safe velocity it returns. Each NPC's avoidance radius is its collision shape plus about 10%.
- The 2D bodies have collisions off and rely on avoidance alone.

## Debug Text

Every example shows debug text as a label over each NPC and object. The 3D scenes also show a controls guide in the top-left corner. One switch hides all of it for screenshots or recordings.

- In the editor, untick **Show Debug Text** on the scene's `CameraRig` (3D) or `DebugTextSwitch` (2D).
- While running, press **H**.
- From code, call `DebugText.set_shown(get_tree(), false)`, before or after the scene loads. Labels spawned later follow the switch. The switch sets labels only when it changes and when they spawn. Between those times, a single label can be shown or hidden with its own `visible`.

## Look

The 3D scenes share one environment, `source_3d/assets/environment/day_sky_3d.tres`, and a `MeadowBackdrop` prefab. The backdrop has grass that sways in the wind, a tree line, hills, mountains and clouds. It is generated from a seed on load, and nothing in it collides. Set its `play_area_size` to the walkable ground. Campfire flames, light and range follow the fuel level.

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

Everything outside `source_2d/` and `source_3d/` works in both 2D and 3D.

## Reusing a Behavior

1. Copy its folder, such as `behaviors/hunger/`, into your project.
1. Rename the classes, and change the blackboard property and reward to fit your game.
1. Add your behavior config to a `GdPAIAgentConfig`.
