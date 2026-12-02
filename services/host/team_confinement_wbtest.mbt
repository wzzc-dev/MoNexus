///|
/// S3 confinement tests: the wrapper quotes the command and worktree, and
/// unsupported transports fail closed rather than running unconfined.

fn confinement_test_run(team_id : String) -> @contracts.RunRecord {
  @contracts.RunRecord::new(
    id="run_01TEST00000000000000000000",
    task_id="tsk_01TEST00000000000000000000",
    agent_id="agt_01TEST00000000000000000000",
    machine_id="",
    workspace_id="wsp_01TEST00000000000000000000",
    worktree_id="wt_01TEST00000000000000000000",
    environment_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="moon test",
    prompt="",
    idempotency_key="team/test/1",
    created_at="2026-12-01T00:00:00Z",
    team_id~,
  )
}

///|
test "worktree confinement binds the worktree and quotes the command" {
  let wrapper = worktree_confinement_command(
    "echo 'hello' > result.txt",
    "/tmp/worktree's path",
  )
  assert_true(wrapper.contains("--die-with-parent"))
  assert_true(wrapper.contains("--unshare-pid"))
  assert_true(wrapper.contains("--ro-bind / /"))
  assert_true(wrapper.contains("--tmpfs /tmp"))
  assert_true(wrapper.contains("--bind '/tmp/worktree'\\''s path'"))
  assert_true(wrapper.contains("--chdir '/tmp/worktree'\\''s path'"))
  assert_true(wrapper.contains("'/bin/sh'") || wrapper.contains("/bin/sh -c"))
  assert_true(wrapper.contains("hello"))
  assert_true(wrapper.contains("> result.txt"))
}

///|
test "worktree confinement keeps build caches writable without exposing credentials" {
  let wrapper = worktree_confinement_command("true", "/tmp/worktree")
  match @env.get_env_var("HOME") {
    Some(home) =>
      if home != "" {
        let cache = "'" + home + "/.moon/cache'"
        let registry = "'" + home + "/.moon/registry'"
        assert_true(wrapper.contains("--bind-try " + cache + " " + cache))
        assert_true(
          wrapper.contains("--ro-bind-try " + registry + " " + registry),
        )
        assert_true(!wrapper.contains("--bind " + "'" + home + "/.moon'"))
      }
    None => ()
  }
}

///|
test "runtime Team confinement resolves the node cwd and has no unconfined fallback" {
  let wrapper = runtime_worktree_confinement_command("echo 'node' > result.txt")
  assert_true(wrapper.contains("cwd=\"$(pwd -P)\""))
  assert_true(wrapper.contains("command -v bwrap"))
  assert_true(wrapper.contains("exit 127"))
  assert_true(wrapper.contains("--bind \"$cwd\" \"$cwd\""))
  assert_true(wrapper.contains("--chdir \"$cwd\""))
  assert_true(wrapper.contains("'echo '\\''node'\\'' > result.txt'"))
  let run = confinement_test_run("tm_01TEST00000000000000000000")
  match team_confined_runtime_shell_command(run, "true") {
    Ok(value) => assert_true(value.contains("bwrap"))
    Err(message) => fail("runtime Team confinement rejected a plain Run: " + message)
  }
  let environment_run = {
    ..run,
    environment_id: "env_01TEST00000000000000000000",
  }
  match team_confined_runtime_shell_command(environment_run, "true") {
    Ok(_) => fail("environment Team Run must fail closed")
    Err(_) => assert_true(true)
  }
}

///|
async test "non-team runs keep the original command" {
  let run = confinement_test_run("")
  let result = match
    team_confined_shell_command(run, true, "/tmp/worktree", "moon test") {
    Ok(value) => value
    Err(message) => message
  }
  assert_eq(result, "moon test")
}

///|
async test "remote team workspaces fail closed" {
  let run = confinement_test_run("tm_01TEST00000000000000000000")
  let result = match
    team_confined_shell_command(
      run,
      false,
      "/tmp/worktree",
      "moon test",
    ) {
    Ok(value) => value
    Err(message) => message
  }
  assert_true(result.contains("unavailable for remote"))
}

