# Architecture

The diagrams below are generated from `docs/generated/*.mmd` and embedded here. For exact signatures see [API.md](API.md); the diagrams show shortened names for readability.

## Overview — [architecture-overview.mmd](generated/architecture-overview.mmd)

Shows the main classes and how they relate, without methods. Use it to see which subsystem owns what before reading the detailed diagrams.

```mermaid
classDiagram
    GdPAIPlanScheduler -- GdPAIAgent : schedules plans for
    GdPAIAgent -- GdPAIWorldNode : reads world state from
    GdPAIWorldNode -- GdPAIBlackboard : holds world state in
    GdPAIAgent -- GdPAIBlackboard : holds agent state in
    GdPAIBlackboard -- GdPAIObjectData : tracks entities via
    GdPAIObjectData -- Action : provides actions via
    GdPAIAgent -- Action : plans and executes
    GdPAIAgent -- Goal : pursues
    GdPAIAgent -- GdPAIAgentConfig : configured by
    GdPAIAgentConfig -- GdPAIBehaviorConfig : bundles behaviors via
```

## Authoring — [architecture-authoring.mmd](generated/architecture-authoring.mmd)

Shows the classes you extend and how a behavior config wires them to an agent. Classes marked \<<extension point>> are meant to be subclassed.

```mermaid
classDiagram
    GdPAIObjectData <|-- GdPAIInteractable
    GdPAIObjectData <|-- GdPAILocationData
    Action <|-- GoToAction
    GdPAIObjectData --> Action : get_provided_actions
    GdPAIBehaviorConfig --> Action : registers via _populate
    GdPAIBehaviorConfig --> Goal : registers via _populate
    GdPAIBehaviorConfig --> PropertyUpdater : registers via _populate

    class GdPAIObjectData {
        <<extension point>>
    }
    class Action {
        <<extension point>>
    }
    class Goal {
        <<extension point>>
    }
    class PropertyUpdater {
        <<extension point>>
    }
    class GdPAIBehaviorConfig {
        <<extension point>>
    }
```
