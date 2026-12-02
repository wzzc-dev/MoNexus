///|
/// Team command/verify execution is confined to the Run worktree. bwrap is
/// the only supported Linux implementation in S3; a missing/unsupported
/// sandbox fails closed instead of silently running unconfined.

fn shell_single_quote(value : String) -> String {
  "'" + value.replace_all(old="'", new="'\\''") + "'"
}

///|
/// Package-manager caches must stay writable for confined builds. Only the
/// MoonBit cache directory is writable; the registry is read-only and the
/// credential-bearing `$HOME/.moon` root is never mounted read-write.
fn worktree_cache_binds() -> String {
  let home = match @env.get_env_var("HOME") {
    Some(value) => value
    None => ""
  }
  if home == "" {
    return ""
  }
  let cache = shell_single_quote(home + "/.moon/cache")
  let registry = shell_single_quote(home + "/.moon/registry")
  "--bind-try " + cache + " " + cache + " " +
  "--ro-bind-try " + registry + " " + registry + " "
}

///|
fn worktree_workspace_bind(workspace_root : String) -> String {
  if workspace_root == "" {
    return ""
  }
  let quoted = shell_single_quote(workspace_root)
  // A worktree's `.git` file points into the main repository's metadata,
  // which can live under /tmp. The tmpfs below hides all of /tmp, so Git
  // commands (including Review diffs) fail with "not a git repository"
  // unless the workspace root is exposed again, read-only.
  "--ro-bind-try " + quoted + " " + quoted + " "
}

///|
fn worktree_confinement_command(
  command : String,
  cwd : String,
  workspace_root~ : String = "",
) -> String {
  let quoted_cwd = shell_single_quote(cwd)
  // The tmpfs must come before the worktree bind or it hides the bind target.
  "bwrap --die-with-parent --unshare-pid --unshare-ipc --unshare-uts " +
  "--ro-bind / / --tmpfs /tmp --bind " +
  quoted_cwd +
  " " +
  quoted_cwd +
  " " +
  worktree_workspace_bind(workspace_root) +
  " " +
  worktree_cache_binds() +
  " --chdir " +
  quoted_cwd +
  " --dev-bind /dev /dev --proc /proc -- /bin/sh -c " +
  shell_single_quote(command)
}

///|
/// Runtime confinement is evaluated on the node. The primary does not know
/// the node-absolute cwd, so the wrapper asks the node shell for it. A node
/// without bwrap fails with a non-zero status; there is no unconfined
/// fallback. Cache binds are intentionally omitted because the node's HOME is
/// not the primary's; a verify command that needs a writable build cache must
/// add it explicitly and pass review.
fn runtime_worktree_confinement_command(command : String) -> String {
  "cwd=\"$(pwd -P)\"; " +
  "if ! command -v bwrap >/dev/null 2>&1; then " +
  "echo 'worktree_confinement_unavailable: bwrap is required for Team Runs' >&2; " +
  "exit 127; fi; " +
  "exec bwrap --die-with-parent --unshare-pid --unshare-ipc --unshare-uts " +
  "--ro-bind / / --tmpfs /tmp --bind \"$cwd\" \"$cwd\" " +
  "--chdir \"$cwd\" --dev-bind /dev /dev --proc /proc -- /bin/sh -c " +
  shell_single_quote(command)
}

///|
async fn bwrap_available() -> Bool {
  let result = @async.with_timeout_opt(
    2_000,
    async fn() {
      let (code, stdout, _) = @process.collect_output(
        "/bin/sh",
        ["-c", "command -v bwrap"],
      ) catch {
        _ => return false
      }
      let text = stdout.text() catch { _ => "" }
      code == 0 && text.trim() != ""
    },
  )
  match result {
    Some(value) => value
    None => false
  }
}

///|
async fn team_confined_shell_command(
  run : @contracts.RunRecord,
  machine_local : Bool,
  cwd : String,
  command : String,
  workspace_root~ : String = "",
) -> Result[String, String] {
  // Non-Team Runs keep their existing provider path byte-for-byte.
  if run.team_id == "" {
    return Ok(command)
  }
  if run.environment_id != "" {
    // Container exec has its own mount boundary; the worktree bind is not
    // visible there, so Team container commands fail closed in S3.
    return Err("team confinement is unavailable for environment runs")
  }
  if !machine_local {
    return Err("team confinement is unavailable for remote workspaces")
  }
  if !bwrap_available() {
    return Err(
      "worktree_confinement_unavailable: bwrap is required for Team Runs",
    )
  }
  Ok(worktree_confinement_command(command, cwd, workspace_root~))
}

///|
/// Team confinement for a Run executing on an A1 runtime node. Environment
/// container execution remains fail-closed; the node shell wraps the command
/// in bwrap and exits non-zero when the sandbox is unavailable.
pub fn team_confined_runtime_shell_command(
  run : @contracts.RunRecord,
  command : String,
) -> Result[String, String] {
  if run.team_id == "" {
    return Ok(command)
  }
  if run.environment_id != "" {
    return Err("team confinement is unavailable for environment runs")
  }
  Ok(runtime_worktree_confinement_command(command))
}