///|
async test "team environment runs fail closed" {
  let run = {
    ..confinement_test_run("tm_01TEST00000000000000000000"),
    environment_id: "env_01TEST00000000000000000000",
  }
  let result = match
    team_confined_shell_command(run, true, "/tmp/worktree", "moon test") {
    Ok(value) => value
    Err(message) => message
  }
  assert_true(result.contains("unavailable for environment"))
}

///|
/// Live proof that the wrapper really confines a Team command: writing inside
/// the worktree is a real host write, while `cd ..` and a symlink pointing at
/// the parent cannot modify host files. `--tmpfs /tmp` means a write outside
/// the worktree can land in the sandbox's ephemeral tmpfs, so the assertion is
/// host content integrity rather than an exit code. Machines without bwrap
/// skip instead of running unconfined.
async test "worktree confinement blocks cd and symlink escapes" {
  if !bwrap_available() {
    println("worktree confinement e2e skipped: bwrap is not available")
    return
  }
  let dir = @fs.tmpdir(prefix="monexus-team-bwrap-")
  defer @fs.rmdir(dir, recursive=true)
  let worktree = dir + "/worktree"
  @fs.mkdir(worktree, permission=0o700, recursive=true, allow_exist=true) catch {
    _ => fail("cannot create the worktree")
  }
  let inside = worktree_confinement_command("echo inside > inside.txt", worktree)
  let (inside_code, _, inside_error) = @process.collect_output(
    "/bin/sh",
    ["-c", inside],
    cwd=worktree,
  ) catch {
    _ => fail("cannot run the confined command")
  }
  if inside_code != 0 {
    fail(
      "confined in-worktree write failed: " +
      (inside_error.text() catch { _ => "unknown error" }),
    )
  }
  assert_true(@fs.exists(worktree + "/inside.txt") catch { _ => false })
  let sentinel = dir + "/sentinel.txt"
  @fs.write_file(sentinel, "original\n", permission=0o600) catch {
    _ => fail("cannot write the sentinel")
  }
  let escape = worktree_confinement_command(
    "cd .. && echo escaped > sentinel.txt",
    worktree,
  )
  let (_, _, _) = @process.collect_output(
    "/bin/sh",
    ["-c", escape],
    cwd=worktree,
  ) catch {
    _ => fail("cannot run the escape probe")
  }
  assert_eq(
    @fs.read_file(sentinel).text() catch { _ => "" },
    "original\n",
  )
  let (link_code, _, _) = @process.collect_output(
    "/bin/sh",
    ["-c", "ln -s ../sentinel.txt leak"],
    cwd=worktree,
  ) catch {
    _ => fail("cannot create the symlink probe")
  }
  assert_eq(link_code, 0)
  let link_write = worktree_confinement_command(
    "echo pwned > leak",
    worktree,
  )
  let (_, _, _) = @process.collect_output(
    "/bin/sh",
    ["-c", link_write],
    cwd=worktree,
  ) catch {
    _ => fail("cannot run the symlink probe")
  }
  assert_eq(
    @fs.read_file(sentinel).text() catch { _ => "" },
    "original\n",
  )
}

///|
/// Verify commands are commonly written as `sh -c '...'`. The wrapper must
/// preserve those nested single quotes instead of letting the outer shell
/// terminate the command early.
async test "worktree confinement preserves nested sh -c quoting" {
  if !bwrap_available() {
    println("nested quoting e2e skipped: bwrap is not available")
    return
  }
  let dir = @fs.tmpdir(prefix="monexus-team-bwrap-quote-")
  defer @fs.rmdir(dir, recursive=true)
  @fs.write_file(
    dir + "/ci.log",
    "exec_raise is unbound\nSqliteError has no method to_string\n",
    permission=0o600,
  ) catch {
    _ => fail("cannot write ci.log")
  }
  let command =
    "sh -c 'grep -q \"exec_raise is unbound\" ci.log && grep -q \"SqliteError has no method to_string\" ci.log'"
  let wrapper = worktree_confinement_command(command, dir)
  let (code, _, stderr) = @process.collect_output(
    "/bin/sh",
    ["-c", wrapper],
    cwd=dir,
  ) catch {
    _ => fail("cannot run the nested quoting probe")
  }
  if code != 0 {
    fail(
      "nested quoting failed: " +
      (stderr.text() catch { _ => "unknown error" }) +
      "\nwrapper=" +
      wrapper,
    )
  }
}
