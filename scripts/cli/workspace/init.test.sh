#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=../../harness/harness.sh
. "$(cd "${BASH_SOURCE[0]%/*}" && pwd)/../../harness/harness.sh"


test_workspace_init__basic_initialization() {
  setup_workspace "init-basic"
  repo="$_TEST_ROOT/init-basic-alt/repo"
  virtual="$_TEST_ROOT/init-basic-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?

  assert_success "init succeeds" "$exit_code"
  assert_file_exists ".tt/config.toml exists" "$repo/.tt/config.toml"
  assert_file_exists ".tt/.gitignore exists" "$repo/.tt/.gitignore"
  assert_file_exists ".tt/history exists" "$repo/.tt/history"

  config="$(cat "$repo/.tt/config.toml")"
  assert_contains "config has task_prefix" "$config" 'task_prefix = "task/"'
  assert_contains "config has project_prefix" "$config" 'project_prefix = "project/"'

  gitignore=$'\n'"$(cat "$repo/.tt/.gitignore")"$'\n'
  assert_contains "gitignore has /history" "$gitignore" $'\n/history\n'
  assert_contains "gitignore has /history.lock" "$gitignore" $'\n/history.lock\n'
  assert_contains "gitignore has /workspace" "$gitignore" $'\n/workspace\n'

  assert_symlink ".tt/workspace symlink" "$repo/.tt/workspace" "$virtual"

  assert_file_exists "virtual dir exists" "$virtual"
  assert_symlink "HEAD symlink" "$virtual/HEAD" "$repo"
}


test_workspace_init__custom_prefixes() {
  setup_workspace "init-prefixes"
  repo="$_TEST_ROOT/init-prefixes-alt/repo"
  virtual="$_TEST_ROOT/init-prefixes-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" --task-prefix "t/" --project-prefix "p/" 2>&1) || exit_code=$?
  assert_success "init with custom prefixes succeeds" "$exit_code"
  config="$(cat "$repo/.tt/config.toml")"
  assert_contains "config has task_prefix t/" "$config" 'task_prefix = "t/"'
  assert_contains "config has project_prefix p/" "$config" 'project_prefix = "p/"'
}


test_workspace_init__same_prefix_rejected() {
  setup_workspace "init-same-prefix"
  repo="$_TEST_ROOT/init-same-alt/repo"
  virtual="$_TEST_ROOT/init-same-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" --task-prefix "x/" --project-prefix "x/" 2>&1) || exit_code=$?
  assert_failure "same prefix rejected" "$exit_code"
  assert_contains "error about prefixes" "$output" "prefix"
}


test_workspace_init__non_ascii_prefix_rejected() {
  setup_workspace "init-non-ascii-prefix"
  repo="$_TEST_ROOT/init-non-ascii-alt/repo"
  virtual="$_TEST_ROOT/init-non-ascii-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  export LANG=en_US.UTF-8
  unset LC_ALL
  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" --task-prefix $'t\xc3\xa9/' 2>&1) || exit_code=$?
  assert_failure "accented prefix rejected" "$exit_code"
  assert_contains "error about allowed characters" "$output" "must contain only lowercase letters"
}


test_workspace_init__non_jj_directory_rejected() {
  setup_workspace "init-non-jj"
  repo="$_TEST_ROOT/init-nonjj/repo"
  virtual="$_TEST_ROOT/init-nonjj/virtual"
  mkdir -p "$repo"

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?
  assert_failure "non-jj directory rejected" "$exit_code"
}


test_workspace_init__dirty_working_copy_rejected() {
  setup_workspace "init-dirty"
  repo="$_TEST_ROOT/init-dirty-alt/repo"
  virtual="$_TEST_ROOT/init-dirty-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1
  echo "dirty" > "$repo/untracked-file.txt"

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?
  assert_failure "dirty WC rejected" "$exit_code"
}


test_workspace_init__non_empty_virtual_dir_without_force() {
  setup_workspace "init-noempty"
  repo="$_TEST_ROOT/init-noempty-alt/repo"
  virtual="$_TEST_ROOT/init-noempty-alt/virtual"
  mkdir -p "$repo" "$virtual"
  echo "existing" > "$virtual/some-file.txt"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?
  assert_failure "non-empty virtual dir rejected" "$exit_code"

  exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" --force 2>&1) || exit_code=$?
  assert_success "with --force succeeds" "$exit_code"
}


test_workspace_init__tt_file_without_force() {
  setup_workspace "init-ttfile"
  repo="$_TEST_ROOT/init-ttfile-alt/repo"
  virtual="$_TEST_ROOT/init-ttfile-alt/virtual"
  mkdir -p "$repo" "$virtual"
  echo "not-a-dir" > "$repo/.tt"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?
  assert_failure ".tt file without --force rejected" "$exit_code"

  exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" --force 2>&1) || exit_code=$?
  assert_success "with --force succeeds" "$exit_code"
  assert_file_exists ".tt is now a directory" "$repo/.tt/config.toml"
}


test_workspace_init__bookmark_on_working_copy_allowed() {
  setup_workspace "init-bm-on-wc"
  repo="$_TEST_ROOT/init-bm-on-wc-alt/repo"
  virtual="$_TEST_ROOT/init-bm-on-wc-alt/virtual"
  mkdir -p "$repo"
  jj git init "$repo" >/dev/null 2>&1
  cd "$repo"
  echo "initial" > README.md
  jj -R "$repo" commit -m "Initial commit" >/dev/null 2>&1
  # The default bookmark sits ON the working-copy commit, which is where a
  # freshly created repository leaves it. Unlike the branch-writing commands,
  # init has no branch to advance and captures only the workspace files it
  # just wrote, so it proceeds instead of refusing.
  jj -R "$repo" bookmark set main -r '@' >/dev/null 2>&1

  output="" exit_code=0
  output=$(run_tt workspace init "$repo" "$virtual" 2>&1) || exit_code=$?
  assert_success "init succeeds with a bookmark on @" "$exit_code"
  assert_file_exists ".tt/config.toml exists" "$repo/.tt/config.toml"

  # The workspace files were recorded as a commit rather than left pending.
  recorded="$(jj -R "$repo" file show -r '@-' -- .tt/config.toml 2>/dev/null)" || recorded=""
  assert_contains "config recorded in the workspace commit" "$recorded" 'task_prefix'
  message="$(jj -R "$repo" log -r '@-' --no-graph -T 'description.first_line()' 2>/dev/null)"
  assert_eq "workspace commit message" "$message" "[tt:workspace:init] Create workspace"
}


test_workspace_init__help() {
  setup_workspace "init-help"
  output="" exit_code=0
  output=$(run_tt workspace init --help 2>&1) || exit_code=$?
  assert_success "exit code" "$exit_code"
  assert_usage_command_name "command name" "$output" "tt workspace init"
  assert_required_usage_argument "argument: <path-to-repo>" "$output" "<path-to-repo>"
  assert_optional_usage_argument "argument: --task-prefix" "$output" "--task-prefix"
  assert_optional_usage_argument "argument: --project-prefix" "$output" "--project-prefix"
  assert_optional_usage_argument "argument: --force" "$output" "--force"
}


run_tests "tt workspace init"
