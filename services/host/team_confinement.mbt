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
fn worktree_confinement_command(command : String, cwd : String) -> String {
  let quoted_cwd = shell_single_quote(cwd)
  // The tmpfs must come before the worktree bind or it hides the bind target.
  "bwrap --die-with-parent --unshare-pid --unshare-ipc --unshare-uts " +
  "--ro-bind / / --tmpfs /tmp --bind " +
  quoted_cwd +
  " " +
  quoted_cwd +
  " " +
  worktree_cache_binds() +
  " --chdir " +
  quoted_cwd +
  " --dev-bind /dev /dev --proc /proc -- /bin/sh -c " +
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
  Ok(worktree_confinement_command(command, cwd))
}
