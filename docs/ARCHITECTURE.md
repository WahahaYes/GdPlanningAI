# Architecture

Class diagrams of the addon. Each one is written in `docs/generated/*.mmd`, and `make docs` embeds it here. [API.md](API.md) has the exact signatures.

## Overview

The main classes and how they relate, from [architecture-overview.mmd](generated/architecture-overview.mmd). Use it to see which part owns what.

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

## Authoring

The classes you extend, and how a behavior config adds them to an agent, from [architecture-authoring.mmd](generated/architecture-authoring.mmd). Classes marked \<<extension point>> are meant to be subclassed.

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
