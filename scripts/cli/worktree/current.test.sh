#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=../../harness/harness.sh
. "$(cd "${BASH_SOURCE[0]%/*}" && pwd)/../../harness/harness.sh"


test_worktree_current__prints_worktree_name() {
  setup_workspace "wt-current-name"
  proj_id=$(create_project "proj" "Project") || true
  checkout_task "$proj_id" >/dev/null || true
  task_id=$(create_task "my-task" "My Task") || true
  worktree_path=$(create_task_worktree "$task_id")

  output="" exit_code=0
  output=$(run_tt_in_worktree "$worktree_path" worktree current 2>&1) || exit_code=$?
  assert_success "exit code" "$exit_code"
  assert_eq "prints the worktree name" "$output" "$task_id"
}


test_worktree_current__from_subdirectory() {
  setup_workspace "wt-current-subdir"
  proj_id=$(create_project "proj" "Project") || true
  checkout_task "$proj_id" >/dev/null || true
  task_id=$(create_task "my-task" "My Task") || true
  worktree_path=$(create_task_worktree "$task_id")
  mkdir -p "$worktree_path/nested/dir"

  output="" exit_code=0
  output=$(run_tt_in_worktree "$worktree_path/nested/dir" worktree current 2>&1) || exit_code=$?
  assert_success "exit code" "$exit_code"
  assert_eq "prints the enclosing worktree name" "$output" "$task_id"
}


test_worktree_current__canonical_repository_errors() {
  setup_workspace "wt-current-canonical"
  output="" exit_code=0
  output=$(run_tt_in_worktree "$REPO" worktree current 2>&1) || exit_code=$?
  assert_failure "canonical repository rejected" "$exit_code"
  assert_contains "reports the canonical repository" "$output" "canonical repository"
}


test_worktree_current__outside_repository_errors() {
  setup_workspace "wt-current-outside"
  local outside
  outside="$(cd "$REPO/.." && pwd -P)/outside"
  mkdir -p "$outside"
  output="" exit_code=0
  output=$(run_tt_in_worktree "$outside" worktree current 2>&1) || exit_code=$?
  assert_failure "outside any repository rejected" "$exit_code"
  assert_contains "reports no enclosing worktree" "$output" "Not inside a worktree"
}


test_worktree_current__rejects_unknown_flags() {
  setup_workspace "wt-current-unknown-flag"
  output="" exit_code=0
  output=$(run_tt worktree current --unknown 2>&1) || exit_code=$?
  assert_failure "unknown flag rejected" "$exit_code"
}


test_worktree_current__rejects_positional_args() {
  setup_workspace "wt-current-pos-arg"
  output="" exit_code=0
  output=$(run_tt worktree current somearg 2>&1) || exit_code=$?
  assert_failure "positional argument rejected" "$exit_code"
}


test_worktree_current__help() {
  setup_workspace "wt-current-help"
  output="" exit_code=0
  output=$(run_tt worktree current --help 2>&1) || exit_code=$?
  assert_success "exit code" "$exit_code"
  assert_usage_command_name "command name" "$output" "tt worktree current"
}


run_tests "tt worktree current"
