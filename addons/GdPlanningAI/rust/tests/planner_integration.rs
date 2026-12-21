// SPDX-License-Identifier: Apache-2.0
// Copyright 2025 Ethan Wilson
// https://github.com/WahahaYes/GdPlanningAI

//! Engine behavior the scenario fixtures (`scenarios.rs`) cannot express: how many callbacks
//! and branches a plan costs. Result-shaped planner cases belong in `tests/scenarios/`.

mod common;
use common::{
    hunger_answers, inputs, reduce_hunger, run_answering_between_steps, run_to_completion,
    spawn_responder,
};

use gdplanningai_rust::effect_ir::{EffectAmount, EffectOp, EffectTarget};
use gdplanningai_rust::plan_tree::PlanResult;
use gdplanningai_rust::plan_types::{
    ActionSpec, CallbackKind, CallbackRequest, CallbackResponse, GoalSpec, PreconditionSpec,
};
use gdplanningai_rust::planner::{EngineConfig, PlannerEngine};
use gdplanningai_rust::precondition::{PreconditionOp, PreconditionTarget};
use gdplanningai_rust::requirement::{ProvisionSpec, RequirementSpec};
use gdplanningai_rust::snapshot::{BlackboardSnapshot, VariantSnapshot};
use std::collections::HashMap;
use std::sync::Arc;
use std::sync::mpsc;

fn make_agent(hunger: i64) -> BlackboardSnapshot {
    let mut props = HashMap::new();
    props.insert("hunger".to_string(), VariantSnapshot::Int(hunger));
    BlackboardSnapshot {
        properties: Arc::new(props),
        objects: Arc::new(HashMap::new()),
    }
}

fn make_world() -> BlackboardSnapshot {
    BlackboardSnapshot {
        properties: Arc::new(HashMap::new()),
        objects: Arc::new(HashMap::new()),
    }
}

fn hunger_less_than(threshold: i64) -> PreconditionSpec {
    PreconditionSpec::Builtin {
        target: PreconditionTarget::Agent,
        operation: PreconditionOp::LessThan,
        property_name: "hunger".to_string(),
        value: Some(VariantSnapshot::Int(threshold)),
    }
}

fn run_planner(
    agent: BlackboardSnapshot,
    world: BlackboardSnapshot,
    actions: Vec<ActionSpec>,
    goals: Vec<GoalSpec>,
    max_depth: usize,
    request_tx: mpsc::Sender<CallbackRequest>,
) -> Option<PlanResult> {
    gdplanningai_rust::logger::init_log_channel();
    gdplanningai_rust::logger::set_log_level(gdplanningai_rust::logger::LogLevel::Debug);

    let mut engine = PlannerEngine::new(
        inputs(actions, agent, world, request_tx),
        EngineConfig {
            max_depth,
            ..EngineConfig::default()
        },
    );
    run_to_completion(&mut engine, &goals)
}

#[test]
fn verification_reuses_the_discovered_first_step() {
    // Discovery already simulated eat from the initial state, so verifying the one-step plan
    // reuses that post-state: the effect callback fires once, not twice.
    let actions = vec![ActionSpec {
        name: "eat".to_string(),
        cost_callable_id: Some(0),
        effect_callable_id: Some(0),
        effect_spec: None,
        preconditions: vec![],
        validity_checks: vec![],
        requirements: vec![],
        provisions: vec![],
        dependent_object_ids: vec![],
    }];
    let goals = vec![GoalSpec {
        name: "satisfy_hunger".to_string(),
        reward: 10.0,
        desired_state: vec![hunger_less_than(30)],
        original_index: 0,
    }];

    let effect_calls = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let counter = Arc::clone(&effect_calls);
    let mut answer = hunger_answers(5.0, 60);
    let req_tx = spawn_responder(move |req| {
        if matches!(req.kind, CallbackKind::ApplyEffect { .. }) {
            counter.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        }
        answer(req)
    });

    let plan = run_planner(make_agent(80), make_world(), actions, goals, 10, req_tx)
        .expect("should produce a plan");
    assert!(plan.success);
    assert_eq!(plan.action_chain, vec![0]);
    assert_eq!(
        effect_calls.load(std::sync::atomic::Ordering::Relaxed),
        1,
        "verification should reuse discovery's simulation of step 0"
    );
}

/// A node parked on a cost callback re-expands only the candidates still missing when it
/// resumes, so the children it added before parking are not added twice.
#[test]
fn resumed_node_adds_each_candidate_once() {
    let dec_hunger = || {
        Some(vec![EffectOp::Dec {
            target: EffectTarget::AgentProp {
                prop: "hunger".to_string(),
            },
            amount: EffectAmount::Direct(60.0),
        }])
    };
    let action = |name: &str, cost_callable_id: Option<usize>| ActionSpec {
        name: name.to_string(),
        cost_callable_id,
        effect_callable_id: None,
        effect_spec: dec_hunger(),
        preconditions: vec![],
        validity_checks: vec![],
        requirements: vec![],
        provisions: vec![],
        dependent_object_ids: vec![],
    };
    let goals = vec![GoalSpec {
        name: "full".to_string(),
        reward: 1.0,
        desired_state: vec![hunger_less_than(30)],
        original_index: 0,
    }];
    let (req_tx, requests) = mpsc::channel();
    let mut engine = PlannerEngine::new(
        inputs(
            vec![action("pricey", Some(0)), action("cheap", None)],
            make_agent(80),
            make_world(),
            req_tx,
        ),
        EngineConfig::default(),
    );

    let (plan, batches) = run_answering_between_steps(&mut engine, &goals, &requests, |_| {
        CallbackResponse::Float(5.0)
    });

    let plan = plan.expect("search completes");
    assert_eq!(plan.action_chain, vec![1], "cheap wins");
    assert_eq!(
        batches.iter().map(Vec::len).sum::<usize>(),
        1,
        "only pricey's cost is asked for"
    );
    let summary = engine.debug_tree().summary();
    assert!(
        summary.contains("Branches: 3 "),
        "the root and one child per action: {summary}"
    );
}

