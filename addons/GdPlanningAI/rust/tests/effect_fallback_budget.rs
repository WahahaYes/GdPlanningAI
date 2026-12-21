// SPDX-License-Identifier: Apache-2.0
// Copyright 2025 Ethan Wilson
// https://github.com/WahahaYes/GdPlanningAI

//! The per-search cap on GDScript effect fallbacks (`max_effect_fallbacks`): requests past it
//! are never sent, their branches drop, and the first trip of each search counts once on the
//! trips counter the searches share.

mod common;
use common::{inputs, reduce_hunger, run_answering_between_steps};

use gdplanningai_rust::plan_tree::PlanResult;
use gdplanningai_rust::plan_types::{
    ActionSpec, CallbackKind, CallbackResponse, GoalSpec, PreconditionSpec,
};
use gdplanningai_rust::planner::{EngineConfig, PlannerEngine};
use gdplanningai_rust::precondition::{PreconditionOp, PreconditionTarget};
use gdplanningai_rust::snapshot::{BlackboardSnapshot, VariantSnapshot};
use std::collections::HashMap;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc;

/// Plans hunger 80 below 30 with `actions` GDScript-effect actions that each do it alone,
/// under `budget`, counting trips on `trips`. Returns the plan and the effects asked for.
fn search(actions: usize, budget: usize, trips: &Arc<AtomicU64>) -> (PlanResult, usize) {
    let actions = (0..actions)
        .map(|i| ActionSpec {
            name: format!("eat_{i}"),
            cost_callable_id: None,
            effect_callable_id: Some(0),
            effect_spec: None,
            preconditions: vec![],
            validity_checks: vec![],
            requirements: vec![],
            provisions: vec![],
            dependent_object_ids: vec![],
        })
        .collect();
    let agent = BlackboardSnapshot {
        properties: Arc::new(HashMap::from([(
            "hunger".to_string(),
            VariantSnapshot::Int(80),
        )])),
        objects: Arc::new(HashMap::new()),
    };
    let world = BlackboardSnapshot {
        properties: Arc::new(HashMap::new()),
        objects: Arc::new(HashMap::new()),
    };
    let goals = vec![GoalSpec {
        name: "satisfy_hunger".to_string(),
        reward: 10.0,
        desired_state: vec![PreconditionSpec::Builtin {
            target: PreconditionTarget::Agent,
            operation: PreconditionOp::LessThan,
            property_name: "hunger".to_string(),
            value: Some(VariantSnapshot::Int(30)),
        }],
        original_index: 0,
    }];
    let (req_tx, requests) = mpsc::channel();
    let mut engine_inputs = inputs(actions, agent, world, req_tx);
    engine_inputs.effect_fallback_trips = Arc::clone(trips);
    let mut engine = PlannerEngine::new(
        engine_inputs,
        EngineConfig {
            max_effect_fallbacks: budget,
            ..EngineConfig::default()
        },
    );
    let (plan, batches) = run_answering_between_steps(&mut engine, &goals, &requests, |req| {
        let CallbackKind::ApplyEffect { agent, world } = &req.kind else {
            panic!("only effects are asked for");
        };
        let mut agent = Arc::clone(agent);
        reduce_hunger(Arc::make_mut(&mut agent), 60);
        CallbackResponse::UpdatedSnapshots(agent, Arc::clone(world))
    });
    let effects = batches
        .iter()
        .flatten()
        .filter(|req| matches!(req.kind, CallbackKind::ApplyEffect { .. }))
        .count();
    (plan.expect("not cancelled"), effects)
}

#[test]
fn requests_past_the_cap_are_dropped() {
    let trips = Arc::new(AtomicU64::new(0));
    let (plan, effects) = search(2, 0, &trips);
    assert!(!plan.success, "a zero cap drops every fallback branch");
    assert_eq!(effects, 0, "nothing past the cap is sent");
    assert_eq!(trips.load(Ordering::Relaxed), 1, "one trip per search");

    let trips = Arc::new(AtomicU64::new(0));
    let (plan, effects) = search(2, 1, &trips);
    assert!(plan.success, "the branch under the cap still plans");
    assert_eq!(effects, 1, "only the request under the cap is sent");
    assert_eq!(trips.load(Ordering::Relaxed), 1);

    let trips = Arc::new(AtomicU64::new(0));
    let (plan, effects) = search(2, 2, &trips);
    assert!(plan.success);
    assert_eq!(effects, 2);
    assert_eq!(
        trips.load(Ordering::Relaxed),
        0,
        "a cap not reached trips nothing"
    );
}

#[test]
fn each_search_has_its_own_count_and_trips_add_up() {
    let trips = Arc::new(AtomicU64::new(0));
    search(2, 0, &trips);
    assert_eq!(trips.load(Ordering::Relaxed), 1);
    let (plan, effects) = search(2, 1, &trips);
    assert_eq!(
        effects, 1,
        "the second search starts its count at zero: {plan:?}"
    );
    assert_eq!(
        trips.load(Ordering::Relaxed),
        2,
        "trips add up across searches"
    );
}
