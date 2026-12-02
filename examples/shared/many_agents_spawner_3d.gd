# SPDX-License-Identifier: Apache-2.0
# Copyright 2025 Ethan Wilson
# https://github.com/WahahaYes/GdPlanningAI

extends Node
## 3D agent spawner: scatters agents between [member spawn_min] and [member spawn_max], cycles
## [member skins], and hands a camera rig an agent to follow.[br]
## With [member agents_per_campfire] set it gives each block of agents a home fire, so wood
## hauling spreads over several fires. This is done in code because the agents only exist at
## runtime.

## Agent packed scene to instantiate.
@export var agent_scene: PackedScene
## Number of agents to spawn.
@export var agent_count: int = 6
## Minimum corner of the spawn volume.
@export var spawn_min: Vector3 = Vector3(-16, 0.25, -16)
## Maximum corner of the spawn volume.
@export var spawn_max: Vector3 = Vector3(16, 0.25, 16)
## Character looks cycled over spawned agents by spawn index. Empty keeps prefab defaults.
@export var skins: Array[PackedScene] = []
## Agents per home campfire, assigned in spawn order to the scene's campfires. 0 lets every
## agent tend any fire.
@export var agents_per_campfire: int = 0
## Index of the spawned agent a camera rig should follow (-1 assigns none).
@export var camera_agent_index: int = 0
## Path to a follow rig whose target accepts a spawned agent.
@export var camera_rig_path: NodePath


## Scatters the agents on ready.
func _ready() -> void:
	if agent_scene == null:
		push_error("ManyAgentsSpawner3D: agent_scene is not set.")
		return
	var agents: Array[Node3D] = []
	for i in agent_count:
		var agent: Node3D = agent_scene.instantiate() as Node3D
		agent.name = "Agent%d" % (i + 1)
		agent.position = Vector3(
			randf_range(spawn_min.x, spawn_max.x),
			randf_range(spawn_min.y, spawn_max.y),
			randf_range(spawn_min.z, spawn_max.z),
		)
		add_child(agent)
		if not skins.is_empty():
			var skin: Node = agent.get_node_or_null("Skin")
			if skin != null and skin.has_method("set_skin"):
				skin.call("set_skin", skins[i % skins.size()])
		agents.append(agent)
	_assign_home_campfires(agents)
	if camera_agent_index >= 0 and camera_agent_index < agents.size():
		var rig: Node = get_node_or_null(camera_rig_path)
		if rig != null:
			rig.set("target", agents[camera_agent_index])


## Gives each block of [member agents_per_campfire] agents its own campfire: the
## campfire joins a [code]HomeCampfireN[/code] group and the agents' fire goal tends it.
func _assign_home_campfires(agents: Array[Node3D]) -> void:
	if agents_per_campfire <= 0:
		return
	var scene: Node = owner if owner != null else get_tree().current_scene
	if scene == null:
		return
	var campfires: Array[CampfireObject] = []
	for node in GdPAIUtils.get_children_in_group(scene, "CampfireObject"):
		var campfire: CampfireObject = node as CampfireObject
		if campfire != null:
			campfires.append(campfire)
	for i in agents.size():
		@warning_ignore("integer_division")
		var home: int = i / agents_per_campfire
		if home >= campfires.size():
			return
		var group: String = "HomeCampfire%d" % (home + 1)
		campfires[home].add_to_group(group)
		var agent_node: GdPAIAgent = (
			GdPAIUtils.get_child_of_type(agents[i], GdPAIAgent) as GdPAIAgent
		)
		if agent_node != null:
			for goal in agent_node.goals:
				if goal is MaintainFireGoal:
					(goal as MaintainFireGoal).campfire_group = group
