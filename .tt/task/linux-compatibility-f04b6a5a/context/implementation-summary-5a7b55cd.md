---
title: "Implementation summary: Linux compatibility"
created: 2026-11-30T15:57:02Z
updated: 2026-11-30T15:57:02Z
---
# Implementation summary: Linux compatibility

## What changed

The bootstrap CLI now runs on Linux as well as macOS. Every command whose behavior differs between
the two platforms goes through one utility module, `lib/platform.sh`. Application code calls its
helpers and does not check which platform it runs on.

User-visible effects on Linux:

- Commands that open an editor work. Before, `mktemp -t TT_EDITMSG` failed on Linux, so the editor
  opened with no file and the user's text was lost.
- Slugs, task IDs and branch names match macOS for titles with non-ASCII letters. Each accented
  letter becomes a hyphen. For example, the title "Hello World" with an accented "e" and "o"
  produces `h-llo-w-rld`.
- Validation rejects non-ASCII input on both platforms. This covers slugs, branch prefixes,
  task and project branch names, commit hashes, and numeric options such as `--limit`.
- Sorted output uses byte order on both platforms.
- `scripts/ramdisk` exits with a clear error outside macOS.

## How the incompatibilities were found

Two investigations ran on an Ubuntu 26.04 VM (aarch64, Bash 5.3):

- A full run of `scripts/test --parallel`. It found no deterministic failures. The editor bug is
  not covered by tests, because the editor path requires a terminal.
- A static scan of every shell file for BSD and GNU differences and Bash 3.2 and Bash 5
  differences. Bash 3.2 behavior was checked in the `bash:3.2` Docker image.

Facts about the environment that shaped the design:

- Ubuntu 25.10 and later use uutils coreutils (a Rust rewrite) for most core tools. On the test
  VM, `cp`, `mv` and `rm` are GNU, and `mktemp`, `sort`, `tr`, `date` and others are uutils. GNU
  `mktemp` rejects `mktemp -t TT_EDITMSG` too, so the editor bug affects every Linux system.
- In a UTF-8 locale, glibc character ranges match far more than ASCII. `[0-9]` matches
  superscript and Arabic-Indic digits. `[a-z]` matches accented letters. This applies to Bash
  `[[ =~ ]]` as well as to `sed`, `tr` and `sort`. The `C.UTF-8` and `C` locales do not have this
  problem.

## Design decisions

### Operation wrappers, not a platform flag

The module exposes operations, not an "is macOS" check. Each helper uses one form that behaves the
same on BSD and GNU tools. No helper branches on `uname`. The only remaining platform check is the
guard in `scripts/ramdisk`, which stays independent of the CLI library.

Public surface of `lib/platform.sh`:

| Helper | Behavior |
| --- | --- |
| `_platform__make_temp_file PREFIX` | `mktemp "$TMPDIR/PREFIX.XXXXXX"`; `TMPDIR` defaults to `/tmp`, trailing slash removed |
| `_platform__make_temp_dir PREFIX` | Same, with `-d` |
| `_platform__edit_file_inplace EXPR FILE` | Runs `sed EXPR FILE` into a temporary file in the directory of FILE, then renames it over FILE |
| `_platform__sort_lines [ARGS]` | `sort` in byte order |
| `_platform__convert_lowercase` / `_platform__convert_uppercase` | `tr` on stdin, ASCII letters only |
| `_platform__match_regex STRING ERE` | `[[ =~ ]]` in the C locale; sets `BASH_REMATCH` |
| `_platform__count_bytes STRING` | Byte length of STRING |
| `_platform__sed_bytewise ARGS` / `_platform__awk_bytewise ARGS` | `sed` or `awk` in the C locale |

The private helper `__platform__run_bytewise CMD ARGS` implements the C locale for all text
helpers.

### Byte-wise text in the C locale

All text helpers run in the C locale, so comparisons and lengths use bytes. The alternative of
exporting `LC_ALL=C` from `lib/common.sh` was rejected. The editor that tt launches would inherit
the C locale and could display UTF-8 task text incorrectly.

`__platform__run_bytewise` sets the locale in two ways:

- A shell assignment `LC_ALL=C` changes the locale of the shell itself. Bash uses it for
  `[[ =~ ]]` and `${#...}`.
- An environment prefix `LC_ALL=C "$@"` passes the locale to external programs. The shell
  assignment alone does not export the variable when `LC_ALL` was unset.