/// Branches replaying the same step from the same state share one effect request and its
/// answer, including while that request is still in flight.
#[test]
fn branches_share_a_step_in_flight() {
    // Two equal chains, [get_apple, eat] and [get_bread, eat]: both providers bind the same
    // food and change nothing, so both branches replay eat from one state with one binding.
    let action = |name: &str| ActionSpec {
        name: name.to_string(),
        cost_callable_id: None,
        effect_callable_id: None,
        effect_spec: None,
        preconditions: vec![],
        validity_checks: vec![],
        requirements: vec![],
        provisions: vec![],
        dependent_object_ids: vec![],
    };
    let provider = |name: &str| ActionSpec {
        provisions: vec![ProvisionSpec::Binding {
            binding_name: "food".to_string(),
            value: VariantSnapshot::ObjectRef(1),
        }],
        ..action(name)
    };
    let eat = ActionSpec {
        effect_callable_id: Some(0),
        requirements: vec![RequirementSpec::BindingExists {
            binding_name: "food".to_string(),
        }],
        ..action("eat")
    };
    let goals = vec![GoalSpec {
        name: "full".to_string(),
        reward: 1.0,
        desired_state: vec![hunger_less_than(30)],
        original_index: 0,
    }];
    let (req_tx, requests) = mpsc::channel();
    let mut engine = PlannerEngine::new(
        inputs(
            vec![provider("get_apple"), provider("get_bread"), eat],
            make_agent(80),
            make_world(),
            req_tx,
        ),
        EngineConfig::default(),
    );

    let (plan, batches) = run_answering_between_steps(&mut engine, &goals, &requests, |req| {
        let CallbackKind::ApplyEffect { agent, world } = &req.kind else {
            panic!("only effects are asked for");
        };
        let mut agent = Arc::clone(agent);
        reduce_hunger(Arc::make_mut(&mut agent), 60);
        CallbackResponse::UpdatedSnapshots(agent, Arc::clone(world))
    });

    assert!(plan.expect("search completes").success);
    let asked: Vec<_> = batches
        .iter()
        .flatten()
        .map(|req| {
            let CallbackKind::ApplyEffect { agent, .. } = &req.kind else {
                unreachable!()
            };
            (Arc::as_ptr(agent), req.bindings.clone())
        })
        .collect();
    for (i, step) in asked.iter().enumerate() {
        assert!(
            !asked[i + 1..].contains(step),
            "a step from one state is asked for once: {asked:?}"
        );
    }
}

/// Discovery asks for the custom preconditions of every candidate in the same pass, one in
/// flight per candidate, and asks for each answer once.
#[test]
fn candidates_ask_for_custom_preconditions_together() {
    let action = |name: &str| ActionSpec {
        name: name.to_string(),
        cost_callable_id: None,
        effect_callable_id: None,
        effect_spec: None,
        preconditions: vec![],
        validity_checks: vec![],
        requirements: vec![],
        provisions: vec![],
        dependent_object_ids: vec![],
    };
    let custom = |callable_id| PreconditionSpec::Custom {
        callable_id,
        dependent_object_ids: vec![],
    };
    let goals = vec![GoalSpec {
        name: "ready".to_string(),
        reward: 1.0,
        desired_state: vec![custom(0), custom(1)],
        original_index: 0,
    }];
    let (req_tx, requests) = mpsc::channel();
    let mut engine = PlannerEngine::new(
        inputs(
            vec![action("first"), action("second")],
            make_agent(80),
            make_world(),
            req_tx,
        ),
        EngineConfig::default(),
    );

    let (plan, batches) = run_answering_between_steps(&mut engine, &goals, &requests, |req| {
        assert!(matches!(req.kind, CallbackKind::EvalCustomPrecond { .. }));
        CallbackResponse::Bool(true)
    });

    assert!(plan.expect("search completes").success);
    assert_eq!(
        batches[0].len(),
        2,
        "one precondition in flight per candidate"
    );
    let asked = |batch: &Vec<CallbackRequest>| -> Vec<(usize, *const BlackboardSnapshot)> {
        batch
            .iter()
            .map(|req| match &req.kind {
                CallbackKind::EvalCustomPrecond { agent, .. } => {
                    (req.callable_id, Arc::as_ptr(agent))
                }
                _ => unreachable!(),
            })
            .collect()
    };
    for (i, batch) in batches.iter().enumerate() {
        let earlier: Vec<_> = batches[..i].iter().flat_map(asked).collect();
        assert!(
            asked(batch).iter().all(|step| !earlier.contains(step)),
            "an answered precondition is not asked again"
        );
    }
}
