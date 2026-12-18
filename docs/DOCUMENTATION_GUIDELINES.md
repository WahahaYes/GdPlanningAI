# Documentation Guidelines

How code is documented in GdPlanningAI. `make necro` checks the mechanical rules, such as comment borders, doc length, the `:=` ban, spacing and formatting. This page covers the conventions behind them.

## Principles

- **Keep docs short.** Names and types carry most of the meaning. Say what a reader cannot see from the signature, such as contracts, gotchas and reasons. Skip docs that only restate a name.
- **Hard limits.** A file, class or type header may run 10 lines. That covers `##` after `extends`, `//!`, and `///` on a struct, enum or trait. Any other doc block may run 6 lines. Examples count toward the limit. Longer explanations belong in `docs/`, and worked examples in `examples/`.
- **Plain technical English.** Write short, direct sentences in docs and comments. Avoid colons, semicolons and dashes inside sentences, and split the sentence instead. Prefer full sentences to fragments, and state facts plainly without marketing words.
- **No decorative headers.** Never use comment borders as section headers. Split a file that needs sections instead. Use docstrings for documentation and plain comments for implementation notes.

## GDScript

- Put the class docstring (`##`) right after `class_name` / `extends`. Document `@export` and significant variables with `##` directly above, by meaning rather than implementation.
- Document functions whose signature doesn't say it all.
- Mark implementations of base-class contracts (`Action.get_cost()`, `Goal.get_reward()`) with `# Override`.
- Always annotate types. Never infer them with `:=`.
- Cross-reference with Godot's BBCode tags, such as `[ClassName]`, `[member name]`, `[param name]` and `[code]...[/code]`.

```gdscript
class_name MyAction
extends Action
## Picks up the nearest [GdPAIObjectData] in the Food group.[br]
## Fails if [member reach] is exceeded while walking.

## Units the agent may drift from the item before giving up.
@export var reach: float = 2.0


# Override
## Returns the walk time; [code]INF[/code] rules the action out.
func get_cost(_agent_blackboard: GdPAIBlackboard, _world_state: GdPAIBlackboard) -> float:
	return 1.0
```

## Rust

- Use `//!` at the top of a file for its purpose and public surface, and `///` on items. Cross-reference with `` [`TypeName`] `` or `` [`crate::mod::Type`] ``.
- Keep items private unless they need `pub`.

```rust
//! Background planning on [`BlackboardSnapshot`]s, answering callbacks over [`CallbackRequest`] channels.

/// One planning job's search; moved between the worker and the main thread, never shared.
pub struct PlannerEngine { /* ... */ }
```
