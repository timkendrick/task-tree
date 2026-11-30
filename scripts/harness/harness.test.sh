#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=harness.sh
. "$(cd "${BASH_SOURCE[0]%/*}" && pwd)/harness.sh"

# ---------------------------------------------------------------------------
# Tests for how the harness runs test functions and reports their failures.
# Each test runs a fixture suite in a separate bash process and inspects the
# results it records.
# ---------------------------------------------------------------------------

# Usage: write_fixture DIR
# Writes a fixture suite to DIR/fixture.test.sh. Its tests create marker files
# in DIR when they run past a failing command, which errexit should prevent.
write_fixture() {
  local dir="$1"
  cat > "$dir/fixture.test.sh" <<FIXTURE
#!/usr/bin/env bash
set -euo pipefail
. "$HARNESS_DIR/harness.sh"

MARKER_DIR="$dir"

fail_then_mark() {
  false
  : > "\$MARKER_DIR/body-continued"
}

test_1_exits_early() {
  false
  : > "\$MARKER_DIR/test-continued"
}

test_2_passes() {
  assert_eq "second test runs" 1 1
}

test_3_subshell_body_fails() {
  assert_succeeds_in_subshell "failing body" fail_then_mark
  assert_eq "test continues after the failing body" 1 1
}

test_4_subshell_body_passes() {
  assert_succeeds_in_subshell "passing body" true
}

run_tests "fixture"
FIXTURE
}

# Usage: run_fixture DIR [VAR=VALUE...]
# Runs DIR/fixture.test.sh with the given environment assignments and without
# any of the runner's _TT_TEST_* variables this suite inherited, writing its
# combined output to DIR/output. Returns the fixture's exit status.
run_fixture() {
  local dir="$1"; shift
  (
    local var
    for var in $(compgen -v _TT_TEST_); do
      unset "$var"
    done
    env NO_COLOR=1 "$@" bash "$dir/fixture.test.sh" >"$dir/output" 2>&1 </dev/null
  )
}

# Usage: count_results DIR KIND
# Prints how many results of KIND (p, f or s) the fixture recorded in
# DIR/results.
count_results() {
  local dir="$1" kind="$2"
  if [[ ! -f "$dir/results" ]]; then
    printf '0\n'
    return 0
  fi
  grep -c "^${kind}\$" "$dir/results" || true
}

test__harness__serial_run__reports_early_exit_and_continues() {
  local dir
  dir="$(mktemp -d "$_TEST_ROOT/fixture-XXXXXX")"
  write_fixture "$dir"

  local exit_code=0
  run_fixture "$dir" _TT_TEST_RESULTS_DIR="$dir" || exit_code=$?

  assert_success "the runner owns the exit status" "$exit_code"
  assert_contains "the early exit is recorded against the test" \
    "$(cat "$dir/failures")" "fixture: test_1_exits_early: exited with status 1"
  assert_file_not_exists "the test stops at its failing command" "$dir/test-continued"
  assert_contains "the early exit is logged" \
    "$(cat "$dir/output")" "✗ test_1_exits_early: exited with status 1"
  assert_contains "the next test runs" "$(cat "$dir/output")" "✓ second test runs"
  assert_contains "the last test runs" "$(cat "$dir/output")" "✓ passing body"
  assert_eq "every test's passes are recorded" "$(count_results "$dir" p)" "3"
  assert_eq "every failure is recorded" "$(count_results "$dir" f)" "2"
}

test__harness__standalone_run__exits_non_zero_on_early_exit() {
  local dir
  dir="$(mktemp -d "$_TEST_ROOT/fixture-XXXXXX")"
  write_fixture "$dir"

  local exit_code=0
  run_fixture "$dir" || exit_code=$?

  assert_failure "the suite fails" "$exit_code"
  assert_contains "the summary counts every test's results" \
    "$(cat "$dir/output")" "Results: 3 passed, 2 failed, 0 skipped"
  assert_contains "the summary lists the early exit" \
    "$(cat "$dir/output")" "• fixture: test_1_exits_early: exited with status 1"
}

test__harness__run_one__reports_early_exit_and_timing() {
  local dir
  dir="$(mktemp -d "$_TEST_ROOT/fixture-XXXXXX")"
  write_fixture "$dir"

  run_fixture "$dir" _TT_TEST_RESULTS_DIR="$dir" \
    _TT_TEST_RUN_ONLY=test_1_exits_early || true

  assert_eq "the early exit is recorded against the test" \
    "$(cat "$dir/failures")" "fixture: test_1_exits_early: exited with status 1"
  assert_file_not_exists "the test stops at its failing command" "$dir/test-continued"
  assert_matches "the timing line follows the failure" \
    "$(tail -n 1 "$dir/output")" '^  \([0-9]+\.[0-9]{3}s\)$'
}

test__harness__assert_succeeds_in_subshell__fails_and_continues() {
  local dir
  dir="$(mktemp -d "$_TEST_ROOT/fixture-XXXXXX")"
  write_fixture "$dir"

  run_fixture "$dir" _TT_TEST_RESULTS_DIR="$dir" \
    _TT_TEST_RUN_ONLY=test_3_subshell_body_fails || true

  assert_eq "the failing body is recorded under its label" \
    "$(cat "$dir/failures")" "failing body: exited with status 1"
  assert_file_not_exists "the body stops at its failing command" "$dir/body-continued"
  assert_contains "the test continues after the failing body" \
    "$(cat "$dir/output")" "✓ test continues after the failing body"
  assert_eq "only the body fails" "$(count_results "$dir" f)" "1"
}

test__harness__assert_succeeds_in_subshell__passes() {
  local dir
  dir="$(mktemp -d "$_TEST_ROOT/fixture-XXXXXX")"
  write_fixture "$dir"

  run_fixture "$dir" _TT_TEST_RESULTS_DIR="$dir" \
    _TT_TEST_RUN_ONLY=test_4_subshell_body_passes || true

  assert_contains "a passing body is recorded as a pass" \
    "$(cat "$dir/output")" "✓ passing body"
  assert_eq "nothing fails" "$(count_results "$dir" f)" "0"
  assert_file_not_exists "no failures are listed" "$dir/failures"
}

run_tests "harness"
