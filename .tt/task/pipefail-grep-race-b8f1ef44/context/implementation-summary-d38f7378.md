---
title: "Implementation summary"
created: 2026-11-30T16:54:20Z
updated: 2026-11-30T16:54:20Z
---
## Outcome

Pipelines that fed text into an early-exiting reader under `set -o pipefail` no longer exist in the CLI or the test harness. Each reader now takes its input from a here-string or a parameter expansion, so there is no writer process to receive SIGPIPE and no spurious exit status 141.

## Root cause

`grep -q` and `head -1` exit as soon as they have what they need. If the writer (`printf`, `lsof`) is still writing, its next write raises SIGPIPE, and pipefail reports the pipeline as failed with status 141. Callers treated that as "no match". This only happened under load, because the writer usually finishes before the reader exits.

## Changes

- `scripts/cli/task/delete` (`collect_subtree`): the two visited-set membership checks now use `grep -qFx "$id" <<< "$seen"`. A false miss previously made the subtree walk visit a task twice.
- `scripts/harness/harness.sh`:
  - `__harness_await_dummy_process`: `grep -qxF "n$canonical_path" <<< "$(lsof …)"`. A false miss here only caused an extra retry.
  - `assert_no_subtask_entry`: the three-stage `printf | grep | grep -qF` pipeline now captures the `subtask: ` lines into a variable first (`|| true` for the no-match case), then checks that variable for the child ID with a here-string. Behavior is unchanged: the assertion fails only if a `subtask: ` line contains the child ID.
  - `assert_required_usage_argument` and `assert_optional_usage_argument`: the help-text ERE checks now use here-strings.
  - `assert_usage_command_name` and `assert_required_usage_argument`: `first_line="$(printf '%s' "$output" | head -1)"` became `first_line="${output%%$'\n'*}"`. Under `set -e`, a 141 from `head` closing the pipe early could abort the assignment.

## Decisions

- Here-strings instead of `[[ =~ ]]`: the grep flags and ERE patterns stay exactly as they were. Bash regex matching differs subtly from grep (it is not line-oriented, so `^` anchors the whole string, not each line).
- No shared helper: each grep call site uses different flags and patterns, so a wrapper would just repeat grep's interface. The CLI's `_string__first_line` helper was not reused in the harness, because `harness.sh` does not source any CLI libraries.
- Not changed: `printf … | head` inside arguments to `assert_eq` in `*.test.sh` files. The exit status of a command substitution used as an argument is ignored, so those cannot fail this way.

## Verification

- The suites for `task/delete`, `history/undo`, `task/move`, `task/rename`, `task/create`, `task/checkin` and `worktree/delete` pass with `--parallel` (698 checks). Together they cover every changed function.
- Every `__help` test passes (283 checks).
- There is no regression test, because the race depends on scheduling and cannot be reproduced reliably.
