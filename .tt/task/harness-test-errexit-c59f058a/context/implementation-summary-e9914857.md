---
title: "Implementation summary"
created: 2026-11-30T17:23:24Z
updated: 2026-11-30T17:23:24Z
---
# Implementation summary

## Problem

The harness ran each test function as a bare `( "$fn" )` statement under `set -e`. Bash versions treat a failing subshell statement differently:

- Bash 3.2 ignores the failure. A test that died before its assertions passed silently.
- Bash 5 exits the shell. The rest of the test file did not run, and parallel mode skipped the timing line.

A probe against Bash 3.2.57 confirmed the Bash 3.2 behavior in every position tested:

- at the top level of a script
- inside a function
- inside a nested subshell

The one exception is a subshell that is the last statement of a function. Its status becomes the return status of the function, and `set -e` then applies to the function call.

## Approach

Each test runs in a subshell with `set -e` enabled inside it and disabled around it:

```bash
set +e
( set -e; "$fn" )
status=$?
set -e    # restored only if it was set before
```

This works the same on Bash 3.2 and Bash 5. The alternative was to run the test as a background job and `wait` for it. That approach was rejected because it redirects stdin to `/dev/null` and changes signal handling.

### Why the status is returned in a global variable

A helper that returns the status invites callers to write `helper || status=$?`. Bash ignores `set -e` throughout a command that is the operand of `||`, `&&`, `!` or an `if` condition. This includes the subshell started inside the helper, even after an explicit `set -e`. The test would then continue past failing commands. Probes on both versions confirmed this.

The private helper `_harness_run_isolated` therefore stores the status in `_HARNESS_ISOLATED_STATUS`. Bash 3.2 has no namerefs, so a global variable is the simplest output channel. Callers must invoke it as a plain statement.

## Changes

### Harness (`scripts/harness/harness.sh`)

- `_harness_run_isolated FN [ARG...]` runs FN in a subshell with `set -e` in force. It stores the exit status in `_HARNESS_ISOLATED_STATUS`.
- `_harness_run_test TITLE FN` runs one test through that helper. A non-zero status produces:
  - a log line: `fn: exited with status N`
  - a recorded failure: `TITLE: fn: exited with status N`
- The serial runner and the single-test runner both call `_harness_run_test`. The next test runs after a failure. The single-test runner still prints its timing line.
- `assert_succeeds_in_subshell LABEL FN [ARG...]` is a new public assertion built on the same helper:
  - Status 0 records a pass under LABEL.
  - Any other status records `LABEL: exited with status N`.
  - Assertions inside FN are recorded as usual.
  - Variables set inside FN do not reach the caller.

In single-test mode the suite process still exits 0 after a recorded failure. The runner reads the recorded failure and fails the run from its summary.

### History tests (`scripts/cli/lib/history.test.sh`)

Three tests ran transaction bodies as inline `( ... )` statements. Each body is now a named function, run through `assert_succeeds_in_subshell`:

- `commit_transaction_with_work`
- `roll_back_transaction_with_work`
- `check_snapshot_inside_transaction BEFORE_OP`, which takes the operation ID as an argument instead of reading the caller's local variable

### Harness suite (`scripts/harness/harness.test.sh`)

The new suite writes a fixture suite and runs it in a separate bash process. Before each run it unsets every inherited `_TT_TEST_*` variable, so the outer runner's settings do not leak into the fixture.

The fixture suite contains four tests:

- a test that runs `false` and would then create a marker file
- a passing test
- a test whose `assert_succeeds_in_subshell` body fails, followed by a passing assertion
- a test whose `assert_succeeds_in_subshell` body passes

The suite checks these outcomes:

- Serial mode records the early exit against the test and logs it. The marker file is not created, and the later tests still run.
- A standalone run exits non-zero, and its summary lists the early exit.
- Single-test mode records the early exit and ends with the timing line.
- `assert_succeeds_in_subshell` records a failure under its label and stops the body at the failing command. The test continues afterwards.
- A passing body records a pass.

With the old `( "$fn" )` statement the suite fails on both versions. Bash 5 aborts the fixture, and Bash 3.2 lets the early exit pass silently.

### Runner (`scripts/test`)

- Discovery covers `scripts/harness/*.test.sh` as well as `scripts/cli/**/*.test.sh`.
- Suite filters match a harness suite by its path relative to `scripts/`. `scripts/test harness` selects the new suite. CLI suites still match relative to `scripts/cli/`.

### Documentation

- `DESIGN.md` section 10 describes the per-test subshell, the `exited with status` failure, the new assertion and the harness suite.
- `DEVELOPER.md` describes the same behavior and the discovery paths. It also states the rule for calling `assert_succeeds_in_subshell`.

## Silent failures on macOS

The full suite ran in parallel mode under Bash 5.3 and under Bash 3.2.57. Both runs reported 4205 passed, 0 failed, 0 skipped. No test exits early on either version today.

Caveats:

- The Bash 3.2 build is upstream 3.2.57 compiled on Linux. It is not the Apple build that macOS ships.
- The runner moves the directories of `jj`, `git`, `bash` and `perl` to the front of `PATH`. On Linux `git` lives in `/usr/bin`, which put Bash 5 back in front. The Bash 3.2 run therefore used a directory holding `bash`, `git` and `perl` links. A probe suite confirmed that tests and `tt` ran under 3.2.57. On macOS `/bin/bash` is already Bash 3.2.

## Out of scope

Production code contains two subshells that run as statements, in `lib/vcs/jj.sh` and `lib/task.sh`. Each is the last statement of its function, so its status propagates on both versions. They were not changed.