Afterwards the helper restores the caller's `LC_ALL`, or unsets it if it was unset before. It does
not rely on `local LC_ALL` unwinding, because that behavior was not verifiable on Bash 3.2.

### In-place edits without `sed -i`

BSD `sed -i` requires a suffix argument and GNU `sed -i` does not accept a separate one. The
helper avoids `sed -i` completely:

- The temporary file sits in the same directory as the target, so the final `mv` is an atomic
  rename on one filesystem.
- `cp -p` copies the permission bits of the target onto the temporary file before the write. `stat`
  is avoided because its flags differ between BSD and GNU.
- A failure removes the temporary file and leaves the target unchanged.

### Scope of the migration

Migrated call sites:

- Temporary files and directories in `lib/ui.sh` (editor prompt), `lib/history.sh` (prefix
  `tt-preserve`) and `task/rename` (prefix `tt-rename`).
- The `uname`-based `sed -i` switches in `history/undo` and `history/unlock`.
- Slug generation and validation in `lib/string.sh`, and status normalization in `lib/task.sh`.
- Every `[[ =~ ]]` check with a character range: slug validation, task and project branch
  names, canonical commit hashes, the branch prefix in `workspace/init`, and the numeric options
  of `task/changelog`, `task/log` and `task/publish`.
- Every `sort` call in the CLI, including the existing `LC_ALL=C sort` in `task/list`.
- The existing byte-wise code in the jj backend: byte counts for `git fast-import` data and the
  awk program that frames `git cat-file --batch` output.

Not migrated:

- `[[ =~ ]]` checks with `[[:space:]]` and no character range, in `task/reorder`,
  `task/context/add` and `task/checkin`.
- Regexes in `lib/task.sh` that use `BASH_REMATCH` and contain no character range.
- The test harness and `scripts/test`. Test infrastructure does not depend on the CLI library.

One behavior change in the jj backend: the bare-write subshell no longer runs in the C locale
after it computes byte counts. Later `git` and `jj` calls in that subshell use the user's locale.

### `scripts/ramdisk`

The script checks `uname -s` after it parses arguments, so `--help` works on every platform. Outside
macOS each subcommand exits with an error that points to `TT_TEST_ROOT` and a tmpfs mount. A Linux
backend was not added. On the test VM, `/dev/shm` is 64 MB, far below the 2 GB default.

## Tests and verification

- `lib/platform.test.sh` covers every helper. Locale tests select `en_US.UTF-8` and check that
  ranges, case conversion, sorting, byte counts, `sed` and `awk` behave byte-wise. Other tests
  check temporary file names, permission bits, failure handling and locale restoration.
- New cases in `lib/string`, `task/log` and `workspace/init` cover non-ASCII input. Against the
  previous code, 6 of their 8 assertions fail.
- A manual test created a task through the editor path in a scratch repository on Linux.
- A one-off run of the module under the `bash:3.2` Docker image passed. The image has no UTF-8
  locale and uses BusyBox tools, so it checks Bash 3.2 syntax and features only.
- The full suite on Linux: 4180 passed, 1 failed. The failure is the intermittent pipeline issue
  described below and passes on rerun.

Not yet verified: locale restoration on macOS with Bash 3.2. Run `scripts/test lib/platform` on
macOS. The test `test__platform__match_regex__restores_caller_locale` must pass.

## Follow-up work

Two problems found during the investigation are not platform bugs. Each has its own task under
`project/bootstrap-cli-d35756ce`:

- `task/pipefail-grep-race-b8f1ef44`. Under `set -o pipefail`, `printf ... | grep -q` fails
  intermittently when `grep` exits before `printf` finishes writing. This affects `task/delete`
  and several harness checks.
- `task/harness-test-errexit-c59f058a`. The harness runs each test as `( "$fn" )` under
  `set -e`. Bash 3.2 ignores a failing test there, and Bash 5 stops the rest of the file.

## Recommended tools

- ShellCheck finds quoting and general errors. It does not model BSD and GNU differences.
- The `bash:3.2` Docker image runs Bash 3.2.57 on Linux, which matches the macOS system shell.
- A CI matrix with macOS and Ubuntu runners is the most reliable check for tool differences.
  Running the suite under both `LANG=en_US.UTF-8` and `LC_ALL=C` exposes locale differences.
