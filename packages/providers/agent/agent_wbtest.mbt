///|
/// ADR-0011: ssh exit 255, an unobservable status and a signal death of the
/// local client all mean the transport was lost.
test "remote EOF maps 255, signals and unknown to lost" {
  assert_eq(remote_eof_stop_reason(None), "lost")
  assert_eq(remote_eof_stop_reason(Some(255)), "lost")
  assert_eq(remote_eof_stop_reason(Some(-9)), "lost")
  assert_eq(remote_eof_stop_reason(Some(-15)), "lost")
}

///|
/// ADR-0011: any other observed exit code is the remote agent exiting
/// mid-turn.
test "remote EOF maps other exit codes to interrupted" {
  assert_eq(remote_eof_stop_reason(Some(0)), "interrupted")
  assert_eq(remote_eof_stop_reason(Some(1)), "interrupted")
  assert_eq(remote_eof_stop_reason(Some(3)), "interrupted")
}

///|
/// The readable error is stable, free of paths/credentials and only set for
/// the two remote failure classes.
test "remote EOF last_error is readable and bounded" {
  assert_eq(remote_eof_last_error("lost"), "remote agent connection lost")
  assert_eq(remote_eof_last_error("interrupted"), "remote agent exited mid-turn")
  assert_eq(remote_eof_last_error("exited"), "")
  assert_eq(remote_eof_last_error("cancelled"), "")
}

///|
/// The default adapter must stay on the maintained package name. The old
/// `claude-code-acp` line bundles an SDK that cannot reuse a current Claude
/// Code login and fails every prompt with "Authentication required".
test "default ACP adapter is the maintained Claude package" {
  assert_eq(default_acp_command(), "npx")
  let args = default_acp_args()
  assert_eq(args.length(), 2)
  assert_eq(args[0], "-y")
  assert_eq(args[1], "@agentclientprotocol/claude-agent-acp@0.113.0")
}

///|
/// Only DSH's activation race is retried; every other handshake failure must
/// be reported on the first attempt.
test "only inactive-context handshake errors are transient" {
  assert_true(is_transient_acp_session_error(
    "ACP error response: {\"code\":-32603,\"message\":\"Internal error\",\"data\":{\"details\":\"cannot create effect on inactive context\"}}",
  ))
  assert_false(is_transient_acp_session_error(
    "ACP error response: {\"code\":-32603,\"message\":\"Internal error\",\"data\":{\"details\":\"authentication required\"}}",
  ))
  assert_false(is_transient_acp_session_error("agent closed stdout before responding to session/new"))
}
