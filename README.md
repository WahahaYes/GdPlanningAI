![GdPlanningAI: NPCs that plan](https://raw.githubusercontent.com/WahahaYes/GdPlanningAI/refs/heads/main/media/logo-wide.svg)

[![Godot Asset Library](https://img.shields.io/badge/Godot_Asset_Library-4156-blue.svg)](https://godotengine.org/asset-library/asset/4156) [![Godot Asset Store](https://img.shields.io/badge/Godot_Asset_Store-GdPlanningAI-blue.svg)](https://store.godotengine.org/asset/wahahayes/gdplanningai/) [![Coverage](https://codecov.io/gh/WahahaYes/GdPlanningAI/graph/badge.svg)](https://codecov.io/gh/WahahaYes/GdPlanningAI) [![License: Apache-2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](https://github.com/WahahaYes/GdPlanningAI/blob/main/LICENSE.txt)

GdPlanningAI (**GdPAI**) is a planning AI addon for Godot 4.2 and newer. Instead of hand-writing state machines or behavior trees, you write goals and actions, and NPCs plan at runtime what to do and in what order. The objects in your world tell NPCs what they can do with them, so new behaviors emerge as you add objects, without hand tuning.

<p align="center">
  <a href="https://www.youtube.com/watch?v=ANOevQ_9mPg">
    <img src="https://img.youtube.com/vi/ANOevQ_9mPg/maxresdefault.jpg" alt="The GdPlanningAI intro video on YouTube" width="50%">
  </a>
</p>

**[Watch the 10-minute intro on YouTube](https://www.youtube.com/watch?v=ANOevQ_9mPg)**. It shows what GdPlanningAI is, NPCs planning in 2D and 3D, and how to use it.

## Why planning

![A state machine with every transition drawn by hand. The same states as a behavior tree. GOAP's goal and actions, which the NPC chains itself. GoTo leaves it near food, Pickup leaves it holding food, and EatHeldFood leaves it fed.](https://raw.githubusercontent.com/WahahaYes/GdPlanningAI/refs/heads/main/media/readme-planning.svg)

A state machine spells out every switch between states. A behavior tree organises those states into a tree, but every decision is still hand-crafted. Goal Oriented Action Planning (GOAP) works the other way. You write the pieces, goals and the actions that reach them, each with preconditions and effects. The NPC searches for a chain of actions that reaches its most rewarding goal. Because it searches, it finds combinations nobody wrote down.

GOAP debuted in F.E.A.R. (2005), and planners like it drive the NPCs of Fallout 3, Tomb Raider (2013) and Middle-earth: Shadow of Mordor. GdPlanningAI uses the same idea and builds the planning around objects in the world.

## World objects

![A settler beside an apple that offers pick up, a well that offers drink (it needs a bucket), and a tree that offers shake](https://raw.githubusercontent.com/WahahaYes/GdPlanningAI/refs/heads/main/media/readme-objects-offer.svg)

Objects carry a `GdPAIObjectData` node that lists the actions they offer. A tree offers to be shaken, food to be picked up, and a well a drink, but only with a bucket. NPCs plan with whatever is around them, so a new object in the scene is usable right away, with no changes to their behaviors.

## Writing behaviors

![A settler scene with a Thirst goal that wants water more as thirst grows. GoTo, DrawWater and Drink actions each show what they need and give. The well offers DrawWater, and a config puts the goal and actions on the settler.](https://raw.githubusercontent.com/WahahaYes/GdPlanningAI/refs/heads/main/media/readme-recipe.svg)

You write three kinds of scripts, all in plain GDScript.

- **Goals** say how much an NPC wants something right now (`get_reward`) and when it's achieved (`get_desired_state`).
- **Actions** have preconditions, an effect the planner simulates, and the code that runs it in your game.
- **Behavior configs** group related goals and actions, and an **agent config** combines them into an NPC type for its `GdPAIAgent` node.

```gdscript
class_name ThirstGoal
extends Goal

# The thirstier the NPC, the more it wants this.
func get_reward(agent: GdPAIAgent) -> float:
	return agent.blackboard.get_property("thirst")

# Done once thirst is low again.
func get_desired_state(_agent: GdPAIAgent) -> Array[Precondition]:
	return [Precondition.agent_property_less_than("thirst", 10.0)]
```

```gdscript
class_name DrinkAction
extends Action

# Something earlier in the plan has to get water first (the well's DrawWater).
func get_preconditions() -> Array[Precondition]:
	return [Precondition.agent_property_equal_to("has_water", true)]

# What the planner assumes drinking does.
func get_effect_spec() -> Array:
	return [
		{"op": "set", "target": "agent", "prop": "thirst", "value": 0.0},
		{"op": "set", "target": "agent", "prop": "has_water", "value": false},
	]

# What drinking does in the game. This can be anything your game needs.
func perform_action(agent: GdPAIAgent, _delta: float) -> Action.Status:
	agent.entity.play_animation("drink")  # your character's own code
	agent.blackboard.set_property("thirst", 0.0)
	agent.blackboard.set_property("has_water", false)
	return Action.Status.SUCCESS
```

Actions can call your animations, inventory, stats or signals. The built-in `GoToAction` walks with Godot's navigation. The addon installs a script template for each base class you extend, and [docs/AUTHORING_GUIDE.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/AUTHORING_GUIDE.md) covers every hook and its timing rules.

## How it works

![How GdPlanningAI fits together. The GDScript side has a settler scene with its GdPAIAgent, its Hunger goal and EatHeldFood action, and a tree's GdPAIObjectData that offers ShakeTree. The NPC and world blackboards are copied for planning. Jobs go to a scheduler. A Rust engine on background threads searches back from the goal and forward through simulated states, and calls back into GDScript for costs, effects and preconditions.](https://raw.githubusercontent.com/WahahaYes/GdPlanningAI/refs/heads/main/media/readme-architecture.svg)

When an NPC needs a plan, its blackboard and the world's are copied and handed to a planner written in Rust. It searches on background threads, so the game keeps running. It works backward from the goal to find candidate chains, then checks them forward by simulating each step on the copy. It calls back into your scripts for custom costs, effects and preconditions. [docs/ALGORITHM.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/ALGORITHM.md) explains the search in full.

## Installation

Install the addon in one of these ways, then enable it under **Project > Project Settings > Plugins**.

- **[Godot Asset Store](https://store.godotengine.org/asset/wahahayes/gdplanningai/)** or **[Asset Library](https://godotengine.org/asset-library/asset/4156)**, from the editor.
- **Release zip.** Each [release](https://github.com/WahahaYes/GdPlanningAI/releases) attaches `GdPlanningAI-X.Y.Z.zip`, the addon with its library built for Linux, Windows and macOS. GitHub's source archives don't contain the library.
- **From source.** With Rust installed, build the library for your platform with `make -C addons/GdPlanningAI/rust build-release` (see [addons/GdPlanningAI/rust/](https://github.com/WahahaYes/GdPlanningAI/blob/main/addons/GdPlanningAI/rust)). The addon warns at startup if the library's version differs from `plugin.cfg`.

## Examples

Each [release](https://github.com/WahahaYes/GdPlanningAI/releases) attaches `GdPlanningAI-examples-X.Y.Z.zip`, a project with the examples and the built addon. Unzip it, open it in Godot 4.7 and let the first import finish. A clone has the examples but not the library, so build it first (see Installation). Open a scene in `examples/` and press **Run Current Scene** (F6). [examples/README.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/examples/README.md) says what each shows and which scripts to read.

- **`hunger_basic_2d`** has one NPC that wanders, then shakes a tree and eats when hungry. Start here.
- **`hunger_multi_agent_2d`** has several NPCs sharing trees. **`hunger_stress_test_2d`** runs a crowd of configurable size to test performance.
- **`campfire_2d`**, **`campfire_3d`** and **`campfire_large_3d`** have NPCs that keep fires fuelled and cook potatoes on them. The NPCs balance two goals that depend on each other.
- **`agent_showcase_3d`** shows character skins, animations and carried items, with planning off.

## Documentation

The docs live in this repository. Installing the addon copies only the addon and its templates.

| Doc                                                                                                                 | What it covers                                                       |
| ------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------- |
| [AUTHORING_GUIDE.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/AUTHORING_GUIDE.md)                   | Writing goals, actions, preconditions and world objects.             |
| [API.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/API.md)                                           | Every public class, member and signature.                            |
| [examples/README.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/examples/README.md)                        | What each example scene shows and which scripts to read.             |
| [ALGORITHM.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/ALGORITHM.md)                               | How the planner finds a plan, with a worked example.                 |
| [CODEBASE_OVERVIEW.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/CODEBASE_OVERVIEW.md)               | Where things live, how Rust and GDScript talk, building, testing.    |
| [ARCHITECTURE.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/ARCHITECTURE.md)                         | Class diagrams of the addon.                                         |
| [BEHAVIORS.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/BEHAVIORS.md)                               | What the addon promises, each behavior with the tests that prove it. |
| [DOCUMENTATION_GUIDELINES.md](https://github.com/WahahaYes/GdPlanningAI/blob/main/docs/DOCUMENTATION_GUIDELINES.md) | Comment and docstring style for contributors.                        |

## Bugs and feedback

Report bugs and request features at [github.com/WahahaYes/GdPlanningAI/issues](https://github.com/WahahaYes/GdPlanningAI/issues). A useful bug report includes the following.

- Your Godot version, the addon version from `plugin.cfg`, and your OS.
- What the NPC did, and what you expected.
- The `RESULT` line the planner logs for that plan.
- For a wrong or missing plan, the output of `GdPAIAutoload.get_scheduler().get_debug_tree(agent)` after `GdPAIAutoload.get_scheduler().set_log_level(3)`.

## License

GdPlanningAI, Copyright 2025 Ethan Wilson. Licensed under the Apache License, Version 2.0. See [LICENSE.txt](https://github.com/WahahaYes/GdPlanningAI/blob/main/LICENSE.txt).

The example scenes use [Tiny Swords](https://pixelfrog-assets.itch.io/tiny-swords) by Pixel Frog (2D), KayKit Adventurers, Resource Bits and Medieval Hexagon Pack by Kay Lousberg (3D, CC0, [kaylousberg.com](https://www.kaylousberg.com)) and the MedievalSharp font (SIL OFL 1.1). Their licenses are in `examples/licenses/`. The README's art uses the Caveat font (SIL OFL 1.1), embedded in each image.
