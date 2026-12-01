///|
/// Team Lite event types (ADR-0020 §9). They live in the same append-only
/// events table as every other object; no team-local event store exists.

pub const EVENT_TEAM_CREATED : String = "team.created"

pub const EVENT_TEAM_UPDATED : String = "team.updated"

pub const EVENT_TEAM_ARCHIVED : String = "team.archived"

pub const EVENT_TEAM_MEMBER_ADDED : String = "team.member.added"

pub const EVENT_TEAM_MEMBER_REMOVED : String = "team.member.removed"

pub const EVENT_PLAN_PROPOSED : String = "plan.proposed"

pub const EVENT_PLAN_APPROVED : String = "plan.approved"

pub const EVENT_PLAN_REJECTED : String = "plan.rejected"

pub const EVENT_PLAN_WITHDRAWN : String = "plan.withdrawn"

pub const EVENT_PLAN_SUPERSEDED : String = "plan.superseded"

pub const EVENT_TASK_PLAN_MATERIALIZED : String = "task.plan.materialized"

pub const EVENT_HANDOFF_SUBMITTED : String = "handoff.submitted"

pub const EVENT_HANDOFF_ACCEPTED : String = "handoff.accepted"

pub const EVENT_HANDOFF_REJECTED : String = "handoff.rejected"

pub const EVENT_HANDOFF_SUPERSEDED : String = "handoff.superseded"

pub const EVENT_REVIEW_REQUESTED : String = "review.requested"

pub const EVENT_REVIEW_DECIDED : String = "review.decided"

pub const EVENT_BUDGET_RESERVED : String = "budget.reserved"

pub const EVENT_BUDGET_RECONCILED : String = "budget.reconciled"

pub const EVENT_BUDGET_WARNING : String = "budget.warning"

pub const EVENT_BUDGET_EXCEEDED : String = "budget.exceeded"

pub const EVENT_BUDGET_RELEASED : String = "budget.released"

pub const EVENT_TEAM_SCHEDULE_BLOCKED : String = "team.schedule.blocked"

pub const EVENT_TEAM_SCHEDULE_READY : String = "team.schedule.ready"

pub const EVENT_TEAM_MERGE_CONFLICT : String = "team.merge.conflict"

pub const EVENT_TEAM_MERGE_COMPLETED : String = "team.merge.completed"

pub const EVENT_TASK_DEAD_LETTERED : String = "task.dead_lettered"

///|
pub fn team_event_is_known(event_type : String) -> Bool {
  event_type == EVENT_TEAM_CREATED ||
  event_type == EVENT_TEAM_UPDATED ||
  event_type == EVENT_TEAM_ARCHIVED ||
  event_type == EVENT_TEAM_MEMBER_ADDED ||
  event_type == EVENT_TEAM_MEMBER_REMOVED ||
  event_type == EVENT_PLAN_PROPOSED ||
  event_type == EVENT_PLAN_APPROVED ||
  event_type == EVENT_PLAN_REJECTED ||
  event_type == EVENT_PLAN_WITHDRAWN ||
  event_type == EVENT_PLAN_SUPERSEDED ||
  event_type == EVENT_TASK_PLAN_MATERIALIZED ||
  event_type == EVENT_HANDOFF_SUBMITTED ||
  event_type == EVENT_HANDOFF_ACCEPTED ||
  event_type == EVENT_HANDOFF_REJECTED ||
  event_type == EVENT_HANDOFF_SUPERSEDED ||
  event_type == EVENT_REVIEW_REQUESTED ||
  event_type == EVENT_REVIEW_DECIDED ||
  event_type == EVENT_BUDGET_RESERVED ||
  event_type == EVENT_BUDGET_RECONCILED ||
  event_type == EVENT_BUDGET_WARNING ||
  event_type == EVENT_BUDGET_EXCEEDED ||
  event_type == EVENT_BUDGET_RELEASED ||
  event_type == EVENT_TEAM_SCHEDULE_BLOCKED ||
  event_type == EVENT_TEAM_SCHEDULE_READY ||
  event_type == EVENT_TEAM_MERGE_CONFLICT ||
  event_type == EVENT_TEAM_MERGE_COMPLETED ||
  event_type == EVENT_TASK_DEAD_LETTERED
}
