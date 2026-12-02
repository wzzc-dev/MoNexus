///|
/// Team Lite RPC method names and parameter helpers (ADR-0020 §10).

pub const METHOD_TEAM_CREATE : String = "team.create"

pub const METHOD_TEAM_GET : String = "team.get"

pub const METHOD_TEAM_LIST : String = "team.list"

pub const METHOD_TEAM_UPDATE : String = "team.update"

pub const METHOD_TEAM_ARCHIVE : String = "team.archive"

pub const METHOD_PLAN_PROPOSE : String = "plan.propose"

pub const METHOD_PLAN_GET : String = "plan.get"

pub const METHOD_PLAN_LIST : String = "plan.list"

pub const METHOD_PLAN_WITHDRAW : String = "plan.withdraw"

pub const METHOD_HANDOFF_SUBMIT : String = "handoff.submit"

pub const METHOD_HANDOFF_GET : String = "handoff.get"

pub const METHOD_HANDOFF_LIST : String = "handoff.list"

pub const METHOD_HANDOFF_ACCEPT : String = "handoff.accept"

pub const METHOD_HANDOFF_REJECT : String = "handoff.reject"

pub const METHOD_REVIEW_GET : String = "review.get"

pub const METHOD_REVIEW_REQUEST : String = "review.request"

pub const METHOD_TEAM_RUN_STATUS : String = "team.run.status"

pub const METHOD_BUDGET_GET : String = "budget.get"

pub const METHOD_TEAM_MERGE_RETRY : String = "team.merge.retry"

// ---------------------------------------------------------------------------
// Parameter helpers
// ---------------------------------------------------------------------------

///|
pub fn team_id_param(
  params : Map[String, @json.Json],
) -> Result[String, String] {
  match string_field(params, "team_id") {
    Some(value) if value.trim() != "" => Ok(value)
    _ => Err("missing team_id")
  }
}

///|
pub fn plan_id_param(
  params : Map[String, @json.Json],
) -> Result[String, String] {
  match string_field(params, "plan_id") {
    Some(value) if value.trim() != "" => Ok(value)
    _ => Err("missing plan_id")
  }
}

///|
pub fn handoff_id_param(
  params : Map[String, @json.Json],
) -> Result[String, String] {
  match string_field(params, "handoff_id") {
    Some(value) if value.trim() != "" => Ok(value)
    _ => Err("missing handoff_id")
  }
}

///|
pub fn team_expected_version_param(
  params : Map[String, @json.Json],
) -> Result[Int, String] {
  match int_field(params, "expected_version") {
    Some(value) if value >= 1 => Ok(value)
    _ => Err("missing or invalid expected_version")
  }
}

///|
pub fn expected_hash_param(
  params : Map[String, @json.Json],
) -> Result[String, String] {
  match string_field(params, "expected_hash") {
    Some(value) if value.trim() != "" => Ok(value)
    _ => Err("missing expected_hash")
  }
}

///|
pub fn plan_version_param(
  params : Map[String, @json.Json],
) -> Result[Int, String] {
  match int_field(params, "plan_version") {
    Some(value) if value >= 1 => Ok(value)
    _ => Err("missing or invalid plan_version")
  }
}

///|
pub fn node_id_param(
  params : Map[String, @json.Json],
) -> Result[String, String] {
  match string_field(params, "node_id") {
    Some(value) if value.trim() != "" => Ok(value)
    _ => Err("missing node_id")
  }
}

///|
pub fn budget_param(
  params : Map[String, @json.Json],
  key : String,
) -> BudgetPolicy? {
  match params.get(key) {
    Some(value) => team_budget_from_json(value)
    None => None
  }
}

///|
/// Parse the `nodes` array of a Plan proposal. A malformed node rejects the
/// whole request; there is no partial Plan.
pub fn plan_nodes_param(
  params : Map[String, @json.Json],
) -> Result[Array[PlanNode], String] {
  let items = match params.get("nodes") {
    Some(@json.Json::Array(values)) => values
    _ => return Err("missing nodes array")
  }
  let nodes : Array[PlanNode] = []
  for item in items {
    match plan_node_from_json(item) {
      Some(node) => nodes.push(node)
      None => return Err("malformed Plan node")
    }
  }
  Ok(nodes)
}

///|
pub fn plan_edges_param(
  params : Map[String, @json.Json],
) -> Result[Array[PlanEdge], String] {
  let items = match params.get("edges") {
    Some(@json.Json::Array(values)) => values
    None => return Ok([])
    _ => return Err("edges must be an array")
  }
  let edges : Array[PlanEdge] = []
  for item in items {
    match plan_edge_from_json(item) {
      Some(edge) => edges.push(edge)
      None => return Err("malformed Plan edge")
    }
  }
  Ok(edges)
}

///|
/// Parse the optional `replan_dispositions` array. Missing means an empty
/// array; a malformed entry rejects the whole proposal.
pub fn plan_replan_dispositions_param(
  params : Map[String, @json.Json],
) -> Result[Array[ReplanDisposition], String] {
  let items = match params.get("replan_dispositions") {
    Some(@json.Json::Array(values)) => values
    None => return Ok([])
    _ => return Err("replan_dispositions must be an array")
  }
  let out : Array[ReplanDisposition] = []
  for item in items {
    match replan_disposition_from_json(item) {
      Some(disposition) => out.push(disposition)
      None => return Err("malformed replan disposition")
    }
  }
  Ok(out)
}

///|
pub fn handoff_verification_param(
  params : Map[String, @json.Json],
) -> Result[HandoffVerification, String] {
  match params.get("verification") {
    Some(value) =>
      match handoff_verification_from_json(value) {
        Some(parsed) => Ok(parsed)
        None => Err("malformed verification")
      }
    None => Err("missing verification object")
  }
}

///|
pub fn handoff_open_questions_param(
  params : Map[String, @json.Json],
) -> Result[Array[HandoffOpenQuestion], String] {
  let items = match params.get("open_questions") {
    Some(@json.Json::Array(values)) => values
    None => return Ok([])
    _ => return Err("open_questions must be an array")
  }
  let out : Array[HandoffOpenQuestion] = []
  for item in items {
    match handoff_open_question_from_json(item) {
      Some(question) => out.push(question)
      None => return Err("malformed open question")
    }
  }
  Ok(out)
}

///|
pub fn commit_ref_param(
  params : Map[String, @json.Json],
) -> Result[CommitRef?, String] {
  match params.get("commit_ref") {
    Some(value) =>
      match commit_ref_from_json(value) {
        Some(parsed) => Ok(Some(parsed))
        None => Err("malformed commit_ref")
      }
    None => Ok(None)
  }
}

///|
pub fn string_array_param(
  params : Map[String, @json.Json],
  key : String,
) -> Array[String] {
  match params.get(key) {
    Some(@json.Json::Array(items)) => {
      let out : Array[String] = []
      for item in items {
        match item {
          @json.Json::String(value) =>
            if value.trim() != "" {
              out.push(value)
            }
          _ => ()
        }
      }
      out
    }
    _ => []
  }
}
