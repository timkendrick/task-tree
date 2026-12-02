---
title: "Moving task under sibling fails on propagate"
status: TODO
created: 2026-12-02T00:15:05Z
updated: 2026-12-02T00:15:05Z
---
Moving a task under a sibling loses its stub on the next propagate

## Summary

Moving a task under a new parent that descends from its old parent leaves a state that the next propagate breaks. When the new parent is rebased onto the old parent, the moved task's stub TASK.md disappears from the new parent. If the task's own commits edit that stub, every one of them conflicts. If they don't, the stub vanishes from the new parent without any warning.

## Steps to reproduce

1. Create a parent task A with two subtasks, B and C.
2. Check out B, so B's branch holds the stub of C, inherited from A.
3. Edit C's TASK.md on C's branch, for example by setting its title.
4. Run tt task move --task C --parent B.
5. Run tt propagate --from A --to B.

## Expected

- B is rebased onto A without conflicts.
- B still holds the stub of C.
- C's commits rebase cleanly on top of B.

## Actual

- The propagate fails with conflicts in every commit of C's branch, starting at its edit commit. Without --force, it rolls back.
- With --force, the stub of C is missing from B's tree, and C's edit commit holds a modify/delete conflict on the stub.

## Cause

In scripts/cli/task/move:

- Step 1 writes a remove commit on the old parent. It deletes the moved task's stub directory through --delete-prefix.
- Step 2 writes a move commit on the new parent, and copies the stub from the old parent's pinned tip through --copy-from. The code comment says this keeps Step 3 conflict-free, because the new parent's copy is byte-identical to the one Step 1 removed.

That reasoning holds only if the new parent does not already have the stub. When the new parent descends from the old parent, it inherited an identical stub, so the copy adds nothing to the move commit. The move commit then contains only the new subtask line.

The next propagate of the new parent onto the old parent applies the remove commit. Nothing on the new parent's branch adds the stub back, so it is deleted there too.

move.test.sh has no test for this case. The closest test, no_conflicts_after_reparent, does not propagate the new parent afterwards.

## Workaround

1. Run the propagate with --force.
2. Restore the stub into the rebased move commit from its pre-rebase version, with jj restore --from on the old move commit, --into the new move commit, for the path .tt/task/C/TASK.md.
3. The descendant commits then rebase without conflicts.

## Possible fixes

- If the new parent descends from the old parent's pinned tip, rebase the new parent onto the remove commit before Step 2. The stub copy is then a real addition in the move commit, and it survives later propagates.
- Or, in that case, keep the stub on the old parent: drop only the subtask entry in Step 1, and skip --delete-prefix.
- Add a test that moves a task under a sibling, then propagates the old parent into the new parent, and checks that there are no conflicts and that the stub is still in the new parent.

## Related, smaller issue: the worktree is stale after a propagate rollback

When the propagate rolled back after the conflicts, the worktree that ran the command was left stale. The next jj command failed with a stale working copy error until I ran jj workspace update-stale by hand.

The rollback, _history__rollback_transaction in lib/history.sh, restores the operation through the canonical repository. It appears not to refresh the worktree that ran the command. I have not traced _history__restore_transaction fully, so this part needs confirming.
