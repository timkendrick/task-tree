---
title: "Report failing test functions consistently on Bash 3.2 and 5"
status: IN-PROGRESS
created: 2026-11-30T15:55:06Z
updated: 2026-11-30T17:23:24Z
context: context/implementation-summary-e9914857
---
The test harness runs each test function in a subshell under `set -e`:

- `scripts/harness/harness.sh:2115`: `( "$fn" )` in the serial runner.
- `scripts/harness/harness.sh:2126`: `( "$fn" )` in `_harness_run_one`.

Bash 3.2 (macOS) and Bash 5 (Linux) treat a failing subshell statement differently under `set -e`:

- Bash 3.2 ignores the failure. The next test runs, and the suite can exit 0 although a test died before it recorded its assertions.
- Bash 5 exits. The rest of that test file does not run, and in parallel mode the timing line is skipped.

`scripts/cli/lib/history.test.sh` uses the same `( ... )` pattern inside tests at lines 62-68, 150-156 and 255-270. A failure there is ignored on Bash 3.2 and aborts the test on Bash 5.

Goal: a test function that fails on an unguarded command is reported as a failure, and the remaining tests still run, on both Bash versions. Check whether any tests fail silently on macOS today.
