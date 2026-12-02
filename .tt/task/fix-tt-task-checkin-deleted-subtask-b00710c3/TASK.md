---
title: "`tt task checkin` fails after deleting a subtask"
status: TODO
created: 2026-12-02T02:31:26Z
updated: 2026-12-02T02:31:26Z
---
## `tt task checkin` fails after a subtask is deleted on the task's branch

### Summary

`tt task checkin` rejects a task branch after one of that task's subtasks was deleted with `tt task delete`. The check treats the deleted subtask's `TASK.md` as a file that belongs to an unrelated task. `--force` does not bypass the check. The task can't be checked in until the user repairs the branch by hand.

### Steps to reproduce

1. Create a project task `P`.
2. Create a task `A` under `P`.
3. Create a subtask `B` under `A`. This step commits `.tt/task/<B>/TASK.md` and the line `subtask: [ ] task/<B>` in `A`'s `TASK.md`.
4. Propagate or check in, so that `P`'s branch contains `.tt/task/<B>/TASK.md`.
5. On `A`'s branch, run `tt task delete task/<B> --force`. The delete commit lands on `A`'s branch. It:
   - deletes `.tt/task/<B>/TASK.md`
   - removes the `subtask:` line for `B` from `A`'s `TASK.md`
6. On `A`'s branch, run `tt task checkin`.

### Expected result

Checkin succeeds. The deletion of `B` reaches `P`'s branch.

### Actual result

```
Checking in: task/<A> -> project/<P>
Error: Unmerged range touches unexpected task file: .tt/task/<B>/TASK.md
  Only files under descendant task directories of 'task/<A>' may differ from parent.
Rolling back transaction (restoring VCS operation: ...)
```

### Cause

`scripts/cli/task/checkin` checks that the unmerged range only changes:

- the directory of the task being checked in
- the directories of its descendant tasks

The script builds the descendant list with `_task__collect_descendant_dirs`, from the tip of the child branch:

```bash
descendant_dirs="$(_task__collect_descendant_dirs \
  "$repo" "$child_bookmark" "$child_bookmark" "$task_prefix" "$project_prefix")"
```

`_task__collect_descendant_dirs` walks the `subtask:` lines in each `TASK.md` at that revision. At the child tip, `A`'s `TASK.md` no longer lists `B`. As a result:

- `B`'s directory is missing from the allowed list.
- The deletion of `.tt/task/<B>/TASK.md` fails the check.

The same thing happens for any descendant at any depth that is deleted on `A`'s branch, or on a branch that later merges into it.

### Suggested fix

Collect descendant directories from more than the child tip. Use the union of descendants found at:

- the child branch tip
- the parent branch tip, or the merge base of the two branches

A subtask that belonged to `A` on either side is a descendant of `A`. Changes to its files, including deletion, then pass the check.

A regression test should cover:

- deleting a direct subtask on the child branch, then running checkin
- deleting a deeper descendant (a subtask of a subtask), then running checkin

### Workaround

- On the child branch, restore `.tt/task/<B>/TASK.md` and the `subtask:` line in `A`'s `TASK.md`.
- Check in `A`.
- Delete `B` from `P`'s branch.
