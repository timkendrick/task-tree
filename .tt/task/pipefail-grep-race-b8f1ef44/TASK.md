---
title: "Fix intermittent `printf | grep -q` failures under pipefail"
status: IN-PROGRESS
created: 2026-11-30T15:55:05Z
updated: 2026-11-30T16:54:20Z
context: context/implementation-summary-d38f7378
---
Under `set -o pipefail`, a pipeline such as `printf '%s\n' "$text" | grep -q PATTERN` can fail intermittently even when PATTERN matches.

How it fails:

- `grep -q` exits as soon as it finds a match.
- If `printf` is still writing, its next write gets SIGPIPE.
- The pipeline then returns 141, and the caller reads that as "no match".

The failure depends on scheduling. It shows up under load, for example in `scripts/test --parallel` on Linux. In a stress test with 12 parallel loops, the pipeline returned 141 in 0 to 5 of every 2000 runs.

Affected code:

- CLI: `scripts/cli/task/delete:81` and `:102` (`printf ... | grep -qFx`). A false miss makes the subtask walk visit a task twice.
- Harness: `scripts/harness/harness.sh:2174`, `:2191`, `:2218` (help text checks), `:1548-1549`, and `:374` (the `lsof` wait loop, where a false miss only causes a retry).

Observed failures: `tt history undo: test_history_undo__help` and `tt task delete: test_task_delete__help`. Both pass on rerun.

Possible fixes: match with a Bash pattern or `[[ =~ ]]` instead of a pipeline, or pass the text to grep with a here-string (`grep -q PATTERN <<< "$text"`).
